// SPDX-License-Identifier: GPL-3.0-or-later
//! Minenfelder: wen sie treffen, wer sie sieht und wer sie räumt.

mod common;

use common::{build, by, field_of, knows, metres, run_until, structure_kind, with_role};
use rts_sim::map::Facing;
use rts_sim::rules::{Faction, Form, Role, WeaponType};
use rts_sim::world::{Event, Habit, Order, Structure};
use rts_sim::{Command, EntityId, Vec2, World};

fn fields(world: &World) -> Vec<&Structure> {
    let structures = world.structures().iter();
    structures.filter(|s| s.form == Form::Minefield).collect()
}

/// Der erste Spieler verlegt ein Feld bei (142, 102). Der Gegner bringt eine Einheit dieser Rolle nach
/// (200, 102), noch bevor es fertig ist.
fn mined(role: Role) -> (World, EntityId) {
    let (mut world, ids) = field_of(&[(Role::Engineer, 120, 102), (role, 40, 200)], |_| {});
    let foe = *with_role(&world, 1, role).last().unwrap();
    build(&mut world, "barracks", metres(86, 130));
    send(&mut world, foe, metres(204, 102));
    let (units, kind, at) = (
        vec![ids[0]],
        structure_kind(&world, "minefield"),
        metres(142, 102),
    );
    let facing = Facing::default();
    let order = Command::Build {
        units,
        kind,
        at,
        facing,
    };
    world.step(&[by(0, order)]);
    run_until(&mut world, 3000, |w| {
        fields(w).first().is_some_and(|f| f.is_complete(w.rules()))
    });
    let (units, to, attack) = (vec![ids[0]], metres(100, 60), false);
    world.step(&[by(0, Command::Move { units, to, attack })]);
    (world, foe)
}

fn is_mine(weapon: &WeaponType) -> bool {
    weapon.name.to_lowercase().contains("mine")
}

/// Schickt eine Einheit des Gegners hin und zählt die Explosionen.
fn send(world: &mut World, unit: EntityId, to: Vec2) -> usize {
    let (units, attack) = (vec![unit], false);
    world.step(&[by(1, Command::Move { units, to, attack })]);
    let mine = |w: &World, weapon: usize| is_mine(&w.rules().weapons[weapon]);
    let mut blasts = 0;
    run_until(world, 3000, |w| {
        let impacts = w.events().iter();
        blasts += impacts
            .filter(|e| matches!(e, Event::Impact { weapon, .. } if mine(w, *weapon)))
            .count();
        w.unit(unit).is_none_or(|u| matches!(u.order, Order::Idle))
    });
    blasts
}

#[test]
fn a_vehicle_sets_off_the_first_mine_and_then_knows_better() {
    let (mut world, foe) = mined(Role::MainBattleTank);
    assert!(!knows(&world, 1, fields(&world)[0].id));
    let count = fields(&world)[0].mines.left;
    assert!(send(&mut world, foe, metres(80, 102)) >= 1);
    let field = fields(&world)[0];
    assert!(field.mines.left < count && knows(&world, 1, field.id));
    // Auf dem Rückweg macht er einen Bogen.
    let left = field.mines.left;
    assert!(
        world.unit(foe).is_some(),
        "eine Mine zerstört keinen Panzer"
    );
    assert_eq!(send(&mut world, foe, metres(200, 102)), 0);
    assert_eq!(fields(&world)[0].mines.left, left);
}

#[test]
fn squads_and_own_vehicles_cross_safely() {
    let (mut world, foe) = mined(Role::Infantry);
    let (units, habit, on) = (vec![foe], Habit::HoldFire, true);
    world.step(&[by(1, Command::Habit { units, habit, on })]);
    assert_eq!(send(&mut world, foe, metres(100, 102)), 0);
    let own = with_role(&world, 0, Role::Engineer);
    let (units, to, attack) = (own.clone(), metres(180, 102), false);
    let health = world.unit(own[0]).unwrap().hit_points;
    world.step(&[by(0, Command::Move { units, to, attack })]);
    run_until(&mut world, 3000, |w| {
        matches!(w.unit(own[0]).unwrap().order, Order::Idle)
    });
    assert_eq!(world.unit(own[0]).unwrap().hit_points, health);
}

#[test]
fn engineers_find_and_clear_mines() {
    let (mut world, foe) = mined(Role::Engineer);
    let field = fields(&world)[0].id;
    let hidden = Command::Work {
        units: vec![foe],
        structure: field,
    };
    world.step(&[by(1, hidden)]);
    assert!(
        matches!(world.unit(foe).unwrap().order, Order::Idle),
        "was niemand kennt, räumt niemand"
    );
    let blasts = send(&mut world, foe, metres(172, 102));
    assert!(blasts == 0 && knows(&world, 1, field));
    let clearing = Command::Work {
        units: vec![foe],
        structure: field,
    };
    world.step(&[by(1, clearing)]);
    run_until(&mut world, 3000, |w| fields(w).is_empty());
    assert!(!knows(&world, 1, field));
}

#[test]
fn every_nation_has_its_own_mine() {
    let (world, _) = field_of(&[(Role::Engineer, 100, 100)], |_| {});
    let kind = structure_kind(&world, "minefield");
    let mines = world.rules().structures[kind].mines.unwrap();
    for faction in Faction::ALL {
        let weapon = &world.rules().weapons[mines.weapon_of(faction)];
        assert!(weapon.damage > 0 && is_mine(weapon));
    }
}
