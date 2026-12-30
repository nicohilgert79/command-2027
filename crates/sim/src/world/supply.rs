// SPDX-License-Identifier: GPL-3.0-or-later
//! Wirtschaft: Transporter holen Kisten aus den Lagern und bringen sie zum Nachschubzentrum.

use serde::{Deserialize, Serialize};

use super::ledger::Source;
use super::{
    EntityId, Order, Place, PlayerId, REACH, Route, Sight, Structure, TICKS_PER_SECOND, World,
};
use crate::bulk::Profile;
use crate::map::{Area, Facing};
use crate::num::{Fx, Vec2};
use crate::rules::{DataError, Role, Rules};

/// Wert einer Kiste.
pub const BOX_VALUE: u32 = 75;
/// Breite und Tiefe eines Lagers in Zellen.
/// Breite und Tiefe in Zellen. Auf der Karte kann ein Lager auch hochkant stehen.
pub const DEPOT_SIZE: (i32, i32) = (5, 3);
const LOAD_TICKS_PER_BOX: u32 = TICKS_PER_SECOND;
const UNLOAD_TICKS: u32 = 2 * TICKS_PER_SECOND;
/// So weit fährt ein Transporter von sich aus zum nächsten Lager.
const SEARCH_RADIUS: Fx = Fx::const_from_int(120);

/// Nachschublager auf der Karte. Es gehört niemandem und verschwindet, sobald es leer ist.
#[derive(Clone, Debug, Hash, Serialize, Deserialize)]
pub struct Depot {
    pub id: EntityId,
    pub area: Area,
    pub boxes: u32,
    /// Bestand zu Beginn der Partie.
    pub initial_boxes: u32,
}

impl World {
    pub(super) fn add_depot(
        &mut self,
        at: Vec2,
        facing: Facing,
        boxes: u32,
    ) -> Result<(), DataError> {
        let area = Area::around(at, facing.turn(DEPOT_SIZE));
        if boxes == 0 || !self.map.is_buildable(area) {
            return Err(DataError(format!(
                "Nachschublager bei {} m, {} m ist leer oder hat zu wenig Platz",
                at.x, at.y
            )));
        }
        self.map.occupy(area, Facing::default());
        let profile = Profile::uniform(facing.turn(DEPOT_SIZE), true);
        self.map.erect(&profile, area, Facing::default());
        let id = self.new_id();
        self.depots.push(Depot {
            id,
            area,
            boxes,
            initial_boxes: boxes,
        });
        Ok(())
    }

    pub(super) fn start_hauling(&mut self, player: PlayerId, ids: &[EntityId], at: EntityId) {
        let centre = self.owned_structure(player, at).filter(|i| {
            let structure = &self.structures[*i];
            self.rules.structures[structure.kind].takes_supplies
        });
        // Nach dem Abliefern am Zentrum geht es beim nächstgelegenen Lager weiter.
        let sight = self.sight_of(player);
        let depot = match centre {
            Some(index) => nearest_depot(sight, self.structures[index].area.centre()),
            None if sight.depot(at).is_some() => Some(at),
            None => return,
        };
        for index in self.owned_with(player, ids, Role::SupplyTruck) {
            let unit = &mut self.units[index];
            let full = unit.cargo == self.rules.units[unit.kind].cargo;
            let returning = full || (centre.is_some() && unit.cargo > 0);
            unit.stuck = 0;
            // Ohne Lager in der Nähe steht hier das Zentrum. `haul` merkt nach dem Abliefern,
            // dass das kein Lager ist, und lässt den Transporter warten.
            unit.order = supply_order(depot.unwrap_or(at), returning);
        }
    }

