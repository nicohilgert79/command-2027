// SPDX-License-Identifier: GPL-3.0-or-later
//! Nebelwände und Attrappen.

mod common;

use common::{
    by, field_in, field_of, field_with, knows, metres, place, run_until, structure_kind, with_role,
};
use rts_sim::rules::Role;
use rts_sim::world::{CLOUD_TICKS, Order, SMOKE_RELOAD, Unit};
use rts_sim::{Command, EntityId, Event, PlayerId, World};

const ME: PlayerId = PlayerId(0);
const FOE: PlayerId = PlayerId(1);

fn unit(world: &World, id: EntityId) -> &Unit {
    world.unit(id).unwrap()
}

fn smoke(world: &mut World, player: u8, units: Vec<EntityId>) {
    world.step(&[by(player, Command::Smoke { units })]);
}

fn go(world: &mut World, player: u8, id: EntityId, x: i32, y: i32) {
    let (units, to, attack) = (vec![id], metres(x, y), false);
    world.step(&[by(player, Command::Move { units, to, attack })]);
    run_until(world, 3000, |w| {
        w.unit(id).is_none_or(|u| matches!(u.order, Order::Idle))
    });
}

#[test]
fn launchers_need_time_to_reload() {
    let (mut world, ids) = field_with(&[
        (Role::MainBattleTank, 100, 100),
        (Role::SupplyTruck, 60, 60),
    ]);
    smoke(&mut world, 0, ids.clone());
    assert_eq!(world.clouds().len(), 1, "Lastwagen haben keine Werfer");
    assert!(world.events().contains(&Event::Smoked { unit: ids[0] }));
    assert!(unit(&world, ids[0]).smoked);
    smoke(&mut world, 0, ids.clone());
    assert_eq!(world.clouds().len(), 1);
    run_until(&mut world, CLOUD_TICKS + 5, |w| w.clouds().is_empty());
    assert!(!unit(&world, ids[0]).smoked);
    run_until(&mut world, SMOKE_RELOAD, |w| {
        unit(w, ids[0]).smoke_reload == 0
    });
    smoke(&mut world, 0, ids);
    assert_eq!(world.clouds().len(), 1);
}

#[test]
fn smoke_hides_from_afar_and_blinds() {
    let (mut world, ids) = field_with(&[(Role::MainBattleTank, 100, 100)]);
    let foe = with_role(&world, 1, Role::MainBattleTank)[0];
    let hold = |player, id| {
        let (units, on) = (vec![id], true);
        let habit = rts_sim::world::Habit::HoldFire;
        by(player, Command::Habit { units, habit, on })
    };
    world.step(&[hold(0, ids[0]), hold(1, foe)]);
    go(&mut world, 1, foe, 160, 100);
    assert!(knows(&world, 1, ids[0]) && knows(&world, 0, foe));
    smoke(&mut world, 0, vec![ids[0]]);
    world.step(&[]);
    assert!(!knows(&world, 1, ids[0]), "im Nebel nicht zu sehen");
    assert!(!knows(&world, 0, foe), "und selbst blind");
}

/// Der erste Spieler stellt bei (140, 100) eine Attrappe auf.
fn with_decoy() -> (World, EntityId, EntityId) {
    let (mut world, ids) = field_of(
        &[(Role::Engineer, 120, 100), (Role::MainBattleTank, 40, 60)],
        |_| {},
    );
    let at = metres(86, 130);
    common::build(&mut world, "barracks", at);
    place(&mut world, "decoy_tank", metres(142, 102));
    run_until(&mut world, 3000, |w| w.units().iter().any(|u| !u.is_real()));
    let decoy = world.units().iter().find(|u| !u.is_real()).unwrap().id;
    go(&mut world, 0, ids[0], 60, 80);
    (world, decoy, ids[1])
}

#[test]
fn missiles_mostly_miss_a_target_in_smoke() {
    let shots = 12;
    let mut lost = 0;
    for seed in 0..shots {
        let army = [
            (Role::AntiTankTeam, 100, 100),
            (Role::MainBattleTank, 30, 60),
        ];
        let (mut world, ids) = field_in(&army, |_| {}, |s| s.seed = seed);
        let foe = with_role(&world, 1, Role::MainBattleTank)[0];
        let (units, to, attack) = (vec![foe], metres(160, 100), false);
        world.step(&[by(1, Command::Move { units, to, attack })]);
        run_until(&mut world, 6000, |w| knows(w, 0, foe));
        let (units, target) = (vec![ids[0]], foe);
        world.step(&[by(0, Command::Attack { units, target })]);
        let flying = |w: &World| w.projectiles().iter().any(|p| p.target() == Some(foe));
        run_until(&mut world, 3000, flying);
        smoke(&mut world, 1, vec![foe]);
        world.step(&[]);
        lost += u64::from(!flying(&world));
    }
    assert!((shots / 2..shots).contains(&lost), "{lost} von {shots}");
}

#[test]
fn a_decoy_looks_real_until_someone_is_close() {
    let (mut world, decoy, tank) = with_decoy();
    let kind = structure_kind(&world, "decoy_tank");
    assert!(world.structures().iter().all(|s| s.kind != kind));
    assert_eq!(unit(&world, decoy).kind, unit(&world, tank).kind);
    assert!(world.is_known_decoy(ME, unit(&world, decoy)));
    let foe = with_role(&world, 1, Role::MainBattleTank)[0];
    let (units, habit, on) = (vec![foe], rts_sim::world::Habit::HoldFire, true);
    world.step(&[by(1, Command::Habit { units, habit, on })]);
    go(&mut world, 1, foe, 204, 102);
    assert!(knows(&world, 1, decoy));
    assert!(!world.is_known_decoy(FOE, unit(&world, decoy)));
    go(&mut world, 1, foe, 160, 102);
    assert!(world.is_known_decoy(FOE, unit(&world, decoy)));
}

#[test]
fn building_over_a_decoy_clears_it_away() {
    let (mut world, decoy, tank) = with_decoy();
    let site = place(&mut world, "bunker", metres(142, 102));
    world.step(&[]);
    assert!(world.unit(decoy).is_none() && world.unit(tank).is_some());
    run_until(&mut world, 3000, |w| common::is_complete(w, site));
}

#[test]
fn a_decoy_draws_fire_and_falls_to_the_first_hit() {
    let (mut world, decoy, _) = with_decoy();
    let foe = with_role(&world, 1, Role::MainBattleTank)[0];
    let lost = world.player(ME).unwrap().record.units_lost;
    let (units, to, attack) = (vec![foe], metres(170, 102), true);
    world.step(&[by(1, Command::Move { units, to, attack })]);
    run_until(&mut world, 3000, |w| w.unit(decoy).is_none());
    let burst =
        |e: &Event| matches!(e, Event::Destroyed { id, is_decoy: true, .. } if *id == decoy);
    assert!(world.events().iter().any(burst));
    assert_eq!(
        world.player(ME).unwrap().record.units_lost,
        lost,
        "zählt nicht als Verlust"
    );
}

#[test]
fn a_decoy_takes_no_orders_and_does_not_keep_a_player_alive() {
    let (mut world, decoy, tank) = with_decoy();
    let pos = unit(&world, decoy).pos;
    go(&mut world, 0, decoy, 40, 40);
    for _ in 0..60 {
        world.step(&[]);
    }
    assert_eq!(unit(&world, decoy).pos, pos);
    assert!(unit(&world, decoy).gun.target.is_none());
    // Eigene Fahrzeuge fahren außen herum.
    go(&mut world, 0, tank, 200, 102);
    assert_eq!(unit(&world, decoy).pos, pos);
}
