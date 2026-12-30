// SPDX-License-Identifier: GPL-3.0-or-later
//! Eine ganze Partie: die Welt, die Computergegner und alles, was die Spieler befohlen haben.
//!
//! Weil die Simulation deterministisch ist, genügen Aufstellung und Befehle, um eine Partie noch
//! einmal ablaufen zu lassen. Ein Spielstand enthält zusätzlich den ganzen Zustand, damit er sofort
//! geladen ist.

use std::hash::Hasher;
use std::sync::Arc;

use serde::{Deserialize, Serialize};

use crate::chronicle::Chronicle;
use crate::computer::{Computer, Difficulty, Focus, Stance, Strategy};
use crate::hash::StateHasher;
use crate::map::Map;
use crate::rules::{DataError, Rules};
use crate::scenario::Scenario;
use crate::world::{PlayerCommand, PlayerId, TICKS_PER_SECOND, World};

/// Erhöhen, sobald sich der Aufbau des Zustands oder das Verhalten der Simulation ändert. Ältere
/// Spielstände lassen sich danach nicht mehr laden.
const FORMAT: u32 = 6;
/// Damit beginnt jede Datei.
const MAGIC: [u8; 4] = *b"C2KG";
/// In diesem Abstand merkt sich [`Marks`] zu Beginn den Stand. Dazwischen rechnet eine Wiederholung in einem
/// Augenblick.
const MARK_INTERVAL: u32 = 60 * TICKS_PER_SECOND;
/// Mehr Stände behält sie nie. Sind es so viele, fällt jeder zweite weg, und der Abstand verdoppelt sich.
const MOST_MARKS: usize = 24;

/// Ein Computergegner, wie ihn jemand vor der Partie wählt. Was offen bleibt, wird ausgelost.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Opponent {
    pub level: Difficulty,
    pub stance: Option<Stance>,
    pub focus: Option<Focus>,
}

impl From<Difficulty> for Opponent {
    fn from(level: Difficulty) -> Self {
        Self {
            level,
            stance: None,
            focus: None,
        }
    }
}

impl Opponent {
    /// Setzt ihn auf diesen Platz.
    pub fn join(self, world: &mut World, player: PlayerId, seed: u64) -> Computer {
        world.subsidize(player, self.level.subsidy());
        let strategy = Strategy::draw(self.stance, self.focus, seed, player);
        Computer::with(player, self.level, strategy)
    }
}

/// Alles, woraus eine Partie entsteht.
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Setup {
    pub scenario: Scenario,
    /// Inhalt der Kartendatei
    pub map: String,
    /// Der Computer je Spieler. Bei `None` gibt ein Mensch die Befehle.
    pub computers: Vec<Option<Opponent>>,
}

/// Was außer den Befehlen in eine laufende Partie eingreift
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum Change {
    /// Von jetzt an gibt dieser Computer die Befehle eines Spielers, bei `None` wieder ein Mensch.
    Computer(PlayerId, Option<Opponent>),
}

/// Alles, was in einem Tick zu tun ist. Bei gleicher Aufstellung und gleichen Zügen verläuft eine Partie
/// überall gleich.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct Turn {
    pub commands: Vec<PlayerCommand>,
    pub changes: Vec<Change>,
}

impl Turn {
    fn is_empty(&self) -> bool {
        self.commands.is_empty() && self.changes.is_empty()
    }
}

/// Zug eines Ticks
#[derive(Clone, Debug, Serialize, Deserialize)]
struct Entry {
    tick: u32,
    turn: Turn,
}

/// Eine laufende Partie oder die Wiederholung einer früheren
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Game {
    setup: Setup,
    world: World,
    computers: Vec<Computer>,
    /// Was die Menschen befohlen haben
    log: Vec<Entry>,
    chronicle: Chronicle,
    /// Bei einer Wiederholung: wann die Aufzeichnung endet und wie weit das Protokoll abgespielt ist
    replay: Option<(u32, usize)>,
}

