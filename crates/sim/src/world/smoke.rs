// SPDX-License-Identifier: GPL-3.0-or-later
//! Nebelwand: Fahrzeuge mit Nebelwerfern verschwinden kurz im Rauch.
//!
//! Wer darin steht, ist nur aus der Nähe zu sehen und sieht selbst nicht weiter. Lenkwaffen verlieren
//! dabei meistens ihr Ziel.

use serde::{Deserialize, Serialize};

use super::sight::REVEAL_RANGE;
use super::{EntityId, Event, PlayerId, Projectile, TICKS_PER_SECOND, Unit, World};
use crate::num::{Fx, Vec2};

/// Halber Durchmesser einer Nebelwand
pub const CLOUD_RADIUS: Fx = Fx::const_from_int(11);
/// So lange hält sie.
pub const CLOUD_TICKS: u32 = 12 * TICKS_PER_SECOND;
/// So lange dauert es, bis neue Nebelkörper geladen sind.
pub const SMOKE_RELOAD: u32 = 45 * TICKS_PER_SECOND;
/// Die Wand steht etwas in Richtung des Rohrs.
const AHEAD: Fx = Fx::const_from_int(4);
/// Aussicht in Prozent, dass eine Lenkwaffe ihr Ziel im Nebel verliert
const LOSS_OF_LOCK: u32 = 75;
/// So weit fliegt sie dann mindestens und höchstens vorbei.
pub(super) const DRIFT: (Fx, Fx) = (Fx::const_from_int(7), Fx::const_from_int(16));

#[derive(Clone, Debug, Hash, Serialize, Deserialize)]
pub struct Cloud {
    pub pos: Vec2,
    /// In diesem Tick ist sie verzogen.
    pub until: u32,
}

impl Cloud {
    pub(super) fn covers(&self, at: Vec2) -> bool {
        self.pos.is_within(at, CLOUD_RADIUS)
    }
}

impl World {
    pub fn clouds(&self) -> &[Cloud] {
        &self.clouds
    }

    /// Alle genannten Fahrzeuge mit geladenen Werfern nebeln sich ein.
    pub(super) fn lay_smoke(&mut self, player: PlayerId, units: &[EntityId]) {
        for index in self.owned(player, units) {
            let unit = &mut self.units[index];
            if !self.rules.units[unit.kind].has_smoke || unit.smoke_reload > 0 {
                continue;
            }
            unit.smoke_reload = SMOKE_RELOAD;
            let pos = unit.pos + unit.gun.direction.unit() * AHEAD;
            self.clouds.push(Cloud {
                pos,
                until: self.tick + CLOUD_TICKS,
            });
            self.events.push(Event::Smoked { unit: unit.id });
        }
    }

    pub(super) fn drift_smoke(&mut self) {
        let tick = self.tick;
        self.clouds.retain(|cloud| tick < cloud.until);
        for unit in &mut self.units {
            unit.smoke_reload = unit.smoke_reload.saturating_sub(1);
        }
    }

    /// Lenkwaffen, deren Ziel gerade im Nebel steht, fliegen meistens daran vorbei.
    pub(super) fn blind_missiles(&mut self) {
        if self.clouds.is_empty() {
            return;
        }
        let is_smoked = |id: EntityId| self.unit(id).is_some_and(|u| u.smoked);
        let threatened = |p: &Projectile| !p.has_met_smoke && p.target().is_some_and(is_smoked);
        let affected: Vec<usize> = (0..self.projectiles.len())
            .filter(|i| threatened(&self.projectiles[*i]))
            .collect();
        for index in affected {
            let is_lost = self.rng.below(100) < LOSS_OF_LOCK;
            let drift = DRIFT.0 + (DRIFT.1 - DRIFT.0) * self.rng.fraction();
            let aside = self.rng.angle().unit() * drift;
            let shell = &mut self.projectiles[index];
            shell.has_met_smoke = true;
            if is_lost {
                shell.target = None;
                shell.velocity += aside / Fx::from_num(shell.ticks_left.max(1));
            }
        }
    }
}

impl Unit {
    /// Weiter kann sie gerade nicht sehen und zielen.
    pub(super) fn haze(&self) -> Option<Fx> {
        self.smoked.then_some(REVEAL_RANGE)
    }
}
