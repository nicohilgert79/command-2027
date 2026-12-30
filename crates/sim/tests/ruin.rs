// SPDX-License-Identifier: GPL-3.0-or-later
//! Zivile Gebäude im Gefecht: angreifen, zerstören, ausbessern und wieder aufbauen.

mod common;

use common::*;
use rts_sim::rules::Role;
use rts_sim::world::{Habit, Landmark};
use rts_sim::{
    Command, Computer, Difficulty, EntityId, Event, Focus, PlayerId, TICKS_PER_SECOND, World,
};

const ME: PlayerId = PlayerId(0);
const FOE: PlayerId = PlayerId(1);

/// Ein ziviles Gebäude um 162, 82 Meter, das der Gegner hält. Danach ist er wieder daheim.
fn held_by_foe(symbol: char, army: &[(Role, i32, i32)]) -> (World, Vec<EntityId>) {
    let (mut world, ids) = field_of(army, |rows| {
        rows[20].replace_range(40..41, &symbol.to_string());
    });
    let squad = with_role(&world, 1, Role::Infantry)[0];
    let home = world.unit(squad).unwrap().pos;
    let silence = |player: u8, units: Vec<EntityId>, on: bool| {
        let habit = Habit::HoldFire;
        by(player, Command::Habit { units, habit, on })
    };
    world.step(&[silence(0, ids.clone(), true), silence(1, vec![squad], true)]);
    let to = landmark(&world).approach(home);
    send(&mut world, 1, squad, to);
    run_until(&mut world, 6000, |w| landmark(w).holder == Some(FOE));
    send(&mut world, 1, squad, home);
    run_until(&mut world, 6000, |w| {
        w.unit(squad).unwrap().pos.is_within(home, 9.into())
    });
    world.step(&[silence(0, ids.clone(), false)]);
    (world, ids)
}

fn send(world: &mut World, player: u8, unit: EntityId, to: rts_sim::Vec2) {
    let (units, attack) = (vec![unit], false);
    world.step(&[by(player, Command::Move { units, to, attack })]);
}

fn landmark(world: &World) -> &Landmark {
    &world.landmarks()[0]
}

fn full(world: &World) -> i32 {
    world.rules().landmarks[landmark(world).kind].hit_points
}

fn attack(world: &mut World, units: &[EntityId]) {
    let (units, target) = (units.to_vec(), landmark(world).id);
    world.step(&[by(0, Command::Attack { units, target })]);
}

fn work(world: &mut World, engineer: EntityId) {
    let (units, structure) = (vec![engineer], landmark(world).id);
    world.step(&[by(0, Command::Work { units, structure })]);
}

/// Steht nahe genug an der Raffinerie, aber nicht im Weg
const TANKS: [(Role, i32, i32); 3] = [
    (Role::MainBattleTank, 110, 74),
    (Role::MainBattleTank, 110, 90),
    (Role::Engineer, 60, 82),
];

#[test]
fn only_an_order_brings_a_held_building_down() {
    let mut army = TANKS.to_vec();
    army.push((Role::Infantry, 40, 120));
    let (mut world, ids) = held_by_foe('F', &army);
    for _ in 0..10 * TICKS_PER_SECOND {
        world.step(&[]);
    }
    let whole = full(&world);
    assert_eq!(
        landmark(&world).hit_points,
        whole,
        "niemand schießt von selbst"
    );

    attack(&mut world, &ids[..2]);
    let mut razed = false;
    run_until(&mut world, 90 * TICKS_PER_SECOND, |w| {
        let events = w.events().iter();
        razed |= events.into_iter().any(|e| {
            matches!(
                e,
                Event::Razed {
                    player: ME,
                    previous: Some(FOE),
                    ..
                }
            )
        });
        landmark(w).ruin.is_some()
    });
    assert!(razed, "das Ende wird gemeldet");
    assert_eq!(landmark(&world).holder, None);
    world.step(&[]);
    world.step(&[]);
    let units = ids[..2].iter().map(|id| world.unit(*id).unwrap());
    assert!(
        units.into_iter().all(|u| u.gun.target.is_none()),
        "danach ist Ruhe"
    );
    let view = world.view(FOE).unwrap();
    assert!(
        !view.sees_part_of(landmark(&world).area),
        "eine Ruine sieht nichts"
    );
    assert!(
        view.landmarks()[0].ruin.is_some(),
        "der Besitzer erfährt davon"
    );
}

