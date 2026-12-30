// SPDX-License-Identifier: GPL-3.0-or-later
//! Störangriffe: Ein kleiner, schneller Trupp jagt dem Gegner den Nachschub ab und weicht jedem aus, der sich
//! wehrt.

use serde::{Deserialize, Serialize};

use super::{Turn, is_idle};
use crate::map::Area;
use crate::num::{Fx, Vec2};
use crate::rules::{Role, StructureType};
use crate::world::{Command, EntityId, Order, TICKS_PER_SECOND, Unit};

/// Nach einem Störangriff ist so lange Ruhe.
const PAUSE: u32 = 150 * TICKS_PER_SECOND;
/// Findet er nichts oder kommt nicht an, kehrt der Trupp um.
const LONGEST: u32 = 150 * TICKS_PER_SECOND;
/// So viele Einheiten bleiben mindestens daheim.
const GUARD: usize = 2;
/// So nah am Ziel sucht er nach Beute.
const HUNT: Fx = Fx::const_from_int(70);
/// So viele Verteidiger um das Ziel oder um sich herum lassen ihn umkehren, in Prozent des eigenen Werts.
const TOO_MANY: u64 = 90;
/// Für einen Transporter in Reichweite wagt er mehr.
const WORTH_IT: u64 = 180;
const WATCH: Fx = Fx::const_from_int(120);

/// Ein Trupp, der gerade Nachschub jagt
#[derive(Clone, Debug, Serialize, Deserialize)]
pub(super) struct Raid {
    pub(super) units: Vec<EntityId>,
    goal: Vec2,
    until: u32,
}

/// Wovon der Gegner lebt
fn feeds(structure: &StructureType) -> bool {
    structure.takes_supplies || structure.well.is_some() || structure.airdrop.is_some()
}

impl<'a> Turn<'a> {
    /// Führt den laufenden Störangriff und beginnt den nächsten, sobald `next` erreicht ist.
    pub(super) fn raid(
        &mut self,
        raid: Option<Raid>,
        next: &mut u32,
        reserve: &mut Vec<&'a Unit>,
    ) -> Option<Raid> {
        let now = self.view.tick();
        if let Some(mut raid) = raid {
            let goes_on = self.press(&mut raid);
            if !goes_on {
                *next = now + PAUSE;
            }
            return goes_on.then_some(raid);
        }
        let is_early = now < self.style.peace / 2 || self.view.is_truce();
        if self.style.raiders == 0 || now < *next || is_early {
            return None;
        }
        let mut team: Vec<&Unit> = reserve
            .iter()
            .copied()
            .filter(|u| self.is_quick(u))
            .collect();
        if team.len() < self.style.raiders || reserve.len() < self.style.raiders + GUARD {
            return None;
        }
        team.sort_by_key(|u| (self.role(u) != Role::AttackHelicopter, u.id));
        team.truncate(self.style.raiders);
        let goal = self.easy_prey(&team)?;
        let units: Vec<EntityId> = team.iter().map(|u| u.id).collect();
        reserve.retain(|u| !units.contains(&u.id));
        self.order_move(units.clone(), goal, false);
        let until = now + LONGEST;
        Some(Raid { units, goal, until })
    }

