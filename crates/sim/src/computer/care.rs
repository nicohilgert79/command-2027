// SPDX-License-Identifier: GPL-3.0-or-later
//! Wie der Computergegner Werkstatt, Lazarett und Forschungszentrum baut und nutzt.

use super::{Command, EXPANSION_RESERVE, Turn};
use crate::map::Area;
use crate::num::{Fx, Vec2};
use crate::rules::{Care, Patients, Role, StructureType};
use crate::world::{Order, Structure, Unit};

/// Ab dieser Stärke der Truppe lohnt sich eine Werkstatt.
const ARMY_FOR_WORKSHOP: usize = 7;
/// Vorher ist die Truppe wichtiger als die Forschung.
const ARMY_FOR_RESEARCH: usize = 5;
/// Ab so vielen Trupps lohnt sich ein Lazarett.
const SQUADS_FOR_HOSPITAL: usize = 3;
/// Wer weniger Trefferpunkte hat (in Prozent), sucht Hilfe und bleibt, bis er fast heil ist.
const WORN: i32 = 65;
const RESTORED: i32 = 95;

/// Eigenes Gebäude, das Einheiten versorgt.
#[derive(Clone, Copy)]
pub(super) struct Station {
    area: Area,
    care: Care,
    /// Freier Platz davor.
    yard: Vec2,
}

fn health(turn: &Turn, unit: &Unit) -> i32 {
    unit.hit_points * 100 / turn.rules.units[unit.kind].hit_points
}

impl<'a> Turn<'a> {
    /// Forschungszentrum, sobald er auf seinem Weg eines braucht. Darauf spart er.
    pub(super) fn study(&mut self) -> Option<()> {
        let is_centre = |t: &StructureType| t.is_research_centre;
        let has_factory = |t: &StructureType| t.produces.contains(&Role::MainBattleTank);
        let strength = self.strength(self.army().into_iter());
        if !self.lacks_research_centre()
            || strength < ARMY_FOR_RESEARCH
            || !self.structures(is_centre).is_empty()
            || self.structures(has_factory).is_empty()
        {
            return Some(());
        }
        let power = self.structure_kind(is_centre).map_or(0, |(_, t)| t.power);
        self.build_power(power.min(0))?;
        self.build(is_centre, self.home, |_| Fx::ZERO)
    }

    /// Werkstatt am Sammelplatz und Lazarett an der Kaserne.
    pub(super) fn provide_care(&mut self) -> Option<()> {
        let strength = self.strength(self.army().into_iter());
        let is_workshop =
            |t: &StructureType| t.care.is_some_and(|c| c.patients == Patients::Vehicles);
        if self.style.has_workshop
            && strength >= ARMY_FOR_WORKSHOP
            && self.structures(is_workshop).is_empty()
        {
            self.build_with_power(is_workshop, self.gathering_place(), EXPANSION_RESERVE)?;
        }
        let is_squad = |u: &&Unit| Patients::Squads.include(&self.rules.units[u.kind]);
        let squads = self.units.iter().copied().filter(is_squad).count();
        if squads < SQUADS_FOR_HOSPITAL {
            return Some(());
        }
        let hosts = self.structures(|t| t.annex.is_some());
        if hosts.iter().any(|s| s.annex.is_some()) {
            return Some(());
        }
        let host = hosts.into_iter().find(|s| s.is_complete(self.rules));
        let annex = host.and_then(|s| self.rules.structures[s.kind].annex.as_ref());
        let Some((host, annex)) = host.zip(annex) else {
            return Some(());
        };
        if self.supplies >= annex.cost + EXPANSION_RESERVE {
            self.build_power(annex.power.min(0))?;
            if self.pay(annex.cost)? {
                self.commands.push(Command::Extend { structure: host.id });
            }
        }
        Some(())
    }

    /// Alle Gebäude, die gerade helfen können.
    pub(super) fn stations(&self) -> Vec<Station> {
        if self.view.power().is_short() {
            return Vec::new();
        }
        let own = self.structures(|_| true).into_iter();
        let station = |s: &'a Structure| {
            Some(Station {
                area: s.area,
                care: s.care(self.rules)?,
                yard: s.in_front(),
            })
        };
        own.filter_map(station).collect()
    }

    /// Wohin die Einheit zur Instandsetzung soll. Nichts, wenn sie keine braucht oder es keine gibt.
    pub(super) fn haven(&self, stations: &[Station], unit: &Unit) -> Option<Station> {
        let kind = &self.rules.units[unit.kind];
        let suitable = stations.iter().filter(|s| s.care.patients.include(kind));
        let nearest =
            suitable.min_by_key(|s| ((s.yard - unit.pos).length_sq_raw(), s.yard.y, s.yard.x))?;
        let limit = if nearest.reaches(unit) {
            RESTORED
        } else {
            WORN
        };
        (health(self, unit) < limit).then_some(*nearest)
    }

    /// Ist die Einheit so angeschlagen, dass sie den Angriff abbricht?
    pub(super) fn gives_up(&self, stations: &[Station], unit: &Unit) -> bool {
        health(self, unit) < self.style.retreat && self.haven(stations, unit).is_some()
    }

    /// Schickt diese Einheiten zu ihrer Werkstatt oder ihrem Lazarett.
    pub(super) fn send_to_care(&mut self, stations: &[Station], patients: &[(&'a Unit, Station)]) {
        for station in stations {
            let own = patients.iter().filter(|(_, s)| s.yard == station.yard);
            let away = own.filter(|(unit, _)| !station.reaches(unit) && !station.expects(unit));
            let units = away.map(|(unit, _)| unit.id).collect();
            self.order_move(units, station.yard, false);
        }
    }
}

impl Station {
    fn reaches(&self, unit: &Unit) -> bool {
        self.area.is_within(unit.pos, self.care.radius)
    }
    /// Ist die Einheit schon unterwegs hierher?
    fn expects(&self, unit: &Unit) -> bool {
        let Order::Move {
            path,
            attack: false,
        } = &unit.order
        else {
            return false;
        };
        path.first()
            .is_some_and(|goal| self.area.is_within(*goal, self.care.radius))
    }
}
