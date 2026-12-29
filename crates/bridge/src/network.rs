// SPDX-License-Identifier: GPL-3.0-or-later
//! Runden mit mehreren Menschen: eröffnen, finden, beitreten und miteinander reden.

use std::cell::RefCell;
use std::net::Ipv4Addr;
use std::rc::Rc;
use std::sync::Arc;

use godot::prelude::*;
use rts_net::beacon::Finder;
use rts_net::protocol::{Key, ToHost};
use rts_net::relay::Room;
use rts_net::{Client, ClientId, Entrance, Notice, Server, Target, fingerprint};
use rts_sim::rules::DataError;
use rts_sim::{Game, PlayerId, Rules, Setup};

use crate::{RtsSimulation, point, set_up, to_vec2};

pub type Line = Rc<RefCell<Client>>;

/// Eine Partie, die auf den Aufbau wartet
enum Pending {
    Fresh(Box<Setup>),
    State(Vec<u8>),
}

#[derive(GodotClass)]
#[class(init, base=RefCounted)]
pub struct RtsNetwork {
    server: Option<Server>,
    line: Option<Line>,
    pending: Option<Pending>,
    finder: Option<Finder>,
}

#[godot_api]
impl RtsNetwork {
    /// Eröffnet eine Runde, die im eigenen Netz zu finden ist. Mit `relay`, der Adresse eines
    /// Vermittlungsservers samt Port, bekommt sie auch einen Raumcode. Liefert, was schiefging.
    #[func]
    fn host(&mut self, simulation: Gd<RtsSimulation>, name: String, relay: String) -> GString {
        self.leave();
        let Some(fingerprint) = version(&simulation) else {
            return "Die Spieldaten fehlen.".into();
        };
        let relay = Some(relay).filter(|r| !r.is_empty());
        let entrance = Entrance { relay, port: None };
        match Server::open(fingerprint, &name, &entrance) {
            Ok((server, client)) => {
                self.server = Some(server);
                self.line = Some(Rc::new(RefCell::new(client)));
                GString::new()
            }
            Err(error) => {
                let text = format!("Auf diesem Rechner lässt sich keine Runde eröffnen: {error}");
                text.as_str().into()
            }
        }
    }

    /// Tritt einer Runde im eigenen Netz bei. `address` nennt Rechner und Port. Mit `key` von einem früheren
    /// Mal geht es dort weiter, wo man war. Ob es klappt, meldet [`Self::poll`].
    #[func]
    fn join(
        &mut self,
        simulation: Gd<RtsSimulation>,
        address: String,
        name: String,
        key: PackedInt64Array,
    ) {
        self.knock(&simulation, Target::Direct(address), &name, &key);
    }

    /// Tritt dem Raum mit diesem Code auf dem Vermittlungsserver `relay` bei.
    #[func]
    fn enter(
        &mut self,
        simulation: Gd<RtsSimulation>,
        relay: String,
        code: String,
        name: String,
        key: PackedInt64Array,
    ) {
        self.knock(&simulation, Target::Room { relay, code }, &name, &key);
    }

    /// Verlässt die Runde. Wer sie eröffnet hat, beendet sie damit für alle.
    #[func]
    fn leave(&mut self) {
        if let Some(line) = self.line.take() {
            line.borrow_mut().leave();
        }
        self.server = None;
        self.pending = None;
    }

    #[func]
    fn is_open(&self) -> bool {
        self.line.is_some()
    }

    #[func]
    fn is_host(&self) -> bool {
        self.server.is_some()
    }

    /// Eigene Kennung in der Runde
    #[func]
    fn me(&self) -> i64 {
        self.ask(-1, |client| client.me().0.into())
    }

    /// Damit lässt sich nach einem Abbruch oder Neustart zurückkehren.
    #[func]
    fn key(&self) -> PackedInt64Array {
        let key = self.ask(None, Client::key);
        key.map_or(PackedInt64Array::new(), |key| {
            key.iter().map(|part| part.cast_signed()).collect()
        })
    }

    /// Alle in der Runde: `id`, `name`, `is_here` und `delay`, die Laufzeit in Millisekunden
    #[func]
    fn people(&self) -> Array<VarDictionary> {
        self.ask(Array::new(), |client| {
            let people = client.people().iter().map(|person| {
                vdict! {
                    "id" => person.id.0,
                    "name" => person.name.as_str(),
                    "is_here" => person.is_here,
                    "delay" => person.delay,
                }
            });
            people.collect()
        })
    }

    /// Wer in der Partie für wen spielt: je Spieler die Kennung eines Menschen, sonst -1
    #[func]
    fn seats(&self, players: u8) -> PackedInt32Array {
        self.ask(PackedInt32Array::new(), |client| {
            let who = |player: PlayerId| {
                let seat = client.seats().iter().find(|(_, p)| *p == player);
                seat.map_or(-1, |(who, _)| who.0 as i32)
            };
            (0..players).map(|p| who(PlayerId(p))).collect()
        })
    }

