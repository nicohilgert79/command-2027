// SPDX-License-Identifier: GPL-3.0-or-later
//! Basisbau und Wirtschaft mit den ausgelieferten Spieldaten.

mod common;

use common::{
    build, by, find_and_attack, is_complete, near_base, place, place_facing, run_until, set_count,
    structure_kind, units_of, with_role, world_of, world_with,
};
use rts_sim::map::Facing;
use rts_sim::rules::Role;
use rts_sim::world::{BOX_VALUE, Habit, Order, Refusal, Thing};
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

fn supplies(world: &World) -> u32 {
    world.player(ME).unwrap().supplies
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

    // Der mitgelieferte Transporter arbeitet ohne Befehl los.
    let trucks = with_role(&world, 0, Role::SupplyTruck);
    assert_eq!(trucks.len(), 1);
    let expected = [
        Event::Completed { structure: site },
        Event::Produced {
            unit: trucks[0],
            owner: PlayerId(0),
        },
    ];
    assert_eq!(world.events(), expected);
    let before = supplies(&world);
    run_until(&mut world, 1500, |w| supplies(w) == before + 4 * BOX_VALUE);
    let second = run_until(&mut world, 1500, |w| supplies(w) == before + 8 * BOX_VALUE);
    assert!(second < 25 * 30, "eine Runde dauert {second} Ticks");
}

#[test]
fn depots_on_the_own_side_run_dry() {
    let mut world = world_with(|s| s.depot_boxes = 12);
    let stock = |w: &World| w.view(ME).unwrap().home_stock().unwrap();
    assert_eq!(stock(&world), 100, "auch was noch niemand gesehen hat");
    supply_centre(&mut world);
    let near = world.view(ME).unwrap().depots()[0].id;
    let mut last = 100;
    run_until(&mut world, 3 * 60 * 30, |w| {
        assert!(stock(w) <= last, "es wird nie mehr");
        last = stock(w);
        w.view(ME).unwrap().depots().iter().all(|d| d.id != near)
    });
    assert!(last < 100, "das leere Lager zählt noch mit");
    let foe = world.view(PlayerId(1)).unwrap();
    assert_eq!(
        foe.home_stock(),
        Some(100),
        "das betrifft nur die eigene Seite"
    );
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
    let try_at = |world: &World, kind, at| world.placement(ME, kind, at, Facing::South).err();
    assert_eq!(try_at(&world, centre, free), None);
    assert_eq!(
        try_at(&world, factory, free),
        Some(Refusal::Requires(centre))
    );
    let on_base = near_base(&world, 2, 0);
    assert_eq!(try_at(&world, centre, on_base), Some(Refusal::NearBuilding));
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
    poor.step(&[by(
        0,
        Command::Build {
            units,
            kind,
            at,
            facing: Facing::South,
        },
    )]);
    assert_eq!(poor.structures().len(), count);
    assert_eq!(supplies(&poor), 100);
}

/// Kraftwerke stehen hier neben der Zentrale, sie haben kein Tor. Alle Angaben in Zellen.
#[test]
fn refusals_name_the_real_reason() {
    let world = peaceful();
    let plant = structure_kind(&world, "power_plant");
    let refusal = |x, y| {
        let at = near_base(&world, x, y);
        world.placement(ME, plant, at, Facing::South).err()
    };
    assert_eq!(refusal(-6, 0), None, "eine Zelle Abstand genügt");
    assert_eq!(refusal(-5, 0), Some(Refusal::NearBuilding));
    // Das Tor der Zentrale zeigt zur Mitte der Karte.
    assert_eq!(refusal(0, -6), Some(Refusal::BlocksGate));
    assert_eq!(refusal(0, 6), None, "hinter der Zentrale ist Platz");
    assert_eq!(refusal(-12, 0), Some(Refusal::OffMap));
    assert_eq!(refusal(0, 40), Some(Refusal::OffMap), "neben der Karte");
    assert_eq!(refusal(60, 0), Some(Refusal::Unexplored));
    let kinds: Vec<Refusal> = (-13..25)
        .flat_map(|y| (-13..25).map(move |x| (x, y - 24)))
        .filter_map(|(x, y)| refusal(x, y))
        .collect();
    for expected in [Refusal::Terrain, Refusal::NearDepot] {
        assert!(kinds.contains(&expected), "{expected:?} kommt nicht vor");
    }
}

