// SPDX-License-Identifier: GPL-3.0-or-later
//! Landeplätze des Heeresflugplatzes, seine Ausbauten und die Täuschkörper.

mod common;

use common::{by, metres, run_until, with_role};
use rts_sim::map::Facing;
use rts_sim::rules::{Faction, Patients, Role};
use rts_sim::scenario::Squad;
use rts_sim::world::{CLIMB, Habit, Order};
use rts_sim::{Command, EntityId, Event, Fx, PlayerId, TICKS_PER_SECOND, Vec2, World};

const MINUTE: u32 = 60 * TICKS_PER_SECOND;
const HELI: Role = Role::AttackHelicopter;
const DRONE: Role = Role::CombatDrone;

/// Leeres Feld von 320 mal 240 Metern. Beide Spieler beginnen mit einem Heeresflugplatz und den Einheiten
/// in `army`.
fn field_for(factions: [Faction; 2], army: &[(Role, u32)]) -> (World, EntityId) {
    let world = common::field_in(
        &[],
        |rows| {
            rows[5].replace_range(5..6, ".");
            rows[14].replace_range(14..15, "1");
            rows[54].replace_range(74..75, ".");
            rows[44].replace_range(62..63, "2");
        },
        |s| {
            s.players = factions.to_vec();
            s.base = "airfield".into();
            s.supplies = 60_000;
            let squads = army.iter();
            s.army = squads.map(|&(role, count)| Squad { role, count }).collect();
        },
    )
    .0;
    let base = world.structures()[0].id;
    (world, base)
}

fn field(army: &[(Role, u32)]) -> (World, EntityId) {
    field_for([Faction::Usa, Faction::China], army)
}

fn wait(world: &mut World, ticks: u32) {
    for _ in 0..ticks {
        world.step(&[]);
    }
}

fn go(world: &mut World, player: u8, units: &[EntityId], to: Vec2) {
    let (units, attack) = (units.to_vec(), false);
    world.step(&[by(player, Command::Move { units, to, attack })]);
}

fn land(world: &mut World, units: &[EntityId], structure: EntityId) {
    let units = units.to_vec();
    world.step(&[by(0, Command::Land { units, structure })]);
}

fn height(world: &World, id: EntityId) -> u32 {
    world.unit(id).unwrap().hover.unwrap().height
}

fn health(world: &World, id: EntityId) -> i32 {
    world.unit(id).unwrap().hit_points
}

fn full(world: &World, id: EntityId) -> i32 {
    world.rules().units[world.unit(id).unwrap().kind].hit_points
}

/// Fliegt dem Gegner vor die Flugabwehr, bis sie getroffen ist, und dann außer Reichweite.
fn get_hurt(world: &mut World, units: &[EntityId]) {
    let gun = with_role(world, 1, Role::AirDefence)[0];
    let others = with_role(world, 1, HELI);
    go(world, 1, &others, metres(310, 20));
    let (own, habit, on) = (units.to_vec(), Habit::HoldFire, true);
    let units_hold = Command::Habit {
        units: own,
        habit,
        on,
    };
    world.step(&[by(0, units_hold)]);
    for id in units {
        let at = world.unit(gun).unwrap().pos;
        go(world, 0, &[*id], at - metres(82, 0));
        run_until(world, 2 * MINUTE, |w| health(w, *id) < full(w, *id));
        go(world, 0, &[*id], metres(20, 200));
        run_until(world, MINUTE, |w| {
            matches!(w.unit(*id).unwrap().order, Order::Idle)
        });
    }
}

/// Baut Zentrale und Kraftwerk: Ohne Strom arbeitet am Flugplatz niemand.
fn power_up(world: &mut World) {
    let units = with_role(world, 0, Role::Engineer);
    for (id, x) in [("headquarters", 100), ("power_plant", 130)] {
        let kind = world.rules().find_structure(id).unwrap();
        let command = Command::Build {
            units: units.clone(),
            kind,
            at: metres(x, 26),
            facing: Facing::default(),
        };
        world.step(&[by(0, command)]);
        run_until(world, 3 * MINUTE, |w| {
            let new = w.structures().last().unwrap();
            new.kind == kind && new.is_complete(w.rules())
        });
    }
}

fn extend(world: &mut World, structure: EntityId, id: &str) {
    let kind = world.structure(structure).unwrap().kind;
    let mut annexes = world.rules().structures[kind].annexes.iter();
    let annex = annexes.position(|a| a.id == id).unwrap();
    world.step(&[by(0, Command::Extend { structure, annex })]);
    run_until(world, 2 * MINUTE, |w| {
        w.structure(structure).unwrap().annex(w.rules()).is_some()
    });
}

