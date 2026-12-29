// SPDX-License-Identifier: GPL-3.0-or-later
//! Die Seite eines Spielers: spricht mit dem Gastgeber, sammelt die Züge und bestimmt, wann der nächste dran
//! ist. Auch der Gastgeber spielt so mit, nur ohne Netz dazwischen.

use std::collections::VecDeque;
use std::net::{TcpStream, ToSocketAddrs};
use std::sync::Arc;
use std::sync::mpsc::{Receiver, Sender, channel};
use std::thread;
use std::time::Duration;

use rts_sim::{Command, PlayerId, Setup, TICKS_PER_SECOND, Turn, Vec2};

use crate::link::{Outlet, read_all, write_from};
use crate::protocol::{
    ClientId, HOST_LIMIT, Key, Person, Reason, Standing, ToGuest, ToHost, decode, encode,
};
use crate::relay;

const CONNECT_TIMEOUT: Duration = Duration::from_secs(6);
/// Ticks zwischen zwei Rückmeldungen und zwischen zwei Prüfsummen
const REPORT_INTERVAL: u32 = 3;
pub const HASH_INTERVAL: u32 = 90;
/// So viele Züge liegen bereit, wenn das Netz gut ist, und höchstens, wenn es stockt. Mehr davon fängt mehr auf,
/// aber jeder Befehl wirkt später.
const LEAST_STOCK: f64 = 1.5;
const MOST_STOCK: f64 = 12.0;
/// So viel mehr liegt nach jedem Stocken bereit, und so viel davon verschwindet je Sekunde wieder.
const STOCK_GAIN: f64 = 1.0;
const STOCK_LOSS: f64 = 0.05;
/// Schneller holt niemand auf.
const FASTEST: f64 = 10.0;

/// Was das Spiel erfahren muss. Züge und Technisches behält der [`Client`] für sich.
#[derive(Clone, Debug)]
pub enum Notice {
    Welcome,
    People,
    Shared {
        topic: u8,
        content: Vec<u8>,
    },
    Wish {
        from: ClientId,
        content: Vec<u8>,
    },
    Start(Box<Setup>),
    /// Inhalt eines Spielstands, mit dem es weitergeht
    Resume(Vec<u8>),
    Standing,
    Reopened,
    Chat {
        from: ClientId,
        allies: bool,
        text: String,
    },
    Mark {
        from: ClientId,
        at: Vec2,
    },
    /// Es ist vorbei. Danach kommt nichts mehr.
    Ended(Reason),
}

pub(crate) enum Incoming {
    Message(Box<ToGuest>),
    Lost(Reason),
}

/// Wohin die Verbindung geht
#[derive(Clone, Debug)]
pub enum Target {
    /// Rechner im eigenen Netz als Name oder Adresse, mit Port
    Direct(String),
    /// Raum auf einem Vermittlungsserver
    Room { relay: String, code: String },
}

pub struct Client {
    outlet: Option<Outlet>,
    inbox: Receiver<Incoming>,
    me: ClientId,
    key: Option<Key>,
    people: Vec<Person>,
    seats: Vec<(ClientId, PlayerId)>,
    standing: Standing,
    turns: VecDeque<(u32, Turn)>,
    /// Ist die Partie aufgebaut, zu der die nächsten Züge gehören?
    is_loaded: bool,
    is_state_wanted: bool,
    /// So viele Züge sollen bereitliegen.
    stock: f64,
    is_starved: bool,
}

impl Client {
    /// Stellt sich beim Gastgeber vor. Die Verbindung entsteht nebenher, [`Self::poll`] meldet, was daraus
    /// wird. Mit `key` von einem früheren Mal bekommt man seinen alten Platz.
    pub fn connect(target: Target, fingerprint: u64, name: &str, key: Option<Key>) -> Self {
        let (outlet, messages) = Outlet::local();
        let (sender, inbox) = channel();
        let answers = outlet.clone();
        thread::spawn(move || {
            let stream = match open(&target) {
                Ok(stream) => stream,
                Err(reason) => {
                    let _ = sender.send(Incoming::Lost(reason));
                    return;
                }
            };
            if write_from(&stream, messages).is_ok() {
                read_all(stream, HOST_LIMIT, |content| {
                    forward(&content, &answers, &sender).then_some(HOST_LIMIT)
                });
            }
            let _ = sender.send(Incoming::Lost(Reason::Lost));
        });
        let mut client = Self::new(outlet, inbox);
        client.key = key;
        client.send(&ToHost::Hello {
            fingerprint,
            name: name.into(),
            key,
        });
        client
    }

