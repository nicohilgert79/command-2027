// SPDX-License-Identifier: GPL-3.0-or-later
//! Schusslinien: Durch Häuser, Gebäude und Felsen geht kein flacher Schuss.

mod common;

use std::sync::Arc;

use common::{by, field_in, is_complete, metres, place, rules, run_until, scenario, with_role};
use rts_sim::rules::{Faction, Role};
use rts_sim::world::Projectile;
use rts_sim::{
    Command, Computer, Difficulty, EntityId, Event, Focus, Fx, Map, PlayerId, Scenario, World,
};

/// Feld mit einem Wohnblock von 160 bis 172 mal 100 bis 112 Metern. Beide Seiten bekommen dieselben
/// Einheiten, die ersten Orte gelten für Spieler 0.
fn block(army: &[(Role, i32, i32)]) -> (World, Vec<EntityId>) {
    let change = |rows: &mut [String]| {
        for row in &mut rows[25..28] {
            row.replace_range(40..43, "HHH");
        }
    };
    field_in(army, change, |_| {})
}

/// Schickt Einheiten des Gegners an einen Ort.
fn send(world: &mut World, player: u8, unit: EntityId, x: i32, y: i32) {
    let (units, to, attack) = (vec![unit], metres(x, y), false);
    world.step(&[by(player, Command::Move { units, to, attack })]);
}

fn hold_fire(world: &mut World, player: u8, unit: EntityId) {
    let (units, habit, on) = (vec![unit], rts_sim::world::Habit::HoldFire, true);
    world.step(&[by(player, Command::Habit { units, habit, on })]);
}

/// Der eigene Panzer steht südlich des Blocks, der fremde fährt nördlich davon vor und schießt nicht.
fn tanks_apart() -> (World, EntityId, EntityId) {
    let (mut world, ids) = block(&[(Role::MainBattleTank, 166, 126)]);
    let foe = with_role(&world, 1, Role::MainBattleTank)[0];
    hold_fire(&mut world, 1, foe);
    send(&mut world, 1, foe, 166, 86);
    (world, ids[0], foe)
}

fn rest(world: &mut World, unit: EntityId) {
    run_until(world, 6000, |w| {
        let unit = w.unit(unit).unwrap();
        matches!(unit.order, rts_sim::world::Order::Idle)
    });
}

#[test]
fn nobody_shoots_through_a_house_until_it_has_collapsed() {
    let (mut world, tank, foe) = tanks_apart();
    hold_fire(&mut world, 0, tank);
    rest(&mut world, foe);
    let on = false;
    let (units, habit) = (vec![tank], rts_sim::world::Habit::HoldFire);
    world.step(&[by(0, Command::Habit { units, habit, on })]);
    let whole = world.unit(foe).unwrap().hit_points;
    for _ in 0..300 {
        world.step(&[]);
    }
    assert_eq!(world.unit(foe).unwrap().hit_points, whole);
    assert_eq!(world.unit(tank).unwrap().gun.target, None);

    // Ein gezielter Schuss auf das Haus räumt den Weg frei.
    let (units, at) = (vec![tank], metres(166, 106));
    world.step(&[by(0, Command::Bombard { units, at })]);
    run_until(&mut world, 9000, |w| !w.houses()[0].is_standing());
    let units = vec![tank];
    world.step(&[by(0, Command::Stop { units })]);
    run_until(&mut world, 300, |w| {
        w.unit(foe).is_none_or(|u| u.hit_points < whole)
    });
}

#[test]
fn an_attacker_drives_around_the_house() {
    let (mut world, tank, foe) = tanks_apart();
    rest(&mut world, foe);
    let start = world.unit(tank).unwrap().pos;
    let (units, target) = (vec![tank], foe);
    world.step(&[by(0, Command::Attack { units, target })]);
    let whole = world.unit(foe).unwrap().hit_points;
    run_until(&mut world, 1200, |w| {
        w.unit(foe).is_none_or(|u| u.hit_points < whole)
    });
    let unit = world.unit(tank).unwrap();
    assert!(!unit.pos.is_within(start, Fx::from_num(8)));
    let foe = world.unit(foe).map_or(metres(166, 86), |u| u.pos);
    assert_eq!(world.map().obstacle(unit.pos, foe), None);
}

