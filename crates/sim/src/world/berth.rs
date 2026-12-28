// SPDX-License-Identifier: GPL-3.0-or-later
//! Besatzungen: Trupps in Bunkern und Schützenpanzern.
//!
//! Wer an Bord ist, bleibt in der Liste der Einheiten, nimmt aber an nichts teil: Niemand sieht oder
//! trifft ihn, und er steht niemandem im Weg. Aus einem Bunker schießt er heraus.

use super::{EntityId, Order, Place, PlayerId, REACH, Unit, World};
use crate::num::{Angle, Fx, Vec2};
use crate::rules::Mobility;

/// Platz eines Trupps, der irgendwo mitfährt oder etwas besetzt hält.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct Berth {
    /// Fahrzeug oder Gebäude
    pub carrier: EntityId,
    /// Kann er von dort schießen?
    pub fights: bool,
}

/// Was ein Träger bietet.
struct Carrier {
    place: Place,
    seats: usize,
    fights: bool,
}

/// So viel seiner Kraft bleibt einem Trupp in Prozent, wenn sein Bunker oder Fahrzeug zerstört wird.
const SURVIVING_PERCENT: i32 = 50;

impl World {
    /// Trupps an Bord dieses Fahrzeugs oder Gebäudes.
    pub fn crew_of(&self, carrier: EntityId) -> impl Iterator<Item = &Unit> {
        let units = self.units.iter();
        units.filter(move |u| u.aboard.is_some_and(|b| b.carrier == carrier))
    }

    /// So viele Trupps passen hinein, bei allem anderen 0.
    pub fn seats_of(&self, carrier: EntityId) -> usize {
        self.carrier(carrier).map_or(0, |c| c.seats)
    }

    fn carrier(&self, id: EntityId) -> Option<Carrier> {
        if let Some(unit) = self.unit(id) {
            let seats = self.rules.units[unit.kind].seats as usize;
            return Some(Carrier {
                place: Place::Point(unit.pos),
                seats,
                fights: false,
            });
        }
        let structure = self.structure(id)?;
        let is_open = structure.is_complete(&self.rules);
        let seats = self.rules.structures[structure.kind].garrison as usize;
        Some(Carrier {
            place: Place::Area(structure.area),
            seats: if is_open { seats } else { 0 },
            fights: true,
        })
    }

    fn owner_of(&self, id: EntityId) -> Option<PlayerId> {
        let unit = self.unit(id).map(|u| u.owner);
        unit.or_else(|| self.structure(id).map(|s| s.owner))
    }

    /// Schickt Trupps an Bord. Mehr, als hineinpassen, nehmen den Befehl nicht an.
    pub(super) fn board(&mut self, player: PlayerId, units: &[EntityId], carrier: EntityId) {
        if self.owner_of(carrier) != Some(player) {
            return;
        }
        let Some(Carrier { place, seats, .. }) = self.carrier(carrier) else {
            return;
        };
        let at = place.aim_point(Vec2::ZERO);
        let mut squads = self.owned(player, units);
        squads.retain(|i| self.rules.units[self.units[*i].kind].mobility == Mobility::Foot);
        squads.sort_by_key(|i| {
            let unit = &self.units[*i];
            ((unit.pos - at).length_sq_raw(), unit.id)
        });
        let free = seats.saturating_sub(self.crew_of(carrier).count());
        for index in squads.into_iter().take(free) {
            self.units[index].order = Order::board(carrier);
            self.units[index].stuck = 0;
        }
    }

    /// Alle steigen aus.
    pub(super) fn unload(&mut self, player: PlayerId, carrier: EntityId) {
        if self.owner_of(carrier) == Some(player) {
            self.disembark(carrier, 100);
        }
    }

    /// Wer sein Fahrzeug oder seinen Bunker erreicht hat, steigt ein. Alle an Bord fahren mit.
    pub(super) fn embark(&mut self) {
        for index in 0..self.units.len() {
            if let Order::Board { carrier, .. } = self.units[index].order {
                let unit = &self.units[index];
                let target = self.carrier(carrier);
                let target = target.filter(|c| self.crew_of(carrier).count() < c.seats);
                let Some(target) = target else {
                    self.units[index].order = Order::Idle;
                    continue;
                };
                if target.place.is_within(unit.pos, REACH) {
                    let unit = &mut self.units[index];
                    unit.order = Order::Idle;
                    unit.plan = Default::default();
                    unit.gun.target = None;
                    unit.speed = Fx::ZERO;
                    unit.aboard = Some(Berth {
                        carrier,
                        fights: target.fights,
                    });
                }
            }
            if let Some(berth) = self.units[index].aboard {
                let place = self.carrier(berth.carrier).map(|c| match c.place {
                    Place::Point(pos) => pos,
                    Place::Area(area) => area.centre(),
                });
                let unit = &mut self.units[index];
                unit.pos = place.unwrap_or(unit.pos);
                unit.velocity = Vec2::ZERO;
                unit.post = None;
            }
        }
    }

    /// Setzt die Trupps eines Trägers ab. Ihnen bleibt `percent` ihrer Kraft.
    pub(super) fn disembark(&mut self, carrier: EntityId, percent: i32) {
        let crew: Vec<EntityId> = self.crew_of(carrier).map(|u| u.id).collect();
        let behind = self.unit(carrier).map(|u| {
            let radius = self.rules.units[u.kind].radius;
            u.pos - u.heading.unit() * (radius + Fx::from_num(3))
        });
        for id in crew {
            let index = self.unit_index(id).expect("gerade gefunden");
            let kind = &self.rules.units[self.units[index].kind];
            let from = self.units[index].pos;
            // Aus einem Fahrzeug steigt man hinten aus, wenn dort Platz ist.
            let door = behind.filter(|at| self.map.is_open_for(*at, kind.gait()));
            let spot = self.free_spot(door.unwrap_or(from));
            let unit = &mut self.units[index];
            unit.aboard = None;
            unit.pos = door.unwrap_or(from);
            unit.heading = if door.is_some() {
                (unit.pos - from).angle()
            } else {
                Angle::default()
            };
            unit.hit_points = (unit.hit_points * percent / 100).max(1);
            unit.drive_to(kind, &self.map, spot, false);
        }
    }

    /// Wessen Fahrzeug oder Bunker es nicht mehr gibt, der kommt angeschlagen heraus.
    pub(super) fn abandon_wrecks(&mut self) {
        let berths = self.units.iter().filter_map(|u| u.aboard);
        let lost: Vec<EntityId> = berths
            .map(|b| b.carrier)
            .filter(|id| self.unit(*id).is_none() && self.structure(*id).is_none())
            .collect();
        for carrier in lost {
            self.disembark(carrier, SURVIVING_PERCENT);
        }
    }
}

impl Unit {
    /// Steht sie draußen, wo man sie sehen und treffen kann?
    pub fn is_outside(&self) -> bool {
        self.aboard.is_none()
    }
}

impl Order {
    fn board(carrier: EntityId) -> Self {
        Self::Board {
            carrier,
            route: Default::default(),
        }
    }
}
