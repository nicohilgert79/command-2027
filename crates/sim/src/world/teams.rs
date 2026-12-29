// SPDX-License-Identifier: GPL-3.0-or-later
//! Wer zu wem hält. Verbündete sehen dasselbe, schießen nicht aufeinander und siegen gemeinsam.

use serde::{Deserialize, Serialize};

use super::{Event, PlayerId, World};

pub const MOST_PLAYERS: usize = 8;

/// Menge von Spielern, ein Bit je Spieler
pub(super) type Players = u8;

pub(super) fn bit(player: PlayerId) -> Players {
    1 << player.0.min(MOST_PLAYERS as u8 - 1)
}

/// Team jedes Spielers, gezählt ab 0. Auch wer allein kämpft, hat eines.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Teams([u8; MOST_PLAYERS]);

impl Teams {
    /// `wanted` nennt je Spieler ein Team. 0 oder keine Angabe heißt, dass er für sich kämpft.
    pub(super) fn new(wanted: &[u8]) -> Self {
        let mut teams = [0; MOST_PLAYERS];
        let mut count = 0;
        for player in 0..MOST_PLAYERS {
            let team = wanted.get(player).copied().unwrap_or(0);
            let ally = (0..player).find(|p| team != 0 && wanted[*p] == team);
            teams[player] = ally.map_or(count, |p| teams[p]);
            count += u8::from(ally.is_none());
        }
        Self(teams)
    }

    pub fn of(self, player: PlayerId) -> usize {
        usize::from(self.0[usize::from(player.0) % MOST_PLAYERS])
    }

    /// Gilt auch für einen Spieler mit sich selbst.
    pub fn are_allied(self, a: PlayerId, b: PlayerId) -> bool {
        self.of(a) == self.of(b)
    }

    pub fn are_foes(self, a: PlayerId, b: PlayerId) -> bool {
        !self.are_allied(a, b)
    }

    pub(super) fn allies_of(self, player: PlayerId) -> Players {
        self.members_of(self.of(player))
    }

    pub(super) fn members_of(self, team: usize) -> Players {
        let all = (0..MOST_PLAYERS as u8).map(PlayerId);
        let members = all.filter(|p| self.of(*p) == team);
        members.fold(0, |set, p| set | bit(p))
    }

    pub(super) fn foes_of(self, player: PlayerId) -> Players {
        !self.allies_of(player)
    }
}

impl World {
    pub fn teams(&self) -> Teams {
        self.teams
    }

    /// Hat dieser Spieler noch etwas, womit er weiterkämpfen kann? Eine einzelne Drohne oder ein
    /// Flugzeug ohne Fliegerhorst genügt dafür nicht.
    pub fn is_alive(&self, player: PlayerId) -> bool {
        let mut buildings = self.structures.iter().filter(|s| s.form.is_building());
        buildings.any(|s| s.owner == player)
            || self.units.iter().any(|u| {
                let kind = &self.rules.units[u.kind];
                u.owner == player && u.is_real() && !kind.role.is_guest() && u.wing.is_none()
            })
    }

    /// Sieger, sobald nur noch ein Team Einheiten oder Gebäude hat. Von mehreren Verbündeten ist es der
    /// erste, der noch lebt.
    pub fn winner(&self) -> Option<PlayerId> {
        if self.players.len() < 2 {
            return None;
        }
        let players = (0..self.players.len() as u8).map(PlayerId);
        let mut alive = players.filter(|p| self.is_alive(*p));
        let first = alive.next()?;
        alive
            .all(|p| self.teams.are_allied(p, first))
            .then_some(first)
    }

    /// Schenkt einem Verbündeten Nachschub, höchstens so viel, wie da ist.
    pub(super) fn donate(&mut self, from: PlayerId, to: PlayerId, supplies: u32) {
        let exists = usize::from(to.0) < self.players.len();
        let amount = supplies.min(*self.supplies_of(from));
        if !exists || from == to || amount == 0 || self.teams.are_foes(from, to) {
            return;
        }
        *self.supplies_of(from) -= amount;
        *self.supplies_of(to) += amount;
        self.events.push(Event::Donated {
            from,
            to,
            supplies: amount,
        });
    }
}
