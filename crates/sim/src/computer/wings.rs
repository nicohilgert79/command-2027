// SPDX-License-Identifier: GPL-3.0-or-later
//! Wie der Computergegner Flugzeuge kauft und einsetzt.

use super::{Focus, Turn};
use crate::num::{Fx, Vec2};
use crate::rules::{Armor, Role, StructureType, UnitType, WeaponType};
use crate::world::{Command, EntityId, Order, Stage, Unit};

/// Ab dieser Stärke der Truppe lohnt sich ein Fliegerhorst. Wer auf die Luft setzt, baut ihn früher.
const ARMY_FOR_WINGS: usize = 11;
const EARLY_ARMY_FOR_WINGS: usize = 7;
/// So viel Nachschub muss ein Angriff voraussichtlich je Flugzeug zerstören.
const WORTHWHILE_SORTIE: i64 = 420;
/// So viel kostet ihn eine Flugabwehr am Ziel vermutlich, verteilt auf alle, die mitfliegen.
const FLAK_TOLL: i64 = 900;
/// In diesem Umkreis um das Ziel wird Flugabwehr gefährlich.
const FLAK_RADIUS: Fx = Fx::const_from_int(85);
/// Weniger Flugzeuge greifen nur an, wenn es nicht mehr gibt.
const FORMATION: usize = 2;
/// So nahe an der Truppe oder der Basis sind fremde Hubschrauber und Flugzeuge Sache der Jäger.
const COVER_RADIUS: Fx = Fx::const_from_int(75);

/// Ziel, das ein Flugzeug angreifen kann
struct Prey {
    id: EntityId,
    at: Vec2,
    cost: i64,
    hit_points: i64,
    armor: Armor,
}

fn is_base(structure: &StructureType) -> bool {
    structure.stands > 0
}

