// SPDX-License-Identifier: GPL-3.0-or-later
//! Bis zu acht Spieler, die einzeln oder in Teams kämpfen.

mod common;

use std::sync::Arc;

use common::{
    build, by, knows, metres, near_base, rules, run_until, scenario, set_count, units_of, with_role,
};
use rts_sim::map::Facing;
use rts_sim::rules::{Faction, Role};
use rts_sim::scenario::Squad;
use rts_sim::world::{Event, Order};
use rts_sim::{Command, Computer, Difficulty, Focus, Fx, Map, PlayerId, Scenario, World};

/// Leeres Feld von 480 mal 480 Metern mit acht Startplätzen am Rand.
fn field() -> Map {
    let mut rows = vec![".".repeat(120); 120];
    let places = [
        (12, 12),
        (107, 107),
        (107, 12),
        (12, 107),
        (60, 12),
        (60, 107),
        (12, 60),
        (107, 60),
    ];
    for (index, (x, y)) in places.into_iter().enumerate() {
        rows[y].replace_range(x..=x, &(index + 1).to_string());
    }
    Map::from_text(&rows.join("\n")).unwrap()
}

/// Je Eintrag ein Spieler mit seinem Team
fn world_of(teams: &[u8], army: &[(Role, u32)], change: impl FnOnce(&mut Scenario)) -> World {
    let mut scenario = scenario();
    let factions = Faction::ALL.into_iter().cycle();
    scenario.players = factions.take(teams.len()).collect();
    scenario.teams = teams.to_vec();
    let squads = army.iter().map(|&(role, count)| Squad { role, count });
    scenario.army = squads.collect();
    change(&mut scenario);
    World::new(Arc::new(rules()), field(), &scenario).unwrap()
}

fn send(world: &mut World, player: u8, to: (i32, i32), attack: bool) {
    let units = units_of(world, player);
    let to = metres(to.0, to.1);
    world.step(&[by(player, Command::Move { units, to, attack })]);
}

fn hit_points(world: &World, player: u8) -> i32 {
    let units = world.units().iter().filter(|u| u.owner == PlayerId(player));
    units.map(|u| u.hit_points).sum()
}

#[test]
fn everyone_starts_where_the_lobby_says() {
    let world = world_of(&[0, 0, 0], &[], |s| s.starts = vec![4, 0, 7]);
    let starts = world.map().starts();
    for (player, place) in [(0, 4), (1, 0), (2, 7)] {
        let id = PlayerId(player);
        assert_eq!(world.player(id).unwrap().start, starts[place]);
        let base = world.structures().iter().find(|s| s.owner == id).unwrap();
        assert!(base.area.is_within(starts[place], Fx::from_num(20)));
    }
    let refused = |starts: Vec<usize>| {
        let mut scenario = scenario();
        scenario.starts = starts;
        World::new(Arc::new(rules()), field(), &scenario).is_err()
    };
    assert!(refused(vec![3, 3]), "doppelt vergeben");
    assert!(refused(vec![0, 8]), "gibt es nicht");
}

#[test]
fn allies_share_everything_they_see() {
    let world = world_of(&[1, 1, 2], &[(Role::MainBattleTank, 1)], |_| {});
    let base = |player| {
        let mut structures = world.structures().iter();
        structures.find(|s| s.owner == PlayerId(player)).unwrap()
    };
    assert!(knows(&world, 0, base(1).id) && knows(&world, 1, base(0).id));
    assert!(knows(&world, 0, units_of(&world, 1)[0]));
    assert!(!knows(&world, 0, base(2).id) && !knows(&world, 2, base(0).id));
    let view = world.view(PlayerId(0)).unwrap();
    assert!(view.sees(base(1).area.centre()));
}

