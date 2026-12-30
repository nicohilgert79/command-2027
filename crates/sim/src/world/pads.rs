// SPDX-License-Identifier: GPL-3.0-or-later
//! Landeplätze: Hubschrauber und größere Drohnen landen auf dem Heeresflugplatz, nur dort werden sie
//! instand gesetzt.
//!
//! Am Boden hält eine Maschine nichts aus und kann nicht schießen. Sie bleibt stehen, bis sie einen
//! Auftrag bekommt oder eine andere den Platz braucht. Wer keinen freien findet, wartet daneben in der
//! Luft.

use serde::{Deserialize, Serialize};

use super::wings::Lane;
use super::{EntityId, Order, PlayerId, Route, Structure, Unit, World};
use crate::map::Map;
use crate::num::{Angle, Fx, Vec2};
use crate::rules::{Rules, UnitType};

/// Wo die Landeplätze liegen, gemessen von der Mitte des Flugplatzes: zur Seite und nach vorne. Der
/// mittlere liegt weiter hinten, damit sich die Flügel großer Drohnen nicht berühren.
pub const PADS: [(Fx, Fx); 3] = [
    (Fx::lit("-12"), Fx::lit("7.2")),
    (Fx::ZERO, Fx::lit("6.2")),
    (Fx::lit("12"), Fx::lit("7.2")),
];
/// So viele Ticks dauert es vom Boden bis auf Reiseflughöhe und zurück.
pub const CLIMB: u32 = 75;
/// Eine Drohne beginnt ihren Anflug so weit vor dem Platz.
const GLIDE: Fx = Fx::const_from_int(42);
/// So nahe muss sie dem Anfang ihres Anflugs dafür kommen.
const GATE: Fx = Fx::const_from_int(10);
/// Von hier an zielt sie genau auf den Platz.
const FLARE: Fx = Fx::const_from_int(14);
const LOOK_AHEAD: Fx = Fx::const_from_int(9);
/// So nahe muss ein Hubschrauber über seinem Platz schweben, bevor er sinkt.
const HOVER: Fx = Fx::const_from_int(1);
/// Beim Sinken gleicht er den Rest in so kleinen Schritten aus.
const SETTLE: Fx = Fx::lit("0.05");
/// Höchstens so weit rückt eine Drohne auf dem letzten Stück je Tick zur Seite.
const DRIFT: Fx = Fx::lit("0.12");
/// Wer wartet, bleibt so weit neben dem Flugplatz.
pub(super) const HOLDING: Fx = Fx::const_from_int(12);
/// So viel Prozent ihres Zustands behält eine Maschine, die im Hangar den Verlust des Platzes übersteht.
const SALVAGED: i32 = 40;

/// Landeplatz eines Heeresflugplatzes
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Pad {
    pub base: EntityId,
    pub stand: u32,
}

/// Höhe einer Maschine, die auf Landeplätzen landet
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Hover {
    /// Von 0 am Boden bis [`CLIMB`]
    pub height: u32,
    /// Platz, den sie belegt oder ansteuert
    pub pad: Option<Pad>,
}

impl Hover {
    pub(super) const ALOFT: Self = Self {
        height: CLIMB,
        pad: None,
    };

    /// Zählt sie noch als Ziel in der Luft?
    pub(super) fn is_aloft(self) -> bool {
        self.height * 2 > CLIMB
    }
}

impl Structure {
    fn lane(&self, stand: u32) -> Lane {
        let place = PADS[stand as usize % PADS.len()];
        Lane::of(self.area.centre(), self.facing, place)
    }

    /// Dorthin fliegt eine Maschine, bevor sie auf diesem Platz niedergeht.
    pub(super) fn entry(&self, kind: &UnitType, stand: u32) -> Vec2 {
        let lane = self.lane(stand);
        if kind.glides() {
            lane.stand + lane.ahead * GLIDE
        } else {
            lane.stand
        }
    }
}

impl World {
    /// Schickt alle, die dafür geeignet sind, auf die Landeplätze dieses Flugplatzes.
    pub(super) fn land(&mut self, player: PlayerId, units: &[EntityId], base: EntityId) {
        let home = self.structure(base).filter(|s| s.owner == player);
        if !home.is_some_and(|s| s.is_complete(&self.rules) && self.pads_of(s) > 0) {
            return;
        }
        for index in self.owned(player, units) {
            if self.rules.units[self.units[index].kind].needs_pad() {
                self.units[index].land_on(base);
            }
        }
    }

