// SPDX-License-Identifier: GPL-3.0-or-later
//! Ausbauten zur Wahl: Jedes Gebäude hat Platz für einen, und jeder bringt etwas anderes.

mod common;

use common::{build, by, find_and_attack, near_base, run_until, structure_kind, with_role};
use rts_sim::rules::{Annex, Faction, Role};
use rts_sim::scenario::Squad;
use rts_sim::{Command, EntityId, Event, PlayerId, TICKS_PER_SECOND, World};

const ME: PlayerId = PlayerId(0);
const MINUTE: u32 = 60 * TICKS_PER_SECOND;

/// Reichlich Nachschub und Punkte, ein Pionier und diese Truppe je Seite.
fn rich(army: &[(Role, u32)]) -> World {
    common::world_with(|s| {
        s.players = vec![Faction::Ukraine, Faction::Russia];
        s.supplies = 60_000;
        s.points = 1000;
        let squads = army.iter().map(|&(role, count)| Squad { role, count });
        s.army = squads.collect();
        s.army.push(Squad {
            role: Role::Engineer,
            count: 1,
        });
    })
}

/// Grundausstattung mit genug Strom. Liefert Nachschubzentrum, Kraftwerk und Fahrzeugwerk.
fn base(world: &mut World) -> [EntityId; 3] {
    let plan = [
        ("supply_centre", 9, 0),
        ("power_plant", -9, 0),
        ("vehicle_factory", 2, -10),
    ];
    plan.map(|(id, x, y)| {
        let at = near_base(world, x, y);
        build(world, id, at)
    })
}

fn choice(world: &World, structure: EntityId, id: &str) -> usize {
    let kind = world.structure(structure).unwrap().kind;
    let mut annexes = world.rules().structures[kind].annexes.iter();
    annexes.position(|a| a.id == id).unwrap()
}

fn supplies(world: &World) -> u32 {
    world.player(ME).unwrap().supplies
}

/// Bestellt den Ausbau und wartet, bis er steht.
fn extend(world: &mut World, structure: EntityId, id: &str) -> Annex {
    let annex = choice(world, structure, id);
    world.step(&[by(0, Command::Extend { structure, annex })]);
    run_until(world, 3000, |w| {
        w.structure(structure).unwrap().annex(w.rules()).is_some()
    });
    assert!(world.events().contains(&Event::Extended { structure }));
    let annex = world.structure(structure).unwrap().annex(world.rules());
    annex.unwrap().clone()
}

/// Produkt eines Gebäudes mit dieser Rolle
fn product(world: &World, role: Role) -> usize {
    world.rules().find(Faction::Ukraine, role).unwrap()
}

fn order(world: &mut World, structure: EntityId, role: Role, count: usize) {
    let kind = product(world, role);
    let command = by(0, Command::Produce { structure, kind });
    world.step(&vec![command; count]);
}

#[test]
fn every_building_with_a_choice_offers_two() {
    let rules = common::rules();
    let hosts = rules.structures.iter().filter(|s| !s.annexes.is_empty());
    let ids: Vec<&str> = hosts.clone().map(|s| s.id.as_str()).collect();
    let expected = [
        "headquarters",
        "supply_centre",
        "power_plant",
        "vehicle_factory",
        "barracks",
        "airfield",
        "airbase",
    ];
    assert_eq!(ids, expected);
    for host in hosts {
        assert_eq!(host.annexes.len(), 2, "{}", host.id);
        assert_ne!(host.annexes[0].id, host.annexes[1].id);
    }
}

#[test]
fn the_choice_is_final() {
    let mut world = rich(&[]);
    let [centre, ..] = base(&mut world);
    let before = supplies(&world);
    let order = |annex| {
        let structure = centre;
        by(0, Command::Extend { structure, annex })
    };
    world.step(&[order(7)]);
    assert_eq!(supplies(&world), before, "gibt es nicht");
    let foreign = Command::Extend {
        structure: centre,
        annex: 0,
    };
    world.step(&[by(1, foreign)]);
    assert!(world.structure(centre).unwrap().annex.is_none());

    world.step(&[order(1), order(0)]);
    let chosen = world.structure(centre).unwrap().annex.unwrap();
    assert_eq!(chosen.choice, 1);
    let kind = &world.rules().structures[structure_kind(&world, "supply_centre")];
    assert_eq!(supplies(&world), before - kind.annexes[1].cost);
    let refund = world.structure(centre).unwrap().refund(world.rules());
    assert_eq!(refund, (kind.cost + kind.annexes[1].cost) / 2);
}