fn study_flares(world: &mut World, structure: EntityId) {
    let mut projects = world.rules().projects.iter();
    let project = projects.position(|p| !p.flares.is_empty()).unwrap();
    world.step(&[by(0, Command::Develop { structure, project })]);
    run_until(world, 2 * MINUTE, |w| {
        w.player(PlayerId(0)).unwrap().projects.contains(&project)
    });
}

#[test]
fn aircraft_are_repaired_on_the_ground_only() {
    for role in [HELI, DRONE] {
        let (mut world, base) = field(&[(role, 1), (Role::AirDefence, 1), (Role::Engineer, 1)]);
        power_up(&mut world);
        let craft = with_role(&world, 0, role);
        get_hurt(&mut world, &craft);
        let id = craft[0];
        let area = world.structure(base).unwrap().area;
        let hurt = health(&world, id);
        // Darüber zu schweben, hilft nicht.
        go(&mut world, 0, &craft, area.centre());
        wait(&mut world, 30 * TICKS_PER_SECOND);
        assert_eq!(health(&world, id), hurt, "{role:?} in der Luft");
        assert!(world.is_aloft(world.unit(id).unwrap()));

        land(&mut world, &craft, base);
        run_until(&mut world, MINUTE, |w| height(w, id) == 0);
        assert_eq!(health(&world, id), hurt, "{role:?} beim Landen");
        let unit = world.unit(id).unwrap();
        assert!(area.contains(unit.pos), "{role:?} steht auf dem Flugplatz");
        assert!(!world.is_aloft(unit) && unit.is_on_pad_of(base));
        run_until(&mut world, MINUTE, |w| health(w, id) == full(w, id));
        // Danach bleibt sie stehen, bis ein Auftrag kommt.
        wait(&mut world, 20 * TICKS_PER_SECOND);
        assert_eq!(height(&world, id), 0);
        let facing = world.structure(base).unwrap().facing.angle();
        assert_eq!(world.unit(id).unwrap().heading, facing, "bereit zum Start");
        go(&mut world, 0, &craft, metres(200, 200));
        run_until(&mut world, MINUTE, |w| height(w, id) == CLIMB);
        wait(&mut world, 1);
        assert_eq!(world.free_pads(world.structure(base).unwrap()), 3);
    }
}

#[test]
fn a_fourth_machine_waits_until_one_is_done() {
    let (mut world, base) = field(&[(HELI, 4), (Role::AirDefence, 1), (Role::Engineer, 1)]);
    power_up(&mut world);
    let helis = with_role(&world, 0, HELI);
    get_hurt(&mut world, &helis);
    let units = helis.clone();
    world.step(&[by(0, Command::Retreat { units })]);
    let grounded = |w: &World| helis.iter().filter(|id| height(w, **id) == 0).count();
    run_until(&mut world, MINUTE, |w| grounded(w) == 3);
    assert_eq!(world.free_pads(world.structure(base).unwrap()), 0);
    // Keine zwei auf demselben Platz
    let pads: std::collections::BTreeSet<u32> = (world.units().iter())
        .filter_map(|u| Some(u.hover?.pad?.stand))
        .collect();
    assert_eq!(pads.len(), 3);
    run_until(&mut world, 3 * MINUTE, |w| {
        helis.iter().all(|id| health(w, *id) == full(w, *id))
    });
    // Nur eine musste dafür gehen.
    wait(&mut world, 10 * TICKS_PER_SECOND);
    assert_eq!(grounded(&world), 3);
}

