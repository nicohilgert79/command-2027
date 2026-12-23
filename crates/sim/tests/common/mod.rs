// SPDX-License-Identifier: GPL-3.0-or-later
//! Hilfen für Tests mit den ausgelieferten Spieldaten.
#![allow(dead_code)] // nicht jede Testdatei braucht alles

use std::sync::Arc;

use rts_sim::rules::{Role, RuleFiles};
use rts_sim::{Command, EntityId, Map, PlayerCommand, PlayerId, Rules, Scenario, World};

pub const FILES: RuleFiles = RuleFiles {
    units: include_str!("../../../../game/data/units.ron"),
    weapons: include_str!("../../../../game/data/weapons.ron"),
    damage: include_str!("../../../../game/data/damage.ron"),
    structures: include_str!("../../../../game/data/structures.ron"),
};
const SKIRMISH: &str = include_str!("../../../../game/data/skirmish.ron");
const MAP: &str = include_str!("../../../../game/data/maps/flusstal.txt");

pub fn rules() -> Rules {
    Rules::from_ron(&FILES).unwrap()
}

pub fn world_with(change: impl FnOnce(&mut Scenario)) -> World {
    let mut scenario = Scenario::from_ron(SKIRMISH).unwrap();
    change(&mut scenario);
    let map = Map::from_text(MAP).unwrap();
    World::new(Arc::new(rules()), map, &scenario).unwrap()
}

/// Ändert die Startzahl einer Rolle.
pub fn set_count(scenario: &mut Scenario, role: Role, count: u32) {
    for squad in scenario.army.iter_mut().filter(|s| s.role == role) {
        squad.count = count;
    }
}

pub fn units_of(world: &World, player: u8) -> Vec<EntityId> {
    let owned = world.units().iter().filter(|u| u.owner == PlayerId(player));
    owned.map(|u| u.id).collect()
}

pub fn with_role(world: &World, player: u8, role: Role) -> Vec<EntityId> {
    let mut units = units_of(world, player);
    units.retain(|id| world.rules().units[world.unit(*id).unwrap().kind].role == role);
    units
}

pub fn by(player: u8, command: Command) -> PlayerCommand {
    let player = PlayerId(player);
    PlayerCommand { player, command }
}

/// Rechnet weiter, bis die Bedingung gilt. Liefert die Zahl der Ticks.
pub fn run_until(world: &mut World, limit: u32, done: impl Fn(&World) -> bool) -> u32 {
    for ticks in 0..limit {
        if done(world) {
            return ticks;
        }
        world.step(&[]);
    }
    panic!("nach {limit} Ticks nicht eingetreten");
}