#[test]
fn nobody_can_order_an_attack_on_what_belongs_to_no_foe() {
    let (mut world, ids) = field_of(&TANKS, |rows| rows[20].replace_range(40..41, "F"));
    attack(&mut world, &ids[..2]);
    assert!(world.unit(ids[0]).unwrap().gun.target.is_none());
    // Den Ort beschießen kann man trotzdem, damit es der Gegner nicht bekommt.
    let (units, at) = (ids[..2].to_vec(), landmark(&world).area.centre());
    world.step(&[by(0, Command::Bombard { units, at })]);
    let whole = full(&world);
    run_until(&mut world, 60 * TICKS_PER_SECOND, |w| {
        landmark(w).hit_points < whole
    });
}

#[test]
fn taking_it_over_ends_the_attack() {
    let mut army = TANKS.to_vec();
    army.push((Role::Infantry, 120, 82));
    let (mut world, ids) = held_by_foe('B', &army);
    attack(&mut world, &ids[..2]);
    let to = landmark(&world).approach(world.unit(ids[3]).unwrap().pos);
    send(&mut world, 0, ids[3], to);
    run_until(&mut world, 60 * TICKS_PER_SECOND, |w| {
        landmark(w).holder == Some(ME)
    });
    world.step(&[]);
    world.step(&[]);
    let left = landmark(&world).hit_points;
    assert!(left > 0 && left < full(&world));
    for _ in 0..5 * TICKS_PER_SECOND {
        world.step(&[]);
    }
    assert_eq!(
        landmark(&world).hit_points,
        left,
        "auf Eigenes schießt niemand"
    );
}

#[test]
fn engineers_mend_for_free_and_rebuild_for_a_price() {
    let mut army = TANKS.to_vec();
    army.push((Role::Infantry, 90, 100));
    let (mut world, ids) = held_by_foe('F', &army);
    let engineer = ids[2];
    attack(&mut world, &ids[..2]);
    let whole = full(&world);
    run_until(&mut world, 60 * TICKS_PER_SECOND, |w| {
        landmark(w).hit_points < whole
    });
    let supplies = |w: &World| w.player(ME).unwrap().supplies;
    let before = supplies(&world);
    work(&mut world, engineer);
    let order = &world.unit(engineer).unwrap().order;
    let idles = matches!(order, rts_sim::world::Order::Idle);
    assert!(idles, "dem Gegner hilft niemand");

    run_until(&mut world, 90 * TICKS_PER_SECOND, |w| {
        landmark(w).ruin.is_some()
    });
    // Eine Ruine besetzt niemand.
    let to = landmark(&world).approach(world.unit(ids[3]).unwrap().pos);
    send(&mut world, 0, ids[3], to);
    for _ in 0..40 * TICKS_PER_SECOND {
        world.step(&[]);
    }
    assert_eq!(
        (landmark(&world).holder, landmark(&world).claim),
        (None, None)
    );

    work(&mut world, engineer);
    let kind = &world.rules().landmarks[landmark(&world).kind];
    let (cost, ticks) = (kind.cost, kind.build_ticks);
    assert_eq!(
        supplies(&world),
        before - cost,
        "bezahlt wird sofort und einmal"
    );
    work(&mut world, engineer);
    assert_eq!(supplies(&world), before - cost);
    run_until(&mut world, 60 * TICKS_PER_SECOND, |w| {
        landmark(w).ruin.is_some_and(|r| r.rebuilt > Some(0))
    });
    let took = run_until(&mut world, ticks * 2, |w| landmark(w).ruin.is_none());
    assert!(took.abs_diff(ticks) <= 2, "{took} Ticks");
    assert_eq!(landmark(&world).hit_points, whole);
    assert_eq!(landmark(&world).holder, None, "es gehört wieder niemandem");
    run_until(&mut world, 30 * TICKS_PER_SECOND, |w| {
        landmark(w).holder == Some(ME)
    });
}

