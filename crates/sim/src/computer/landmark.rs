// SPDX-License-Identifier: GPL-3.0-or-later
//! Zivile Gebäude, die der Computergegner mit einzelnen Trupps besetzen lässt.

use super::{Turn, is_idle};
use crate::map::Gait;
use crate::num::Vec2;
use crate::world::{CLAIM_RADIUS, Command, Landmark, Unit};

impl<'a> Turn<'a> {
    /// Gibt es Gebäude, die noch niemand hält?
    pub(super) fn has_open_landmarks(&self) -> bool {
        self.view.landmarks().iter().any(|l| l.holder.is_none())
    }

    /// Schickt aus der Reserve je einen Trupp zu Gebäuden, die ihm noch fehlen. Wer unterwegs ist,
    /// gehört so lange nicht mehr zur Reserve.
    pub(super) fn occupy(&mut self, reserve: &mut Vec<&'a Unit>) {
        let distance = |at: Vec2| (at - self.home).length_sq_raw();
        let all = self.view.landmarks().iter();
        let mut goals: Vec<&Landmark> = all
            .filter(|l| l.holder.is_none_or(|p| self.view.is_foe(p)))
            .collect();
        let held = self.view.landmarks().len() - goals.len();
        goals.sort_by_key(|l| (distance(l.area.centre()), l.id));
        goals.retain(|l| {
            let at = l.area.centre();
            !self.is_dangerous(at) && !self.is_near_enemy(at)
        });
        goals.truncate(self.style.landmarks.saturating_sub(held));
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
}
