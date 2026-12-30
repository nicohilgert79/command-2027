// SPDX-License-Identifier: GPL-3.0-or-later
//! Auswertung: Kassenbuch, Bilanz je Typ, denkwürdige Augenblicke, Gefechte und Sprünge in der Wiederholung.

mod common;

use std::collections::BTreeMap;
use std::sync::Arc;

use common::{build, by, field_of, find_and_attack, rules, run_until, structure_kind, world_with};
use rts_sim::chronicle::INTERVAL;
use rts_sim::rules::Role;
use rts_sim::world::{Duel, Expense, Source, Thing};
use rts_sim::{
    Command, Deed, Difficulty, Game, Marks, Opponent, PlayerId, Setup, TICKS_PER_SECOND, World,
};

const ME: PlayerId = PlayerId(0);
const FOE: PlayerId = PlayerId(1);
const MINUTE: u32 = 60 * TICKS_PER_SECOND;

/// Zwei Computer gegeneinander, bis die Partie entschieden ist
fn match_of_computers() -> (Game, Marks) {
    let hard = Some(Opponent::from(Difficulty::Hard));
    let setup = Setup {
        scenario: common::scenario(),
        map: include_str!("../../../game/data/maps/flusstal.txt").into(),
        computers: vec![hard, hard],
    };
    let mut game = Game::new(Arc::new(rules()), setup).unwrap();
    let mut marks = Marks::default();
    while game.world().winner().is_none() && game.world().tick() < 40 * MINUTE {
        game.step(Vec::new());
        marks.note(&game);
    }
    (game, marks)
}

fn supplies_add_up(world: &World, player: PlayerId, begin: u32) {
    let state = world.player(player).unwrap();
    let ledger = &state.record.ledger;
    assert_eq!(
        begin + ledger.total_income() - ledger.total_spent(),
        state.supplies,
        "Kasse von Spieler {}",
        player.0
    );
}

#[test]
fn every_match_leaves_a_complete_account() {
    let (game, marks) = match_of_computers();
    let world = game.world();
    let begin = common::scenario().supplies;
    let records = [ME, FOE].map(|p| world.player(p).unwrap().record.clone());
    for (player, record) in [ME, FOE].into_iter().zip(&records) {
        supplies_add_up(world, player, begin);
        assert!(record.ledger.income()[Source::Depot as usize] > 0);
        assert!(record.ledger.spent()[Expense::Units as usize] > 0);
        let count = |counts: &BTreeMap<Thing, u32>, units: bool| -> u32 {
            let counts = counts.iter();
            let wanted = counts.filter(|(t, _)| matches!(t, Thing::Unit(_)) == units);
            wanted.map(|(_, n)| n).sum()
        };
        assert_eq!(count(&record.built, true), record.produced);
        assert_eq!(count(&record.lost, true), record.units_lost);
        assert_eq!(count(&record.lost, false), record.structures_lost);
        let duels: u32 = record.duels.values().sum();
        assert_eq!(duels, record.units_destroyed + record.structures_destroyed);
        let worth = record.duels.iter();
        let worth: u32 = worth.map(|(d, n)| d.what.cost(world.rules()) * n).sum();
        assert_eq!(worth, record.worth);
    }
    // Was der eine zerstört, hat der andere verloren.
    for (victor, loser) in [(0, 1), (1, 0)] {
        let mut destroyed: BTreeMap<Thing, u32> = BTreeMap::new();
        for (duel, count) in &records[victor].duels {
            assert_eq!(usize::from(duel.foe.0), loser);
            *destroyed.entry(duel.what).or_default() += count;
        }
        for (thing, count) in destroyed {
            assert!(records[loser].lost[&thing] >= count, "{thing:?}");
        }
    }

    let chronicle = game.chronicle();
    let history = chronicle.history(ME);
    assert_eq!(history.len() as u32, world.tick() / INTERVAL + 1);
    assert!(history.is_sorted_by_key(|s| (s.income, s.spent)));
    let moments = chronicle.moments();
    assert!(moments.is_sorted_by_key(|m| m.tick));
    let beaten = moments.iter().filter(|m| m.deed == Deed::Beaten);
    let winner = world
        .winner()
        .expect("nach 40 Minuten ist nichts entschieden");
    assert_eq!(beaten.clone().count(), 1);
    assert!(beaten.clone().all(|m| m.player != winner));
    let factory = structure_kind(world, "vehicle_factory");
    let first = |player| {
        let built = moments.iter().filter(move |m| m.player == player);
        built.filter(|m| m.deed == Deed::Built(factory)).count()
    };
    assert_eq!((first(ME), first(FOE)), (1, 1), "jedes erste Werk einmal");
    let battles = chronicle.battles(5);
    assert!(!battles.is_empty() && battles.len() <= 5);
    assert!(battles.iter().all(|b| b.begin <= b.end && b.worth() > 0));

    // Eine Wiederholung kommt vom nächsten Zwischenstand aus genau an dieselbe Stelle.
    let end = world.tick();
    let mut straight = game.replay().unwrap();
    let goal = end / 2;
    while straight.world().tick() < goal {
        assert!(straight.step(Vec::new()));
    }
    let mut jumped = marks.before(&game, goal).unwrap();
    assert!(jumped.is_replay() && jumped.end() == Some(end));
    assert!(goal - jumped.world().tick() < MINUTE);
    while jumped.world().tick() < goal {
        assert!(jumped.step(Vec::new()));
    }
    let hash = |game: &Game| game.world().state_hash();
    assert_eq!(hash(&jumped), hash(&straight));
    // Zurück geht es auch, und wer schon kurz davor ist, spielt einfach weiter.
    let back = marks.before(&jumped, goal / 2).unwrap();
    assert!(back.world().tick() <= goal / 2 && back.is_replay());
    let near = marks.before(&jumped, goal + 5).unwrap();
    assert_eq!(near.world().tick(), goal);
}

