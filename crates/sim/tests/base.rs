// SPDX-License-Identifier: GPL-3.0-or-later
//! Basisbau und Wirtschaft mit den ausgelieferten Spieldaten.

mod common;

use common::{by, find_and_attack, run_until, set_count, units_of, with_role, world_with};
use rts_sim::map::CELL_SIZE;
use rts_sim::rules::Role;
use rts_sim::world::{BOX_VALUE, Order, Refusal};
use rts_sim::{Command, EntityId, Event, Fx, PlayerId, Vec2, World};

const ME: PlayerId = PlayerId(0);

/// Ein Spieler allein mit einem Pionier.
fn peaceful() -> World {
    world_with(|s| {
        s.players.truncate(1);
        set_count(s, Role::MainBattleTank, 0);
        set_count(s, Role::InfantryFightingVehicle, 0);
    })
}

fn structure_kind(world: &World, id: &str) -> usize {
    world.rules().find_structure(id).unwrap()
}

fn supplies(world: &World) -> u32 {
    world.player(ME).unwrap().supplies
}

/// Punkt neben der Kommandozentrale, `x` und `y` in Zellen.
fn near_base(world: &World, x: i32, y: i32) -> Vec2 {
    world.map().starts()[0] + Vec2::from_metres(x * CELL_SIZE, y * CELL_SIZE)
}

/// Befiehlt den Bau und liefert die Kennung der Baustelle.
fn place(world: &mut World, id: &str, at: Vec2) -> EntityId {
    let units = with_role(world, 0, Role::Engineer);
    let kind = structure_kind(world, id);
    assert!(world.placement(ME, kind, at).is_ok(), "{id}");
    world.step(&[by(0, Command::Build { units, kind, at })]);
    world.structures().last().unwrap().id
}

fn is_complete(world: &World, id: EntityId) -> bool {
    world.structure(id).unwrap().is_complete(world.rules())
}

fn build(world: &mut World, id: &str, at: Vec2) -> EntityId {
    let site = place(world, id, at);
    run_until(world, 3000, |w| is_complete(w, site));
    site
}

fn supply_centre(world: &mut World) -> EntityId {
    let at = near_base(world, 9, 0);
    build(world, "supply_centre", at)
}

#[test]
fn engineer_erects_a_building_that_starts_the_economy() {
    let mut world = peaceful();
    let before = supplies(&world);
    let kind = structure_kind(&world, "supply_centre");
    let cost = world.rules().structures[kind].cost;

    let at = near_base(&world, 9, 0);
    let site = place(&mut world, "supply_centre", at);
    assert_eq!(supplies(&world), before - cost, "bezahlt wird sofort");
    assert!(world.structure(site).unwrap().hit_points < 300);
    run_until(&mut world, 3000, |w| is_complete(w, site));
    let structure = world.structure(site).unwrap();
    let full = world.rules().structures[kind].hit_points;
    assert_eq!(structure.hit_points, full);
    assert_eq!(world.events(), [Event::Completed { structure: site }]);

    // Der mitgelieferte Transporter arbeitet ohne Befehl los.
    assert_eq!(with_role(&world, 0, Role::SupplyTruck).len(), 1);
    let before = supplies(&world);
    run_until(&mut world, 1500, |w| supplies(w) == before + 4 * BOX_VALUE);
    let second = run_until(&mut world, 1500, |w| supplies(w) == before + 8 * BOX_VALUE);
    assert!(second < 25 * 30, "eine Runde dauert {second} Ticks");
}

#[test]
fn engineer_works_through_all_sites() {
    let mut world = peaceful();
    let first = near_base(&world, 9, 0);
    let second = near_base(&world, 5, -10);
    let sites = [first, second].map(|at| place(&mut world, "supply_centre", at));
    run_until(&mut world, 4500, |w| {
        sites.iter().all(|site| is_complete(w, *site))
    });
}

