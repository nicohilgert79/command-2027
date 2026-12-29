// SPDX-License-Identifier: GPL-3.0-or-later
//! Die ausgelieferten Karten.

mod common;

use std::sync::Arc;

use common::*;
use rts_sim::map::Costs;
use rts_sim::rules::Faction;
use rts_sim::survey::survey;
use rts_sim::world::{CLAIM_RADIUS, MOST_PLAYERS};
use rts_sim::{Map, World};

fn shipped() -> Vec<(String, String)> {
    let folder = concat!(env!("CARGO_MANIFEST_DIR"), "/../../game/data/maps");
    let files = std::fs::read_dir(folder)
        .unwrap()
        .map(|f| f.unwrap().path());
    let read = |f: std::path::PathBuf| {
        let text = std::fs::read_to_string(&f).unwrap();
        (f.display().to_string(), text)
    };
    let maps: Vec<_> = files.map(read).collect();
    assert!(maps.len() >= 4);
    maps
}

/// Alles ist zu erreichen, und kein Startplatz hat es weiter als die anderen.
#[test]
fn maps_are_fair_and_connected() {
    let rules = rules();
    for (name, text) in shipped() {
        let survey = survey(&rules, &text, &scenario().base);
        assert_eq!(survey.remarks, [], "{name}");
        let map = Map::from_text(&text).unwrap();
        let starts = map.starts().len();
        assert!((2..=MOST_PLAYERS).contains(&starts), "{name}");
        assert!(map.oil_fields().len() >= starts, "{name}");
        assert!(map.depots().len() >= 2 * starts, "{name}");
        assert!(!map.landmarks().is_empty(), "{name}");
    }
}

/// Lager, Zentralen und die Truppe des Szenarios finden überall Platz.
#[test]
fn matches_start_on_every_map() {
    let rules = Arc::new(rules());
    for (name, text) in shipped() {
        let map = Map::from_text(&text).unwrap();
        let mut scenario = scenario();
        let starts = map.starts().to_vec();
        scenario.players = vec![Faction::Europe; starts.len()];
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
