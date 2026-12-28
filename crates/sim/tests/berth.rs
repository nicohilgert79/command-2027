// SPDX-License-Identifier: GPL-3.0-or-later
//! Trupps in Bunkern und Schützenpanzern.

mod common;

use common::{build, by, field_of, metres, run_until, structure_kind, units_of, with_role};
use rts_sim::rules::Role;
use rts_sim::world::Order;
use rts_sim::{Command, EntityId, Fx, PlayerId, World};

fn board(world: &mut World, player: u8, units: Vec<EntityId>, carrier: EntityId) {
    world.step(&[by(player, Command::Board { units, carrier })]);
}

fn is_aboard(world: &World, unit: EntityId, carrier: EntityId) -> bool {
    let berth = world.unit(unit).unwrap().aboard;
    berth.is_some_and(|b| b.carrier == carrier)
}

/// Schützenpanzer mit zwei Trupps daneben, der Gegner steht weit weg.
fn convoy() -> (World, EntityId, Vec<EntityId>) {
    let army = [
        (Role::InfantryFightingVehicle, 100, 100),
        (Role::Infantry, 112, 100),
        (Role::Infantry, 124, 100),
    ];
    let (mut world, ids) = field_of(&army, |_| {});
    board(&mut world, 0, ids[1..].to_vec(), ids[0]);
    (world, ids[0], ids[1..].to_vec())
}

#[test]
fn a_fighting_vehicle_carries_one_squad() {
    let (mut world, vehicle, squads) = convoy();
    run_until(&mut world, 900, |w| is_aboard(w, squads[0], vehicle));
    assert!(
        !is_aboard(&world, squads[1], vehicle),
        "nur einer passt hinein"
    );
    let (units, to, attack) = (vec![vehicle], metres(180, 100), false);
    world.step(&[by(0, Command::Move { units, to, attack })]);
    run_until(&mut world, 3000, |w| {
        matches!(w.unit(vehicle).unwrap().order, Order::Idle)
    });
    let at = world.unit(vehicle).unwrap().pos;
    assert_eq!(world.unit(squads[0]).unwrap().pos, at);

    world.step(&[by(0, Command::Unload { carrier: vehicle })]);
    let squad = world.unit(squads[0]).unwrap();
    assert!(squad.is_outside() && squad.pos.is_within(at, Fx::from_num(12)));
    assert_eq!(squad.hit_points, world.rules().units[squad.kind].hit_points);
}

#[test]
fn passengers_take_no_orders_and_cannot_be_seen() {
    let (mut world, vehicle, squads) = convoy();
    run_until(&mut world, 900, |w| is_aboard(w, squads[0], vehicle));
    let (units, to, attack) = (vec![squads[0]], metres(40, 40), false);
    world.step(&[by(0, Command::Move { units, to, attack })]);
    assert!(is_aboard(&world, squads[0], vehicle));
    assert_eq!(world.crew_of(vehicle).count(), 1);
    // Fremde dürfen weder ein- noch aussteigen lassen.
    world.step(&[by(1, Command::Unload { carrier: vehicle })]);
    assert!(is_aboard(&world, squads[0], vehicle));
    let foes = units_of(&world, 1);
    board(&mut world, 1, foes.clone(), vehicle);
    assert!(foes.iter().all(|id| world.unit(*id).unwrap().is_outside()));
}

#[test]
fn survivors_climb_out_of_a_wreck() {
    let army = [
        (Role::InfantryFightingVehicle, 100, 100),
        (Role::Infantry, 112, 100),
    ];
    let (mut world, ids) = field_of(&army, |_| {});
    board(&mut world, 0, vec![ids[1]], ids[0]);
    run_until(&mut world, 900, |w| is_aboard(w, ids[1], ids[0]));
    let foes = units_of(&world, 1);
    common::find_and_attack(&mut world, 1, foes, ids[0]);
    run_until(&mut world, 9000, |w| w.unit(ids[0]).is_none());
    let squad = world.unit(ids[1]).unwrap();
    let full = world.rules().units[squad.kind].hit_points;
    assert!(squad.is_outside() && squad.hit_points <= full / 2);
}

/// Bunker bei (150, 100) mit einem Trupp darin
fn bunker() -> (World, EntityId, EntityId) {
    let army = [(Role::Engineer, 100, 100), (Role::Infantry, 130, 130)];
    let (mut world, ids) = field_of(&army, |_| {});
    build(&mut world, "barracks", metres(86, 130));
    let bunker = build(&mut world, "bunker", metres(150, 100));
    board(&mut world, 0, vec![ids[1]], bunker);
    run_until(&mut world, 3000, |w| is_aboard(w, ids[1], bunker));
    (world, bunker, ids[1])
}

#[test]
fn attackers_meet_fire_from_the_bunker_and_shoot_back_at_it() {
    let (mut world, bunker, squad) = bunker();
    let foes = with_role(&world, 1, Role::Infantry);
    let (units, to, attack) = (foes.clone(), metres(190, 100), true);
    world.step(&[by(1, Command::Move { units, to, attack })]);
    run_until(&mut world, 6000, |w| {
        w.unit(squad).unwrap().gun.target == Some(foes[0])
    });
    let full = world.structure(bunker).unwrap().hit_points;
    run_until(&mut world, 900, |w| {
        w.unit(foes[0]).is_none_or(|u| u.gun.target == Some(bunker))
    });
    run_until(&mut world, 3000, |w| w.unit(foes[0]).is_none());
    // Der Bunker hält das aus, und dem Trupp darin ist nichts geschehen.
    assert!(world.structure(bunker).unwrap().hit_points > full * 2 / 3);
    let unit = world.unit(squad).unwrap();
    assert_eq!(unit.hit_points, world.rules().units[unit.kind].hit_points);
}

#[test]
fn a_squad_fires_from_its_bunker_and_leaves_when_told() {
    let (mut world, bunker, squad) = bunker();
    assert_eq!(world.seats_of(bunker), 1);
    let berth = world.unit(squad).unwrap().aboard.unwrap();
    assert!(berth.fights);
    let kind = structure_kind(&world, "bunker");
    assert!(world.rules().structures[kind].garrison == 1);
    world.step(&[by(0, Command::Unload { carrier: bunker })]);
    let unit = world.unit(squad).unwrap();
    assert!(unit.is_outside());
    run_until(&mut world, 900, |w| {
        matches!(w.unit(squad).unwrap().order, Order::Idle)
    });
    let area = world.structure(bunker).unwrap().area;
    assert!(!area.contains(world.unit(squad).unwrap().pos));
    assert_eq!(with_role(&world, 0, Role::Infantry), vec![squad]);
    assert_eq!(world.unit(squad).unwrap().owner, PlayerId(0));
}
