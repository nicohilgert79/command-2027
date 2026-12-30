// SPDX-License-Identifier: GPL-3.0-or-later
//! Dünne Schicht zwischen Simulationskern und Godot.
//!
//! Godot zeigt nur an und schickt Befehle. Umrechnungen in Fließkommazahlen passieren
//! ausschließlich hier und fließen nie in die Simulation zurück, außer als Zielpunkt eines
//! Befehls, der danach als Festkommazahl weitergegeben wird.
//!
//! Achsen: Die Simulation rechnet in x/y. In Godot wird daraus x/z, die Höhe ist dort y.

use std::collections::BTreeMap;
use std::f64::consts::TAU;
use std::sync::Arc;
use std::time::Instant;

use godot::prelude::*;
use rts_sim::ground::{Footing, Ground};
use rts_sim::map::{CELL_SIZE, Facing, Terrain, Wall};
use rts_sim::projects::Gear;
use rts_sim::rules::{
    Annex, Care, DamageKind, DataError, Faction, Flight, Form, Mobility, Role, RuleFiles,
    StructureType, UnitType,
};
use rts_sim::survey::{is_lopsided, survey};
use rts_sim::world::{
    Barrier, CLAIM_TICKS, Depot, Disclosure, Duel, Expense, FALL_TICKS, FELLING, Goal, Habit, Hold,
    Order, PipelineProblem, Refusal, SMOKE_RELOAD, Source, Stage, Structure, Task, Terms, Thing,
    Unit, View,
};
use rts_sim::{
    Angle, Area, Bonus, Change, Command, Deed, Difficulty, EntityId, Event, Focus, Fx, Game, Map,
    Marks, Opponent, PlayerCommand, PlayerId, Rules, Sample, Scenario, Setup, Stance,
    TICKS_PER_SECOND, Turn, Vec2, World,
};

mod network;
mod trials;

use network::{Line, RtsNetwork};
use trials::Trials;

struct RtsExtension;

#[gdextension]
unsafe impl ExtensionLibrary for RtsExtension {}

/// So viele Sekunden dürfen Frieden und Zeitlimit höchstens dauern.
const LONGEST_TERM: u32 = 24 * 60 * 60;

/// So viele Ticks werden pro Bild höchstens nachgeholt. Danach läuft das Spiel langsamer,
/// statt sich an einem Rückstand festzufressen.
const MAX_CATCH_UP: f64 = 5.0;

/// Helligkeit im Nebel von 0 bis 1: noch nie gesehen, erkundet, einsehbar.
const UNEXPLORED: f32 = 0.0;
const EXPLORED: f32 = 0.42;
const VISIBLE: f32 = 1.0;
/// So viel ändert sich die Helligkeit pro Sekunde.
const FADE_SPEED: f32 = 1.6;

/// Lage einer Einheit am Ende des vorigen Ticks, zum Überblenden zwischen zwei Ticks.
struct Pose {
    id: EntityId,
    pos: Vec2,
    heading: Angle,
    gun: Angle,
}

struct Session {
    game: Game,
    /// Zwischenstände, von denen aus die Wiederholung an andere Stellen springt
    marks: Marks,
    previous: Vec<Pose>,
    commands: Vec<PlayerCommand>,
    events: Array<VarDictionary>,
    /// Dargestellte Helligkeit jeder Zelle, nähert sich dem Stand der Simulation an.
    fog: Vec<f32>,
    /// Vergangene, noch nicht simulierte Zeit in Ticks.
    clock: f64,
}

/// Eine laufende Partie. Methoden mit Text als Ergebnis liefern bei Erfolg einen leeren Text,
/// sonst die Fehlermeldung.
#[derive(GodotClass)]
#[class(init, base=RefCounted)]
struct RtsSimulation {
    /// Spieler, dessen Sicht Einheiten, Ereignisse und Nebel zeigen. Bei -1 ist alles zu sehen.
    #[var]
    viewer: i32,
    rules: Option<Arc<Rules>>,
    game: Option<Session>,
    trials: Option<Trials>,
    /// Verbindung zu den anderen, wenn die Partie über das Netz läuft
    line: Option<Line>,
}

#[godot_api]
impl RtsSimulation {
    /// Liest die Spielregeln. `files` ordnet den Namen der Dateien aus `game/data` ohne Endung ihren
    /// Inhalt zu.
    #[func]
    fn load_rules(&mut self, files: VarDictionary) -> GString {
        let text = |name: &str| {
            let text = files.get(name).and_then(|t| t.try_to::<String>().ok());
            text.unwrap_or_default()
        };
        match Rules::from_ron(&RuleFiles {
            units: &text("units"),
            weapons: &text("weapons"),
            damage: &text("damage"),
            structures: &text("structures"),
            upgrades: &text("upgrades"),
            terrain: &text("terrain"),
            ranks: &text("ranks"),
            landmarks: &text("landmarks"),
            houses: &text("houses"),
            projects: &text("projects"),
        }) {
            Ok(rules) => {
                self.rules = Some(Arc::new(rules));
                GString::new()
            }
            Err(error) => message(&error),
        }
    }

    #[func]
    fn faction_names(&self) -> PackedStringArray {
        Faction::ALL.iter().map(|f| f.name().into()).collect()
    }

    /// Abstand der Werte aus [`Self::course`].
    #[constant]
    const HISTORY_SECONDS: i32 = (rts_sim::chronicle::INTERVAL / TICKS_PER_SECOND) as i32;

    /// Ränge in aufsteigender Reihenfolge: `name` und `effects`, ein Text je Zuschlag.
    #[func]
    fn ranks(&self) -> Array<VarDictionary> {
        let ranks = self.rules.iter().flat_map(|r| &r.ranks);
        ranks
            .map(|rank| {
                vdict! {
                    "name" => rank.name.as_str(),
                    "effects" => &describe(rank.bonus),
                }
            })
            .collect()
    }

    /// Bilanz eines Spielers. `best_kind` ist der Typ seiner erfolgreichsten Einheit oder -1.
    #[func]
    fn record(&self, player: u8) -> VarDictionary {
        let game = self.game.as_ref();
        let Some(player) = game.and_then(|g| g.world().player(PlayerId(player))) else {
            return VarDictionary::new();
        };
        let record = &player.record;
        vdict! {
            "produced" => record.produced,
            "units_lost" => record.units_lost,
            "units_destroyed" => record.units_destroyed,
            // Was alles Zerstörte gekostet hat
            "worth" => record.worth,
            "structures_lost" => record.structures_lost,
            "structures_destroyed" => record.structures_destroyed,
            "delivered" => record.delivered,
            "lost_worth" => record.lost_worth,
            // Je Posten in der Reihenfolge von `source_names` und `expense_names`
            "income" => &amounts(record.ledger.income()),
            "spent" => &amounts(record.ledger.spent()),
            // Je Typ drei Zahlen: Art (`UNIT`, `STRUCTURE`), Index und Anzahl
            "built" => &tally(&record.built),
            "lost" => &tally(&record.lost),
            // Je Paar sechs Zahlen: Art und Index des Siegers, Besitzer, Art und Index des Opfers, Anzahl
            "duels" => &duels(&record.duels),
            "best_kind" => index(record.best.map(|(kind, _)| kind)),
            "best_worth" => record.best.map_or(0, |(_, worth)| worth),
        }
    }

    /// Arten in `built`, `lost` und `duels` aus [`Self::record`]: Einheit, Gebäude oder Schlag. Der Index
    /// dazu gehört zu `unit_types`, `structure_types` oder `weapon_types`.
    #[constant]
    const UNIT: i32 = 0;
    #[constant]
    const STRUCTURE: i32 = 1;
    #[constant]
    const STRIKE: i32 = 2;

    /// Woher Nachschub kommt, siehe `income` in [`Self::record`]
    #[func]
    fn source_names(&self) -> PackedStringArray {
        Source::ALL.iter().map(|s| s.name().into()).collect()
    }

    /// Wofür er ausgegeben wird, siehe `spent` in [`Self::record`]
    #[func]
    fn expense_names(&self) -> PackedStringArray {
        Expense::ALL.iter().map(|e| e.name().into()).collect()
    }

    /// Verlauf eines Spielers in festen Abständen seit Beginn. `strength` ist der Wert seiner bewaffneten
    /// Einheiten, beschädigte zählen nur mit dem Anteil, der ihnen geblieben ist. `income`, `spent`, `lost`
    /// und `destroyed` sind Summen seit Beginn.
    #[func]
    fn course(&self, player: u8) -> VarDictionary {
        let game = self.game.as_ref();
        let samples = game.map_or(&[][..], |g| g.game.chronicle().history(PlayerId(player)));
        let series = |value: fn(&Sample) -> u32| -> PackedFloat32Array {
            samples.iter().map(|s| value(s) as f32).collect()
        };
        vdict! {
            "strength" => &series(|s| s.strength),
            "income" => &series(|s| s.income),
            "spent" => &series(|s| s.spent),
            "lost" => &series(|s| s.lost),
            "destroyed" => &series(|s| s.destroyed),
        }
    }

    /// Denkwürdige Augenblicke der Partie: `seconds`, `player`, `position`, `type` (`built`, `fallen`,
    /// `captured`, `razed`, `researched`, `strike`, `beaten`) und `kind`, der Index des Gebäudes, des zivilen Gebäudes,
    /// der Stufe oder der Waffe. Erst nach der Partie zeigen, vorher verriete es den Gegner.
    #[func]
    fn moments(&self) -> Array<VarDictionary> {
        let moments = self.game.iter().flat_map(|g| g.game.chronicle().moments());
        moments
            .map(|moment| {
                let (name, kind) = match moment.deed {
                    Deed::Built(kind) => ("built", Some(kind)),
                    Deed::Fallen(kind) => ("fallen", Some(kind)),
                    Deed::Captured(kind) => ("captured", Some(kind)),
                    Deed::Razed(kind) => ("razed", Some(kind)),
                    Deed::Researched(kind) => ("researched", Some(kind)),
                    Deed::Strike(kind) => ("strike", Some(kind)),
                    Deed::Beaten => ("beaten", None),
                };
                vdict! {
                    "seconds" => seconds(moment.tick),
                    "player" => i32::from(moment.player.0),
                    "position" => point(moment.at),
                    "type" => name,
                    "kind" => index(kind),
                }
            })
            .collect()
    }

    /// Die `most` größten Gefechte in zeitlicher Reihenfolge: `begin` und `end` in Sekunden, `position` und
    /// `lost`, der Wert der Verluste je Spieler.
    #[func]
    fn battles(&self, most: u32) -> Array<VarDictionary> {
        let battles = self.game.iter();
        let battles = battles.flat_map(|g| g.game.chronicle().battles(most as usize));
        battles
            .map(|battle| {
                vdict! {
                    "begin" => seconds(battle.begin),
                    "end" => seconds(battle.end),
                    "position" => point(battle.at),
                    "lost" => &amounts(&battle.lost),
                }
            })
            .collect()
    }

    /// Schwierigkeitsgrade für [`Self::start`]. Bekommt der Computer dabei mehr Nachschub als ein Mensch, steht
    /// es im Namen.
    #[func]
    fn difficulty_names(&self) -> PackedStringArray {
        let title = |level: Difficulty| match level.subsidy() {
            0 => level.name().into(),
            more => GString::from(&format!("{} +{more} %", level.name())),
        };
        Difficulty::ALL.into_iter().map(title).collect()
    }

    /// Haltungen des Computers für [`Self::start`]
    #[func]
    fn stance_names(&self) -> PackedStringArray {
        Stance::ALL.iter().map(|s| s.name().into()).collect()
    }

    /// Schwerpunkte des Computers für [`Self::start`]
    #[func]
    fn focus_names(&self) -> PackedStringArray {
        Focus::ALL.iter().map(|f| f.name().into()).collect()
    }

    /// Wie dieser Computer gespielt hat: `seconds`, `stance` und `focus` für den Anfang und jeden Wechsel. Bei
    /// Menschen leer. Erst nach der Partie zeigen, vorher verriete es seine Pläne.
    #[func]
    fn strategies(&self, player: u8) -> Array<VarDictionary> {
        let history = self.game.iter();
        let history = history.flat_map(|g| g.game.strategies(PlayerId(player)));
        history
            .map(|(tick, strategy)| {
                vdict! {
                    "seconds" => f64::from(*tick) / f64::from(TICKS_PER_SECOND),
                    "stance" => index(Stance::ALL.iter().position(|s| *s == strategy.stance)),
                    "focus" => index(Focus::ALL.iter().position(|f| *f == strategy.focus)),
                }
            })
            .collect()
    }

    /// Beginnt eine Partie. `seats` nennt je Spieler `faction`, `team` (0 heißt allein), `start` (Startplatz
    /// ab 0) und `computer`, die Stufe des Computers. Bei -1 gibt er keine Befehle, und ein Mensch kann
    /// welche geben. `stance` und `focus` legen die Spielweise des Computers fest, sonst wird sie ausgelost. Eine leere Liste übernimmt die Fraktionen aus dem Szenario. `seed` bestimmt den
    /// Zufall und die Spielweise des Computers.
    #[func]
    fn start(
        &mut self,
        scenario: String,
        map: String,
        seats: Array<VarDictionary>,
        terms: VarDictionary,
        seed: u32,
    ) -> GString {
        let setup = set_up(&scenario, map, &seats, &terms, seed);
        let game = setup.and_then(|setup| Game::new(self.known_rules()?, setup));
        self.open(game)
    }

    /// Baut die Partie auf, die der Gastgeber begonnen hat oder deren Stand er geschickt hat. Danach laufen
    /// alle Befehle und Züge über `network`. Ist alles zu sehen, folgt [`RtsNetwork::loaded`].
    #[func]
    fn open_online(&mut self, network: Gd<RtsNetwork>) -> GString {
        let network = network.bind();
        let game = self.known_rules().and_then(|rules| network.build(rules));
        let problem = self.open(game);
        if problem.is_empty() {
            self.line = network.line();
        }
        problem
    }