    fn pads_of(&self, structure: &Structure) -> u32 {
        self.rules.structures[structure.kind].pads
    }

    /// Landeplätze, die niemand belegt oder ansteuert
    pub fn free_pads(&self, structure: &Structure) -> u32 {
        let taken = self.pads_taken(structure.id).len();
        self.pads_of(structure).saturating_sub(taken as u32)
    }

    fn pads_taken(&self, base: EntityId) -> Vec<u32> {
        let pads = self.units.iter().filter_map(|u| u.hover?.pad);
        pads.filter(|p| p.base == base).map(|p| p.stand).collect()
    }

    /// Eigener Heeresflugplatz, auf dem diese Einheit am besten landet: am liebsten auf einem freien Platz
    pub(super) fn nearest_pads(&self, unit: &Unit) -> Option<EntityId> {
        let own = self.structures.iter().filter(|s| s.owner == unit.owner);
        let bases = own.filter(|s| s.is_complete(&self.rules) && self.pads_of(s) > 0);
        let nearest = bases.min_by_key(|s| {
            let distance = (s.area.centre() - unit.pos).length_sq_raw();
            (self.free_pads(s) == 0, distance, s.id)
        });
        nearest.map(|s| s.id)
    }

    /// Stellt eine neue Maschine auf einen freien Landeplatz. Ist keiner frei, kommt sie schon fliegend.
    pub(super) fn set_on_pad(&mut self, unit: usize, base: usize) {
        let structure = &self.structures[base];
        let taken = self.pads_taken(structure.id);
        let Some(stand) = (0..self.pads_of(structure)).find(|s| !taken.contains(s)) else {
            return;
        };
        let (lane, base) = (structure.lane(stand), structure.id);
        let unit = &mut self.units[unit];
        unit.pos = lane.stand;
        unit.heading = lane.heading;
        unit.hover = Some(Hover {
            height: 0,
            pad: Some(Pad { base, stand }),
        });
    }

    /// Verteilt die Landeplätze: Wer weg ist, gibt seinen frei, und wer wartet, bekommt den nächsten.
    pub(super) fn assign_pads(&mut self) {
        for unit in &mut self.units {
            let Some(Hover {
                height,
                pad: Some(pad),
            }) = unit.hover
            else {
                continue;
            };
            let is_standing = self.structures.iter().any(|s| s.id == pad.base);
            // Wer startet, behält seinen Platz, bis er ganz oben ist.
            let is_landing = matches!(unit.order, Order::Land { base, .. } if base == pad.base);
            if !is_standing || height == CLIMB && !is_landing {
                unit.hover = Some(Hover { height, pad: None });
            }
        }
        let mut waiting: Vec<(u128, EntityId, usize, EntityId)> = Vec::new();
        for (index, unit) in self.units.iter().enumerate() {
            let (Order::Land { base, .. }, Some(hover)) = (&unit.order, unit.hover) else {
                continue;
            };
            if hover.pad.is_none()
                && let Some(home) = self.structure(*base)
            {
                let distance = (home.area.centre() - unit.pos).length_sq_raw();
                waiting.push((distance, unit.id, index, *base));
            }
        }
        waiting.sort_unstable();
        // Je wartender Maschine ohne Platz soll eine fertige gehen, aber nicht alle auf einmal.
        let mut queued: Vec<EntityId> = Vec::new();
        for (_, _, index, base) in waiting {
            let Some(home) = self.structure(base) else {
                continue;
            };
            let taken = self.pads_taken(base);
            let from = self.units[index].pos;
            let free = (0..self.pads_of(home)).filter(|s| !taken.contains(s));
            let free = free.min_by_key(|s| ((home.lane(*s).stand - from).length_sq_raw(), *s));
            if let (Some(stand), Some(hover)) = (free, &mut self.units[index].hover) {
                hover.pad = Some(Pad { base, stand });
                continue;
            }
            queued.push(base);
            let wanted = queued.iter().filter(|b| **b == base).count();
            self.clear_pads(base, wanted);
        }
    }

