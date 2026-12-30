// SPDX-License-Identifier: GPL-3.0-or-later
//! Stellungskampf des Computergegners: Bunker, Gräben, Sperren und Minen auf der Seite des Gegners,
//! Trupps darin und Trupps, die im Schützenpanzer mit angreifen.

use super::{EXPANSION_RESERVE, Turn, is_idle};
use crate::map::Gait;
use crate::num::{Fx, Vec2};
use crate::rules::{Form, StructureType};
use crate::world::{Command, EntityId, Order, Structure, Unit};

/// So weit vor dem Sammelplatz verläuft der Graben, und so weit reicht er nach beiden Seiten.
const TRENCH_AHEAD: i32 = 12;
const TRENCH_HALF: i32 = 20;
/// Die Sperren stehen davor und lassen in der Mitte eine Gasse für die eigenen Fahrzeuge.
const BARRIER_AHEAD: i32 = 30;
const BARRIER_FROM: i32 = 16;
const BARRIER_TO: i32 = 32;
/// Das erste Minenfeld liegt so weit vor dem Sammelplatz am Weg zum Gegner, jedes weitere noch
/// einmal so viel weiter draußen.
const FIRST_MINES: i32 = 48;
const MINES_APART: i32 = 26;
/// Passt eine Linie nicht ins Gelände, versucht er es so viele Meter weiter vorn und zur Seite.
const SHIFTS: [(i32, i32); 7] = [
    (0, 0),
    (0, 16),
    (0, -16),
    (10, 0),
    (-10, 0),
    (0, 32),
    (0, -32),
];
/// So viel Nachschub muss nach dem Bau einer Stellung noch übrig sein.
const RESERVE: u32 = EXPANSION_RESERVE / 2;
/// Für eine Linie rodet er höchstens so viele Waldfelder.
const MOST_FELLED: u32 = 6;
/// Bekannte Minen in diesem Umkreis um die Basis lässt er räumen.
const CLEARING_RADIUS: Fx = Fx::const_from_int(180);
/// So weit läuft ein Trupp, um mitzufahren.
const BOARDING_RADIUS: Fx = Fx::const_from_int(50);
/// Kommt ein Gegner so nahe, steigen alle aus.
const DISMOUNT_RADIUS: Fx = Fx::const_from_int(62);
/// So nahe reicht ein Graben, der in einen Bunker mündet.
const JOINED: Fx = Fx::const_from_int(7);
/// Längster Stich vom Graben zu einem Bunker
const LONGEST_SAP: Fx = Fx::const_from_int(60);
/// Meter Graben je Trupp
const TRENCH_ROOM: usize = 8;

