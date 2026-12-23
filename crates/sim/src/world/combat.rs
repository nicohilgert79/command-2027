// SPDX-License-Identifier: GPL-3.0-or-later
//! Zielen, Schießen, Schaden.

use super::{
    Contact, EntityId, Event, Order, Place, PlayerId, Projectile, Route, Unit, World, find,
};
use crate::num::{Angle, Fx, Vec2};
use crate::rules::{Armor, Rules, WeaponType};

const AIM_TOLERANCE: u32 = Angle::from_degrees(2).0;
const SCAN_INTERVAL: u32 = 5;
/// Untätige Einheiten in diesem Umkreis kommen Beschossenen zu Hilfe.
const HELP_RADIUS: Fx = Fx::const_from_int(60);

impl World {
    pub(super) fn attack_group(&mut self, player: PlayerId, ids: &[EntityId], target: EntityId) {
        // Angreifen lässt sich nur, was der Spieler sieht oder als Gebäude in Erinnerung hat.
        let sight = self.sight_of(player);
        let unit = self.unit(target).filter(|u| u.owner != player);
        if !unit.is_some_and(|u| sight.sees(u.pos)) && !sight.knows_structure(target) {
            return;
        }
        for index in self.owned(player, ids) {
            if self.rules.weapon_of(&self.units[index]).is_some() {
                self.units[index].attack(target);
            }
        }
    }

    pub(super) fn choose_targets(&mut self, contacts: &[Contact]) {
        for unit in &mut self.units {
            let Some(weapon) = self.rules.weapon_of(unit) else {
                continue;
            };
            if let Order::Attack { target, route } = &mut unit.order {
                let sight = &self.sights[usize::from(unit.owner.0)];
                if sight.place_of(contacts, *target).is_some() {
                    unit.target = Some(*target);
                    continue;
                }
                unit.order = if find(contacts, *target).is_some() {
                    // Aus den Augen verloren: dorthin, wo es zuletzt war, und bekämpfen, was da ist
                    let path = std::mem::take(&mut route.path);
                    Order::Move { path, attack: true }
                } else {
                    Order::Idle
                };
            }
            let in_range = |c: &Contact| c.place.is_within(unit.pos, weapon.range);
            let current = unit.target.and_then(|id| find(contacts, id));
            // Fahrzeuge schießen zurück, Gebäude laufen nicht weg.
            if current.is_some_and(|c| in_range(c) && matches!(c.place, Place::Point(_))) {
                continue;
            }
            let lost = unit.target.is_some() && !current.is_some_and(in_range);
            // Reihum suchen, damit nicht alle im selben Tick rechnen.
            if lost || (self.tick + unit.id.0).is_multiple_of(SCAN_INTERVAL) {
                unit.target = contacts
                    .iter()
                    .filter(|c| c.owner != unit.owner && in_range(c))
                    .min_by_key(|c| {
                        let distance = c.place.aim_point(unit.pos) - unit.pos;
                        let is_building = matches!(c.place, Place::Area(_));
                        (is_building, distance.length_sq_raw(), c.id)
                    })
                    .map(|c| c.id);
            }
        }
    }

    pub(super) fn fire(&mut self) {
        let contacts = self.contacts();
        for unit in &mut self.units {
            let Some(weapon_index) = self.rules.units[unit.kind].weapon else {
                unit.turret = unit.heading;
                continue;
            };
            let weapon = &self.rules.weapons[weapon_index];
            unit.reload = unit.reload.saturating_sub(1);
            let Some(target) = unit.target.and_then(|id| find(&contacts, id)) else {
                unit.turret
                    .turn_towards(unit.heading, weapon.turret_turn / 2);
                unit.burst_left = 0;
                continue;
            };
            let aim = target.place.aim_point(unit.pos);
            let flight = flight_ticks(aim - unit.pos, weapon);
            let aim = aim + target.velocity * Fx::from_num(flight);
            let off = unit
                .turret
                .turn_towards((aim - unit.pos).angle(), weapon.turret_turn);
            let in_range = target.place.is_within(unit.pos, weapon.range);
            if off > AIM_TOLERANCE || unit.reload > 0 || !in_range {
                continue;
            }

            let distance = (aim - unit.pos).length();
            let scatter = weapon.scatter * distance / weapon.range * self.rng.fraction();
            let impact = aim + self.rng.angle().unit() * scatter;
            let muzzle = unit.pos + unit.turret.unit() * self.rules.units[unit.kind].radius;
            let ticks_left = flight_ticks(impact - muzzle, weapon);
            self.projectiles.push(Projectile {
                owner: unit.owner,
                shooter: unit.id,
                weapon: weapon_index,
                pos: muzzle,
                velocity: (impact - muzzle) / Fx::from_num(ticks_left),
                ticks_left,
            });
            self.events.push(Event::Fired {
                unit: unit.id,
                weapon: weapon_index,
                direction: unit.turret,
            });
            if unit.burst_left == 0 {
                unit.burst_left = weapon.burst;
            }
            unit.burst_left -= 1;
            unit.reload = if unit.burst_left > 0 {
                weapon.burst_interval
            } else {
                weapon.reload
            };
        }
    }

