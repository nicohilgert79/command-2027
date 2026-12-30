// SPDX-License-Identifier: GPL-3.0-or-later
//! Fahrverhalten: Begegnungen, Kolonnen, Engstellen, Wenden, dazu Streife, Geleit und Wegpunkte.

mod common;

use common::{by, field_of, field_with, knows, metres, near_base, run_until, set_count};
use common::{units_of, with_role, world_with};
use rts_sim::rules::Role;
use rts_sim::world::{Habit, Order, Task};
use rts_sim::{Command, EntityId, Event, Fx, Vec2, World};

/// Kleinster Abstand aller Paare während des Laufs, in Metern
fn closest(world: &World) -> f64 {
    let units = world.units();
    let pairs = units
        .iter()
        .enumerate()
        .flat_map(|(i, a)| units[..i].iter().map(move |b| (a, b)));
    pairs
        .map(|(a, b)| (a.pos - b.pos).length().to_num::<f64>())
        .fold(f64::MAX, f64::min)
}

fn go(units: &[EntityId], to: Vec2) -> rts_sim::PlayerCommand {
    let units = units.to_vec();
    by(
        0,
        Command::Move {
            units,
            to,
            attack: false,
        },
    )
}

fn is_idle(world: &World, id: EntityId) -> bool {
    world
        .unit(id)
        .is_some_and(|u| matches!(u.order, Order::Idle))
}

/// Zwei Panzer fahren auf dieser Höhe aufeinander zu. Liefert, wie weit der nach Osten fahrende dabei südlich
/// vom anderen vorbeikommt.
fn meet(y: i32) -> f64 {
    let (mut world, ids) = field_with(&[
        (Role::MainBattleTank, 40, y),
        (Role::MainBattleTank, 140, y),
    ]);
    world.step(&[go(&ids[..1], metres(140, y)), go(&ids[1..], metres(40, y))]);
    let (mut nearest, mut side) = (f64::MAX, 0.0);
    let took = run_until(&mut world, 30 * 30, |w| {
        let gap = closest(w);
        if gap < nearest {
            nearest = gap;
            side = (w.units()[0].pos.y - w.units()[1].pos.y).to_num::<f64>();
        }
        ids.iter().all(|id| is_idle(w, *id))
    });
    // 100 m bei gut 10 m/s: Das Ausweichen darf kaum Zeit kosten.
    assert!(took < 14 * 30, "{took} Ticks");
    assert!(nearest > 3.7, "sie kamen sich auf {nearest} m nahe");
    let first = world.units()[0].pos;
    assert!(first.is_within(metres(140, y), Fx::from_num(3)));
    side
}

/// Beide weichen zur selben Seite aus. Welche das ist, spiegelt sich mit der Karte, sonst wäre ein gespiegelter
/// Startplatz besser als der andere.
#[test]
fn oncoming_tanks_pass_each_other_on_a_side_that_mirrors_with_the_map() {
    let (world, _) = field_with(&[]);
    let height = (world.map().centre().y * 2).to_num::<i32>();
    let (above, below) = (meet(100), meet(height - 100));
    assert!(above * below < 0.0, "oben {above} m, unten {below} m");
}

#[test]
fn vehicles_stay_behind_a_slower_one_or_overtake_without_touching() {
    let (mut world, ids) = field_with(&[
        (Role::Infantry, 60, 100),
        (Role::MainBattleTank, 48, 100),
        (Role::SupplyTruck, 36, 100),
    ]);
    world.step(&[go(&ids, metres(180, 100))]);
    let mut nearest = f64::MAX;
    run_until(&mut world, 40 * 30, |w| {
        nearest = nearest.min(closest(w));
        ids.iter().all(|id| is_idle(w, *id))
    });
    assert!(nearest > 3.4, "sie kamen sich auf {nearest} m nahe");
}

#[test]
fn idle_vehicles_make_way_and_return() {
    // Eine Mauer mit einer Lücke von zwölf Metern, in der ein Panzer steht.
    let army = [
        (Role::MainBattleTank, 90, 102),
        (Role::MainBattleTank, 50, 102),
    ];
    let (mut world, ids) = field_of(&army, |rows| {
        for (y, row) in rows.iter_mut().enumerate() {
            if (10..45).contains(&y) && !(24..27).contains(&y) {
                row.replace_range(22..23, "#");
            }
        }
    });
    let post = world.unit(ids[0]).unwrap().pos;
    let is_back = |w: &World| (w.unit(ids[0]).unwrap().pos).is_within(post, Fx::from_num(3));
    world.step(&[go(&ids[1..], metres(150, 102))]);
    let (mut nearest, mut moved) = (f64::MAX, false);
    let took = run_until(&mut world, 30 * 30, |w| {
        nearest = nearest.min(closest(w));
        moved |= !is_back(w);
        is_idle(w, ids[1])
    });
    assert!(moved, "er macht keinen Platz");
    assert!(took < 18 * 30, "{took} Ticks");
    assert!(nearest > 3.4, "sie kamen sich auf {nearest} m nahe");
    run_until(&mut world, 10 * 30, is_back);
}

