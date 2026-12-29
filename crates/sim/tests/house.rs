// SPDX-License-Identifier: GPL-3.0-or-later
//! Häuser: Hindernis für Fahrzeuge, Deckung für Trupps.

mod common;

use common::{by, field_of, metres, run_until, units_of, with_role};
use rts_sim::map::{Costs, Gait, Terrain};
use rts_sim::rules::Role;
use rts_sim::world::{Habit, House, Order};
use rts_sim::{Command, EntityId, Fx, PlayerId, World};

/// Feld mit einem Grundstück bei (40, 25), also 160 bis 172 mal 100 bis 112 Meter. `symbol` sagt, was
/// darauf steht.
fn village(symbol: &str, army: &[(Role, i32, i32)]) -> (World, Vec<EntityId>) {
    field_of(army, |rows| {
        for row in &mut rows[25..28] {
            row.replace_range(40..43, &symbol.repeat(3));
        }
    })
}

/// Eine geschlossene Zeile solcher Häuser quer über das Feld, so dass es keinen Weg herum gibt.
fn terrace(symbol: &str, army: &[(Role, i32, i32)]) -> (World, Vec<EntityId>) {
    field_of(army, |rows| {
        for row in &mut rows[24..27] {
            row.replace_range(1..79, &symbol.repeat(78));
        }
    })
}

fn go(world: &mut World, player: u8, units: &[EntityId], x: i32, y: i32) {
    let (units, to, attack) = (units.to_vec(), metres(x, y), false);
    world.step(&[by(player, Command::Move { units, to, attack })]);
}

fn rest(world: &mut World, unit: EntityId) {
    run_until(world, 4000, |w| {
        matches!(w.unit(unit).unwrap().order, Order::Idle)
    });
}

fn house(world: &World) -> &House {
    &world.houses()[0]
}

fn garrison(world: &mut World, player: u8, units: &[EntityId]) {
    let (units, carrier) = (units.to_vec(), house(world).id);
    world.step(&[by(player, Command::Board { units, carrier })]);
}

/// Haus mit einem Trupp darin
fn manned(symbol: &str, army: &[(Role, i32, i32)]) -> (World, Vec<EntityId>) {
    let (mut world, ids) = village(symbol, army);
    garrison(&mut world, 0, &ids[..1]);
    run_until(&mut world, 1500, |w| house(w).holder == Some(PlayerId(0)));
    (world, ids)
}

#[test]
fn vehicles_drive_around_houses_and_squads_walk_between_them() {
    let (world, _) = village("H", &[]);
    let (from, to) = (metres(166, 86), metres(166, 126));
    let way = |gait| {
        let costs = Costs::from_paces([100; Terrain::COUNT], gait);
        world.map().find_path(from, to, &costs).len()
    };
    assert!(way(Gait::Driving) > 1 && way(Gait::Crushing) > 1);
    assert_eq!(way(Gait::Walking), 1);
}

#[test]
fn tanks_break_through_a_row_of_small_houses_but_wheels_do_not() {
    let army = [
        (Role::MainBattleTank, 150, 80),
        (Role::SupplyTruck, 180, 80),
    ];
    let (mut world, ids) = terrace("h", &army);
    let standing = |w: &World| w.houses().iter().filter(|h| h.is_standing()).count();
    let before = standing(&world);
    go(&mut world, 0, &ids[1..], 180, 140);
    rest(&mut world, ids[1]);
    assert!(
        world.unit(ids[1]).unwrap().pos.y < 96,
        "der Lastwagen kommt nicht durch"
    );
    assert_eq!(standing(&world), before);
    go(&mut world, 0, &ids[..1], 150, 140);
    rest(&mut world, ids[0]);
    assert!(world.unit(ids[0]).unwrap().pos.y > 130);
    let broken = before - standing(&world);
    assert!((1..=2).contains(&broken), "{broken} Häuser");
    // Durch die Lücke passen jetzt auch Räder.
    go(&mut world, 0, &ids[1..], 180, 140);
    rest(&mut world, ids[1]);
    assert!(world.unit(ids[1]).unwrap().pos.y > 130);
}

#[test]
fn nothing_drives_through_a_block_of_flats() {
    let (mut world, ids) = terrace("H", &[(Role::MainBattleTank, 150, 80)]);
    go(&mut world, 0, &ids, 150, 140);
    rest(&mut world, ids[0]);
    assert!(world.unit(ids[0]).unwrap().pos.y < 96);
    assert!(world.houses().iter().all(House::is_standing));
}

#[test]
fn a_tank_would_rather_drive_around_a_single_house() {
    let (mut world, ids) = village("h", &[(Role::MainBattleTank, 166, 80)]);
    go(&mut world, 0, &ids, 166, 140);
    rest(&mut world, ids[0]);
    assert!(world.unit(ids[0]).unwrap().pos.y > 130 && house(&world).is_standing());
}

