// SPDX-License-Identifier: GPL-3.0-or-later
//! Zivile Gebäude, die der Computergegner mit einzelnen Trupps besetzen lässt, ausbessert und wieder aufbaut.

use super::{EXPANSION_RESERVE, Turn, is_idle};
use crate::map::Gait;
use crate::num::Vec2;
use crate::world::{CLAIM_RADIUS, Command, Landmark, Order, Unit};

impl<'a> Turn<'a> {
    /// Gibt es Gebäude, die noch niemand hält?
    pub(super) fn has_open_landmarks(&self) -> bool {
        let mut standing = self.view.landmarks().iter().filter(|l| l.ruin.is_none());
        standing.any(|l| l.holder.is_none())
    }

    /// Schickt aus der Reserve je einen Trupp zu Gebäuden, die ihm noch fehlen. Wer unterwegs ist,
    /// gehört so lange nicht mehr zur Reserve.
    pub(super) fn occupy(&mut self, reserve: &mut Vec<&'a Unit>) {
        let distance = |at: Vec2| (at - self.home).length_sq_raw();
        let all = self.view.landmarks().iter().filter(|l| l.ruin.is_none());
        let (mut goals, held): (Vec<&Landmark>, Vec<&Landmark>) =
            all.partition(|l| l.holder.is_none_or(|p| self.view.is_foe(p)));
        goals.sort_by_key(|l| (distance(l.area.centre()), l.id));
        goals.retain(|l| {
            let at = l.area.centre();
            !self.is_dangerous(at) && !self.is_near_enemy(at)
        });
        goals.truncate(self.style.landmarks.saturating_sub(held.len()));
        for goal in goals {
            let walks = |u: &Unit| self.rules.units[u.kind].gait() == Gait::Walking;
            let is_sent = |u: &Unit| goal.area.is_within(u.destination(), CLAIM_RADIUS);
            if reserve.iter().any(|u| walks(u) && is_sent(u)) {
                reserve.retain(|u| !walks(u) || !is_sent(u));
                continue;
            }
            let at = goal.area.centre();
            let squads = reserve.iter().filter(|u| walks(u) && is_idle(u));
            let nearest = squads.min_by_key(|u| ((u.pos - at).length_sq_raw(), u.id));
            let Some(squad) = nearest.copied() else {
                break;
            };
            reserve.retain(|u| u.id != squad.id);
            self.commands.push(Command::Move {
                units: vec![squad.id],
                to: goal.approach(squad.pos),
                attack: false,
            });
        }
    }

    /// Zivile Gebäude des Gegners, die sich zerstören lassen, soweit bekannt
    pub(super) fn enemy_landmarks(&self) -> impl Iterator<Item = &'a Landmark> {
        let all = self.view.landmarks().iter();
        all.filter(|l| {
            let is_standing = l.ruin.is_none() && l.hit_points > 0;
            is_standing && l.holder.is_some_and(|p| self.view.is_foe(p))
        })
    }

    /// Lässt einen untätigen Pionier das nächste eigene ausbessern oder eine Ruine auf seiner Seite wieder
    /// aufbauen, wenn er danach noch genug Nachschub hat.
    pub(super) fn mend_landmarks(&mut self, free: &mut Vec<&'a Unit>) {
        let is_served = |l: &Landmark| {
            let mut units = self.units.iter();
            units.any(|u| matches!(u.order, Order::Work { structure, .. } if structure == l.id))
        };
        let all = self.view.landmarks();
        if self.style.landmarks == 0 || all.iter().any(is_served) {
            return;
        }
        let held = all.iter().filter(|l| l.holder == Some(self.player)).count();
        let (home, foe) = (self.home, self.enemy_start());
        let cost = |l: &Landmark| match l.ruin {
            Some(ruin) if ruin.rebuilt.is_none() => self.rules.landmarks[l.kind].cost,
            _ => 0,
        };
        let is_wanted = |l: &&Landmark| {
            let at = l.area.centre();
            let is_worth_it = match l.ruin {
                None => l.holder == Some(self.player) && l.needs_work(self.rules),
                Some(ruin) => {
                    held < self.style.landmarks
                        && ruin.fire == 0
                        && (at - home).length_sq_raw() < (at - foe).length_sq_raw()
                        && (cost(l) == 0 || self.supplies >= cost(l) + EXPANSION_RESERVE)
                }
            };
            is_worth_it && !self.is_dangerous(at) && !self.is_near_enemy(at)
        };
        let wanted = all.iter().filter(is_wanted);
        let nearest = wanted.min_by_key(|l| ((l.area.centre() - home).length_sq_raw(), l.id));
        let Some(goal) = nearest else {
            return;
        };
        let at = goal.area.centre();
        let engineers = (0..free.len()).filter(|i| is_idle(free[*i]));
        let engineer = engineers.min_by_key(|i| ((free[*i].pos - at).length_sq_raw(), free[*i].id));
        if let Some(index) = engineer {
            self.supplies -= cost(goal);
            self.commands.push(Command::Work {
                units: vec![free.remove(index).id],
                structure: goal.id,
            });
        }
    }
}