#[test]
fn allies_do_not_shoot_at_each_other_but_foes_do() {
    let army = [(Role::MainBattleTank, 3)];
    for (teams, peaceful) in [([1, 1, 2], true), ([1, 2, 3], false)] {
        let mut world = world_of(&teams, &army, |_| {});
        let before = (hit_points(&world, 0), hit_points(&world, 1));
        send(&mut world, 0, (230, 240), true);
        send(&mut world, 1, (250, 240), true);
        for _ in 0..1500 {
            world.step(&[]);
        }
        let unhurt = before == (hit_points(&world, 0), hit_points(&world, 1));
        assert_eq!(unhurt, peaceful, "Teams {teams:?}");
    }
}

#[test]
fn an_ally_cannot_be_attacked_on_purpose() {
    let mut world = world_of(&[1, 1, 2], &[(Role::MainBattleTank, 1)], |_| {});
    let (units, target) = (units_of(&world, 0), units_of(&world, 1)[0]);
    world.step(&[by(
        0,
        Command::Attack {
            units: units.clone(),
            target,
        },
    )]);
    assert!(matches!(world.unit(units[0]).unwrap().order, Order::Idle));
}

#[test]
fn workshops_also_help_allies() {
    let mut world = world_of(
        &[1, 1, 2],
        &[(Role::MainBattleTank, 2), (Role::Engineer, 1)],
        |s| {
            s.supplies = 20_000;
        },
    );
    for (id, x, y) in [
        ("supply_centre", 12, 0),
        ("power_plant", 0, 14),
        ("vehicle_factory", 14, 14),
    ] {
        let at = near_base(&world, x, y);
        build(&mut world, id, at);
    }
    let at = near_base(&world, 26, 2);
    build(&mut world, "workshop", at);
    // Der Gegner beschießt die beiden, danach fahren sie zur Werkstatt des Verbündeten.
    let guests = with_role(&world, 1, Role::MainBattleTank);
    let full = |w: &World| {
        let mut left = guests.iter().filter_map(|id| w.unit(*id));
        left.all(|u| u.hit_points == w.rules().units[u.kind].hit_points)
    };
    send(&mut world, 1, (400, 100), true);
    run_until(&mut world, 4000, |w| !full(w));
    let (units, attack) = (guests.clone(), false);
    let to = at + metres(24, 24);
    world.step(&[by(1, Command::Move { units, to, attack })]);
    run_until(&mut world, 9000, full);
}

#[test]
fn mines_spare_allies_and_are_known_to_them() {
    let army = [(Role::MainBattleTank, 1), (Role::Engineer, 1)];
    let mut world = world_of(&[1, 1, 2], &army, |s| s.supplies = 20_000);
    let at = near_base(&world, 14, 0);
    build(&mut world, "barracks", at);
    let at = near_base(&world, 20, 16);
    let field = build(&mut world, "minefield", at);
    assert!(knows(&world, 1, field) && !knows(&world, 2, field));
    let left = world.structure(field).unwrap().mines.left;
    let guests = with_role(&world, 1, Role::MainBattleTank);
    for x in [-20, 20, -20] {
        let (units, to, attack) = (guests.clone(), at + metres(x, 0), false);
        world.step(&[by(1, Command::Move { units, to, attack })]);
        run_until(&mut world, 4000, |w| {
            matches!(w.unit(guests[0]).unwrap().order, Order::Idle)
        });
    }
    assert_eq!(world.structure(field).unwrap().mines.left, left);
}

#[test]
fn a_team_wins_together() {
    let mut world = world_of(&[1, 1, 2, 2], &[], |_| {});
    let sell_all = |world: &mut World, player: u8| {
        let own = world
            .structures()
            .iter()
            .filter(|s| s.owner == PlayerId(player));
        let sales: Vec<_> = own
            .map(|s| by(player, Command::Sell { structure: s.id }))
            .collect();
        world.step(&sales);
        run_until(world, 900, |w| !w.is_alive(PlayerId(player)));
    };
    assert_eq!(world.winner(), None);
    sell_all(&mut world, 0);
    assert_eq!(world.winner(), None);
    sell_all(&mut world, 2);
    assert_eq!(world.winner(), None);
    sell_all(&mut world, 3);
    assert_eq!(world.winner(), Some(PlayerId(1)));
    assert!(world.teams().are_allied(PlayerId(0), PlayerId(1)));
}

