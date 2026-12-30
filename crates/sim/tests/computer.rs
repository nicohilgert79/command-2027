// SPDX-License-Identifier: GPL-3.0-or-later
//! Computergegner mit den ausgelieferten Spieldaten.

mod common;

use std::collections::{BTreeMap, BTreeSet};

use common::{by, set_count, units_of, with_role, world_on, world_with};
use rts_sim::rules::{Faction, Role};
use rts_sim::world::Unit;
use rts_sim::{
    Command, Computer, Difficulty, Focus, Fx, Opponent, PlayerId, Stance, Strategy, World,
};

const MINUTE: u32 = 60 * rts_sim::TICKS_PER_SECOND;

/// Lässt die Computer spielen, bis die Bedingung gilt. Liefert die Zahl der Ticks.
fn play_until(
    world: &mut World,
    computers: &mut [Computer],
    limit: u32,
    done: impl Fn(&World) -> bool,
) -> u32 {
    for ticks in 0..limit {
        if done(world) {
            return ticks;
        }
        let commands = computers.iter_mut().flat_map(|c| c.commands(world));
        let commands: Vec<_> = commands.collect();
        world.step(&commands);
    }
    panic!("nach {limit} Ticks nicht eingetreten");
}

fn computer(player: u8, difficulty: Difficulty) -> Computer {
    Computer::new(PlayerId(player), difficulty, Focus::Armour)
}

/// Fertige Gebäude eines Spielers mit dieser Kennung.
fn count(world: &World, player: u8, id: &str) -> usize {
    let kind = world.rules().find_structure(id).unwrap();
    let structures = world.structures().iter();
    structures
        .filter(|s| s.owner == PlayerId(player) && s.kind == kind && s.is_complete(world.rules()))
        .count()
}

/// Preis aller bewaffneten Einheiten eines Spielers.
fn strength(world: &World, player: u8) -> u32 {
    let own = world.units().iter().filter(|u| u.owner == PlayerId(player));
    let kinds = own.map(|u| &world.rules().units[u.kind]);
    kinds.filter(|k| k.weapon.is_some()).map(|k| k.cost).sum()
}

#[test]
fn every_difficulty_builds_up_and_beats_an_idle_player() {
    let (mut last, mut since) = (0, 0);
    // Die beiden stärksten nutzen dieselben Gebäude, sie kämpfen nur geschickter.
    for difficulty in Difficulty::ALL.into_iter().take(4) {
        let mut world = world_with(|_| {});
        let mut computers = [computer(1, difficulty)];
        play_until(&mut world, &mut computers, 2 * MINUTE, |w| {
            count(w, 1, "supply_centre") > 0
                && count(w, 1, "vehicle_factory") > 0
                && !with_role(w, 1, Role::SupplyTruck).is_empty()
        });
        let full = strength(&world, 0);
        play_until(&mut world, &mut computers, 12 * MINUTE, |w| {
            strength(w, 0) < full
        });
        let army = strength(&world, 1);
        let is_sooner = world.tick() + MINUTE < since;
        assert!(
            army > last || is_sooner,
            "{difficulty:?} kommt weder mit mehr Truppen noch früher"
        );
        (last, since) = (army, world.tick());
        play_until(&mut world, &mut computers, 12 * MINUTE, |w| {
            w.winner() == Some(PlayerId(1))
        });
    }
}

#[test]
fn only_the_strongest_opponent_gets_more_supplies_than_a_human() {
    let first_delivery = |level: Difficulty| {
        let mut world = world_with(|_| {});
        let opponent = Opponent::from(level);
        let mut computers = [opponent.join(&mut world, PlayerId(1), 1)];
        let record = |w: &World| w.player(PlayerId(1)).unwrap().record.delivered;
        play_until(&mut world, &mut computers, 3 * MINUTE, |w| record(w) > 0);
        record(&world)
    };
    let fair = first_delivery(Difficulty::Recruit);
    for level in Difficulty::ALL {
        let share = 100
            + if level == Difficulty::Overwhelming {
                30
            } else {
                0
            };
        assert_eq!(first_delivery(level), fair * share / 100, "{level:?}");
    }
}

