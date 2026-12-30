// SPDX-License-Identifier: GPL-3.0-or-later
//! Hilfen für Tests mit den ausgelieferten Spieldaten.
#![allow(dead_code)] // nicht jede Testdatei braucht alles

use std::sync::Arc;

use rts_sim::map::{CELL_SIZE, Facing};
use rts_sim::rules::{Role, RuleFiles};
use rts_sim::scenario::Squad;
use rts_sim::world::Order;
use rts_sim::{Command, EntityId, Fx, Map, PlayerCommand, PlayerId, Rules, Scenario, Vec2, World};

pub const FILES: RuleFiles = RuleFiles {
    units: include_str!("../../../../game/data/units.ron"),
    weapons: include_str!("../../../../game/data/weapons.ron"),
    damage: include_str!("../../../../game/data/damage.ron"),
    structures: include_str!("../../../../game/data/structures.ron"),
    upgrades: include_str!("../../../../game/data/upgrades.ron"),
    terrain: include_str!("../../../../game/data/terrain.ron"),
    ranks: include_str!("../../../../game/data/ranks.ron"),
    landmarks: include_str!("../../../../game/data/landmarks.ron"),
    houses: include_str!("../../../../game/data/houses.ron"),
    projects: include_str!("../../../../game/data/projects.ron"),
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
    world_on(MAP, change)
}

/// Dasselbe auf einer anderen Karte
pub fn world_on(map: &str, change: impl FnOnce(&mut Scenario)) -> World {
    let mut scenario = scenario();
    change(&mut scenario);
    let map = Map::from_text(map).unwrap();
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

pub fn metres(x: i32, y: i32) -> Vec2 {
    Vec2::from_metres(x, y)
}

/// Leeres Feld von 320 mal 240 Metern, `change` darf Zeilen der Karte ändern. Jede Einheit steht am
/// genannten Ort in Metern. Ihre Kennungen kommen in derselben Reihenfolge zurück.
pub fn field_of(
    army: &[(Role, i32, i32)],
    change: impl FnOnce(&mut [String]),
) -> (World, Vec<EntityId>) {
    field_in(army, change, |_| {})
}

/// Wie [`field_of`], `prepare` darf auch die Partie ändern.
pub fn field_in(
    army: &[(Role, i32, i32)],
    change: impl FnOnce(&mut [String]),
    prepare: impl FnOnce(&mut Scenario),
) -> (World, Vec<EntityId>) {
    let mut rows = vec![".".repeat(80); 60];
    rows[5].replace_range(5..6, "1");
    rows[54].replace_range(74..75, "2");
    change(&mut rows);
    let mut scenario = scenario();
    let squads = army.iter().map(|&(role, ..)| Squad { role, count: 1 });
    scenario.army = squads.collect();
    prepare(&mut scenario);
    let map = Map::from_text(&rows.join("\n")).unwrap();
    let mut world = World::new(Arc::new(rules()), map, &scenario).unwrap();
    let ids = units_of(&world, 0);
    for (id, &(_, x, y)) in ids.iter().zip(army) {
        let (units, to, attack) = (vec![*id], metres(x, y), false);
        world.step(&[by(0, Command::Move { units, to, attack })]);
        run_until(&mut world, 3000, |w| {
            matches!(w.unit(*id).unwrap().order, Order::Idle)
        });
    }
    for (id, &(_, x, y)) in ids.iter().zip(army) {
        let pos = world.unit(*id).unwrap().pos;
        assert!(
            pos.is_within(metres(x, y), Fx::from_num(4)),
            "{pos:?} statt {x}, {y}"
        );
    }
    // Wer unterwegs Platz gemacht hat, kehrt noch zurück.
    for _ in 0..150 {
        world.step(&[]);
    }
    (world, ids)
}

pub fn field_with(army: &[(Role, i32, i32)]) -> (World, Vec<EntityId>) {
    field_of(army, |_| {})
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
pub fn run_until(world: &mut World, limit: u32, mut done: impl FnMut(&World) -> bool) -> u32 {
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
