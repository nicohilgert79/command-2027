// SPDX-License-Identifier: GPL-3.0-or-later
//! Befehle, die über den nächsten Schritt hinausgehen: Dauerbefehle, Wegpunkte, Streifen, Geleit und
//! Rückzug.

use serde::{Deserialize, Serialize};

use std::collections::VecDeque;

use super::{EntityId, Order, PlayerId, Route, Unit, World};
use crate::map::Map;
use crate::num::{Fx, Vec2};
use crate::rules::{Role, UnitType};

/// Kürzere Streifen lohnen nicht.
const SHORTEST_PATROL: Fx = Fx::const_from_int(12);
/// Mehr Aufträge merkt sich niemand.
const MOST_TASKS: usize = 16;

/// Dauerbefehl, der über Aufträge hinweg gilt.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum Habit {
    /// Bessert als Pionier von selbst Gebäude in der Nähe aus.
    Tend,
    /// Verlässt ihren Platz nur auf Befehl, auch wenn nebenan geschossen wird.
    Hold,
    /// Schießt nur auf ausdrücklichen Befehl. So bleibt sie getarnt.
    HoldFire,
}

/// Eingeschaltete Dauerbefehle einer Einheit
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Habits {
    pub tends: bool,
    pub holds: bool,
    pub holds_fire: bool,
}

/// Auftrag, der erst nach dem laufenden an die Reihe kommt
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum Task {
    Move { to: Vec2, attack: bool },
    Attack { target: EntityId },
    Escort { unit: EntityId },
}

/// Alles, was eine Einheit nach ihrem laufenden Auftrag noch vorhat
#[derive(Clone, Debug, Default, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Plan {
    pub(super) tasks: VecDeque<Task>,
    /// Streife: Was erledigt ist, kommt wieder hinten dran.
    pub(super) repeats: bool,
}

impl Plan {
    pub fn tasks(&self) -> impl Iterator<Item = &Task> {
        self.tasks.iter()
    }

    /// Geht die Einheit Streife?
    pub fn repeats(&self) -> bool {
        self.repeats
    }

    fn next(&mut self) -> Option<Task> {
        let task = self.tasks.pop_front()?;
        if self.repeats {
            self.tasks.push_back(task);
        }
        Some(task)
    }
}

impl World {
    pub(super) fn set_habit(
        &mut self,
        player: PlayerId,
        units: &[EntityId],
        habit: Habit,
        on: bool,
    ) {
        for index in self.owned(player, units) {
            let unit = &mut self.units[index];
            let kind = &self.rules.units[unit.kind];
            match habit {
                Habit::Tend => unit.habits.tends = on && kind.role == Role::Engineer,
                Habit::Hold => unit.habits.holds = on,
                Habit::HoldFire => {
                    unit.habits.holds_fire = on;
                    if on && !matches!(unit.order, Order::Attack { .. }) {
                        unit.gun.target = None;
                    }
                }
            }
        }
    }

    /// Vergisst, was die Einheiten noch vorhatten.
    pub(super) fn drop_plans(&mut self, player: PlayerId, units: &[EntityId]) {
        for index in self.owned(player, units) {
            self.units[index].plan = Plan::default();
        }
    }

    /// Hängt einen Auftrag an die vorhandenen an.
    pub(super) fn append(&mut self, player: PlayerId, units: &[EntityId], task: Task) {
        let movers = self.owned(player, units);
        let tasks: Vec<(usize, Task)> = match task {
            Task::Move { to, attack } => {
                let places = self.places(movers, to);
                let tasks = places.into_iter();
                tasks
                    .map(|(index, to)| (index, Task::Move { to, attack }))
                    .collect()
            }
            _ => movers.into_iter().map(|index| (index, task)).collect(),
        };
        for (index, task) in tasks {
            let plan = &mut self.units[index].plan;
            if plan.tasks.len() < MOST_TASKS {
                plan.tasks.push_back(task);
            }
        }
    }

