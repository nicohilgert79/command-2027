// SPDX-License-Identifier: GPL-3.0-or-later
//! Prüft eine Karte, bevor jemand darauf spielt: Hat alles Platz, ist alles zu erreichen, und haben
//! es alle Startplätze gleich gut?

use std::sync::Arc;

use crate::computer::{Computer, Difficulty, Focus};
use crate::map::{Area, CELL_SIZE, Facing, Gait, Map};
use crate::num::{Fx, Vec2};
use crate::rng::Rng;
use crate::rules::{DataError, Faction, Rules};
use crate::scenario::Scenario;
use crate::world::{DEPOT_SIZE, FIELD_SIZE, MOST_PLAYERS, PlayerId, TICKS_PER_SECOND, World};

/// So viele Meter und Prozent weiter als der beste darf es ein Startplatz zum nächsten Ziel haben.
const SLACK_M: u32 = 24;
const SLACK_PERCENT: u32 = 15;
/// So weit (in Metern Fahrweg) reicht das Bauland eines Startplatzes, und so viel Prozent des besten muss er
/// mindestens haben.
const HOME_REACH: u32 = 100;
const LEAST_ROOM: u32 = 70;
/// Danach endet eine Probepartie unentschieden.
const LONGEST_TRIAL: u32 = 30 * 60 * TICKS_PER_SECOND;

/// Etwas, das an der Karte nicht stimmt
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Remark {
    /// Damit lässt sich keine Partie beginnen. Sonst ist es nur ein Hinweis.
    pub is_fatal: bool,
    pub text: String,
    /// Wo es zu sehen ist
    pub at: Option<Vec2>,
}

/// Lage eines Startplatzes. Wege sind Fahrwege in Metern, `None` heißt: Es gibt keinen.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Prospect {
    pub depot: Option<u32>,
    /// Weg zum zweitnächsten Lager
    pub next_depot: Option<u32>,
    pub oil: Option<u32>,
    pub landmark: Option<u32>,
    pub enemy: Option<u32>,
    /// Bebaubare Zellen in der Nähe
    pub room: u32,
}

/// Ergebnis von [`survey`]
#[derive(Clone, Debug, Default)]
pub struct Survey {
    pub remarks: Vec<Remark>,
    /// Je Startplatz einer, leer bei unlesbaren Karten
    pub prospects: Vec<Prospect>,
}

impl Survey {
    pub fn is_playable(&self) -> bool {
        !self.remarks.iter().any(|r| r.is_fatal)
    }

    fn fail(&mut self, text: impl Into<String>, at: Option<Vec2>) {
        self.remark(true, text, at);
    }

    fn remark(&mut self, is_fatal: bool, text: impl Into<String>, at: Option<Vec2>) {
        let text = text.into();
        self.remarks.push(Remark { is_fatal, text, at });
    }
}