    /// Trennt die Partie vom Netz. Alle anderen Menschen vertritt von jetzt an der Computer.
    #[func]
    fn go_offline(&mut self) {
        let (Some(line), Some(game)) = (self.line.take(), &mut self.game) else {
            return;
        };
        let line = line.borrow();
        let others = line.seats().iter().filter(|(who, _)| *who != line.me());
        let others = others.filter(|(_, player)| game.game.level(*player).is_none());
        let deputy = Some(Opponent::from(Difficulty::Medium));
        let changes = others.map(|(_, player)| Change::Computer(*player, deputy));
        game.game.play(Turn {
            commands: Vec::new(),
            changes: changes.collect(),
        });
    }

    #[func]
    fn is_online(&self) -> bool {
        self.line.is_some()
    }

    /// Startplätze einer Karte in Metern
    #[func]
    fn starts(map: String) -> PackedVector2Array {
        let map = Map::from_text(&map);
        map.map_or(PackedVector2Array::new(), |map| {
            map.starts().iter().copied().map(point).collect()
        })
    }

    /// Prüft eine Karte: `remarks` mit `text`, `is_fatal` (damit beginnt keine Partie) und `position`
    /// (oder null), dazu `prospects` mit den Fahrwegen jedes Startplatzes in Metern, -1 ohne Weg, und
    /// `room`, seinem Bauland in Zellen.
    #[func]
    fn survey(&self, scenario: String, map: String) -> VarDictionary {
        let scenario = Scenario::from_ron(&scenario);
        let (Ok(rules), Ok(scenario)) = (self.known_rules(), scenario) else {
            return VarDictionary::new();
        };
        let result = survey(&rules, &map, &scenario.base);
        let remarks = result.remarks.iter().map(|remark| {
            vdict! {
                "text" => remark.text.as_str(),
                "is_fatal" => remark.is_fatal,
                "position" => &remark.at.map(point).map_or(Variant::nil(), |at| at.to_variant()),
            }
        });
        let way = |way: Option<u32>| way.map_or(-1, i64::from);
        let prospects = result.prospects.iter().map(|prospect| {
            vdict! {
                "depot" => way(prospect.depot),
                "next_depot" => way(prospect.next_depot),
                "oil" => way(prospect.oil),
                "landmark" => way(prospect.landmark),
                "enemy" => way(prospect.enemy),
                "room" => prospect.room,
            }
        });
        vdict! {
            "remarks" => &remarks.collect::<Array<VarDictionary>>(),
            "prospects" => &prospects.collect::<Array<VarDictionary>>(),
        }
    }

    /// Lässt nebenher Computer auf dieser Karte gegeneinander spielen, jeden für sich und alle mit derselben
    /// Nation. Den Stand liefert [`Self::trials`].
    #[func]
    fn start_trials(&mut self, scenario: String, map: String, matches: u32) -> GString {
        self.trials = None;
        let places = Map::from_text(&map).map(|m| m.starts().len());
        let parts = (self.known_rules(), Scenario::from_ron(&scenario), places);
        match parts {
            (Ok(rules), Ok(scenario), Ok(places)) => {
                self.trials = Some(Trials::start(&rules, &scenario, &map, places, matches));
                GString::new()
            }
            (Err(error), _, _) | (_, Err(error), _) | (_, _, Err(error)) => message(&error),
        }
    }

    /// Stand der Probepartien: `played`, `total`, `undecided`, `wins` je Startplatz, `is_lopsided`, wenn der
    /// Zufall den Unterschied nicht mehr erklärt, und `error`. Leer, wenn keine liefen.
    #[func]
    fn trials(&self) -> VarDictionary {
        let Some(trials) = &self.trials else {
            return VarDictionary::new();
        };
        let tally = trials.tally();
        let wins: PackedInt32Array = tally.wins.iter().map(|w| *w as i32).collect();
        vdict! {
            "played" => tally.played,
            "total" => trials.total,
            "undecided" => tally.undecided,
            "wins" => &wins,
            "is_lopsided" => is_lopsided(&tally.wins),
            "error" => tally.error.as_str(),
        }
    }

    #[func]
    fn stop_trials(&mut self) {
        self.trials = None;
    }

    /// Inhalt eines Spielstands, leer ohne Partie
    #[func]
    fn save(&self) -> PackedByteArray {
        let state = self.game.as_ref().and_then(|g| g.game.save().ok());
        state.map_or(PackedByteArray::new(), PackedByteArray::from)
    }

    #[func]
    fn load(&mut self, state: PackedByteArray) -> GString {
        let rules = self.known_rules();
        let game = rules.and_then(|rules| Game::load(rules, state.as_slice()));
        self.open(game)
    }

    /// Zeigt die laufende oder geladene Partie noch einmal von Anfang an.
    #[func]
    fn replay(&mut self) -> GString {
        let missing = || DataError("Es gibt keine Partie".into());
        let game = self.game.as_ref().ok_or_else(missing);
        let game = game.and_then(|g| g.game.replay());
        self.reopen(game)
    }

    /// Erkennt dieselbe Partie wieder, auch nach dem Laden. Zwei verschiedene gleichen sich nie.
    #[func]
    fn fingerprint(&self) -> GString {
        let game = self.game.as_ref();
        game.map_or(GString::new(), |g| {
            GString::from(&format!("{:016x}", g.game.fingerprint()))
        })
    }

    /// Macht aus der Partie eine Wiederholung und stellt sie so nah vor diesen Tick, wie es ohne Rechnen
    /// geht. Den Rest holt [`Self::catch_up`] nach.
    #[func]
    fn jump(&mut self, tick: u32) -> GString {
        let missing = || DataError("Es gibt keine Partie".into());
        let game = self.game.as_ref().ok_or_else(missing);
        let game = game.and_then(|g| g.marks.before(&g.game, tick));
        self.reopen(game)
    }

    /// Rechnet eine Wiederholung ohne Bild und Ereignisse bis zu diesem Tick weiter, höchstens so viele
    /// Millisekunden lang. Liefert, ob sie dort ist.
    #[func]
    fn catch_up(&mut self, tick: u32, milliseconds: u32) -> bool {
        let Some(session) = &mut self.game else {
            return true;
        };
        let begin = Instant::now();
        while session.game.world().tick() < tick {
            if begin.elapsed().as_millis() >= u128::from(milliseconds) {
                return false;
            }
            if !session.game.step(Vec::new()) {
                break;
            }
            session.marks.note(&session.game);
        }
        session.previous = poses(session.game.world());
        session.fog = session.brightness(self.viewer);
        true
    }

    #[func]
    fn is_replay(&self) -> bool {
        self.game.as_ref().is_some_and(|g| g.game.is_replay())
    }

    /// Letzter Tick der Aufzeichnung, -1, wenn das keine Wiederholung ist
    #[func]
    fn last_tick(&self) -> i64 {
        let end = self.game.as_ref().and_then(|g| g.game.end());
        end.map_or(-1, i64::from)
    }

    /// Inhalt der Karte, auf der gespielt wird
    #[func]
    fn map_text(&self) -> GString {
        let map = self.game.as_ref().map(|g| g.game.setup().map.as_str());
        GString::from(map.unwrap_or_default())
    }

    /// Abmachungen der Partie, wie [`Self::start`] sie annimmt
    #[func]
    fn terms(&self) -> VarDictionary {
        let Some(game) = &self.game else {
            return VarDictionary::new();
        };
        let terms = game.world().terms();
        vdict! {
            "goal" => index(Goal::ALL.iter().position(|g| *g == terms.goal)),
            "disclosure" => index(Disclosure::ALL.iter().position(|d| *d == terms.disclosure)),
            "strikes" => !terms.no_strikes,
            "truce" => terms.truce,
            "limit" => terms.limit,
        }
    }

    /// Sekunden, bis geschossen werden darf
    #[func]
    fn truce_left(&self) -> f32 {
        let left = self.game.as_ref().map(|g| g.world().truce_left());
        left.unwrap_or(0) as f32 / TICKS_PER_SECOND as f32
    }

    /// Sekunden bis zum Zeitlimit, -1 ohne
    #[func]
    fn time_left(&self) -> f32 {
        let left = self.game.as_ref().and_then(|g| g.world().time_left());
        left.map_or(-1.0, |left| left as f32 / TICKS_PER_SECOND as f32)
    }

    /// Was das Team dieses Spielers zerstört hat, in Nachschub
    #[func]
    fn score(&self, player: u8) -> i64 {
        let score = self
            .game
            .as_ref()
            .map(|g| g.world().score(PlayerId(player)));
        score.map_or(0, |(destroyed, _)| destroyed.into())
    }

    /// Alle Spieler. `team` zählt ab 0, Verbündete haben dasselbe, und `computer` ist die Stufe oder -1.
    #[func]
    fn players(&self) -> Array<VarDictionary> {
        let Some(game) = &self.game else {
            return Array::new();
        };
        let world = game.world();
        let ids = (0..=u8::MAX).map(PlayerId);
        let players = ids.map_while(|id| Some((id, world.player(id)?)));
        players
            .map(|(id, player)| {
                let level = game.game.level(id);
                let level = level.and_then(|l| Difficulty::ALL.iter().position(|d| *d == l));
                let faction = Faction::ALL.iter().position(|f| *f == player.faction);
                vdict! {
                    "faction" => index(faction),
                    "team" => world.teams().of(id) as i64,
                    "start" => point(player.start),
                    "computer" => index(level),
                    "is_alive" => world.is_alive(id),
                }
            })
            .collect()
    }

    /// Lässt die Simulation um `delta` Sekunden weiterlaufen. Über das Netz bestimmt der Gastgeber das Tempo,
    /// und ohne seinen nächsten Zug steht sie still.
    #[func]
    fn advance(&mut self, delta: f64) {
        let viewer = self.viewer;
        let Some(game) = &mut self.game else { return };
        let mut line = self.line.as_ref().map(|line| line.borrow_mut());
        let ticks = match &mut line {
            Some(line) => line.beat(delta),
            None => delta * f64::from(TICKS_PER_SECOND),
        };
        game.clock = (game.clock + ticks).min(MAX_CATCH_UP);
        while game.clock >= 1.0 {
            let turn = match &mut line {
                Some(line) => line.next_turn(game.world().tick()),
                None => Some(Turn {
                    commands: std::mem::take(&mut game.commands),
                    changes: Vec::new(),
                }),
            };
            let Some(turn) = turn else {
                game.clock = 1.0;
                break;
            };
            game.clock -= 1.0;
            game.previous = poses(game.world());
            let known = game.known_structures(viewer);
            if !game.game.play(turn) {
                break;
            }
            game.marks.note(&game.game);
            if let Some(line) = &line {
                line.done(game.world().tick(), || game.world().state_hash());
            }
            let view = game.view(viewer);
            let events = game.world().events().iter();
            let noticed: Vec<VarDictionary> = events
                .filter(|e| view.is_none_or(|v| notices(game.world(), v, &known, e)))
                .map(|e| event_to_dict(game.world(), e))
                .collect();
            game.events.extend(noticed);
        }
        if let Some(line) = line.as_mut().filter(|line| line.is_state_wanted()) {
            let state = game.game.save().unwrap_or_default();
            line.send_state(game.world().tick(), state);
        }
        let step = FADE_SPEED * delta as f32;
        let wanted = game.brightness(viewer);
        for (shown, wanted) in game.fog.iter_mut().zip(wanted) {
            *shown += (wanted - *shown).clamp(-step, step);
        }
    }

    /// Zeigt von jetzt an die Sicht dieses Spielers. Anders als bei einer Änderung von `viewer` lichtet
    /// sich der Nebel sofort.
    #[func]
    fn look_as(&mut self, player: i32) {
        self.viewer = player;
        if let Some(game) = &mut self.game {
            game.fog = game.brightness(player);
        }
    }

    /// Helligkeit jeder Zelle der Karte im Nebel von 0 bis 255, zeilenweise von oben links.
    #[func]
    fn fog(&self) -> PackedByteArray {
        let Some(game) = &self.game else {
            return PackedByteArray::new();
        };
        let shown = match self.viewer {
            -1 => &game.brightness(-1),
            _ => &game.fog,
        };
        shown.iter().map(|shown| (shown * 255.0) as u8).collect()
    }

    /// Eigenschaften aller Einheitentypen. Der Index entspricht `kind` in [`Self::unit_ids`].
    #[func]
    fn unit_types(&self) -> Array<VarDictionary> {
        let Some(rules) = &self.rules else {
            return Array::new();
        };
        rules
            .units
            .iter()
            .map(|unit| {
                let weapon = unit.weapon.map(|w| &rules.weapons[w]);
                vdict! {
                    "id" => unit.id.as_str(),
                    "name" => unit.name.as_str(),
                    "faction" => unit.faction as i32,
                    "role" => unit.role.name(),
                    // Für Bilder und Modelle: Rolle und Fortbewegung in Kleinbuchstaben
                    "category" => identifier(&unit.role).as_str(),
                    "mobility" => identifier(&unit.mobility).as_str(),
                    "flies" => unit.flies(),
                    // Landet auf dem Heeresflugplatz
                    "needs_pad" => unit.needs_pad(),
                    "infantry" => unit.mobility == Mobility::Foot,
                    "builds" => unit.role == Role::Engineer,
                    "hauls" => unit.role == Role::SupplyTruck,
                    // So viele Trupps fahren mit.
                    "seats" => unit.seats,
                    // Schüsse je Einsatz und Sekunden zum Beladen, 0 bei allem, was keinen Fliegerhorst braucht
                    "payload" => unit.sortie.map_or(0, |s| s.payload),
                    "rearm_seconds" => unit.sortie.map_or(0, |s| s.rearm / TICKS_PER_SECOND),
                    "air_seconds" => unit.sortie.map_or(0, |s| s.endurance / TICKS_PER_SECOND),
                    // Angriffsdrohnen eines Trupps und Sekunden, bis er eine weitere startklar hat, sonst 0
                    "drones" => unit.drones.map_or(0, |d| d.count),
                    "assembly_seconds" => unit.drones.map_or(0, |d| d.assembly / TICKS_PER_SECOND),
                    "armed" => unit.weapon.is_some(),
                    "heavy" => unit.role == Role::MainBattleTank,
                    "radius" => unit.radius.to_num::<f32>(),
                    "cost" => unit.cost,
                    "seconds" => unit.build_ticks / TICKS_PER_SECOND,
                    "weapon" => weapon.map_or("unbewaffnet", |w| w.name.as_str()),
                    // Index in `weapon_types` oder -1
                    "weapon_index" => unit.weapon.map_or(-1, |w| w as i64),
                    "range" => weapon.map_or(0.0, |w| w.range.to_num::<f32>()),
                    "min_range" => weapon.map_or(0.0, |w| w.min_range.to_num::<f32>()),
                    "hit_points" => unit.hit_points,
                    // Meter je Sekunde und Sichtweite in Metern
                    "speed" => unit.speed.to_num::<f32>() * TICKS_PER_SECOND as f32,
                    "sight" => unit.sight.max(unit.drone_sight) * CELL_SIZE,
                    // Sichtweite ohne Funkverbindung zur Drohne, 0 ohne Drohne
                    "blind_sight" => if unit.has_drone() { unit.sight * CELL_SIZE } else { 0 },
                    // Tarnt sie sich im Stand, und wie weit ortet und stört sie dann?
                    "lies_low" => unit.lies_low,
                    "radar" => unit.radar.to_num::<f32>(),
                    "jamming" => unit.jamming.to_num::<f32>(),
                    "sets_up" => unit.sets_up(),
                    "has_smoke" => unit.has_smoke,
                    "weapon_index" => index(unit.weapon),
                    "armament" => unit.reality.armament.as_str(),
                    "source" => unit.reality.source.as_str(),
                    // Stufe in `upgrade_types`, ohne die es die Einheit nicht gibt, oder -1
                    "unlocked_by" => index(unit.unlocked_by),
                }
            })
            .collect()
    }

