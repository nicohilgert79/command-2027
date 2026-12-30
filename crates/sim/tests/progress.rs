// SPDX-License-Identifier: GPL-3.0-or-later
//! Punkte, Entwicklungswege und Schläge aus der Ferne.

mod common;

use std::sync::Arc;

use common::{FILES, build, by, near_base, run_until, set_count, units_of, with_role, world_with};
use rts_sim::map::{Facing, Map};
use rts_sim::rules::{Faction, Role, RuleFiles};
use rts_sim::scenario::Squad;
use rts_sim::world::{Barrier, Goal, Hold, Refusal};
use rts_sim::{Command, Event, Fx, PlayerId, Rules, Vec2, World};

const UKRAINE: PlayerId = PlayerId(0);

/// Die Ukraine mit reichlich Punkten gegen Russland. Beide beginnen mit dieser Truppe.
fn rich_ukraine(seed: u64, army: &[(Role, u32)]) -> World {
    world_with(|s| {
        s.players = vec![Faction::Ukraine, Faction::Russia];
        s.points = 1000;
        s.supplies = 20000;
        s.seed = seed;
        let squads = army.iter().map(|&(role, count)| Squad { role, count });
        s.army = squads.collect();
    })
}

fn upgrade(world: &World, id: &str) -> usize {
    let mut upgrades = world.rules().upgrades.iter();
    upgrades.position(|u| u.id == id).unwrap()
}

fn unit(world: &World, id: &str) -> usize {
    world.rules().units.iter().position(|u| u.id == id).unwrap()
}

fn weapon(world: &World, id: &str) -> usize {
    let mut weapons = world.rules().weapons.iter();
    weapons.position(|w| w.id == id).unwrap()
}

fn research(world: &mut World, id: &str) -> Result<(), Barrier> {
    let upgrade = upgrade(world, id);
    let barrier = world.barrier(UKRAINE, upgrade);
    world.step(&[by(0, Command::Research { upgrade })]);
    let owned = world.player(UKRAINE).unwrap().has(upgrade);
    assert_eq!(owned, barrier.is_ok() || barrier == Err(Barrier::Owned));
    barrier
}

/// Baut alles, was es für die zweite Stufe braucht. Danach gibt es wieder 1000 Punkte.
fn build_research_centre(world: &mut World) {
    let chain = ["supply_centre", "vehicle_factory", "research_centre"];
    for (id, (x, y)) in chain.into_iter().zip([(9, 0), (2, -10), (10, -8)]) {
        let at = near_base(world, x, y);
        build(world, id, at);
    }
}

/// Schickt die ganze Truppe zu diesem Ort, bis die Ukraine ihn gesehen hat.
fn explore(world: &mut World, at: Vec2) {
    let (units, to, attack) = (units_of(world, 0), at, false);
    world.step(&[by(0, Command::Move { units, to, attack })]);
    run_until(world, 3000, |w| w.view(UKRAINE).unwrap().has_explored(at));
}

#[test]
fn destroyed_enemies_pay_points_to_the_one_who_shot_last() {
    let mut world = world_with(|s| set_count(s, Role::MainBattleTank, 6));
    let target = with_role(&world, 1, Role::InfantryFightingVehicle)[0];
    let kind = world.unit(target).unwrap().kind;
    let worth = world.rules().units[kind].cost / 100;
    let units = with_role(&world, 0, Role::MainBattleTank);
    common::find_and_attack(&mut world, 0, units, target);
    let points = |w: &World| w.player(PlayerId(0)).unwrap().points;
    run_until(&mut world, 3000, |w| points(w) > 0);
    assert!(points(&world) >= worth);
}

#[test]
fn victories_raise_the_rank() {
    let mut world = world_with(|s| {
        s.army = vec![Squad {
            role: Role::MainBattleTank,
            count: 4,
        }];
    });
    for target in with_role(&world, 1, Role::MainBattleTank) {
        let units = with_role(&world, 0, Role::MainBattleTank);
        if units.is_empty() || world.unit(target).is_none() {
            break;
        }
        common::find_and_attack(&mut world, 0, units, target);
        run_until(&mut world, 3000, |w| {
            w.unit(target).is_none() || with_role(w, 0, Role::MainBattleTank).is_empty()
        });
    }
    let rules = world.rules();
    let mut promoted = 0;
    for unit in world.units() {
        assert_eq!(unit.rank, rules.rank_of(unit.kind, unit.experience));
        promoted += usize::from(unit.rank > 0);
    }
    assert!(promoted > 0);
    let [own, foe] = [0, 1].map(|p| &world.player(PlayerId(p)).unwrap().record);
    assert_eq!(own.units_lost, foe.units_destroyed);
    assert_eq!(foe.units_lost, own.units_destroyed);
    assert!(own.units_lost + foe.units_lost >= 4);
    assert!(own.best.is_some_and(|(_, worth)| worth >= 1000));
}