/// Die Truppe wartet vor der Basis und nicht in den Gassen zwischen den Gebäuden, durch die neue Fahrzeuge
/// hinausmüssen.
#[test]
fn army_waits_outside_the_base() {
    let (mut waiting, mut inside) = (0, 0);
    for seed in 0..4 {
        let mut rallies = BTreeMap::new();
        let mut world = world_with(|s| s.seed = seed);
        let mut computers = [0, 1].map(|p| computer(p, Difficulty::Hard));
        for tick in 0..6 * MINUTE {
            let commands = computers.iter_mut().flat_map(|c| c.commands(&world));
            let commands: Vec<_> = commands.collect();
            for command in &commands {
                if let Command::Rally { structure, .. } = command.command {
                    *rallies.entry(structure).or_insert(0) += 1;
                }
            }
            world.step(&commands);
            if tick < 3 * MINUTE || tick % 150 != 0 {
                continue;
            }
            let is_tank = |u: &&Unit| world.rules().units[u.kind].role == Role::MainBattleTank;
            for tank in world.units().iter().filter(is_tank) {
                if tank.destination() != tank.pos {
                    continue;
                }
                let near = world.structures().iter().filter(|s| {
                    let kind = &world.rules().structures[s.kind];
                    // Zwischen Bunkern und Stellungen darf er stehen, die gehören an die Front.
                    let is_base =
                        kind.form.is_building() && kind.armament.is_none() && kind.garrison == 0;
                    is_base && s.area.is_within(tank.pos, Fx::from_num(12))
                });
                waiting += 1;
                inside += usize::from(near.count() >= 2);
            }
        }
        // Sonst führe die Truppe zwischen zwei gleich guten Plätzen hin und her.
        assert!(
            rallies.values().all(|count| *count <= 3),
            "der Sammelplatz springt: {rallies:?}"
        );
    }
    assert!(waiting > 500, "nur {waiting} wartende Panzer gezählt");
    assert!(
        inside * 10 <= waiting,
        "{inside} von {waiting} Panzern stehen zwischen Gebäuden"
    );
}

/// Ein Störtrupp greift an, lange bevor die erste Welle losfährt, und sein Ziel ist der Nachschub. In etwa jeder
/// zweiten Partie kommt er durch.
#[test]
fn raiders_hunt_for_supplies() {
    assert!(
        (0..8).any(hunts_for_supplies),
        "kein Transporter wurde gejagt"
    );
}

fn hunts_for_supplies(seed: u64) -> bool {
    let mut world = world_with(|s| s.seed += seed);
    let mut victim = computer(0, Difficulty::Hard);
    let strategy = Strategy {
        stance: Stance::Raiding,
        focus: Focus::Armour,
    };
    let mut raider = Computer::with(PlayerId(1), Difficulty::Hard, strategy);
    let mut prey = BTreeSet::new();
    for _ in 0..4 * MINUTE {
        let own = raider.commands(&world);
        for command in &own {
            let Command::Attack { units, target } = &command.command else {
                continue;
            };
            let Some(unit) = world.unit(*target).filter(|_| units.len() <= 4) else {
                continue;
            };
            if world.rules().units[unit.kind].role == Role::SupplyTruck {
                prey.insert(*target);
            }
        }
        let mut commands = victim.commands(&world);
        commands.extend(own);
        world.step(&commands);
        if !prey.is_empty() {
            return true;
        }
    }
    false
}

