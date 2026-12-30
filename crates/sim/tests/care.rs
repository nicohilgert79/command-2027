// SPDX-License-Identifier: GPL-3.0-or-later
//! Werkstatt und Lazarett.

mod common;

use common::{FILES, build, by, near_base, run_until, structure_kind, with_role, world_with};
use rts_sim::rules::{Role, RuleFiles};
use rts_sim::scenario::Squad;
use rts_sim::{Command, EntityId, Event, PlayerId, Rules, TICKS_PER_SECOND, World};

const ME: PlayerId = PlayerId(0);

/// Eigene angeschlagene Einheiten mit dieser Rolle.
fn injured(world: &World, role: Role) -> Vec<EntityId> {
    let units = with_role(world, 0, role).into_iter();
    units
        .filter(|id| {
            let unit = world.unit(*id).unwrap();
            unit.hit_points < world.rules().units[unit.kind].hit_points
        })
        .collect()
}

fn health(world: &World, id: EntityId) -> i32 {
    world.unit(id).unwrap().hit_points
}

/// Schickt diese Einheiten vor die Basis und wartet, bis sie da sind.
fn move_to(world: &mut World, units: Vec<EntityId>, x: i32, y: i32) {
    let to = near_base(world, x, y);
    let group = units.clone();
    let attack = false;
    world.step(&[by(0, Command::Move { units, to, attack })]);
    run_until(world, 6000, |w| {
        group.iter().all(|id| {
            let unit = w.unit(*id).unwrap();
            matches!(unit.order, rts_sim::world::Order::Idle)
        })
    });
}

/// Eigene Panzer und Schützen haben die gegnerischen besiegt, und von beidem ist etwas beschädigt. Der Pionier
/// muss noch leben, er baut danach.
fn after_battle() -> World {
    let is_hurt = |w: &World| {
        let roles = [Role::MainBattleTank, Role::Infantry];
        let is_hurt = |role: &Role| !injured(w, *role).is_empty();
        roles.iter().all(is_hurt) && !common::with_role(w, 0, Role::Engineer).is_empty()
    };
    let mut battles = (0..40).map(|n| battle_in_waves(2 + n % 5, n as u64 / 5));
    battles.find(is_hurt).expect("zu gut gekämpft")
}

/// Der Gegner kommt in Wellen dieser Größe, damit genug eigene Einheiten übrig bleiben.
fn battle_in_waves(size: usize, seed: u64) -> World {
    let army = [
        (Role::Engineer, 1),
        (Role::MainBattleTank, 6),
        (Role::Infantry, 6),
    ];
    let army = army.map(|(role, count)| Squad { role, count });
    let mut world = world_with(|s| {
        s.army = army.to_vec();
        s.seed += seed;
    });
    let foes: Vec<EntityId> = common::units_of(&world, 1);
    let to = near_base(&world, 0, -12);
    for wave in foes.chunks(size) {
        let units = wave.to_vec();
        let attack = true;
        world.step(&[by(1, Command::Move { units, to, attack })]);
        run_until(&mut world, 9000, |w| {
            wave.iter().all(|id| w.unit(*id).is_none())
        });
    }
    world
}

fn seconds(world: &mut World, count: u32) {
    for _ in 0..count * TICKS_PER_SECOND {
        world.step(&[]);
    }
}

fn economy(world: &mut World) {
    for (id, x, y) in [
        ("supply_centre", 9, 0),
        ("power_plant", -9, 0),
        ("vehicle_factory", 2, -10),
    ] {
        let at = near_base(world, x, y);
        build(world, id, at);
    }
}

