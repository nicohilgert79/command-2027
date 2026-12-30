// SPDX-License-Identifier: GPL-3.0-or-later
//! Flugzeuge und ihr Fliegerhorst: Start, Angriff, Heimkehr, Beladen und Verluste.

mod common;

use common::{by, knows, metres, run_until, units_of};
use rts_sim::map::Facing;
use rts_sim::rules::{Faction, Role};
use rts_sim::world::{Habit, Order, Stage};
use rts_sim::{Command, EntityId, Event, Fx, PlayerId, TICKS_PER_SECOND, Vec2, World};

const ME: PlayerId = PlayerId(0);
const MINUTE: u32 = 60 * TICKS_PER_SECOND;

/// Leeres Feld von 320 mal 240 Metern. Beide Spieler beginnen mit einem Fliegerhorst, der erste mit
/// diesen Flugzeugen darauf, und jeder mit den Einheiten in `army`.
fn field(jets: &[Role], army: &[(Role, u32)]) -> (World, EntityId, Vec<EntityId>) {
    let mut world = common::field_in(
        &[],
        |rows| {
            rows[5].replace_range(5..6, ".");
            rows[14].replace_range(14..15, "1");
            rows[54].replace_range(74..75, ".");
            rows[44].replace_range(62..63, "2");
        },
        |s| {
            s.players = vec![Faction::Europe, Faction::Russia];
            s.base = "airbase".into();
            s.supplies = 60_000;
            let squads = army.iter();
            s.army = squads
                .map(|&(role, count)| rts_sim::scenario::Squad { role, count })
                .collect();
        },
    )
    .0;
    let base = base_of(&world, 0);
    let before = units_of(&world, 0);
    for role in jets {
        order(&mut world, base, *role);
    }
    let wanted = jets.len();
    run_until(&mut world, 10 * MINUTE, |w| {
        w.wings_of(base).count() == wanted
    });
    let mut ids = units_of(&world, 0);
    ids.retain(|id| !before.contains(id));
    (world, base, ids)
}

fn base_of(world: &World, player: u8) -> EntityId {
    let mut structures = world.structures().iter();
    let own = structures.find(|s| s.owner == PlayerId(player));
    own.unwrap().id
}

fn order(world: &mut World, structure: EntityId, role: Role) {
    let faction = world.player(world.structure(structure).unwrap().owner);
    let kind = world.rules().find(faction.unwrap().faction, role).unwrap();
    let owner = world.structure(structure).unwrap().owner.0;
    world.step(&[by(owner, Command::Produce { structure, kind })]);
}

fn stage(world: &World, jet: EntityId) -> Stage {
    world.unit(jet).unwrap().wing.as_ref().unwrap().stage
}

fn ammo(world: &World, jet: EntityId) -> u32 {
    world.unit(jet).unwrap().wing.as_ref().unwrap().ammo
}

fn payload(world: &World, jet: EntityId) -> u32 {
    let kind = &world.rules().units[world.unit(jet).unwrap().kind];
    kind.sortie.unwrap().payload
}

fn go(world: &mut World, jets: &[EntityId], to: Vec2, attack: bool) {
    let units = jets.to_vec();
    world.step(&[by(0, Command::Move { units, to, attack })]);
}

fn supplies(world: &World) -> u32 {
    world.player(ME).unwrap().supplies
}

/// Fliegt hin, bis das Gebäude des Gegners entdeckt ist.
fn find_enemy(world: &mut World, scout: EntityId) -> EntityId {
    let foe = base_of(world, 1);
    let to = world.structure(foe).unwrap().area.centre();
    go(world, &[scout], to, false);
    run_until(world, MINUTE, |w| knows(w, 0, foe));
    foe
}

