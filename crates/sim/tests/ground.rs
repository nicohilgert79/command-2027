// SPDX-License-Identifier: GPL-3.0-or-later
//! Vor- und Nachteile des Geländes.

mod common;

use std::sync::Arc;

use common::{FILES, by, knows, rules, run_until, scenario, units_of, with_role};
use rts_sim::ground::Footing;
use rts_sim::map::{Facing, Terrain};
use rts_sim::rules::{Armor, Mobility, Role, RuleFiles};
use rts_sim::scenario::Squad;
use rts_sim::world::{Event, Refusal};
use rts_sim::{Angle, Command, EntityId, Fx, Map, PlayerId, Rules, Vec2, World};

/// Karte aus offenem Boden, auf der die Spalten 20 bis 39 aus `middle` bestehen. Die Startplätze
/// liegen links und rechts davon.
fn striped(middle: char) -> Map {
    let middle = middle.to_string().repeat(20);
    let row = |left: &str, right: &str| format!("{left:.<20}{middle}{right:.>20}");
    let mut rows = vec![row("", ""); 24];
    rows[8] = row(".......1", "2.......");
    Map::from_text(&rows.join("\n")).unwrap()
}

/// Eine Partie auf dieser Karte, in der beide mit genau einer Einheit dieser Rolle beginnen.
fn duel(middle: char, role: Role) -> World {
    let mut scenario = scenario();
    scenario.army = vec![Squad { role, count: 1 }];
    World::new(Arc::new(rules()), striped(middle), &scenario).unwrap()
}

fn move_to(world: &mut World, player: u8, (x, y): (i32, i32), attack: bool) {
    let units = units_of(world, player);
    let to = Vec2::from_metres(x, y);
    world.step(&[by(player, Command::Move { units, to, attack })]);
}

fn arrives(world: &mut World, id: EntityId, (x, y): (i32, i32)) -> u32 {
    let at = Vec2::from_metres(x, y);
    // Plätze liegen auf den Mitten der Zellen.
    let is_there = |w: &World| w.unit(id).unwrap().pos.is_within(at, Fx::from_num(4));
    run_until(world, 6000, is_there)
}

/// Ticks für 60 m quer durch den Streifen aus diesem Gelände.
fn crossing(ground: char, role: Role) -> u32 {
    crossing_between(90, 150, ground, role)
}

fn crossing_between(from: i32, to: i32, ground: char, role: Role) -> u32 {
    let mut world = duel(ground, role);
    let unit = units_of(&world, 0)[0];
    move_to(&mut world, 0, (from, 60), false);
    arrives(&mut world, unit, (from, 60));
    move_to(&mut world, 0, (to, 60), false);
    arrives(&mut world, unit, (to, 60))
}

#[test]
fn ground_changes_the_pace() {
    let (road, plain, soft, forest) = (
        crossing('=', Role::SupplyTruck),
        crossing('.', Role::SupplyTruck),
        crossing(':', Role::SupplyTruck),
        crossing('f', Role::SupplyTruck),
    );
    assert!(
        road < plain && plain < soft && soft < forest,
        "{road}, {plain}, {soft}, {forest}"
    );
    // Weicher Boden macht Ketten weniger aus als Rädern.
    let tracks = [':', '.'].map(|g| crossing(g, Role::MainBattleTank));
    assert!(soft * tracks[1] > plain * tracks[0]);
    // Fluggeräte spüren nichts davon.
    assert_eq!(
        crossing('f', Role::AttackHelicopter),
        crossing('.', Role::AttackHelicopter)
    );
}

#[test]
fn trucks_take_the_road_when_it_is_faster() {
    // Unten herum führt eine Straße, der gerade Weg geht durch Sand.
    let mut rows = vec![":".repeat(60); 30];
    rows[4] = format!(":::.{}.:::", ":".repeat(52));
    for row in &mut rows[16..19] {
        *row = "=".repeat(60);
    }
    let map = Map::from_text(&rows.join("\n")).unwrap();
    let (from, to) = (Vec2::from_metres(14, 18), Vec2::from_metres(226, 18));
    let rules = rules();
    let costs = |id: &str| rules.units.iter().find(|u| u.id == id).unwrap().costs;
    let uses_road = |id: &str| {
        let mut path = map.find_path(from, to, &costs(id));
        path.push(from);
        let middles = path
            .windows(2)
            .map(|leg| (leg[0] + leg[1]) / Fx::from_num(2));
        middles
            .into_iter()
            .any(|m| map.terrain_at(m) == Terrain::Road)
    };
    assert!(uses_road("hemtt_a4"));
    assert!(!uses_road("us_rifle_squad"), "zu Fuß lohnt der Umweg nicht");
}