    /// Der Spieler am Rechner des Gastgebers. `frames` liefert, was der Server ihm schickt.
    pub(crate) fn local(outlet: Outlet, frames: Receiver<Arc<Vec<u8>>>) -> Self {
        let (sender, inbox) = channel();
        let answers = outlet.clone();
        thread::spawn(move || {
            for content in frames {
                if !forward(&content, &answers, &sender) {
                    break;
                }
            }
            let _ = sender.send(Incoming::Lost(Reason::Closed));
        });
        Self::new(outlet, inbox)
    }

    pub(crate) fn new(outlet: Outlet, inbox: Receiver<Incoming>) -> Self {
        Self {
            outlet: Some(outlet),
            inbox,
            me: ClientId::HOST,
            key: None,
            people: Vec::new(),
            seats: Vec::new(),
            standing: Standing::default(),
            turns: VecDeque::new(),
            is_loaded: false,
            is_state_wanted: false,
            stock: LEAST_STOCK,
            is_starved: false,
        }
    }

    pub fn me(&self) -> ClientId {
        self.me
    }

    /// Damit lässt sich nach einem Abbruch zurückkehren.
    pub fn key(&self) -> Option<Key> {
        self.key
    }

    pub fn people(&self) -> &[Person] {
        &self.people
    }

    pub fn standing(&self) -> &Standing {
        &self.standing
    }

    pub fn seats(&self) -> &[(ClientId, PlayerId)] {
        &self.seats
    }

    /// Für wen dieser Rechner spielt
    pub fn player(&self) -> Option<PlayerId> {
        let mine = self.seats.iter().find(|(who, _)| *who == self.me);
        mine.map(|(_, player)| *player)
    }

    pub fn send(&self, message: &ToHost) {
        if let Some(outlet) = &self.outlet {
            outlet.send(Arc::new(encode(message)));
        }
    }

    pub fn order(&self, command: Command) {
        self.send(&ToHost::Order(command));
    }

    /// Was seit dem letzten Mal ankam
    pub fn poll(&mut self) -> Vec<Notice> {
        let mut notices = Vec::new();
        while self.outlet.is_some() {
            let Ok(incoming) = self.inbox.try_recv() else {
                break;
            };
            let notice = match incoming {
                Incoming::Message(message) => self.take(*message),
                Incoming::Lost(reason) => Some(Notice::Ended(reason)),
            };
            if let Some(Notice::Ended(_)) = notice {
                self.outlet = None;
            }
            notices.extend(notice);
        }
        notices
    }

    fn take(&mut self, message: ToGuest) -> Option<Notice> {
        Some(match message {
            ToGuest::Welcome { you, key } => {
                self.me = you;
                self.key = Some(key);
                Notice::Welcome
            }
            ToGuest::Refused(reason) => Notice::Ended(reason),
            // Darauf hat schon der lesende Thread geantwortet.
            ToGuest::Ping(_) => return None,
            ToGuest::People(people) => {
                self.people = people;
                Notice::People
            }
            ToGuest::Shared { topic, content } => Notice::Shared { topic, content },
            ToGuest::Wish { from, content } => Notice::Wish { from, content },
            ToGuest::Start { setup, seats } => {
                self.expect(seats);
                Notice::Start(Box::new(setup))
            }
            ToGuest::Resume { content, seats } => {
                self.expect(seats);
                Notice::Resume(content)
            }
            ToGuest::Turn { tick, turn } => {
                self.turns.push_back((tick, turn));
                return None;
            }
            ToGuest::StateWanted => {
                self.is_state_wanted = true;
                return None;
            }
            ToGuest::Standing(standing) => {
                self.standing = standing;
                Notice::Standing
            }
            // Wer etwas zurückliegt, spielt die letzten Züge noch zu Ende.
            ToGuest::Reopened => Notice::Reopened,
            ToGuest::Chat { from, allies, text } => Notice::Chat { from, allies, text },
            ToGuest::Mark { from, at } => Notice::Mark { from, at },
        })
    }