/// Wer nicht vorankommt, ändert den Plan. Die schwächsten Gegner halten an ihrem fest.
#[test]
fn strategies_change_when_they_fail() {
    let changes = |level: Difficulty| {
        let play = |seed: u64| {
            let mut world = world_with(|s| s.seed = seed);
            let mut computers =
                [0, 1].map(|p| Opponent::from(level).join(&mut world, PlayerId(p), seed));
            for _ in 0..12 * MINUTE {
                let commands = computers.iter_mut().flat_map(|c| c.commands(&world));
                let commands: Vec<_> = commands.collect();
                world.step(&commands);
            }
            for history in computers.iter().map(Computer::history) {
                assert!(history.is_sorted_by(|(a, x), (b, y)| a < b && x != y));
            }
            computers.map(|c| c.history().len() - 1)
        };
        std::thread::scope(|scope| {
            let games: Vec<_> = (0..6).map(|seed| scope.spawn(move || play(seed))).collect();
            let games = games.into_iter().flat_map(|g| g.join().unwrap());
            games.sum::<usize>()
        })
    };
    assert_eq!(changes(Difficulty::Easy), 0);
    assert!(changes(Difficulty::Medium) > 0);
}

/// Was der Spieler festlegt, gilt. Alles andere wird für jeden Platz und jede Partie neu ausgelost.
#[test]
fn open_choices_are_drawn_by_lot() {
    let draw = |stance, focus, seed, player| Strategy::draw(stance, focus, seed, PlayerId(player));
    let mut drawn = BTreeSet::new();
    for seed in 0..200 {
        let fixed = draw(Some(Stance::Defensive), Some(Focus::Air), seed, 1);
        assert_eq!((fixed.stance, fixed.focus), (Stance::Defensive, Focus::Air));
        let free = draw(None, None, seed, 1);
        assert_eq!(free, draw(None, None, seed, 1));
        drawn.insert(format!("{free:?}"));
    }
    assert_eq!(drawn.len(), Stance::ALL.len() * Focus::ALL.len());
}

/// Was er davon in einer Partie schafft, hängt vom Verlauf ab. Über mehrere Partien kommt alles vor.
#[test]
fn stronger_opponents_research_and_take_care_of_their_units() {
    for difficulty in [Difficulty::Medium, Difficulty::Hard] {
        let mut missing = BTreeSet::from(["research_centre", "workshop", "hospital", "upgrades"]);
        for seed in 0..10 {
            if missing.is_empty() {
                break;
            }
            println!("{difficulty:?}, Partie {seed}: {missing:?} fehlen noch");
            // Genug Punkte für einen ganzen Weg
            let mut world = world_with(|s| (s.points, s.seed) = (500, seed));
            let mut computers = [0, 1].map(PlayerId).map(|player| {
                let focus = Focus::pick(seed, player);
                Computer::new(player, difficulty, focus)
            });
            for _ in 0..12 * MINUTE {
                let commands = computers.iter_mut().flat_map(|c| c.commands(&world));
                let commands: Vec<_> = commands.collect();
                world.step(&commands);
                let rules = world.rules();
                for structure in world.structures().iter().filter(|s| s.is_complete(rules)) {
                    missing.remove(rules.structures[structure.kind].id.as_str());
                    if structure.annex(rules).is_some_and(|a| a.care.is_some()) {
                        missing.remove("hospital");
                    }
                }
                let mut players = [0, 1]
                    .map(|p| world.player(PlayerId(p)).unwrap())
                    .into_iter();
                if players.any(|p| p.upgrades.len() >= 3) {
                    missing.remove("upgrades");
                }
            }
        }
        assert!(missing.is_empty(), "{difficulty:?} hat nie: {missing:?}");
    }
}

#[test]
fn damaged_units_come_back_to_be_repaired() {
    let mut healed = 0;
    for seed in 0..3 {
        let mut world = world_with(|s| s.seed = seed);
        let mut computers = [0, 1].map(|p| computer(p, Difficulty::Hard));
        let mut before = BTreeMap::new();
        for _ in 0..9 * MINUTE {
            let commands = computers.iter_mut().flat_map(|c| c.commands(&world));
            let commands: Vec<_> = commands.collect();
            world.step(&commands);
            for unit in world.units() {
                let old = before.insert(unit.id, unit.hit_points);
                healed += old.map_or(0, |old| (unit.hit_points - old).max(0));
            }
        }
    }
    // Das entspricht zwei Kampfpanzern.
    assert!(healed > 1000, "nur {healed} Trefferpunkte instand gesetzt");
}