#[test]
fn heights_never_jump() {
    for faction in Faction::ALL {
        let army = [(HELI, 2), (DRONE, 2)];
        let (mut world, base) = field_for([faction, Faction::Usa], &army);
        let mut craft = with_role(&world, 0, HELI);
        craft.extend(with_role(&world, 0, DRONE));
        let mut last: Vec<(u32, Vec2)> = Vec::new();
        for i in 0..60 {
            // Mitten im Landen umkehren, mitten im Start anhalten, zurück auf den Platz
            match i % 4 {
                0 => go(
                    &mut world,
                    0,
                    &craft,
                    metres((i * 37) % 300 + 10, (i * 53) % 220 + 10),
                ),
                1 | 3 => land(&mut world, &craft, base),
                _ => {
                    let units = craft.clone();
                    world.step(&[by(0, Command::Stop { units })]);
                }
            }
            for tick in 0..(1 + i as u32 % 7) * 40 {
                let now: Vec<(u32, Vec2)> = (craft.iter())
                    .map(|id| (height(&world, *id), world.unit(*id).unwrap().pos))
                    .collect();
                for (before, after) in last.iter().zip(&now) {
                    // Dazwischen lag auch noch der Tick mit dem Befehl.
                    let ticks = if tick == 0 { 2 } else { 1 };
                    let climbed = before.0.abs_diff(after.0);
                    assert!(climbed <= ticks, "{before:?} {after:?}");
                    assert!(
                        before
                            .1
                            .is_within(after.1, Fx::from_num(1.7) * i64::from(ticks)),
                        "{faction:?} {before:?} {after:?}"
                    );
                }
                last = now;
                world.step(&[]);
            }
        }
        // Am Ende kommen alle herunter, für die Platz ist.
        go(&mut world, 0, &craft[..1], metres(200, 100));
        land(&mut world, &craft[1..], base);
        run_until(&mut world, 2 * MINUTE, |w| {
            craft[1..].iter().all(|id| height(w, *id) == 0)
        });
    }
}

#[test]
fn on_the_ground_only_ground_weapons_reach_it() {
    let army = [
        (HELI, 1),
        (Role::AirDefence, 1),
        (Role::InfantryFightingVehicle, 1),
    ];
    let (mut world, base) = field(&army);
    let heli = with_role(&world, 0, HELI)[0];
    for role in [Role::AirDefence, Role::InfantryFightingVehicle] {
        for id in with_role(&world, 0, role) {
            go(&mut world, 0, &[id], metres(20, 220));
        }
    }
    land(&mut world, &[heli], base);
    run_until(&mut world, MINUTE, |w| height(w, heli) == 0);
    let near = world.unit(heli).unwrap().pos + metres(48, 0);
    let gun = with_role(&world, 1, Role::AirDefence);
    go(&mut world, 1, &gun, near);
    wait(&mut world, MINUTE);
    assert_eq!(health(&world, heli), full(&world, heli));
    let raider = with_role(&world, 1, Role::InfantryFightingVehicle);
    let (units, to, attack) = (raider, near, true);
    world.step(&[by(1, Command::Move { units, to, attack })]);
    run_until(&mut world, 3 * MINUTE, |w| w.unit(heli).is_none());
}

#[test]
fn a_hangar_protects_and_saves_what_is_parked() {
    let mut losses = Vec::new();
    for annex in [None, Some("pad_hangar")] {
        let (mut world, base) = field(&[(HELI, 1), (Role::Artillery, 3), (Role::Engineer, 1)]);
        power_up(&mut world);
        let heli = with_role(&world, 0, HELI)[0];
        if let Some(annex) = annex {
            extend(&mut world, base, annex);
        }
        let mine = with_role(&world, 0, Role::Artillery);
        go(&mut world, 0, &mine, metres(20, 230));
        land(&mut world, &[heli], base);
        run_until(&mut world, MINUTE, |w| height(w, heli) == 0);
        let guns = with_role(&world, 1, Role::Artillery);
        let at = world.unit(heli).unwrap().pos;
        go(&mut world, 1, &guns, at + metres(120, 0));
        wait(&mut world, 40 * TICKS_PER_SECOND);
        let units = guns.clone();
        world.step(&[by(1, Command::Bombard { units, at })]);
        run_until(&mut world, 3 * MINUTE, |w| {
            w.unit(heli).is_none_or(|u| u.hit_points < full(w, heli))
        });
        losses.push(
            world
                .unit(heli)
                .map_or(9999, |u| full(&world, heli) - u.hit_points),
        );
        // Fällt der Flugplatz, geht es ohne Hangar mit verloren.
        let to = world.structure(base).unwrap().area.centre();
        let units = guns.clone();
        world.step(&[by(1, Command::Bombard { units, at: to })]);
        for _ in 0..12 * MINUTE {
            if world.structure(base).is_none() || world.unit(heli).is_none() {
                break;
            }
            world.step(&[]);
        }
        if annex.is_some() && world.structure(base).is_none() {
            let left = world.unit(heli).expect("übersteht es").hit_points;
            assert!(left > 0 && left <= full(&world, heli) * 40 / 100, "{left}");
            run_until(&mut world, MINUTE, |w| height(w, heli) == CLIMB);
        } else if annex.is_none() {
            assert!(world.unit(heli).is_none());
        }
    }
    assert!(losses[1] * 2 < losses[0], "Schaden {losses:?}");
}

