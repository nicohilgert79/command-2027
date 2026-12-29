// SPDX-License-Identifier: GPL-3.0-or-later
//! Besatzungen: Trupps in Bunkern, Häusern und Schützenpanzern.
//!
//! Wer an Bord ist, bleibt in der Liste der Einheiten, nimmt aber an nichts teil: Niemand sieht oder
//! trifft ihn, und er steht niemandem im Weg. Aus einem Bunker oder Haus schießt er heraus.

use serde::{Deserialize, Serialize};

use super::{EntityId, Order, Place, PlayerId, REACH, Unit, World};
use crate::num::{Angle, Fx, Vec2};
use crate::rules::Mobility;

/// Platz eines Trupps, der irgendwo mitfährt oder etwas besetzt hält.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Berth {
    /// Fahrzeug oder Gebäude
    pub carrier: EntityId,
    /// Kann er von dort schießen?
    pub fights: bool,
}

/// Was ein Träger bietet.
struct Carrier {
    place: Place,
    /// Wem er gehört. Ein leeres Haus steht allen offen.
    owner: Option<PlayerId>,
    seats: usize,
    fights: bool,
}

/// So viel seiner Kraft bleibt einem Trupp in Prozent, wenn sein Bunker oder Fahrzeug zerstört wird.
const SURVIVING_PERCENT: i32 = 50;

/// So weit stehen Trupps im Graben mindestens auseinander.
const TRENCH_ROOM: Fx = Fx::const_from_int(4);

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
                owner: Some(unit.owner),
                seats,
                fights: false,
            });
        }
        if let Some(house) = self.house(id) {
            let seats = self.rules.houses[house.kind].garrison as usize;
            return house.is_standing().then(|| Carrier {
                place: Place::Area(house.area),
                owner: self.crew_of(id).next().map(|u| u.owner),
                seats,
                fights: true,
            });
        }
        let structure = self.structure(id)?;
        let is_open = structure.is_complete(&self.rules);
        let seats = self.rules.structures[structure.kind].garrison as usize;
        Some(Carrier {
            place: Place::Area(structure.area),
            owner: Some(structure.owner),
            seats: if is_open { seats } else { 0 },
            fights: true,
        })
    }

    /// Schickt Trupps an Bord. Mehr, als hineinpassen, nehmen den Befehl nicht an.
    pub(super) fn board(&mut self, player: PlayerId, units: &[EntityId], carrier: EntityId) {
        let Some(Carrier {
            place,
            owner,
            seats,
            ..
        }) = self.carrier(carrier)
        else {
            return;
        };
        if owner.is_some_and(|o| o != player) {
            return;
        }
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
        if self.carrier(carrier).and_then(|c| c.owner) == Some(player) {
            self.disembark(carrier, 100);
        }
    }

    /// Ein Trupp steigt aus, die anderen bleiben.
    pub(super) fn alight(&mut self, player: PlayerId, squad: EntityId) {
        let unit = self.unit(squad).filter(|u| u.owner == player);
        if let Some(berth) = unit.and_then(|u| u.aboard) {
            self.set_down(squad, berth.carrier, 100);
        }
    }

    /// Wer sein Fahrzeug oder seinen Bunker erreicht hat, steigt ein. Alle an Bord fahren mit.
    pub(super) fn embark(&mut self) {
        for index in 0..self.units.len() {
            if let Order::Board { carrier, .. } = self.units[index].order {
                let unit = &self.units[index];
                let target = self.carrier(carrier);
                let target = target.filter(|c| {
                    let is_welcome = c.owner.is_none_or(|o| o == unit.owner);
                    is_welcome && self.crew_of(carrier).count() < c.seats
                });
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
        for squad in crew {
            self.set_down(squad, carrier, percent);
        }
    }

    fn set_down(&mut self, squad: EntityId, carrier: EntityId, percent: i32) {
        let behind = self.unit(carrier).map(|u| {
            let radius = self.rules.units[u.kind].radius;
            u.pos - u.heading.unit() * (radius + Fx::from_num(3))
        });
        let house = self.house(carrier).map(|h| h.area);
        let bunker = self.structure(carrier).map(|s| s.area);
        let index = self.unit_index(squad).expect("gerade gefunden");
        let kind = &self.rules.units[self.units[index].kind];
        let from = self.units[index].pos;
        // Aus einem Fahrzeug steigt man hinten aus, wenn dort Platz ist.
        let door = behind.filter(|at| self.map.is_open_for(*at, kind.gait()));
        // Mündet ein Graben in den Bunker, geht es dort hinaus und bleibt der Trupp in Deckung.
        let trench = bunker.and_then(|area| self.map.trench_beside(area, from));
        let door = door.or(trench);
        let spot = match trench.map(|at| self.map.trench_formation(at, self.units.len())) {
            Some(slots) => {
                let others = self.units.iter().filter(|u| u.is_outside());
                let taken: Vec<Vec2> = others.map(Unit::destination).collect();
                let is_free = |s: &Vec2| !taken.iter().any(|t| t.is_within(*s, TRENCH_ROOM));
                slots.into_iter().find(is_free)
            }
            None => None,
        };
        let spot = spot.unwrap_or_else(|| self.free_spot(door.unwrap_or(from)));
        // Aus einem Haus geht es auf der Seite hinaus, auf der dieser Platz liegt.
        let door = door.or(house.map(|area| area.nearest_point(spot)));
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

    /// Wessen Fahrzeug, Bunker oder Haus es nicht mehr gibt, der kommt angeschlagen heraus.
    pub(super) fn abandon_wrecks(&mut self) {
        let berths = self.units.iter().filter_map(|u| u.aboard);
        let lost: Vec<EntityId> = berths
            .map(|b| b.carrier)
            .filter(|id| self.carrier(*id).is_none())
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