impl Game {
    pub fn new(rules: Arc<Rules>, setup: Setup) -> Result<Self, DataError> {
        let map = Map::from_text(&setup.map)?;
        let mut world = World::new(rules, map, &setup.scenario)?;
        let seed = setup.scenario.seed;
        let players = (0..setup.scenario.players.len() as u8).map(PlayerId);
        let computers = players.zip(&setup.computers);
        let computers = computers
            .filter_map(|(player, computer)| Some((*computer)?.join(&mut world, player, seed)))
            .collect();
        Ok(Self {
            computers,
            chronicle: Chronicle::new(&world),
            setup,
            world,
            log: Vec::new(),
            replay: None,
        })
    }

    pub fn world(&self) -> &World {
        &self.world
    }

    pub fn setup(&self) -> &Setup {
        &self.setup
    }

    pub fn chronicle(&self) -> &Chronicle {
        &self.chronicle
    }

    /// Stufe des Computers, der gerade auf diesem Platz sitzt
    pub fn level(&self, player: PlayerId) -> Option<Difficulty> {
        let computer = self.computers.iter().find(|c| c.player() == player);
        computer.map(Computer::level)
    }

    /// Seit welchem Tick dieser Computer welche Strategie verfolgt. Bei Menschen leer.
    pub fn strategies(&self, player: PlayerId) -> &[(u32, Strategy)] {
        let computer = self.computers.iter().find(|c| c.player() == player);
        computer.map_or(&[], Computer::history)
    }

    pub fn is_replay(&self) -> bool {
        self.replay.is_some()
    }

    /// Prüfsumme der Aufstellung samt Startwert
    pub fn fingerprint(&self) -> u64 {
        checksum(&postcard::to_allocvec(&self.setup).unwrap_or_default())
    }

    /// Letzter Tick der Aufzeichnung, wenn das eine Wiederholung ist
    pub fn end(&self) -> Option<u32> {
        self.replay.map(|(end, _)| end)
    }

    /// Rechnet einen Tick. Eine Wiederholung nimmt keine Befehle an, sie kennt ihre schon, und an ihrem
    /// Ende bleibt sie stehen. Liefert, ob es weiterging.
    pub fn step(&mut self, commands: Vec<PlayerCommand>) -> bool {
        self.play(Turn {
            commands,
            changes: Vec::new(),
        })
    }

    /// Wie [`Self::step`], aber auch mit Wechseln zwischen Mensch und Computer
    pub fn play(&mut self, turn: Turn) -> bool {
        let tick = self.world.tick();
        let turn = match &mut self.replay {
            Some((end, _)) if tick >= *end => return false,
            Some((_, next)) => match self.log.get(*next).filter(|e| e.tick == tick) {
                Some(entry) => {
                    *next += 1;
                    entry.turn.clone()
                }
                None => Turn::default(),
            },
            None => {
                if !turn.is_empty() {
                    let turn = turn.clone();
                    self.log.push(Entry { tick, turn });
                }
                turn
            }
        };
        for Change::Computer(player, opponent) in turn.changes {
            self.seat(player, opponent);
        }
        let mut commands = turn.commands;
        for computer in &mut self.computers {
            commands.extend(computer.commands(&self.world));
        }
        self.world.step(&commands);
        self.chronicle.note(&self.world);
        true
    }

    /// Setzt einen Computer oder einen Menschen auf diesen Platz.
    fn seat(&mut self, player: PlayerId, opponent: Option<Opponent>) {
        if self.world.player(player).is_none() {
            return;
        }
        self.computers.retain(|c| c.player() != player);
        self.world.subsidize(player, 0);
        if let Some(opponent) = opponent {
            let seed = self.setup.scenario.seed;
            let computer = opponent.join(&mut self.world, player, seed);
            self.computers.push(computer);
        }
        // Die Reihenfolge ihrer Befehle soll nicht davon abhängen, wer wann kam.
        self.computers.sort_by_key(|c| c.player().0);
    }

    /// Dieselbe Partie noch einmal von vorn, bis hierher
    pub fn replay(&self) -> Result<Self, DataError> {
        let end = self.replay.map_or(self.world.tick(), |(end, _)| end);
        let mut game = Self::new(self.world.shared_rules(), self.setup.clone())?;
        game.log = self.log.clone();
        game.replay = Some((end, 0));
        Ok(game)
    }