impl<'a> Turn<'a> {
    pub(super) fn own_works(&self, form: Form) -> impl Iterator<Item = &'a Structure> {
        let structures = self.view.structures();
        structures.filter(move |s| s.owner == self.player && s.form == form)
    }

    pub(super) fn work_kind(&self, form: Form) -> Option<usize> {
        self.rules.structures.iter().position(|s| s.form == form)
    }

    /// Baut die Front aus, sobald die Truppe groß genug ist.
    pub(super) fn dig_in(&mut self) -> Option<()> {
        let strength = self.strength(self.army().into_iter());
        let front = self.gathering_place();
        let is_bunker = |t: &StructureType| t.garrison > 0;
        let bunkers = self.structures(is_bunker).len();
        if bunkers < self.style.bunkers && strength >= 5 + 5 * bunkers {
            self.build_with_power(is_bunker, front, RESERVE)?;
        }
        let way = front - self.home;
        let length = way.length();
        if self.style.bunkers == 0 || length == 0 {
            return Some(());
        }
        // Zu welcher Seite er zuerst ausweicht, ist ausgelost, sonst hinge es davon ab, ob ein Startplatz
        // gespiegelt liegt.
        let side = if self.luck & 4 == 0 { 1 } else { -1 };
        let at = move |ahead: i32, aside: i32| {
            let aside = aside * side;
            let ahead = way * Fx::from_num(ahead) / length;
            front + ahead + way.perp() * Fx::from_num(aside) / length
        };
        if strength >= 5 {
            let lines = SHIFTS.map(|(ahead, aside)| {
                let ahead = TRENCH_AHEAD + ahead;
                vec![(
                    at(ahead, aside - TRENCH_HALF),
                    at(ahead, aside + TRENCH_HALF),
                )]
            });
            self.draw(Form::Trench, lines);
            self.join_bunkers();
        }
        if strength >= 9 {
            let lines = SHIFTS.map(|(ahead, aside)| {
                let side = |from: i32, to: i32| {
                    let ahead = BARRIER_AHEAD + ahead;
                    (at(ahead, aside + from), at(ahead, aside + to))
                };
                let left = side(-BARRIER_TO, -BARRIER_FROM);
                vec![left, side(BARRIER_FROM, BARRIER_TO)]
            });
            self.draw(Form::Barrier, lines);
        }
        let mines = self.own_works(Form::Minefield).count();
        if mines < self.style.minefields && strength >= 6 + 3 * mines {
            self.lay_mines(mines as i32)?;
        }
        if strength >= 7 {
            self.set_decoys(at)?;
        }
        Some(())
    }

    /// Zieht die Linien, die am besten ins Gelände passen, falls es von der Art noch keine gibt.
    fn draw<const N: usize>(&mut self, form: Form, choices: [Vec<(Vec2, Vec2)>; N]) {
        let Some(kind) = self.work_kind(form) else {
            return;
        };
        if self.own_works(form).next().is_some() {
            return;
        }
        if self.supplies < RESERVE * 2 || self.engineers.is_empty() {
            return;
        }
        let fits = |(from, to): &(Vec2, Vec2)| {
            let plan = self.view.plan_line(kind, *from, *to).ok();
            plan.map_or(0, |plan| {
                let pieces = plan.pieces.iter();
                let possible = pieces.filter(|p| p.problem.is_none()).count() * 100;
                (possible / plan.pieces.len().max(1)).saturating_sub(plan.trees as usize * 10)
            })
        };
        let score = |lines: &Vec<(Vec2, Vec2)>| lines.iter().map(fits).sum::<usize>();
        // Bei gleicher Eignung zählt die frühere, also die näher am Wunschort.
        let scored = choices.into_iter().enumerate();
        let scored = scored.map(|(i, lines)| (score(&lines), std::cmp::Reverse(i), lines));
        let Some((_, _, lines)) = scored.max_by_key(|(score, order, _)| (*score, *order)) else {
            return;
        };
        for (from, to) in &lines {
            let Ok(plan) = self.view.plan_line(kind, *from, *to) else {
                return;
            };
            let is_affordable = self.supplies >= plan.cost + RESERVE;
            let is_wooded = plan.trees > MOST_FELLED;
            if plan.cost == 0 || is_wooded || !is_affordable || self.is_dangerous(*from) {
                continue;
            }
            let Some(engineer) = self.engineers.pop() else {
                return;
            };
            self.supplies -= plan.cost;
            self.commands.push(Command::Fortify {
                units: vec![engineer],
                kind,
                from: *from,
                to: *to,
            });
        }
    }

    /// Zieht vom fertigen Graben einen Stich zu jedem Bunker, der nahe genug steht.
    fn join_bunkers(&mut self) {
        let Some(kind) = self.work_kind(Form::Trench) else {
            return;
        };
        let trenches = self.own_works(Form::Trench);
        let legs: Vec<_> = trenches
            .filter(|s| s.is_complete(self.rules))
            .filter_map(|s| s.leg)
            .collect();
        for bunker in self.structures(|t| t.garrison > 0) {
            let gap = |at: Vec2| (bunker.area.nearest_point(at) - at).length_sq_raw();
            let ends = legs.iter().flat_map(|l| [l.from, l.to]);
            let Some(end) = ends.min_by_key(|at| (gap(*at), at.x, at.y)) else {
                return;
            };
            let is_joined = bunker.area.is_within(end, JOINED);
            if is_joined || !bunker.area.is_within(end, LONGEST_SAP) || self.supplies < RESERVE {
                continue;
            }
            let to = bunker.area.nearest_point(end);
            let Ok(plan) = self.view.plan_line(kind, end, to) else {
                continue;
            };
            // Ein Stich, der nicht durchkommt, nützt nichts.
            if plan.cost == 0 || plan.pieces.iter().any(|p| p.problem.is_some()) {
                continue;
            }
            let Some(engineer) = self.engineers.pop() else {
                return;
            };
            self.supplies = self.supplies.saturating_sub(plan.cost);
            self.commands.push(Command::Fortify {
                units: vec![engineer],
                kind,
                from: end,
                to,
            });
        }
    }

    /// Vermint den Weg, auf dem der Gegner vermutlich kommt.
    fn lay_mines(&mut self, index: i32) -> Option<()> {
        let Some(kind) = self.work_kind(Form::Minefield) else {
            return Some(());
        };
        let enemy = self.enemy_direction();
        let front = self.gathering_place();
        let path = self.view.find_path(front, enemy);
        let distance = Fx::from_num(FIRST_MINES + index * MINES_APART);
        let Some(at) = along(front, &path, distance) else {
            return Some(());
        };
        let is_blocked = |s: &Structure| s.area.is_within(at, Fx::from_num(MINES_APART / 2));
        let is_mined = self.own_works(Form::Minefield).any(is_blocked);
        let cost = self.rules.structures[kind].cost;
        if is_mined || self.is_dangerous(at) || self.supplies < cost + RESERVE {
            return Some(());
        }
        self.build(|t| t.form == Form::Minefield, at, |_| Fx::ZERO)
    }

    /// Verwaiste Baustellen im Feld und bekannte Minen des Gegners. `busy` sind Bauwerke, an denen
    /// schon jemand arbeitet, `free` die Pioniere ohne Auftrag.
    pub(super) fn work_in_the_field(&mut self, busy: &[EntityId], free: &mut Vec<&'a Unit>) {
        let forms = [Form::Trench, Form::Barrier, Form::Minefield, Form::Decoy];
        let sites = forms.into_iter().flat_map(|form| self.own_works(form));
        let sites: Vec<&Structure> = sites.filter(|s| !s.is_complete(self.rules)).collect();
        let is_served = |s: &&Structure| busy.contains(&s.id);
        let site = sites.first().filter(|_| !sites.iter().any(is_served));
        let mines = self.view.structures().find(|s| {
            self.view.is_foe(s.owner)
                && s.form == Form::Minefield
                && s.area.is_within(self.home, CLEARING_RADIUS)
                && !busy.contains(&s.id)
        });
        for target in site.copied().into_iter().chain(mines) {
            let at = target.area.centre();
            if self.is_dangerous(at) {
                continue;
            }
            let nearest = (0..free.len())
                .filter(|i| is_idle(free[*i]))
                .min_by_key(|i| ((free[*i].pos - at).length_sq_raw(), free[*i].id));
            if let Some(index) = nearest {
                self.commands.push(Command::Work {
                    units: vec![free.remove(index).id],
                    structure: target.id,
                });
            }
        }
    }

    pub(super) fn walks(&self, unit: &Unit) -> bool {
        self.rules.units[unit.kind].gait() == Gait::Walking
    }

    /// Besetzt leere Bunker und den Graben mit Trupps aus der Reserve.
    pub(super) fn man_works(&mut self, reserve: &mut Vec<&'a Unit>) {
        for bunker in self.structures(|t| t.garrison > 0) {
            let is_coming =
                |u: &&Unit| matches!(u.order, Order::Board { carrier, .. } if carrier == bunker.id);
            if !bunker.is_complete(self.rules)
                || self.view.crew_of(bunker.id).next().is_some()
                || self.units.iter().any(is_coming)
            {
                continue;
            }
            let at = bunker.area.centre();
            let squads = reserve.iter().filter(|u| self.walks(u) && is_idle(u));
            let squad = squads.min_by_key(|u| ((u.pos - at).length_sq_raw(), u.id));
            if let Some(squad) = squad.map(|u| u.id) {
                reserve.retain(|u| u.id != squad);
                self.commands.push(Command::Board {
                    units: vec![squad],
                    carrier: bunker.id,
                });
            }
        }
        reserve.retain(|u| !matches!(u.order, Order::Board { .. }));

        let trenches = self.own_works(Form::Trench);
        let legs: Vec<_> = trenches
            .filter(|s| s.is_complete(self.rules))
            .filter_map(|s| s.leg)
            .collect();
        let Some(middle) = legs.get(legs.len() / 2) else {
            return;
        };
        let length: Fx = legs.iter().map(|l| (l.to - l.from).length()).sum();
        let room = length.to_num::<i64>() as usize / TRENCH_ROOM;
        let is_there = |u: &&Unit| self.view.has_trench(u.destination());
        let squads = reserve.iter().copied().filter(|u| self.walks(u));
        let (there, others): (Vec<&Unit>, Vec<&Unit>) = squads.partition(is_there);
        let more = room.saturating_sub(there.len());
        let others = others.into_iter().filter(|u| is_idle(u)).take(more);
        let units: Vec<EntityId> = others.map(|u| u.id).collect();
        reserve.retain(|u| !units.contains(&u.id) && !there.iter().any(|t| t.id == u.id));
        self.order_move(units, middle.from, false);
    }

    /// Zu Beginn eines Angriffs steigt in jeden Schützenpanzer ein Trupp aus der Nähe.
    pub(super) fn mount(&mut self, wave: &[&'a Unit]) {
        if !self.style.carries {
            return;
        }
        let mut squads: Vec<&Unit> = wave.iter().copied().filter(|u| self.walks(u)).collect();
        for vehicle in wave.iter().filter(|u| self.rules.units[u.kind].seats > 0) {
            let near = (0..squads.len())
                .filter(|i| squads[*i].pos.is_within(vehicle.pos, BOARDING_RADIUS))
                .min_by_key(|i| {
                    (
                        (squads[*i].pos - vehicle.pos).length_sq_raw(),
                        squads[*i].id,
                    )
                });
            if let Some(index) = near {
                self.commands.push(Command::Board {
                    units: vec![squads.remove(index).id],
                    carrier: vehicle.id,
                });
            }
        }
    }

    /// Wartet das Fahrzeug noch auf einen Trupp, der gerade einsteigt?
    pub(super) fn waits_for_squad(&self, vehicle: &Unit) -> bool {
        let boards =
            |u: &&Unit| matches!(u.order, Order::Board { carrier, .. } if carrier == vehicle.id);
        self.units.iter().any(boards)
    }

    /// Setzt die Trupps ab, wenn es ernst wird oder ihr Fahrzeug umkehrt.
    pub(super) fn dismount(&mut self, attackers: &[EntityId]) {
        let carriers = self
            .units
            .iter()
            .filter(|u| self.view.crew_of(u.id).next().is_some());
        let is_near = |u: &&&Unit| {
            let foes = self.enemy_units().map(|e| e.pos);
            let mut places = foes.chain(self.enemy_structures().map(|s| s.area.centre()));
            !attackers.contains(&u.id) || places.any(|p| p.is_within(u.pos, DISMOUNT_RADIUS))
        };
        let carriers: Vec<EntityId> = carriers.filter(is_near).map(|u| u.id).collect();
        let unload = carriers.into_iter();
        self.commands
            .extend(unload.map(|carrier| Command::Unload { carrier }));
    }
}

/// Punkt nach so vielen Metern auf dem Weg. Dessen letzter Punkt kommt wie immer zuerst.
fn along(from: Vec2, path: &[Vec2], distance: Fx) -> Option<Vec2> {
    let (mut at, mut rest) = (from, distance);
    for next in path.iter().rev() {
        let way = *next - at;
        let length = way.length();
        if length >= rest && length > 0 {
            return Some(at + way * rest / length);
        }
        rest -= length;
        at = *next;
    }
    None
}
