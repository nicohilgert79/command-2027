// SPDX-License-Identifier: GPL-3.0-or-later
//! Drohnentrupps, Spähwagen, Artillerieradare und Störsender.

mod common;

use common::{by, field_in, field_with, knows, metres, run_until, with_role};
use rts_sim::rules::{Faction, Role};
use rts_sim::world::{Event, Order, Unit};
use rts_sim::{Command, EntityId, Vec2, World};

fn unit(world: &World, id: EntityId) -> &Unit {
    world.unit(id).unwrap()
}

fn wait(world: &mut World, ticks: u32) {
    for _ in 0..ticks {
        world.step(&[]);
    }
}

fn send(world: &mut World, player: u8, id: EntityId, to: Vec2) {
    let (units, attack) = (vec![id], false);
    world.step(&[by(player, Command::Move { units, to, attack })]);
}

fn arrive(world: &mut World, player: u8, id: EntityId, to: Vec2) {
    send(world, player, id, to);
    run_until(world, 4000, |w| {
        w.unit(id).is_none_or(|u| matches!(u.order, Order::Idle))
    });
}

fn sees(world: &World, player: u8, at: Vec2) -> bool {
    world.view(rts_sim::PlayerId(player)).unwrap().sees(at)
}

#[test]
fn a_drone_team_sees_far_only_while_it_stands() {
    let (mut world, ids) = field_with(&[(Role::DroneTeam, 120, 100)]);
    let far = metres(210, 100);
    assert!(sees(&world, 0, far), "die Drohne ist oben");
    send(&mut world, 0, ids[0], metres(124, 100));
    wait(&mut world, 3);
    assert!(!sees(&world, 0, far), "unterwegs ist sie eingepackt");
    run_until(&mut world, 200, |w| {
        matches!(unit(w, ids[0]).order, Order::Idle)
    });
    assert!(!sees(&world, 0, far), "der Start dauert einen Moment");
    run_until(&mut world, 90, |w| sees(w, 0, far));
}

#[test]
fn a_scout_vehicle_hides_while_it_stands() {
    let army = [(Role::ScoutVehicle, 120, 100), (Role::SupplyTruck, 60, 180)];
    let (mut world, ids) = field_with(&army);
    let scout = ids[0];
    let watcher = with_role(&world, 1, Role::SupplyTruck)[0];
    arrive(&mut world, 1, watcher, metres(170, 100));
    wait(&mut world, 90);
    assert!(sees(&world, 1, unit(&world, scout).pos));
    assert!(!knows(&world, 1, scout), "er steht getarnt");
    assert!(knows(&world, 0, watcher), "sieht selbst aber gut");
    send(&mut world, 0, scout, metres(124, 100));
    wait(&mut world, 10);
    assert!(knows(&world, 1, scout), "fährt er, fällt er auf");
    // Ganz nah hilft die Tarnung nicht.
    arrive(&mut world, 1, watcher, metres(138, 100));
    wait(&mut world, 90);
    assert!(knows(&world, 1, scout));
}

/// Haubitze des Gegners bei (290, 100), die auf ein Ziel des ersten Spielers bei (170, 100) schießt.
fn shelled(support: Role) -> (World, Vec<EntityId>, EntityId) {
    let army = [
        (support, 100, 100),
        (Role::MainBattleTank, 170, 100),
        (Role::Artillery, 30, 180),
    ];
    let (mut world, ids) = field_with(&army);
    let gun = with_role(&world, 1, Role::Artillery)[0];
    let tank = with_role(&world, 1, Role::MainBattleTank)[0];
    arrive(&mut world, 1, gun, metres(290, 100));
    assert!(!knows(&world, 0, gun));
    // Der Panzer sieht für die Haubitze, bleibt aber außer Reichweite.
    let (units, habit, on) = (vec![tank], rts_sim::world::Habit::HoldFire, true);
    world.step(&[by(1, Command::Habit { units, habit, on })]);
    arrive(&mut world, 1, tank, metres(244, 100));
    let fires = |e: &Event| matches!(e, Event::Fired { shooter, .. } if *shooter == gun);
    run_until(&mut world, 1500, |w| w.events().iter().any(fires));
    (world, ids, gun)
}