#[test]
fn sites_snap_to_the_nearest_free_place() {
    let world = peaceful();
    let plant = structure_kind(&world, "power_plant");
    let snap = |x, y| world.nearest_site(ME, plant, near_base(&world, x, y), Facing::South);
    let exact = |x, y| world.placement(ME, plant, near_base(&world, x, y), Facing::South);
    assert_eq!(snap(-6, 0), exact(-6, 0));
    assert_eq!(snap(-5, 0), exact(-6, 0));
    assert_eq!(snap(4, -1), exact(6, -1));
    assert_eq!(snap(0, 0), Err(Refusal::NearBuilding), "zu weit daneben");
}

#[test]
fn vehicles_leave_through_the_turned_gate() {
    for facing in Facing::ALL {
        let mut world = peaceful();
        let at = near_base(&world, 9, 2);
        let centre = place_facing(&mut world, "supply_centre", at, facing);
        run_until(&mut world, 3000, |w| is_complete(w, centre));
        let area = world.structure(centre).unwrap().area;
        let truck = with_role(&world, 0, Role::SupplyTruck)[0];
        let position = |w: &World| w.unit(truck).unwrap().pos;
        run_until(&mut world, 300, |w| !area.contains(position(w)));
        let way = position(&world) - area.centre();
        let ahead = facing.direction();
        let along = way.x * ahead.x + way.y * ahead.y;
        assert!(along > 9, "{facing:?}: {way:?}");
        assert!((way - ahead * along).length() < 3, "{facing:?}: {way:?}");
    }
}