/// Etwas, das von jedem Startplatz aus erreichbar sein muss
struct Goal {
    name: String,
    area: Area,
    kind: Kind,
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum Kind {
    Depot,
    Oil,
    Landmark,
}

/// Sieht sich die Karte an, wie sie zu Beginn einer Partie dasteht. `base` ist die Kennung des Gebäudes, mit
/// dem jeder beginnt.
pub fn survey(rules: &Rules, text: &str, base: &str) -> Survey {
    let mut survey = Survey::default();
    let mut map = match Map::from_text(text) {
        Ok(map) => map,
        Err(error) => {
            survey.fail(error.to_string(), None);
            return survey;
        }
    };
    if let Err(error) = map.build_houses(&rules.houses) {
        survey.fail(error.to_string(), None);
    }
    let Some(base) = rules.find_structure(base) else {
        survey.fail(format!("Gebäude „{base}“ gibt es nicht"), None);
        return survey;
    };
    let starts = map.starts().to_vec();
    if starts.len() < 2 {
        survey.fail("Es fehlen Startplätze, nötig sind mindestens zwei.", None);
    } else if starts.len() > MOST_PLAYERS {
        survey.fail(format!("Mehr als {MOST_PLAYERS} Startplätze."), None);
    }
    let goals = place_goals(rules, &mut map, &mut survey);
    for (index, start) in starts.iter().enumerate() {
        let area = Area::around(*start, rules.structures[base].size);
        if !map.is_buildable(area) {
            let text = format!("Startplatz {} hat zu wenig Platz.", index + 1);
            survey.fail(text, Some(*start));
        }
    }
    // Die Zentralen stehen erst jetzt, sonst nähme die erste der zweiten den Platz weg.
    for start in &starts {
        let area = Area::around(*start, rules.structures[base].size);
        map.occupy(area, World::gate_of(&map, *start));
    }

    let ways: Vec<Ways> = starts.iter().map(|s| Ways::from(&map, *s)).collect();
    check_access(&map, &starts, &goals, &ways, &mut survey);
    survey.prospects = (0..starts.len())
        .map(|i| {
            let nearest = |kind: Kind| {
                let goals = goals.iter().filter(move |g| g.kind == kind);
                let mut all: Vec<u32> = goals.filter_map(|g| ways[i].to(&map, g.area)).collect();
                all.sort_unstable();
                all.into_iter()
            };
            let others = starts.iter().enumerate().filter(|(other, _)| *other != i);
            let base = rules.structures[base].size;
            let enemies = others.filter_map(|(_, at)| ways[i].to(&map, Area::around(*at, base)));
            Prospect {
                depot: nearest(Kind::Depot).next(),
                next_depot: nearest(Kind::Depot).nth(1),
                oil: nearest(Kind::Oil).next(),
                landmark: nearest(Kind::Landmark).next(),
                enemy: enemies.min(),
                room: ways[i].room(&map),
            }
        })
        .collect();
    if survey.is_playable() {
        compare(&starts, &mut survey);
    }
    survey
}

/// Stellt Lager und zivile Gebäude auf, wie [`World::new`] es tut, und prüft dabei ihren Platz.
fn place_goals(rules: &Rules, map: &mut Map, survey: &mut Survey) -> Vec<Goal> {
    let depots = map.depots().iter().map(|(at, facing)| Goal {
        name: "Nachschublager".into(),
        area: Area::around(*at, facing.turn(DEPOT_SIZE)),
        kind: Kind::Depot,
    });
    let mut goals: Vec<Goal> = depots.collect();
    for (symbol, at) in map.landmarks() {
        match rules.landmarks.iter().find(|l| l.symbol == *symbol) {
            Some(landmark) => goals.push(Goal {
                name: landmark.name.clone(),
                area: Area::around(*at, landmark.size),
                kind: Kind::Landmark,
            }),
            None => survey.fail(format!("Unbekanntes Zeichen „{symbol}“."), Some(*at)),
        }
    }
    let oil = map.oil_fields().iter().map(|at| Goal {
        name: "Ölfeld".into(),
        area: Area::around(*at, FIELD_SIZE),
        kind: Kind::Oil,
    });
    goals.extend(oil);
    for goal in &goals {
        if !map.is_buildable(goal.area) {
            let text = format!("{}: zu wenig Platz ringsum.", goal.name);
            survey.fail(text, Some(goal.area.centre()));
        }
        // Auf einem Ölfeld steht zu Beginn noch nichts.
        if goal.kind != Kind::Oil {
            map.occupy(goal.area, Facing::default());
        }
    }
    if map.depots().is_empty() {
        survey.remark(false, "Ohne Nachschublager gibt es kaum Einkommen.", None);
    }
    goals
}

fn check_access(map: &Map, starts: &[Vec2], goals: &[Goal], ways: &[Ways], survey: &mut Survey) {
    let Some(first) = ways.first() else { return };
    let mut cut_off = Vec::new();
    for (index, start) in starts.iter().enumerate().skip(1) {
        // Wer den ersten nicht erreicht, wird auch von ihm nicht erreicht.
        if !first.reach(map, *start) {
            cut_off.push(index);
            let text = format!("Von Startplatz {} führt kein Weg zu Platz 1.", index + 1);
            survey.fail(text, Some(*start));
        }
    }
    for goal in goals {
        let is_missed = |(index, way): (usize, &Ways)| {
            !cut_off.contains(&index) && way.to(map, goal.area).is_none()
        };
        if ways.iter().enumerate().any(is_missed) {
            let text = format!("{}: Hierher führt kein Weg.", goal.name);
            survey.fail(text, Some(goal.area.centre()));
        }
    }
}

/// Meldet Startplätze, die es deutlich weiter haben als der beste oder viel weniger Bauland.
fn compare(starts: &[Vec2], survey: &mut Survey) {
    type Way = fn(&Prospect) -> Option<u32>;
    let ways: [(&str, Way); 5] = [
        ("zum nächsten Nachschublager", |p| p.depot),
        ("zum zweiten Nachschublager", |p| p.next_depot),
        ("zum nächsten Ölfeld", |p| p.oil),
        ("zum nächsten zivilen Gebäude", |p| p.landmark),
        ("zum nächsten Gegner", |p| p.enemy),
    ];
    let prospects = survey.prospects.clone();
    for (name, way) in ways {
        let Some(best) = prospects.iter().filter_map(way).min() else {
            continue;
        };
        let limit = best + SLACK_M.max(best * SLACK_PERCENT / 100);
        for (index, prospect) in prospects.iter().enumerate() {
            if let Some(length) = way(prospect).filter(|length| *length > limit) {
                let place = index + 1;
                let text =
                    format!("Startplatz {place}: {length} m {name}, der beste hat {best} m.");
                survey.remark(false, text, Some(starts[index]));
            }
        }
    }
    let most = prospects.iter().map(|p| p.room).max().unwrap_or(0);
    for (index, prospect) in prospects.iter().enumerate() {
        if prospect.room * 100 < most * LEAST_ROOM {
            let share = prospect.room * 100 / most.max(1);
            let text = format!(
                "Startplatz {}: nur {share} % so viel Bauland wie der beste.",
                index + 1
            );
            survey.remark(false, text, Some(starts[index]));
        }
    }
}

/// Wie weit es von einem Startplatz aus zu jeder Zelle ist, für Fahrzeuge auf Rädern.
struct Ways {
    /// Zehntel Zellen, `u32::MAX` heißt unerreichbar
    cells: Vec<u32>,
}

impl Ways {
    fn from(map: &Map, start: Vec2) -> Self {
        Self {
            cells: map.distances(start, Gait::Driving),
        }
    }

