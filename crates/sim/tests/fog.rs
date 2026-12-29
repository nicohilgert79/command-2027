// SPDX-License-Identifier: GPL-3.0-or-later
//! Nebel des Krieges.

mod common;

use common::{by, knows, rules, run_until, set_count, units_of, with_role, world_with};
use rts_sim::map::Facing;
use rts_sim::rules::{Flight, Role, WeaponType};
use rts_sim::world::{Order, Refusal, View};
use rts_sim::{Command, Computer, Difficulty, EntityId, Focus, Fx, PlayerId, Vec2, World};

const ME: PlayerId = PlayerId(0);
const ENEMY: PlayerId = PlayerId(1);

fn world() -> World {
    world_with(|_| {})
}

/// Ohne Kampffahrzeuge, damit niemand dazwischenfunkt.
fn peaceful() -> World {
    world_with(|s| {
        set_count(s, Role::MainBattleTank, 0);
        set_count(s, Role::InfantryFightingVehicle, 0);
    })
}

fn view(world: &World) -> View<'_> {
    world.view(ME).unwrap()
}

fn base_of(world: &World, player: PlayerId) -> EntityId {
    let mut structures = world.structures().iter();
    structures.find(|s| s.owner == player).unwrap().id
}

fn move_to(world: &mut World, player: u8, units: &[EntityId], to: Vec2) {
    let (units, attack) = (units.to_vec(), false);
    world.step(&[by(player, Command::Move { units, to, attack })]);
}

/// Wartet, bis alle Fahrzeuge des Spielers angekommen sind.
fn settle(world: &mut World, player: PlayerId) {
    run_until(world, 3000, |w| {
        let mut units = w.units().iter().filter(|u| u.owner == player);
        units.all(|u| matches!(u.order, Order::Idle))
    });
}

#[test]
fn at_the_start_only_the_own_corner_is_known() {
    let world = world();
    let view = view(&world);
    assert_eq!(view.units().count(), units_of(&world, 0).len());
    assert!(view.units().all(|u| u.owner == ME));
    assert!(view.structures().all(|s| s.owner == ME));
    assert_eq!(view.depots().len(), 2, "die beiden Lager bei der Basis");
    let starts = world.map().starts();
    assert!(view.sees(starts[0]) && view.has_explored(starts[0]));
    assert!(!view.sees(starts[1]) && !view.has_explored(starts[1]));
    assert!(world.view(PlayerId(2)).is_none());
}

#[test]
fn explored_ground_stays_known_but_out_of_sight() {
    let mut world = world();
    let scout = [with_role(&world, 0, Role::InfantryFightingVehicle)[0]];
    let (home, far) = (world.map().starts()[0], world.map().centre());
    move_to(&mut world, 0, &scout, far);
    settle(&mut world, ME);
    assert!(view(&world).sees(far));
    move_to(&mut world, 0, &scout, home);
    settle(&mut world, ME);
    assert!(!view(&world).sees(far) && view(&world).has_explored(far));
}

#[test]
fn unseen_targets_cannot_be_attacked() {
    let mut world = world();
    let targets = [units_of(&world, 1)[0], base_of(&world, ENEMY)];
    for target in targets {
        let units = units_of(&world, 0);
        world.step(&[by(0, Command::Attack { units, target })]);
        assert!(world.units().iter().all(|u| matches!(u.order, Order::Idle)));
    }
}

#[test]
fn a_target_out_of_sight_is_searched_where_it_was_last_seen() {
    let mut world = world_with(|s| {
        set_count(s, Role::MainBattleTank, 1);
        set_count(s, Role::InfantryFightingVehicle, 0);
    });
    let spotter = with_role(&world, 0, Role::Engineer);
    let hunter = with_role(&world, 0, Role::MainBattleTank);
    let target = with_role(&world, 1, Role::Engineer)[0];
    let (home, middle) = (world.map().starts()[0], world.map().centre());
    move_to(&mut world, 1, &[target], middle);
    settle(&mut world, ENEMY);
    move_to(&mut world, 0, &spotter, middle);
    run_until(&mut world, 1800, |w| knows(w, 0, target));

    let units = hunter.clone();
    world.step(&[by(0, Command::Attack { units, target })]);
    move_to(&mut world, 0, &spotter, home);
    let order = |w: &World| w.unit(hunter[0]).unwrap().order.clone();
    assert!(matches!(order(&world), Order::Attack { .. }));
    run_until(&mut world, 300, |w| !knows(w, 0, target));
    world.step(&[]);
    assert!(matches!(order(&world), Order::Move { attack: true, .. }));
    run_until(&mut world, 1800, |w| w.unit(target).is_none());
}

