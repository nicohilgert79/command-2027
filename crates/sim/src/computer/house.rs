// SPDX-License-Identifier: GPL-3.0-or-later
//! Häuser: An der Front verschanzen sich Trupps des Computers darin, und er merkt sich, in welchen der
//! Gegner sitzt.

use std::cmp::Reverse;

use super::{Turn, is_idle};
use crate::num::Fx;
use crate::world::{Command, House, Order, Unit};

/// So weit vom Sammelplatz entfernt lohnt es sich noch, ein Haus zu halten.
const FRONT: Fx = Fx::const_from_int(90);
/// Erst wenn die Front so weit weg ist, zieht die Besatzung ab.
const FAR_BEHIND: Fx = Fx::const_from_int(170);

impl<'a> Turn<'a> {
    /// Häuser, in denen er einen Gegner weiß
    pub(super) fn enemy_houses(&self) -> impl Iterator<Item = &'a House> {
        let houses = self.view.houses().iter();
        houses.filter(|h| h.is_standing() && h.holder.is_some_and(|p| self.view.is_foe(p)))
    }

    /// Schickt Trupps aus der Reserve in leere Häuser an der Front, zuerst in die großen. Wer
    /// unterwegs ist, gehört nicht mehr zur Reserve.
    pub(super) fn man_houses(&mut self, reserve: &mut Vec<&'a Unit>) {
        let front = self.gathering_place();
        let mut free = self.style.bunkers;
        for house in self.view.houses() {
            if house.holder != Some(self.player) {
                continue;
            }
            if house.area.is_within(front, FAR_BEHIND) {
                free = free.saturating_sub(1);
            } else {
                let carrier = house.id;
                self.commands.push(Command::Unload { carrier });
            }
        }
        let is_coming = |house: &House| {
            let goes_there =
                |u: &&Unit| matches!(u.order, Order::Board { carrier, .. } if carrier == house.id);
            self.units.iter().any(goes_there)
        };
        let coming = self.view.houses().iter().filter(|h| is_coming(h)).count();
        free = free.saturating_sub(coming);
        let seats = |house: &House| self.rules.houses[house.kind].garrison;
        let is_suitable = |h: &&House| {
            let at = h.area.centre();
            let is_empty = h.is_standing() && h.holder.is_none() && seats(h) > 0;
            is_empty && at.is_within(front, FRONT) && !is_coming(h) && !self.is_near_enemy(at)
        };
        let mut goals: Vec<&House> = self.view.houses().iter().filter(is_suitable).collect();
        goals.sort_by_key(|h| {
            let distance = (h.area.centre() - front).length_sq_raw();
            (Reverse(seats(h)), distance, h.id)
        });
        for house in goals.into_iter().take(free) {
            let at = house.area.centre();
            let squads = reserve.iter().filter(|u| self.walks(u) && is_idle(u));
            let nearest = squads.min_by_key(|u| ((u.pos - at).length_sq_raw(), u.id));
            let Some(squad) = nearest.map(|u| u.id) else {
                break;
            };
            reserve.retain(|u| u.id != squad);
            self.commands.push(Command::Board {
                units: vec![squad],
                carrier: house.id,
            });
        }
        reserve.retain(|u| !matches!(u.order, Order::Board { .. }));
    }
}