    /// Entwicklungswege aller Fraktionen. `steps` sind Indizes in [`Self::upgrade_types`],
    /// `closes` Indizes in diese Liste.
    #[func]
    fn paths(&self) -> Array<VarDictionary> {
        let Some(rules) = &self.rules else {
            return Array::new();
        };
        let paths = rules.paths.iter();
        paths
            .map(|path| {
                vdict! {
                    "id" => path.id.as_str(),
                    "name" => path.name.as_str(),
                    "text" => path.text.as_str(),
                    "faction" => path.faction as i32,
                    "steps" => &indices(path.steps.iter().copied()),
                    "closes" => &indices(path.closes.iter().copied()),
                }
            })
            .collect()
    }

    /// Stufen aller Entwicklungswege. `unlocks` sind Indizes in [`Self::unit_types`], `strike` ist
    /// einer in [`Self::weapon_types`] oder -1, `effects` beschreibt die Zuschläge, `improves` ist
    /// die erste Einheit, die sie bekommt, oder -1.
    #[func]
    fn upgrade_types(&self) -> Array<VarDictionary> {
        let Some(rules) = &self.rules else {
            return Array::new();
        };
        let upgrades = rules.upgrades.iter();
        upgrades
            .map(|upgrade| {
                let boosts = upgrade.boosts.iter();
                let effects: PackedStringArray = boosts
                    .flat_map(|(role, bonus)| {
                        let entries = bonus.entries();
                        entries.map(|(name, value)| format!("{}: {name} +{value} %", role.name()))
                    })
                    .map(|line| GString::from(&line))
                    .collect();
                let faction = rules.paths[upgrade.path].faction;
                let improved = upgrade.boosts.first();
                let improved = improved.and_then(|(role, _)| rules.find(faction, *role));
                vdict! {
                    "id" => upgrade.id.as_str(),
                    "name" => upgrade.name.as_str(),
                    "text" => upgrade.text.as_str(),
                    "path" => upgrade.path as i64,
                    "step" => upgrade.step as i64,
                    "cost" => upgrade.cost,
                    "unlocks" => &indices(upgrade.unlocks.iter().copied()),
                    "effects" => &effects,
                    "improves" => index(improved),
                    "strike" => index(upgrade.strike),
                    "armament" => upgrade.reality.armament.as_str(),
                    "source" => upgrade.reality.source.as_str(),
                }
            })
            .collect()
    }

    /// Eigenschaften aller Waffen. Der Index entspricht `weapon` in den Ereignissen. `kind` ist die
    /// Schadensart, `flight` die Flugbahn (`direct`, `guided`, `ballistic`) und `splash` der
    /// Radius der Wirkung in Metern.
    #[func]
    fn weapon_types(&self) -> Array<VarDictionary> {
        let Some(rules) = &self.rules else {
            return Array::new();
        };
        let weapons = rules.weapons.iter().enumerate();
        weapons
            .map(|(position, weapon)| {
                let heavy = matches!(
                    weapon.damage_kind,
                    DamageKind::Penetrator
                        | DamageKind::ShapedCharge
                        | DamageKind::HighExplosive
                        | DamageKind::Bomb
                );
                vdict! {
                    "id" => weapon.id.as_str(),
                    "name" => weapon.name.as_str(),
                    "kind" => identifier(&weapon.damage_kind).as_str(),
                    "flight" => identifier(&weapon.flight).as_str(),
                    "guided" => weapon.flight == Flight::Guided,
                    "ballistic" => weapon.flight == Flight::Ballistic,
                    "falling" => weapon.flight == Flight::Falling,
                    // Hängt sie unter einem Flugzeug?
                    "from_jet" => is_jet_weapon(rules, position),
                    "heavy" => heavy,
                    "is_mine" => is_mine(rules, &weapon.id),
                    "is_drone" => weapon.is_drone,
                    "hits_ground" => weapon.can_hit(false),
                    "hits_air" => weapon.can_hit(true),
                    // Meter je Sekunde
                    "speed" => weapon.projectile_speed.to_num::<f32>() * TICKS_PER_SECOND as f32,
                    "splash" => weapon.splash.to_num::<f32>(),
                    "scatter" => weapon.scatter.to_num::<f32>(),
                    "burst" => weapon.burst,
                    "seconds" => weapon.reload / TICKS_PER_SECOND,
                }
            })
            .collect()
    }

    /// So viele Sekunden braucht eine Einheit, um eine unversehrte andere zu zerstören, oder -1, wenn
    /// sie es nicht kann. Beides sind Indizes in [`Self::unit_types`].
    #[func]
    fn seconds_to_destroy(&self, attacker: i32, target: i32) -> f32 {
        let count = self.rules.as_ref().map_or(0, |r| r.units.len());
        let known = |i: i32| usize::try_from(i).ok().filter(|i| *i < count);
        let ticks = match (&self.rules, known(attacker), known(target)) {
            (Some(rules), Some(attacker), Some(target)) => rules.time_to_destroy(attacker, target),
            _ => None,
        };
        ticks.map_or(-1.0, |t| t as f32 / TICKS_PER_SECOND as f32)
    }

    /// Eigenschaften aller Gebäudetypen. `size` ist in Metern, `requires` ist ein Index in dieselbe Liste oder -1.
    #[func]
    fn structure_types(&self) -> Array<VarDictionary> {
        let Some(rules) = &self.rules else {
            return Array::new();
        };
        rules
            .structures
            .iter()
            .map(|structure| {
                vdict! {
                    "id" => structure.id.as_str(),
                    "name" => structure.name.as_str(),
                    "cost" => structure.cost,
                    "seconds" => structure.build_ticks / TICKS_PER_SECOND,
                    "power" => structure.power,
                    "requires" => index(structure.requires),
                    "takes_supplies" => structure.takes_supplies,
                    // Fahren hier Fahrzeuge heraus?
                    "has_gate" => !structure.produces.is_empty(),
                    // Fördermenge in Nachschub je Minute, ohne und mit Pipeline
                    "income" => structure.well.map_or(0, |w| w.income_per_min),
                    "piped_income" => structure.well.map_or(0, |w| w.piped_per_min),
                    // Nachschub je Versorgungsflug und Sekunden dazwischen
                    "airdrop" => structure.airdrop.map_or(0, |a| a.supplies),
                    "airdrop_seconds" => structure.airdrop.map_or(0, |a| a.interval / TICKS_PER_SECOND),
                    // 0 heißt beliebig viele.
                    "limit" => structure.limit.unwrap_or(0),
                    // Reiter im Baumenü
                    "group" => identifier(&structure.group),
                    // Umkreis in Metern ab dem Rand, in dem es Einheiten hilft, sonst 0
                    "care_radius" => structure.care.map_or(0.0, |c| c.radius.to_num::<f32>()),
                    "care_percent" => structure.care.map_or(0, |c| c.repair),
                    // `vehicles`, `squads` oder `aircraft`. Wer fliegt, muss dafür landen, dann ist der Umkreis 0.
                    "care_patients" => care_patients(structure.care),
                    "is_research_centre" => structure.is_research_centre,
                    // Ausbauten zur Wahl: `id`, `name`, `cost`, `seconds`, `power`, `care_…` wie oben, dazu
                    // `perks`, siehe `Perks` im Kern
                    "annexes" => &structure.annexes.iter().map(annex_to_dict).collect::<Array<_>>(),
                    // `building`, `pipeline`, `trench`, `barrier`, `minefield`, `decoy` oder `clearing`. Pipelines
                    // verlegt der Förderturm, Gräben, Sperren und Schneisen zieht ein Pionier als Linie.
                    "form" => identifier(&structure.form),
                    "is_line" => structure.form.is_line(),
                    // So viele Trupps können es besetzen.
                    "garrison" => structure.garrison,
                    // Stellplätze für Flugzeuge
                    "stands" => structure.stands,
                    // Landeplätze für Hubschrauber und größere Drohnen
                    "pads" => structure.pads,
                    // Name der Mine je Fraktion, sonst leer
                    "mines" => &mine_names(rules, structure),
                    "mine_count" => structure.mines.map_or(0, |m| m.count),
                    "armed" => structure.armament.is_some(),
                    "armament" => structure.armament.map_or("", Role::name),
                    "size" => Vector2::new(structure.size.0 as f32, structure.size.1 as f32)
                        * CELL_SIZE as f32,
                }
            })
            .collect()
    }

    /// Bekannte Gebäude ohne Pipelines. Was gerade nicht einsehbar ist (`visible`), steht so da, wie es zuletzt
    /// aussah. `size` ist die Fläche in Metern, `facing` die Seite des Tors (0 Süden, 1 Westen,
    /// 2 Norden, 3 Osten) und `rotation` die Drehung des Modells. `health`, `built` und `progress`
    /// gehen von 0 bis 1. `products` und `queue` enthalten Indizes in [`Self::unit_types`]. `connected`
    /// sagt, ob ein Förderturm eine heile Pipeline hat, `waited` gibt an, wie viel der Wartezeit bis
    /// zum nächsten Versorgungsflug vorbei ist, `refund` und `alarm` betreffen den Verkauf. All das ist nur bei
    /// eigenen Gebäuden bekannt. `annex` ist
    /// der Baufortschritt des Anbaus von 0 bis 1 oder -1, solange ihn niemand bestellt hat.
    #[func]
    fn structures(&self) -> Array<VarDictionary> {
        let Some(game) = &self.game else {
            return Array::new();
        };
        let view = game.view(self.viewer);
        let structures = game.structures(self.viewer).into_iter();
        structures
            .filter(|structure| structure.form.is_building())
            .map(|structure| {
                let is_own = i32::from(structure.owner.0) == self.viewer;
                let is_visible = is_own || view.is_none_or(|v| v.sees_part_of(structure.area));
                structure_to_dict(game.world(), structure, is_visible, is_own)
            })
            .collect()
    }

    /// Bekannte Stücke von Pipelines, sonst wie [`Self::structures`]. Sie verlaufen gerade von `from`
    /// nach `to`.
    #[func]
    fn pipes(&self) -> Array<VarDictionary> {
        let Some(game) = &self.game else {
            return Array::new();
        };
        let view = game.view(self.viewer);
        let structures = game.structures(self.viewer).into_iter();
        structures
            .filter_map(|structure| {
                let leg = structure.leg.filter(|_| structure.form == Form::Pipeline)?;
                let kind = &game.world().rules().structures[structure.kind];
                let is_own = i32::from(structure.owner.0) == self.viewer;
                Some(vdict! {
                    "id" => structure.id.0,
                    "player" => i32::from(structure.owner.0),
                    "kind" => structure.kind as i64,
                    "visible" => is_own || view.is_none_or(|v| v.sees_part_of(structure.area)),
                    "from" => point(leg.from),
                    "to" => point(leg.to),
                    "health" => structure.hit_points as f32 / kind.hit_points as f32,
                    "built" => structure.built as f32 / kind.build_ticks as f32,
                })
            })
            .collect()
    }

    /// Bekannte Gräben, Sperren und Minenfelder, sonst wie [`Self::pipes`]. `mines` ist die Zahl der
    /// Minen, die noch liegen. Minenfelder haben als `from` und `to` dieselbe Mitte.
    #[func]
    fn works(&self) -> Array<VarDictionary> {
        let Some(game) = &self.game else {
            return Array::new();
        };
        let view = game.view(self.viewer);
        let structures = game.structures(self.viewer).into_iter();
        let is_work = |s: &&Structure| !s.form.is_building() && s.form != Form::Pipeline;
        structures
            .filter(is_work)
            .map(|structure| {
                let kind = &game.world().rules().structures[structure.kind];
                let is_own = i32::from(structure.owner.0) == self.viewer;
                let middle = structure.area.centre();
                let (from, to) = structure.leg.map_or((middle, middle), |l| (l.from, l.to));
                vdict! {
                    "id" => structure.id.0,
                    "player" => i32::from(structure.owner.0),
                    "kind" => structure.kind as i64,
                    "visible" => is_own || view.is_none_or(|v| v.sees_part_of(structure.area)),
                    "from" => point(from),
                    "to" => point(to),
                    "health" => structure.hit_points as f32 / kind.hit_points as f32,
                    "built" => structure.built as f32 / kind.build_ticks as f32,
                    "mines" => structure.mines.left,
                    "trees" => structure.trees,
                }
            })
            .collect()
    }

    /// Zellen, auf denen früher Wald stand, soweit der Betrachter davon weiß. Es werden nur mehr.
    #[func]
    fn clearings(&self) -> PackedVector2Array {
        let Some(game) = &self.game else {
            return PackedVector2Array::new();
        };
        let viewer = u8::try_from(self.viewer).ok().map(PlayerId);
        let viewer = viewer.filter(|p| game.world().player(*p).is_some());
        let cells = game.world().clearings(viewer).iter();
        cells
            .map(|(x, y)| Vector2::new(*x as f32, *y as f32))
            .collect()
    }