#[test]
fn ranks_need_growing_success() {
    let rules = common::rules();
    let tank = rules.find(Faction::Usa, Role::MainBattleTank).unwrap();
    let cost = rules.units[tank].cost;
    assert_eq!(rules.rank_of(tank, 0), 0);
    assert_eq!(rules.rank_of(tank, cost), 1);
    assert_eq!(rules.rank_of(tank, cost * 100), rules.ranks.len());
    for (from, to) in [("worth: 250", "worth: 90"), ("damage: 6", "range: 6")] {
        let broken = FILES.ranks.replacen(from, to, 1);
        assert_ne!(broken, FILES.ranks, "{from} kommt nicht vor");
        let files = RuleFiles {
            ranks: &broken,
            ..FILES
        };
        assert!(Rules::from_ron(&files).is_err(), "{to}");
    }
}

#[test]
fn steps_come_in_order_and_cost_points() {
    let mut world = rich_ukraine(1, &[(Role::Engineer, 1)]);
    let first = upgrade(&world, "ua_usa_1");
    let cost = world.rules().upgrades[first].cost;
    let needs_first = Err(Barrier::Requires(first));
    assert_eq!(research(&mut world, "ua_usa_2"), needs_first);
    assert_eq!(research(&mut world, "ua_usa_1"), Ok(()));
    assert_eq!(world.player(UKRAINE).unwrap().points, 1000 - cost);
    assert_eq!(research(&mut world, "ua_usa_1"), Err(Barrier::Owned));
    assert_eq!(world.player(UKRAINE).unwrap().points, 1000 - cost);
}

#[test]
fn the_second_step_needs_a_research_centre() {
    let mut world = rich_ukraine(1, &[(Role::Engineer, 1)]);
    let centre = world.rules().research_centre().unwrap();
    for id in ["ua_usa_1", "ua_own_1"] {
        assert_eq!(research(&mut world, id), Ok(()), "{id}");
    }
    let missing = Err(Barrier::Structure(centre));
    assert_eq!(research(&mut world, "ua_usa_2"), missing);
    build_research_centre(&mut world);
    assert_eq!(research(&mut world, "ua_usa_2"), Ok(()));
    // Ein zweites wäre nutzlos. Geht es verloren, bleibt das Erreichte, und mehr gibt es nicht.
    let built = world.structures().iter().find(|s| s.kind == centre);
    let structure = built.unwrap().id;
    let at = near_base(&world, -8, -8);
    let second = world.placement(UKRAINE, centre, at, Facing::South);
    assert_eq!(second, Err(Refusal::Limit));
    world.step(&[by(0, Command::Sell { structure })]);
    assert!(
        world
            .player(UKRAINE)
            .unwrap()
            .has(upgrade(&world, "ua_usa_2"))
    );
    assert_eq!(research(&mut world, "ua_usa_3"), missing);
}

#[test]
fn points_have_to_suffice() {
    let mut world = world_with(|s| {
        s.players = vec![Faction::Ukraine, Faction::Russia];
        s.points = 1;
    });
    assert_eq!(research(&mut world, "ua_usa_1"), Err(Barrier::Points));
    assert_eq!(world.player(UKRAINE).unwrap().points, 1);
}

#[test]
fn the_second_step_closes_the_opposite_path() {
    let mut world = rich_ukraine(1, &[(Role::Engineer, 1)]);
    build_research_centre(&mut world);
    for id in ["ua_usa_1", "ua_europe_1", "ua_europe_2"] {
        assert_eq!(research(&mut world, id), Ok(()), "{id}");
    }
    let europe = world.rules().upgrades[upgrade(&world, "ua_europe_1")].path;
    let closed = Err(Barrier::Closed(europe));
    assert_eq!(research(&mut world, "ua_usa_2"), closed);
    // Der dritte Weg bleibt offen.
    assert_eq!(research(&mut world, "ua_own_1"), Ok(()));
    assert_eq!(research(&mut world, "ua_own_2"), Ok(()));
}

