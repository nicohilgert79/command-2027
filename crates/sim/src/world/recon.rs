// SPDX-License-Identifier: GPL-3.0-or-later
//! Aufklärung mit Gerät: Drohnen, Spähwagen, Artillerieradare und Störsender.
//!
//! Sie alle müssen dafür stehen. Wer anhält, richtet sich erst ein: Der Trupp lässt seine Drohne
//! steigen, der Spähwagen tarnt sich, Radar und Störsender fahren ihre Antennen aus.

use serde::{Deserialize, Serialize};

use super::{EntityId, Event, PlayerId, Players, Sight, TICKS_PER_SECOND, Teams, Unit, World, bit};
use crate::num::{Fx, Vec2};
use crate::rules::{Flight, Rules, UnitType};

/// So lange dauert es, bis das Gerät nach dem Anhalten arbeitet.
const SETUP_TICKS: u32 = 2 * TICKS_PER_SECOND;
/// So lange bleibt ein geortetes Geschütz nach seinem letzten Schuss sichtbar.
const TRACE_TICKS: u32 = 8 * TICKS_PER_SECOND;
/// Das Radar kennt nur den Ort des Abschusses. Fährt das Geschütz weiter weg, ist die Spur kalt.
const TRACE_RADIUS: Fx = Fx::const_from_int(8);
/// So weit daneben schlägt eine gestörte Drohne ein, mindestens und höchstens.
const DRIFT: (Fx, Fx) = (Fx::const_from_int(14), Fx::const_from_int(30));

/// Fremdes Geschütz, das ein Radar beim Schießen geortet hat.
#[derive(Clone, Debug, Hash, Serialize, Deserialize)]
pub(super) struct Trace {
    unit: EntityId,
    /// Von hier fiel der Schuss.
    pos: Vec2,
    until: u32,
}

/// Sendender Störsender
#[derive(Clone, Copy)]
pub(super) struct Emitter {
    id: EntityId,
    /// Wen er stört
    foes: Players,
    pos: Vec2,
    range: Fx,
}

impl Emitter {
    fn disturbs(&self, owner: PlayerId, pos: Vec2) -> bool {
        self.foes & bit(owner) != 0 && self.pos.is_within(pos, self.range)
    }
}

pub(super) fn emitters(rules: &Rules, teams: Teams, units: &[Unit]) -> Vec<Emitter> {
    let active = units.iter().filter(|u| u.is_outside() && u.is_set_up());
    let emitter = |u: &Unit| {
        let range = rules.units[u.kind].jamming;
        (range > 0).then_some(Emitter {
            id: u.id,
            foes: teams.foes_of(u.owner),
            pos: u.pos,
            range,
        })
    };
    active.filter_map(emitter).collect()
}

impl UnitType {
    /// Sieht sie mit einer Drohne, statt nur mit eigenen Augen?
    pub fn has_drone(&self) -> bool {
        self.drone_sight > 0
    }

    /// Kommt es bei ihr darauf an, dass sie steht?
    pub fn sets_up(&self) -> bool {
        self.lies_low || self.radar > 0 || self.jamming > 0 || self.has_drone() && !self.flies()
    }

    /// Liefert die Drohne dieser Einheit gerade Bilder?
    pub(super) fn sees_by_drone(&self, unit: &Unit) -> bool {
        self.has_drone() && !unit.jammed && (self.flies() || unit.is_set_up())
    }

    /// Sichtweite in Zellen ohne Zuschläge
    pub(super) fn sight_of(&self, unit: &Unit) -> i32 {
        if self.sees_by_drone(unit) {
            self.sight.max(self.drone_sight)
        } else {
            self.sight
        }
    }
}

impl Unit {
    /// Steht sie lange genug, dass ihr Gerät arbeitet?
    pub fn is_set_up(&self) -> bool {
        self.rest >= SETUP_TICKS
    }

    pub(super) fn settle(&mut self) {
        let has_view = self.aboard.is_none_or(|b| b.fights);
        self.rest = if has_view && self.velocity == Vec2::ZERO {
            (self.rest + 1).min(SETUP_TICKS)
        } else {
            0
        };
    }

    /// Reißt ein Störsender die Funkverbindung zur Drohne ab?
    pub(super) fn lose_link(&mut self, kind: &UnitType, emitters: &[Emitter]) {
        let mut emitters = emitters.iter();
        self.jammed = kind.has_drone() && emitters.any(|e| e.disturbs(self.owner, self.pos));
    }
}

