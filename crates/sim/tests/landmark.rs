// SPDX-License-Identifier: GPL-3.0-or-later
//! Zivile Gebäude: besetzen, halten und verlieren, und was sie bringen.

mod common;

use common::*;
use rts_sim::map::Facing;
use rts_sim::rules::Role;
use rts_sim::world::{CLAIM_TICKS, Landmark, Refusal};
use rts_sim::{
    Command, Computer, Difficulty, EntityId, Event, Focus, PlayerId, TICKS_PER_SECOND, World,
};

/// Feld mit einem zivilen Gebäude um 162, 82 Meter
fn field_with_landmark(symbol: char, army: &[(Role, i32, i32)]) -> (World, Vec<EntityId>) {
    field_of(army, |rows| {
        rows[20].replace_range(40..41, &symbol.to_string());
    })
}

fn landmark(world: &World) -> &Landmark {
    &world.landmarks()[0]
}

fn walk(world: &mut World, player: u8, units: Vec<EntityId>) {
    let from = world.unit(units[0]).unwrap().pos;
    let to = landmark(world).approach(from);
    let attack = false;
    world.step(&[by(player, Command::Move { units, to, attack })]);
}

fn occupy(world: &mut World, player: u8, unit: EntityId) {
    walk(world, player, vec![unit]);
    let holder = Some(PlayerId(player));
    run_until(world, 6000, |w| landmark(w).holder == holder);
}

#[test]
fn a_squad_occupies_and_the_building_stays() {
    let (mut world, ids) = field_with_landmark('K', &[(Role::Infantry, 120, 82)]);
    walk(&mut world, 0, ids.clone());
    run_until(&mut world, 3000, |w| landmark(w).claim.is_some());
    let ticks = run_until(&mut world, 3000, |w| landmark(w).holder.is_some());
    assert!(ticks.abs_diff(CLAIM_TICKS) <= 2, "{ticks} Ticks");
    let event = Event::Occupied {
        landmark: landmark(&world).id,
        player: PlayerId(0),
        previous: None,
    };
    assert!(world.events().contains(&event));

    let away = Command::Move {
        units: ids,
        to: metres(60, 82),
        attack: false,
    };
    world.step(&[by(0, away)]);
    for _ in 0..900 {
        world.step(&[]);
    }
    assert_eq!(landmark(&world).holder, Some(PlayerId(0)));
    let view = world.view(PlayerId(0)).unwrap();
    assert!(view.sees_part_of(landmark(&world).area));
}

#[test]
fn leaving_early_starts_again() {
    let (mut world, ids) = field_with_landmark('K', &[(Role::Infantry, 120, 82)]);
    walk(&mut world, 0, ids.clone());
    run_until(&mut world, 3000, |w| {
        landmark(w).claim.is_some_and(|c| c.ticks > CLAIM_TICKS / 2)
    });
    let away = Command::Move {
        units: ids,
        to: metres(110, 82),
        attack: false,
    };
    world.step(&[by(0, away)]);
    run_until(&mut world, 900, |w| landmark(w).claim.is_none());
    assert_eq!(landmark(&world).holder, None);
}

#[test]
fn vehicles_cannot_occupy_but_hold_squads_off() {
    let army = [(Role::Infantry, 100, 82), (Role::MainBattleTank, 120, 82)];
    let (mut world, ids) = field_with_landmark('K', &army);
    walk(&mut world, 0, vec![ids[1]]);
    for _ in 0..900 {
        world.step(&[]);
    }
    assert_eq!(landmark(&world).claim, None);

    // Ein Trupp des Gegners kommt dazu, der Panzer steht ihm im Weg. Niemand schießt.
    let silence = Command::Habit {
        units: ids.clone(),
        habit: rts_sim::world::Habit::HoldFire,
        on: true,
    };
    let foe = with_role(&world, 1, Role::Infantry)[0];
    let foes = Command::Habit {
        units: vec![foe],
        habit: rts_sim::world::Habit::HoldFire,
        on: true,
    };
    world.step(&[by(0, silence), by(1, foes)]);
    walk(&mut world, 1, vec![foe]);
    run_until(&mut world, 6000, |w| {
        landmark(w).claim.is_some_and(|c| c.is_contested)
    });
    for _ in 0..CLAIM_TICKS * 2 {
        world.step(&[]);
    }
    assert_eq!(landmark(&world).holder, None);
    let away = Command::Move {
        units: vec![ids[1]],
        to: metres(60, 82),
        attack: false,
    };
    world.step(&[by(0, away)]);
    run_until(&mut world, 1200, |w| {
        landmark(w).holder == Some(PlayerId(1))
    });
}