    /// Lässt fertige Maschinen starten, bis `wanted` Plätze frei sind oder gerade frei werden.
    fn clear_pads(&mut self, base: EntityId, wanted: usize) {
        let guests = |u: &&Unit| u.hover.and_then(|h| h.pad).is_some_and(|p| p.base == base);
        let leaving = self
            .units
            .iter()
            .filter(guests)
            .filter(|u| !u.stays_on(base));
        if leaving.count() >= wanted {
            return;
        }
        let is_done = |u: &Unit| {
            matches!(u.order, Order::Idle)
                && u.hover.is_some_and(|h| h.height == 0)
                && u.hit_points >= self.rules.units[u.kind].hit_points
                && u.flares.left >= self.flare_capacity(u)
        };
        let done =
            (0..self.units.len()).find(|i| guests(&&self.units[*i]) && is_done(&self.units[*i]));
        let (Some(guest), Some(home)) = (done, self.structure(base)) else {
            return;
        };
        let to = self.free_spot(home.rally.unwrap_or(home.in_front()));
        let unit = &mut self.units[guest];
        unit.drive_to(&self.rules.units[unit.kind], &self.map, to, false);
    }

    /// Bewegt alle, die gerade landen, am Boden stehen oder aufsteigen.
    pub(super) fn use_pads(&mut self) {
        let Self {
            units,
            structures,
            map,
            rules,
            ..
        } = self;
        for unit in units {
            let Some(mut hover) = unit.hover else {
                continue;
            };
            let kind = &rules.units[unit.kind];
            let home = hover.pad.and_then(|p| {
                let home = structures.iter().find(|s| s.id == p.base)?;
                Some((home.lane(p.stand), home.entry(kind, p.stand)))
            });
            if hover.height == CLIMB {
                let is_landing = matches!(unit.order, Order::Land { .. });
                let reach = if kind.glides() { GATE } else { HOVER };
                match home {
                    Some((_, entry)) if is_landing && unit.pos.is_within(entry, reach) => {}
                    _ => continue,
                }
            }
            unit.gun.target = None;
            let stays = hover.pad.is_some_and(|p| unit.stays_on(p.base));
            match home {
                Some((lane, _)) if stays && unit.is_lined_up(kind, &lane) => {
                    unit.descend(kind, &mut hover, &lane)
                }
                Some((lane, _)) => unit.ascend(kind, &mut hover, Some(&lane), map),
                None => unit.ascend(kind, &mut hover, None, map),
            }
            unit.hover = Some(hover);
        }
    }

    /// Gebäude, auf dem eine Maschine gerade am Boden steht, ob Flugzeug, Hubschrauber oder Drohne
    pub fn apron_of(&self, unit: &Unit) -> Option<&Structure> {
        if self.is_aloft(unit) {
            return None;
        }
        let pad = unit.hover.and_then(|h| h.pad).map(|p| p.base);
        let base = pad.or_else(|| unit.wing.as_ref()?.base);
        base.and_then(|id| self.structure(id))
    }

    /// Mit einem Flugplatz gehen auch die Maschinen verloren, die darauf stehen. Aus einem Hangar kommen
    /// sie angeschlagen davon.
    pub(super) fn lose_parked(&mut self) {
        let lost: Vec<_> = self
            .structures
            .iter()
            .filter(|s| s.hit_points <= 0)
            .map(|s| (s.id, s.wound, s.perks(&self.rules).cover > 0))
            .collect();
        for (base, wound, is_covered) in lost {
            for index in 0..self.units.len() {
                let parked_on = self.apron_of(&self.units[index]).map(|s| s.id);
                if parked_on != Some(base) {
                    continue;
                }
                let unit = &mut self.units[index];
                unit.hit_points = if is_covered && unit.hit_points > 0 {
                    (unit.hit_points * SALVAGED / 100).max(1)
                } else {
                    0
                };
                unit.wound = wound.or(unit.wound);
            }
        }
    }
}

impl Unit {
    /// Steht, sinkt oder steigt sie gerade? Dann führt [`World::use_pads`] sie.
    pub(super) fn is_low(&self) -> bool {
        self.hover.is_some_and(|h| h.height < CLIMB)
    }

    /// Will sie auf ihrem Platz bei diesem Gebäude bleiben oder dort landen?
    fn stays_on(&self, pad_base: EntityId) -> bool {
        match self.order {
            Order::Idle => true,
            Order::Land { base, .. } => base == pad_base,
            _ => false,
        }
    }

