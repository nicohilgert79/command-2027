// SPDX-License-Identifier: GPL-3.0-or-later
//! Versorgungsflüge: Transportflugzeuge werfen Nachschub über einer Abwurfzone ab.
//!
//! Sie kommen von jenseits des Kartenrands, fliegen geradeaus über die Zone und verschwinden auf der
//! anderen Seite. Wer sie vorher abschießt, verhindert die Lieferung. Lenken kann sie niemand.

use serde::{Deserialize, Serialize};

use super::ledger::Source;
use super::{EntityId, Event, Order, PlayerId, TICKS_PER_SECOND, World};
use crate::map::Map;
use crate::num::{Fx, Vec2};
use crate::rules::Role;

/// So weit jenseits des Kartenrands beginnt und endet ein Flug.
const APPROACH: Fx = Fx::const_from_int(90);
/// So lange hängen die Kisten am Fallschirm.
pub const FALL_TICKS: u32 = 5 * TICKS_PER_SECOND;
/// So weit vor der Zone gehen die Kisten von Bord, sie fliegen noch ein Stück mit.
const LEAD: Fx = Fx::const_from_int(14);

/// Stand einer Abwurfzone, bei allen anderen Gebäuden leer.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Zone {
    /// Ticks seit dem letzten Flug.
    pub waited: u32,
    /// Ticks, bis die abgeworfenen Kisten am Boden sind, 0 ohne Kisten in der Luft.
    falling: u32,
}

impl World {
    /// Lässt alle Abwurfzonen einen Tick laufen. `running` sagt je Spieler, ob sein Strom reicht.
    pub(super) fn schedule_flights(&mut self, running: &[bool]) {
        for index in 0..self.structures.len() {
            let structure = &mut self.structures[index];
            let Some(airdrop) = self.rules.structures[structure.kind].airdrop else {
                continue;
            };
            if !structure.is_complete(&self.rules) {
                continue;
            }
            let (id, owner, at) = (structure.id, structure.owner, structure.area.centre());
            let zone = &mut structure.zone;
            let has_landed = zone.falling == 1;
            zone.falling = zone.falling.saturating_sub(1);
            let mut is_due = false;
            if running[usize::from(owner.0)] {
                zone.waited += 1;
                is_due = zone.waited >= airdrop.interval;
                if is_due {
                    zone.waited = 0;
                }
            }
            if has_landed {
                self.deliver(owner, id, Source::Airdrop, airdrop.supplies);
            }
            if is_due {
                self.send_transport(owner, id, at);
            }
        }
    }

    fn send_transport(&mut self, player: PlayerId, zone: EntityId, at: Vec2) {
        let faction = self.players[usize::from(player.0)].faction;
        let Some(kind) = self.rules.find(faction, Role::CargoPlane) else {
            return;
        };
        // Quer zur Richtung des Gegners, so bleibt das Flugzeug über der eigenen Seite.
        let towards = self.map.centre() - self.players[usize::from(player.0)].start;
        let across = towards.perp() / towards.length().max(Fx::ONE);
        // Der kürzere Anflug, dann ist es schneller außer Gefahr.
        let ends = [across, across * Fx::from_num(-1)].map(|way| beyond(&self.map, at, way));
        let [near, far] = if (ends[0] - at).length() <= (ends[1] - at).length() {
            ends
        } else {
            [ends[1], ends[0]]
        };
        let way = far - near;
        let heading = way.angle();
        self.spawn(player, kind, near, heading);
        let plane = self.units.last_mut().expect("gerade angefügt");
        plane.order = Order::Airdrop {
            zone: Some(zone),
            at: at - way / way.length() * LEAD,
            exit: far,
        };
    }

    /// Wirft ab, wo ein Flugzeug seine Zone erreicht hat, und nimmt heimgekehrte aus dem Spiel.
    pub(super) fn drop_supplies(&mut self) {
        let mut dropped = Vec::new();
        self.units.retain_mut(|unit| {
            let Order::Airdrop { zone, at, exit } = &mut unit.order else {
                return true;
            };
            let has_passed = |mark: Vec2| {
                let (left, ahead) = (mark - unit.pos, unit.heading.unit());
                left.x * ahead.x + left.y * ahead.y <= 0
            };
            if zone.is_some() && has_passed(*at) {
                dropped.extend(zone.take().map(|zone| (unit.id, zone)));
            }
            !has_passed(*exit)
        });
        for (unit, zone) in dropped {
            // Ohne Zone fliegt es mit seiner Ladung wieder heim.
            let Some(index) = self.structure_index(zone) else {
                continue;
            };
            self.structures[index].zone.falling = FALL_TICKS;
            let structure = zone;
            self.events.push(Event::Dropped { unit, structure });
        }
    }
}

/// Punkt jenseits des Kartenrands in Richtung `way`.
fn beyond(map: &Map, from: Vec2, way: Vec2) -> Vec2 {
    let step = way * Fx::from_num(4);
    let mut pos = from;
    while map.is_inside(pos) {
        pos += step;
    }
    pos + way * APPROACH
}