    /// Eigener Spieler in der Partie, -1 ohne
    #[func]
    fn player(&self) -> i32 {
        self.ask(-1, |client| client.player().map_or(-1, |p| p.0.into()))
    }

    /// Woran die Partie gerade ist: `tempo` in Prozent, `paused_by`, `loading`, `missing` (Kennung und
    /// Sekunden, bis der Computer übernimmt), `slow` und `is_running`. Kennungen sind -1 ohne jemanden.
    #[func]
    fn standing(&self) -> VarDictionary {
        self.ask(VarDictionary::new(), |client| {
            let standing = client.standing();
            let who = |id: Option<ClientId>| id.map_or(-1, |id| i64::from(id.0));
            let loading = standing.loading.iter().map(|id| id.0 as i32);
            let missing = standing.missing.iter();
            let missing = missing.map(|(id, left)| Vector2i::new(id.0 as i32, (*left).into()));
            vdict! {
                "tempo" => standing.tempo,
                "paused_by" => who(standing.paused_by),
                "loading" => &loading.collect::<PackedInt32Array>(),
                "missing" => &missing.collect::<Array<Vector2i>>(),
                "slow" => who(standing.slow),
                "is_running" => standing.is_running(),
            }
        })
    }

    /// Raum im Internet: `state` ist `none`, `asking`, `open` oder `unreachable`, dazu `code`. `port` gilt im
    /// eigenen Netz.
    #[func]
    fn room(&self) -> VarDictionary {
        let Some(server) = &self.server else {
            return VarDictionary::new();
        };
        let (state, code) = match server.room() {
            Room::None => ("none", String::new()),
            Room::Asking => ("asking", String::new()),
            Room::Open(code) => ("open", code),
            Room::Unreachable => ("unreachable", String::new()),
        };
        vdict! { "state" => state, "code" => code.as_str(), "port" => server.port() }
    }

    /// Was andere bei der Suche über diese Runde lesen
    #[func]
    fn announce(&self, map: String, places: u8) {
        if let Some(server) = &self.server {
            server.announce(&map, places);
        }
    }

    /// Beginnt oder beendet die Suche im eigenen Netz. `own` sind die Adressen dieses Rechners.
    #[func]
    fn search(&mut self, on: bool, own: PackedStringArray) {
        let own = own.as_slice().iter();
        let own: Vec<Ipv4Addr> = own.filter_map(|a| a.to_string().parse().ok()).collect();
        self.finder = on.then(|| Finder::new(&own).ok()).flatten();
    }

    /// Gefundene Runden: `address`, `host`, `map`, `people`, `places`, `is_playing` und `is_same_version`
    #[func]
    fn found(&mut self, simulation: Gd<RtsSimulation>) -> Array<VarDictionary> {
        let version = version(&simulation);
        let found = self.finder.as_mut().map(Finder::poll);
        let found = found.unwrap_or_default().into_iter().map(|found| {
            let (address, banner) = (found.address.to_string(), found.banner);
            vdict! {
                "address" => address.as_str(),
                "host" => banner.host.as_str(),
                "map" => banner.map.as_str(),
                "people" => banner.people,
                "places" => banner.places,
                "is_playing" => banner.is_playing,
                "is_same_version" => Some(banner.fingerprint) == version,
            }
        });
        found.collect()
    }

    /// Was seit dem letzten Mal geschah. `type` ist `welcome`, `people`, `shared` (`topic`, `text`), `wish`
    /// (`from`, `text`), `start`, `resume`, `standing`, `reopened`, `chat` (`from`, `allies`, `text`), `mark`
    /// (`from`, `at`) oder `ended` (`text`, `is_lost`).
    #[func]
    fn poll(&mut self) -> Array<VarDictionary> {
        let notices = self.line.as_ref().map(|line| line.borrow_mut().poll());
        let notices = notices.unwrap_or_default();
        let text = |bytes: &[u8]| String::from_utf8_lossy(bytes).into_owned();
        let mut result = Array::new();
        for notice in notices {
            result.push(&match notice {
                Notice::Welcome => vdict! { "type" => "welcome" },
                Notice::People => vdict! { "type" => "people" },
                Notice::Shared { topic, content } => {
                    let text = text(&content);
                    vdict! { "type" => "shared", "topic" => topic, "text" => text.as_str() }
                }
                Notice::Wish { from, content } => {
                    let text = text(&content);
                    vdict! { "type" => "wish", "from" => from.0, "text" => text.as_str() }
                }
                Notice::Start(setup) => {
                    self.pending = Some(Pending::Fresh(setup));
                    vdict! { "type" => "start" }
                }
                Notice::Resume(state) => {
                    self.pending = Some(Pending::State(state));
                    vdict! { "type" => "resume" }
                }
                Notice::Standing => vdict! { "type" => "standing" },
                Notice::Reopened => vdict! { "type" => "reopened" },
                Notice::Chat { from, allies, text } => vdict! {
                    "type" => "chat",
                    "from" => from.0,
                    "allies" => allies,
                    "text" => text.as_str(),
                },
                Notice::Mark { from, at } => {
                    vdict! { "type" => "mark", "from" => from.0, "at" => point(at) }
                }
                Notice::Ended(reason) => {
                    let text = reason.to_string();
                    let is_lost = matches!(
                        reason,
                        rts_net::Reason::Lost
                            | rts_net::Reason::Unreachable
                            | rts_net::Reason::NoRelay
                            | rts_net::Reason::NoSuchRoom
                    );
                    vdict! { "type" => "ended", "text" => text.as_str(), "is_lost" => is_lost }
                }
            });
        }
        result
    }