#[test]
fn radar_locates_guns_when_they_fire() {
    let (mut world, _, gun) = shelled(Role::CounterBatteryRadar);
    assert!(knows(&world, 0, gun));
    assert!(!sees(&world, 0, unit(&world, gun).pos));
    // Wer nach dem Schuss die Stellung wechselt, entkommt.
    let units = vec![gun];
    world.step(&[by(1, Command::Stop { units })]);
    send(&mut world, 1, gun, metres(290, 130));
    run_until(&mut world, 200, |w| !knows(w, 0, gun));

    let (world, _, gun) = shelled(Role::SupplyTruck);
    assert!(!knows(&world, 0, gun), "ohne Radar bleibt sie verborgen");
}

#[test]
fn own_howitzers_answer_what_the_radar_finds() {
    let (mut world, ids, gun) = shelled(Role::CounterBatteryRadar);
    let (own, health) = (ids[2], unit(&world, gun).hit_points);
    send(&mut world, 0, own, metres(160, 130));
    run_until(&mut world, 3000, |w| {
        w.unit(gun).is_none_or(|u| u.hit_points < health)
    });
}

#[test]
fn jammers_blind_drones_and_give_themselves_away() {
    let army = [
        (Role::ReconDrone, 100, 100),
        (Role::DroneTeam, 100, 120),
        (Role::Jammer, 40, 180),
    ];
    let (mut world, ids) = field_with(&army);
    let jammer = with_role(&world, 1, Role::Jammer)[0];
    let far = metres(170, 60);
    assert!(sees(&world, 0, far));
    send(&mut world, 1, jammer, metres(160, 130));
    run_until(&mut world, 2000, |w| {
        unit(w, jammer).pos.is_within(metres(160, 130), 12.into())
    });
    assert!(!unit(&world, ids[0]).jammed, "unterwegs sendet er nicht");
    run_until(&mut world, 200, |w| unit(w, ids[0]).jammed);
    assert!(unit(&world, ids[1]).jammed);
    assert!(!sees(&world, 0, far));
    assert!(!sees(&world, 0, unit(&world, jammer).pos));
    assert!(knows(&world, 0, jammer), "seine Signale sind zu orten");
    let own = with_role(&world, 1, Role::DroneTeam)[0];
    arrive(&mut world, 1, own, metres(170, 140));
    assert!(!unit(&world, own).jammed, "eigene Drohnen stört er nicht");
    send(&mut world, 1, jammer, metres(280, 200));
    run_until(&mut world, 60, |w| !unit(w, ids[0]).jammed);
    assert!(sees(&world, 0, unit(&world, jammer).pos));
}

#[test]
fn jammers_divert_drone_strikes() {
    let army = [
        (Role::ReconDrone, 100, 60),
        (Role::MainBattleTank, 60, 180),
        (Role::Jammer, 40, 180),
    ];
    let strike = |jams: bool| {
        let (mut world, _) = field_in(
            &army,
            |_| {},
            |s| {
                s.points = 1000;
                s.players = vec![Faction::Usa, Faction::Russia];
            },
        );
        let find = |id: &str| world.rules().upgrades.iter().position(|u| u.id == id);
        let upgrade = find("us_drones_1").unwrap();
        world.step(&[by(0, Command::Research { upgrade })]);
        let tank = with_role(&world, 1, Role::MainBattleTank)[0];
        let jammer = with_role(&world, 1, Role::Jammer)[0];
        arrive(&mut world, 1, tank, metres(170, 60));
        if jams {
            arrive(&mut world, 1, jammer, metres(200, 90));
            wait(&mut world, 60);
        }
        let weapon = world.player(rts_sim::PlayerId(0)).unwrap().strikes[0].weapon;
        let at = unit(&world, tank).pos;
        world.step(&[by(0, Command::Strike { weapon, at })]);
        let mut diverted = false;
        run_until(&mut world, 1500, |w| {
            let events = w.events().iter();
            diverted |= events
                .clone()
                .any(|e| matches!(e, Event::Jammed { owner, .. } if owner.0 == 0));
            events
                .clone()
                .any(|e| matches!(e, Event::Impact { weapon: w, .. } if *w == weapon))
        });
        let kind = &world.rules().units[unit(&world, tank).kind];
        (diverted, kind.hit_points - unit(&world, tank).hit_points)
    };
    let (diverted, damage) = strike(false);
    assert!(!diverted && damage > 0);
    assert_eq!(strike(true), (true, 0));
}