    /// Transporter am Ziel laden oder entladen einen Tick.
    pub(super) fn haul(&mut self) {
        for index in 0..self.units.len() {
            self.haul_one(index);
        }
        let map = &mut self.map;
        self.depots.retain(|depot| {
            if depot.boxes == 0 {
                map.vacate(depot.area);
            } else if depot.boxes * 2 <= depot.initial_boxes {
                // Die obere Lage ist abgetragen, über die untere schießt man hinweg.
                map.level(depot.area);
            }
            depot.boxes > 0
        });
    }

    fn haul_one(&mut self, index: usize) {
        let unit = &mut self.units[index];
        let Order::Supply {
            depot,
            returning,
            waited,
            ..
        } = &mut unit.order
        else {
            return;
        };
        let found = self.depots.iter_mut().find(|d| d.id == *depot);
        // Ein Lager, das im selben Tick leer wurde, ist noch in der Liste.
        let found = found.filter(|d| d.boxes > 0);
        if !*returning && found.is_none() {
            // Das Lager ist aufgebraucht. Im Nebel stellt sich das erst vor Ort heraus.
            let sight = &self.sights[self.teams.of(unit.owner)];
            if sight
                .depot(*depot)
                .is_some_and(|d| !sight.sees_part_of(d.area))
            {
                return;
            }
            unit.order = if unit.cargo > 0 {
                supply_order(*depot, true)
            } else {
                fetch_supplies(sight, unit.pos).unwrap_or(Order::Idle)
            };
            return;
        }

        let centre = nearest_centre(&self.structures, &self.rules, unit.owner, unit.pos);
        let stop = if *returning {
            centre.map(|c| c.area)
        } else {
            found.as_ref().map(|d| d.area)
        };
        let has_reached = stop.is_some_and(|area| {
            Place::Area(area).is_within(unit.pos, REACH) && self.map.is_open(unit.pos)
        });
        if !has_reached {
            *waited = 0;
            return;
        }
        *waited += 1;
        if *returning {
            let haul = centre.map_or(0, |c| c.perks(&self.rules).haul);
            if *waited >= UNLOAD_TICKS / if haul > 0 { 2 } else { 1 } {
                let supplies = unit.cargo * BOX_VALUE * (100 + haul as u32) / 100;
                unit.cargo = 0;
                (*returning, *waited) = (false, 0);
                let (owner, id) = (unit.owner, unit.id);
                self.deliver(owner, id, Source::Depot, supplies);
            }
        } else if let Some(depot) = found.filter(|_| *waited >= LOAD_TICKS_PER_BOX) {
            depot.boxes -= 1;
            unit.cargo += 1;
            *waited = 0;
            *returning = unit.cargo >= self.rules.units[unit.kind].cargo;
        }
    }
}

fn supply_order(depot: EntityId, returning: bool) -> Order {
    Order::Supply {
        depot,
        returning,
        waited: 0,
        route: Route::default(),
    }
}

/// Auftrag, das nächste entdeckte Lager im Umkreis anzufahren.
pub(super) fn fetch_supplies(sight: &Sight, from: Vec2) -> Option<Order> {
    nearest_depot(sight, from).map(|depot| supply_order(depot, false))
}

fn nearest_depot(sight: &Sight, from: Vec2) -> Option<EntityId> {
    sight
        .depots()
        .iter()
        .filter(|d| d.boxes > 0 && d.area.is_within(from, SEARCH_RADIUS))
        .min_by_key(|d| ((d.area.nearest_point(from) - from).length_sq_raw(), d.id))
        .map(|d| d.id)
}

/// Nächstes fertiges Nachschubzentrum dieses Spielers.
pub(super) fn nearest_centre<'a>(
    structures: &'a [Structure],
    rules: &Rules,
    owner: PlayerId,
    from: Vec2,
) -> Option<&'a Structure> {
    structures
        .iter()
        .filter(|s| s.owner == owner && s.is_complete(rules))
        .filter(|s| rules.structures[s.kind].takes_supplies)
        .min_by_key(|s| ((s.area.nearest_point(from) - from).length_sq_raw(), s.id))
}