#[test]
fn hills_give_a_better_view() {
    let sees_far = |ground| {
        let mut world = duel(ground, Role::MainBattleTank);
        let unit = units_of(&world, 0)[0];
        move_to(&mut world, 0, (120, 60), false);
        arrives(&mut world, unit, (120, 60));
        // 88 m entfernt, die Sicht reicht sonst 80 m weit.
        world
            .view(PlayerId(0))
            .unwrap()
            .sees(Vec2::from_metres(208, 60))
    };
    assert!(sees_far('^') && !sees_far('.'));
}

#[test]
fn forests_hide_those_who_stay_silent() {
    let mut world = duel('f', Role::MainBattleTank);
    let (scout, hidden) = (units_of(&world, 0)[0], units_of(&world, 1)[0]);
    move_to(&mut world, 1, (138, 60), false);
    arrives(&mut world, hidden, (138, 60));
    // Im freien Feld wäre der Panzer aus knapp 70 m längst zu sehen.
    move_to(&mut world, 0, (70, 60), false);
    arrives(&mut world, scout, (70, 60));
    let place = world.unit(hidden).unwrap().pos;
    assert!(world.view(PlayerId(0)).unwrap().sees(place));
    assert!(world.unit(hidden).unwrap().hidden);
    assert!(!knows(&world, 0, hidden));
    // Er selbst sieht hinaus.
    assert!(knows(&world, 1, scout));

    // Sein erster Schuss verrät ihn.
    move_to(&mut world, 0, (78, 60), false);
    run_until(&mut world, 600, |w| knows(w, 0, hidden));
    let seen = world.unit(hidden).unwrap();
    assert!(
        !seen.hidden
            && !seen
                .pos
                .is_within(world.unit(scout).unwrap().pos, Fx::from_num(40))
    );
}

#[test]
fn hidden_units_are_found_from_close_by() {
    let mut world = duel('f', Role::Engineer);
    let (scout, hidden) = (units_of(&world, 0)[0], units_of(&world, 1)[0]);
    move_to(&mut world, 1, (140, 60), false);
    arrives(&mut world, hidden, (140, 60));
    move_to(&mut world, 0, (100, 60), false);
    arrives(&mut world, scout, (100, 60));
    assert!(!knows(&world, 0, hidden));
    move_to(&mut world, 0, (120, 60), false);
    arrives(&mut world, scout, (120, 60));
    assert!(knows(&world, 0, hidden));
}

/// Trefferpunkte, die ein Panzer nach drei Lenkwaffen eines Hubschraubers noch hat.
fn left_after_air_attack(ground: char) -> i32 {
    let mut scenario = scenario();
    let squad = |role| Squad { role, count: 1 };
    scenario.army = vec![squad(Role::MainBattleTank), squad(Role::AttackHelicopter)];
    let mut world = World::new(Arc::new(rules()), striped(ground), &scenario).unwrap();
    let target = with_role(&world, 1, Role::MainBattleTank)[0];
    let helicopter = with_role(&world, 0, Role::AttackHelicopter);
    let units = vec![target];
    let to = Vec2::from_metres(120, 60);
    let attack = false;
    world.step(&[by(1, Command::Move { units, to, attack })]);
    arrives(&mut world, target, (120, 60));
    common::find_and_attack(&mut world, 0, helicopter, target);
    let mut hits = 0;
    while hits < 3 {
        let before = world.unit(target).unwrap().hit_points;
        world.step(&[]);
        hits += u32::from(world.unit(target).unwrap().hit_points < before);
    }
    world.unit(target).unwrap().hit_points
}

#[test]
fn forests_shelter_tanks_from_the_air() {
    let (forest, open) = (left_after_air_attack('f'), left_after_air_attack('.'));
    assert!(forest > open + 120, "{forest} im Wald, {open} im Freien");
}

#[test]
fn towns_shelter_squads_but_not_vehicles() {
    let rules = rules();
    let map = striped('h');
    let town = Vec2::from_metres(120, 40);
    for unit in rules.units.iter().filter(|u| u.mobility != Mobility::Air) {
        let footing = unit.footing(&map, town);
        let shelter = footing.shelter;
        let is_squad = unit.armor == Armor::Infantry;
        assert_eq!(shelter.direct > 0 && shelter.blast > 0, is_squad);
        assert!(!footing.conceals, "{}", unit.id);
    }
    // In einem Haus bleibt niemand stehen, deshalb geht es einmal ganz durch die Ortschaft.
    let [tank, squad] = [Role::MainBattleTank, Role::Infantry]
        .map(|role| ['h', '.'].map(|ground| crossing_between(70, 170, ground, role)));
    // Ein Panzer muss durch die Wände, ein Trupp geht zwischen den Häusern hindurch.
    assert!(tank[0] * squad[1] > squad[0] * tank[1]);
}

