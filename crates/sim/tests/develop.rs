// SPDX-License-Identifier: GPL-3.0-or-later
//! Forschung an Gebäuden: Preis, Dauer, Abbruch und Wirkung.

mod common;

use std::sync::Arc;

use common::{FILES, build, by, near_base, run_until, scenario, with_role};
use rts_sim::rules::{Faction, Role, RuleFiles};
use rts_sim::scenario::Squad;
use rts_sim::{Command, EntityId, Event, Map, PlayerId, Rules, World};

const ME: PlayerId = PlayerId(0);
const MAP: &str = include_str!("../../../game/data/maps/flusstal.txt");

/// Zwei erdachte Forschungen, damit die Tests nicht an den Werten der Spieldaten hängen.
fn projects(first: &str, cost: u32) -> String {
    let nations = ["Usa", "Europe", "China", "Russia", "Ukraine"];
    let reality = r#"(status: InService, armament: "Prüfgerät", source: "https://example.org")"#;
    let gear = nations.map(|n| format!(r#"{n}: (name: "Prüfgerät", reality: {reality})"#));
    let gear = gear.join(", ");
    format!(
        r#"[
        (id: "{first}", name: "Westen", text: "Prüfung", structure: "supply_centre", cost: {cost},
         time_s: 20, boosts: [([SupplyTruck, Engineer], (armor: 20))], gear: {{{gear}}}),
        (id: "nets", name: "Netze", text: "Prüfung", structure: "supply_centre", cost: 500,
         time_s: 10, conceals: [MainBattleTank], gear: {{{gear}}}),
    ]"#
    )
}

fn load(text: &str) -> Result<Rules, String> {
    let files = RuleFiles {
        projects: text,
        ..FILES
    };
    Rules::from_ron(&files).map_err(|e| e.to_string())
}

/// Eine Basis mit Strom und fertigem Nachschubzentrum
fn base() -> (World, EntityId) {
    let mut scenario = scenario();
    scenario.players = vec![Faction::Ukraine, Faction::Russia];
    scenario.supplies = 20_000;
    let army = [Role::Engineer, Role::MainBattleTank];
    scenario.army = army.map(|role| Squad { role, count: 1 }).to_vec();
    let rules = Arc::new(load(&projects("vests", 900)).unwrap());
    let mut world = World::new(rules, Map::from_text(MAP).unwrap(), &scenario).unwrap();
    let at = near_base(&world, 9, 0);
    let centre = build(&mut world, "supply_centre", at);
    let at = near_base(&world, -9, 0);
    build(&mut world, "power_plant", at);
    (world, centre)
}

fn supplies(world: &World) -> u32 {
    world.player(ME).unwrap().supplies
}

fn develop(world: &mut World, structure: EntityId, project: usize) {
    world.step(&[by(0, Command::Develop { structure, project })]);
}

#[test]
fn a_project_costs_supplies_and_takes_its_time() {
    let (mut world, centre) = base();
    let before = supplies(&world);
    develop(&mut world, centre, 0);
    assert_eq!(supplies(&world), before - 900);
    let study = world.structure(centre).unwrap().study.unwrap();
    assert_eq!(study.project, 0);
    // Eine nach der anderen, und keine zweimal
    assert!(!world.can_develop(ME, centre, 1) && !world.can_develop(ME, centre, 0));
    let done = Event::Developed {
        player: ME,
        project: 0,
    };
    let ticks = run_until(&mut world, 700, |w| w.events().contains(&done));
    assert!((590..=600).contains(&ticks), "{ticks} Ticks");
    assert!(world.structure(centre).unwrap().study.is_none());
    assert!(world.player(ME).unwrap().projects.contains(&0));
    assert!(!world.can_develop(ME, centre, 0) && world.can_develop(ME, centre, 1));
}

#[test]
fn abandoning_returns_the_full_price() {
    let (mut world, centre) = base();
    let before = supplies(&world);
    develop(&mut world, centre, 0);
    world.step(&[by(0, Command::Abandon { structure: centre })]);
    assert_eq!(supplies(&world), before);
    assert!(world.can_develop(ME, centre, 0));
    // Wer das Gebäude verkauft, bekommt die laufende Forschung ebenfalls erstattet.
    let worth = world.structure(centre).unwrap().refund(world.rules());
    develop(&mut world, centre, 0);
    let more = world.structure(centre).unwrap().refund(world.rules());
    assert_eq!(more, worth + 900);
}

#[test]
fn only_the_owner_develops_and_only_where_it_belongs() {
    let (mut world, centre) = base();
    assert!(!world.can_develop(PlayerId(1), centre, 0));
    let headquarters = world.structures()[0].id;
    assert!(!world.can_develop(ME, headquarters, 0));
    let before = supplies(&world);
    develop(&mut world, headquarters, 0);
    develop(&mut world, centre, 99);
    assert_eq!(supplies(&world), before);
}

#[test]
fn nets_hide_whoever_stands_still() {
    let (mut world, centre) = base();
    let tank = with_role(&world, 0, Role::MainBattleTank)[0];
    assert!(!world.unit(tank).unwrap().hidden);
    develop(&mut world, centre, 1);
    run_until(&mut world, 900, |w| w.unit(tank).unwrap().hidden);
    assert!(world.player(ME).unwrap().projects.contains(&1));
    let (units, to, attack) = (vec![tank], near_base(&world, 14, 6), false);
    world.step(&[by(0, Command::Move { units, to, attack })]);
    run_until(&mut world, 60, |w| !w.unit(tank).unwrap().hidden);
}

#[test]
fn faulty_projects_are_rejected() {
    let good = projects("vests", 900);
    assert!(load(&good).is_ok());
    let twice = load(&projects("nets", 900)).unwrap_err();
    assert!(twice.contains("doppelt"), "{twice}");
    assert!(load(&projects("vests", 0)).is_err());
    let lost = load(&good.replace("structure: \"supply_centre\"", "structure: \"circus\""));
    assert!(lost.unwrap_err().contains("circus"));
    let idle = load(&good.replace("conceals: [MainBattleTank], ", ""));
    assert!(idle.unwrap_err().contains("bewirkt nichts"));
    // Wem der Beleg fehlt, dem fehlt auch die Forschung.
    let nation = r#"Usa: (name: "Prüfgerät", reality: (status: InService, armament: "Prüfgerät", source: "https://example.org")), "#;
    let rules = load(&good.replace(nation, "")).unwrap();
    assert!(rules.projects[0].gear(Faction::Usa).is_none());
    assert!(rules.projects[0].gear(Faction::China).is_some());
    let unsourced = load(&good.replace("https://example.org", "irgendwo"));
    assert!(unsourced.is_err());
}