    /// Sekunden, die ein Pionier für ein Waldfeld braucht.
    #[func]
    fn felling_time() -> f32 {
        FELLING as f32 / TICKS_PER_SECOND as f32
    }

    /// Je Trupp des Spielers, der irgendwo mitfährt oder etwas besetzt hält, zwei Zahlen: Kennung des
    /// Fahrzeugs oder Gebäudes und die des Trupps.
    #[func]
    fn crews(&self) -> PackedInt32Array {
        let Some(game) = &self.game else {
            return PackedInt32Array::new();
        };
        let units = game.units(self.viewer).into_iter();
        let aboard = units.filter_map(|u| Some((u.aboard?.carrier, u.id)));
        aboard
            .flat_map(|(carrier, unit)| [carrier.0 as i32, unit.0 as i32])
            .collect()
    }

    /// Was entsteht, wenn ein Spieler von `from` nach `to` einen Graben oder Sperren zieht. `pieces`
    /// enthält je Stück fünf Zahlen: x und z beider Enden und 1, wenn es sich bauen lässt, sonst 0.
    /// `cost` ist der Preis aller möglichen Stücke, `trees` die Zahl der Waldfelder, die dafür zu roden sind,
    /// `problem` nennt den Grund, wenn keines geht.
    #[func]
    fn line_plan(&self, player: u8, kind: u32, from: Vector2, to: Vector2) -> VarDictionary {
        let (Some(game), Some(from), Some(to)) = (&self.game, to_vec2(from), to_vec2(to)) else {
            return vdict! {
                "pieces" => &PackedFloat32Array::new(), "cost" => 0, "trees" => 0, "problem" => "Hier nicht"
            };
        };
        let types = &game.world().rules().structures;
        let kind = kind as usize;
        let plan = game.world().plan_line(PlayerId(player), kind, from, to);
        let problem = match &plan {
            Ok(plan) => plan.problem(),
            Err(refusal) => Some(*refusal),
        };
        let plan = plan.unwrap_or_default();
        let pieces = plan.pieces.iter().flat_map(|piece| {
            let (a, b) = (point(piece.leg.from), point(piece.leg.to));
            let is_possible = f32::from(u8::from(piece.problem.is_none()));
            [a.x, a.y, b.x, b.y, is_possible]
        });
        let problem = problem.map_or(String::new(), |refusal| explain(refusal, types, kind));
        vdict! {
            "pieces" => &pieces.collect::<PackedFloat32Array>(),
            "cost" => plan.cost,
            "trees" => plan.trees,
            "problem" => problem.as_str(),
        }
    }

    /// Mittelpunkte der erkundeten Ölfelder.
    #[func]
    fn oil_fields(&self) -> PackedVector2Array {
        let Some(game) = &self.game else {
            return PackedVector2Array::new();
        };
        match game.view(self.viewer) {
            Some(view) => view.oil_fields().map(point).collect(),
            None => {
                let fields = game.world().map().oil_fields().iter();
                fields.map(|field| point(*field)).collect()
            }
        }
    }

    /// Was es kostet (`cost`), einen Förderturm anzuschließen oder seine Pipeline zu flicken
    /// (`is_repair`). `problem` ist leer oder nennt, was dagegen spricht. Ist sie fertig, gilt
    /// `is_complete`.
    #[func]
    fn pipeline_plan(&self, player: u8, structure: u32) -> VarDictionary {
        let plan = match &self.game {
            Some(game) => game
                .world()
                .plan_pipeline(PlayerId(player), EntityId(structure)),
            None => Err(PipelineProblem::NoWell),
        };
        let cost = match &plan {
            Ok(plan) => plan.cost,
            Err(PipelineProblem::Unaffordable(cost)) => *cost,
            Err(_) => 0,
        };
        let problem = plan.as_ref().err().map_or("", |problem| match problem {
            PipelineProblem::NoWell => "Der Turm ist noch nicht fertig",
            PipelineProblem::Complete => "Die Pipeline ist in Betrieb",
            PipelineProblem::NoCentre => "Zuerst nötig: ein fertiges Nachschubzentrum",
            PipelineProblem::NoRoute => "Kein freier Weg zum Nachschubzentrum",
            PipelineProblem::NoEngineer => "Kein Pionier vorhanden",
            PipelineProblem::Unaffordable(_) => "Zu wenig Nachschub",
        });
        vdict! {
            "cost" => cost,
            "is_repair" => plan.as_ref().is_ok_and(|p| p.is_repair),
            "is_complete" => matches!(plan, Err(PipelineProblem::Complete)),
            "problem" => problem,
        }
    }

    /// Entdeckte Nachschublager mit dem zuletzt gesehenen Bestand. `filling` geht von 0 bis 1.
    #[func]
    fn depots(&self) -> Array<VarDictionary> {
        let Some(game) = &self.game else {
            return Array::new();
        };
        let depots = game.depots(self.viewer).iter();
        depots
            .map(|depot| {
                vdict! {
                    "id" => depot.id.0,
                    "position" => point(depot.area.centre()),
                    "size" => point(depot.area.size()),
                    "boxes" => depot.boxes,
                    "filling" => depot.boxes as f32 / depot.initial_boxes as f32,
                }
            })
            .collect()
    }

    /// Arten ziviler Gebäude, die Trupps besetzen: `id`, `name`, `size`, `sight` und `air_watch` in Metern,
    /// `care_…` wie bei [`Self::structure_types`], `supplies` je Lieferung alle `every` Sekunden. `hit_points` ist
    /// 0, wenn es niemand zerstören kann. `cost` und `build_seconds` gelten für den Wiederaufbau, `fire_radius` und
    /// `fire_seconds` für den Brand der Ruine.
    #[func]
    fn landmark_types(&self) -> Array<VarDictionary> {
        let landmarks = self.rules.iter().flat_map(|r| &r.landmarks);
        landmarks
            .map(|landmark| {
                let delivery = landmark.delivery;
                vdict! {
                    "id" => landmark.id.as_str(),
                    "name" => landmark.name.as_str(),
                    "symbol" => landmark.symbol.to_string().as_str(),
                    "size" => Vector2::new(landmark.size.0 as f32, landmark.size.1 as f32) * CELL_SIZE as f32,
                    "sight" => landmark.sight * CELL_SIZE,
                    "air_watch" => landmark.air_watch.to_num::<f32>(),
                    "care_radius" => landmark.care.map_or(0.0, |c| c.radius.to_num::<f32>()),
                    "care_percent" => landmark.care.map_or(0, |c| c.repair),
                    "care_patients" => care_patients(landmark.care),
                    "supplies" => delivery.map_or(0, |d| d.supplies),
                    "every" => delivery.map_or(0, |d| d.interval / TICKS_PER_SECOND),
                    "hit_points" => landmark.hit_points,
                    "cost" => landmark.cost,
                    "build_seconds" => landmark.build_ticks / TICKS_PER_SECOND,
                    "fire_radius" => landmark.fire.map_or(0.0, |f| f.radius.to_num::<f32>()),
                    "fire_seconds" => landmark.fire.map_or(0, |f| f.ticks / TICKS_PER_SECOND),
                }
            })
            .collect()
    }

    /// Zivile Gebäude. `player` hält es, soweit bekannt, sonst -1. `claimer` besetzt es gerade,
    /// sonst -1, `claim` geht dabei von 0 bis 1 und steht still, solange `is_contested` gilt.
    /// `seconds` bleiben bis zur nächsten Lieferung. `health` geht von 0 bis 1. Eine Ruine (`is_ruin`) brennt noch
    /// `fire` Sekunden, `rebuilt` ist der Fortschritt des Wiederaufbaus von 0 bis 1 oder -1, solange niemand dafür
    /// bezahlt hat.
    #[func]
    fn landmarks(&self) -> Array<VarDictionary> {
        let Some(game) = &self.game else {
            return Array::new();
        };
        let view = game.view(self.viewer);
        let landmarks = view.map_or(game.world().landmarks(), |view| view.landmarks());
        let number = |player: Option<PlayerId>| player.map_or(-1, |p| i32::from(p.0));
        landmarks
            .iter()
            .map(|landmark| {
                let claim = landmark.claim;
                let kind = &game.world().rules().landmarks[landmark.kind];
                let ruin = landmark.ruin;
                let rebuilt = ruin.and_then(|r| r.rebuilt);
                let left = kind
                    .delivery
                    .map_or(0, |d| d.interval - game.world().tick() % d.interval);
                vdict! {
                    "id" => landmark.id.0,
                    "kind" => landmark.kind as i64,
                    "position" => point(landmark.area.centre()),
                    "size" => point(landmark.area.size()),
                    "player" => number(landmark.holder),
                    "claimer" => number(claim.map(|c| c.player)),
                    "claim" => claim.map_or(0.0, |c| c.ticks as f32 / CLAIM_TICKS as f32),
                    "is_contested" => claim.is_some_and(|c| c.is_contested),
                    "seconds" => left as f32 / TICKS_PER_SECOND as f32,
                    "health" => landmark.hit_points as f32 / kind.hit_points.max(1) as f32,
                    "is_ruin" => ruin.is_some(),
                    "fire" => ruin.map_or(0.0, |r| seconds(r.fire)),
                    "rebuilt" => rebuilt.map_or(-1.0, |t| t as f32 / kind.build_ticks as f32),
                    "visible" => view.is_none_or(|view| view.sees_part_of(landmark.area)),
                }
            })
            .collect()
    }

    /// Grundstücke der Häuser auf einer Karte als Text: `symbol` und `cells`, ein Rechteck in Zellen. In
    /// derselben Reihenfolge stehen sie in [`Self::houses`].
    #[func]
    fn lots(map: String) -> Array<VarDictionary> {
        let map = Map::from_text(&map).ok();
        let lots = map.iter().flat_map(Map::lots);
        lots.map(|(symbol, area)| {
            let size = area.size() / Fx::from_num(CELL_SIZE);
            let corner = area.centre() / Fx::from_num(CELL_SIZE) - size / Fx::from_num(2);
            let whole = |v: Fx| v.round().to_num::<i32>();
            let from = Vector2i::new(whole(corner.x), whole(corner.y));
            let size = Vector2i::new(whole(size.x), whole(size.y));
            vdict! {
                "symbol" => symbol.to_string().as_str(),
                "cells" => Rect2i::new(from, size),
            }
        })
        .collect()
    }

    /// Arten von Häusern: `id`, `name`, `symbol`, `garrison` (so viele Trupps passen hinein), `thin`
    /// (Kettenfahrzeuge brechen hindurch) und `hit_points`.
    #[func]
    fn house_types(&self) -> Array<VarDictionary> {
        let houses = self.rules.iter().flat_map(|r| &r.houses);
        houses
            .map(|house| {
                vdict! {
                    "id" => house.id.as_str(),
                    "name" => house.name.as_str(),
                    "symbol" => house.symbol.to_string().as_str(),
                    "garrison" => house.garrison,
                    "thin" => house.wall == Wall::Thin,
                    "hit_points" => house.hit_points,
                }
            })
            .collect()
    }

    /// Je Haus vier Zahlen: Kennung, Art, wer sich darin verschanzt hat oder -1, und der Zustand in
    /// Promille, alles so wie der Spieler es zuletzt gesehen hat.
    #[func]
    fn houses(&self) -> PackedInt32Array {
        let Some(game) = &self.game else {
            return PackedInt32Array::new();
        };
        let view = game.view(self.viewer);
        let houses = view.map_or(game.world().houses(), |view| view.houses());
        let types = &game.world().rules().houses;
        let states = houses.iter().flat_map(|house| {
            let whole = types[house.kind].hit_points;
            // Was noch steht, zeigt auch nie null an.
            let health = (house.hit_points * 1000 / whole).max(i32::from(house.is_standing()));
            let holder = house.holder.map_or(-1, |p| i32::from(p.0));
            [house.id.0 as i32, house.kind as i32, holder, health]
        });
        states.collect()
    }

    /// Wohin ein Trupp geht, der dieses Gebäude besetzen soll und von `from` kommt.
    #[func]
    fn landmark_approach(&self, landmark: u32, from: Vector2) -> Vector2 {
        let landmarks = self.game.iter().flat_map(|g| g.world().landmarks());
        let found = landmarks.into_iter().find(|l| l.id.0 == landmark);
        found.map_or(from, |l| {
            point(to_vec2(from).map_or(l.area.centre(), |from| l.approach(from)))
        })
    }

    /// Nachschub eines Spielers.
    #[func]
    fn supplies(&self, player: u8) -> i64 {
        let game = self.game.as_ref();
        let player = game.and_then(|g| g.world().player(PlayerId(player)));
        player.map_or(0, |p| p.supplies.into())
    }

    /// Wie viel Prozent noch in den Lagern auf der eigenen Seite der Karte sind, soweit der Spieler es weiß. -1,
    /// wenn es dort nie welche gab.
    #[func]
    fn home_stock(&self, player: u8) -> i32 {
        let view = self.game.as_ref().and_then(|g| g.view(player.into()));
        view.and_then(|v| v.home_stock()).map_or(-1, |s| s as i32)
    }

    /// Punkte eines Spielers für Erweiterungen.
    #[func]
    fn points(&self, player: u8) -> i64 {
        let game = self.game.as_ref();
        let player = game.and_then(|g| g.world().player(PlayerId(player)));
        player.map_or(0, |p| p.points.into())
    }

    /// Forschung, die Gebäude gegen Nachschub betreiben. `structures` sind Indizes in
    /// [`Self::structure_types`], `gear` je Fraktion `name`, `armament` und `source` des Geräts. Ein
    /// leerer Name heißt, dass diese Nation es nicht hat.
    #[func]
    fn project_types(&self) -> Array<VarDictionary> {
        let projects = self.rules.iter().flat_map(|r| &r.projects);
        projects
            .map(|project| {
                let gear = Faction::ALL.map(|faction| {
                    let gear = project.gear(faction);
                    let text = |read: fn(&Gear) -> &str| gear.map_or("", read);
                    vdict! {
                        "name" => text(|g| &g.name),
                        "armament" => text(|g| &g.reality.armament),
                        "source" => text(|g| &g.reality.source),
                    }
                });
                vdict! {
                    "id" => project.id.as_str(),
                    "name" => project.name.as_str(),
                    "text" => project.text.as_str(),
                    "structures" => &indices(project.structures.iter().copied()),
                    "cost" => project.cost,
                    "seconds" => project.ticks / TICKS_PER_SECOND,
                    "gear" => &gear.into_iter().collect::<Array<_>>(),
                }
            })
            .collect()
    }

