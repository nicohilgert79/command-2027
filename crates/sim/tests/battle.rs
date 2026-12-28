// SPDX-License-Identifier: GPL-3.0-or-later
//! Prüft die ausgelieferten Spieldaten und ganze Gefechte.

mod common;

use common::{
    FILES, by, find_and_attack, rules, run_until, set_count, units_of, with_role, world_of,
    world_with,
};
use rts_sim::rules::{Armor, Faction, Role, RuleFiles};
use rts_sim::world::Habit;
use rts_sim::{Command, Event, PlayerCommand, PlayerId, Rules, Vec2, World};

fn world() -> World {
    world_with(|_| {})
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
            let unit = rules.find(faction, role);
            assert!(unit.is_some() || role.is_optional(), "{faction:?} {role:?}");
        }
    }
}

/// Ein Treffer mehr oder weniger verschiebt die Kräfte stärker als jeder andere Wert. Deshalb soll
/// keine Fraktion durch Rundung einen geschenkt bekommen.
#[test]
fn every_tank_takes_the_same_number_of_tank_shells() {
    let rules = rules();
    let units = |role| rules.units.iter().filter(move |u| u.role == role);
    for (role, armor, expected) in [
        (Role::MainBattleTank, Armor::Heavy, 5),
        (Role::InfantryFightingVehicle, Armor::Light, 3),
        // Unterstützungspanzer auf dem Fahrgestell eines Kampfpanzers
        (Role::InfantryFightingVehicle, Armor::Heavy, 4),
    ] {
        for target in units(role).filter(|u| u.armor == armor) {
            for shooter in units(Role::MainBattleTank) {
                let weapon = &rules.weapons[shooter.weapon.unwrap()];
                let damage = rules.damage_against(weapon, target.armor, 100, 0);
                let shells = (target.hit_points + damage - 1) / damage;
                assert_eq!(shells, expected, "{} gegen {}", shooter.id, target.id);
            }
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
        ("hit_points: 550", "hit_points: 0"),
        ("cargo: 4,", ""),
    ] {
        let broken = FILES.units.replacen(from, to, 1);
        assert_ne!(broken, FILES.units, "{from} kommt nicht vor");
        let files = RuleFiles {
            units: &broken,
            ..FILES
        };
        assert!(Rules::from_ron(&files).is_err(), "{to}");
    }
}

#[test]
fn broken_structures_are_rejected() {
    for (from, to) in [
        ("requires: \"headquarters\"", "requires: \"castle\""),
        (
            "requires: \"supply_centre\"",
            "requires: \"vehicle_factory\"",
        ),
        ("id: \"supply_centre\"", "id: \"headquarters\""),
        ("size: (5, 5)", "size: (0, 5)"),
        ("build_s: 45", "build_s: 0"),
    ] {
        let broken = FILES.structures.replacen(from, to, 1);
        assert_ne!(broken, FILES.structures, "{from} kommt nicht vor");
        let files = RuleFiles {
            structures: &broken,
            ..FILES
        };
        assert!(Rules::from_ron(&files).is_err(), "{to}");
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
    let mut world = world_with(|s| set_count(s, Role::MainBattleTank, 5));
    let target = with_role(&world, 1, Role::MainBattleTank)[0];
    // Die Verteidiger schießen nicht zurück, damit nur das Verfolgen zählt.
    let (units, habit, on) = (units_of(&world, 1), Habit::HoldFire, true);
    world.step(&[by(1, Command::Habit { units, habit, on })]);
    let units = units_of(&world, 0);
    find_and_attack(&mut world, 0, units, target);
    let mut destroyed = false;
    for _ in 0..3600 {
        world.step(&[]);
        destroyed |= world
            .events()
            .iter()
            .any(|e| matches!(e, Event::Destroyed { id, .. } if *id == target));
    }
    assert!(destroyed, "Ziel hat überlebt");
}

/// Wer schon schießen kann, rückt beim Angriffsmarsch weiter vor. Sonst käme, wer dahinter fährt,
/// nicht zum Schuss.
#[test]
fn attackers_close_in_while_they_shoot() {
    let mut world = world_of(&[(Role::MainBattleTank, 10)]);
    let (units, habit, on) = (units_of(&world, 1), Habit::HoldFire, true);
    world.step(&[by(1, Command::Habit { units, habit, on })]);
    let to = world.map().starts()[1];
    world.step(&[attack_move(&world, 0, to)]);
    let shooters = |w: &World| {
        let own = w.units().iter().filter(|u| u.owner == PlayerId(0));
        own.filter(|u| u.gun.target.is_some()).count()
    };
    run_until(&mut world, 3600, |w| shooters(w) > 0);
    // Blieben alle sofort stehen, dauerte es doppelt so lange.
    run_until(&mut world, 400, |w| shooters(w) >= 9);
}

#[test]
fn battle_ends_with_a_winner() {
    let mut world = world_with(|s| set_count(s, Role::MainBattleTank, 6));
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