    /// Steht sie auf einem Landeplatz dieses Gebäudes?
    pub fn is_on_pad_of(&self, base: EntityId) -> bool {
        let hover = self.hover.filter(|h| h.height == 0);
        hover
            .and_then(|h| h.pad)
            .is_some_and(|pad| pad.base == base)
    }

    pub(super) fn land_on(&mut self, base: EntityId) {
        self.gun.target = None;
        self.order = if self.is_on_pad_of(base) {
            Order::Idle
        } else {
            Order::Land {
                base,
                route: Route::default(),
            }
        };
    }

    /// Kann sie von hier aus auf ihrem Platz aufsetzen? Eine Drohne, die daran vorbei ist oder zu weit neben
    /// der Bahn fliegt, startet durch.
    fn is_lined_up(&self, kind: &UnitType, lane: &Lane) -> bool {
        let (along, aside) = lane.locate(self.pos);
        let slack = if along > FLARE {
            along
        } else {
            along / 4 + Fx::lit("0.5")
        };
        !kind.glides() || self.pos == lane.stand || along > 0 && aside.abs() <= slack
    }

    fn descend(&mut self, kind: &UnitType, hover: &mut Hover, lane: &Lane) {
        let (along, aside) = lane.locate(self.pos);
        let is_there = self.pos == lane.stand;
        if is_there || !kind.glides() {
            self.speed = Fx::ZERO;
            hover.height = hover.height.saturating_sub(1);
            let rest = lane.stand - self.pos;
            let step = rest.length();
            self.pos = if step <= SETTLE || hover.height == 0 {
                lane.stand
            } else {
                self.pos + rest / step * SETTLE
            };
            // Eine Drohne rollt mit der Nase zur Halle aus und wird dann zum Start herumgedreht.
            self.heading.turn_towards(lane.heading, kind.turn / 2);
            if hover.height == 0 {
                self.order = Order::Idle;
            }
            return;
        }
        let share = (along / GLIDE).clamp(Fx::ZERO, Fx::ONE);
        let wanted = (share * Fx::from_num(CLIMB)).to_num::<u32>();
        hover.height = wanted.clamp(hover.height.saturating_sub(1), hover.height + 1);
        hover.height = hover.height.min(CLIMB - 1);
        let mut drift = Fx::ZERO;
        if along > FLARE {
            let mark = lane.stand + lane.ahead * (along - LOOK_AHEAD);
            self.heading
                .turn_towards((mark - self.pos).angle(), kind.turn);
        } else {
            self.heading
                .turn_towards((-lane.ahead).angle(), kind.turn * 2);
            drift = (aside / 8).clamp(-DRIFT, DRIFT);
        }
        // So schnell, dass sie gerade noch bis zum Platz bremsen kann
        if self.speed * self.speed > kind.acceleration * along.max(Fx::ZERO) {
            self.speed -= kind.acceleration;
        } else if self.speed < kind.speed / 2 {
            self.speed += kind.acceleration;
        }
        self.speed = self.speed.max(Fx::lit("0.05"));
        self.pos += self.heading.unit() * self.speed - lane.aside * drift;
        if along <= self.speed + Fx::lit("0.1") {
            self.pos = lane.stand;
            self.speed = Fx::ZERO;
        }
    }

    /// Hubschrauber steigen auf der Stelle, Drohnen rollen dafür an.
    fn ascend(&mut self, kind: &UnitType, hover: &mut Hover, lane: Option<&Lane>, map: &Map) {
        if !kind.glides() {
            self.speed = Fx::ZERO;
            hover.height += 1;
            return;
        }
        if hover.height == 0
            && let Some(lane) = lane
            && self.heading.turn_towards(lane.heading, kind.turn / 2) > Angle::from_degrees(4).0
        {
            return;
        }
        self.speed = (self.speed + kind.acceleration).min(kind.speed);
        self.pos = map.clamp(self.pos + self.heading.unit() * self.speed);
        if self.speed * 2 > kind.speed {
            hover.height += 1;
        }
    }
}

/// So viel Prozent schneller geht es auf diesem Platz.
pub(super) fn service_of(rules: &Rules, base: Option<&Structure>) -> u32 {
    let service = base.map_or(0, |s| s.perks(rules).service);
    service.unsigned_abs()
}