    /// Eine neue Partie beginnt, die alten Züge gelten nicht mehr.
    fn expect(&mut self, seats: Vec<(ClientId, PlayerId)>) {
        self.seats = seats;
        self.turns.clear();
        self.is_loaded = false;
    }

    /// Die Partie ist aufgebaut und wartet auf Züge.
    pub fn loaded(&mut self) {
        self.is_loaded = true;
        self.send(&ToHost::Loaded);
    }

    /// Um so viele Ticks soll die Partie in dieser Zeit weiterlaufen. Liegen zu viele Züge bereit, etwas mehr,
    /// bei zu wenigen etwas weniger. So holt jeder auf, ohne dass es jemand sieht.
    pub fn beat(&mut self, seconds: f64) -> f64 {
        self.stock = (self.stock - STOCK_LOSS * seconds).max(LEAST_STOCK);
        let extra = self.turns.len() as f64 - self.stock;
        let rate = if extra > 0.0 {
            (1.0 + extra * 0.08).min(FASTEST)
        } else {
            (1.0 + extra * 0.1).max(0.8)
        };
        let tempo = f64::from(self.standing.tempo.max(1)) / 100.0;
        seconds * f64::from(TICKS_PER_SECOND) * tempo * rate
    }

    /// Der Zug für diesen Tick, falls er schon da ist
    pub fn next_turn(&mut self, tick: u32) -> Option<Turn> {
        if !self.is_loaded {
            return None;
        }
        // Nach einem Spielstand kommen auch Züge, die er schon enthält.
        while self.turns.front().is_some_and(|(at, _)| *at < tick) {
            self.turns.pop_front();
        }
        let next = self.turns.pop_front_if(|(at, _)| *at == tick);
        let is_starved = next.is_none() && self.standing.is_running() && tick > 0;
        if is_starved && !self.is_starved {
            self.stock = (self.stock + STOCK_GAIN).min(MOST_STOCK);
        }
        self.is_starved = is_starved;
        next.map(|(_, turn)| turn)
    }

    /// Meldet nach jedem Tick, wie weit die Partie ist. `hash` wird nur manchmal gebraucht.
    pub fn done(&self, tick: u32, hash: impl FnOnce() -> u64) {
        let hash = tick.is_multiple_of(HASH_INTERVAL).then(hash);
        if hash.is_some() || tick.is_multiple_of(REPORT_INTERVAL) {
            self.send(&ToHost::Done { tick, hash });
        }
    }

    /// Will der Gastgeber den Stand der Partie, um ihn jemandem zu geben?
    pub fn is_state_wanted(&self) -> bool {
        self.is_state_wanted && self.is_loaded
    }

    pub fn send_state(&mut self, tick: u32, content: Vec<u8>) {
        self.is_state_wanted = false;
        self.send(&ToHost::State { tick, content });
    }

    /// Verabschiedet sich. Danach kommt nichts mehr.
    pub fn leave(&mut self) {
        self.send(&ToHost::Leave);
        self.outlet = None;
    }
}

/// Reicht eine Nachricht weiter. Auf die Frage, ob noch jemand da ist, antwortet es selbst, denn das Spiel
/// ist vielleicht gerade mit Laden beschäftigt.
pub(crate) fn forward(content: &[u8], answers: &Outlet, sender: &Sender<Incoming>) -> bool {
    let Some(message) = decode(content) else {
        return false;
    };
    if let ToGuest::Ping(number) = message {
        answers.send(Arc::new(encode(&ToHost::Pong(number))));
    }
    sender.send(Incoming::Message(message.into())).is_ok()
}

fn open(target: &Target) -> Result<TcpStream, Reason> {
    match target {
        Target::Direct(address) => dial(address).ok_or(Reason::Unreachable),
        Target::Room { relay, code } => {
            let stream = dial(relay).ok_or(Reason::NoRelay)?;
            relay::join(stream, code)
        }
    }
}

/// Verbindet sich mit der ersten Adresse, die antwortet.
pub(crate) fn dial(address: &str) -> Option<TcpStream> {
    let mut addresses = address.to_socket_addrs().ok()?;
    addresses.find_map(|a| TcpStream::connect_timeout(&a, CONNECT_TIMEOUT).ok())
}
