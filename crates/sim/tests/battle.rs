// SPDX-License-Identifier: GPL-3.0-or-later
//! Prüft die ausgelieferten Spieldaten und ganze Gefechte.

use std::sync::Arc;

use rts_sim::rules::{Faction, Role};
use rts_sim::{Command, Event, Map, PlayerCommand, PlayerId, Rules, Scenario, UnitId, Vec2, World};

const UNITS: &str = include_str!("../../../game/data/units.ron");
const WEAPONS: &str = include_str!("../../../game/data/weapons.ron");
const DAMAGE: &str = include_str!("../../../game/data/damage.ron");
const SKIRMISH: &str = include_str!("../../../game/data/skirmish.ron");
const MAP: &str = include_str!("../../../game/data/maps/flusstal.txt");

fn rules() -> Rules {
    Rules::from_ron(UNITS, WEAPONS, DAMAGE).unwrap()
}

fn world_with(change: impl FnOnce(&mut Scenario)) -> World {
    let mut scenario = Scenario::from_ron(SKIRMISH).unwrap();
    change(&mut scenario);
    let map = Map::from_text(MAP).unwrap();
    World::new(Arc::new(rules()), Arc::new(map), &scenario).unwrap()
}

fn world() -> World {
    world_with(|_| {})
}

fn units_of(world: &World, player: u8) -> Vec<UnitId> {
    let owned = world.units().iter().filter(|u| u.owner == PlayerId(player));
    owned.map(|u| u.id).collect()
}

fn by(player: u8, command: Command) -> PlayerCommand {
    let player = PlayerId(player);
    PlayerCommand { player, command }
}

fn attack_move(world: &World, player: u8, to: Vec2) -> PlayerCommand {
    let units = units_of(world, player);
    let attack = true;
    by(player, Command::Move { units, to, attack })
}

/// Beide Seiten rücken aufeinander zu.
fn clash(world: &World) -> [PlayerCommand; 2] {
    let starts = world.map().starts();
    [
        attack_move(world, 0, starts[1]),
        attack_move(world, 1, starts[0]),
    ]
}

#[test]
fn every_faction_has_every_role() {
    let rules = rules();
    for faction in Faction::ALL {
        for role in Role::ALL {
            assert!(rules.find(faction, role).is_some(), "{faction:?} {role:?}");
        }
    }
}

#[test]
fn unproven_or_broken_units_are_rejected() {
    for (from, to) in [
        ("status: InService", "status: Prototype"),
        ("source: \"https://", "source: \""),
        ("weapon: \"m256\"", "weapon: \"railgun\""),
        ("id: \"m2a4\"", "id: \"m1a2_sepv3\""),
        ("hit_points: 520", "hit_points: 0"),
    ] {
        let broken = UNITS.replacen(from, to, 1);
        assert_ne!(broken, UNITS, "{from} kommt nicht vor");
        assert!(Rules::from_ron(&broken, WEAPONS, DAMAGE).is_err(), "{to}");
    }
}

#[test]
fn group_reaches_its_destination_without_overlap() {
    let mut world = world_with(|s| s.players.truncate(1));
    let to = world.map().centre();
    let units = units_of(&world, 0);
    let attack = false;
    world.step(&[by(0, Command::Move { units, to, attack })]);
    for _ in 0..1800 {
        world.step(&[]);
    }
    for (i, unit) in world.units().iter().enumerate() {
        assert_eq!(unit.velocity, Vec2::ZERO, "{unit:?} fährt noch");
        assert!((unit.pos - to).length() < 30, "{unit:?} ist nicht am Ziel");
        for other in &world.units()[..i] {
            let gap = (unit.pos - other.pos).length();
            assert!(gap > 5, "{:?} und {:?}: {gap} m", unit.id, other.id);
        }
    }
}

#[test]
fn attackers_pursue_and_destroy_their_target() {
    let mut world = world_with(|s| s.army.iter_mut().for_each(|squad| squad.count = 2));
    let target = units_of(&world, 1)[0];
    let units = units_of(&world, 0);
    world.step(&[by(0, Command::Attack { units, target })]);
    let mut destroyed = false;
    for _ in 0..3600 {
        world.step(&[]);
        destroyed |= world
            .events()
            .iter()
            .any(|e| matches!(e, Event::Destroyed { unit, .. } if *unit == target));
    }
    assert!(destroyed, "Ziel hat überlebt");
}

#[test]
fn battle_ends_with_a_winner() {
    let mut world = world();
    let commands = clash(&world);
    world.step(&commands);
    let end = (0..9000).find(|_| {
        world.step(&[]);
        world.winner().is_some()
    });
    assert!(end.is_some(), "nach fünf Minuten kein Sieger");
}

#[test]
fn players_cannot_command_foreign_units() {
    let mut world = world();
    let before = world.unit(units_of(&world, 1)[0]).unwrap().pos;
    let units = units_of(&world, 1);
    let to = world.map().centre();
    let attack = false;
    world.step(&[by(0, Command::Move { units, to, attack })]);
    for _ in 0..60 {
        world.step(&[]);
    }
    let after = world.unit(units_of(&world, 1)[0]).unwrap().pos;
    assert_eq!(before, after);
}

#[test]
fn same_input_gives_the_same_state_every_tick() {
    let (mut a, mut b) = (world(), world());
    let commands = clash(&a);
    a.step(&commands);
    b.step(&commands);
    for _ in 0..3000 {
        a.step(&[]);
        b.step(&[]);
        assert_eq!(a.state_hash(), b.state_hash(), "Tick {}", a.tick());
    }
}

#[test]
fn different_input_changes_the_hash() {
    let (mut a, mut b) = (world(), world());
    let units = vec![units_of(&a, 0)[0]];
    let to = a.map().centre();
    let attack = false;
    a.step(&[by(0, Command::Move { units, to, attack })]);
    b.step(&[]);
    assert_ne!(a.state_hash(), b.state_hash());
}