#[test]
fn an_assembly_line_builds_two_vehicles_at_once() {
    let mut world = rich(&[]);
    let [.., factory] = base(&mut world);
    let duration = {
        let kind = product(&world, Role::MainBattleTank);
        world.rules().units[kind].build_ticks
    };
    let finish = |mut world: World| {
        order(&mut world, factory, Role::MainBattleTank, 4);
        run_until(&mut world, 6 * duration, |w| {
            with_role(w, 0, Role::MainBattleTank).len() == 4
        })
    };
    let slow = finish(world.clone());
    let annex = extend(&mut world, factory, "assembly_line");
    assert_eq!(annex.perks.lines, 1);
    let fast = finish(world.clone());
    assert!(slow + 1 >= 4 * duration, "{slow} Ticks");
    assert!((2 * duration..3 * duration).contains(&fast), "{fast} Ticks");

    // Wird der vordere Auftrag abgebrochen, rückt der hintere mit seinem Fortschritt auf.
    order(&mut world, factory, Role::Artillery, 1);
    order(&mut world, factory, Role::MainBattleTank, 1);
    for _ in 0..100 {
        world.step(&[]);
    }
    let progress = |w: &World| w.structure(factory).unwrap().production;
    let before = progress(&world);
    assert!(before[0] > before[1] && before[1] >= 100);
    let (structure, index) = (factory, 0);
    world.step(&[by(0, Command::Cancel { structure, index })]);
    assert_eq!(progress(&world), [before[1] + 1, 0]);
}

#[test]
fn an_armour_shop_protects_vehicles_but_not_drones() {
    let mut world = rich(&[]);
    let [_, _, factory] = base(&mut world);
    let annex = extend(&mut world, factory, "armour_shop");
    order(&mut world, factory, Role::MainBattleTank, 1);
    run_until(&mut world, 3000, |w| {
        !with_role(w, 0, Role::MainBattleTank).is_empty()
    });
    let tank = with_role(&world, 0, Role::MainBattleTank)[0];
    assert_eq!(world.unit(tank).unwrap().plating, annex.perks.plating);
    let engineer = with_role(&world, 0, Role::Engineer)[0];
    assert_eq!(world.unit(engineer).unwrap().plating, 0);
}

#[test]
fn a_training_ground_sends_out_experienced_squads() {
    let mut world = rich(&[]);
    base(&mut world);
    let at = near_base(&world, 10, -8);
    let barracks = build(&mut world, "barracks", at);
    let train = |world: &mut World, count: usize| {
        order(world, barracks, Role::Infantry, 1);
        run_until(world, 3000, |w| {
            with_role(w, 0, Role::Infantry).len() == count
        });
        let squad = with_role(world, 0, Role::Infantry)[count - 1];
        let squad = world.unit(squad).unwrap();
        assert_eq!(
            squad.rank,
            world.rules().rank_of(squad.kind, squad.experience)
        );
        squad.rank
    };
    assert_eq!(train(&mut world, 1), 0);
    extend(&mut world, barracks, "training_ground");
    assert_eq!(train(&mut world, 2), 1);
}

#[test]
fn a_second_unit_adds_power_once_it_stands() {
    let mut world = rich(&[]);
    let [_, plant, _] = base(&mut world);
    let made = world.power(ME).produced;
    let annex = choice(&world, plant, "second_unit");
    let structure = plant;
    world.step(&[by(0, Command::Extend { structure, annex })]);
    world.step(&[]);
    assert_eq!(world.power(ME).produced, made, "noch im Bau");
    run_until(&mut world, 3000, |w| w.power(ME).produced > made);
    let more = world.structure(plant).unwrap().annex(world.rules());
    assert_eq!(world.power(ME).produced, made + more.unwrap().power);
}