    /// Streife zwischen dem jetzigen Ort und `to`. Wer schon Streife geht, bekommt einen Punkt dazu,
    /// wenn `more` gesetzt ist.
    pub(super) fn patrol(&mut self, player: PlayerId, units: &[EntityId], to: Vec2, more: bool) {
        for (index, to) in self.places(self.owned(player, units), to) {
            let unit = &mut self.units[index];
            let task = |to| Task::Move { to, attack: true };
            if more && unit.plan.repeats {
                if unit.plan.tasks.len() < MOST_TASKS {
                    unit.plan.tasks.push_back(task(to));
                }
            } else if unit.wing.is_some() {
                // Flugzeuge kreisen über dem Ort und kommen nach jedem Laden dorthin zurück.
                unit.plan = Plan {
                    tasks: [task(to)].into(),
                    repeats: true,
                };
                unit.order = Order::Idle;
            } else if !unit.pos.is_within(to, SHORTEST_PATROL) {
                unit.plan = Plan {
                    tasks: [task(to), task(unit.pos)].into(),
                    repeats: true,
                };
                unit.order = Order::Idle;
            }
        }
    }

    /// Begleitet eine eigene oder verbündete Einheit und bekämpft, was ihr zu nahe kommt.
    pub(super) fn escort(&mut self, player: PlayerId, units: &[EntityId], target: EntityId) {
        let is_ally = |i: usize| self.teams.are_allied(self.units[i].owner, player);
        if self.unit_index(target).is_some_and(is_ally) {
            for index in self.owned(player, units) {
                if self.units[index].id != target {
                    self.units[index].order = Order::escort(target);
                }
            }
        }
    }

    /// Schickt jede Einheit dorthin, wo ihr geholfen wird: zur nächsten Werkstatt oder zum nächsten
    /// Lazarett, sonst zur Kommandozentrale oder einem anderen Gebäude.
    pub(super) fn retreat(&mut self, player: PlayerId, units: &[EntityId]) {
        for index in self.owned(player, units) {
            let unit = &self.units[index];
            let kind = &self.rules.units[unit.kind];
            if unit.wing.is_some() {
                // Ohne Auftrag fliegen sie von selbst heim.
                self.units[index].order = Order::Idle;
                continue;
            }
            if kind.needs_pad()
                && let Some(base) = self.nearest_pads(unit)
            {
                self.units[index].land_on(base);
                continue;
            }
            let own = self
                .structures
                .iter()
                .filter(|s| s.owner == player && s.form.is_building());
            let refuge = own.min_by_key(|s| {
                let helps = s
                    .care(&self.rules)
                    .is_some_and(|c| c.patients.include(kind));
                let is_base = self.rules.structures[s.kind]
                    .produces
                    .contains(&Role::Engineer);
                let distance = (s.area.centre() - unit.pos).length_sq_raw();
                (!helps, !is_base, distance, s.id)
            });
            let Some(refuge) = refuge else {
                continue;
            };
            let door = refuge.area.nearest_point(unit.pos);
            let to = self.free_spot(door);
            self.units[index].drive_to(kind, &self.map, to, false);
        }
    }
}

impl Order {
    fn escort(unit: EntityId) -> Self {
        Self::Escort {
            unit,
            route: Route::default(),
        }
    }
}

impl Unit {
    /// Beginnt den nächsten Auftrag, sobald der letzte erledigt ist.
    pub(super) fn take_next_task(&mut self, kind: &UnitType, map: &Map) {
        if !matches!(self.order, Order::Idle) {
            return;
        }
        match self.plan.next() {
            Some(Task::Move { to, attack }) => self.drive_to(kind, map, to, attack),
            Some(Task::Attack { target }) => self.attack(target),
            Some(Task::Escort { unit }) => self.order = Order::escort(unit),
            None => {}
        }
    }

    /// Kommt sie Nachbarn zu Hilfe, die beschossen werden?
    pub(super) fn is_ready_to_help(&self) -> bool {
        matches!(self.order, Order::Idle | Order::Escort { .. })
            && self.gun.target.is_none()
            && self.is_outside()
            && self.is_real()
            && !self.is_low()
            && !self.habits.holds
            && !self.habits.holds_fire
            && !self.plan.repeats
    }

    /// Merkt sich vor einem Einsatz aus eigenem Antrieb, wohin sie danach zurückkehrt.
    pub(super) fn plan_return(&mut self) {
        let task = match self.order {
            Order::Escort { unit, .. } => Task::Escort { unit },
            _ => Task::Move {
                to: self.post.unwrap_or(self.pos),
                attack: true,
            },
        };
        self.plan.tasks.push_front(task);
    }
}