#[test]
fn supplies_can_be_given_to_allies_only() {
    let mut world = world_of(&[1, 1, 2], &[], |s| s.supplies = 1000);
    let supplies = |w: &World| [0, 1, 2].map(|p| w.player(PlayerId(p)).unwrap().supplies);
    let give = |to: u8, supplies: u32| {
        by(
            0,
            Command::Donate {
                to: PlayerId(to),
                supplies,
            },
        )
    };
    world.step(&[give(1, 300)]);
    assert_eq!(supplies(&world), [700, 1300, 1000]);
    assert!(
        world
            .events()
            .iter()
            .any(|e| matches!(e, Event::Donated { supplies: 300, .. }))
    );
    world.step(&[give(2, 100), give(0, 100), give(7, 100)]);
    assert_eq!(supplies(&world), [700, 1300, 1000]);
    world.step(&[give(1, 5000)]);
    assert_eq!(supplies(&world), [0, 2000, 1000]);
}

#[test]
fn eight_computers_fight_until_one_team_is_left() {
    let mut world = world_of(&[1, 2, 1, 2, 1, 2, 1, 2], &[], |s| {
        *s = Scenario {
            players: s.players.clone(),
            teams: s.teams.clone(),
            ..scenario()
        };
        set_count(s, Role::MainBattleTank, 1);
    });
    let mut computers: Vec<Computer> = (0..8)
        .map(|p| Computer::new(PlayerId(p), Difficulty::Hard, Focus::Armour))
        .collect();
    let mut fallen = Vec::new();
    while world.winner().is_none() && world.tick() < 30 * 60 * 60 {
        let commands: Vec<_> = computers
            .iter_mut()
            .flat_map(|c| c.commands(&world))
            .collect();
        world.step(&commands);
        for player in (0..8).map(PlayerId) {
            if !fallen.contains(&player) && !world.is_alive(player) {
                fallen.push(player);
            }
        }
    }
    assert!(world.winner().is_some(), "nach {} Ticks", world.tick());
    assert!(fallen.len() >= 4);
}

/// Bei mehreren Startplätzen steht das Tor der Zentrale zur Kartenmitte, auch nach Osten und Westen.
#[test]
fn the_first_gate_opens_towards_the_middle() {
    let world = world_of(&[0; 8], &[], |s| s.starts = (0..8).collect());
    let facing = |player| {
        let mut structures = world.structures().iter();
        let base = structures.find(|s| s.owner == PlayerId(player)).unwrap();
        base.facing
    };
    assert_eq!(
        [4, 5, 6, 7].map(facing),
        [Facing::South, Facing::North, Facing::East, Facing::West]
    );
}

/// Unter mehreren nahen Gegnern sucht der Computer nicht jedes Mal denselben aus.
#[test]
fn the_computer_does_not_always_pick_the_same_rival() {
    let mut visited = [false; 3];
    for seed in 1..=8 {
        let army = [(Role::MainBattleTank, 12)];
        let mut world = world_of(&[0, 0, 0], &army, |s| {
            s.starts = vec![0, 2, 3];
            s.seed = seed;
        });
        let mut computer = Computer::new(PlayerId(0), Difficulty::Medium, Focus::Armour);
        let starts = [1, 2].map(|p| world.player(PlayerId(p)).unwrap().start);
        for _ in 0..3 * 60 * rts_sim::TICKS_PER_SECOND {
            let commands = computer.commands(&world);
            world.step(&commands);
            let tanks = with_role(&world, 0, Role::MainBattleTank);
            let units = world.units().iter().filter(|u| tanks.contains(&u.id));
            let places: Vec<_> = units.map(|u| u.pos).collect();
            for (index, start) in starts.iter().enumerate() {
                let near = |at: &&rts_sim::Vec2| at.is_within(*start, Fx::from_num(120));
                visited[index + 1] |= places.iter().filter(near).count() >= 4;
            }
        }
        if visited[1] && visited[2] {
            return;
        }
    }
    panic!("besucht: {visited:?}");
}
