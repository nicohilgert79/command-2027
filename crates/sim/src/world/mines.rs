// SPDX-License-Identifier: GPL-3.0-or-later
//! Minenfelder: Sie treffen nur Fahrzeuge, und der Gegner sieht sie erst, wenn ein Pionier, ein
//! Spähwagen oder eine Aufklärungsdrohne sie entdeckt oder wenn die erste hochgeht.

use serde::{Deserialize, Serialize};

use super::ledger::Thing;
use super::{
    Event, Order, PlayerId, Players, REACH, Structure, TICKS_PER_SECOND, Unit, World, Wound, bit,
};
use crate::Vec2;
use crate::map::Gait;
use crate::rules::{Form, Role, UnitType};

/// Pause zwischen zwei Explosionen im selben Feld.
const PAUSE: u32 = 22;
/// So lange braucht ein Pionier für eine Mine.
const CLEARING_TICKS: u32 = TICKS_PER_SECOND;
/// Aus dieser Nähe entdecken Pioniere und Spähwagen Minen, und so weit reicht der Blick einer Aufklärungsdrohne, in
/// Zellen.
const PROBE_SIGHT: i32 = 7;
const DRONE_SIGHT: i32 = 13;

/// Zustand eines Minenfelds, bei allen anderen Bauwerken leer.
#[derive(Clone, Debug, Default, Hash, Serialize, Deserialize)]
pub struct Mines {
    /// So viele liegen noch.
    pub left: u32,
    pause: u32,
    /// Arbeit an der nächsten Mine, die ein Pionier räumt
    cleared: u32,
    /// Wer davon weiß
    known_to: Players,
}

impl Mines {
    pub(super) fn laid(count: u32, known_to: Players) -> Self {
        Self {
            left: count,
            known_to,
            ..Self::default()
        }
    }
}

impl Structure {
    /// Weiß dieser Spieler, dass hier etwas steht? Nur Minen bleiben verborgen.
    pub(super) fn is_known_to(&self, player: PlayerId) -> bool {
        self.form != Form::Minefield || self.mines.known_to & bit(player) != 0
    }

    /// Weiß es wenigstens einer von diesen?
    pub(super) fn is_known_to_any(&self, players: Players) -> bool {
        self.form != Form::Minefield || self.mines.known_to & players != 0
    }

    pub(super) fn reveal_to(&mut self, players: Players) -> bool {
        let is_new = players & !self.mines.known_to != 0;
        self.mines.known_to |= players;
        is_new
    }
}

impl UnitType {
    /// So viele Zellen weit entdeckt diese Einheit gerade Minen, 0 heißt gar nicht.
    pub(super) fn mine_sight(&self, unit: &Unit) -> i32 {
        match self.role {
            Role::Engineer | Role::ScoutVehicle => PROBE_SIGHT,
            Role::ReconDrone | Role::DroneTeam if self.sees_by_drone(unit) => DRONE_SIGHT,
            _ => 0,
        }
    }
}

impl World {
    /// Fahrzeuge lösen fremde Minen aus.
    pub(super) fn trigger_mines(&mut self) {
        if self.is_truce() {
            return;
        }
        let mut has_changed = false;
        for index in 0..self.structures.len() {
            let field = &mut self.structures[index];
            field.mines.pause = field.mines.pause.saturating_sub(1);
            let field = &self.structures[index];
            let faction = self.players[usize::from(field.owner.0)].faction;
            let mines = self.rules.structures[field.kind].mines;
            let weapon = mines.map(|m| m.weapon_of(faction));
            let Some(weapon) = weapon.filter(|_| field.is_complete(&self.rules)) else {
                continue;
            };
            if field.mines.left == 0 || field.mines.pause > 0 {
                continue;
            }
            let (id, owner, area, field) = (field.id, field.owner, field.area, field.kind);
            let victim = self.units.iter().position(|u| {
                let kind = &self.rules.units[u.kind];
                let drives = !kind.flies() && kind.gait() != Gait::Walking && u.speed > 0;
                self.teams.are_foes(u.owner, owner) && drives && area.contains(u.pos)
            });
            let Some(victim) = victim else {
                continue;
            };
            let luck = self.rng.below(100) as i32;
            let armor = self.rules.units[self.units[victim].kind].armor;
            let mine = &self.rules.weapons[weapon];
            let damage = self.rules.damage_against(mine, armor, 100, luck);
            let wound = Wound {
                owner,
                shooter: id,
                by: Thing::Structure(field),
                tick: self.tick,
            };
            let unit = &mut self.units[victim];
            unit.injure(damage, wound);
            self.events.push(Event::Impact {
                pos: unit.pos,
                way: Vec2::ZERO,
                weapon,
                hit: Some(unit.id),
                airborne: false,
            });
            let party = self.teams.allies_of(unit.owner);
            let field = &mut self.structures[index];
            field.mines.left -= 1;
            field.mines.pause = PAUSE;
            has_changed |= field.reveal_to(party) || field.mines.left == 0;
        }
        if has_changed {
            self.remove_spent_mines();
        }
    }

    /// Pioniere am Rand eines entdeckten Felds räumen es.
    pub(super) fn clear_mines(&mut self) {
        let mut has_changed = false;
        for unit in &self.units {
            let Order::Work { structure, .. } = unit.order else {
                continue;
            };
            let index = self
                .structures
                .binary_search_by_key(&structure, |s| s.id)
                .ok();
            let Some(field) = index.map(|i| &mut self.structures[i]) else {
                continue;
            };
            let is_mined =
                field.form == Form::Minefield && self.teams.are_foes(field.owner, unit.owner);
            if is_mined && field.area.is_within(unit.pos, REACH) {
                field.mines.cleared += 1;
                if field.mines.cleared >= CLEARING_TICKS {
                    field.mines.cleared = 0;
                    field.mines.left = field.mines.left.saturating_sub(1);
                    has_changed |= field.mines.left == 0;
                }
            }
        }
        if has_changed {
            self.remove_spent_mines();
        }
    }

    fn remove_spent_mines(&mut self) {
        self.structures
            .retain(|s| s.form != Form::Minefield || s.mines.left > 0);
        self.mark_mines();
    }

    /// Überträgt auf die Karte, wer wo Minen kennt und deshalb einen Bogen darum macht.
    pub(super) fn mark_mines(&mut self) {
        let fields = self.structures.iter();
        let fields = fields.filter(|s| s.form == Form::Minefield);
        let known = fields.map(|s| (s.area, s.mines.known_to & self.teams.foes_of(s.owner)));
        self.map.set_dangers(known);
    }

    /// Kann ein Pionier dieses Spielers hier Minen räumen?
    pub(super) fn is_clearable(&self, player: PlayerId, structure: &Structure) -> bool {
        structure.form == Form::Minefield
            && self.teams.are_foes(structure.owner, player)
            && structure.is_known_to(player)
    }
}
