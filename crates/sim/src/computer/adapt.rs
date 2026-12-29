// SPDX-License-Identifier: GPL-3.0-or-later
//! Strategiewechsel im Lauf einer Partie. Der Computer urteilt nur nach dem, was er selbst gesehen hat.

use serde::{Deserialize, Serialize};

use super::counter::{Merits, fit};
use super::strategy::{Focus, Stance, Strategy};
use super::{Computer, Turn};
use crate::rng::Rng;
use crate::world::TICKS_PER_SECOND;

/// So lange gibt er einer Strategie Zeit, sich zu bewähren.
const TRIAL: u32 = 3 * 60 * TICKS_PER_SECOND;
/// Nach einem gescheiterten Angriff genügt ein kleiner Vorteil, um den Schwerpunkt zu wechseln, sonst muss er
/// deutlich sein.
const EDGE_AFTER_FAILURE: u32 = 2;
const EDGE: u32 = 8;
/// Ein zerstörtes Gebäude zählt so viel wie so viele Einheiten.
const STRUCTURE_WORTH: u32 = 3;

/// Bilanz zu Beginn eines Angriffs
#[derive(Clone, Copy, Debug, Serialize, Deserialize)]
pub(super) struct Ledger {
    lost: u32,
    gained: u32,
}

impl Ledger {
    pub(super) fn open(turn: &Turn) -> Self {
        let record = &turn.view.player().record;
        Self {
            lost: record.units_lost,
            gained: record.units_destroyed + STRUCTURE_WORTH * record.structures_destroyed,
        }
    }

    /// Hat er seitdem mehr verloren als gewonnen?
    fn is_failure(&self, turn: &Turn) -> bool {
        let now = Self::open(turn);
        now.lost - self.lost > now.gained - self.gained
    }
}

impl Computer {
    /// Zieht am Ende eines Angriffs und in ruhigen Zeiten Bilanz und wechselt die Strategie, wenn eine andere mehr
    /// verspricht. `is_over` heißt, dass der letzte Angriff gerade zu Ende ging.
    pub(super) fn reconsider(&mut self, turn: &Turn, merits: Option<&Merits>, is_over: bool) {
        let now = turn.view.tick();
        let verdict = self.ledger.filter(|_| is_over).map(|l| l.is_failure(turn));
        if is_over {
            self.ledger = None;
        }
        if !self.style.adapts {
            return;
        }
        let Strategy { stance, focus } = self.strategy;
        if verdict == Some(true) {
            self.failures += 1;
        } else if verdict == Some(false) {
            self.failures = 0;
        }
        let is_settled = now - self.changed >= TRIAL;
        if verdict.is_none() && !is_settled {
            return;
        }
        let mut rng = Rng::new(self.luck ^ u64::from(now));
        let next = Strategy {
            stance: match verdict {
                None => stance,
                Some(false) if stance == Stance::Defensive => Stance::Balanced,
                Some(false) => stance,
                Some(true) => match stance {
                    Stance::Offensive | Stance::Raiding | Stance::Defensive => Stance::Balanced,
                    Stance::Balanced if self.failures < 2 => stance,
                    Stance::Balanced if rng.below(2) == 0 => Stance::Raiding,
                    Stance::Balanced => Stance::Defensive,
                },
            },
            focus: {
                let edge = if verdict == Some(true) {
                    EDGE_AFTER_FAILURE
                } else {
                    EDGE
                };
                let better = merits.and_then(|merits| {
                    let wanted = fit(focus, merits) + edge;
                    let all = Focus::ALL.into_iter().map(|f| (fit(f, merits), f));
                    all.filter(|(fit, _)| *fit >= wanted)
                        .max_by_key(|(fit, _)| *fit)
                });
                better.map_or(focus, |(_, focus)| focus)
            },
        };
        if next != self.strategy {
            self.adopt(next, now);
        }
    }
}