#[test]
fn backup_power_keeps_posts_awake() {
    let mut world = rich(&[(Role::ReconDrone, 1)]);
    let [_, plant, _] = base(&mut world);
    let at = near_base(&world, 0, 8);
    let post = build(&mut world, "air_defence_post", at);
    let mut dark = world.clone();
    extend(&mut world, plant, "backup");
    for (world, survives) in [(&mut world, false), (&mut dark, true)] {
        let at = near_base(world, 10, -9);
        build(world, "vehicle_factory", at);
        assert!(world.power(ME).is_short());
        let units = with_role(world, 1, Role::ReconDrone);
        let drone = units[0];
        let to = world.structure(post).unwrap().area.centre();
        let attack = false;
        world.step(&[by(1, Command::Move { units, to, attack })]);
        for _ in 0..40 * TICKS_PER_SECOND {
            world.step(&[]);
        }
        assert_eq!(world.unit(drone).is_some(), survives);
    }
}

#[test]
fn a_second_dock_brings_in_more() {
    let mut world = rich(&[]);
    let [centre, ..] = base(&mut world);
    let delivered = |world: &World| world.player(ME).unwrap().record.delivered;
    let haul = |world: &mut World| {
        let before = delivered(world);
        run_until(world, MINUTE * 3, |w| delivered(w) > before);
        delivered(world) - before
    };
    let plain = haul(&mut world);
    let annex = extend(&mut world, centre, "loading_dock");
    let before = haul(&mut world);
    assert_eq!(before, plain * (100 + annex.perks.haul as u32) / 100);
}

#[test]
fn a_hardened_store_takes_less_damage() {
    let mut world = rich(&[(Role::MainBattleTank, 2)]);
    let [centre, ..] = base(&mut world);
    // Die eigenen Panzer sind nicht im Weg.
    let units = with_role(&world, 0, Role::MainBattleTank);
    let (to, attack) = (rts_sim::Vec2::from_metres(30, 40), false);
    world.step(&[by(0, Command::Move { units, to, attack })]);
    let mut plain = world.clone();
    extend(&mut world, centre, "hardened_store");
    let lost = |world: &mut World| {
        let full = world.structure(centre).unwrap().hit_points;
        let raiders = with_role(world, 1, Role::MainBattleTank);
        find_and_attack(world, 1, raiders, centre);
        run_until(world, 6000, |w| {
            w.structure(centre).unwrap().hit_points < full
        });
        for _ in 0..20 * TICKS_PER_SECOND {
            world.step(&[]);
        }
        full - world.structure(centre).unwrap().hit_points
    };
    let (soft, hard) = (lost(&mut plain), lost(&mut world));
    assert!(soft > 0 && hard * 100 < soft * 75, "{hard} statt {soft}");
}

#[test]
fn a_radar_shows_what_flies() {
    let mut world = rich(&[(Role::ReconDrone, 1)]);
    base(&mut world);
    let headquarters = world.structures()[0].id;
    let units = with_role(&world, 1, Role::ReconDrone);
    let drone = units[0];
    let (to, attack) = (near_base(&world, 45, 30), false);
    world.step(&[by(1, Command::Move { units, to, attack })]);
    for _ in 0..40 * TICKS_PER_SECOND {
        world.step(&[]);
    }
    let sees = |w: &World| w.view(ME).unwrap().units().any(|u| u.id == drone);
    assert!(!sees(&world), "zu nah");
    let explored = world.view(ME).unwrap();
    let edge = near_base(&world, 36, 0);
    assert!(!explored.has_explored(edge));
    extend(&mut world, headquarters, "radar");
    world.step(&[]);
    assert!(sees(&world));
    assert!(world.view(ME).unwrap().has_explored(edge));
}

#[test]
fn a_command_post_readies_strikes_sooner() {
    let mut world = rich(&[]);
    base(&mut world);
    let headquarters = world.structures()[0].id;
    let mut upgrades = world.rules().upgrades.iter();
    let upgrade = upgrades.position(|u| u.id == "ua_own_1").unwrap();
    world.step(&[by(0, Command::Research { upgrade })]);
    let weapon = world.player(ME).unwrap().strikes[0].weapon;
    let at = near_base(&world, 0, 10);
    let wait = |world: &mut World| {
        world.step(&[by(0, Command::Strike { weapon, at })]);
        let reload = |w: &World| w.player(ME).unwrap().strikes[0].reload;
        assert!(reload(world) > 0);
        run_until(world, 20 * MINUTE, |w| reload(w) == 0)
    };
    let slow = wait(&mut world);
    let annex = extend(&mut world, headquarters, "command_post");
    let fast = wait(&mut world);
    let expected = slow * 100 / (100 + annex.perks.strike_haste as u32);
    assert!(
        fast.abs_diff(expected) <= 2,
        "{fast} statt {slow}, {expected}"
    );
}