/// Panzer und Drohnen schließen sich aus, ein dritter Weg passt zu beiden.
#[test]
fn every_nation_has_two_opposite_paths_and_a_free_one() {
    let rules = common::rules();
    for faction in Faction::ALL {
        let paths: Vec<_> = rules
            .paths
            .iter()
            .filter(|p| p.faction == faction)
            .collect();
        assert_eq!(paths.len(), 3, "{faction:?}");
        let opposed = paths.iter().filter(|p| p.closes.len() == 1).count();
        let free = paths.iter().filter(|p| p.closes.is_empty()).count();
        assert_eq!((opposed, free), (2, 1), "{faction:?}");
        for path in paths {
            assert_eq!(path.steps.len(), 3, "{}", path.id);
            let costs: Vec<u32> = path.steps.iter().map(|&s| rules.upgrades[s].cost).collect();
            assert_eq!(costs, [60, 130, 220], "{}", path.id);
        }
    }
}

#[test]
fn paths_belong_to_one_nation() {
    let mut world = world_with(|s| {
        s.players = vec![Faction::Russia, Faction::Ukraine];
        s.points = 1000;
    });
    assert_eq!(research(&mut world, "ua_usa_1"), Err(Barrier::Foreign));
}

#[test]
fn western_vehicles_have_to_be_unlocked() {
    let mut world = rich_ukraine(1, &[(Role::Engineer, 1)]);
    let sites = [near_base(&world, 9, 0), near_base(&world, 2, -10)];
    build(&mut world, "supply_centre", sites[0]);
    let structure = build(&mut world, "vehicle_factory", sites[1]);
    let kind = unit(&world, "ua_bradley");
    let offers = |w: &World, kind| {
        let factory = w.structure(structure).unwrap();
        w.products(factory).any(|k| k == kind)
    };
    let order = by(0, Command::Produce { structure, kind });
    let queue = |w: &World| w.structure(structure).unwrap().queue.len();
    assert!(offers(&world, unit(&world, "t_64bv")));
    assert!(!offers(&world, kind));
    world.step(std::slice::from_ref(&order));
    assert_eq!(queue(&world), 0);

    assert_eq!(research(&mut world, "ua_usa_1"), Ok(()));
    assert!(offers(&world, kind));
    world.step(&[order]);
    assert_eq!(queue(&world), 1);
}

/// Die Ukraine kennt die gegnerische Basis und verfügt über den Flamingo.
fn with_flamingo(seed: u64, army: &[(Role, u32)]) -> (World, usize, Vec2) {
    let mut world = rich_ukraine(seed, army);
    build_research_centre(&mut world);
    for id in ["ua_own_1", "ua_own_2", "ua_own_3"] {
        assert_eq!(research(&mut world, id), Ok(()));
    }
    let base = world.structures()[1].area.centre();
    let flamingo = weapon(&world, "flamingo");
    let check = world.check_strike(UKRAINE, flamingo, base);
    assert_eq!(check, Err(Hold::Unexplored));
    explore(&mut world, base);
    (world, flamingo, base)
}

#[test]
fn a_cruise_missile_gives_a_warning_and_needs_a_pause() {
    let army = [(Role::ReconDrone, 1), (Role::Engineer, 1)];
    let (mut world, weapon, at) = with_flamingo(1, &army);
    let before = world.structures()[1].hit_points;
    world.step(&[by(0, Command::Strike { weapon, at })]);
    let warned = |e: &Event| {
        matches!(
            e,
            Event::Strike {
                player: UKRAINE,
                ..
            }
        )
    };
    assert!(world.events().iter().any(warned));
    let check = world.check_strike(UKRAINE, weapon, at);
    assert_eq!(check, Err(Hold::Reloading));
    let flight = run_until(&mut world, 1500, |w| w.projectiles().is_empty());
    assert!(flight > 90, "zum Reagieren bleiben nur {flight} Ticks");
    assert!(world.structures()[1].hit_points < before - 1000);
}

#[test]
fn strikes_on_unexplored_ground_do_nothing() {
    let mut world = rich_ukraine(1, &[]);
    assert_eq!(research(&mut world, "ua_own_1"), Ok(()));
    let (weapon, at) = (weapon(&world, "fpv"), world.map().starts()[1]);
    world.step(&[by(0, Command::Strike { weapon, at })]);
    assert!(world.projectiles().is_empty());
    assert_eq!(world.player(UKRAINE).unwrap().strikes[0].reload, 0);
}