    /// Meter bis zu einer Zelle neben der Fläche
    fn to(&self, map: &Map, area: Area) -> Option<u32> {
        let around = area.grown(2).cells().filter(|c| map.contains(*c));
        let nearest = around.map(|c| self.cells[map.index(c)]).min()?;
        (nearest < u32::MAX).then(|| nearest * CELL_SIZE as u32 / 10)
    }

    /// Liegt der andere Startplatz im selben Gebiet? Seine Mitte ist bebaut, darum zählt der Weg hinaus.
    fn reach(&self, map: &Map, start: Vec2) -> bool {
        let out = map.exit(start, Gait::Driving);
        out.is_some_and(|out| self.to(map, Area::around(out, (1, 1))).is_some())
    }

    /// Zellen in der Nähe, auf denen man bauen kann
    fn room(&self, map: &Map) -> u32 {
        let near = |c: &(i32, i32)| {
            self.cells[map.index(*c)] <= HOME_REACH * 10 / CELL_SIZE as u32
                && map.is_building_ground(*c)
        };
        map.area().cells().filter(near).count() as u32
    }
}

/// Wer sich in Messungen gerade ablenken lässt: Jeder setzt zufällig, aber wiederholbar bis zu sechs Sekunden
/// aus. Sonst liefe jede Partie fast gleich ab, und ein paar Ticks beim Aufbau entschieden darüber, wer immer
/// gewinnt.
pub struct Distractions {
    rng: Rng,
    until: Vec<u32>,
}

impl Distractions {
    pub fn new(rng: Rng, players: usize) -> Self {
        let until = vec![0; players];
        Self { rng, until }
    }