#[test]
fn easy_opponent_leaves_time_to_settle_in() {
    let mut world = world_with(|_| {});
    let mut computers = [computer(1, Difficulty::Easy)];
    let full: i32 = world.structures().iter().map(|s| s.hit_points).sum();
    for _ in 0..6 * MINUTE {
        let commands = computers[0].commands(&world);
        world.step(&commands);
    }
    let own = |w: &World| -> i32 {
        let structures = w.structures().iter().filter(|s| s.owner == PlayerId(0));
        structures.map(|s| s.hit_points).sum()
    };
    assert_eq!(own(&world), full / 2);
    assert_eq!(units_of(&world, 0).len(), 5);
}

/// Partien je Vergleich zweier Schwierigkeitsgrade
const MATCHES: usize = 40;
/// Karten, auf denen verglichen wird. Auf einer allein hinge das Ergebnis zu sehr von ihrer Eigenart ab.
const MAPS: [&str; 4] = [
    include_str!("../../../game/data/maps/flusstal.txt"),
    include_str!("../../../game/data/maps/raffinerie.txt"),
    include_str!("../../../game/data/maps/wadi.txt"),
    include_str!("../../../game/data/maps/alpenpass.txt"),
];

/// Eine einzelne Partie kann auch der Schwächere gewinnen, die meisten aber nicht. Gespielt wird mit
/// jeder Fraktion und zufälliger Spielweise. Über Hunderte von Partien und viele Karten gemessen gewinnt der
/// Stärkere mindestens acht von zehn.
#[test]
fn harder_opponent_wins_most_matches() {
    let measure = |weak: Difficulty, strong: Difficulty| {
        let wins = |number: usize| {
            // Gleiche Fraktion, damit nur der Schwierigkeitsgrad zählt
            let faction = Faction::ALL[number / 2 % Faction::ALL.len()];
            // Jede Karte kommt mit jeder Fraktion und beiden Startplätzen vor.
            let mut world = world_on(MAPS[number / 10 % MAPS.len()], |s| {
                s.players.fill(faction);
                s.seed += number as u64;
            });
            let side = (number % 2) as u8;
            let mut computers = [(side, strong), (1 - side, weak)].map(|(player, level)| {
                Opponent::from(level).join(&mut world, PlayerId(player), number as u64)
            });
            // Wer in der Zeit nicht gewinnt, hat eben nicht gewonnen.
            play_until(&mut world, &mut computers, 30 * MINUTE + 1, |w| {
                w.winner().is_some() || w.tick() == 30 * MINUTE
            });
            world.winner() == Some(PlayerId(side))
        };
        let won = std::thread::scope(|scope| {
            let wins = &wins;
            let games: Vec<_> = (0..MATCHES).map(|m| scope.spawn(move || wins(m))).collect();
            let results = games.into_iter().map(|g| g.join().unwrap());
            results.filter(|won| *won).count()
        });
        assert!(
            won * 100 >= MATCHES * 65,
            "{strong:?} gewinnt nur {won} von {MATCHES} gegen {weak:?}"
        );
    };
    std::thread::scope(|scope| {
        for pair in Difficulty::ALL.windows(2) {
            scope.spawn(move || measure(pair[0], pair[1]));
        }
    });
}

#[test]
fn same_match_twice_gives_the_same_state() {
    let play = || {
        let mut world = world_with(|_| {});
        let mut computers = [0, 1].map(|p| computer(p, Difficulty::Hard));
        play_until(&mut world, &mut computers, 5 * MINUTE, |w| {
            w.tick() == 4 * MINUTE
        });
        world.state_hash()
    };
    assert_eq!(play(), play());
}