impl Sight {
    fn trace(&mut self, unit: EntityId, pos: Vec2, until: u32) {
        self.traces.retain(|t| t.unit != unit);
        self.traces.push(Trace { unit, pos, until });
    }

    /// Hält fest, welche fremden Einheiten sich durch Schüsse oder Störsignale verraten.
    pub(super) fn locate(
        &mut self,
        allies: Players,
        units: &[Unit],
        emitters: &[Emitter],
        tick: u32,
    ) {
        self.traces.retain(|t| {
            let unit = units.binary_search_by_key(&t.unit, |u| u.id).ok();
            let unit = unit.map(|i| &units[i]);
            tick < t.until && unit.is_some_and(|u| u.pos.is_within(t.pos, TRACE_RADIUS))
        });
        let foreign = emitters.iter().filter(|e| e.foes & allies != 0);
        self.located.clear();
        self.located.extend(self.traces.iter().map(|t| t.unit));
        self.located.extend(foreign.map(|e| e.id));
        self.located.sort_unstable();
    }

    /// Das Radar einer Kommandozentrale zeigt alle fremden Fluggeräte in seinem Umkreis.
    pub(super) fn watch_sky(
        &mut self,
        allies: Players,
        units: &[Unit],
        rules: &Rules,
        watches: &[(Vec2, Fx)],
    ) {
        if watches.is_empty() {
            return;
        }
        let foreign = units.iter().filter(|u| allies & bit(u.owner) == 0);
        let flying = foreign.filter(|u| super::wings::is_aloft(&rules.units[u.kind], u));
        let seen = flying.filter(|u| {
            watches
                .iter()
                .any(|(at, range)| at.is_within(u.pos, *range))
        });
        self.located.extend(seen.map(|u| u.id));
        self.located.sort_unstable();
        self.located.dedup();
    }

    pub(super) fn has_located(&self, unit: EntityId) -> bool {
        self.located.binary_search(&unit).is_ok()
    }
}

impl World {
    /// Radare orten alle Geschütze, die in diesem Tick geschossen haben.
    pub(super) fn trace_gunfire(&mut self) {
        let rules = &self.rules;
        let radars: Vec<(PlayerId, Vec2, Fx)> = self
            .units
            .iter()
            .filter(|u| u.is_outside() && u.is_set_up())
            .map(|u| (u.owner, u.pos, rules.units[u.kind].radar))
            .filter(|(_, _, range)| *range > 0)
            .collect();
        if radars.is_empty() {
            return;
        }
        for event in &self.events {
            let Event::Fired {
                shooter, weapon, ..
            } = event
            else {
                continue;
            };
            let gun = self.unit(*shooter);
            let is_gun = rules.weapons[*weapon].flight == Flight::Ballistic;
            let Some(gun) = gun.filter(|_| is_gun) else {
                continue;
            };
            let (id, owner, pos) = (gun.id, gun.owner, gun.pos);
            for (player, at, range) in &radars {
                if self.teams.are_foes(*player, owner) && at.is_within(pos, *range) {
                    self.sights[self.teams.of(*player)].trace(id, pos, self.tick + TRACE_TICKS);
                }
            }
        }
    }

    /// Drohnen im Anflug verlieren im Umkreis eines Störsenders ihr Ziel und stürzen daneben ab.
    pub(super) fn divert_drones(&mut self) {
        let rules = &self.rules;
        let is_drone = |weapon: usize| rules.weapons[weapon].is_drone;
        if !self.projectiles.iter().any(|p| is_drone(p.weapon)) {
            return;
        }
        let emitters = emitters(rules, self.teams, &self.units);
        for shell in &mut self.projectiles {
            let is_hit = |e: &Emitter| e.disturbs(shell.owner, shell.pos);
            if shell.is_jammed || !is_drone(shell.weapon) || !emitters.iter().any(is_hit) {
                continue;
            }
            shell.is_jammed = true;
            shell.target = None;
            let left = Fx::from_num(shell.ticks_left);
            let drift = DRIFT.0 + (DRIFT.1 - DRIFT.0) * self.rng.fraction();
            shell.velocity += self.rng.angle().unit() * drift / left;
            self.events.push(Event::Jammed {
                owner: shell.owner,
                pos: shell.pos,
                weapon: shell.weapon,
            });
        }
    }
}
