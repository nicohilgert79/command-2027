// SPDX-License-Identifier: GPL-3.0-or-later
//! Instandsetzung: Werkstatt und Lazarett helfen Einheiten in ihrer Nähe, Bergepanzer überall.

use super::progress::bonus_of;
use super::{PlayerId, Structure, TICKS_PER_SECOND, World, Wound};
use crate::map::Area;
use crate::rules::{Care, Rules};

/// Gebäude, das gerade eigene Einheiten in seiner Nähe versorgt.
struct Station {
    owner: PlayerId,
    area: Area,
    care: Care,
}

impl Structure {
    /// Wem das Gebäude hilft, sobald es genug Strom gibt.
    pub fn care(&self, rules: &Rules) -> Option<Care> {
        if !self.is_complete(rules) {
            return None;
        }
        let annexed = self.annex(rules).and_then(|annex| annex.care);
        rules.structures[self.kind].care.or(annexed)
    }
}

impl World {
    fn stations(&self) -> Vec<Station> {
        let powered = self.powered();
        let structures = self.structures.iter();
        let structures = structures.filter(|s| powered[usize::from(s.owner.0)]);
        let structures = structures.filter_map(|s| {
            Some(Station {
                owner: s.owner,
                area: s.area,
                care: s.care(&self.rules)?,
            })
        });
        let landmarks = self.landmarks.iter().filter_map(|l| {
            Some(Station {
                owner: l.holder?,
                area: l.area,
                care: self.rules.landmarks[l.kind].care?,
            })
        });
        structures.chain(landmarks).collect()
    }

    /// Setzt Einheiten instand, die gerade nicht im Gefecht stehen, einmal in der Sekunde.
    pub(super) fn maintain(&mut self) {
        let stations = self.stations();
        let Self {
            rules,
            tick,
            players,
            teams,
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
            let resting = |w: Wound| w.alarm(*tick) == 0;
            if unit.hit_points >= full || !unit.wound.is_none_or(resting) || !unit.is_real() {
                continue;
            }
            // Zwei Werkstätten nebeneinander helfen nicht mehr als eine.
            let near = stations.iter().filter(|s| {
                teams.are_allied(s.owner, unit.owner)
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