#[test]
fn buildings_are_remembered_as_last_seen() {
    let mut world = peaceful();
    let scout = with_role(&world, 0, Role::Engineer);
    let base = base_of(&world, ENEMY);
    let place = world.structure(base).unwrap().area.centre();
    let home = world.map().starts()[0];

    // Der Gegner hat noch ein zweites Gebäude, sonst wäre er ohne Basis überall sichtbar.
    let kind = world.rules().find_structure("supply_centre").unwrap();
    let units = with_role(&world, 1, Role::Engineer);
    let at = place + Vec2::from_metres(-36, 0);
    world.step(&[by(
        1,
        Command::Build {
            units,
            kind,
            at,
            facing: Facing::South,
        },
    )]);
    assert_eq!(world.structures().len(), 3);

    move_to(&mut world, 0, &scout, place);
    run_until(&mut world, 3600, |w| knows(w, 0, base));
    let (structure, to) = (base, home);
    world.step(&[by(1, Command::Rally { structure, to })]);
    let known = view(&world).structure(base).unwrap();
    assert!(known.rally.is_none(), "der Sammelpunkt bleibt geheim");

    move_to(&mut world, 0, &scout, home);
    settle(&mut world, ME);
    assert!(!view(&world).sees(place) && knows(&world, 0, base));
    // Vom Verkauf merkt niemand etwas, bis wieder jemand hinsieht.
    world.step(&[by(1, Command::Sell { structure: base })]);
    assert!(world.structure(base).is_none() && knows(&world, 0, base));
    move_to(&mut world, 0, &scout, place);
    run_until(&mut world, 3600, |w| !knows(w, 0, base));
}

#[test]
fn placement_neither_reveals_nor_ignores_what_is_hidden() {
    let mut world = peaceful();
    let kind = world.rules().find_structure("supply_centre").unwrap();
    let start = world.map().starts()[1];
    let refusal = |w: &World, at| w.placement(ME, kind, at, Facing::South).err();
    assert_eq!(refusal(&world, start), Some(Refusal::Unexplored));

    // Einen Platz erkunden und wieder verlassen
    let engineer = with_role(&world, 0, Role::Engineer);
    let place = Vec2::from_metres(196, 128);
    move_to(&mut world, 0, &engineer, place);
    settle(&mut world, ME);
    let home = world.map().starts()[0];
    move_to(&mut world, 0, &engineer, home);
    settle(&mut world, ME);
    assert_eq!(refusal(&world, place), None);

    // Der Gegner baut dort. Das zeigt sich erst vor Ort, und es kostet nichts.
    let builders = with_role(&world, 1, Role::Engineer);
    move_to(&mut world, 1, &builders, place + Vec2::from_metres(0, 30));
    settle(&mut world, ENEMY);
    let order = |units, at| Command::Build {
        units,
        kind,
        at,
        facing: Facing::South,
    };
    world.step(&[by(1, order(builders.clone(), place))]);
    assert_eq!(world.structures().len(), 3, "der Gegner darf dort bauen");
    assert_eq!(refusal(&world, place), None);
    let before = world.player(ME).unwrap().supplies;
    world.step(&[by(0, order(engineer.clone(), place))]);
    assert_eq!(world.structures().len(), 3);
    assert_eq!(world.player(ME).unwrap().supplies, before);
    assert!(matches!(
        world.unit(engineer[0]).unwrap().order,
        Order::Move { .. }
    ));
    run_until(&mut world, 3000, |w| {
        refusal(w, place) == Some(Refusal::NearBuilding)
    });
}

#[test]
fn trucks_learn_on_the_spot_that_a_depot_is_gone() {
    let mut world = world_with(|s| {
        s.depot_boxes = 8;
        set_count(s, Role::MainBattleTank, 0);
        set_count(s, Role::InfantryFightingVehicle, 0);
    });
    let kind = world.rules().find_structure("supply_centre").unwrap();
    let hidden = world.depots().iter().max_by_key(|d| {
        let distance = d.area.centre() - world.map().starts()[0];
        distance.length()
    });
    let hidden = hidden.unwrap().id;
    let units = with_role(&world, 0, Role::Engineer);
    let at = world.map().starts()[0] + Vec2::from_metres(36, 0);
    world.step(&[by(
        0,
        Command::Build {
            units,
            kind,
            at,
            facing: Facing::South,
        },
    )]);
    run_until(&mut world, 1500, |w| {
        !with_role(w, 0, Role::SupplyTruck).is_empty()
    });
    let units = with_role(&world, 0, Role::SupplyTruck);
    let truck = units[0];
    let order = |w: &World| w.unit(truck).unwrap().order.clone();
    // Unentdeckte Lager lassen sich nicht anfahren.
    world.step(&[by(0, Command::Supply { units, at: hidden })]);
    assert!(!matches!(order(&world), Order::Supply { depot, .. } if depot == hidden));
    // Sind die bekannten leer, wartet er, statt die übrigen von selbst zu finden.
    run_until(&mut world, 9000, |w| {
        view(w).depots().is_empty() && matches!(order(w), Order::Idle)
    });
    assert_eq!(world.depots().len(), 4);
}