    /// Wer in diesem Tick entscheidet, je Spieler
    pub fn attentive(&mut self, tick: u32) -> impl Iterator<Item = bool> {
        if tick.is_multiple_of(3 * TICKS_PER_SECOND) {
            for until in &mut self.until {
                if self.rng.below(3) == 0 {
                    *until = tick + self.rng.below(6 * TICKS_PER_SECOND);
                }
            }
        }
        self.until.iter().map(move |until| tick >= *until)
    }
}

/// Lässt den Computer auf allen Startplätzen gegen sich selbst spielen, jeder für sich und alle mit derselben
/// Nation. Liefert den Startplatz des Siegers. Aufeinanderfolgende `number` wechseln Nation, Schwerpunkt
/// und Reihenfolge der Spieler. Läuft, bis `goes_on` nein sagt.
pub fn trial(
    rules: &Arc<Rules>,
    scenario: &Scenario,
    text: &str,
    number: u32,
    goes_on: impl Fn() -> bool,
) -> Result<Option<usize>, DataError> {
    let map = Map::from_text(text)?;
    let count = map.starts().len();
    let turn = number as usize;
    let faction = Faction::ALL[turn % Faction::ALL.len()];
    let focus = Focus::ALL[turn / Faction::ALL.len() % Focus::ALL.len()];
    let mut scenario = scenario.clone();
    scenario.seed = 7000 + u64::from(number);
    scenario.players = vec![faction; count];
    scenario.teams = vec![0; count];
    scenario.starts = (0..count).map(|i| (i + turn) % count).collect();
    let starts = scenario.starts.clone();
    let mut world = World::new(rules.clone(), map, &scenario)?;
    let players = (0..count as u8).map(PlayerId);
    let mut computers: Vec<Computer> = players
        .map(|p| Computer::new(p, Difficulty::Medium, focus))
        .collect();
    let mut distractions = Distractions::new(Rng::new(number.into()), count);
    while world.winner().is_none() && world.tick() < LONGEST_TRIAL && goes_on() {
        let players = computers
            .iter_mut()
            .zip(distractions.attentive(world.tick()));
        let attentive = players.filter(|(_, is_attentive)| *is_attentive);
        let commands: Vec<_> = attentive.flat_map(|(c, _)| c.commands(&world)).collect();
        world.step(&commands);
    }
    let winner = world.winner();
    Ok(winner.map(|p| starts[usize::from(p.0)]))
}

/// Weicht die Zahl der Siege stärker ab, als der Zufall erklärt? `wins` zählt je Startplatz.
pub fn is_lopsided(wins: &[u32]) -> bool {
    // Schranken des Chi-Quadrat-Tests für zwei bis acht Startplätze: Darüber liegt eine faire Karte nur in
    // einem von zwanzig Fällen. In Hundertsteln.
    const LIMITS: [u32; 7] = [384, 599, 781, 949, 1107, 1259, 1407];
    let total: u32 = wins.iter().sum();
    let (Some(limit), 1..) = (LIMITS.get(wins.len().wrapping_sub(2)), total) else {
        return false;
    };
    let expected = Fx::from_num(total) / Fx::from_num(wins.len());
    let off = wins.iter().map(|won| Fx::from_num(*won) - expected);
    off.map(|off| off * off).sum::<Fx>() * 100 > expected * Fx::from_num(*limit)
}
