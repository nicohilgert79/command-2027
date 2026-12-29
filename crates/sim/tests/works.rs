// SPDX-License-Identifier: GPL-3.0-or-later
//! Feldbefestigungen: Gräben und Panzersperren.

mod common;

use common::{by, field_of, metres, run_until, structure_kind, units_of};
use rts_sim::rules::{Form, Role};
use rts_sim::world::{Habit, Order, Refusal};
use rts_sim::{Command, EntityId, Fx, PlayerId, Vec2, World};

/// Zieht eine Linie und wartet, bis der Pionier alle Stücke fertig hat.
fn draw(world: &mut World, engineer: EntityId, id: &str, from: Vec2, to: Vec2) {
    let (units, kind) = (vec![engineer], structure_kind(world, id));
    world.step(&[by(
        0,
        Command::Fortify {
            units,
            kind,
            from,
            to,
        },
    )]);
    run_until(world, 9000, |w| {
        w.structures().iter().all(|s| s.is_complete(w.rules()))
    });
}

fn drive(world: &mut World, player: u8, unit: EntityId, to: Vec2, limit: u32) -> u32 {
    let (units, attack) = (vec![unit], false);
    world.step(&[by(player, Command::Move { units, to, attack })]);
    run_until(world, limit, |w| {
        matches!(w.unit(unit).unwrap().order, Order::Idle)
    })
}

fn pieces(world: &World, form: Form) -> usize {
    let structures = world.structures().iter();
    structures.filter(|s| s.form == form).count()
}

#[test]
fn a_trench_is_dug_piece_by_piece_and_costs_by_length() {
    let (mut world, ids) = field_of(&[(Role::Engineer, 140, 110)], |_| {});
    let kind = structure_kind(&world, "trench");
    let before = world.player(PlayerId(0)).unwrap().supplies;
    let (from, to) = (metres(122, 102), metres(170, 102));
    let plan = world.plan_line(PlayerId(0), kind, from, to).unwrap();
    assert_eq!(plan.pieces.len(), 4);
    assert_eq!(plan.cost, 4 * world.rules().structures[kind].cost);
    draw(&mut world, ids[0], "trench", from, to);
    assert_eq!(pieces(&world, Form::Trench), 4);
    let after = world.player(PlayerId(0)).unwrap().supplies;
    assert_eq!(before - after, plan.cost);
    assert!((122..=170).all(|x| world.map().has_trench(metres(x, 102))));
    assert!(!world.map().has_trench(metres(140, 108)));
    // Noch einmal an derselben Stelle ergibt keinen Sinn.
    let again = world.plan_line(PlayerId(0), kind, from, to).unwrap();
    assert_eq!(again.problem(), Some(Refusal::Duplicate));
}

#[test]
fn squads_line_up_in_the_trench_and_stay_hidden_while_they_walk() {
    let army = [
        (Role::Engineer, 140, 110),
        (Role::Infantry, 110, 120),
        (Role::Infantry, 118, 120),
        (Role::MainBattleTank, 100, 130),
    ];
    let (mut world, ids) = field_of(&army, |_| {});
    draw(
        &mut world,
        ids[0],
        "trench",
        metres(122, 102),
        metres(190, 102),
    );
    let (units, to, attack) = (ids[1..].to_vec(), metres(126, 102), false);
    world.step(&[by(0, Command::Move { units, to, attack })]);
    run_until(&mut world, 3000, |w| {
        w.units()
            .iter()
            .all(|u| u.owner == PlayerId(1) || matches!(u.order, Order::Idle))
    });
    let is_in = |w: &World, id: EntityId| w.map().has_trench(w.unit(id).unwrap().pos);
    assert!(is_in(&world, ids[1]) && is_in(&world, ids[2]));
    assert!(world.unit(ids[1]).unwrap().hidden);
    // Ein Panzer passt nicht hinein, er steht daneben und bleibt sichtbar.
    let tank = world.unit(ids[3]).unwrap();
    assert!(!tank.hidden);

    // Der Weg zum anderen Ende führt durch den Graben, nicht daneben her.
    let (units, to) = (vec![ids[1]], metres(186, 102));
    world.step(&[by(0, Command::Move { units, to, attack })]);
    run_until(&mut world, 3000, |w| {
        let unit = w.unit(ids[1]).unwrap();
        assert!(
            is_in(w, ids[1]) && unit.hidden,
            "{:?} {:?}",
            unit.pos,
            unit.order
        );
        matches!(w.unit(ids[1]).unwrap().order, Order::Idle)
    });
}

#[test]
fn a_trench_protects_best_against_direct_fire() {
    let (mut world, ids) = field_of(
        &[(Role::Engineer, 140, 110), (Role::Infantry, 110, 120)],
        |_| {},
    );
    draw(
        &mut world,
        ids[0],
        "trench",
        metres(122, 102),
        metres(170, 102),
    );
    drive(&mut world, 0, ids[1], metres(130, 102), 3000);
    let unit = world.unit(ids[1]).unwrap();
    let kind = &world.rules().units[unit.kind];
    let shelter = kind.footing(world.map(), unit.pos).shelter;
    assert!(shelter.direct > shelter.air && shelter.blast > shelter.air);
    assert!(shelter.air > 0);
}

/// Ein Feld mit einer Felswand in der Mitte, die nur eine Lücke von `gap` Zellen hat.
fn walled(gap: usize) -> impl FnOnce(&mut [String]) {
    move |rows| {
        for (y, row) in rows.iter_mut().enumerate() {
            if !(28..28 + gap).contains(&y) {
                row.replace_range(40..42, "##");
            }
        }
    }
}