    /// Inhalt eines Spielstands
    pub fn save(&self) -> Result<Vec<u8>, DataError> {
        let state = postcard::to_allocvec(self);
        let state = state.map_err(|e| DataError(format!("Speichern: {e}")))?;
        let mut bytes = MAGIC.to_vec();
        bytes.extend(FORMAT.to_le_bytes());
        bytes.extend(self.world.rules().checksum.to_le_bytes());
        bytes.extend(checksum(&state).to_le_bytes());
        bytes.extend(state);
        Ok(bytes)
    }

    pub fn load(rules: Arc<Rules>, bytes: &[u8]) -> Result<Self, DataError> {
        let broken = || DataError("Der Spielstand ist beschädigt".into());
        let (magic, rest) = bytes.split_first_chunk::<4>().ok_or_else(broken)?;
        let (format, rest) = rest.split_first_chunk::<4>().ok_or_else(broken)?;
        let (data, rest) = rest.split_first_chunk::<8>().ok_or_else(broken)?;
        let (sum, state) = rest.split_first_chunk::<8>().ok_or_else(broken)?;
        if *magic != MAGIC {
            return Err(DataError("Das ist kein Spielstand".into()));
        }
        if u32::from_le_bytes(*format) != FORMAT || u64::from_le_bytes(*data) != rules.checksum {
            let message = "Der Spielstand stammt aus einer anderen Version des Spiels";
            return Err(DataError(message.into()));
        }
        if u64::from_le_bytes(*sum) != checksum(state) {
            return Err(broken());
        }
        let mut game: Self = postcard::from_bytes(state).map_err(|_| broken())?;
        game.world.set_rules(rules);
        Ok(game)
    }
}

/// Zwischenstände einer Partie. Von ihnen aus kommt eine Wiederholung schnell an jede andere Stelle, auch
/// zurück.
#[derive(Debug)]
pub struct Marks {
    games: Vec<Game>,
    interval: u32,
}

impl Default for Marks {
    fn default() -> Self {
        Self {
            games: Vec::new(),
            interval: MARK_INTERVAL,
        }
    }
}

impl Marks {
    /// Merkt sich den Stand, wenn seit dem letzten genug Zeit vergangen ist.
    pub fn note(&mut self, game: &Game) {
        let tick = game.world.tick();
        let is_new = self.games.last().is_none_or(|m| m.world.tick() < tick);
        if !is_new || !tick.is_multiple_of(self.interval) {
            return;
        }
        // Die Befehle stehen im Original, einmal genügt.
        self.games.push(Game {
            log: Vec::new(),
            ..game.clone()
        });
        if self.games.len() >= MOST_MARKS {
            self.interval *= 2;
            let interval = self.interval;
            self.games
                .retain(|m| m.world.tick().is_multiple_of(interval));
        }
    }

    /// Wiederholung dieser Partie, so weit vorgespult, wie es ohne Rechnen geht, höchstens bis `tick`
    pub fn before(&self, game: &Game, tick: u32) -> Result<Game, DataError> {
        let is_replay = game.is_replay();
        let mut known = self.games.iter().filter(|m| m.world.tick() <= tick);
        // Läuft die Wiederholung schon kurz davor, spielt sie einfach weiter.
        let now = game.world.tick();
        let known = known.next_back();
        if is_replay && now <= tick && known.is_none_or(|m| m.world.tick() <= now) {
            return Ok(game.clone());
        }
        let Some(mark) = known else {
            return game.replay();
        };
        let begin = mark.world.tick();
        let next = game.log.partition_point(|e| e.tick < begin);
        Ok(Game {
            log: game.log.clone(),
            replay: Some((game.end().unwrap_or(now), next)),
            ..mark.clone()
        })
    }
}

fn checksum(bytes: &[u8]) -> u64 {
    let mut hasher = StateHasher::default();
    hasher.write(bytes);
    hasher.finish()
}