#[test]
fn a_player_without_buildings_cannot_hide() {
    let mut world = world();
    let enemies = units_of(&world, 1);
    assert!(enemies.iter().all(|id| !knows(&world, 0, *id)));
    let structure = base_of(&world, ENEMY);
    world.step(&[by(1, Command::Sell { structure })]);
    assert!(enemies.iter().all(|id| knows(&world, 0, *id)));
    assert!(!knows(&world, 1, units_of(&world, 0)[0]));
}

/// Sonst stünde man unter Beschuss, ohne dass ein Verteidiger den Schützen sieht.
#[test]
fn buildings_see_everyone_who_can_shoot_at_them() {
    let rules = rules();
    // Schläge aus der Ferne kommen von außerhalb der Karte.
    let weapons = rules.units.iter().filter_map(|u| u.weapon);
    let weapons = weapons.map(|w| &rules.weapons[w]);
    // Gegen Artillerie und Drohnen hilft nur Aufklärung, gegen Flugabwehrwaffen muss sich kein Gebäude
    // wehren.
    let relies_on_others = |w: &WeaponType| w.flight == Flight::Ballistic || w.is_drone;
    let direct = weapons.filter(|w| !relies_on_others(w) && w.can_hit(false));
    let range = direct.map(|w| w.range).max().unwrap();
    // Pipelines sind viel zu lang, um sie zu bewachen.
    for structure in rules.structures.iter().filter(|s| s.form.is_building()) {
        let (width, depth) = structure.size;
        let corner = Vec2::from_metres(width * 2, depth * 2).length();
        let sight = Fx::from_num(structure.sight * rts_sim::map::CELL_SIZE);
        assert!(sight >= range + corner, "{}", structure.id);
    }
}

#[test]
fn computer_decides_without_knowing_what_is_hidden() {
    for level in [Difficulty::Hard, Difficulty::Elite] {
        decides_the_same_whatever_is_hidden(level);
    }
}

fn decides_the_same_whatever_is_hidden(level: Difficulty) {
    let mut worlds = [world(), world()];
    let mut computers = [(); 2].map(|()| Computer::new(ME, level, Focus::Armour));
    // In der zweiten Welt fährt der Gegner im Verborgenen umher.
    let units = units_of(&worlds[1], 1);
    let (to, attack) = (Vec2::from_metres(360, 20), false);
    worlds[1].step(&[by(1, Command::Move { units, to, attack })]);
    worlds[0].step(&[]);
    let mut orders = 0;
    for _ in 0..100 * rts_sim::TICKS_PER_SECOND {
        let commands: Vec<_> = (0..2).map(|i| computers[i].commands(&worlds[i])).collect();
        assert_eq!(commands[0], commands[1], "Tick {}", worlds[0].tick());
        orders += commands[0].len();
        for (world, commands) in worlds.iter_mut().zip(&commands) {
            world.step(commands);
        }
    }
    assert!(orders > 10);
    let [a, b] = worlds.map(|w| w.units().iter().map(|u| u.pos).collect::<Vec<_>>());
    assert_ne!(a, b);
}

#[test]
fn computer_scouts_for_more_depots() {
    let mut world = world_with(|s| s.depot_boxes = 70);
    let mut computer = Computer::new(ME, Difficulty::Easy, Focus::Armour);
    let limit = 6 * 60 * rts_sim::TICKS_PER_SECOND;
    let mut discovered = 0;
    for _ in 0..limit {
        let commands = computer.commands(&world);
        world.step(&commands);
        let places = world.map().depots().iter().map(|(at, _)| at);
        let is_far = |at: &&Vec2| !at.is_within(world.map().starts()[0], Fx::from_num(120));
        let depots = places.filter(is_far);
        discovered = depots.filter(|at| view(&world).has_explored(**at)).count();
    }
    assert!(discovered >= 1);
}

#[test]
fn computer_finds_a_relocated_base() {
    let mut world = world();
    let units = with_role(&world, 0, Role::Engineer);
    let site = Vec2::from_metres(184, 124);
    move_to(&mut world, 0, &units, site);
    settle(&mut world, ME);
    let kind = world.rules().find_structure("supply_centre").unwrap();
    let at = site;
    world.step(&[by(
        0,
        Command::Build {
            units,
            kind,
            at,
            facing: Facing::South,
        },
    )]);
    run_until(&mut world, 1500, |w| {
        w.structures().iter().all(|s| s.is_complete(w.rules()))
    });
    let structure = base_of(&world, ME);
    world.step(&[by(0, Command::Sell { structure })]);
    assert_eq!(world.structures().len(), 2);

    let mut computer = Computer::new(ENEMY, Difficulty::Medium, Focus::Armour);
    for _ in 0..15 * 60 * rts_sim::TICKS_PER_SECOND {
        let commands = computer.commands(&world);
        world.step(&commands);
        if world.winner() == Some(ENEMY) {
            return;
        }
    }
    panic!("das versteckte Nachschubzentrum wurde nie gefunden");
}