    /// Stand jeder Forschung aus [`Self::project_types`] für einen Spieler: `open`, `running`, `done`
    /// oder `foreign`, wenn seine Nation das Gerät nicht hat.
    #[func]
    fn project_states(&self, player: u8) -> PackedStringArray {
        let player = PlayerId(player);
        let world = self.game.as_ref().map(|g| g.world());
        let Some((world, state)) = world.and_then(|w| Some((w, w.player(player)?))) else {
            return PackedStringArray::new();
        };
        let projects = world.rules().projects.iter().enumerate();
        projects
            .map(|(index, project)| {
                let mut own = world.structures().iter().filter(|s| s.owner == player);
                if state.projects.contains(&index) {
                    "done"
                } else if project.gear(state.faction).is_none() {
                    "foreign"
                } else if own.any(|s| s.study.is_some_and(|study| study.project == index)) {
                    "running"
                } else {
                    "open"
                }
            })
            .map(GString::from)
            .collect()
    }

    /// Je sichtbarer Nebelwand drei Zahlen: x, z und die Sekunden, die sie noch hält.
    #[func]
    fn clouds(&self) -> PackedFloat32Array {
        let Some(game) = &self.game else {
            return PackedFloat32Array::new();
        };
        let view = game.view(self.viewer);
        let clouds = game.world().clouds().iter();
        clouds
            .filter(|cloud| view.is_none_or(|v| v.sees(cloud.pos)))
            .flat_map(|cloud| {
                let left = cloud.until.saturating_sub(game.world().tick());
                let at = point(cloud.pos);
                [at.x, at.y, left as f32 / TICKS_PER_SECOND as f32]
            })
            .collect()
    }

    /// Halber Durchmesser einer Nebelwand in Metern, und so viele Sekunden dauert das Nachladen der Werfer.
    #[constant]
    const SMOKE_RADIUS: i32 = 11;
    #[constant]
    const SMOKE_RELOAD_SECONDS: i32 = (SMOKE_RELOAD / TICKS_PER_SECOND) as i32;

    /// Stand jeder Stufe aus [`Self::upgrade_types`] für einen Spieler: `available`, `owned`,
    /// `points` (es fehlen Punkte), `step` (erst die Stufe davor), `closed` (ein anderer Weg
    /// verschließt sie), `centre` (es fehlt ein Forschungszentrum), `banned` (Schläge sind nicht erlaubt)
    /// oder `foreign`.
    #[func]
    fn upgrade_states(&self, player: u8) -> PackedStringArray {
        let game = self.game.as_ref();
        let player = PlayerId(player);
        let world = game.map(|g| g.world());
        let Some(world) = world.filter(|w| w.player(player).is_some()) else {
            return PackedStringArray::new();
        };
        let upgrades = 0..world.rules().upgrades.len();
        upgrades
            .map(|upgrade| match world.barrier(player, upgrade) {
                Ok(()) => "available",
                Err(Barrier::Owned) => "owned",
                Err(Barrier::Banned) => "banned",
                Err(Barrier::Points) => "points",
                Err(Barrier::Requires(_)) => "step",
                Err(Barrier::Closed(_)) => "closed",
                Err(Barrier::Structure(_)) => "centre",
                Err(Barrier::Foreign) => "foreign",
            })
            .map(GString::from)
            .collect()
    }

    /// Schläge, die ein Spieler anfordern kann: `weapon` und `seconds`, bis sie bereit sind.
    #[func]
    fn strikes(&self, player: u8) -> Array<VarDictionary> {
        let game = self.game.as_ref();
        let Some(player) = game.and_then(|g| g.world().player(PlayerId(player))) else {
            return Array::new();
        };
        let strikes = player.strikes.iter();
        strikes
            .map(|strike| {
                vdict! {
                    "weapon" => strike.weapon as i64,
                    "seconds" => strike.reload as f32 / TICKS_PER_SECOND as f32,
                }
            })
            .collect()
    }

    /// Rand des Schussfelds einer eigenen Einheit, eines Gebäudes oder besetzten Hauses, leer ohne Waffe
    /// gegen Ziele am Boden.
    #[func]
    fn fire_field(&self, player: u8, gunner: i32) -> PackedVector2Array {
        let game = self.game.as_ref();
        let field = game.map(|g| {
            g.world()
                .fire_field(PlayerId(player), EntityId(gunner as u32))
        });
        field.into_iter().flatten().map(point).collect()
    }

    /// Schussfeld, das ein Gebäude dieser Art an diesem Ort hätte
    #[func]
    fn planned_fire_field(&self, player: u8, kind: u32, at: Vector2) -> PackedVector2Array {
        let (Some(game), Some(at)) = (&self.game, to_vec2(at)) else {
            return PackedVector2Array::new();
        };
        let field = game
            .world()
            .planned_fire_field(PlayerId(player), kind as usize, at);
        field.into_iter().map(point).collect()
    }

    /// Grund, warum ein Schlag dort nicht möglich ist, oder leer.
    #[func]
    fn strike_problem(&self, player: u8, weapon: u32, at: Vector2) -> GString {
        let (Some(game), Some(at)) = (&self.game, to_vec2(at)) else {
            return "Hier nicht".into();
        };
        let check = game
            .world()
            .check_strike(PlayerId(player), weapon as usize, at);
        match check {
            Ok(()) => GString::new(),
            Err(Hold::Unavailable) => "Nicht verfügbar".into(),
            Err(Hold::Reloading) => "Noch nicht bereit".into(),
            Err(Hold::Unexplored) => "Noch nicht erkundet".into(),
            Err(Hold::Truce) => "Noch herrscht Frieden".into(),
        }
    }

    /// Strom eines Spielers: erzeugt und verbraucht.
    #[func]
    fn power(&self, player: u8) -> Vector2i {
        let game = self.game.as_ref();
        let power = game.map_or(Default::default(), |g| g.world().power(PlayerId(player)));
        Vector2i::new(power.produced, power.used)
    }

    /// Arbeiten Stellungen, Radare und Werkstätten des Spielers, notfalls mit Notstrom?
    #[func]
    fn is_powered(&self, player: u8) -> bool {
        let game = self.game.as_ref();
        game.is_none_or(|g| g.world().is_powered(PlayerId(player)))
    }

    /// Prüft einen Bauplatz und rückt ihn bei Bedarf um ein paar Meter zurecht. `facing` zählt wie in
    /// [`Self::structures`]. `position` ist die Mitte des Gebäudes, `rotation` seine Drehung und
    /// `problem` der Grund, warum es hier nicht geht, oder leer. `trees` ist die Zahl der Waldfelder, die erst
    /// zu roden sind.
    #[func]
    fn placement(&self, player: u8, kind: u32, at: Vector2, facing: u32) -> VarDictionary {
        let facing = to_facing(facing);
        let (Some(game), Some(at)) = (&self.game, to_vec2(at)) else {
            return vdict! { "position" => at, "rotation" => 0.0, "problem" => "Hier nicht", "trees" => 0 };
        };
        let kind = kind as usize;
        let site = game
            .world()
            .nearest_site(PlayerId(player), kind, at, facing);
        let types = &game.world().rules().structures;
        let exact = types
            .get(kind)
            .map(|t| Area::around(at, facing.turn(t.size)));
        let shown = site.ok().or(exact).map_or(at, Area::centre);
        let problem = site
            .err()
            .map_or(String::new(), |refusal| explain(refusal, types, kind));
        vdict! {
            "position" => point(shown),
            "rotation" => model_rotation(facing),
            "problem" => problem.as_str(),
            "trees" => site.map_or(0, |area| game.world().trees_in(area)),
        }
    }

    /// Kennungen der Pioniere und Transporter eines Spielers, die nichts zu tun haben. Pioniere mit
    /// Auto-Reparatur zählen nicht dazu.
    #[func]
    fn idle_workers(&self, player: u8) -> PackedInt32Array {
        let Some(game) = &self.game else {
            return PackedInt32Array::new();
        };
        let units = game.world().units().iter();
        units
            .filter(|u| {
                u.owner == PlayerId(player) && matches!(u.order, Order::Idle) && !u.habits.tends
            })
            .filter(|u| {
                let role = &game.world().rules().units[u.kind].role;
                matches!(role, Role::Engineer | Role::SupplyTruck)
            })
            .map(|u| u.id.0 as i32)
            .collect()
    }

    /// Je sichtbarer Einheit vier Zahlen: Kennung, Spieler, Typ und Rang, 0 ohne Rang.
    #[func]
    fn unit_ids(&self) -> PackedInt32Array {
        let Some(game) = &self.game else {
            return PackedInt32Array::new();
        };
        let units = game.units(self.viewer).into_iter();
        units
            .flat_map(|u| {
                let owner = i32::from(u.owner.0);
                [u.id.0 as i32, owner, u.kind as i32, u.rank as i32]
            })
            .collect()
    }

    /// Die Einheit ist getarnt.
    #[constant]
    const HIDDEN: i32 = 1;
    /// Der Pionier bessert von selbst Gebäude aus.
    #[constant]
    const TENDS: i32 = 2;
    /// Sie verlässt ihren Platz nur auf Befehl.
    #[constant]
    const HOLDS: i32 = 4;
    /// Sie schießt nur auf ausdrücklichen Befehl.
    #[constant]
    const HOLDS_FIRE: i32 = 8;

    /// Sie sitzt in einem Fahrzeug oder Gebäude und ist draußen nicht zu sehen.
    #[constant]
    const ABOARD: i32 = 16;
    /// Sie steht lange genug, dass Drohne, Mast oder Antenne ausgefahren sind.
    #[constant]
    const SET_UP: i32 = 32;
    /// Ein Störsender hat die Verbindung zu ihrer Drohne unterbrochen.
    #[constant]
    const JAMMED: i32 = 64;
    /// Der Spieler kennt den Standort der fremden Einheit durch ein Radar oder ihre Störsignale.
    #[constant]
    const LOCATED: i32 = 128;
    /// Sie hat ab Werk eine Zusatzpanzerung.
    #[constant]
    const PLATED: i32 = 256;
    /// Das Fluggerät steht auf seinem Platz im Fliegerhorst oder auf einem Landeplatz.
    #[constant]
    const PARKED: i32 = 512;
    /// Es ist eine Attrappe, und der Betrachter weiß das.
    #[constant]
    const DECOY: i32 = 1024;
    /// Sie steht in einer Nebelwand.
    #[constant]
    const SMOKED: i32 = 2048;
    /// Ihre Nebelwerfer sind geladen.
    #[constant]
    const SMOKE_READY: i32 = 4096;
    /// Sie steuert gerade eine Drohne ins Ziel.
    #[constant]
    const PILOTING: i32 = 8192;

    #[constant]
    const ON_THE_WAY: i32 = 0;
    #[constant]
    const ON_PATROL: i32 = 1;
    #[constant]
    const ON_ESCORT: i32 = 2;

    /// Je Einheit acht Zahlen in der Reihenfolge von [`Self::unit_ids`]: x, z, Drehung der
    /// Wanne, Drehung des Turms (beide um die Hochachse), Zustand und Ladung von 0 bis 1, die Summe
    /// der zutreffenden Merkmale von [`Self::HIDDEN`] bis [`Self::SMOKE_READY`] und bei Fluggeräten der
    /// Anteil der Reiseflughöhe. Die Ladung eines Flugzeugs ist seine Bewaffnung.
    #[func]
    fn unit_poses(&self) -> PackedFloat32Array {
        let (Some(game), Some(rules)) = (&self.game, &self.rules) else {
            return PackedFloat32Array::new();
        };
        let units = game.units(self.viewer);
        let view = game.view(self.viewer);
        let mut values = Vec::with_capacity(units.len() * 8);
        for unit in units {
            let old = game.previous.binary_search_by_key(&unit.id, |p| p.id);
            let (pos, heading, gun) = match old {
                Ok(i) => {
                    let old = &game.previous[i];
                    (old.pos, old.heading, old.gun)
                }
                Err(_) => (unit.pos, unit.heading, unit.gun.direction),
            };
            let kind = &rules.units[unit.kind];
            values.extend([
                blend(pos.x, unit.pos.x, game.clock),
                blend(pos.y, unit.pos.y, game.clock),
                blend_rotation(heading, unit.heading, game.clock),
                blend_rotation(gun, unit.gun.direction, game.clock),
                unit.hit_points as f32 / kind.hit_points as f32,
                load(unit, kind),
                flags(unit, kind, view) as f32,
                game.world().lift_of(unit).to_num(),
            ]);
        }
        values.into()
    }

    /// Täuschkörper einer eigenen Einheit: Salven, die sie noch hat, und wie viele sie fasst. 0 ohne
    /// Forschung.
    #[func]
    fn flares_of(&self, unit: u32) -> Vector2i {
        let world = self.game.as_ref().map(|g| g.world());
        let unit = world.and_then(|w| Some((w, w.unit(EntityId(unit))?)));
        let own = unit.filter(|(_, u)| i32::from(u.owner.0) == self.viewer);
        own.map_or(Vector2i::ZERO, |(world, unit)| {
            Vector2i::new(unit.flares.left as i32, world.flare_capacity(unit) as i32)
        })
    }

    /// Wer gerade an einem Gebäude baut oder es ausbessert: je sichtbarer Einheit ihre Kennung und die
    /// des Gebäudes.
    #[func]
    fn workplaces(&self) -> PackedInt32Array {
        let Some(game) = &self.game else {
            return PackedInt32Array::new();
        };
        let units = game.units(self.viewer).into_iter();
        units
            .filter_map(|u| Some([u.id.0 as i32, game.world().toils_at(u)?.0 as i32]))
            .flatten()
            .collect()
    }

