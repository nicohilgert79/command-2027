// SPDX-License-Identifier: GPL-3.0-or-later
//! Artillerie, Lenkwaffen, Flugabwehr, Fluggeräte und bewaffnete Gebäude.

mod common;

use common::{
    build, by, near_base, run_until, set_count, units_of, with_role, world_of, world_with,
};
use rts_sim::rules::{Flight, Role};
use rts_sim::{Command, EntityId, Event, PlayerId, Vec2, World};

const SECOND: u32 = 30;

fn go(world: &mut World, player: u8, role: Role, to: Vec2, attack: bool) {
    let units = with_role(world, player, role);
    world.step(&[by(player, Command::Move { units, to, attack })]);
}

fn hit_points(world: &World, id: EntityId) -> i32 {
    let unit = world.unit(id).map(|u| u.hit_points);
    unit.or(world.structure(id).map(|s| s.hit_points))
        .unwrap_or(0)
}

fn base_of(world: &World, player: u8) -> EntityId {
    let mut structures = world.structures().iter();
    let base = structures.find(|s| s.owner == PlayerId(player));
    base.unwrap().id
}

/// Punkt auf dem Weg zum Gegner, `metres` vor seiner Basis.
fn before_enemy(world: &World, metres: i32) -> Vec2 {
    let (own, enemy) = (world.map().starts()[0], world.map().starts()[1]);
    let way = own - enemy;
    enemy + way / way.length() * rts_sim::Fx::from_num(metres)
}

fn has_arrived(world: &World, player: u8, role: Role) -> bool {
    let units = with_role(world, player, role);
    let mut units = units.iter().map(|id| world.unit(*id).unwrap());
    units.all(|u| matches!(u.order, rts_sim::world::Order::Idle))
}

/// Rechnet `ticks` weiter und zählt die Schüsse der Einheiten und Gebäude in `shooters`.
fn count_shots(world: &mut World, ticks: u32, shooters: &[EntityId]) -> usize {
    let mut shots = 0;
    for _ in 0..ticks {
        world.step(&[]);
        let is_shot =
            |e: &&Event| matches!(e, Event::Fired { shooter, .. } if shooters.contains(shooter));
        shots += world.events().iter().filter(is_shot).count();
    }
    shots
}

#[test]
fn artillery_needs_someone_to_see_the_target() {
    let mut world = world_of(&[(Role::Artillery, 1), (Role::ReconDrone, 1)]);
    // Die Truppe des Gegners soll hier nicht mitreden.
    let (units, attack) = (common::units_of(&world, 1), false);
    let to = before_enemy(&world, -60);
    world.step(&[common::by(1, Command::Move { units, to, attack })]);
    let guns = with_role(&world, 0, Role::Artillery);
    let base = base_of(&world, 1);
    let place = before_enemy(&world, 135);
    go(&mut world, 0, Role::Artillery, place, true);
    run_until(&mut world, 120 * SECOND, |w| {
        has_arrived(w, 0, Role::Artillery)
    });
    assert_eq!(count_shots(&mut world, 10 * SECOND, &guns), 0);
    let full = hit_points(&world, base);

    let place = before_enemy(&world, 100);
    go(&mut world, 0, Role::ReconDrone, place, false);
    run_until(&mut world, 60 * SECOND, |w| hit_points(w, base) < full);
}

#[test]
fn artillery_cannot_hit_what_is_too_close() {
    let mut world = world_of(&[(Role::Artillery, 1)]);
    let guns = with_role(&world, 0, Role::Artillery);
    let base = base_of(&world, 1);
    let place = before_enemy(&world, 30);
    go(&mut world, 0, Role::Artillery, place, false);
    run_until(&mut world, 120 * SECOND, |w| {
        has_arrived(w, 0, Role::Artillery)
    });
    assert!(common::knows(&world, 0, base));
    assert_eq!(count_shots(&mut world, 10 * SECOND, &guns), 0);
}

