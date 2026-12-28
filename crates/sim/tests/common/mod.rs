// SPDX-License-Identifier: GPL-3.0-or-later
//! Hilfen für Tests mit den ausgelieferten Spieldaten.
#![allow(dead_code)] // nicht jede Testdatei braucht alles

use std::sync::Arc;

use rts_sim::map::{CELL_SIZE, Facing};
use rts_sim::rules::{Role, RuleFiles};
use rts_sim::scenario::Squad;
use rts_sim::{Command, EntityId, Map, PlayerCommand, PlayerId, Rules, Scenario, Vec2, World};

pub const FILES: RuleFiles = RuleFiles {
    units: include_str!("../../../../game/data/units.ron"),
    weapons: include_str!("../../../../game/data/weapons.ron"),
    damage: include_str!("../../../../game/data/damage.ron"),
    structures: include_str!("../../../../game/data/structures.ron"),
    upgrades: include_str!("../../../../game/data/upgrades.ron"),
    terrain: include_str!("../../../../game/data/terrain.ron"),
    ranks: include_str!("../../../../game/data/ranks.ron"),
};
const SKIRMISH: &str = include_str!("../../../../game/data/skirmish.ron");
const MAP: &str = include_str!("../../../../game/data/maps/flusstal.txt");

pub fn rules() -> Rules {
    Rules::from_ron(&FILES).unwrap()
}

pub fn scenario() -> Scenario {
    Scenario::from_ron(SKIRMISH).unwrap()
}

pub fn world_with(change: impl FnOnce(&mut Scenario)) -> World {
    let mut scenario = scenario();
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

/// Beide Spieler beginnen mit genau diesen Einheiten.
pub fn world_of(army: &[(Role, u32)]) -> World {
    let squads = army.iter().map(|&(role, count)| Squad { role, count });
    world_with(|s| s.army = squads.collect())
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

/// Kennt der Spieler die Einheit oder das Gebäude gerade?
pub fn knows(world: &World, player: u8, id: EntityId) -> bool {
    let view = world.view(PlayerId(player)).unwrap();
    view.structure(id).is_some() || view.units().any(|u| u.id == id)
}

/// Fährt mit einem Angriffsmarsch auf das Ziel zu, bis es in Sicht ist, und greift es dann an.
pub fn find_and_attack(world: &mut World, player: u8, units: Vec<EntityId>, target: EntityId) {
    let unit = world.unit(target).map(|u| u.pos);
    let to = unit.unwrap_or_else(|| world.structure(target).unwrap().area.centre());
    let (group, attack) = (units.clone(), true);
    let units_move = Command::Move { units, to, attack };
    world.step(&[by(player, units_move)]);
    run_until(world, 3600, |w| knows(w, player, target));
    let units = group;
    world.step(&[by(player, Command::Attack { units, target })]);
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

pub fn structure_kind(world: &World, id: &str) -> usize {
    world.rules().find_structure(id).unwrap()
}

/// Punkt neben der Kommandozentrale, `x` und `y` in Zellen.
pub fn near_base(world: &World, x: i32, y: i32) -> Vec2 {
    world.map().starts()[0] + Vec2::from_metres(x * CELL_SIZE, y * CELL_SIZE)
}

/// Befiehlt den Bau und liefert die Kennung der Baustelle.
pub fn place(world: &mut World, id: &str, at: Vec2) -> EntityId {
    place_facing(world, id, at, Facing::South)
}

pub fn place_facing(world: &mut World, id: &str, at: Vec2, facing: Facing) -> EntityId {
    let units = with_role(world, 0, Role::Engineer);
    let kind = structure_kind(world, id);
    let refusal = world.placement(PlayerId(0), kind, at, facing).err();
    assert_eq!(refusal, None, "{id}");
    world.step(&[by(
        0,
        Command::Build {
            units,
            kind,
            at,
            facing,
        },
    )]);
    world.structures().last().unwrap().id
}

pub fn is_complete(world: &World, id: EntityId) -> bool {
    world.structure(id).unwrap().is_complete(world.rules())
}

pub fn build(world: &mut World, id: &str, at: Vec2) -> EntityId {
    let site = place(world, id, at);
    run_until(world, 3000, |w| is_complete(w, site));
    site
}