    /// Was der Boden an dieser Stelle für eine Einheit vom Typ `kind` bedeutet: `name`, `text`,
    /// `conceals` und `effects`, das jedem Wert seine Abweichung in Prozent zuordnet. Ohne Einheit
    /// (-1) ist `effects` leer, auf offenem Boden und für Fluggeräte das ganze Ergebnis.
    #[func]
    fn ground_at(&self, at: Vector2, kind: i32) -> VarDictionary {
        let (Some(game), Some(rules), Some(at)) = (&self.game, &self.rules, to_vec2(at)) else {
            return VarDictionary::new();
        };
        let map = game.world().map();
        let (is_trench, terrain) = match game.view(self.viewer) {
            Some(view) => (view.has_trench(at), view.terrain_at(at)),
            None => (map.has_trench(at), map.terrain_at(at)),
        };
        let terrain = if is_trench { Terrain::Trench } else { terrain };
        let unit = usize::try_from(kind).ok().and_then(|k| rules.units.get(k));
        let ground = rules.grounds.iter().find(|g| g.terrain == terrain);
        let Some(ground) = ground.filter(|_| !unit.is_some_and(|u| u.flies())) else {
            return VarDictionary::new();
        };
        let footing = unit.map(|u| u.footing(map, at));
        ground_to_dict(ground, footing.as_ref())
    }

    /// Alle Geländearten mit Besonderheiten.
    #[func]
    fn grounds(&self) -> Array<VarDictionary> {
        let grounds = self.rules.iter().flat_map(|r| &r.grounds);
        grounds.map(|g| ground_to_dict(g, None)).collect()
    }

    /// Wie [`Self::ground_at`] für eine Geländeart aus [`Self::grounds`].
    #[func]
    fn ground_for(&self, ground: i32, kind: i32) -> VarDictionary {
        let Some(rules) = &self.rules else {
            return VarDictionary::new();
        };
        let unit = usize::try_from(kind).ok().and_then(|k| rules.units.get(k));
        let ground = usize::try_from(ground)
            .ok()
            .and_then(|g| rules.grounds.get(g));
        ground.map_or(VarDictionary::new(), |g| {
            ground_to_dict(g, unit.map(|u| u.footing_on(g.terrain)))
        })
    }

    /// Je sichtbarem Geschoss acht Zahlen: x, z, Drehung um die Hochachse, Index in
    /// [`Self::weapon_types`], zurückgelegter Anteil des Flugs, seine Länge in Metern, und ob es aus der Luft kommt und
    /// in der Luft endet (je 0 oder 1).
    #[func]
    fn projectiles(&self) -> PackedFloat32Array {
        let Some(game) = &self.game else {
            return PackedFloat32Array::new();
        };
        let view = game.view(self.viewer);
        let shells = game.world().projectiles().iter();
        shells
            .filter(|shell| view.is_none_or(|v| v.sees(shell.pos) || shell.owner == v.id()))
            .flat_map(|shell| {
                let old = shell.pos - shell.velocity;
                let steered = shell.is_steered().then_some(shell.shooter);
                [
                    blend(old.x, shell.pos.x, game.clock),
                    blend(old.y, shell.pos.y, game.clock),
                    rotation(shell.velocity.angle()),
                    shell.weapon as f32,
                    1.0 - (shell.ticks_left as f32 + 1.0 - game.clock as f32) / shell.flight as f32,
                    shell.velocity.length().to_num::<f32>() * shell.flight as f32,
                    f32::from(u8::from(shell.from_air)),
                    f32::from(u8::from(shell.airborne)),
                    steered.map_or(0.0, |id| id.0 as f32),
                ]
            })
            .collect()
    }

    /// Alle Ereignisse seit dem letzten Aufruf, soweit sie der Spieler bemerkt.
    #[func]
    fn take_events(&mut self) -> Array<VarDictionary> {
        match &mut self.game {
            Some(game) => std::mem::take(&mut game.events),
            None => Array::new(),
        }
    }

    #[func]
    fn order_move(&mut self, player: u8, units: PackedInt32Array, to: Vector2, attack: bool) {
        if let Some(to) = to_vec2(to) {
            let units = id_list(&units);
            self.order(player, Command::Move { units, to, attack });
        }
    }

    #[func]
    fn order_attack(&mut self, player: u8, units: PackedInt32Array, target: u32) {
        let units = id_list(&units);
        let target = EntityId(target);
        self.order(player, Command::Attack { units, target });
    }

    /// Beschießt einen Punkt am Boden, bis die Einheiten etwas anderes zu tun bekommen.
    #[func]
    fn order_bombard(&mut self, player: u8, units: PackedInt32Array, at: Vector2) {
        if let Some(at) = to_vec2(at) {
            let units = id_list(&units);
            self.order(player, Command::Bombard { units, at });
        }
    }

    #[func]
    fn order_stop(&mut self, player: u8, units: PackedInt32Array) {
        let units = id_list(&units);
        self.order(player, Command::Stop { units });
    }

    /// `kind` ist ein Index in [`Self::structure_types`], `at` und `facing` stammen aus
    /// [`Self::placement`].
    #[func]
    fn order_build(
        &mut self,
        player: u8,
        units: PackedInt32Array,
        kind: u32,
        at: Vector2,
        facing: u32,
    ) {
        if let Some(at) = to_vec2(at) {
            let command = Command::Build {
                units: id_list(&units),
                kind: kind as usize,
                at,
                facing: to_facing(facing),
            };
            self.order(player, command);
        }
    }

    /// Baustelle fortsetzen oder Gebäude reparieren.
    /// Zieht einen Graben oder Sperren.
    #[func]
    fn order_fortify(
        &mut self,
        player: u8,
        units: PackedInt32Array,
        kind: u32,
        from: Vector2,
        to: Vector2,
    ) {
        let (Some(from), Some(to)) = (to_vec2(from), to_vec2(to)) else {
            return;
        };
        let (units, kind) = (id_list(&units), kind as usize);
        self.order(
            player,
            Command::Fortify {
                units,
                kind,
                from,
                to,
            },
        );
    }

    /// Schickt Trupps in ein eigenes Fahrzeug oder Gebäude.
    #[func]
    fn order_board(&mut self, player: u8, units: PackedInt32Array, carrier: u32) {
        let (units, carrier) = (id_list(&units), EntityId(carrier));
        self.order(player, Command::Board { units, carrier });
    }

    /// Alle Trupps verlassen das Fahrzeug oder Gebäude.
    #[func]
    fn order_unload(&mut self, player: u8, carrier: u32) {
        let carrier = EntityId(carrier);
        self.order(player, Command::Unload { carrier });
    }

    /// Nur dieser Trupp steigt aus, die anderen an Bord bleiben.
    #[func]
    fn order_alight(&mut self, player: u8, squad: u32) {
        let squad = EntityId(squad);
        self.order(player, Command::Alight { squad });
    }

    #[func]
    fn order_work(&mut self, player: u8, units: PackedInt32Array, structure: u32) {
        let units = id_list(&units);
        let structure = EntityId(structure);
        self.order(player, Command::Work { units, structure });
    }

    /// Dauerbefehl an- oder abschalten: [`Self::TENDS`], [`Self::HOLDS`] oder [`Self::HOLDS_FIRE`].
    #[func]
    fn order_habit(&mut self, player: u8, units: PackedInt32Array, habit: i32, on: bool) {
        let units = id_list(&units);
        let habit = match habit {
            Self::TENDS => Habit::Tend,
            Self::HOLDS => Habit::Hold,
            Self::HOLDS_FIRE => Habit::HoldFire,
            _ => return,
        };
        self.order(player, Command::Habit { units, habit, on });
    }

    /// Weiterer Wegpunkt, der erst nach allen anderen Aufträgen an die Reihe kommt.
    #[func]
    fn append_move(&mut self, player: u8, units: PackedInt32Array, to: Vector2, attack: bool) {
        if let Some(to) = to_vec2(to) {
            let units = id_list(&units);
            let task = Task::Move { to, attack };
            self.order(player, Command::Append { units, task });
        }
    }

    #[func]
    fn append_attack(&mut self, player: u8, units: PackedInt32Array, target: u32) {
        let units = id_list(&units);
        let target = EntityId(target);
        let task = Task::Attack { target };
        self.order(player, Command::Append { units, task });
    }

    /// Streife zwischen dem jetzigen Ort und `to`. `more` fügt einer laufenden einen Punkt hinzu.
    #[func]
    fn order_patrol(&mut self, player: u8, units: PackedInt32Array, to: Vector2, more: bool) {
        if let Some(to) = to_vec2(to) {
            let units = id_list(&units);
            self.order(player, Command::Patrol { units, to, more });
        }
    }

    /// `target` ist eine eigene Einheit.
    #[func]
    fn order_escort(&mut self, player: u8, units: PackedInt32Array, target: u32) {
        let units = id_list(&units);
        let target = EntityId(target);
        self.order(player, Command::Escort { units, target });
    }

    #[func]
    fn order_retreat(&mut self, player: u8, units: PackedInt32Array) {
        let units = id_list(&units);
        self.order(player, Command::Retreat { units });
    }

    /// Hubschrauber und größere Drohnen landen auf diesem Heeresflugplatz.
    #[func]
    fn order_land(&mut self, player: u8, units: PackedInt32Array, structure: u32) {
        let units = id_list(&units);
        let structure = EntityId(structure);
        self.order(player, Command::Land { units, structure });
    }

    /// Was eigene Einheiten vorhaben, für Linien im Gelände. Je Punkt vier Zahlen: Kennung der
    /// Einheit, x, z und [`Self::ON_THE_WAY`], [`Self::ON_PATROL`] oder [`Self::ON_ESCORT`]. Der
    /// erste Punkt ist das Ziel des laufenden Wegs.
    #[func]
    fn plans(&self, player: u8, units: PackedInt32Array) -> PackedFloat32Array {
        let mut points = PackedFloat32Array::new();
        let Some(view) = self.game.as_ref().and_then(|g| g.view(player.into())) else {
            return points;
        };
        // Ein Ziel, das der Spieler nicht mehr sieht, verrät auch die Linie nicht.
        let place_of = |id: EntityId| {
            let unit = view.units().find(|u| u.id == id).map(|u| u.pos);
            unit.or_else(|| view.structure(id).map(|s| s.area.centre()))
        };
        let own = |id: EntityId| view.units().find(|u| u.id == id && u.owner == view.id());
        for unit in id_list(&units).into_iter().filter_map(own) {
            let mode = if unit.plan.repeats() {
                Self::ON_PATROL
            } else {
                Self::ON_THE_WAY
            };
            let mut add = |at: Option<Vec2>, mode: i32| {
                if let Some(at) = at {
                    let (x, z) = (at.x.to_num(), at.y.to_num());
                    points.extend([unit.id.0 as f32, x, z, mode as f32]);
                }
            };
            match unit.order {
                Order::Idle => {}
                Order::Escort { unit, .. } => add(place_of(unit), Self::ON_ESCORT),
                Order::Attack { target, .. } => add(place_of(target), mode),
                Order::Land { base, .. } => add(place_of(base), mode),
                Order::Bombard { at, .. } => add(Some(at), mode),
                _ => add(Some(unit.destination()), mode),
            }
            for task in unit.plan.tasks() {
                match task {
                    Task::Move { to, .. } => add(Some(*to), mode),
                    Task::Attack { target } => add(place_of(*target), mode),
                    Task::Escort { unit } => add(place_of(*unit), Self::ON_ESCORT),
                }
            }
        }
        points
    }

    /// `at` ist ein Nachschublager oder ein eigenes Nachschubzentrum.
    #[func]
    fn order_supply(&mut self, player: u8, units: PackedInt32Array, at: u32) {
        let units = id_list(&units);
        let at = EntityId(at);
        self.order(player, Command::Supply { units, at });
    }

    /// `kind` ist ein Index in [`Self::unit_types`].
    #[func]
    fn order_produce(&mut self, player: u8, structure: u32, kind: u32) {
        let structure = EntityId(structure);
        let kind = kind as usize;
        self.order(player, Command::Produce { structure, kind });
    }

    #[func]
    fn order_cancel(&mut self, player: u8, structure: u32, index: u32) {
        let structure = EntityId(structure);
        let index = index as usize;
        self.order(player, Command::Cancel { structure, index });
    }

    #[func]
    fn order_rally(&mut self, player: u8, structure: u32, to: Vector2) {
        if let Some(to) = to_vec2(to) {
            let structure = EntityId(structure);
            self.order(player, Command::Rally { structure, to });
        }
    }

    #[func]
    fn order_sell(&mut self, player: u8, structure: u32) {
        let structure = EntityId(structure);
        self.order(player, Command::Sell { structure });
    }

    /// Schließt einen eigenen Förderturm an oder flickt seine Pipeline.
    #[func]
    fn order_pipeline(&mut self, player: u8, structure: u32) {
        let structure = EntityId(structure);
        self.order(player, Command::Pipeline { structure });
    }

    /// Kauft einen Ausbau eines fertigen Gebäudes. `annex` ist ein Index in `annexes` seines Typs.
    #[func]
    fn order_extend(&mut self, player: u8, structure: u32, annex: u32) {
        let (structure, annex) = (EntityId(structure), annex as usize);
        self.order(player, Command::Extend { structure, annex });
    }

    /// Beginnt eine Forschung in einem fertigen Gebäude. `project` ist ein Index in
    /// [`Self::project_types`].
    #[func]
    fn order_develop(&mut self, player: u8, structure: u32, project: u32) {
        let (structure, project) = (EntityId(structure), project as usize);
        self.order(player, Command::Develop { structure, project });
    }

    /// Bricht die laufende Forschung eines Gebäudes ab. Der Preis kommt zurück.
    #[func]
    fn order_abandon(&mut self, player: u8, structure: u32) {
        let structure = EntityId(structure);
        self.order(player, Command::Abandon { structure });
    }

    /// Lässt Fahrzeuge mit geladenen Nebelwerfern im Rauch verschwinden.
    #[func]
    fn order_smoke(&mut self, player: u8, units: PackedInt32Array) {
        let units = id_list(&units);
        self.order(player, Command::Smoke { units });
    }

    /// `upgrade` ist ein Index in [`Self::upgrade_types`].
    #[func]
    fn order_research(&mut self, player: u8, upgrade: u32) {
        let upgrade = upgrade as usize;
        self.order(player, Command::Research { upgrade });
    }