#[test]
fn placement_explains_what_is_missing() {
    let mut world = peaceful();
    let (centre, factory) = (
        structure_kind(&world, "supply_centre"),
        structure_kind(&world, "vehicle_factory"),
    );
    let free = near_base(&world, 9, 0);
    let try_at = |world: &World, kind, at| world.placement(ME, kind, at).err();
    assert_eq!(try_at(&world, centre, free), None);
    assert_eq!(
        try_at(&world, factory, free),
        Some(Refusal::Requires(centre))
    );
    let on_base = near_base(&world, 2, 0);
    assert_eq!(try_at(&world, centre, on_base), Some(Refusal::Blocked));
    let on_depot = world.view(ME).unwrap().depots()[0].area.centre();
    assert_eq!(try_at(&world, centre, on_depot), Some(Refusal::NearDepot));
    let far_away = world.map().starts()[1];
    assert_eq!(try_at(&world, centre, far_away), Some(Refusal::Unexplored));

    // Eine Baustelle erfüllt die Voraussetzung noch nicht.
    place(&mut world, "supply_centre", free);
    let other = near_base(&world, 5, -10);
    assert_eq!(
        try_at(&world, factory, other),
        Some(Refusal::Requires(centre))
    );
    let before = supplies(&world);
    let structure = place(&mut world, "supply_centre", other);
    world.step(&[by(0, Command::Sell { structure })]);
    assert_eq!(supplies(&world), before, "ein Baustopp bringt alles zurück");

    let mut poor = world_with(|s| s.supplies = 100);
    assert_eq!(try_at(&poor, centre, free), Some(Refusal::Unaffordable));
    let units = with_role(&poor, 0, Role::Engineer);
    let count = poor.structures().len();
    let (kind, at) = (centre, free);
    poor.step(&[by(0, Command::Build { units, kind, at })]);
    assert_eq!(poor.structures().len(), count);
    assert_eq!(supplies(&poor), 100);
}

#[test]
fn only_engineers_build_and_only_their_own() {
    let mut world = world_with(|_| {});
    let kind = structure_kind(&world, "supply_centre");
    let at = near_base(&world, 9, 0);
    let count = world.structures().len();
    let tanks = with_role(&world, 0, Role::MainBattleTank);
    let foreign = with_role(&world, 1, Role::Engineer);
    for units in [tanks, foreign] {
        world.step(&[by(0, Command::Build { units, kind, at })]);
        assert_eq!(world.structures().len(), count);
    }
}

#[test]
fn factory_produces_queued_vehicles_and_refunds_cancelled_ones() {
    let mut world = peaceful();
    supply_centre(&mut world);
    let at = near_base(&world, 2, -10);
    let factory = build(&mut world, "vehicle_factory", at);
    let at = near_base(&world, -8, -4);
    build(&mut world, "power_plant", at);

    let kinds: Vec<usize> = world.products(world.structure(factory).unwrap()).collect();
    assert_eq!(kinds.len(), 2);
    let costs: Vec<u32> = kinds.iter().map(|k| world.rules().units[*k].cost).collect();
    let structure = factory;
    let to = near_base(&world, 14, -10);
    let before = supplies(&world);
    let order = |kind| by(0, Command::Produce { structure, kind });
    world.step(&[
        by(0, Command::Rally { structure, to }),
        order(kinds[0]),
        order(kinds[1]),
        order(kinds[0]),
        by(
            0,
            Command::Cancel {
                structure,
                index: 2,
            },
        ),
    ]);
    assert_eq!(world.structure(factory).unwrap().queue, kinds);
    assert!(supplies(&world) <= before - costs[0] - costs[1] + 4 * BOX_VALUE);

    let roles = [Role::MainBattleTank, Role::InfantryFightingVehicle];
    run_until(&mut world, 1500, |w| {
        roles.iter().all(|r| with_role(w, 0, *r).len() == 1)
    });
    for _ in 0..450 {
        world.step(&[]);
    }
    for role in roles {
        let unit = world.unit(with_role(&world, 0, role)[0]).unwrap();
        assert!(matches!(unit.order, Order::Idle), "{unit:?}");
        assert!(world.map().is_open(unit.pos));
        assert!(
            (unit.pos - to).length() < 20,
            "{unit:?} fehlt am Sammelpunkt"
        );
    }
}