/// Ein Hubschrauber schwebt, und eine Kompanie Panzer hält seitlich von ihm.
fn hovering_beside_tanks() -> (World, EntityId, Vec<EntityId>) {
    let squad = |role, count| Squad { role, count };
    let mut scenario = scenario();
    scenario.army = vec![
        squad(Role::MainBattleTank, 6),
        squad(Role::AttackHelicopter, 1),
    ];
    let mut world = World::new(Arc::new(rules()), striped('.'), &scenario).unwrap();
    let helicopter = with_role(&world, 0, Role::AttackHelicopter)[0];
    let tanks = with_role(&world, 1, Role::MainBattleTank);
    send(&mut world, 0, &[helicopter], (110, 40));
    send(&mut world, 1, &tanks, (130, 85));
    arrives(&mut world, helicopter, (110, 40));
    let aims = |w: &World| w.unit(helicopter).unwrap().gun.target.is_some();
    run_until(&mut world, 1800, aims);
    for _ in 0..60 {
        world.step(&[]);
    }
    (world, helicopter, tanks)
}

fn send(world: &mut World, player: u8, units: &[EntityId], (x, y): (i32, i32)) {
    let (units, to) = (units.to_vec(), Vec2::from_metres(x, y));
    let attack = false;
    world.step(&[by(player, Command::Move { units, to, attack })]);
}

#[test]
fn helicopters_face_what_they_shoot_at() {
    let (mut world, helicopter, tanks) = hovering_beside_tanks();
    let mut shots = 0;
    for tick in 0..900 {
        if tick == 400 {
            send(&mut world, 1, &tanks, (70, 60));
        }
        world.step(&[]);
        let is_own =
            |e: &Event| matches!(e, Event::Fired { shooter, .. } if *shooter == helicopter);
        if world.events().iter().any(is_own) {
            let unit = world.unit(helicopter).unwrap();
            let mut nose = unit.heading;
            let off = nose.turn_towards(unit.gun.direction, 0);
            assert!(off < Angle::from_degrees(6).0, "Tick {tick}: {off}");
            shots += 1;
        }
    }
    assert!(shots >= 4, "nur {shots} Schüsse");
}

#[test]
fn helicopters_leave_a_fight_when_told_to() {
    let (mut world, helicopter, _) = hovering_beside_tanks();
    // Fort vom Ziel: Die Nase muss herum, obwohl er noch darauf schießen könnte.
    send(&mut world, 0, &[helicopter], (110, 10));
    let ticks = arrives(&mut world, helicopter, (110, 10));
    assert!(ticks < 150, "{ticks} Ticks für 30 m");
}

#[test]
fn nobody_builds_on_top_of_houses() {
    let map = striped('h');
    let world = World::new(Arc::new(rules()), map, &scenario()).unwrap();
    let plant = rules()
        .structures
        .iter()
        .position(|s| s.id == "power_plant");
    let at = Vec2::from_metres(78, 60);
    let result = world.placement(PlayerId(0), plant.unwrap(), at, Facing::South);
    assert_eq!(result, Err(Refusal::Town));
}

#[test]
fn landmarks_belong_to_the_town() {
    for (symbol, terrain) in [
        ('R', Terrain::Town),
        ('T', Terrain::Town),
        ('P', Terrain::Road),
        ('g', Terrain::Ground),
    ] {
        let at = Vec2::from_metres(120, 40);
        assert_eq!(striped(symbol).terrain_at(at), terrain, "{symbol}");
    }
}

#[test]
fn footings_follow_the_data() {
    let rules = rules();
    let map = striped('f');
    let wood = Vec2::from_metres(120, 40);
    assert_eq!(map.terrain_at(wood), Terrain::Forest);
    for unit in &rules.units {
        let footing = unit.footing(&map, wood);
        if unit.mobility == Mobility::Air {
            assert_eq!(footing, Footing::PLAIN, "{}", unit.id);
            continue;
        }
        assert!(footing.pace < 100 && footing.shelter.air > 0 && footing.conceals);
        // Panzer sollen dort nicht mehr Granaten aushalten als im Freien.
        assert!(unit.armor == Armor::Infantry || footing.shelter.direct == 0);
    }
}

#[test]
fn broken_terrain_is_rejected() {
    for (from, to) in [
        ("terrain: Forest", "terrain: Road"),
        ("terrain: Forest", "terrain: Swamp"),
        ("Wheeled: 62", "Wheeled: 0"),
        ("Wheeled: 62", "Air: 62"),
        ("range: 8", "range: 30"),
        ("(air: 40)", "(air: 400)"),
    ] {
        let broken = FILES.terrain.replacen(from, to, 1);
        assert_ne!(broken, FILES.terrain, "{from} kommt nicht vor");
        let files = RuleFiles {
            terrain: &broken,
            ..FILES
        };
        assert!(Rules::from_ron(&files).is_err(), "{to}");
    }
}
