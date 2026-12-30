// SPDX-License-Identifier: GPL-3.0-or-later
//! Täuschkörper: Flugzeuge und Hubschrauber stoßen von selbst Fackeln und Düppel aus, sobald eine Rakete
//! nahe ist. Manche folgt ihnen und verfehlt ihr Ziel.
//!
//! Eine Salve wirkt kurz gegen alles, was in dieser Zeit ankommt. Der Vorrat ist klein, neuen gibt es nur
//! am Boden.

use serde::{Deserialize, Serialize};

use super::pads::service_of;
use super::smoke::DRIFT;
use super::{Event, PlayerId, TICKS_PER_SECOND, Unit, World};
use crate::num::Fx;

/// So lange lenkt eine Salve ab.
const BURNING: u32 = 40;
/// So viele Ticks vor dem Einschlag stößt eine Maschine sie aus.
const WARNING: u32 = 24;
/// So lange dauert es am Boden, bis eine Salve geladen ist.
const LOADING: u32 = 6 * TICKS_PER_SECOND;

/// Vorrat einer Maschine
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Flares {
    /// Salven, die sie noch hat
    pub left: u32,
    /// So viele Ticks wirkt die letzte noch.
    burning: u32,
    /// Fortschritt beim Laden der nächsten, in Prozent eines Ticks
    loaded: u32,
}

impl Flares {
    pub(super) fn full(left: u32) -> Self {
        Self {
            left,
            ..Self::default()
        }
    }
}

impl World {
    /// So viele Salven fasst die Maschine. 0, solange ihr Spieler keine Täuschkörper erforscht hat.
    pub fn flare_capacity(&self, unit: &Unit) -> u32 {
        self.salvos_for(unit.owner, unit.kind)
    }

    pub(super) fn salvos_for(&self, owner: PlayerId, kind: usize) -> u32 {
        let role = self.rules.units[kind].role;
        let known = self.players[usize::from(owner.0)].projects.iter();
        let kits = known.flat_map(|p| &self.rules.projects[*p].flares);
        kits.filter(|(r, _)| *r == role).map(|(_, n)| *n).sum()
    }

    /// Lädt am Boden Salven nach. `running` sagt je Spieler, ob sein Strom reicht.
    pub(super) fn load_flares(&mut self, running: &[bool]) {
        for index in 0..self.units.len() {
            let unit = &self.units[index];
            let mut flares = unit.flares;
            flares.burning = flares.burning.saturating_sub(1);
            let capacity = self.flare_capacity(unit);
            let apron = self.apron_of(unit);
            if apron.is_some() && flares.left < capacity && running[usize::from(unit.owner.0)] {
                flares.loaded += 100 + service_of(&self.rules, apron);
                if flares.loaded >= LOADING * 100 {
                    flares.loaded = 0;
                    flares.left += 1;
                }
            }
            self.units[index].flares = flares;
        }
    }

    /// Lenkt Raketen kurz vor dem Einschlag ab, wenn ihr Ziel noch Täuschkörper hat.
    pub(super) fn lure_missiles(&mut self) {
        for index in 0..self.projectiles.len() {
            let shell = &self.projectiles[index];
            let lure = self.rules.weapons[shell.weapon].lure;
            if lure == 0 || shell.has_met_flares || shell.ticks_left > WARNING {
                continue;
            }
            let Some(target) = shell.target().and_then(|id| self.unit_index(id)) else {
                continue;
            };
            let unit = &self.units[target];
            if !self.is_aloft(unit) {
                continue;
            }
            if unit.flares.burning == 0 {
                if unit.flares.left == 0 {
                    continue;
                }
                let unit = &mut self.units[target];
                unit.flares.left -= 1;
                unit.flares.burning = BURNING;
                self.events.push(Event::Flared { unit: unit.id });
            }
            let is_lost = self.rng.below(100) < lure;
            let drift = DRIFT.0 + (DRIFT.1 - DRIFT.0) * self.rng.fraction();
            let aside = self.rng.angle().unit() * drift;
            let shell = &mut self.projectiles[index];
            shell.has_met_flares = true;
            if is_lost {
                shell.target = None;
                shell.velocity += aside / Fx::from_num(shell.ticks_left.max(1));
            }
        }
    }
}