#[test]
fn a_shell_hurts_everyone_around_the_impact() {
    let mut world = world_of(&[
        (Role::Artillery, 1),
        (Role::Infantry, 4),
        (Role::ReconDrone, 1),
    ]);
    let place = before_enemy(&world, 90);
    go(&mut world, 0, Role::ReconDrone, place, false);
    let place = before_enemy(&world, 135);
    go(&mut world, 0, Role::Artillery, place, true);
    let squads = with_role(&world, 1, Role::Infantry);
    let full = hit_points(&world, squads[0]);
    let hurt = |w: &World| squads.iter().filter(|s| hit_points(w, **s) < full).count();
    run_until(&mut world, 120 * SECOND, |w| hurt(w) > 0);
    assert!(hurt(&world) >= 2, "nur {} getroffen", hurt(&world));
}

#[test]
fn guided_missiles_follow_their_target() {
    let mut world = world_of(&[(Role::AntiTankTeam, 1), (Role::SupplyTruck, 1)]);
    let target = with_role(&world, 1, Role::SupplyTruck)[0];
    let place = before_enemy(&world, 60);
    go(&mut world, 0, Role::AntiTankTeam, place, true);
    // Der Transporter fährt quer zur Schussrichtung davon.
    run_until(&mut world, 120 * SECOND, |w| !w.projectiles().is_empty());
    let to = world.map().starts()[1] + Vec2::from_metres(-10, 60);
    go(&mut world, 1, Role::SupplyTruck, to, false);
    let mut hit = None;
    for _ in 0..5 * SECOND {
        world.step(&[]);
        for event in world.events() {
            if let Event::Impact { hit: victim, .. } = event {
                hit = hit.or(*victim);
            }
        }
    }
    let shot = &world.rules().weapons[world
        .rules()
        .find(rts_sim::rules::Faction::Europe, Role::AntiTankTeam)
        .and_then(|u| world.rules().units[u].weapon)
        .unwrap()];
    assert_eq!(shot.flight, Flight::Guided);
    assert!(hit.is_some_and(|id| id == target || id == base_of(&world, 1)));
}

#[test]
fn only_some_weapons_reach_aircraft() {
    let rules = common::rules();
    for unit in &rules.units {
        let hits_air = unit.weapon.map(|w| rules.weapons[w].can_hit(true));
        let expected = match unit.role {
            Role::AirDefence
            | Role::InfantryFightingVehicle
            | Role::ScoutVehicle
            | Role::Fighter
            | Role::Infantry => Some(true),
            Role::SupplyTruck
            | Role::Engineer
            | Role::CounterBatteryRadar
            | Role::Jammer
            | Role::DroneTeam
            | Role::ReconDrone
            | Role::CargoPlane => None,
            _ => Some(false),
        };
        assert_eq!(hits_air, expected, "{}", unit.id);
    }

    // Über Panzern ist eine Drohne sicher, über der Flugabwehr nicht.
    for (role, survives) in [(Role::MainBattleTank, true), (Role::AirDefence, false)] {
        let mut world = world_of(&[(role, 2), (Role::ReconDrone, 1)]);
        let drone = with_role(&world, 0, Role::ReconDrone);
        let to = world.map().starts()[1];
        go(&mut world, 0, Role::ReconDrone, to, false);
        for _ in 0..40 * SECOND {
            world.step(&[]);
        }
        assert_eq!(world.unit(drone[0]).is_some(), survives, "{role:?}");
    }
}

#[test]
fn aircraft_fly_straight_over_water_and_buildings() {
    let mut world = world_of(&[(Role::AttackHelicopter, 1)]);
    let helicopter = units_of(&world, 0)[0];
    let kind = world.unit(helicopter).unwrap().kind;
    let from = world.unit(helicopter).unwrap().pos;
    // Vom Fluss gibt es nur an den Übergängen ein anderes Ufer.
    let to = world.map().centre() + Vec2::from_metres(0, -40);
    let speed = world.rules().units[kind].speed;
    let direct: u32 = ((to - from).length() / speed).to_num();
    go(&mut world, 0, Role::AttackHelicopter, to, false);
    let near = |w: &World| {
        let pos = w.unit(helicopter).unwrap().pos;
        pos.is_within(to, rts_sim::Fx::from_num(3))
    };
    let ticks = run_until(&mut world, 60 * SECOND, near);
    assert!(ticks < direct * 13 / 10, "{ticks} statt {direct} Ticks");
}

