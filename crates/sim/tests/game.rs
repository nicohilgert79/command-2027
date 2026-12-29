// SPDX-License-Identifier: GPL-3.0-or-later
//! Spielstände und Wiederholungen.

mod common;

use std::sync::Arc;

use common::{by, metres, rules, scenario, units_of};
use rts_sim::{Command, Difficulty, Game, PlayerCommand, Setup};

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
        loaded.history(rts_sim::PlayerId(1)),
        original.history(rts_sim::PlayerId(1))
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