/// Aus Stellungen lässt sich ein Hof mauern, aber die letzte Lücke bleibt offen.
#[test]
fn no_building_cuts_off_what_was_reachable() {
    let mut world = world_with(|s| {
        s.players.truncate(1);
        s.supplies = 100_000;
        set_count(s, Role::MainBattleTank, 0);
        set_count(s, Role::InfantryFightingVehicle, 0);
    });
    let at = near_base(&world, -6, 0);
    build(&mut world, "barracks", at);
    let post = structure_kind(&world, "anti_tank_post");
    let at = |world: &World, x: i32, y: i32| near_base(world, 7 + 4 * x, -8 + 4 * y);
    let wall = [(0, 0), (1, 0), (2, 0), (0, 1), (2, 1), (0, 2), (2, 2)];
    let mut sites = Vec::new();
    for (x, y) in &wall {
        let at = at(&world, *x, *y);
        sites.push(place(&mut world, "anti_tank_post", at));
    }
    let last = at(&world, 1, 2);
    let refusal = world.placement(ME, post, last, Facing::South).err();
    assert_eq!(refusal, Some(Refusal::CutsOff));
    run_until(&mut world, 9000, |w| {
        sites.iter().all(|site| is_complete(w, *site))
    });
    let units = with_role(&world, 0, Role::Engineer);
    let (to, attack) = (at(&world, 1, 1), false);
    let inside = units[0];
    world.step(&[by(0, Command::Move { units, to, attack })]);
    run_until(&mut world, 1500, |w| {
        w.unit(inside).unwrap().pos.is_within(to, Fx::from_num(3))
    });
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
        world.step(&[by(
            0,
            Command::Build {
                units,
                kind,
                at,
                facing: Facing::South,
            },
        )]);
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
    assert_eq!(kinds.len(), 7);
    let kinds = kinds[..2].to_vec();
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
    let to = world.map().exit(inside, Default::default()).unwrap();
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
        what: Thing::Structure(enemy_base.kind),
        is_decoy: false,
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

/// Gegnerische Panzer beschießen die eigene Zentrale, bis sie ein Fünftel verloren hat, und ziehen
/// dann ab. Liefert ihre Kennung.
fn shell_the_base(world: &mut World) -> EntityId {
    let base = world.structures()[0].clone();
    let own = with_role(world, 0, Role::MainBattleTank);
    let (far, attack) = (Vec2::from_metres(30, 40), false);
    world.step(&[by(
        0,
        Command::Move {
            units: own,
            to: far,
            attack,
        },
    )]);
    let raiders = with_role(world, 1, Role::MainBattleTank);
    find_and_attack(world, 1, raiders.clone(), base.id);
    let limit = base.hit_points * 4 / 5;
    run_until(world, 6000, |w| {
        w.structure(base.id).unwrap().hit_points < limit
    });
    let away = world.map().starts()[1];
    world.step(&[by(
        1,
        Command::Move {
            units: raiders,
            to: away,
            attack,
        },
    )]);
    base.id
}

#[test]
fn buildings_under_fire_cannot_be_sold_and_damage_lowers_the_price() {
    let mut world = world_of(&[(Role::MainBattleTank, 4)]);
    let structure = shell_the_base(&mut world);
    let sell = || by(0, Command::Sell { structure });
    let before = supplies(&world);
    world.step(&[sell()]);
    assert!(world.structure(structure).is_some(), "noch unter Beschuss");
    assert!(world.structure(structure).unwrap().alarm(world.tick()) > 0);

    run_until(&mut world, 2000, |w| {
        w.structure(structure).unwrap().alarm(w.tick()) == 0
    });
    let sold = world.structure(structure).unwrap().clone();
    let kind = world.rules().structures[sold.kind].clone();
    world.step(&[sell()]);
    assert!(world.structure(structure).is_none());
    let share = |full: i32| i64::from(full) * i64::from(sold.hit_points);
    let expected = share(kind.cost as i32 / 2) / i64::from(kind.hit_points);
    assert_eq!(i64::from(supplies(&world) - before), expected);
    assert!(expected < i64::from(kind.cost / 2));
}

#[test]
fn engineers_with_auto_repair_wait_for_the_fire_to_end_and_return_to_their_post() {
    let mut world = world_of(&[(Role::MainBattleTank, 4), (Role::Engineer, 1)]);
    let units = with_role(&world, 0, Role::Engineer);
    let engineer = units[0];
    let to = near_base(&world, -7, 5);
    let attack = false;
    world.step(&[by(
        0,
        Command::Move {
            units: units.clone(),
            to,
            attack,
        },
    )]);
    world.step(&[by(
        0,
        Command::Habit {
            units,
            habit: Habit::Tend,
            on: true,
        },
    )]);
    run_until(&mut world, 1500, |w| {
        matches!(w.unit(engineer).unwrap().order, Order::Idle)
    });
    let post = world.unit(engineer).unwrap().pos;

    let base = shell_the_base(&mut world);
    let is_whole = |w: &World| {
        let structure = w.structure(base).unwrap();
        !structure.needs_work(w.rules())
    };
    while !is_whole(&world) {
        world.step(&[]);
        let structure = world.structure(base).unwrap();
        let works = matches!(
            world.unit(engineer).unwrap().order,
            Order::Work {
                by_itself: true,
                ..
            }
        );
        assert!(!works || structure.alarm(world.tick()) == 0);
        assert!(world.tick() < 20_000, "niemand repariert");
    }
    run_until(&mut world, 1500, |w| {
        matches!(w.unit(engineer).unwrap().order, Order::Idle)
    });
    let pos = world.unit(engineer).unwrap().pos;
    assert!(pos.is_within(post, Fx::from_num(13)), "zurück am Posten");
}
