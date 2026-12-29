// SPDX-License-Identifier: GPL-3.0-or-later
//! Trupps, die Angriffsdrohnen steuern.
//!
//! Ein Trupp hat nur wenige Drohnen dabei und macht im Stand eine nach der anderen startklar. Er
//! lenkt immer nur eine und kann dabei weder gehen noch etwas anderes tun. Fällt er, oder reißt ein
//! Störsender die Verbindung ab, stürzt die Drohne in der Nähe ab.

use serde::{Deserialize, Serialize};

use super::recon::emitters;
use super::{Event, Projectile, Unit, World};
use crate::map::CELL_SIZE;
use crate::num::{Fx, Vec2};
use crate::rng::Rng;

/// So weit daneben schlägt eine Drohne ohne Lenkung ein, mindestens und höchstens.
const DRIFT: (Fx, Fx) = (Fx::const_from_int(14), Fx::const_from_int(30));
/// Umkreis in Zellen, den ihre Kamera im Flug zeigt.
pub(super) const CAMERA_SIGHT: i32 = 24 / CELL_SIZE;
/// Von selbst startet ein Trupp nur gegen Ziele, bei denen seine Drohne mindestens so viel Prozent ihrer
/// Wirkung hat. Für einzelne Schützen sind sie zu schade.
pub(super) const WORTHWHILE: i32 = 50;

/// Drohnen, die ein Trupp bei sich hat.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Drones {
    /// Startklar
    pub ready: u32,
    /// Ist gerade eine in der Luft?
    pub is_flying: bool,
    /// So viele Ticks arbeitet er schon an der nächsten.
    work: u32,
}

impl Drones {
    pub(super) fn full(count: u32) -> Self {
        Self {
            ready: count,
            is_flying: false,
            work: 0,
        }
    }

    pub(super) fn launch(&mut self) {
        self.ready -= 1;
        self.is_flying = true;
    }
}

impl Unit {
    /// Steuert sie gerade eine Drohne ins Ziel?
    pub fn is_piloting(&self) -> bool {
        self.drones.is_some_and(|d| d.is_flying)
    }

    /// Starten kann ein Trupp nur im Stand, und nur, wenn er die Hände frei hat.
    pub(super) fn can_launch(&self) -> bool {
        let is_free = |d: Drones| d.ready > 0 && !d.is_flying && self.velocity == Vec2::ZERO;
        self.drones.is_none_or(is_free)
    }
}

impl Projectile {
    /// Drohne eines Trupps, der sie noch in der Hand hat
    pub fn is_steered(&self) -> bool {
        self.is_piloted && !self.is_jammed
    }

    /// Ohne Lenkung fliegt sie noch ein Stück weiter und schlägt neben ihrem Ziel ein.
    fn lose_control(&mut self, rng: &mut Rng) {
        self.is_jammed = true;
        self.target = None;
        let left = Fx::from_num(self.ticks_left);
        let drift = DRIFT.0 + (DRIFT.1 - DRIFT.0) * rng.fraction();
        self.velocity += rng.angle().unit() * drift / left;
    }
}

impl World {
    /// Drohnen im Anflug verlieren im Umkreis eines Störsenders ihr Ziel und stürzen daneben ab,
    /// ebenso die eines gefallenen Trupps.
    pub(super) fn divert_drones(&mut self) {
        let rules = &self.rules;
        let is_drone = |weapon: usize| rules.weapons[weapon].is_drone;
        if !self.projectiles.iter().any(|p| is_drone(p.weapon)) {
            return;
        }
        let emitters = emitters(rules, self.teams, &self.units);
        for shell in &mut self.projectiles {
            if shell.is_jammed || !is_drone(shell.weapon) {
                continue;
            }
            let pilot = self.units.binary_search_by_key(&shell.shooter, |u| u.id);
            if shell.is_piloted && pilot.is_err() {
                shell.lose_control(&mut self.rng);
            } else if emitters.iter().any(|e| e.disturbs(shell.owner, shell.pos)) {
                shell.lose_control(&mut self.rng);
                self.events.push(Event::Jammed {
                    owner: shell.owner,
                    pos: shell.pos,
                    weapon: shell.weapon,
                });
            }
        }
    }

    /// Wer keine Drohne mehr in der Luft hat, bekommt die Hände frei und macht im Stand die nächste
    /// startklar.
    pub(super) fn ready_drones(&mut self) {
        let Self {
            rules,
            units,
            projectiles,
            ..
        } = self;
        for unit in units {
            let has_view = unit.aboard.is_none_or(|b| b.fights);
            let is_calm = has_view && unit.velocity == Vec2::ZERO;
            let Some((drones, kit)) = unit.drones.as_mut().zip(rules.units[unit.kind].drones)
            else {
                continue;
            };
            drones.is_flying = projectiles
                .iter()
                .any(|p| p.is_steered() && p.shooter == unit.id);
            if drones.is_flying || !is_calm || drones.ready >= kit.count {
                continue;
            }
            drones.work += 1;
            if drones.work >= kit.assembly {
                drones.work = 0;
                drones.ready += 1;
            }
        }
    }
}