/// In großen Partien kämpfen die anderen weiter, während ein Geschlagener noch Schläge bereit hätte.
#[test]
fn the_beaten_call_no_more_strikes() {
    let mut scenario = common::scenario();
    scenario.players = vec![Faction::Ukraine, Faction::Russia, Faction::China];
    scenario.points = 1000;
    scenario.terms.goal = Goal::Headquarters;
    let map = include_str!("../../../game/data/maps/gartenstadt.txt");
    let map = Map::from_text(map).unwrap();
    let mut world = World::new(Arc::new(common::rules()), map, &scenario).unwrap();
    assert_eq!(research(&mut world, "ua_own_1"), Ok(()));
    let weapon = weapon(&world, "fpv");
    let base = world.structures().iter().find(|s| s.owner == UKRAINE);
    let base = base.unwrap();
    let (structure, at) = (base.id, base.area.centre());
    assert_eq!(world.check_strike(UKRAINE, weapon, at), Ok(()));
    world.step(&[by(0, Command::Sell { structure })]);
    assert!(!world.is_alive(UKRAINE) && world.winner().is_none());
    world.step(&[by(0, Command::Strike { weapon, at })]);
    assert!(world.projectiles().is_empty());
    assert_eq!(world.player(UKRAINE).unwrap().strikes[0].reload, 0);
}

#[test]
fn air_defence_shoots_down_some_strikes() {
    let mut downed = 0;
    for seed in 0..24 {
        let army = [
            (Role::Engineer, 1),
            (Role::ReconDrone, 1),
            (Role::AirDefence, 3),
        ];
        let (mut world, weapon, at) = with_flamingo(seed, &army);
        world.step(&[by(0, Command::Strike { weapon, at })]);
        for _ in 0..900 {
            world.step(&[]);
            let is_downed = |e: &&Event| matches!(e, Event::Intercepted { airborne: true, .. });
            downed += world.events().iter().filter(is_downed).count();
        }
    }
    assert!((8..24).contains(&downed), "{downed} von 24 abgeschossen");
}

#[test]
fn guided_drones_seek_vehicles_near_the_chosen_place() {
    let mut world = rich_ukraine(1, &[(Role::MainBattleTank, 1)]);
    assert_eq!(research(&mut world, "ua_own_1"), Ok(()));
    let target = with_role(&world, 1, Role::MainBattleTank)[0];
    let (to, attack) = (world.unit(target).unwrap().pos, false);
    let units = units_of(&world, 0);
    world.step(&[by(0, Command::Move { units, to, attack })]);
    run_until(&mut world, 3000, |w| common::knows(w, 0, target));
    let weapon = weapon(&world, "fpv");
    let (from, to) = (world.units()[0].pos, world.unit(target).unwrap().pos);
    let at = to + (from - to) / Fx::from_num(12);
    world.step(&[by(0, Command::Strike { weapon, at })]);
    let drone = world.projectiles().iter().find(|p| p.weapon == weapon);
    assert_eq!(drone.unwrap().target(), Some(target));
}

#[test]
fn broken_paths_are_rejected() {
    for (from, to) in [
        // Beide Wege müssen sich gegenseitig verschließen.
        ("closes: [\"ua_europe\"]", ""),
        ("closes: [\"ua_europe\"]", "closes: [\"ua_moon\"]"),
        ("unlocks: [\"ua_bradley\"", "unlocks: [\"m2a4\""),
        ("unlocks: [\"ua_bradley\"", "unlocks: [\"t_64bv\""),
        ("strike: \"himars\"", "strike: \"laser\""),
        ("strike: \"himars\",", ""),
        ("cost: 60", "cost: 0"),
        ("id: \"ua_usa_2\"", "id: \"ua_usa_1\""),
        ("status: InService", "status: Prototype"),
        ("(sight: 20)", "(sight: 200)"),
        ("(sight: 20)", "(range: 20)"),
    ] {
        let broken = FILES.upgrades.replacen(from, to, 1);
        assert_ne!(broken, FILES.upgrades, "{from} kommt nicht vor");
        let files = RuleFiles {
            upgrades: &broken,
            ..FILES
        };
        assert!(Rules::from_ron(&files).is_err(), "{from} → {to}");
    }
}