    pub(super) fn fly(&mut self) {
        let mut projectiles = std::mem::take(&mut self.projectiles);
        projectiles.retain_mut(|shell| {
            shell.pos += shell.velocity;
            shell.ticks_left -= 1;
            if shell.ticks_left == 0 {
                self.explode(shell);
            }
            shell.ticks_left > 0
        });
        self.projectiles = projectiles;
    }

    fn explode(&mut self, shell: &Projectile) {
        let rules = &self.rules;
        let weapon = &rules.weapons[shell.weapon];
        let unit = self
            .units
            .iter_mut()
            .filter(|u| u.owner != shell.owner)
            .filter(|u| u.pos.is_within(shell.pos, rules.units[u.kind].radius))
            .min_by_key(|u| ((u.pos - shell.pos).length_sq_raw(), u.id));
        let hit = if let Some(unit) = unit {
            unit.hit_points -= rules.damage_against(weapon, rules.units[unit.kind].armor);
            Some((unit.id, unit.owner))
        } else {
            let structure = self
                .structures
                .iter_mut()
                .find(|s| s.owner != shell.owner && s.area.contains(shell.pos));
            structure.map(|structure| {
                structure.hit_points -= rules.damage_against(weapon, Armor::Building);
                (structure.id, structure.owner)
            })
        };
        self.events.push(Event::Impact {
            pos: shell.pos,
            weapon: shell.weapon,
            hit: hit.map(|(id, _)| id),
        });
        if let Some((_, owner)) = hit {
            self.call_for_help(owner, shell);
        }
    }

    /// Wer untätig in der Nähe steht, greift den Schützen an, auch außer Reichweite. Ist der nicht
    /// zu sehen, geht es dorthin, wo sein Geschoss eingeschlagen ist.
    fn call_for_help(&mut self, owner: PlayerId, shell: &Projectile) {
        let Some(shooter) = self.unit(shell.shooter).map(|u| u.pos) else {
            return;
        };
        let is_visible = self.sight_of(owner).sees(shooter);
        for unit in &mut self.units {
            if unit.owner == owner
                && matches!(unit.order, Order::Idle)
                && unit.target.is_none()
                && self.rules.units[unit.kind].weapon.is_some()
                && unit.pos.is_within(shell.pos, HELP_RADIUS)
            {
                if is_visible {
                    unit.attack(shell.shooter);
                } else {
                    unit.drive_to(&self.map, shell.pos, true);
                }
            }
        }
    }

    pub(super) fn remove_destroyed(&mut self) {
        let events = &mut self.events;
        self.units.retain(|u| {
            if u.hit_points <= 0 {
                events.push(Event::Destroyed {
                    id: u.id,
                    owner: u.owner,
                    pos: u.pos,
                });
            }
            u.hit_points > 0
        });
        let map = &mut self.map;
        self.structures.retain(|s| {
            if s.hit_points <= 0 {
                map.set_occupied(s.area, false);
                events.push(Event::Destroyed {
                    id: s.id,
                    owner: s.owner,
                    pos: s.area.centre(),
                });
            }
            s.hit_points > 0
        });
    }
}

impl Rules {
    fn weapon_of(&self, unit: &Unit) -> Option<&WeaponType> {
        self.units[unit.kind].weapon.map(|w| &self.weapons[w])
    }

    /// Reichweite der Waffe, 0 ohne Waffe.
    pub(super) fn range_of(&self, unit: &Unit) -> Fx {
        self.weapon_of(unit).map_or(Fx::ZERO, |w| w.range)
    }
}

impl Unit {
    fn attack(&mut self, target: EntityId) {
        self.order = Order::Attack {
            target,
            route: Route::default(),
        };
        self.stuck = 0;
    }
}

fn flight_ticks(way: Vec2, weapon: &WeaponType) -> u32 {
    (way.length() / weapon.projectile_speed)
        .ceil()
        .to_num::<u32>()
        .max(1)
}