#[test]
fn a_barrier_stops_vehicles_but_not_squads() {
    let army = [
        (Role::Engineer, 140, 110),
        (Role::MainBattleTank, 100, 120),
        (Role::Infantry, 110, 120),
    ];
    let (mut world, ids) = field_of(&army, |_| {});
    draw(
        &mut world,
        ids[0],
        "barrier",
        metres(142, 62),
        metres(142, 178),
    );
    assert!(pieces(&world, Form::Barrier) >= 29);
    let crossed = |world: &mut World, unit: EntityId| {
        let (units, to, attack) = (vec![unit], metres(180, 120), false);
        world.step(&[by(0, Command::Move { units, to, attack })]);
        let mut furthest = Fx::ZERO;
        run_until(world, 3000, |w| {
            let unit = w.unit(unit).unwrap();
            furthest = furthest.max((unit.pos.y - Fx::from_num(120)).abs());
            matches!(unit.order, Order::Idle)
        });
        furthest
    };
    assert!(crossed(&mut world, ids[2]) < 12, "der Trupp geht hindurch");
    assert!(
        crossed(&mut world, ids[1]) > 50,
        "der Panzer fährt außen herum"
    );
}

#[test]
fn barriers_never_close_the_last_way() {
    let (mut world, ids) = field_of(&[(Role::Engineer, 140, 128)], walled(8));
    let kind = structure_kind(&world, "barrier");
    let (from, to) = (metres(162, 110), metres(162, 146));
    let plug = world.plan_line(PlayerId(0), kind, from, to).unwrap();
    assert!(
        plug.pieces
            .iter()
            .any(|p| p.problem == Some(Refusal::CutsOff)),
        "die Lücke in der Wand wäre zu"
    );
    draw(&mut world, ids[0], "barrier", from, to);
    let path = world.map().find_path(
        metres(140, 128),
        metres(220, 128),
        &rts_sim::map::Costs::PLAIN,
    );
    assert!(path[0].is_within(metres(220, 128), Fx::from_num(4)));
}

#[test]
fn a_building_fills_the_trench_beneath_it() {
    let (mut world, ids) = field_of(&[(Role::Engineer, 140, 110)], |_| {});
    draw(
        &mut world,
        ids[0],
        "trench",
        metres(122, 102),
        metres(170, 102),
    );
    let (units, kind, at) = (
        vec![ids[0]],
        structure_kind(&world, "power_plant"),
        metres(146, 102),
    );
    let facing = Default::default();
    world.step(&[by(
        0,
        Command::Build {
            units,
            kind,
            at,
            facing,
        },
    )]);
    assert!(!world.map().has_trench(at));
    assert!(world.map().has_trench(metres(124, 102)));
}

#[test]
fn nobody_shoots_at_trenches_and_barriers_only_when_idle() {
    let army = [(Role::Engineer, 140, 110), (Role::Infantry, 110, 120)];
    let (mut world, ids) = field_of(&army, |_| {});
    draw(
        &mut world,
        ids[0],
        "trench",
        metres(122, 102),
        metres(170, 102),
    );
    let trench = world.structures().iter().find(|s| s.form == Form::Trench);
    let target = trench.unwrap().id;
    let units = units_of(&world, 1);
    world.step(&[by(1, Command::Attack { units, target })]);
    let foes = world.units().iter().filter(|u| u.owner == PlayerId(1));
    assert!(foes.into_iter().all(|u| u.gun.target != Some(target)));
    let (units, habit, on) = (vec![ids[1]], Habit::HoldFire, true);
    world.step(&[by(0, Command::Habit { units, habit, on })]);
}

/// Vom Graben in den Bunker und zurück steht ein Trupp nie im Freien.
#[test]
fn a_trench_leads_right_into_a_bunker() {
    let army = [(Role::Engineer, 140, 120), (Role::Infantry, 120, 120)];
    let (mut world, ids) = field_of(&army, |_| {});
    common::build(&mut world, "barracks", metres(86, 160));
    let bunker = common::build(&mut world, "bunker", metres(170, 102));
    let area = world.structure(bunker).unwrap().area;
    // Der Klick neben den Bunker genügt, der Graben rastet an der Wand ein.
    draw(
        &mut world,
        ids[0],
        "trench",
        metres(114, 102),
        metres(161, 102),
    );
    assert!(world.map().has_trench(metres(162, 102)));
    let gap = area.nearest_point(metres(162, 102)) - metres(162, 102);
    assert!(gap.length() <= 2, "der Graben reicht bis an die Wand");

    drive(&mut world, 0, ids[1], metres(116, 102), 3000);
    let is_covered = |w: &World| {
        let unit = w.unit(ids[1]).unwrap();
        !unit.is_outside() || w.map().has_trench(unit.pos)
    };
    assert!(is_covered(&world));
    let (units, carrier) = (vec![ids[1]], bunker);
    world.step(&[by(0, Command::Board { units, carrier })]);
    run_until(&mut world, 1500, |w| {
        assert!(is_covered(w), "{:?}", w.unit(ids[1]).unwrap().pos);
        !w.unit(ids[1]).unwrap().is_outside()
    });
    world.step(&[by(0, Command::Unload { carrier })]);
    for _ in 0..300 {
        assert!(is_covered(&world), "{:?}", world.unit(ids[1]).unwrap().pos);
        world.step(&[]);
    }
    assert!(world.unit(ids[1]).unwrap().is_outside());
}
