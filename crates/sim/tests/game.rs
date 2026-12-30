// SPDX-License-Identifier: GPL-3.0-or-later
//! Spielstände und Wiederholungen.

mod common;

use std::sync::Arc;

use common::{by, metres, rules, scenario, units_of};
use rts_sim::map::Facing;
use rts_sim::world::Task;
use rts_sim::{
    Change, Command, Difficulty, EntityId, Fx, Game, Opponent, PlayerCommand, PlayerId, Setup,
    Turn, Vec2,
};

const MAP: &str = include_str!("../../../game/data/maps/kleinstadt.txt");

/// Ein Mensch gegen den Computer
fn game() -> Game {
    let setup = Setup {
        scenario: scenario(),
        map: MAP.into(),
        computers: vec![None, Some(Difficulty::Hard.into())],
    };
    Game::new(Arc::new(rules()), setup).unwrap()
}

/// Der Mensch schickt alle halbe Minute alles, was er hat, woandershin.
fn orders(game: &Game) -> Vec<PlayerCommand> {
    let tick = game.world().tick() as i32;
    if tick % 900 != 100 {
        return Vec::new();
    }
    let units = units_of(game.world(), 0);
    let to = metres(200 + tick / 30, 300 - tick / 40);
    vec![by(
        0,
        Command::Move {
            units,
            to,
            attack: true,
        },
    )]
}

fn play(game: &mut Game, ticks: u32) {
    for _ in 0..ticks {
        let orders = orders(game);
        assert!(game.step(orders));
    }
}

#[test]
fn a_loaded_game_goes_on_exactly_like_the_original() {
    let mut original = game();
    play(&mut original, 7000);
    let bytes = original.save().unwrap();
    let mut loaded = Game::load(Arc::new(rules()), &bytes).unwrap();
    assert_eq!(loaded.world().state_hash(), original.world().state_hash());
    for _ in 0..30 {
        play(&mut original, 100);
        play(&mut loaded, 100);
        assert_eq!(loaded.world().state_hash(), original.world().state_hash());
    }
    assert_eq!(
        loaded.chronicle().history(rts_sim::PlayerId(1)),
        original.chronicle().history(rts_sim::PlayerId(1))
    );
}

#[test]
fn a_replay_ends_where_the_match_did() {
    let mut original = game();
    play(&mut original, 3000);
    let mut original = Game::load(Arc::new(rules()), &original.save().unwrap()).unwrap();
    play(&mut original, 2000);
    let mut replay = original.replay().unwrap();
    assert_eq!((replay.world().tick(), replay.end()), (0, Some(5000)));
    // Fremde Befehle ändern nichts.
    while replay.step(vec![by(
        0,
        Command::Stop {
            units: units_of(original.world(), 0),
        },
    )]) {}
    assert_eq!(replay.world().tick(), 5000);
    assert_eq!(replay.world().state_hash(), original.world().state_hash());
}

#[test]
fn broken_or_foreign_files_are_refused() {
    let bytes = game().save().unwrap();
    let load = |bytes: &[u8]| {
        Game::load(Arc::new(rules()), bytes)
            .map(|_| ())
            .unwrap_err()
            .0
    };
    assert!(load(b"").contains("beschädigt"));
    assert!(load(b"Das hier ist ein ganz anderer Text.").contains("kein Spielstand"));
    assert!(load(&bytes[..bytes.len() - 5]).contains("beschädigt"));
    let mut changed = bytes.clone();
    *changed.last_mut().unwrap() ^= 1;
    assert!(load(&changed).contains("beschädigt"));
    let mut other = rules();
    other.checksum += 1;
    let error = Game::load(Arc::new(other), &bytes)
        .map(|_| ())
        .unwrap_err()
        .0;
    assert!(error.contains("anderen Version"));
}

#[test]
fn a_computer_can_take_over_and_hand_back() {
    let mut original = game();
    play(&mut original, 600);
    let opponent = Some(Opponent::from(Difficulty::Hard));
    let change = |opponent| Turn {
        commands: Vec::new(),
        changes: vec![Change::Computer(PlayerId(0), opponent)],
    };
    assert_eq!(original.level(PlayerId(0)), None);
    original.play(change(opponent));
    assert_eq!(original.level(PlayerId(0)), Some(Difficulty::Hard));
    let before = original.world().structures().len();
    play(&mut original, 1800);
    assert!(original.world().structures().len() > before, "er baut");
    original.play(change(None));
    assert_eq!(original.level(PlayerId(0)), None);
    play(&mut original, 300);
    // Wer nicht mitspielt, bekommt auch keinen Computer.
    original.play(Turn {
        commands: Vec::new(),
        changes: vec![Change::Computer(PlayerId(9), opponent)],
    });
    let mut replay = original.replay().unwrap();
    while replay.step(Vec::new()) {}
    assert_eq!(replay.world().state_hash(), original.world().state_hash());
}

/// Aus dem Netz kann alles kommen. Nichts davon darf die Partie anhalten.
#[test]
fn nonsense_does_no_harm() {
    let mut game = game();
    let ids: Vec<EntityId> = game.world().units().iter().map(|u| u.id).collect();
    let far = [
        Fx::MIN,
        Fx::MAX,
        Fx::ZERO,
        Fx::from_num(-1),
        Fx::from_num(-999),
        Fx::from_num(1200),
        Fx::from_num(1 << 20),
    ];
    let places = far
        .iter()
        .flat_map(|x| far.iter().map(|y| Vec2::new(*x, *y)));
    let places: Vec<Vec2> = places.collect();
    let units = [ids, vec![EntityId(u32::MAX); 50], Vec::new()].concat();
    for (i, at) in places.into_iter().enumerate() {
        let (units, structure) = (units.clone(), EntityId(u32::MAX - 1));
        let kind = [usize::MAX, 0, 3][i % 3];
        let to = at;
        for command in [
            Command::Move {
                units: units.clone(),
                to,
                attack: true,
            },
            Command::Bombard {
                units: units.clone(),
                at,
            },
            Command::Patrol {
                units: units.clone(),
                to,
                more: i % 2 == 0,
            },
            Command::Build {
                units: units.clone(),
                kind,
                at,
                facing: Facing::North,
            },
            Command::Fortify {
                units: units.clone(),
                kind,
                from: Vec2::default(),
                to,
            },
            Command::Append {
                units: units.clone(),
                task: Task::Move { to, attack: false },
            },
            Command::Escort {
                units: units.clone(),
                target: structure,
            },
            Command::Board {
                units: units.clone(),
                carrier: structure,
            },
            Command::Supply {
                units,
                at: structure,
            },
            Command::Produce { structure, kind },
            Command::Cancel {
                structure,
                index: usize::MAX,
            },
            Command::Rally { structure, to },
            Command::Extend {
                structure,
                annex: usize::MAX,
            },
            Command::Research {
                upgrade: usize::MAX,
            },
            Command::Develop {
                structure,
                project: usize::MAX,
            },
            Command::Donate {
                to: PlayerId(200),
                supplies: u32::MAX,
            },
            Command::Donate {
                to: PlayerId(0),
                supplies: u32::MAX,
            },
            Command::Strike {
                weapon: usize::MAX,
                at,
            },
        ] {
            game.step(vec![by(0, command.clone()), by(77, command)]);
        }
    }
    play(&mut game, 60);
}