    /// Die Partie ist aufgebaut und zu sehen. Sobald alle so weit sind, geht es los.
    #[func]
    fn loaded(&mut self) {
        self.pending = None;
        if let Some(line) = &self.line {
            line.borrow_mut().loaded();
        }
    }

    /// Beginnt die Partie für alle. Die Angaben sind wie bei `RtsSimulation::start`, dazu nennt `people` je
    /// Spieler die Kennung des Menschen oder -1. Liefert, was daran nicht stimmt.
    #[func]
    #[expect(clippy::too_many_arguments)]
    fn start(
        &mut self,
        simulation: Gd<RtsSimulation>,
        scenario: String,
        map: String,
        seats: Array<VarDictionary>,
        terms: VarDictionary,
        seed: u32,
        people: PackedInt32Array,
    ) -> GString {
        let setup = set_up(&scenario, map, &seats, &terms, seed);
        // Einmal zur Probe, damit nicht alle anderen auf eine Partie warten, die es nicht geben kann.
        let rules = simulation.bind().known_rules();
        let tried = setup.and_then(|setup| Game::new(rules?, setup.clone()).map(|_| setup));
        let setup = match tried {
            Ok(setup) => setup,
            Err(error) => return error.0.as_str().into(),
        };
        let seats = (0..).map(PlayerId).zip(people.as_slice());
        let seats =
            seats.filter_map(|(player, who)| Some((ClientId((*who).try_into().ok()?), player)));
        let seats = seats.collect();
        self.send(&ToHost::Start { setup, seats });
        GString::new()
    }

    /// Teilt allen etwas mit, auch denen, die später kommen.
    #[func]
    fn share(&self, topic: u8, text: String) {
        let content = text.into_bytes();
        self.send(&ToHost::Share { topic, content });
    }

    /// Bittet den Gastgeber um etwas.
    #[func]
    fn wish(&self, text: String) {
        self.send(&ToHost::Wish(text.into_bytes()));
    }

    #[func]
    fn remove(&self, who: u32) {
        self.send(&ToHost::Remove(ClientId(who)));
    }

    #[func]
    fn pause(&self, on: bool) {
        self.send(&ToHost::Pause(on));
    }

    #[func]
    fn set_tempo(&self, percent: u16) {
        self.send(&ToHost::Tempo(percent));
    }

    /// Wartet nicht länger auf jemanden, der Computer übernimmt.
    #[func]
    fn replace(&self, who: u32) {
        self.send(&ToHost::Replace(ClientId(who)));
    }

    /// Beendet die Partie, die Runde bleibt zusammen.
    #[func]
    fn reopen(&self) {
        self.send(&ToHost::Reopen);
    }

    #[func]
    fn chat(&self, text: String, allies: bool) {
        self.send(&ToHost::Chat { allies, text });
    }

    /// Zeigt Verbündeten einen Ort.
    #[func]
    fn mark(&self, at: Vector2) {
        if let Some(at) = to_vec2(at) {
            self.send(&ToHost::Mark(at));
        }
    }
}

impl RtsNetwork {
    pub fn line(&self) -> Option<Line> {
        self.line.clone()
    }

    pub fn build(&self, rules: Arc<Rules>) -> Result<Game, DataError> {
        match &self.pending {
            Some(Pending::Fresh(setup)) => Game::new(rules, (**setup).clone()),
            Some(Pending::State(state)) => Game::load(rules, state),
            None => Err(DataError("Keine Partie bereit".into())),
        }
    }

    fn knock(
        &mut self,
        simulation: &Gd<RtsSimulation>,
        target: Target,
        name: &str,
        key: &PackedInt64Array,
    ) {
        self.leave();
        let key: Option<Key> = match key.as_slice() {
            [a, b] => Some([a.cast_unsigned(), b.cast_unsigned()]),
            _ => None,
        };
        let version = version(simulation).unwrap_or(0);
        let client = Client::connect(target, version, name, key);
        self.line = Some(Rc::new(RefCell::new(client)));
    }

    fn ask<T>(&self, otherwise: T, question: impl FnOnce(&Client) -> T) -> T {
        let line = self.line.as_ref();
        line.map_or(otherwise, |line| question(&line.borrow()))
    }

    fn send(&self, message: &ToHost) {
        if let Some(line) = &self.line {
            line.borrow().send(message);
        }
    }
}

fn version(simulation: &Gd<RtsSimulation>) -> Option<u64> {
    let rules = simulation.bind().known_rules();
    rules.ok().map(|rules| fingerprint(&rules))
}