impl Turn<'_> {
    /// Fliegerhorst und Flugzeuge darauf, soweit der Nachschub nach allem Wichtigeren gerade reicht.
    pub(super) fn equip_wings(&mut self) -> Option<()> {
        let strength = self.strength(self.army().into_iter());
        let needed = if self.focus == Focus::Air {
            EARLY_ARMY_FOR_WINGS
        } else {
            ARMY_FOR_WINGS
        };
        let has_none = self.structures(is_base).is_empty();
        if self.style.wings == 0 || has_none && strength < needed {
            return Some(());
        }
        if has_none {
            return self.build_with_power(is_base, self.home, 0);
        }
        let count = |role| self.with_role(role).count() + self.queued(|r| r == role);
        let [fighters, bombers] = [Role::Fighter, Role::StrikeAircraft].map(count);
        // Gegen Hubschrauber genügt die Flugabwehr am Boden.
        let wanted = if self.threats.wings {
            self.style.wings.div_ceil(3)
        } else {
            0
        };
        let role = if fighters < wanted && fighters < bombers {
            Role::Fighter
        } else if bombers < self.style.wings - wanted {
            Role::StrikeAircraft
        } else if fighters < wanted {
            Role::Fighter
        } else {
            return Some(());
        };
        // Dafür zu sparen, ließe das Heer zu kurz kommen.
        if self.supplies >= self.price(role) {
            let view = self.view;
            self.produce(role, |s| view.free_stands(s) > 0)?;
        }
        Some(())
    }

    /// Schickt beladene Flugzeuge dorthin, wo sie am meisten ausrichten.
    pub(super) fn fly_sorties(&mut self) {
        let ready = |unit: &&Unit| {
            let sortie = self.rules.units[unit.kind].sortie;
            let wing = unit.wing.as_ref().zip(sortie);
            matches!(unit.order, Order::Idle) && wing.is_some_and(|(w, s)| w.is_ready(&s))
        };
        // Wohin es als Nächstes geht, wägt er nach jedem Einsatz neu ab. Von selbst flögen sie dasselbe Ziel an.
        let returned = self.with_role(Role::StrikeAircraft).filter(|u| {
            let is_down = u.wing.as_ref().is_some_and(|w| w.stage == Stage::Parked);
            is_down && u.plan.tasks().next().is_some()
        });
        let units: Vec<EntityId> = returned.map(|u| u.id).collect();
        if !units.is_empty() {
            self.commands.push(Command::Retreat { units });
        }
        let bombers = self.with_role(Role::StrikeAircraft);
        let total = bombers.count();
        let bombers: Vec<&Unit> = self.with_role(Role::StrikeAircraft).filter(ready).collect();
        let fighters: Vec<&Unit> = self.with_role(Role::Fighter).filter(ready).collect();
        if !bombers.is_empty()
            && bombers.len() >= total.min(FORMATION)
            && let Some(target) = self.best_prey(&self.rules.units[bombers[0].kind], bombers.len())
        {
            let units = bombers.iter().map(|u| u.id).collect();
            self.commands.push(Command::Attack { units, target });
        }
        if !fighters.is_empty()
            && let Some(target) = self.airborne_threat()
        {
            let units = fighters.iter().map(|u| u.id).collect();
            self.commands.push(Command::Attack { units, target });
        }
    }

    /// Lohnendstes Ziel für so viele Flugzeuge dieses Typs.
    fn best_prey(&self, kind: &UnitType, count: usize) -> Option<EntityId> {
        let weapon = &self.rules.weapons[kind.weapon?];
        let prey = self.prey();
        let flak = self.known_flak();
        let shots = i64::from(kind.sortie?.payload) * count as i64;
        let worth = |target: &Prey| {
            let near = prey
                .iter()
                .filter(|p| p.at.is_within(target.at, weapon.splash));
            let harvest: i64 = near.map(|p| self.yield_of(weapon, p, shots)).sum();
            let guns = flak
                .iter()
                .filter(|at| at.is_within(target.at, FLAK_RADIUS));
            harvest - guns.count() as i64 * FLAK_TOLL
        };
        let best = prey.iter().map(|p| (worth(p), std::cmp::Reverse(p.id)));
        let (worth, target) = best.max()?;
        (worth >= WORTHWHILE_SORTIE * count as i64).then_some(target.0)
    }

    /// Nachschub, den so viele Treffer auf diesem Ziel vernichten
    fn yield_of(&self, weapon: &WeaponType, prey: &Prey, shots: i64) -> i64 {
        let effect = i64::from(self.rules.effect(weapon, prey.armor));
        let damage = i64::from(weapon.damage) * effect / 100 * shots;
        let share = prey.cost * damage.min(prey.hit_points) / prey.hit_points.max(1);
        // Zerstört zählt mehr als beschädigt.
        if damage >= prey.hit_points {
            share * 3 / 2
        } else {
            share / 2
        }
    }

    /// Bekannte Gebäude des Gegners, auch besetzte zivile, und seine stehenden Einheiten. Was fährt, ist bis zum Abwurf
    /// woanders.
    fn prey(&self) -> Vec<Prey> {
        let units = self.enemy_units().filter(|u| !self.view.is_aloft(u));
        let units = units.filter(|u| u.velocity == Vec2::ZERO);
        let units = units.map(|u| {
            let kind = &self.rules.units[u.kind];
            Prey {
                id: u.id,
                at: u.pos,
                cost: kind.cost.into(),
                hit_points: u.hit_points.into(),
                armor: kind.armor,
            }
        });
        let structures = self.enemy_structures().map(|s| Prey {
            id: s.id,
            at: s.area.centre(),
            cost: self.rules.structures[s.kind].cost.into(),
            hit_points: s.hit_points.into(),
            armor: Armor::Building,
        });
        let landmarks = self.enemy_landmarks().map(|l| Prey {
            id: l.id,
            at: l.area.centre(),
            cost: self.rules.landmarks[l.kind].cost.into(),
            hit_points: l.hit_points.into(),
            armor: Armor::Building,
        });
        units.chain(structures).chain(landmarks).collect()
    }

    /// Wo bekannte Flugabwehr steht
    fn known_flak(&self) -> Vec<Vec2> {
        let units = self.enemy_units();
        let units = units.filter(|u| self.role(u) == Role::AirDefence);
        let posts = self.enemy_structures().filter(|s| {
            let armament = self.rules.structures[s.kind].armament;
            armament == Some(Role::AirDefence)
        });
        let units = units.map(|u| u.pos);
        units.chain(posts.map(|s| s.area.centre())).collect()
    }

    /// Bewaffnetes Fluggerät des Gegners, das der eigenen Truppe oder Basis zu nahe kommt
    fn airborne_threat(&self) -> Option<EntityId> {
        let foreign = self.view.units().filter(|u| self.view.is_foe(u.owner));
        let flying = foreign.filter(|u| {
            let is_worthy =
                self.rules.units[u.kind].weapon.is_some() || self.role(u) == Role::CargoPlane;
            is_worthy && self.view.is_aloft(u)
        });
        let army = self.army();
        let structures = self.structures(|_| true);
        let is_near = |at: Vec2| {
            army.iter().any(|u| u.pos.is_within(at, COVER_RADIUS))
                || structures
                    .iter()
                    .any(|s| s.area.is_within(at, COVER_RADIUS))
        };
        flying
            .filter(|u| is_near(u.pos))
            .min_by_key(|u| ((u.pos - self.home).length_sq_raw(), u.id))
            .map(|u| u.id)
    }
}