/// Ein Gebäude mit Waffe, dazu ein Gegner auf dem Weg dorthin.
fn guarded_base(post: &str, needs: &[(&str, i32, i32)], attacker: Role) -> (World, EntityId) {
    let mut world = world_with(|s| {
        s.supplies = 20_000;
        set_count(s, Role::MainBattleTank, 0);
        set_count(s, Role::InfantryFightingVehicle, 0);
        let squad = rts_sim::scenario::Squad {
            role: attacker,
            count: 1,
        };
        s.army.push(squad);
    });
    // Die eigene Einheit gleicher Art soll nicht mitkämpfen.
    let away = Vec2::from_metres(12, 12);
    go(&mut world, 0, attacker, away, false);
    for (id, x, y) in needs {
        let at = near_base(&world, *x, *y);
        build(&mut world, id, at);
    }
    let at = near_base(&world, 9, 7);
    let post = build(&mut world, post, at);
    (world, post)
}

#[test]
fn armed_buildings_defend_themselves() {
    let (mut world, post) = guarded_base(
        "anti_tank_post",
        &[("barracks", 10, -8)],
        Role::MainBattleTank,
    );
    let tank = with_role(&world, 1, Role::MainBattleTank)[0];
    let full = hit_points(&world, tank);
    let to = world.structure(post).unwrap().area.centre();
    go(&mut world, 1, Role::MainBattleTank, to, false);
    run_until(&mut world, 120 * SECOND, |w| hit_points(w, tank) < full);
}

#[test]
fn air_defence_post_is_silent_without_power() {
    let needs = [
        ("supply_centre", 9, 0),
        ("vehicle_factory", 2, -10),
        ("power_plant", -8, -4),
    ];
    let (world, post) = guarded_base("air_defence_post", &needs, Role::ReconDrone);
    assert!(!world.power(PlayerId(0)).is_short());
    let drone = with_role(&world, 1, Role::ReconDrone)[0];
    let above = world.structure(post).unwrap().area.centre();
    let mut dark = world.clone();
    let kind = world.rules().find_structure("power_plant").unwrap();
    let mut plants = dark.structures().iter().filter(|s| s.kind == kind);
    let structure = plants.next().unwrap().id;
    dark.step(&[by(0, Command::Sell { structure })]);
    assert!(dark.power(PlayerId(0)).is_short());

    for (mut world, survives) in [(world, false), (dark, true)] {
        go(&mut world, 1, Role::ReconDrone, above, false);
        for _ in 0..40 * SECOND {
            world.step(&[]);
        }
        assert_eq!(world.unit(drone).is_some(), survives);
    }
}

/// Mit dem Befehl auf einen Punkt fahren sie auf Schussweite heran und schießen, obwohl dort niemand
/// steht, auch mit eingestelltem Feuer. Ein neuer Befehl beendet das.
#[test]
fn units_shell_a_point_on_the_ground() {
    let mut world = world_of(&[
        (Role::MainBattleTank, 1),
        (Role::AirDefence, 1),
        (Role::AntiTankTeam, 1),
    ]);
    let tanks = with_role(&world, 0, Role::MainBattleTank);
    let flak = with_role(&world, 0, Role::AirDefence);
    let units = units_of(&world, 0);
    let at = before_enemy(&world, 150);
    world.step(&[by(0, Command::Bombard { units, at })]);
    let mut impacts = Vec::new();
    for _ in 0..90 * SECOND {
        world.step(&[]);
        for event in world.events() {
            match event {
                Event::Impact { pos, way, .. } => impacts.push((*pos, *way)),
                Event::Fired { shooter, .. } => assert!(!flak.contains(shooter)),
                _ => {}
            }
        }
    }
    assert!(impacts.len() > 10, "nur {} Einschläge", impacts.len());
    let near = |(pos, _): &&(Vec2, Vec2)| (*pos - at).length() < rts_sim::Fx::from_num(12);
    assert!(impacts.iter().filter(near).count() * 10 > impacts.len() * 9);
    assert!(impacts.iter().all(|(_, way)| way.length() > 0));
    assert!(world.unit(tanks[0]).unwrap().gun.target.is_none());

    let units = tanks.clone();
    world.step(&[by(0, Command::Stop { units })]);
    assert_eq!(count_shots(&mut world, 10 * SECOND, &tanks), 0);
}