#[test]
fn whoever_tends_looks_after_civil_buildings_too() {
    let mut army = TANKS.to_vec();
    army[2] = (Role::Engineer, 130, 110);
    army.push((Role::Infantry, 120, 82));
    let (mut world, ids) = held_by_foe('F', &army);
    attack(&mut world, &ids[..2]);
    let whole = full(&world);
    run_until(&mut world, 60 * TICKS_PER_SECOND, |w| {
        landmark(w).hit_points < whole * 8 / 10
    });
    world.step(&[by(
        0,
        Command::Stop {
            units: ids[..2].to_vec(),
        },
    )]);
    let to = landmark(&world).approach(world.unit(ids[3]).unwrap().pos);
    send(&mut world, 0, ids[3], to);
    run_until(&mut world, 60 * TICKS_PER_SECOND, |w| {
        landmark(w).holder == Some(ME)
    });
    let supplies = world.player(ME).unwrap().supplies;
    let (units, habit, on) = (vec![ids[2]], Habit::Tend, true);
    world.step(&[by(0, Command::Habit { units, habit, on })]);
    run_until(&mut world, 120 * TICKS_PER_SECOND, |w| {
        landmark(w).hit_points == whole
    });
    assert_eq!(
        world.player(ME).unwrap().supplies,
        supplies,
        "das kostet nichts"
    );
}

#[test]
fn a_ruined_refinery_burns_whoever_stands_beside_it() {
    let mut army = TANKS.to_vec();
    army.push((Role::MainBattleTank, 130, 60));
    army.push((Role::MainBattleTank, 60, 60));
    army.push((Role::Infantry, 40, 120));
    let (mut world, ids) = held_by_foe('E', &army);
    let (near, far) = (ids[3], ids[4]);
    let to = landmark(&world).approach(world.unit(near).unwrap().pos);
    send(&mut world, 0, near, to);
    attack(&mut world, &ids[..2]);
    run_until(&mut world, 180 * TICKS_PER_SECOND, |w| {
        landmark(w).ruin.is_some()
    });
    let health = |w: &World, id| w.unit(id).unwrap().hit_points;
    let before = health(&world, near);
    let aside = health(&world, far);
    let fire = world.rules().landmarks[landmark(&world).kind].fire.unwrap();
    assert_eq!(landmark(&world).ruin.unwrap().fire, fire.ticks);
    // Solange es brennt, baut niemand etwas auf.
    let supplies = world.player(ME).unwrap().supplies;
    work(&mut world, ids[2]);
    assert_eq!(world.player(ME).unwrap().supplies, supplies);
    run_until(&mut world, fire.ticks, |w| {
        landmark(w).ruin.unwrap().fire == 0
    });
    let lost = before - health(&world, near);
    assert!(
        lost > before / 3 && health(&world, near) > 0,
        "{lost} von {before}"
    );
    assert_eq!(health(&world, far), aside, "weiter weg passiert nichts");
    let after = health(&world, near);
    for _ in 0..5 * TICKS_PER_SECOND {
        world.step(&[]);
    }
    assert_eq!(health(&world, near), after, "irgendwann ist es ausgebrannt");
}

/// Lässt den Computergegner für Spieler 0 weiterspielen, bis `done` eintritt.
fn hand_over(world: &mut World, minutes: u32, done: impl Fn(&World) -> bool) -> bool {
    let mut computer = Computer::new(ME, Difficulty::Hard, Focus::Armour);
    for _ in 0..minutes * 60 * TICKS_PER_SECOND {
        let commands = computer.commands(world);
        world.step(&commands);
        if done(world) {
            return true;
        }
    }
    false
}

#[test]
fn the_computer_rebuilds_ruins_and_mends_what_it_holds() {
    let mut army = TANKS.to_vec();
    army.push((Role::Infantry, 90, 100));
    for ruined in [true, false] {
        let (mut world, ids) = held_by_foe('F', &army);
        attack(&mut world, &ids[..2]);
        let whole = full(&world);
        run_until(&mut world, 90 * TICKS_PER_SECOND, |w| {
            let left = landmark(w).hit_points;
            left == 0 || !ruined && left < whole / 2
        });
        let units = ids[..2].to_vec();
        world.step(&[by(0, Command::Stop { units })]);
        assert_eq!(landmark(&world).ruin.is_some(), ruined);
        let is_done = hand_over(&mut world, 10, |w| landmark(w).hit_points == whole);
        assert!(is_done, "Ruine: {ruined}, {:?}", landmark(&world));
    }
}