#[test]
fn factories_slow_down_without_enough_power() {
    let mut world = peaceful();
    let structure = supply_centre(&mut world);
    assert!(
        !world.power(ME).is_short(),
        "die Zentrale versorgt das Erste"
    );
    let at = near_base(&world, 2, -10);
    let factory = build(&mut world, "vehicle_factory", at);
    assert!(world.power(ME).is_short());

    let truck = world.products(world.structure(structure).unwrap()).next();
    let kind = truck.unwrap();
    let duration = world.rules().units[kind].build_ticks;
    let produce = |world: &mut World| {
        let trucks = with_role(world, 0, Role::SupplyTruck).len();
        world.step(&[by(0, Command::Produce { structure, kind })]);
        run_until(world, 4 * duration, |w| {
            with_role(w, 0, Role::SupplyTruck).len() > trucks
        })
    };
    let slow = produce(&mut world);
    assert!(slow > 2 * duration && slow <= 3 * duration, "{slow} Ticks");

    let at = near_base(&world, -8, -4);
    let plant = build(&mut world, "power_plant", at);
    assert!(!world.power(ME).is_short());
    let fast = produce(&mut world);
    assert!(fast <= duration, "{fast} Ticks");
    for structure in [plant, factory] {
        world.step(&[by(0, Command::Sell { structure })]);
    }
    assert!(!world.power(ME).is_short());
}

#[test]
fn factory_rejects_foreign_and_unknown_vehicles() {
    let mut world = world_with(|_| {});
    let base = world.structures()[0].id;
    let before = supplies(&world);
    let foreign_engineer = world.unit(with_role(&world, 1, Role::Engineer)[0]).unwrap();
    let own_tank = world
        .unit(with_role(&world, 0, Role::MainBattleTank)[0])
        .unwrap();
    for kind in [foreign_engineer.kind, own_tank.kind, 9999] {
        world.step(&[by(
            0,
            Command::Produce {
                structure: base,
                kind,
            },
        )]);
        assert!(world.structure(base).unwrap().queue.is_empty());
    }
    // Der Gegner darf hier auch nichts bestellen oder verkaufen.
    let kind = world
        .unit(with_role(&world, 0, Role::Engineer)[0])
        .unwrap()
        .kind;
    world.step(&[
        by(
            1,
            Command::Produce {
                structure: base,
                kind,
            },
        ),
        by(1, Command::Sell { structure: base }),
    ]);
    assert!(world.structure(base).unwrap().queue.is_empty());
    assert_eq!(supplies(&world), before);
}

#[test]
fn vehicles_stopped_in_the_gate_still_come_out() {
    let mut world = peaceful();
    let base = world.structures()[0].id;
    let kind = world.unit(units_of(&world, 0)[0]).unwrap().kind;
    let structure = base;
    world.step(&[by(0, Command::Produce { structure, kind })]);
    run_until(&mut world, 900, |w| units_of(w, 0).len() == 2);
    let id = units_of(&world, 0)[1];
    let inside = world.unit(id).unwrap().pos;
    assert!(!world.map().is_open(inside));
    // Ein anderes Fahrzeug parkt genau vor dem Tor.
    let to = world.map().exit(inside).unwrap();
    let units = vec![units_of(&world, 0)[0]];
    let attack = false;
    let block = by(0, Command::Move { units, to, attack });
    let stop = by(0, Command::Stop { units: vec![id] });
    world.step(&[block, stop]);
    run_until(&mut world, 300, |w| {
        w.map().is_open(w.unit(id).unwrap().pos)
    });
}

#[test]
fn many_trucks_share_one_depot_without_jamming() {
    let mut world = peaceful();
    let centre = supply_centre(&mut world);
    let truck = world
        .unit(with_role(&world, 0, Role::SupplyTruck)[0])
        .unwrap();
    let (structure, kind) = (centre, truck.kind);
    let order = by(0, Command::Produce { structure, kind });
    world.step(&vec![order; 5]);
    run_until(&mut world, 3000, |w| {
        with_role(w, 0, Role::SupplyTruck).len() == 6
    });
    let before = supplies(&world);
    for _ in 0..1800 {
        world.step(&[]);
    }
    let boxes = (supplies(&world) - before) / BOX_VALUE;
    // Ein einzelner Transporter schafft in dieser Zeit gut 12 Kisten.
    assert!(boxes > 6 * 8, "nur {boxes} Kisten in einer Minute");
}

#[test]
fn empty_depots_disappear_and_trucks_move_on() {
    let mut world = world_with(|s| {
        s.players.truncate(1);
        s.depot_boxes = 6;
        set_count(s, Role::MainBattleTank, 0);
        set_count(s, Role::InfantryFightingVehicle, 0);
    });
    let depots = world.depots().len();
    supply_centre(&mut world);
    let before = supplies(&world);
    run_until(&mut world, 9000, |w| w.depots().len() == depots - 1);
    let gone = |w: &World| supplies(w) >= before + 6 * BOX_VALUE;
    run_until(&mut world, 3000, gone);
    // In Reichweite liegt noch ein zweites Lager.
    run_until(&mut world, 9000, |w| supplies(w) >= before + 12 * BOX_VALUE);
    // Danach ist in der Nähe nichts mehr zu holen.
    run_until(&mut world, 3000, |w| {
        let truck = with_role(w, 0, Role::SupplyTruck)[0];
        matches!(w.unit(truck).unwrap().order, Order::Idle)
    });
    assert_eq!(supplies(&world), before + 12 * BOX_VALUE);
}

