// SPDX-License-Identifier: GPL-3.0-or-later
//! Abmachungen für eine Partie: Friedenszeit, Zeitlimit, Siegbedingung und was sonst vom üblichen Gefecht
//! abweicht.

use serde::{Deserialize, Serialize};

use super::{Command, PlayerId, TICKS_PER_SECOND, World};
use crate::rules::Rules;

/// Womit ein Spieler ausscheidet
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub enum Goal {
    /// Wer weder Gebäude noch Truppen hat
    #[default]
    Everything,
    /// Wer keine fertige Kommandozentrale mehr hat. Was ihm sonst noch gehört, geht mit ihr unter.
    Headquarters,
}

impl Goal {
    pub const ALL: [Self; 2] = [Self::Everything, Self::Headquarters];
}

/// Was alle schon zu Beginn von der Karte wissen
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub enum Disclosure {
    /// Nur die eigene Umgebung
    #[default]
    Nothing,
    /// Die ganze Landschaft mit allen Lagern, aber nicht, was dort geschieht
    Terrain,
    /// Alles, was nicht getarnt ist
    Everything,
}

impl Disclosure {
    pub const ALL: [Self; 3] = [Self::Nothing, Self::Terrain, Self::Everything];
}

/// Die Vorgabe ist das übliche Gefecht.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default, deny_unknown_fields)]
pub struct Terms {
    pub goal: Goal,
    pub disclosure: Disclosure,
    /// Schläge aus der Ferne gibt es nicht.
    pub no_strikes: bool,
    /// So viele Sekunden lang schießt niemand.
    pub truce: u32,
    /// Nach so vielen Sekunden siegt, wer am meisten zerstört hat. 0 heißt: kein Ende.
    pub limit: u32,
}

impl Terms {
    /// Kaufen kann man diese Stufe nicht, weil sie nur einen Schlag bringt.
    pub(super) fn bans(&self, rules: &Rules, upgrade: usize) -> bool {
        let step = &rules.upgrades[upgrade];
        self.no_strikes
            && step.strike.is_some()
            && step.boosts.is_empty()
            && step.unlocks.is_empty()
    }
}

impl World {
    pub fn terms(&self) -> &Terms {
        &self.terms
    }

    /// Ticks, bis geschossen werden darf
    pub fn truce_left(&self) -> u32 {
        (self.terms.truce * TICKS_PER_SECOND).saturating_sub(self.tick)
    }

    pub fn is_truce(&self) -> bool {
        self.truce_left() > 0
    }

    /// Ticks bis zum Ende der Partie, wenn sie eines hat
    pub fn time_left(&self) -> Option<u32> {
        let limit = self.terms.limit * TICKS_PER_SECOND;
        (limit > 0).then(|| limit.saturating_sub(self.tick))
    }

    /// Im Frieden nimmt niemand diesen Befehl an.
    pub(super) fn is_forbidden(&self, command: &Command) -> bool {
        self.is_truce() && command.is_hostile()
    }

    /// Hat dieser Spieler noch, worauf es in dieser Partie ankommt? Eine einzelne Drohne oder ein Flugzeug
    /// ohne Fliegerhorst genügt nie.
    pub fn is_alive(&self, player: PlayerId) -> bool {
        let mut own = self.structures.iter().filter(|s| s.owner == player);
        if self.terms.goal == Goal::Headquarters {
            return own.any(|s| s.kind == self.base && s.is_complete(&self.rules));
        }
        own.any(|s| s.form.is_building())
            || self.units.iter().any(|u| {
                let kind = &self.rules.units[u.kind];
                u.owner == player && u.is_real() && !kind.role.is_guest() && u.wing.is_none()
            })
    }

    /// Sieger, sobald nur noch ein Team im Spiel oder die Zeit um ist. Von mehreren Verbündeten ist es der
    /// erste, der noch lebt.
    pub fn winner(&self) -> Option<PlayerId> {
        if self.players.len() < 2 {
            return None;
        }
        let players = (0..self.players.len() as u8).map(PlayerId);
        let alive: Vec<PlayerId> = players.filter(|p| self.is_alive(*p)).collect();
        let first = *alive.first()?;
        let is_decided = alive.iter().all(|p| self.teams.are_allied(*p, first));
        if is_decided {
            return Some(first);
        }
        let is_over = self.time_left() == Some(0);
        let mut alive = alive.into_iter().filter(|_| is_over);
        let leader = alive.next()?;
        // Bei Gleichstand bleibt es beim ersten.
        Some(alive.fold(leader, |best, player| {
            let is_better = self.score(player) > self.score(best);
            if is_better { player } else { best }
        }))
    }

    /// Was ein Team zerstört hat, und bei Gleichstand, was es besitzt, jeweils in Nachschub
    pub fn score(&self, player: PlayerId) -> (u32, u32) {
        let is_ours = |owner: PlayerId| self.teams.are_allied(owner, player);
        let players = (0..self.players.len() as u8).map(PlayerId);
        let destroyed = players.filter(|p| is_ours(*p));
        let destroyed = destroyed.map(|p| self.players[usize::from(p.0)].record.worth);
        let units = self
            .units
            .iter()
            .filter(|u| is_ours(u.owner) && u.is_real());
        let units = units.map(|u| self.rules.units[u.kind].cost);
        let structures = self.structures.iter().filter(|s| is_ours(s.owner));
        let structures = structures.map(|s| self.rules.structures[s.kind].cost);
        (destroyed.sum(), units.chain(structures).sum())
    }

    /// Wer seine letzte Kommandozentrale verloren hat, verliert auch den Rest. Dafür bekommt niemand Punkte.
    pub(super) fn dissolve_beaten(&mut self) {
        if self.terms.goal != Goal::Headquarters {
            return;
        }
        let players = (0..self.players.len() as u8).map(PlayerId);
        let beaten: Vec<PlayerId> = players.filter(|p| !self.is_alive(*p)).collect();
        let mut has_changed = false;
        for unit in self.units.iter_mut().filter(|u| beaten.contains(&u.owner)) {
            unit.hit_points = 0;
            unit.wound = None;
            has_changed = true;
        }
        let ruins = self.structures.iter_mut();
        for structure in ruins.filter(|s| beaten.contains(&s.owner)) {
            structure.hit_points = 0;
            structure.wound = None;
            has_changed = true;
        }
        if has_changed {
            self.remove_destroyed();
        }
    }
}
