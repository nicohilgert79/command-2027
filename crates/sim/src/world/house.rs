// SPDX-License-Identifier: GPL-3.0-or-later
//! Häuser einer Ortschaft. Sie stehen Fahrzeugen im Weg, Trupps verschanzen sich darin, und wer lange
//! genug darauf schießt, legt sie in Schutt.

use serde::{Deserialize, Serialize};

use super::{EntityId, PlayerId, Projectile, TICKS_PER_SECOND, Unit, World};
use crate::map::{Area, Gait, Map, Wall};
use crate::num::{Fx, Vec2};
use crate::rules::{Armor, DataError, UnitType};

/// So lange braucht ein Kettenfahrzeug, um ein unversehrtes Haus einzudrücken.
const RAMMING_TICKS: i32 = 5 * TICKS_PER_SECOND as i32 / 2;
/// Zwischen der Grenze des Grundstücks und der Mauer liegen so viele Meter Garten.
const GARDEN: Fx = Fx::lit("1.5");

#[derive(Clone, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct House {
    pub id: EntityId,
    /// Index in [`crate::Rules::houses`]
    pub kind: usize,
    pub area: Area,
    /// Bei 0 ist es eingestürzt.
    pub hit_points: i32,
    /// Wessen Trupps sich darin verschanzt haben
    pub holder: Option<PlayerId>,
}

impl House {
    pub fn is_standing(&self) -> bool {
        self.hit_points > 0
    }
}

impl World {
    /// Stellt die Häuser der Karte auf.
    pub(super) fn add_houses(&mut self) -> Result<(), DataError> {
        self.map.build_houses(&self.rules.houses)?;
        for (symbol, area) in self.map.lots().to_vec() {
            let mut kinds = self.rules.houses.iter();
            let kind = kinds.position(|k| k.symbol == symbol);
            let kind = kind.expect("steht schon auf der Karte");
            let house = House {
                id: self.new_id(),
                kind,
                area,
                hit_points: self.rules.houses[kind].hit_points,
                holder: None,
            };
            self.houses.push(house);
        }
        for sight in &mut self.sights {
            sight.houses.clone_from(&self.houses);
        }
        Ok(())
    }

    /// Alle Häuser in der Reihenfolge ihrer Kennungen, auch eingestürzte
    pub fn houses(&self) -> &[House] {
        &self.houses
    }

    pub fn house(&self, id: EntityId) -> Option<&House> {
        let index = self.houses.binary_search_by_key(&id, |h| h.id).ok()?;
        Some(&self.houses[index])
    }

    /// Weiß der Spieler, dass sich in diesem Haus ein Gegner verschanzt hat?
    pub(super) fn is_foe_in(&self, player: PlayerId, house: EntityId) -> bool {
        let held = self.sight_of(player).held_house(house).is_some();
        held && self
            .house(house)
            .is_some_and(|h| h.holder.is_none_or(|p| self.teams.are_foes(p, player)))
    }

    /// Kettenfahrzeuge drücken die Wände ein, gegen die sie fahren.
    pub(super) fn crush(&mut self) {
        for unit in &self.units {
            let kind = &self.rules.units[unit.kind];
            if unit.speed == 0 || !unit.is_outside() {
                continue;
            }
            let Some(at) = unit.rams(kind, &self.map) else {
                continue;
            };
            if let Some(house) = self.houses.iter_mut().find(|h| h.area.contains(at)) {
                let whole = self.rules.houses[house.kind].hit_points;
                let dent = (whole / RAMMING_TICKS).max(1);
                house.hit_points = (house.hit_points - dent).max(0);
                if !house.is_standing() {
                    self.map.set_walls(house.area, None);
                }
            }
        }
    }

    /// Schaden eines Einschlags an den Häusern ringsum. `is_miss` heißt, dass er sonst nichts getroffen
    /// hat. Liefert, wessen Trupps darin sitzen.
    pub(super) fn batter_houses(
        &mut self,
        shell: &Projectile,
        is_miss: bool,
        luck: i32,
    ) -> Vec<PlayerId> {
        let weapon = &self.rules.weapons[shell.weapon];
        if shell.airborne || !is_miss && weapon.splash == 0 {
            return Vec::new();
        }
        let damage = self
            .rules
            .damage_against(weapon, Armor::Building, shell.power, luck);
        let mut victims = Vec::new();
        for house in &mut self.houses {
            let gap = (house.area.nearest_point(shell.pos) - shell.pos).length();
            let is_hit = house.is_standing() && gap <= weapon.splash;
            let is_ours = |p| self.teams.are_allied(p, shell.owner);
            if !is_hit || house.holder.is_some_and(is_ours) {
                continue;
            }
            house.hit_points -= weapon.weaken(damage, gap);
            victims.extend(house.holder);
            if !house.is_standing() {
                house.hit_points = 0;
                self.map.set_walls(house.area, None);
            }
        }
        victims
    }

    /// Hält fest, wer in welchem Haus sitzt. In ein besetztes fährt auch kein Panzer.
    pub(super) fn settle_houses(&mut self) {
        let crews = self.units.iter();
        let mut crews: Vec<(EntityId, PlayerId)> = crews
            .filter_map(|u| Some((u.aboard?.carrier, u.owner)))
            .collect();
        crews.sort_unstable();
        let mut is_new = false;
        for house in &mut self.houses {
            let at = crews.partition_point(|(id, _)| *id < house.id);
            let crew = crews.get(at).filter(|(id, _)| *id == house.id);
            let holder = crew.map(|(_, owner)| *owner);
            let holder = holder.filter(|_| house.is_standing());
            if house.holder == holder {
                continue;
            }
            house.holder = holder;
            if house.is_standing() {
                let wall = self.rules.houses[house.kind].wall;
                let wall = holder.map_or(wall, |_| Wall::Solid);
                self.map.set_walls(house.area, Some(wall));
                is_new |= holder.is_some();
            }
        }
        if is_new {
            self.reroute();
        }
    }
}

impl Unit {
    /// Punkt, an dem dieses Kettenfahrzeug gerade durch eine Wand bricht
    pub(super) fn rams(&self, kind: &UnitType, map: &Map) -> Option<Vec2> {
        if kind.gait() != Gait::Crushing {
            return None;
        }
        let bow = self.heading.unit() * (kind.radius - GARDEN);
        let bow = if self.helm.reversing { -bow } else { bow };
        let mut spots = [self.pos + bow, self.pos].into_iter();
        spots.find(|at| map.walls_at(*at) == Some(Wall::Thin))
    }
}