    /// Macht mit einem Störangriff weiter. Liefert, ob er noch läuft.
    fn press(&mut self, raid: &mut Raid) -> bool {
        let own = self.units.iter().copied();
        let team: Vec<&Unit> = own.filter(|u| raid.units.contains(&u.id)).collect();
        let Some(first) = team.first() else {
            return false;
        };
        let worth: u64 = team.iter().map(|u| self.worth(u)).sum();
        let truck = self.truck_near(first.pos);
        let limit = if truck.is_some() { WORTH_IT } else { TOO_MANY };
        let is_caught = self.opposition(first.pos, WATCH) * 100 > worth * limit;
        if is_caught || self.view.tick() >= raid.until || !self.can_grow() {
            let home = self.gathering_place;
            self.order_move(raid.units.clone(), home, false);
            return false;
        }
        let near: Vec<&Unit> = team
            .iter()
            .copied()
            .filter(|u| u.pos.is_within(raid.goal, HUNT))
            .collect();
        let late = team
            .iter()
            .filter(|u| !near.iter().any(|n| n.id == u.id) && is_idle(u));
        self.order_move(late.map(|u| u.id).collect(), raid.goal, false);
        // Einen Transporter nimmt er auch unterwegs mit.
        let (hunters, prey) = match truck {
            Some(truck) => (team.clone(), Some(truck)),
            None if near.is_empty() => return true,
            None => {
                let source = self.source_near(near[0].pos);
                (near, source)
            }
        };
        let Some(prey) = prey else {
            // Hier ist nichts zu holen.
            let next = self.easy_prey(&team).filter(|goal| *goal != raid.goal);
            if let Some(goal) = next {
                raid.goal = goal;
                self.order_move(raid.units.clone(), goal, false);
                return true;
            }
            let home = self.gathering_place;
            self.order_move(raid.units.clone(), home, false);
            return false;
        };
        let is_on_it =
            |u: &&&Unit| matches!(u.order, Order::Attack { target, .. } if target == prey);
        let units: Vec<EntityId> = hunters
            .iter()
            .filter(|u| !is_on_it(u))
            .map(|u| u.id)
            .collect();
        if !units.is_empty() {
            self.commands.push(Command::Attack {
                units,
                target: prey,
            });
        }
        true
    }

    /// Schnell genug, um wieder wegzukommen?
    fn is_quick(&self, unit: &Unit) -> bool {
        matches!(
            self.role(unit),
            Role::InfantryFightingVehicle | Role::AttackHelicopter
        ) && !self.waits_for_squad(unit)
    }

    fn truck_near(&self, at: Vec2) -> Option<EntityId> {
        let trucks = self.view.units().filter(|u| {
            self.view.is_foe(u.owner)
                && self.role(u) == Role::SupplyTruck
                && u.pos.is_within(at, HUNT)
        });
        let nearest = trucks.min_by_key(|u| ((u.pos - at).length_sq_raw(), u.id));
        nearest.map(|u| u.id)
    }

    /// Bekannte Gebäude, von denen der Gegner lebt, auch besetzte zivile
    fn sources(&self) -> impl Iterator<Item = (EntityId, Area)> {
        let rules = self.rules;
        let structures = self.enemy_structures();
        let structures = structures.filter(move |s| feeds(&rules.structures[s.kind]));
        let landmarks = self.enemy_landmarks();
        let landmarks = landmarks.filter(move |l| rules.landmarks[l.kind].delivery.is_some());
        let structures = structures.map(|s| (s.id, s.area));
        structures.chain(landmarks.map(|l| (l.id, l.area)))
    }

    fn source_near(&self, at: Vec2) -> Option<EntityId> {
        let sources = self.sources().filter(|(_, area)| area.is_within(at, HUNT));
        let nearest = sources.min_by_key(|(id, area)| ((area.centre() - at).length_sq_raw(), *id));
        nearest.map(|(id, _)| id)
    }

    /// Nachschubquelle des Gegners, die am schlechtesten bewacht ist. Kennt er noch keine, sucht er an den Lagern
    /// auf der Seite des Gegners und zuletzt dort, wo dieser begann.
    fn easy_prey(&self, team: &[&Unit]) -> Option<Vec2> {
        let worth: u64 = team.iter().map(|u| self.worth(u)).sum();
        if self.sources().next().is_none() {
            let foe = self.enemy_start();
            let depots = self.view.depots().iter().map(|d| d.area.centre());
            let theirs = depots.filter(|at| {
                (*at - foe).length_sq_raw() < (*at - self.home).length_sq_raw()
                    && !self.view.sees(*at)
            });
            let nearest = theirs.min_by_key(|at| ((*at - foe).length_sq_raw(), self.tie(*at)));
            return Some(nearest.unwrap_or(foe));
        }
        let open = self.sources().map(|(id, area)| {
            let at = area.centre();
            (self.opposition(at, WATCH), at, id)
        });
        open.filter(|(guard, ..)| guard * 100 < worth * TOO_MANY)
            .min_by_key(|(guard, at, id)| (*guard, (*at - self.home).length_sq_raw(), *id))
            .map(|(_, at, _)| at)
    }
}