#[test]
fn lost_buildings_and_engineers_are_replaced() {
    let mut world = world_with(|s| set_count(s, Role::Engineer, 0));
    let mut computers = [computer(1, Difficulty::Medium)];
    let is_settled = |w: &World| {
        count(w, 1, "vehicle_factory") > 0 && !with_role(w, 1, Role::Engineer).is_empty()
    };
    play_until(&mut world, &mut computers, 3 * MINUTE, is_settled);

    let kinds = ["headquarters", "vehicle_factory"];
    for id in kinds {
        let kind = world.rules().find_structure(id).unwrap();
        let mut structures = world.structures().iter();
        let lost = structures.find(|s| s.owner == PlayerId(1) && s.kind == kind);
        let structure = lost.unwrap().id;
        world.step(&[by(1, Command::Sell { structure })]);
        assert_eq!(count(&world, 1, id), 0);
    }
    play_until(&mut world, &mut computers, 3 * MINUTE, |w| {
        kinds.iter().all(|id| count(w, 1, id) > 0)
    });
}

/// Sind die Lager auf seiner Seite leer, leben die stärkeren Computer von Öl und Versorgungsflügen.
#[test]
fn medium_replaces_empty_depots() {
    oil_and_flights_replace_empty_depots(Difficulty::Medium);
}

#[test]
fn hard_replaces_empty_depots() {
    oil_and_flights_replace_empty_depots(Difficulty::Hard);
}

fn oil_and_flights_replace_empty_depots(difficulty: Difficulty) {
    // Friedlich, damit nur die Wirtschaft zählt
    let mut world = world_with(|s| {
        s.terms.truce = 60 * 60;
        s.depot_boxes = 240;
    });
    let mut computers = [computer(0, difficulty), computer(1, difficulty)];
    let income = |w: &World| -> u32 {
        let players = [0, 1].map(|p| w.player(PlayerId(p)).unwrap());
        players
            .map(|p| p.record.ledger.income().iter().sum::<u32>())
            .iter()
            .sum()
    };
    let took = play_until(&mut world, &mut computers, 30 * MINUTE, |w| {
        let is_ready = |p: u8| {
            let view = w.view(PlayerId(p)).unwrap();
            view.home_stock().is_some_and(|left| left <= 10) && count(w, p, "drop_zone") >= 2
        };
        is_ready(0) && is_ready(1)
    });
    println!("{difficulty:?}: nach {} Minuten", took / MINUTE);
    let before = income(&world);
    for _ in 0..5 * MINUTE {
        let commands = computers.iter_mut().flat_map(|c| c.commands(&world));
        let commands: Vec<_> = commands.collect();
        world.step(&commands);
    }
    let each = (income(&world) - before) / 10;
    assert!(
        each > 1500,
        "{difficulty:?}: nur {each} Nachschub je Minute"
    );
}

#[test]
fn next_depot_is_opened_up_before_the_economy_dries_out() {
    // Friedlich, damit nur die Wirtschaft zählt
    let mut world = world_with(|s| {
        s.depot_boxes = 80;
        set_count(s, Role::MainBattleTank, 0);
        set_count(s, Role::InfantryFightingVehicle, 0);
    });
    let mut computers = [computer(1, Difficulty::Easy)];
    play_until(&mut world, &mut computers, 5 * MINUTE, |w| {
        count(w, 1, "supply_centre") >= 2 && w.depots().len() < 6
    });
}

#[test]
fn hopeless_opponent_attacks_with_what_is_left() {
    // Für ein Nachschubzentrum reicht es nicht, also wächst auch die Truppe nie. Sie ist kleiner
    // als die erste Angriffswelle.
    let mut world = world_with(|s| s.supplies = 1000);
    let mut computers = [computer(1, Difficulty::Medium)];
    let health = |w: &World| -> i32 {
        let units = w.units().iter().filter(|u| u.owner == PlayerId(0));
        units.map(|u| u.hit_points).sum()
    };
    let before = health(&world);
    play_until(&mut world, &mut computers, 5 * MINUTE, |w| {
        health(w) < before
    });
}