    /// `weapon` ist ein Index in [`Self::weapon_types`].
    #[func]
    fn order_strike(&mut self, player: u8, weapon: u32, at: Vector2) {
        if let Some(at) = to_vec2(at) {
            let weapon = weapon as usize;
            self.order(player, Command::Strike { weapon, at });
        }
    }

    #[func]
    fn order_donate(&mut self, player: u8, to: u8, supplies: u32) {
        let to = PlayerId(to);
        self.order(player, Command::Donate { to, supplies });
    }

    #[func]
    fn tick(&self) -> i64 {
        self.game.as_ref().map_or(0, |g| g.world().tick().into())
    }

    /// Nummer des Siegers oder -1, solange gekämpft wird.
    #[func]
    fn winner(&self) -> i32 {
        let winner = self.game.as_ref().and_then(|g| g.world().winner());
        winner.map_or(-1, |player| player.0.into())
    }

    /// Prüfsumme des Spielzustands, zum Vergleich zwischen Rechnern.
    #[func]
    fn state_hash(&self) -> GString {
        let hash = self.game.as_ref().map_or(0, |g| g.world().state_hash());
        GString::from(&format!("{hash:016x}"))
    }
}

impl RtsSimulation {
    fn known_rules(&self) -> Result<Arc<Rules>, DataError> {
        let missing = || DataError("Die Spielregeln sind noch nicht geladen".into());
        self.rules.clone().ok_or_else(missing)
    }

    /// Zeigt diese Partie von jetzt an.
    fn open(&mut self, game: Result<Game, DataError>) -> GString {
        let game = match game {
            Ok(game) => game,
            Err(error) => return message(&error),
        };
        let mut session = Session {
            previous: poses(game.world()),
            game,
            marks: Marks::default(),
            commands: Vec::new(),
            events: Array::new(),
            fog: Vec::new(),
            clock: 0.0,
        };
        session.fog = session.brightness(self.viewer);
        self.game = Some(session);
        self.line = None;
        GString::new()
    }

    /// Wie [`Self::open`] für eine andere Stelle derselben Partie. Die Zwischenstände bleiben.
    fn reopen(&mut self, game: Result<Game, DataError>) -> GString {
        let marks = self.game.as_mut().map(|g| std::mem::take(&mut g.marks));
        let error = self.open(game);
        if let (Some(session), Some(marks)) = (&mut self.game, marks) {
            session.marks = marks;
        }
        error
    }

    fn order(&mut self, player: u8, command: Command) {
        if let Some(line) = &self.line {
            // Für wen er gilt, weiß der Gastgeber.
            line.borrow().order(command);
        } else if let Some(game) = &mut self.game {
            let player = PlayerId(player);
            game.commands.push(PlayerCommand { player, command });
        }
    }
}

impl Session {
    fn world(&self) -> &World {
        self.game.world()
    }

    /// Sicht des Spielers `viewer` oder `None`, wenn alles zu sehen ist.
    fn view(&self, viewer: i32) -> Option<View<'_>> {
        let player = u8::try_from(viewer).ok()?;
        self.world().view(PlayerId(player))
    }

    fn units(&self, viewer: i32) -> Vec<&Unit> {
        match self.view(viewer) {
            Some(view) => view.units().collect(),
            None => self.world().units().iter().collect(),
        }
    }

    fn structures(&self, viewer: i32) -> Vec<&Structure> {
        match self.view(viewer) {
            Some(view) => view.structures().collect(),
            None => self.world().structures().iter().collect(),
        }
    }

    fn known_structures(&self, viewer: i32) -> Vec<EntityId> {
        self.structures(viewer).iter().map(|s| s.id).collect()
    }

    fn depots(&self, viewer: i32) -> &[Depot] {
        self.view(viewer)
            .map_or(self.world().depots(), |view| view.depots())
    }

    /// Helligkeit jeder Zelle nach dem Stand der Simulation.
    fn brightness(&self, viewer: i32) -> Vec<f32> {
        let Some(view) = self.view(viewer) else {
            let map = self.world().map();
            return vec![VISIBLE; (map.width() * map.height()) as usize];
        };
        let cells = view.visible().as_slice().iter();
        cells
            .zip(view.explored().as_slice())
            .map(|cell| match cell {
                (true, _) => VISIBLE,
                (_, true) => EXPLORED,
                _ => UNEXPLORED,
            })
            .collect()
    }
}

/// Bekommt der Spieler das Ereignis des letzten Ticks mit? `known` sind die Gebäude, die er davor
/// kannte.
fn notices(world: &World, view: View, known: &[EntityId], event: &Event) -> bool {
    // `units` enthält eigene immer und fremde nur, wenn sie zu sehen sind.
    let shows_unit = |id: EntityId| view.units().any(|u| u.id == id);
    let is_own = |id: EntityId| {
        let owner = world.unit(id).map(|u| u.owner);
        let landmark = || world.landmark(id);
        owner
            .or(world.structure(id).map(|s| s.owner))
            .or_else(|| landmark()?.holder)
            == Some(view.id())
    };
    let shows_landmark = |id: EntityId| {
        let landmark = world.landmark(id);
        landmark.is_some_and(|l| view.sees_part_of(l.area))
    };
    match event {
        // Wer aus einem Bunker schießt, ist selbst nicht zu sehen.
        Event::Fired { shooter, .. } => {
            let place = berth_of(world, *shooter).unwrap_or(*shooter);
            let is_seen = |s: &Structure| view.sees_part_of(s.area);
            let house = world.house(place);
            shows_unit(*shooter)
                || view.structure(place).is_some_and(is_seen)
                || house.is_some_and(|h| view.sees_part_of(h.area))
        }
        Event::Delivered { by, .. } => shows_unit(*by) || is_own(*by),
        Event::Occupied {
            landmark,
            player,
            previous,
        }
        | Event::Razed {
            landmark,
            player,
            previous,
        } => [Some(*player), *previous].contains(&Some(view.id())) || shows_landmark(*landmark),
        Event::Restored { landmark, player } => *player == view.id() || shows_landmark(*landmark),
        Event::Pipeline { structure, .. } => is_own(*structure),
        Event::Dropped { unit, structure } => shows_unit(*unit) || is_own(*structure),
        Event::Impact { pos, hit, .. } => view.sees(*pos) || hit.is_some_and(is_own),
        // Von einem Gebäude sieht man vielleicht nur eine Ecke. Dass er es danach nicht mehr
        // kennt, heißt aber, dass er beim Einsturz zugesehen hat.
        Event::Destroyed { id, owner, pos, .. } => {
            *owner == view.id()
                || view.sees(*pos)
                || known.contains(id) && view.structure(*id).is_none()
        }
        Event::Completed { structure } | Event::Extended { structure } => is_own(*structure),
        Event::Produced { owner, .. } | Event::Promoted { owner, .. } => *owner == view.id(),
        Event::Researched { player, .. } | Event::Developed { player, .. } => *player == view.id(),
        Event::Smoked { unit } | Event::Flared { unit } => world
            .unit(*unit)
            .is_some_and(|u| u.owner == view.id() || view.sees(u.pos)),
        Event::Donated { from, to, .. } => [*from, *to].contains(&view.id()),
        // Vor Schlägen werden alle gewarnt.
        Event::Strike { .. } => true,
        Event::Intercepted { owner, pos, .. } | Event::Jammed { owner, pos, .. } => {
            *owner == view.id() || view.sees(*pos)
        }
    }
}

/// Fahrzeug oder Gebäude, in dem diese Einheit sitzt
fn berth_of(world: &World, unit: EntityId) -> Option<EntityId> {
    Some(world.unit(unit)?.aboard?.carrier)
}

fn structure_to_dict(
    world: &World,
    structure: &Structure,
    is_visible: bool,
    is_own: bool,
) -> VarDictionary {
    let rules = world.rules();
    let kind = &rules.structures[structure.kind];
    let share = |part: u32, whole: u32| part as f32 / whole as f32;
    let lines = structure.queue.iter().zip(structure.production);
    let progress = lines.map(|(unit, done)| share(done, rules.units[*unit].build_ticks));
    let annex = structure.annex.zip(structure.planned_annex(rules));
    vdict! {
        "id" => structure.id.0,
        "player" => i32::from(structure.owner.0),
        "kind" => structure.kind as i64,
        "visible" => is_visible,
        "position" => point(structure.area.centre()),
        "size" => point(structure.area.size()),
        "facing" => structure.facing as i64,
        "rotation" => model_rotation(structure.facing),
        "health" => structure.hit_points as f32 / kind.hit_points as f32,
        "built" => share(structure.built, kind.build_ticks),
        // Waldfelder, die Pioniere vorher noch roden
        "trees" => structure.trees,
        // Fortschritt der vordersten Aufträge, 0 bei denen, die noch warten
        "progress" => &progress.collect::<PackedFloat32Array>(),
        "queue" => &indices(structure.queue.iter().copied()),
        "products" => &indices(world.products(structure)),
        "gun" => rotation(structure.gun.direction),
        "connected" => structure.well.connected,
        // Index des gewählten Ausbaus oder -1, und wie weit er ist
        "annex_choice" => annex.map_or(-1, |(chosen, _)| chosen.choice as i32),
        "annex" => annex.map_or(-1.0, |(chosen, a)| share(chosen.built, a.build_ticks)),
        // Laufende Forschung als Index in `project_types` oder -1, und wie weit sie ist. Bei fremden
        // Gebäuden bleibt sie verborgen.
        "study" => structure.study.filter(|_| is_own).map_or(-1, |s| s.project as i64),
        "study_progress" => structure.study.map_or(0.0, |s| share(s.done, rules.projects[s.project].ticks)),
        "power" => structure.power(rules),
        "waited" => kind.airdrop.map_or(0.0, |a| share(structure.zone.waited, a.interval)),
        // Was der Verkauf bringt, und wie viele Sekunden er nach einem Treffer noch gesperrt ist
        "refund" => if is_own { world.refund_for(structure) } else { 0 },
        // Freie Stellplätze, bestellte Flugzeuge haben ihren schon
        "free_stands" => if is_own { world.free_stands(structure) } else { 0 },
        "free_pads" => if is_own { world.free_pads(structure) } else { 0 },
        "alarm" => if is_own { structure.alarm(world.tick()) as f32 / TICKS_PER_SECOND as f32 } else { 0.0 },
        "has_rally" => structure.rally.is_some(),
        "rally" => point(structure.rally.unwrap_or(structure.area.centre())),
    }
}

fn is_parked(unit: &Unit) -> bool {
    let wing = unit.wing.as_ref();
    wing.is_some_and(|w| w.stage == Stage::Parked) || unit.hover.is_some_and(|h| h.height == 0)
}

/// Ladung von 0 bis 1: Kisten eines Transporters, Bewaffnung eines Flugzeugs oder Drohnen eines Trupps
fn load(unit: &Unit, kind: &UnitType) -> f32 {
    if let (Some(drones), Some(kit)) = (unit.drones, kind.drones) {
        return drones.ready as f32 / kit.count as f32;
    }
    match (&unit.wing, &kind.sortie) {
        (Some(wing), Some(sortie)) => wing.ammo as f32 / sortie.payload as f32,
        _ => unit.cargo as f32 / kind.cargo.max(1) as f32,
    }
}

/// Gehört die Waffe zu einem Flugzeug, das einen Fliegerhorst braucht?
fn is_jet_weapon(rules: &Rules, weapon: usize) -> bool {
    let mut jets = rules.units.iter().filter(|u| u.is_jet());
    jets.any(|u| u.weapon == Some(weapon))
}

/// Besonderheiten einer Einheit für [`RtsSimulation::unit_poses`]
fn flags(unit: &Unit, kind: &UnitType, view: Option<View>) -> i32 {
    let is_known_decoy = view.map_or(!unit.is_real(), |v| v.is_known_decoy(unit));
    let has_smoke = kind.has_smoke && unit.smoke_reload == 0;
    let is_located = view.is_some_and(|v| v.id() != unit.owner && v.has_located(unit));
    let marks = [
        (unit.hidden, RtsSimulation::HIDDEN),
        (unit.habits.tends, RtsSimulation::TENDS),
        (unit.habits.holds, RtsSimulation::HOLDS),
        (unit.habits.holds_fire, RtsSimulation::HOLDS_FIRE),
        (!unit.is_outside(), RtsSimulation::ABOARD),
        (unit.is_set_up(), RtsSimulation::SET_UP),
        (unit.jammed, RtsSimulation::JAMMED),
        (is_located, RtsSimulation::LOCATED),
        (unit.plating > 0, RtsSimulation::PLATED),
        (is_parked(unit), RtsSimulation::PARKED),
        (is_known_decoy, RtsSimulation::DECOY),
        (unit.smoked, RtsSimulation::SMOKED),
        (has_smoke, RtsSimulation::SMOKE_READY),
        (unit.is_piloting(), RtsSimulation::PILOTING),
    ];
    marks.iter().filter(|(on, _)| *on).map(|(_, bit)| bit).sum()
}

/// Warum hier nicht gebaut werden kann. `kind` ist der Index des Bauwerks in `types`.
fn explain(refusal: Refusal, types: &[StructureType], kind: usize) -> String {
    match refusal {
        Refusal::Unknown => "Hier nicht".into(),
        Refusal::Requires(other) => format!("Zuerst nötig: {}", types[other].name),
        Refusal::Unaffordable => "Zu wenig Nachschub".into(),
        Refusal::OffMap => "Zu nah am Kartenrand".into(),
        Refusal::Unexplored => "Noch nicht erkundet".into(),
        Refusal::NearDepot => "Zu nah am Nachschublager".into(),
        Refusal::NearLandmark => "Zu nah an einem zivilen Gebäude".into(),
        Refusal::Terrain => "Fels oder Wasser im Weg".into(),
        Refusal::NoForest => "Hier steht kein Wald".into(),
        Refusal::Town => "Häuser im Weg".into(),
        Refusal::NearBuilding => "Zu nah an einem Gebäude".into(),
        Refusal::BlocksGate => "Versperrt eine Zufahrt".into(),
        Refusal::NoExit if types[kind].takes_supplies => {
            "Transporter brauchen rundherum Platz".into()
        }
        Refusal::NoExit => "Vor dem Tor ist kein Platz".into(),
        Refusal::Occupied => "Gegnerische Einheiten im Weg".into(),
        Refusal::CutsOff => "Hier käme niemand mehr durch".into(),
        Refusal::Limit => {
            let limit = types[kind].limit.unwrap_or(0);
            format!("Mehr als {limit} davon sind nicht möglich")
        }
        Refusal::NoOil => "Nur auf einem Ölfeld".into(),
        Refusal::OnOilField => "Hier ist Platz für einen Förderturm".into(),
        Refusal::OnPipeline => "Hier liegt eine Pipeline".into(),
        Refusal::Duplicate => "Hier verläuft schon ein Graben".into(),
    }
}

