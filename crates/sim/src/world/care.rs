// SPDX-License-Identifier: GPL-3.0-or-later
//! Instandsetzung: Werkstatt und Lazarett helfen Einheiten in ihrer Nähe, Bergepanzer überall.

use super::progress::bonus_of;
use super::{EntityId, Event, PlayerId, Structure, TICKS_PER_SECOND, World, Wound};
use crate::map::Area;
use crate::rules::{Care, Rules};

/// Erst wer so lange nicht getroffen wurde, kommt zur Instandsetzung.
const REPAIR_PAUSE: u32 = 10 * TICKS_PER_SECOND;

/// Gebäude, das gerade eigene Einheiten in seiner Nähe versorgt.
struct Station {
    owner: PlayerId,
    area: Area,
    care: Care,
}

impl Structure {
    /// Strom, den es samt Anbau erzeugt, negativ beim Verbrauch. Der Anbau zählt ab der Bestellung.
    pub fn power(&self, rules: &Rules) -> i32 {
        let kind = &rules.structures[self.kind];
        let annex = kind.annex.as_ref().filter(|_| self.annex.is_some());
        kind.power + annex.map_or(0, |a| a.power)
    }

    pub fn has_annex(&self, rules: &Rules) -> bool {
        let annex = rules.structures[self.kind].annex.as_ref();
        annex.is_some_and(|a| self.annex.is_some_and(|built| built >= a.build_ticks))
    }

    /// Wem das Gebäude hilft, sobald es genug Strom gibt.
    pub fn care(&self, rules: &Rules) -> Option<Care> {
        if !self.is_complete(rules) {
            return None;
        }
        let kind = &rules.structures[self.kind];
        let annex = kind.annex.as_ref().filter(|_| self.has_annex(rules));
        kind.care.or(annex.map(|a| a.care))
    }
}

impl World {
    /// Beginnt den Anbau eines fertigen Gebäudes.
    pub(super) fn extend(&mut self, player: PlayerId, structure: EntityId) {
        let Some(index) = self.owned_structure(player, structure) else {
            return;
        };
        let structure = &self.structures[index];
        let Some(annex) = &self.rules.structures[structure.kind].annex else {
            return;
        };
        let cost = annex.cost;
        let is_possible = structure.is_complete(&self.rules) && structure.annex.is_none();
        if is_possible && *self.supplies_of(player) >= cost {
            *self.supplies_of(player) -= cost;
            self.structures[index].annex = Some(0);
        }
    }

    /// Lässt alle Anbauten einen Tick wachsen.
    pub(super) fn grow_annexes(&mut self, running: &[bool]) {
        for structure in &mut self.structures {
            let Some(annex) = &self.rules.structures[structure.kind].annex else {
                continue;
            };
            let Some(built) = structure.annex.filter(|built| *built < annex.build_ticks) else {
                continue;
            };
            if !running[usize::from(structure.owner.0)] {
                continue;
            }
            structure.annex = Some(built + 1);
            if built + 1 == annex.build_ticks {
                self.events.push(Event::Extended {
                    structure: structure.id,
                });
            }
        }
    }

    fn stations(&self) -> Vec<Station> {
        let powered = self.powered();
        let structures = self.structures.iter();
        let structures = structures.filter(|s| powered[usize::from(s.owner.0)]);
        structures
            .filter_map(|s| {
                Some(Station {
                    owner: s.owner,
                    area: s.area,
                    care: s.care(&self.rules)?,
                })
            })
            .collect()
    }

    /// Setzt Einheiten instand, die gerade nicht im Gefecht stehen, einmal in der Sekunde.
    pub(super) fn maintain(&mut self) {
        let stations = self.stations();
        let Self {
            rules,
            tick,
            players,
            units,
            map,
            ..
        } = self;
        for unit in units {
            if !(*tick + unit.id.0).is_multiple_of(TICKS_PER_SECOND) {
                continue;
            }
            let kind = &rules.units[unit.kind];
            let full = kind.hit_points;
            let resting = |w: Wound| *tick >= w.tick + REPAIR_PAUSE;
            if unit.hit_points >= full || !unit.wound.is_none_or(resting) {
                continue;
            }
            // Zwei Werkstätten nebeneinander helfen nicht mehr als eine.
            let near = stations.iter().filter(|s| {
                s.owner == unit.owner
                    && s.care.patients.include(kind)
                    && s.area.is_within(unit.pos, s.care.radius)
            });
            let station = near.map(|s| s.care.repair).max().unwrap_or(0);
            let repair = bonus_of(rules, players, map, unit).repair + station;
            // Bruchteile gehen reihum in ganzen Punkten auf.
            let due = |seconds: u32| i64::from(full * repair) * i64::from(seconds) / 6000;
            let second = *tick / TICKS_PER_SECOND;
            let gain = (due(second + 1) - due(second)) as i32;
            unit.hit_points = (unit.hit_points + gain).min(full);
        }
    }
}