/// Die Befehle von Menschen stehen im Protokoll, und nur die ab dem Zwischenstand sind noch zu spielen.
#[test]
fn a_jump_replays_the_orders_that_follow() {
    let setup = Setup {
        scenario: common::scenario(),
        map: include_str!("../../../game/data/maps/flusstal.txt").into(),
        computers: vec![None, Some(Opponent::from(Difficulty::Easy))],
    };
    let mut game = Game::new(Arc::new(rules()), setup).unwrap();
    let mut marks = Marks::default();
    let tanks = common::with_role(game.world(), 0, Role::MainBattleTank);
    for tick in 0..3 * MINUTE {
        let order = tick.is_multiple_of(600).then(|| {
            let to = common::near_base(game.world(), 10 + tick as i32 / 600, 10);
            let (units, attack) = (tanks.clone(), false);
            by(0, Command::Move { units, to, attack })
        });
        game.step(order.into_iter().collect());
        marks.note(&game);
    }
    let mut jumped = marks.before(&game, 2 * MINUTE + 100).unwrap();
    while jumped.step(Vec::new()) {}
    assert_eq!(jumped.world().state_hash(), game.world().state_hash());
}

#[test]
fn cancelled_orders_leave_no_trace_in_the_account() {
    let mut world = world_with(|s| s.supplies = 9000);
    let at = common::near_base(&world, 9, 2);
    let barracks = build(&mut world, "barracks", at);
    let spent = |w: &World| w.player(ME).unwrap().record.ledger.spent().to_vec();
    let before = spent(&world);
    let kind = world.products(world.structure(barracks).unwrap()).next();
    let kind = kind.unwrap();
    let structure = barracks;
    world.step(&[by(0, Command::Produce { structure, kind })]);
    let cost = world.rules().units[kind].cost;
    assert_eq!(spent(&world)[0], before[0] + cost);
    let index = 0;
    world.step(&[by(0, Command::Cancel { structure, index })]);
    assert_eq!(spent(&world), before);
    world.step(&[by(0, Command::Sell { structure })]);
    let income = world.player(ME).unwrap().record.ledger.income().to_vec();
    assert!(income[Source::Sale as usize] > 0);
    supplies_add_up(&world, ME, 9000);
}

/// Gezählt wird, womit ein Spieler was zerstört hat.
#[test]
fn duels_name_both_sides() {
    let (mut world, units) = field_of(&[(Role::MainBattleTank, 200, 160)], |_| {});
    let foe = common::units_of(&world, 1)[0];
    let kinds = [units[0], foe].map(|id| Thing::Unit(world.unit(id).unwrap().kind));
    find_and_attack(&mut world, 0, units, foe);
    let is_over = |w: &World| w.units().iter().filter(|u| u.is_real()).count() < 2;
    run_until(&mut world, 6 * MINUTE, is_over);
    let record = |player: PlayerId| world.player(player).unwrap().record.clone();
    let (victor, loser) = if record(ME).units_destroyed > 0 {
        (ME, FOE)
    } else {
        (FOE, ME)
    };
    let what = kinds[usize::from(loser.0)];
    let duel = Duel {
        by: kinds[usize::from(victor.0)],
        foe: loser,
        what,
    };
    assert_eq!(record(victor).duels, BTreeMap::from([(duel, 1)]));
    assert_eq!(record(loser).lost, BTreeMap::from([(what, 1)]));
    assert_eq!(record(loser).lost_worth, what.cost(world.rules()));
}