fn mine_names(rules: &Rules, structure: &StructureType) -> PackedStringArray {
    let names = structure.mines.iter().flat_map(|mines| {
        let weapons = Faction::ALL.map(|f| &rules.weapons[mines.weapon_of(f)]);
        weapons.map(|w| GString::from(&w.name))
    });
    names.collect()
}

fn is_mine(rules: &Rules, weapon: &str) -> bool {
    let mut fields = rules.structures.iter().filter_map(|s| s.mines.as_ref());
    fields.any(|m| {
        Faction::ALL
            .iter()
            .any(|f| rules.weapons[m.weapon_of(*f)].id == weapon)
    })
}

fn care_patients(care: Option<Care>) -> String {
    care.map_or(String::new(), |c| identifier(&c.patients))
}

fn ground_to_dict(ground: &Ground, footing: Option<&Footing>) -> VarDictionary {
    let mut effects = VarDictionary::new();
    for (name, value) in footing.into_iter().flat_map(|f| f.entries()) {
        effects.set(name, value);
    }
    vdict! {
        "name" => ground.name.as_str(),
        "text" => ground.text.as_str(),
        "conceals" => footing.is_some_and(|f| f.conceals),
        "effects" => &effects,
    }
}

fn annex_to_dict(annex: &Annex) -> VarDictionary {
    let perks = annex.perks;
    vdict! {
        "id" => annex.id.as_str(),
        "name" => annex.name.as_str(),
        "cost" => annex.cost,
        "seconds" => annex.build_ticks / TICKS_PER_SECOND,
        "power" => annex.power,
        "care_radius" => annex.care.map_or(0.0, |c| c.radius.to_num::<f32>()),
        "care_percent" => annex.care.map_or(0, |c| c.repair),
        "care_patients" => care_patients(annex.care),
        "lines" => perks.lines as i64,
        "plating" => perks.plating,
        "rank" => perks.rank as i64,
        "backup" => perks.backup,
        "haul" => perks.haul,
        "hardening" => perks.hardening,
        "sight" => perks.sight_m,
        "air_watch" => perks.air_watch_m,
        "strike_haste" => perks.strike_haste,
        "cover" => perks.cover,
        "service" => perks.service,
    }
}

/// Aufstellung aus denselben Angaben wie bei `RtsSimulation::start`
fn set_up(
    scenario: &str,
    map: String,
    seats: &Array<VarDictionary>,
    terms: &VarDictionary,
    seed: u32,
) -> Result<Setup, DataError> {
    let mut scenario = Scenario::from_ron(scenario)?;
    scenario.seed = seed.into();
    scenario.terms = to_terms(terms);
    let mut computers = vec![None; scenario.players.len()];
    if !seats.is_empty() {
        scenario.players.clear();
        computers.clear();
    }
    for (player, seat) in seats.iter_shared().enumerate() {
        let number = |key: &str| seat.get(key).and_then(|v| v.try_to::<i64>().ok());
        let wanted = number("faction").and_then(|i| usize::try_from(i).ok());
        let faction = wanted.and_then(|i| Faction::ALL.get(i));
        let error = || DataError(format!("Spieler {}: Fraktion fehlt", player + 1));
        scenario.players.push(*faction.ok_or_else(error)?);
        let team = number("team").and_then(|t| u8::try_from(t).ok());
        scenario.teams.push(team.unwrap_or(0));
        let start = number("start").and_then(|s| usize::try_from(s).ok());
        scenario.starts.push(start.unwrap_or(player));
        let choice = |key: &str| number(key).and_then(|i| usize::try_from(i).ok());
        let level = choice("computer").and_then(|l| Difficulty::ALL.get(l));
        computers.push(level.map(|level| Opponent {
            level: *level,
            stance: choice("stance").and_then(|s| Stance::ALL.get(s)).copied(),
            focus: choice("focus").and_then(|f| Focus::ALL.get(f)).copied(),
        }));
    }
    Ok(Setup {
        scenario,
        map,
        computers,
    })
}

/// Abmachungen aus `goal`, `disclosure`, `strikes`, `truce` und `limit`. Was fehlt, ist wie üblich.
fn to_terms(wanted: &VarDictionary) -> Terms {
    let number = |key: &str| wanted.get(key).and_then(|v| v.try_to::<i64>().ok());
    let choice = |key: &str| number(key).and_then(|i| usize::try_from(i).ok());
    let seconds = |key: &str| number(key).and_then(|s| u32::try_from(s).ok());
    let strikes = wanted.get("strikes").and_then(|v| v.try_to::<bool>().ok());
    let goal = choice("goal").and_then(|i| Goal::ALL.get(i));
    let disclosure = choice("disclosure").and_then(|i| Disclosure::ALL.get(i));
    Terms {
        goal: goal.copied().unwrap_or_default(),
        disclosure: disclosure.copied().unwrap_or_default(),
        no_strikes: strikes == Some(false),
        truce: seconds("truce").unwrap_or(0).min(LONGEST_TERM),
        limit: seconds("limit").unwrap_or(0).min(LONGEST_TERM),
    }
}

fn message(error: &DataError) -> GString {
    GString::from(&error.to_string())
}

fn id_list(ids: &PackedInt32Array) -> Vec<EntityId> {
    ids.as_slice()
        .iter()
        .map(|id| EntityId(*id as u32))
        .collect()
}

/// Name einer Variante als Kennung für GDScript, aus `AntiTankTeam` wird `anti_tank_team`.
fn identifier(variant: &impl std::fmt::Debug) -> String {
    let mut name = String::new();
    for letter in format!("{variant:?}").chars() {
        if letter.is_uppercase() && !name.is_empty() {
            name.push('_');
        }
        name.extend(letter.to_lowercase());
    }
    name
}

/// Ein Text je Zuschlag, zum Beispiel „+8 % Schaden“.
fn describe(bonus: Bonus) -> PackedStringArray {
    let entries = bonus.entries();
    entries
        .map(|(name, value)| GString::from(&format!("+{value} % {name}")))
        .collect()
}

fn indices(list: impl Iterator<Item = usize>) -> PackedInt32Array {
    list.map(|index| index as i32).collect()
}

/// Index für GDScript, -1 steht für „keiner“.
fn seconds(tick: u32) -> f32 {
    tick as f32 / TICKS_PER_SECOND as f32
}

fn amounts(values: &[u32]) -> PackedInt32Array {
    values.iter().map(|v| *v as i32).collect()
}

/// Art und Index eines Typs, siehe [`RtsSimulation::UNIT`]
fn thing(thing: Thing) -> [i32; 2] {
    match thing {
        Thing::Unit(kind) => [RtsSimulation::UNIT, kind as i32],
        Thing::Structure(kind) => [RtsSimulation::STRUCTURE, kind as i32],
        Thing::Strike(kind) => [RtsSimulation::STRIKE, kind as i32],
    }
}

fn tally(counts: &BTreeMap<Thing, u32>) -> PackedInt32Array {
    let counts = counts.iter();
    let rows = counts.map(|(kind, count)| (thing(*kind), *count as i32));
    rows.flat_map(|([art, kind], count)| [art, kind, count])
        .collect()
}

fn duels(duels: &BTreeMap<Duel, u32>) -> PackedInt32Array {
    let duels = duels.iter();
    duels
        .flat_map(|(duel, count)| {
            let ([a, b], [c, d]) = (thing(duel.by), thing(duel.what));
            [a, b, i32::from(duel.foe.0), c, d, *count as i32]
        })
        .collect()
}

fn index(index: Option<usize>) -> i64 {
    index.map_or(-1, |i| i as i64)
}

fn point(pos: Vec2) -> Vector2 {
    Vector2::new(pos.x.to_num(), pos.y.to_num())
}

/// Zu große oder ungültige Werte würden beim Umwandeln einen Abbruch auslösen.
fn to_vec2(at: Vector2) -> Option<Vec2> {
    (at.is_finite() && at.length() < 100_000.0)
        .then(|| Vec2::new(Fx::from_num(at.x), Fx::from_num(at.y)))
}

fn poses(world: &World) -> Vec<Pose> {
    let units = world.units().iter();
    units
        .map(|u| Pose {
            id: u.id,
            pos: u.pos,
            heading: u.heading,
            gun: u.gun.direction,
        })
        .collect()
}

fn blend(from: Fx, to: Fx, progress: f64) -> f32 {
    let (from, to) = (from.to_num::<f64>(), to.to_num::<f64>());
    (from + (to - from) * progress) as f32
}

/// Godot dreht um die Hochachse andersherum als die Simulation.
fn rotation(angle: Angle) -> f32 {
    (-f64::from(angle.0) / 2_f64.powi(32) * TAU) as f32
}

/// Drehung eines Gebäudes. Im Modell zeigt das Tor nach Süden.
fn model_rotation(facing: Facing) -> f32 {
    let turned = facing.angle().0.wrapping_sub(Facing::South.angle().0);
    rotation(Angle(turned))
}

/// Himmelsrichtung wie in [`RtsSimulation::structures`].
fn to_facing(index: u32) -> Facing {
    Facing::ALL[index as usize % Facing::ALL.len()]
}

fn blend_rotation(from: Angle, to: Angle, progress: f64) -> f32 {
    let step = f64::from(to.0.wrapping_sub(from.0) as i32) * progress;
    rotation(Angle(from.0.wrapping_add(step as i64 as u32)))
}

fn event_to_dict(world: &World, event: &Event) -> VarDictionary {
    match event {
        Event::Fired {
            shooter,
            weapon,
            direction,
        } => vdict! {
            "type" => "fired",
            "shooter" => shooter.0,
            // Bunker, aus dem geschossen wird, sonst 0
            "carrier" => berth_of(world, *shooter).map_or(0, |id| id.0),
            "weapon" => *weapon as i64,
            "rotation" => rotation(*direction),
        },
        Event::Impact {
            pos,
            way,
            weapon,
            hit,
            airborne,
        } => vdict! {
            "type" => "impact",
            "position" => point(*pos),
            "way" => point(*way),
            "weapon" => *weapon as i64,
            // Kennungen beginnen bei 1.
            "hit" => hit.map_or(0, |id| id.0),
            "airborne" => *airborne,
            // Gegen ein Haus, ein Gebäude oder hohe Felsen
            "wall" => !airborne && world.map().is_walled(*pos),
        },
        Event::Destroyed {
            id, pos, is_decoy, ..
        } => vdict! {
            "type" => "destroyed",
            "id" => id.0,
            "position" => point(*pos),
            // Aus einer Attrappe ist nur die Luft heraus.
            "is_decoy" => *is_decoy,
        },
        Event::Completed { structure } => vdict! {
            "type" => "completed",
            "structure" => structure.0,
        },
        Event::Extended { structure } => vdict! {
            "type" => "extended",
            "structure" => structure.0,
        },
        Event::Produced { unit, .. } => vdict! {
            "type" => "produced",
            "unit" => unit.0,
        },
        Event::Promoted { unit, rank, .. } => vdict! {
            "type" => "promoted",
            "unit" => unit.0,
            "rank" => *rank as i64,
        },
        Event::Delivered { by, supplies } => vdict! {
            "type" => "delivered",
            "by" => by.0,
            "supplies" => *supplies,
        },
        Event::Occupied {
            landmark,
            player,
            previous,
        } => vdict! {
            "type" => "occupied",
            "landmark" => landmark.0,
            "player" => i32::from(player.0),
            "previous" => previous.map_or(-1, |p| i32::from(p.0)),
        },
        Event::Razed {
            landmark,
            player,
            previous,
        } => vdict! {
            "type" => "razed",
            "landmark" => landmark.0,
            "player" => i32::from(player.0),
            "previous" => previous.map_or(-1, |p| i32::from(p.0)),
        },
        Event::Restored { landmark, player } => vdict! {
            "type" => "restored",
            "landmark" => landmark.0,
            "player" => i32::from(player.0),
        },
        Event::Pipeline {
            structure,
            connected,
        } => vdict! {
            "type" => "pipeline",
            "structure" => structure.0,
            "connected" => *connected,
        },
        Event::Dropped { unit, structure } => vdict! {
            "type" => "dropped",
            "unit" => unit.0,
            "structure" => structure.0,
            "seconds" => FALL_TICKS as f32 / TICKS_PER_SECOND as f32,
        },
        Event::Researched { upgrade, .. } => vdict! {
            "type" => "researched",
            "upgrade" => *upgrade as i64,
        },
        Event::Developed { project, .. } => vdict! {
            "type" => "developed",
            "project" => *project as i64,
        },
        Event::Smoked { unit } => vdict! {
            "type" => "smoked",
            "unit" => unit.0,
        },
        Event::Flared { unit } => vdict! {
            "type" => "flared",
            "unit" => unit.0,
        },
        Event::Donated { from, to, supplies } => vdict! {
            "type" => "donated",
            "from" => i32::from(from.0),
            "to" => i32::from(to.0),
            "supplies" => *supplies,
        },
        Event::Strike { player, weapon, at } => vdict! {
            "type" => "strike",
            "player" => i32::from(player.0),
            "weapon" => *weapon as i64,
            "position" => point(*at),
        },
        Event::Jammed { owner, pos, weapon } => vdict! {
            "type" => "jammed",
            "player" => i32::from(owner.0),
            "weapon" => *weapon as i64,
            "position" => point(*pos),
        },
        Event::Intercepted {
            owner,
            pos,
            weapon,
            airborne,
        } => vdict! {
            "type" => "intercepted",
            "player" => i32::from(owner.0),
            "weapon" => *weapon as i64,
            "position" => point(*pos),
            "airborne" => *airborne,
        },
    }
}