#[test]
fn a_service_hall_repairs_faster() {
    let mut times = Vec::new();
    for annex in [None, Some("pad_service")] {
        let (mut world, base) = field(&[(HELI, 1), (Role::AirDefence, 1), (Role::Engineer, 1)]);
        power_up(&mut world);
        let helis = with_role(&world, 0, HELI);
        if let Some(annex) = annex {
            extend(&mut world, base, annex);
        }
        get_hurt(&mut world, &helis);
        wait(&mut world, 15 * TICKS_PER_SECOND);
        land(&mut world, &helis, base);
        run_until(&mut world, MINUTE, |w| height(w, helis[0]) == 0);
        let missing = full(&world, helis[0]) - health(&world, helis[0]);
        let start = world.tick();
        run_until(&mut world, MINUTE, |w| {
            health(w, helis[0]) == full(w, helis[0])
        });
        times.push((world.tick() - start) as f64 / f64::from(missing));
    }
    assert!(times[1] * 1.3 < times[0], "Ticks je Punkt {times:?}");
}

#[test]
fn flares_lead_missiles_astray_until_they_run_out() {
    // Dieselbe Begegnung mit und ohne Täuschkörper
    let mut shares = Vec::new();
    for equipped in [false, true] {
        let (mut world, base) = field_for(
            [Faction::Usa, Faction::Europe],
            &[(HELI, 8), (Role::AirDefence, 2), (Role::Engineer, 1)],
        );
        power_up(&mut world);
        let helis = with_role(&world, 0, HELI);
        let mine = with_role(&world, 0, Role::AirDefence);
        go(&mut world, 0, &mine, metres(20, 230));
        assert_eq!(world.flare_capacity(world.unit(helis[0]).unwrap()), 0);
        if equipped {
            study_flares(&mut world, base);
            assert_eq!(world.unit(helis[0]).unwrap().flares.left, 3);
        }
        let (units, habit, on) = (helis.clone(), Habit::HoldFire, true);
        world.step(&[by(0, Command::Habit { units, habit, on })]);
        let gun = with_role(&world, 1, Role::AirDefence)[0];
        let at = world.unit(gun).unwrap().pos - metres(70, 0);
        go(&mut world, 0, &helis, at);
        let (mut shots, mut hits, mut salvos) = (0, 0, 0);
        for _ in 0..50 * TICKS_PER_SECOND {
            world.step(&[]);
            let has_salvos = |id: &EntityId| world.unit(*id).is_some_and(|u| u.flares.left > 0);
            if equipped && !helis.iter().any(has_salvos) {
                break;
            }
            for event in world.events() {
                match event {
                    Event::Impact {
                        hit,
                        airborne: true,
                        ..
                    } => {
                        shots += 1;
                        hits += i32::from(hit.is_some());
                    }
                    Event::Flared { .. } => salvos += 1,
                    _ => {}
                }
            }
        }
        assert_eq!(salvos > 0, equipped);
        assert!(shots > 9, "{shots} Raketen");
        shares.push(100 * hits / shots);
        if equipped {
            // Nachgeladen wird am Boden.
            let empty = helis
                .iter()
                .find(|id| world.unit(**id).is_some_and(|u| u.flares.left < 2));
            let id = *empty.expect("jemand hat welche verbraucht");
            land(&mut world, &[id], base);
            run_until(&mut world, MINUTE, |w| height(w, id) == 0);
            run_until(&mut world, MINUTE, |w| w.unit(id).unwrap().flares.left == 3);
        }
    }
    assert!(shares[0] > 85, "ohne: {shares:?} % Treffer");
    assert!((20..70).contains(&shares[1]), "mit: {shares:?} % Treffer");
}

#[test]
fn every_nation_has_pads_and_countermeasures() {
    let rules = common::rules();
    let airfield = &rules.structures[rules.find_structure("airfield").unwrap()];
    assert_eq!(airfield.pads, 3);
    assert_eq!(airfield.care.unwrap().patients, Patients::Aircraft);
    let project = rules
        .projects
        .iter()
        .find(|p| !p.flares.is_empty())
        .unwrap();
    assert_eq!(
        project.structures.len(),
        2,
        "Heeresflugplatz und Fliegerhorst"
    );
    for faction in Faction::ALL {
        assert!(project.gear(faction).is_some(), "{}", faction.name());
        for (role, needs_pad) in [(HELI, true), (DRONE, true), (Role::ReconDrone, false)] {
            let unit = &rules.units[rules.find(faction, role).unwrap()];
            assert_eq!(unit.needs_pad(), needs_pad, "{}", unit.id);
            assert!(!Patients::Vehicles.include(unit), "{}", unit.id);
        }
    }
}
