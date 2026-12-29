// SPDX-License-Identifier: GPL-3.0-or-later
//! Trupps mit Angriffsdrohnen.

mod common;

use common::{by, field_with, metres, run_until, units_of, with_role};
use rts_sim::rules::Role;
use rts_sim::world::{Habit, Order};
use rts_sim::{Command, EntityId, PlayerId, World};

fn unit(world: &World, id: EntityId) -> &rts_sim::world::Unit {
    world.unit(id).expect("lebt noch")
}

fn wait(world: &mut World, ticks: u32) {
    for _ in 0..ticks {
        world.step(&[]);
    }
}

fn arrive(world: &mut World, player: u8, id: EntityId, x: i32, y: i32) {
    let (units, to, attack) = (vec![id], metres(x, y), false);
    world.step(&[by(player, Command::Move { units, to, attack })]);
    run_until(world, 6000, |w| {
        w.unit(id).is_none_or(|u| matches!(u.order, Order::Idle))
    });
}

fn hold_fire(world: &mut World, player: u8, on: bool) {
    let units = units_of(world, player);
    let habit = Habit::HoldFire;
    world.step(&[by(player, Command::Habit { units, habit, on })]);
}

/// Ein Trupp und eine Aufklärungsdrohne, die für ihn sieht. 110 Meter weiter steht der Gegner mit
/// `foe` und rührt sich nicht. Noch schießt niemand.
fn standoff(foe: Role) -> (World, EntityId, EntityId) {
    let army = [
        (Role::AttackDroneTeam, 60, 100),
        (Role::ReconDrone, 110, 100),
        (foe, 40, 180),
    ];
    let (mut world, ids) = field_with(&army);
    for player in [0, 1] {
        hold_fire(&mut world, player, true);
    }
    let foe = with_role(&world, 1, foe)[0];
    arrive(&mut world, 1, foe, 170, 100);
    (world, ids[0], foe)
}

fn ready(world: &World, team: EntityId) -> u32 {
    unit(world, team).drones.unwrap().ready
}

#[test]
fn a_team_steers_one_drone_at_a_time_and_stays_put() {
    let (mut world, team, tank) = standoff(Role::MainBattleTank);
    let (start, whole) = (unit(&world, team).pos, unit(&world, tank).hit_points);
    assert_eq!(ready(&world, team), 3);
    hold_fire(&mut world, 0, false);
    run_until(&mut world, 200, |w| unit(w, team).is_piloting());
    assert_eq!(ready(&world, team), 2);

    // Der Befehl gilt erst, wenn die Drohne angekommen ist.
    let (units, to, attack) = (vec![team], metres(60, 60), false);
    world.step(&[by(0, Command::Move { units, to, attack })]);
    while unit(&world, team).is_piloting() {
        assert_eq!(unit(&world, team).pos, start);
        assert!(world.projectiles().len() <= 1);
        world.step(&[]);
    }
    assert!(unit(&world, tank).hit_points < whole);
    wait(&mut world, 30);
    assert_ne!(unit(&world, team).pos, start);
}

#[test]
fn a_team_runs_out_of_drones_and_builds_new_ones_while_it_stands() {
    let (mut world, team, _) = standoff(Role::MainBattleTank);
    hold_fire(&mut world, 0, false);
    run_until(&mut world, 1500, |w| ready(w, team) == 0);
    hold_fire(&mut world, 0, true);
    let kind = &world.rules().units[unit(&world, team).kind];
    let assembly = kind.drones.unwrap().assembly;
    run_until(&mut world, assembly + 400, |w| ready(w, team) == 1);
    arrive(&mut world, 0, team, 60, 40);
    assert_eq!(ready(&world, team), 1, "unterwegs baut er nicht");
    wait(&mut world, 3 * assembly);
    assert_eq!(ready(&world, team), 3, "mehr als drei trägt er nicht");
}

#[test]
fn without_its_pilot_a_drone_misses() {
    let army = [
        (Role::AttackDroneTeam, 60, 100),
        (Role::ReconDrone, 110, 100),
        (Role::MainBattleTank, 40, 180),
        (Role::Infantry, 60, 180),
    ];
    let (mut world, ids) = field_with(&army);
    let team = ids[0];
    for player in [0, 1] {
        hold_fire(&mut world, player, true);
    }
    let tank = with_role(&world, 1, Role::MainBattleTank)[0];
    let squad = with_role(&world, 1, Role::Infantry)[0];
    arrive(&mut world, 1, tank, 170, 100);
    arrive(&mut world, 1, squad, 60, 72);
    let whole = unit(&world, tank).hit_points;
    // Der Trupp startet erst, als es für ihn fast zu spät ist.
    let units = vec![squad];
    world.step(&[by(
        1,
        Command::Attack {
            units,
            target: team,
        },
    )]);
    let full = unit(&world, team).hit_points;
    run_until(&mut world, 300, |w| unit(w, team).hit_points < full / 2);
    let (units, target) = (vec![team], tank);
    world.step(&[by(0, Command::Attack { units, target })]);
    run_until(&mut world, 60, |w| unit(w, team).is_piloting());
    run_until(&mut world, 90, |w| w.unit(team).is_none());
    assert_eq!(
        world.projectiles().iter().filter(|p| p.is_piloted).count(),
        1
    );
    run_until(&mut world, 200, |w| w.projectiles().is_empty());
    assert_eq!(unit(&world, tank).hit_points, whole);
}

#[test]
fn the_camera_shows_what_lies_below() {
    let (mut world, team, tank) = standoff(Role::MainBattleTank);
    hold_fire(&mut world, 0, false);
    run_until(&mut world, 200, |w| unit(w, team).is_piloting());
    // Nur die Drohne sieht noch hin.
    let watcher = with_role(&world, 0, Role::ReconDrone)[0];
    let (units, to, attack) = (vec![watcher], metres(20, 20), false);
    world.step(&[by(0, Command::Move { units, to, attack })]);
    let mut seen = false;
    while unit(&world, team).is_piloting() {
        let drone = &world.projectiles()[0];
        assert!(world.view(PlayerId(0)).unwrap().sees(drone.pos));
        seen |= drone.pos.is_within(unit(&world, tank).pos, 12.into());
        world.step(&[]);
    }
    assert!(seen);
}

#[test]
fn drones_are_too_precious_for_infantry_unless_ordered() {
    let (mut world, team, squad) = standoff(Role::Infantry);
    hold_fire(&mut world, 0, false);
    wait(&mut world, 300);
    assert_eq!(ready(&world, team), 3);
    let (units, target) = (vec![team], squad);
    world.step(&[by(0, Command::Attack { units, target })]);
    run_until(&mut world, 200, |w| unit(w, team).is_piloting());
}