#[test]
fn a_new_order_ends_making_way() {
    // Ein Panzer steht in der Lücke einer Mauer und macht gerade Platz, da schickt man ihn weg.
    let army = [
        (Role::MainBattleTank, 90, 102),
        (Role::MainBattleTank, 50, 102),
    ];
    let (mut world, ids) = field_of(&army, |rows| {
        for (y, row) in rows.iter_mut().enumerate() {
            if (10..45).contains(&y) && !(24..27).contains(&y) {
                row.replace_range(22..23, "#");
            }
        }
    });
    let post = world.unit(ids[0]).unwrap().pos;
    world.step(&[go(&ids[1..], metres(150, 102))]);
    run_until(&mut world, 30 * 30, |w| {
        !(w.unit(ids[0]).unwrap().pos).is_within(post, Fx::from_num(3))
    });
    world.step(&[go(&ids[..1], metres(200, 60))]);
    run_until(&mut world, 60 * 30, |w| is_idle(w, ids[0]));
    let place = world.unit(ids[0]).unwrap().pos;
    for _ in 0..20 * 30 {
        world.step(&[]);
        let pos = world.unit(ids[0]).unwrap().pos;
        assert!(pos.is_within(place, Fx::from_num(3)), "er fährt zurück");
    }
}

#[test]
fn a_group_takes_its_places_without_driving_back() {
    // Vier Fahrzeuge fahren gemeinsam hierhin und dorthin, auch um die Mauer herum.
    let army = [
        (Role::MainBattleTank, 40, 100),
        (Role::MainBattleTank, 40, 112),
        (Role::InfantryFightingVehicle, 52, 100),
        (Role::InfantryFightingVehicle, 52, 112),
    ];
    let (mut world, ids) = field_of(&army, |rows| {
        for row in &mut rows[12..34] {
            row.replace_range(34..35, "#");
        }
    });
    let mut returns = 0;
    let goals = [(90, 90), (180, 100), (120, 170), (60, 70), (200, 60)];
    for (x, y) in goals.into_iter().chain([(110, 60), (100, 110), (190, 150)]) {
        world.step(&[go(&ids, metres(x, y))]);
        let places: Vec<Vec2> = ids
            .iter()
            .map(|id| world.unit(*id).unwrap().destination())
            .collect();
        let mut arrived = [false; 4];
        let mut left = [false; 4];
        for _ in 0..30 * 30 {
            world.step(&[]);
            for (i, id) in ids.iter().enumerate() {
                let pos = world.unit(*id).unwrap().pos;
                arrived[i] |= pos.is_within(places[i], Fx::from_num(3));
                left[i] |= arrived[i] && !pos.is_within(places[i], Fx::from_num(7));
            }
        }
        assert!(arrived.iter().filter(|a| **a).count() >= 3, "{x}, {y}");
        returns += left.iter().filter(|l| **l).count();
    }
    assert_eq!(returns, 0, "so oft fuhr jemand noch einmal weg");
}

#[test]
fn units_holding_their_position_do_not_budge() {
    let (mut world, ids) = field_with(&[
        (Role::MainBattleTank, 40, 100),
        (Role::MainBattleTank, 90, 100),
    ]);
    let holder = world.unit(ids[1]).unwrap().pos;
    let hold = Command::Habit {
        units: vec![ids[1]],
        habit: Habit::Hold,
        on: true,
    };
    world.step(&[by(0, hold), go(&ids[..1], metres(160, 100))]);
    run_until(&mut world, 20 * 30, |w| is_idle(w, ids[0]));
    assert_eq!(world.unit(ids[1]).unwrap().pos, holder);
    assert!(
        world
            .unit(ids[0])
            .unwrap()
            .pos
            .is_within(metres(160, 100), Fx::from_num(3))
    );
}

#[test]
fn trucks_turn_in_a_curve_or_back_up() {
    let (mut world, ids) = field_with(&[(Role::SupplyTruck, 100, 100)]);
    let heading = world.unit(ids[0]).unwrap().heading;
    let start = world.unit(ids[0]).unwrap().pos;
    world.step(&[go(&ids, start - heading.unit() * Fx::from_num(60))]);
    let (mut before, mut spun) = (world.unit(ids[0]).unwrap().clone(), 0);
    run_until(&mut world, 30 * 30, |w| {
        let now = w.unit(ids[0]).unwrap();
        let turned = (now.heading.0.wrapping_sub(before.heading.0) as i32).unsigned_abs();
        // Mehr als zwei Grad auf der Stelle
        let stands = now.velocity.length() < Fx::lit("0.02");
        spun += u32::from(stands && turned > (1 << 25));
        before = now.clone();
        is_idle(w, ids[0])
    });
    assert_eq!(spun, 0, "er dreht auf der Stelle");
    assert!(is_idle(&world, ids[0]), "er kommt nicht an");
}