#[test]
fn a_base_holds_as_many_planes_as_it_has_stands() {
    let jets = [
        Role::Fighter,
        Role::StrikeAircraft,
        Role::StrikeAircraft,
        Role::Fighter,
    ];
    let (mut world, base, ids) = field(&jets, &[]);
    let area = world.structure(base).unwrap().area;
    let places: Vec<Vec2> = ids.iter().map(|id| world.unit(*id).unwrap().pos).collect();
    for (i, place) in places.iter().enumerate() {
        assert!(area.contains(*place), "{place:?} liegt nicht auf dem Horst");
        let mut others = places[i + 1..].iter();
        assert!(others.all(|other| !other.is_within(*place, Fx::from_num(6))));
    }
    assert_eq!(world.free_stands(world.structure(base).unwrap()), 0);
    let before = supplies(&world);
    order(&mut world, base, Role::Fighter);
    assert_eq!(supplies(&world), before, "kein Platz mehr");
    assert!(world.structure(base).unwrap().queue.is_empty());

    // Ein bestelltes Flugzeug belegt seinen Platz schon.
    let kind = world.unit(ids[0]).unwrap().kind;
    let (mut world, base, _) = field(&jets[..3], &[]);
    let produce = by(
        0,
        Command::Produce {
            structure: base,
            kind,
        },
    );
    world.step(&[produce.clone(), produce]);
    assert_eq!(world.structure(base).unwrap().queue.len(), 1);
}

#[test]
fn a_bomber_strikes_returns_and_loads_again() {
    let (mut world, _, ids) = field(&[Role::StrikeAircraft, Role::Fighter], &[]);
    let [bomber, fighter] = ids[..] else {
        panic!("zwei Flugzeuge")
    };
    let target = find_enemy(&mut world, fighter);
    let whole = world.structure(target).unwrap().hit_points;
    let stand = world.unit(bomber).unwrap().pos;
    let units = vec![bomber];
    world.step(&[by(0, Command::Attack { units, target })]);
    run_until(&mut world, MINUTE, |w| ammo(w, bomber) == 0);
    assert_eq!(stage(&world, bomber), Stage::Aloft);
    run_until(&mut world, MINUTE, |w| stage(w, bomber) == Stage::Parked);
    let left = world.structure(target).unwrap().hit_points;
    assert!(left < whole * 3 / 4, "{left} von {whole}");
    assert_eq!(
        world.unit(bomber).unwrap().pos,
        stand,
        "zurück auf seinem Platz"
    );
    assert!(ammo(&world, bomber) < payload(&world, bomber));
    // Auf dem Horst wird neu beladen, danach fliegt es dasselbe Gebäude an, bis es fällt.
    run_until(&mut world, 3 * MINUTE, |w| {
        ammo(w, bomber) == payload(w, bomber)
    });
    run_until(&mut world, MINUTE, |w| stage(w, bomber) == Stage::Aloft);
    run_until(&mut world, 10 * MINUTE, |w| w.structure(target).is_none());
    run_until(&mut world, MINUTE, |w| stage(w, bomber) == Stage::Parked);
    for _ in 0..3 * MINUTE {
        world.step(&[]);
        assert_eq!(stage(&world, bomber), Stage::Parked);
    }
    assert!(matches!(world.unit(bomber).unwrap().order, Order::Idle));
}

#[test]
fn a_recalled_bomber_forgets_its_target() {
    let (mut world, _, ids) = field(&[Role::StrikeAircraft, Role::Fighter], &[]);
    let [bomber, fighter] = ids[..] else {
        panic!("zwei Flugzeuge")
    };
    let target = find_enemy(&mut world, fighter);
    let units = vec![bomber];
    world.step(&[by(0, Command::Attack { units, target })]);
    run_until(&mut world, MINUTE, |w| ammo(w, bomber) == 0);
    run_until(&mut world, MINUTE, |w| stage(w, bomber) == Stage::Parked);
    let units = vec![bomber];
    world.step(&[by(0, Command::Retreat { units })]);
    for _ in 0..3 * MINUTE {
        world.step(&[]);
        assert_eq!(stage(&world, bomber), Stage::Parked);
    }
}

#[test]
fn planes_come_home_from_everywhere() {
    let jets = [
        Role::Fighter,
        Role::StrikeAircraft,
        Role::StrikeAircraft,
        Role::Fighter,
    ];
    let (mut world, _, ids) = field(&jets, &[]);
    // Aus jeder Richtung und in jeder Phase des Flugs umkehren: Keines darf kreisend hängen bleiben.
    for i in 0..40 {
        let to = metres((i * 37) % 318 + 1, (i * 53) % 238 + 1);
        go(&mut world, &ids, to, false);
        for _ in 0..(3 + i as u32 % 11) * TICKS_PER_SECOND {
            world.step(&[]);
        }
        let units = ids.clone();
        world.step(&[by(0, Command::Stop { units })]);
        run_until(&mut world, 20 * TICKS_PER_SECOND, |w| {
            ids.iter().all(|id| stage(w, *id) == Stage::Parked)
        });
        // Beladen und betanken
        for _ in 0..30 * TICKS_PER_SECOND {
            world.step(&[]);
        }
    }
}

