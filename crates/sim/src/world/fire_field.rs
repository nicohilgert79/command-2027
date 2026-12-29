// SPDX-License-Identifier: GPL-3.0-or-later
//! Schussfeld: wohin eine Waffe von ihrem Platz aus trifft. Nur für die Anzeige, die Regeln fragen
//! [`Map::obstacle`](crate::Map::obstacle) selbst.

use super::{EntityId, PlayerId, World, progress};
use crate::num::{Angle, Fx, Vec2};
use crate::rules::{Role, WeaponType};

/// So viele Strahlen tasten den Umkreis ab.
const RAYS: u32 = 180;

impl World {
    /// Rand des Schussfelds einer eigenen Einheit, eines Gebäudes oder besetzten Hauses. Leer, wenn dort
    /// nichts nach unten schießt.
    pub fn fire_field(&self, player: PlayerId, gunner: EntityId) -> Vec<Vec2> {
        let weapons = &self.rules.weapons;
        // Aus Bunkern und Häusern schießt die Besatzung.
        let crew = self
            .crew_of(gunner)
            .find(|u| u.aboard.is_some_and(|b| b.fights));
        let unit = crew.or_else(|| self.unit(gunner));
        if let Some(unit) = unit.filter(|u| u.owner == player) {
            let bonus = progress::bonus_of(&self.rules, &self.players, &self.map, unit);
            let range = self.rules.range_of(unit, bonus);
            let weapon = self.rules.weapon_of(unit).filter(|_| !self.flies(unit));
            return weapon.map_or(Vec::new(), |w| self.outline(player, unit.pos, w, range));
        }
        let Some(structure) = self.structure(gunner).filter(|s| s.owner == player) else {
            return Vec::new();
        };
        let kind = &self.rules.structures[structure.kind];
        let weapon = self
            .rules
            .weapon_on(kind, self.players[usize::from(player.0)].faction);
        weapon.map_or(Vec::new(), |w| {
            self.outline(
                player,
                structure.area.centre(),
                &weapons[w],
                weapons[w].range,
            )
        })
    }

    /// Schussfeld, das ein Gebäude dieser Art an diesem Ort hätte. Für einen Bunker gilt das Gewehr der
    /// Trupps, die ihn besetzen werden.
    pub fn planned_fire_field(&self, player: PlayerId, kind: usize, at: Vec2) -> Vec<Vec2> {
        let Some(kind) = self.rules.structures.get(kind) else {
            return Vec::new();
        };
        let faction = self.players[usize::from(player.0)].faction;
        let squad = || {
            let squad = self.rules.find(faction, Role::Infantry)?;
            self.rules.units[squad].weapon.filter(|_| kind.garrison > 0)
        };
        let weapon = self.rules.weapon_on(kind, faction).or_else(squad);
        weapon.map_or(Vec::new(), |w| {
            let weapon = &self.rules.weapons[w];
            self.outline(player, at, weapon, weapon.range)
        })
    }

    fn outline(&self, player: PlayerId, from: Vec2, weapon: &WeaponType, range: Fx) -> Vec<Vec2> {
        if !weapon.can_hit(false) {
            return Vec::new();
        }
        // Was der Spieler noch nicht entdeckt hat, soll ihm auch das Schussfeld nicht verraten.
        let sight = self.sight_of(player);
        let mut map = self.map.clone();
        let unknown = |id| !sight.knows_structure(id);
        for structure in self.structures.iter().filter(|s| unknown(s.id)) {
            map.level(structure.area);
        }
        let rays = (0..RAYS).map(|i| Angle((u64::from(i) * (1 << 32) / u64::from(RAYS)) as u32));
        rays.map(|angle| {
            let end = from + angle.unit() * range;
            let wall = weapon.flies_flat().then(|| map.shadow(from, end)).flatten();
            wall.unwrap_or(end)
        })
        .collect()
    }
}