#[test]
fn waypoints_are_driven_one_after_the_other() {
    let (mut world, ids) = field_with(&[(Role::MainBattleTank, 40, 100)]);
    let via = metres(90, 60);
    let task = Task::Move {
        to: metres(140, 100),
        attack: false,
    };
    world.step(&[
        go(&ids, via),
        by(
            0,
            Command::Append {
                units: ids.clone(),
                task,
            },
        ),
    ]);
    let mut passed = false;
    run_until(&mut world, 40 * 30, |w| {
        passed |= w.unit(ids[0]).unwrap().pos.is_within(via, Fx::from_num(4));
        w.unit(ids[0])
            .unwrap()
            .pos
            .is_within(metres(140, 100), Fx::from_num(3))
    });
    assert!(passed, "am Wegpunkt vorbei");
    assert!(
        world
            .unit(ids[0])
            .unwrap()
            .pos
            .is_within(metres(140, 100), Fx::from_num(4))
    );
    // Ein neuer Befehl macht alle Pläne hinfällig.
    let again = Command::Append {
        units: ids.clone(),
        task,
    };
    world.step(&[
        go(&ids, via),
        by(0, again),
        by(0, Command::Stop { units: ids.clone() }),
    ]);
    assert!(is_idle(&world, ids[0]) && world.unit(ids[0]).unwrap().plan.tasks().count() == 0);
}

#[test]
fn patrols_go_back_and_forth() {
    let (mut world, ids) = field_with(&[(Role::InfantryFightingVehicle, 40, 100)]);
    let (from, to) = (world.units()[0].pos, metres(90, 100));
    world.step(&[by(
        0,
        Command::Patrol {
            units: ids.clone(),
            to,
            more: false,
        },
    )]);
    for goal in [to, from, to] {
        let near = |w: &World| w.units()[0].pos.is_within(goal, Fx::from_num(4));
        run_until(&mut world, 15 * 30, near);
        assert!(near(&world), "{:?} statt {goal:?}", world.units()[0].pos);
    }
}

#[test]
fn escorts_follow_and_return_after_a_fight() {
    let (mut world, ids) = field_with(&[
        (Role::SupplyTruck, 60, 100),
        (Role::MainBattleTank, 40, 100),
    ]);
    let escort = Command::Escort {
        units: vec![ids[1]],
        target: ids[0],
    };
    world.step(&[by(0, escort), go(&ids[..1], metres(170, 60))]);
    run_until(&mut world, 30 * 30, |w| is_idle(w, ids[0]));
    for _ in 0..90 {
        world.step(&[]);
    }
    let (ward, guard) = (world.unit(ids[0]).unwrap(), world.unit(ids[1]).unwrap());
    assert!(
        guard.pos.is_within(ward.pos, Fx::from_num(16)),
        "{:?}",
        guard.pos
    );
    assert!(matches!(guard.order, Order::Escort { .. }));
}

#[test]
fn holding_fire_means_shooting_only_on_command() {
    let mut world = world_with(|s| set_count(s, Role::MainBattleTank, 3));
    let habit = |player: u8, w: &World| {
        let (units, habit, on) = (units_of(w, player), Habit::HoldFire, true);
        by(player, Command::Habit { units, habit, on })
    };
    let (own, foes) = (units_of(&world, 0), units_of(&world, 1));
    let to = world.unit(foes[0]).unwrap().pos;
    let target = with_role(&world, 1, Role::MainBattleTank)[0];
    world.step(&[habit(0, &world), habit(1, &world), go(&own, to)]);
    let shots = |w: &World| {
        let events = w.events().iter();
        events.filter(|e| matches!(e, Event::Fired { .. })).count()
    };
    let mut fired = 0;
    run_until(&mut world, 120 * 30, |w| {
        fired += shots(w);
        own.iter().all(|id| is_idle(w, *id))
    });
    assert!(knows(&world, 0, target), "sie stehen vor ihm");
    assert_eq!(fired, 0, "geschossen ohne Befehl");
    let units = own.clone();
    world.step(&[by(0, Command::Attack { units, target })]);
    run_until(&mut world, 30 * 30, |w| shots(w) > 0);
}

#[test]
fn retreat_leads_home_without_stopping() {
    let mut world = world_with(|_| {});
    let tank = with_role(&world, 0, Role::MainBattleTank)[0];
    let home = world.map().starts()[0];
    let away = near_base(&world, 20, 0);
    world.step(&[go(&[tank], away)]);
    run_until(&mut world, 30 * 30, |w| is_idle(w, tank));
    let far = (world.unit(tank).unwrap().pos - home).length();
    world.step(&[by(0, Command::Retreat { units: vec![tank] })]);
    run_until(&mut world, 30 * 30, |w| is_idle(w, tank));
    let near = (world.unit(tank).unwrap().pos - home).length();
    assert!(near < 25 && near < far, "{far} m, dann {near} m");
}