#[test]
fn units_make_room_for_a_new_building() {
    let mut world = world_with(|s| s.players.truncate(1));
    let at = near_base(&world, 9, 0);
    let units = units_of(&world, 0);
    let attack = false;
    let to = at;
    world.step(&[by(0, Command::Move { units, to, attack })]);
    for _ in 0..600 {
        world.step(&[]);
    }
    let site = place(&mut world, "supply_centre", at);
    let area = world.structure(site).unwrap().area;
    run_until(&mut world, 900, |w| {
        w.units()
            .iter()
            .all(|u| w.map().is_open(u.pos) && !area.contains(u.pos))
    });
    run_until(&mut world, 3000, |w| is_complete(w, site));
}

#[test]
fn abandoned_site_can_be_resumed_and_damage_repaired() {
    let mut world = peaceful();
    let at = near_base(&world, 9, 0);
    let site = place(&mut world, "supply_centre", at);
    let units = with_role(&world, 0, Role::Engineer);
    run_until(&mut world, 1500, |w| w.structure(site).unwrap().built > 100);
    let (to, attack) = (near_base(&world, 0, -10), false);
    let away = units.clone();
    world.step(&[by(
        0,
        Command::Move {
            units: away,
            to,
            attack,
        },
    )]);
    let built = world.structure(site).unwrap().built;
    for _ in 0..600 {
        world.step(&[]);
    }
    assert_eq!(world.structure(site).unwrap().built, built);
    let structure = site;
    world.step(&[by(0, Command::Work { units, structure })]);
    run_until(&mut world, 1500, |w| is_complete(w, site));
}

#[test]
fn buildings_can_be_destroyed_and_free_their_ground() {
    let mut world = world_with(|s| {
        set_count(s, Role::MainBattleTank, 8);
    });
    let enemy_base = world.structures()[1].clone();
    // Die Verteidiger sind anderswo beschäftigt.
    let units = units_of(&world, 1);
    let (to, attack) = (Vec2::from_metres(370, 240), false);
    world.step(&[by(1, Command::Move { units, to, attack })]);
    let units = with_role(&world, 0, Role::MainBattleTank);
    let target = enemy_base.id;
    find_and_attack(&mut world, 0, units, target);
    run_until(&mut world, 6000, |w| w.structure(target).is_none());
    assert!(world.map().is_open(enemy_base.area.centre()));
    let destroyed = Event::Destroyed {
        id: target,
        owner: enemy_base.owner,
        pos: enemy_base.area.centre(),
    };
    assert!(world.events().contains(&destroyed));
}

#[test]
fn selling_returns_half_the_price() {
    let mut world = peaceful();
    let base = world.structures()[0].clone();
    let before = supplies(&world);
    world.step(&[by(0, Command::Sell { structure: base.id })]);
    let cost = world.rules().structures[base.kind].cost;
    assert_eq!(supplies(&world), before + cost / 2);
    assert!(world.structure(base.id).is_none());
    assert!(world.map().is_open(base.area.centre()));
}

#[test]
fn new_vehicles_never_leave_through_a_wall() {
    let mut world = peaceful();
    let centre = supply_centre(&mut world);
    let area = world.structure(centre).unwrap().area;
    let truck = world
        .unit(with_role(&world, 0, Role::SupplyTruck)[0])
        .unwrap();
    let (id, structure, kind) = (truck.id, centre, truck.kind);
    world.step(&[by(0, Command::Produce { structure, kind })]);
    let mut last = world.unit(id).unwrap().pos;
    run_until(&mut world, 300, |w| !area.contains(w.unit(id).unwrap().pos));
    let out = world.unit(id).unwrap().pos;
    assert!(
        out.y > last.y && (out.x - last.x).abs() < Fx::from_num(2),
        "{last:?} → {out:?}"
    );
    last = out;
    assert!(last.y >= area.centre().y);
}