#[test]
fn howitzers_fire_over_houses() {
    let army = [
        (Role::Artillery, 166, 190),
        (Role::MainBattleTank, 60, 120),
        (Role::DroneTeam, 140, 120),
    ];
    let (mut world, ids) = block(&army);
    let foe = with_role(&world, 1, Role::MainBattleTank)[0];
    hold_fire(&mut world, 1, foe);
    send(&mut world, 1, foe, 166, 86);
    rest(&mut world, foe);
    let whole = world.unit(foe).unwrap().hit_points;
    let howitzer = world.unit(ids[0]).unwrap().pos;
    let pos = world.unit(foe).unwrap().pos;
    assert!(world.map().obstacle(howitzer, pos).is_some());
    run_until(&mut world, 1800, |w| {
        w.unit(foe).is_none_or(|u| u.hit_points < whole)
    });
}

#[test]
fn a_building_stops_shots_once_it_stands_and_an_airfield_hardly_does() {
    let (mut world, _) = field_in(&[(Role::Engineer, 60, 60)], |_| {}, |s| s.supplies = 40_000);
    let mut site = |id: &str, x: i32, y: i32| {
        let at = metres(x, y);
        let site = place(&mut world, id, at);
        let across = |w: &World| {
            let area = w.structure(site).unwrap().area;
            let (centre, size) = (area.centre(), area.size());
            let aside = rts_sim::Vec2::new(size.x, Fx::ZERO);
            w.map().obstacle(centre - aside, centre + aside).is_some()
        };
        assert!(!across(&world), "{id} im Bau");
        run_until(&mut world, 3000, |w| is_complete(w, site));
        across(&world)
    };
    assert!(site("power_plant", 90, 40));
    assert!(site("barracks", 90, 80));
    assert!(!site("anti_tank_post", 60, 90));
}

/// Eine ganze Partie in der Stadt: Kein Geschoss am Boden überquert je eine Mauer, und dennoch wird
/// getroffen.
#[test]
fn no_shell_ever_crosses_a_wall() {
    let map = include_str!("../../../game/data/maps/gartenstadt.txt");
    let mut scenario: Scenario = scenario();
    scenario.players = vec![
        Faction::Usa,
        Faction::China,
        Faction::Russia,
        Faction::Ukraine,
    ];
    let map = Map::from_text(map).unwrap();
    let mut world = World::new(Arc::new(rules()), map, &scenario).unwrap();
    let players = (0..4).map(PlayerId);
    let mut computers: Vec<Computer> = players
        .map(|p| Computer::new(p, Difficulty::Medium, Focus::pick(1, p)))
        .collect();
    let (mut flat, mut hits) = (0, 0);
    for _ in 0..8 * 1800 {
        let before: Vec<_> = world.projectiles().to_vec();
        let commands: Vec<_> = computers
            .iter_mut()
            .flat_map(|c| c.commands(&world))
            .collect();
        world.step(&commands);
        hits += world
            .events()
            .iter()
            .filter(|e| matches!(e, Event::Impact { hit: Some(_), .. }))
            .count();
        for shell in before {
            let weapon = &world.rules().weapons[shell.weapon];
            if shell.from_air || shell.airborne || !weapon.flies_flat() || shell.target().is_some()
            {
                continue;
            }
            // Wer auf ein Haus zielt, darf hinein, und wer in einem sitzt, schießt heraus.
            let end = shell.pos + shell.velocity * Fx::from_num(shell.ticks_left);
            if world.map().is_walled(shell.pos) || world.map().is_walled(end) {
                continue;
            }
            let after = shell.pos + shell.velocity;
            let flies_on = |p: &&Projectile| p.pos == after && p.ticks_left + 1 == shell.ticks_left;
            if world.projectiles().iter().any(|p| flies_on(&p)) {
                flat += 1;
                assert!(!world.map().is_walled(after), "{shell:?}");
            }
        }
    }
    assert!(flat > 2000 && hits > 300, "{flat} {hits}");
}