#[test]
fn a_squad_fires_from_a_house_and_leaves_on_the_near_side() {
    let army = [(Role::Infantry, 140, 106), (Role::Infantry, 140, 120)];
    let (mut world, ids) = manned("h", &army);
    // Ein kleines Haus fasst nur einen Trupp.
    garrison(&mut world, 0, &ids[1..]);
    for _ in 0..600 {
        world.step(&[]);
    }
    assert!(world.unit(ids[1]).unwrap().is_outside());
    let foes = with_role(&world, 1, Role::Infantry);
    go(&mut world, 1, &foes, 200, 106);
    run_until(&mut world, 6000, |w| {
        w.unit(ids[0]).unwrap().gun.target == Some(foes[0])
    });
    // Ein besetztes Haus gilt als Ziel.
    run_until(&mut world, 3000, |w| {
        let id = house(w).id;
        w.unit(foes[0]).is_none_or(|u| u.gun.target == Some(id))
    });
    let carrier = house(&world).id;
    world.step(&[by(0, Command::Unload { carrier })]);
    let squad = world.unit(ids[0]).unwrap();
    assert!(squad.is_outside() && house(&world).area.is_within(squad.pos, Fx::from_num(3)));
    world.step(&[]);
    assert_eq!(house(&world).holder, None);
}

#[test]
fn one_squad_leaves_while_the_others_stay() {
    let army = [(Role::Infantry, 140, 100), (Role::Infantry, 140, 112)];
    let (mut world, ids) = village("H", &army);
    garrison(&mut world, 0, &ids);
    run_until(&mut world, 1500, |w| w.crew_of(house(w).id).count() == 2);
    // Der Gegner hat hier nichts zu befehlen.
    world.step(&[by(1, Command::Alight { squad: ids[0] })]);
    assert_eq!(world.crew_of(house(&world).id).count(), 2);
    world.step(&[by(0, Command::Alight { squad: ids[0] })]);
    assert!(world.unit(ids[0]).unwrap().is_outside());
    assert!(!world.unit(ids[1]).unwrap().is_outside());
    world.step(&[]);
    assert_eq!(house(&world).holder, Some(PlayerId(0)));
    // Wer draußen ist, kann nicht noch einmal aussteigen.
    let before = world.unit(ids[0]).unwrap().pos;
    world.step(&[by(0, Command::Alight { squad: ids[0] })]);
    let gap = world.unit(ids[0]).unwrap().pos - before;
    assert!(gap.length() < Fx::from_num(1));
}

#[test]
fn nobody_enters_a_house_held_by_the_enemy() {
    let (mut world, _) = manned("H", &[(Role::Infantry, 150, 106)]);
    let foes = with_role(&world, 1, Role::Infantry);
    let armed: Vec<EntityId> = units_of(&world, 0);
    let (habit, on) = (Habit::HoldFire, true);
    world.step(&[by(
        0,
        Command::Habit {
            units: armed,
            habit,
            on,
        },
    )]);
    garrison(&mut world, 1, &foes);
    for _ in 0..3000 {
        world.step(&[]);
    }
    assert_eq!(world.crew_of(house(&world).id).count(), 1);
    assert!(
        foes.iter()
            .all(|f| world.unit(*f).is_none_or(|u| u.is_outside()))
    );
}

#[test]
fn an_empty_house_falls_to_shells_on_its_doorstep() {
    let (mut world, ids) = village("h", &[(Role::MainBattleTank, 166, 60)]);
    let (units, at) = (ids.clone(), house(&world).area.centre());
    world.step(&[by(0, Command::Bombard { units, at })]);
    let ticks = run_until(&mut world, 3000, |w| !house(w).is_standing());
    assert!(ticks > 300, "ein Schuss reicht nicht: {ticks}");
    assert!(world.map().is_open(house(&world).area.centre()));
}

#[test]
fn a_squad_crawls_out_of_the_rubble() {
    let army = [(Role::Infantry, 150, 106), (Role::MainBattleTank, 60, 60)];
    let (mut world, ids) = manned("h", &army);
    let tanks = with_role(&world, 1, Role::MainBattleTank);
    let (units, target) = (tanks.clone(), house(&world).id);
    go(&mut world, 1, &tanks, 230, 106);
    run_until(&mut world, 6000, |w| {
        w.view(PlayerId(1)).unwrap().houses()[0].holder.is_some()
    });
    world.step(&[by(1, Command::Attack { units, target })]);
    run_until(&mut world, 9000, |w| !house(w).is_standing());
    let squad = world.unit(ids[0]).unwrap();
    let full = world.rules().units[squad.kind].hit_points;
    assert!(squad.is_outside() && squad.hit_points <= full / 2);
    assert_eq!(house(&world).holder, None);
}

#[test]
fn players_remember_houses_as_they_last_saw_them() {
    let (mut world, _) = manned("h", &[(Role::Infantry, 150, 106)]);
    let known = |w: &World, player: u8| w.view(PlayerId(player)).unwrap().houses()[0].holder;
    assert_eq!(known(&world, 0), Some(PlayerId(0)));
    assert_eq!(known(&world, 1), None, "der Gegner war noch nicht hier");
    let foes = with_role(&world, 1, Role::Infantry);
    go(&mut world, 1, &foes, 200, 106);
    run_until(&mut world, 6000, |w| known(w, 1).is_some());
}
