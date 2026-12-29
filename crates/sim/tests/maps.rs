// SPDX-License-Identifier: GPL-3.0-or-later
//! Die ausgelieferten Karten.

mod common;

use std::sync::Arc;

use common::*;
use rts_sim::map::Costs;
use rts_sim::num::Fx;
use rts_sim::world::CLAIM_RADIUS;
use rts_sim::{Map, Vec2, World};

fn shipped() -> Vec<(String, Map)> {
    let folder = concat!(env!("CARGO_MANIFEST_DIR"), "/../../game/data/maps");
    let files = std::fs::read_dir(folder)
        .unwrap()
        .map(|f| f.unwrap().path());
    let texts = files.map(|f| {
        (
            f.display().to_string(),
            std::fs::read_to_string(&f).unwrap(),
        )
    });
    let rules = rules();
    let maps: Vec<_> = texts
        .map(|(name, text)| {
            let mut map = Map::from_text(&text).unwrap();
            map.build_houses(&rules.houses).unwrap();
            (name, map)
        })
        .collect();
    assert!(maps.len() >= 4);
    maps
}

/// Länge des Wegs in Metern.
fn distance(map: &Map, from: Vec2, to: Vec2) -> Option<Fx> {
    let mut points = map.find_path(from, to, &Costs::PLAIN);
    let arrives = points[0].is_within(to, Fx::from_num(8));
    points.push(from);
    let legs = points.windows(2).map(|leg| (leg[0] - leg[1]).length());
    arrives.then(|| legs.fold(Fx::ZERO, |sum, leg| sum + leg))
}

/// Beide Seiten haben gleich weite Wege zu allen Lagern und Ölfeldern.
#[test]
fn maps_are_fair_and_connected() {
    for (name, map) in shipped() {
        let starts = map.starts();
        assert_eq!(starts.len(), 2, "{name}");
        assert!(distance(&map, starts[0], starts[1]).is_some(), "{name}");
        let ways = |start: Vec2, goals: &[Vec2]| {
            let all = goals.iter().map(|goal| distance(&map, start, *goal));
            let mut ways: Vec<Fx> = all.map(|way| way.expect(&name)).collect();
            ways.sort_unstable();
            ways
        };
        assert_eq!(map.oil_fields().len(), 6, "{name}");
        let rules = rules();
        let landmarks = |symbol: char| -> Vec<Vec2> {
            let all = map.landmarks().iter().filter(|(s, _)| *s == symbol);
            all.map(|(_, at)| *at).collect()
        };
        assert_eq!(map.landmarks().len(), 4, "{name}");
        let landmarks: Vec<Vec<Vec2>> = rules
            .landmarks
            .iter()
            .map(|l| landmarks(l.symbol))
            .collect();
        let landmarks = landmarks.iter().map(Vec::as_slice);
        for goals in [map.depots(), map.oil_fields()]
            .into_iter()
            .chain(landmarks)
        {
            for (a, b) in ways(starts[0], goals)
                .into_iter()
                .zip(ways(starts[1], goals))
            {
                assert!((a - b).abs() < 12, "{name}: {a} und {b} Meter");
            }
        }
    }
}

/// Lager, Zentralen und die Truppe des Szenarios finden überall Platz.
#[test]
fn matches_start_on_every_map() {
    let rules = Arc::new(rules());
    for (name, map) in shipped() {
        let scenario = scenario();
        let starts = map.starts().to_vec();
        let world = World::new(rules.clone(), map, &scenario);
        let world = world.unwrap_or_else(|error| panic!("{name}: {error}"));
        // Rund um jedes zivile Gebäude kommen Trupps heran, und niemand ist ausgesperrt.
        for landmark in world.landmarks() {
            for from in &starts {
                let goal = landmark.approach(*from);
                let end = world.map().find_path(*from, goal, &Costs::PLAIN)[0];
                assert!(
                    landmark.area.is_within(end, CLAIM_RADIUS),
                    "{name}: {end:?}"
                );
            }
        }
    }
}