#[test]
fn a_waiting_plane_circles_until_its_fuel_runs_low() {
    let (mut world, _, ids) = field(&[Role::StrikeAircraft], &[]);
    let to = metres(200, 120);
    go(&mut world, &ids, to, false);
    for _ in 0..12 * TICKS_PER_SECOND {
        world.step(&[]);
    }
    let mut ticks = 0;
    while matches!(world.unit(ids[0]).unwrap().order, Order::Move { .. }) {
        let jet = world.unit(ids[0]).unwrap();
        assert!(jet.pos.is_within(to, Fx::from_num(60)), "{:?}", jet.pos);
        assert!(jet.velocity.length() > Fx::from_num(0.8), "nie langsamer");
        world.step(&[]);
        ticks += 1;
    }
    assert!(ticks > 25 * TICKS_PER_SECOND, "nur {ticks} Ticks");
    run_until(&mut world, MINUTE, |w| stage(w, ids[0]) == Stage::Parked);
}

#[test]
fn a_patrol_flies_again_after_loading() {
    let (mut world, _, ids) = field(&[Role::Fighter], &[]);
    let (units, to, more) = (ids.clone(), metres(180, 120), false);
    world.step(&[by(0, Command::Patrol { units, to, more })]);
    for _ in 0..2 {
        run_until(&mut world, 4 * MINUTE, |w| stage(w, ids[0]) == Stage::Aloft);
        run_until(&mut world, 4 * MINUTE, |w| {
            stage(w, ids[0]) == Stage::Parked
        });
    }
    // Ein neuer Befehl beendet die Streife.
    world.step(&[by(0, Command::Retreat { units: ids.clone() })]);
    for _ in 0..3 * MINUTE {
        world.step(&[]);
    }
    assert_eq!(stage(&world, ids[0]), Stage::Parked);
}

#[test]
fn fighters_scramble_when_something_flies_too_close() {
    for (holds, survives) in [(false, false), (true, true)] {
        let jets = [Role::Fighter, Role::Fighter];
        let (mut world, base, ids) = field(&jets, &[(Role::AttackHelicopter, 1)]);
        let habit = Habit::Hold;
        let (units, on) = (ids.clone(), holds);
        world.step(&[by(0, Command::Habit { units, habit, on })]);
        // Den eigenen Hubschrauber aus dem Weg, er soll nicht mitkämpfen
        let units = common::with_role(&world, 0, Role::AttackHelicopter);
        let to = metres(300, 10);
        world.step(&[by(
            0,
            Command::Move {
                units,
                to,
                attack: false,
            },
        )]);
        let raider = common::with_role(&world, 1, Role::AttackHelicopter)[0];
        let (units, attack) = (vec![raider], false);
        let to = world.structure(base).unwrap().area.centre() + metres(75, 0);
        world.step(&[by(1, Command::Move { units, to, attack })]);
        for _ in 0..40 * TICKS_PER_SECOND {
            world.step(&[]);
        }
        assert_eq!(world.unit(raider).is_some(), survives);
    }
}

#[test]
fn parked_planes_are_easy_prey_on_the_ground() {
    for holds in [false, true] {
        let army = [(Role::MainBattleTank, 1)];
        let (mut world, base, ids) = field(&[Role::StrikeAircraft], &army);
        assert!(!world.is_aloft(world.unit(ids[0]).unwrap()));
        let (units, habit) = (ids.clone(), Habit::Hold);
        let hold = by(
            0,
            Command::Habit {
                units,
                habit,
                on: holds,
            },
        );
        // Der eigene Panzer hält sich heraus.
        let units = common::with_role(&world, 0, Role::MainBattleTank);
        let (to, attack) = (metres(20, 200), false);
        let away = by(0, Command::Move { units, to, attack });
        let tank = common::with_role(&world, 1, Role::MainBattleTank)[0];
        let units = vec![tank];
        let to = world.structure(base).unwrap().area.centre() + metres(45, 0);
        let raid = by(1, Command::Move { units, to, attack });
        world.step(&[hold, away, raid]);
        // Wer nicht auf seinem Platz bleiben muss, startet und verteidigt seinen Horst.
        run_until(&mut world, 2 * MINUTE, |w| {
            w.unit(ids[0]).is_none() || w.unit(tank).is_none()
        });
        assert_eq!(world.unit(tank).is_some(), holds);
    }
}