#[test]
fn the_loser_learns_of_it() {
    let (mut world, ids) = field_with_landmark('F', &[(Role::Infantry, 120, 82)]);
    occupy(&mut world, 0, ids[0]);
    let away = Command::Move {
        units: ids,
        to: metres(20, 40),
        attack: false,
    };
    world.step(&[by(0, away)]);
    let far = metres(150, 180);
    let sees = |w: &World, player: u8| w.view(PlayerId(player)).unwrap().sees(far);
    run_until(&mut world, 60, |w| sees(w, 0));
    // Der Gegner weiß nicht, wem der Turm gehört, solange er ihn nicht sieht.
    let known = |w: &World, player: u8| w.view(PlayerId(player)).unwrap().landmarks()[0].holder;
    assert_eq!(known(&world, 1), None);
    for _ in 0..900 {
        world.step(&[]);
    }

    let foe = with_role(&world, 1, Role::Infantry)[0];
    occupy(&mut world, 1, foe);
    world.step(&[]);
    assert_eq!(known(&world, 0), Some(PlayerId(1)));
    assert!(!sees(&world, 0));
}

#[test]
fn the_hospital_helps_only_its_holder() {
    let army = [(Role::Infantry, 120, 82), (Role::Infantry, 130, 100)];
    let (mut world, ids) = field_with_landmark('K', &army);
    let hurt = ids[1];
    let full = world.unit(hurt).unwrap().hit_points;
    // Ein Schlag trifft ihn, es gibt keinen einfacheren Weg, ihn zu verletzen.
    let foe = with_role(&world, 1, Role::Infantry)[0];
    find_and_attack(&mut world, 1, vec![foe], hurt);
    run_until(&mut world, 6000, |w| {
        w.unit(hurt).is_some_and(|u| u.hit_points < full * 7 / 10)
    });
    let back = Command::Move {
        units: vec![foe],
        to: metres(290, 215),
        attack: false,
    };
    world.step(&[by(1, back)]);
    for _ in 0..1200 {
        world.step(&[]);
    }
    let before = world.unit(hurt).unwrap().hit_points;
    for _ in 0..300 {
        world.step(&[]);
    }
    assert_eq!(world.unit(hurt).unwrap().hit_points, before);
    occupy(&mut world, 0, ids[0]);
    run_until(&mut world, 1800, |w| {
        w.unit(hurt).unwrap().hit_points == full
    });
}

#[test]
fn deliveries_come_on_schedule() {
    for (symbol, supplies, seconds) in [('E', 100, 20), ('B', 900, 120)] {
        let (mut world, ids) = field_with_landmark(symbol, &[(Role::Infantry, 120, 82)]);
        let interval = seconds * TICKS_PER_SECOND;
        let stock = |w: &World| w.player(PlayerId(0)).unwrap().supplies;
        let before = stock(&world);
        for _ in 0..interval {
            world.step(&[]);
        }
        assert_eq!(stock(&world), before, "{symbol} gehört noch niemandem");
        occupy(&mut world, 0, ids[0]);
        let before = stock(&world);
        for _ in 0..interval * 3 {
            world.step(&[]);
        }
        assert_eq!(stock(&world), before + 3 * supplies, "{symbol}");
    }
}

#[test]
fn nobody_builds_in_front_of_it() {
    let (world, _) = field_with_landmark('E', &[(Role::Engineer, 120, 82)]);
    let kind = structure_kind(&world, "power_plant");
    let try_at = |x: i32| world.placement(PlayerId(0), kind, metres(x, 82), Facing::South);
    assert_eq!(try_at(162 - 32), Err(Refusal::NearLandmark));
    assert!(try_at(162 - 60).is_ok());
}

/// Der Computergegner holt sich welche, auf „Leicht“ nur eines, sonst mehrere.
#[test]
fn the_computer_occupies_them() {
    for (difficulty, wanted) in [
        (Difficulty::Easy, 1),
        (Difficulty::Medium, 2),
        (Difficulty::Hard, 2),
    ] {
        let mut world = world_with(|_| {});
        let mut computers = [0, 1].map(|p| Computer::new(PlayerId(p), difficulty, Focus::Infantry));
        let count_held = |w: &World| w.landmarks().iter().filter(|l| l.holder.is_some()).count();
        for _ in 0..12 * 60 * TICKS_PER_SECOND {
            let commands: Vec<_> = computers
                .iter_mut()
                .flat_map(|c| c.commands(&world))
                .collect();
            world.step(&commands);
            if count_held(&world) >= wanted {
                break;
            }
        }
        let held = count_held(&world);
        assert!(held >= wanted, "{difficulty:?}: {held}");
    }
}