#[test]
fn a_workshop_repairs_vehicles_nearby_and_nothing_else() {
    let mut world = after_battle();
    economy(&mut world);
    let at = near_base(&world, 10, -8);
    build(&mut world, "workshop", at);
    let tanks = injured(&world, Role::MainBattleTank);
    let squads = injured(&world, Role::Infantry);
    assert!(!tanks.is_empty() && !squads.is_empty(), "zu gut gekämpft");
    move_to(&mut world, tanks.clone(), -14, 8);
    move_to(&mut world, squads.clone(), 10, -3);
    let before = health(&world, tanks[0]);
    seconds(&mut world, 5);
    assert_eq!(health(&world, tanks[0]), before, "zu weit weg");
    let wounded = health(&world, squads[0]);
    move_to(&mut world, tanks.clone(), 10, -3);
    seconds(&mut world, 40);
    for tank in tanks {
        let kind = world.unit(tank).unwrap().kind;
        assert_eq!(health(&world, tank), world.rules().units[kind].hit_points);
    }
    assert_eq!(health(&world, squads[0]), wounded, "kein Lazarett");
}

#[test]
fn a_hospital_is_an_annex_that_treats_squads() {
    let mut world = after_battle();
    economy(&mut world);
    let at = near_base(&world, 10, -8);
    let barracks = build(&mut world, "barracks", at);
    let kind = structure_kind(&world, "barracks");
    let annex = world.rules().structures[kind].annexes[0].clone();
    let supplies = |w: &World| w.player(ME).unwrap().supplies;
    let used = world.power(ME).used;

    let before = supplies(&world);
    let extend = by(
        0,
        Command::Extend {
            structure: barracks,
            annex: 0,
        },
    );
    world.step(&[extend.clone(), extend.clone()]);
    assert_eq!(supplies(&world), before - annex.cost, "nur einmal bezahlt");
    assert_eq!(world.power(ME).used, used - annex.power);
    let done = |w: &World| {
        let events = w.events().iter();
        let mut events = events.filter(|e| matches!(e, Event::Extended { .. }));
        events.next().is_some()
    };
    let ticks = run_until(&mut world, 3000, done);
    assert!(ticks.abs_diff(annex.build_ticks) <= 1, "{ticks} Ticks");

    let squads = injured(&world, Role::Infantry);
    move_to(&mut world, squads.clone(), 10, -3);
    seconds(&mut world, 40);
    for squad in squads {
        let kind = world.unit(squad).unwrap().kind;
        assert_eq!(health(&world, squad), world.rules().units[kind].hit_points);
    }

    let before = supplies(&world);
    let price = world.rules().structures[kind].cost + annex.cost;
    world.step(&[by(
        0,
        Command::Sell {
            structure: barracks,
        },
    )]);
    assert_eq!(supplies(&world), before + price / 2);
}

#[test]
fn a_workshop_rests_without_power() {
    let mut world = after_battle();
    economy(&mut world);
    let at = near_base(&world, 10, -8);
    build(&mut world, "workshop", at);
    let plant = structure_kind(&world, "power_plant");
    let plant = world.structures().iter().find(|s| s.kind == plant);
    let structure = plant.unwrap().id;
    world.step(&[by(0, Command::Sell { structure })]);
    assert!(world.power(ME).is_short());
    let tanks = injured(&world, Role::MainBattleTank);
    assert!(!tanks.is_empty(), "zu gut gekämpft");
    move_to(&mut world, tanks.clone(), 10, -3);
    let before = health(&world, tanks[0]);
    seconds(&mut world, 15);
    assert_eq!(health(&world, tanks[0]), before);
}

#[test]
fn broken_care_is_rejected() {
    for (from, to) in [
        (
            "patients: Vehicles, radius_m: 40",
            "patients: Vehicles, radius_m: 0",
        ),
        ("percent_per_min: 200", "percent_per_min: 0"),
        ("cost: 700, build_s: 16", "cost: 0, build_s: 16"),
        ("cost: 700, build_s: 16", "cost: 700, build_s: 0"),
        ("group: Military", "group: Navy"),
    ] {
        let broken = FILES.structures.replacen(from, to, 1);
        assert_ne!(broken, FILES.structures, "{from} kommt nicht vor");
        let files = RuleFiles {
            structures: &broken,
            ..FILES
        };
        assert!(Rules::from_ron(&files).is_err(), "{from} → {to}");
    }
}