#[test]
fn air_defence_only_reaches_what_flies() {
    let (mut world, base, ids) = field(&[Role::StrikeAircraft], &[(Role::AirDefence, 1)]);
    let gun = common::with_role(&world, 1, Role::AirDefence)[0];
    let to = world.structure(base).unwrap().area.centre() + metres(45, 0);
    let (units, attack) = (vec![gun], false);
    world.step(&[by(1, Command::Move { units, to, attack })]);
    for _ in 0..MINUTE {
        world.step(&[]);
    }
    assert!(world.unit(ids[0]).is_some());
    go(&mut world, &ids, metres(150, 100), false);
    run_until(&mut world, MINUTE, |w| w.unit(ids[0]).is_none());
}

#[test]
fn who_loses_the_base_loses_its_planes() {
    let (mut world, base, ids) = field(&[Role::StrikeAircraft, Role::Fighter], &[]);
    let [parked, flying] = ids[..] else {
        panic!("zwei Flugzeuge")
    };
    go(&mut world, &[flying], metres(200, 120), false);
    run_until(&mut world, MINUTE, |w| stage(w, flying) == Stage::Aloft);
    // Verkaufen nimmt das geparkte Flugzeug mit.
    let structure = world.structure(base).unwrap();
    let refund = world.refund_for(structure);
    assert!(refund > structure.refund(world.rules()));
    let before = supplies(&world);
    world.step(&[by(0, Command::Sell { structure: base })]);
    assert_eq!(supplies(&world), before + refund);
    assert!(world.unit(parked).is_none());
    // Das andere findet keinen Platz mehr und stürzt ab, sobald der Treibstoff ausgeht.
    let mut crashed = false;
    for _ in 0..2 * MINUTE {
        world.step(&[]);
        let is_crash = |e: &Event| matches!(e, Event::Destroyed { id, .. } if *id == flying);
        crashed |= world.events().iter().any(is_crash);
    }
    assert!(crashed && world.unit(flying).is_none());
}

#[test]
fn a_second_base_takes_in_planes_without_a_home() {
    let (mut world, base, ids) = field(&[Role::Fighter], &[(Role::Engineer, 1)]);
    let engineer = common::with_role(&world, 0, Role::Engineer)[0];
    let chain = [
        ("headquarters", 25),
        ("power_plant", 70),
        ("supply_centre", 115),
        ("vehicle_factory", 165),
        ("airbase", 215),
    ];
    for (id, x) in chain {
        let kind = world.rules().find_structure(id).unwrap();
        let (units, at) = (vec![engineer], metres(x, 130));
        let facing = Facing::default();
        let command = Command::Build {
            units,
            kind,
            at,
            facing,
        };
        let count = world.structures().len();
        world.step(&[by(0, command)]);
        assert_eq!(world.structures().len(), count + 1, "{id}");
        let new = world.structures().last().unwrap().id;
        run_until(&mut world, 3 * MINUTE, |w| {
            w.structure(new).unwrap().is_complete(w.rules())
        });
    }
    let second = world.structures().last().unwrap().id;
    go(&mut world, &ids, metres(200, 120), false);
    run_until(&mut world, MINUTE, |w| stage(w, ids[0]) == Stage::Aloft);
    world.step(&[by(0, Command::Sell { structure: base })]);
    run_until(&mut world, 2 * MINUTE, |w| {
        stage(w, ids[0]) == Stage::Parked
    });
    let jet = world.unit(ids[0]).unwrap();
    assert!(world.structure(second).unwrap().area.contains(jet.pos));
}

#[test]
fn every_nation_flies_both_kinds() {
    let rules = common::rules();
    for faction in Faction::ALL {
        for (role, hits_air) in [(Role::Fighter, true), (Role::StrikeAircraft, false)] {
            let unit = &rules.units[rules.find(faction, role).unwrap()];
            let weapon = &rules.weapons[unit.weapon.unwrap()];
            assert!(unit.is_jet());
            assert_eq!(weapon.can_hit(true), hits_air, "{}", unit.id);
            assert_eq!(weapon.can_hit(false), !hits_air, "{}", unit.id);
            // Zweimal hintereinander schießt es nur, wenn auch genug darunter hängt.
            assert!(unit.sortie.unwrap().payload >= weapon.burst);
        }
    }
}
