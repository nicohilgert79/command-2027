// SPDX-License-Identifier: GPL-3.0-or-later
//! Computergegner mit den ausgelieferten Spieldaten.

mod common;

use common::{by, set_count, units_of, with_role, world_with};
use rts_sim::rules::Role;
use rts_sim::{Command, Computer, Difficulty, Focus, PlayerId, World};

const MINUTE: u32 = 60 * rts_sim::TICKS_PER_SECOND;

/// Lässt die Computer spielen, bis die Bedingung gilt. Liefert die Zahl der Ticks.
fn play_until(
    world: &mut World,
    computers: &mut [Computer],
    limit: u32,
    done: impl Fn(&World) -> bool,
) -> u32 {
    for ticks in 0..limit {
        if done(world) {
            return ticks;
        }
        let commands = computers.iter_mut().flat_map(|c| c.commands(world));
        let commands: Vec<_> = commands.collect();
        world.step(&commands);
    }
    panic!("nach {limit} Ticks nicht eingetreten");
}

fn computer(player: u8, difficulty: Difficulty) -> Computer {
    Computer::new(PlayerId(player), difficulty, Focus::Armour)
}

/// Fertige Gebäude eines Spielers mit dieser Kennung.
fn count(world: &World, player: u8, id: &str) -> usize {
    let kind = world.rules().find_structure(id).unwrap();
    let structures = world.structures().iter();
    structures
        .filter(|s| s.owner == PlayerId(player) && s.kind == kind && s.is_complete(world.rules()))
        .count()
}

#[test]
fn every_difficulty_builds_up_and_beats_an_idle_player() {
    let mut last = u32::MAX;
    for difficulty in Difficulty::ALL {
        let mut world = world_with(|_| {});
        let mut computers = [computer(1, difficulty)];
        play_until(&mut world, &mut computers, 2 * MINUTE, |w| {
            count(w, 1, "supply_centre") > 0
                && count(w, 1, "vehicle_factory") > 0
                && with_role(w, 1, Role::SupplyTruck).len() >= 2
        });
        play_until(&mut world, &mut computers, 12 * MINUTE, |w| {
            w.winner() == Some(PlayerId(1))
        });
        assert!(world.tick() < last, "{difficulty:?} ist nicht schneller");
        last = world.tick();
    }
}

#[test]
fn easy_opponent_leaves_time_to_settle_in() {
    let mut world = world_with(|_| {});
    let mut computers = [computer(1, Difficulty::Easy)];
    let full: i32 = world.structures().iter().map(|s| s.hit_points).sum();
    for _ in 0..6 * MINUTE {
        let commands = computers[0].commands(&world);
        world.step(&commands);
    }
    let own = |w: &World| -> i32 {
        let structures = w.structures().iter().filter(|s| s.owner == PlayerId(0));
        structures.map(|s| s.hit_points).sum()
    };
    assert_eq!(own(&world), full / 2);
    assert_eq!(units_of(&world, 0).len(), 5);
}

#[test]
fn harder_opponent_wins() {
    // Im Spiel sitzt der Computer am zweiten Startplatz. Am ersten verliert „Schwer“ oft gegen
    // „Mittel“, siehe Bekannte Lücken in docs/architektur.md.
    for (weak, strong, sides) in [
        (Difficulty::Easy, Difficulty::Medium, &[0, 1][..]),
        (Difficulty::Easy, Difficulty::Hard, &[0, 1]),
        (Difficulty::Medium, Difficulty::Hard, &[1]),
    ] {
        for side in sides.iter().copied() {
            // Gleiche Fraktion, damit nur der Schwierigkeitsgrad zählt
            let mut world = world_with(|s| s.players[1] = s.players[0]);
            let mut computers = [computer(side, strong), computer(1 - side, weak)];
            play_until(&mut world, &mut computers, 30 * MINUTE, |w| {
                w.winner().is_some()
            });
            assert_eq!(world.winner(), Some(PlayerId(side)), "{strong:?}");
        }
    }
}

#[test]
fn same_match_twice_gives_the_same_state() {
    let play = || {
        let mut world = world_with(|_| {});
        let mut computers = [0, 1].map(|p| computer(p, Difficulty::Hard));
        play_until(&mut world, &mut computers, 5 * MINUTE, |w| {
            w.tick() == 4 * MINUTE
        });
        world.state_hash()
    };
    assert_eq!(play(), play());
}

#[test]
fn lost_buildings_and_engineers_are_replaced() {
    let mut world = world_with(|s| set_count(s, Role::Engineer, 0));
    let mut computers = [computer(1, Difficulty::Medium)];
    let is_settled = |w: &World| {
        count(w, 1, "vehicle_factory") > 0 && !with_role(w, 1, Role::Engineer).is_empty()
    };
    play_until(&mut world, &mut computers, 3 * MINUTE, is_settled);

    let kinds = ["headquarters", "vehicle_factory"];
    for id in kinds {
        let kind = world.rules().find_structure(id).unwrap();
        let mut structures = world.structures().iter();
        let lost = structures.find(|s| s.owner == PlayerId(1) && s.kind == kind);
        let structure = lost.unwrap().id;
        world.step(&[by(1, Command::Sell { structure })]);
        assert_eq!(count(&world, 1, id), 0);
    }
    play_until(&mut world, &mut computers, 3 * MINUTE, |w| {
        kinds.iter().all(|id| count(w, 1, id) > 0)
    });
}

#[test]
fn next_depot_is_opened_up_before_the_economy_dries_out() {
    // Friedlich, damit nur die Wirtschaft zählt
    let mut world = world_with(|s| {
        s.depot_boxes = 80;
        set_count(s, Role::MainBattleTank, 0);
        set_count(s, Role::InfantryFightingVehicle, 0);
    });
    let mut computers = [computer(1, Difficulty::Easy)];
    play_until(&mut world, &mut computers, 5 * MINUTE, |w| {
        count(w, 1, "supply_centre") >= 2 && w.depots().len() < 6
    });
}

#[test]
fn hopeless_opponent_attacks_with_what_is_left() {
    // Für ein Nachschubzentrum reicht es nicht, also wächst auch die Truppe nie. Sie ist kleiner
    // als die erste Angriffswelle.
    let mut world = world_with(|s| s.supplies = 1000);
    let mut computers = [computer(1, Difficulty::Medium)];
    let health = |w: &World| -> i32 {
        let units = w.units().iter().filter(|u| u.owner == PlayerId(0));
        units.map(|u| u.hit_points).sum()
    };
    let before = health(&world);
    play_until(&mut world, &mut computers, 5 * MINUTE, |w| {
        health(w) < before
    });
}
