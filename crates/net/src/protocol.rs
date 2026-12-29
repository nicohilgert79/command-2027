// SPDX-License-Identifier: GPL-3.0-or-later
//! Was sich Gastgeber und Gäste sagen, mit `postcard` als Bytes.

use std::fmt;

use rts_sim::{Command, PlayerId, Rules, Setup, Turn, Vec2};
use serde::de::DeserializeOwned;
use serde::{Deserialize, Serialize};

/// So viele Menschen können höchstens mitspielen.
pub const MOST_PEOPLE: usize = 8;
/// Länger wird ein Name nicht, und länger wird eine Nachricht im Gespräch nicht, in Zeichen.
pub const LONGEST_NAME: usize = 20;
pub const LONGEST_CHAT: usize = 200;
/// So viele Themen kann der Gastgeber vor der Partie mitteilen, etwa Aufstellung und Karte.
pub const TOPICS: u8 = 4;
/// Größte Nachricht in Bytes: bevor sich jemand vorgestellt hat, von einem Gast und vom Gastgeber.
pub const STRANGER_LIMIT: usize = 1024;
pub const GUEST_LIMIT: usize = 64 * 1024;
pub const HOST_LIMIT: usize = 64 * 1024 * 1024;

/// Einer der Menschen in der Runde. Der Gastgeber hat immer die 0.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub struct ClientId(pub u32);

impl ClientId {
    pub const HOST: Self = Self(0);
}

/// Wer dabei ist
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Person {
    pub id: ClientId,
    pub name: String,
    /// Steht die Verbindung?
    pub is_here: bool,
    /// Laufzeit einer Nachricht hin und zurück in Millisekunden
    pub delay: u32,
}

/// Damit weist sich aus, wer nach einer Unterbrechung zurückkommt.
pub type Key = [u64; 2];

#[derive(Clone, Debug, Serialize, Deserialize)]
pub enum ToHost {
    Hello {
        fingerprint: u64,
        name: String,
        /// Von einem früheren Mal
        key: Option<Key>,
    },
    /// Antwort auf [`ToGuest::Ping`]. Sie kommt sofort, auch wenn das Spiel gerade lädt.
    Pong(u32),
    /// Der Gastgeber teilt etwas mit, das jeder kennen soll, auch wer später kommt.
    Share {
        topic: u8,
        content: Vec<u8>,
    },
    /// Ein Gast hat einen Wunsch zur Aufstellung.
    Wish(Vec<u8>),
    /// Der Gastgeber schließt jemanden aus.
    Remove(ClientId),
    /// Der Gastgeber beginnt. `seats` nennt, wer für wen spielt.
    Start {
        setup: Setup,
        seats: Vec<(ClientId, PlayerId)>,
    },
    /// Die Partie ist aufgebaut, es kann losgehen.
    Loaded,
    Order(Command),
    /// So viele Ticks sind gerechnet, ab und zu mit Prüfsumme.
    Done {
        tick: u32,
        hash: Option<u64>,
    },
    /// Antwort auf [`ToGuest::StateWanted`]
    State {
        tick: u32,
        content: Vec<u8>,
    },
    Pause(bool),
    /// Spieltempo in Prozent
    Tempo(u16),
    /// Der Gastgeber wartet nicht länger auf jemanden, der Computer übernimmt.
    Replace(ClientId),
    /// Der Gastgeber beendet die Partie, die Runde bleibt zusammen.
    Reopen,
    Chat {
        allies: bool,
        text: String,
    },
    /// Zeigt Verbündeten einen Ort.
    Mark(Vec2),
    Leave,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub enum ToGuest {
    Welcome {
        you: ClientId,
        key: Key,
    },
    Refused(Reason),
    Ping(u32),
    People(Vec<Person>),
    Shared {
        topic: u8,
        content: Vec<u8>,
    },
    Wish {
        from: ClientId,
        content: Vec<u8>,
    },
    Start {
        setup: Setup,
        seats: Vec<(ClientId, PlayerId)>,
    },
    /// Weiter ab diesem Stand, nach einer Unterbrechung oder wenn sich zwei Rechner uneins sind
    Resume {
        content: Vec<u8>,
        seats: Vec<(ClientId, PlayerId)>,
    },
    Turn {
        tick: u32,
        turn: Turn,
    },
    StateWanted,
    Standing(Standing),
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
}

/// Wie es gerade steht: läuft die Partie, und wenn nicht, woran liegt es?
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct Standing {
    /// In Prozent
    pub tempo: u16,
    pub paused_by: Option<ClientId>,
    /// Wer noch lädt
    pub loading: Vec<ClientId>,
    /// Wessen Verbindung weg ist, und nach wie vielen Sekunden der Computer übernimmt
    pub missing: Vec<(ClientId, u16)>,
    /// Wessen Rechner nicht nachkommt
    pub slow: Option<ClientId>,
}

impl Standing {
    pub fn is_running(&self) -> bool {
        self.paused_by.is_none() && self.loading.is_empty() && self.missing.is_empty()
    }
}

/// Warum jemand nicht mitspielen kann oder nicht mehr dabei ist
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum Reason {
    OtherVersion,
    Full,
    Running,
    Removed,
    Closed,
    Lost,
    Unreachable,
    Deviates,
    NoSuchRoom,
    NoRelay,
}

impl fmt::Display for Reason {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(match self {
            Self::OtherVersion => "Der Gastgeber hat eine andere Version des Spiels.",
            Self::Full => "Es ist kein Platz mehr frei.",
            Self::Running => "Die Partie hat schon begonnen.",
            Self::Removed => "Der Gastgeber hat dich aus der Runde genommen.",
            Self::Closed => "Der Gastgeber hat die Runde beendet.",
            Self::Lost => "Die Verbindung zum Gastgeber ist abgebrochen.",
            Self::Unreachable => "Unter dieser Adresse antwortet kein Spiel.",
            Self::Deviates => "Dein Rechner kam mehrmals zu anderen Ergebnissen als die übrigen.",
            Self::NoSuchRoom => "Diesen Raum gibt es nicht oder nicht mehr.",
            Self::NoRelay => "Der Vermittlungsserver im Internet antwortet nicht.",
        })
    }
}

/// Nur wer dieselbe Zahl hat, rechnet auch dasselbe: Quelltext der Simulation, Protokoll und Spieldaten.
pub fn fingerprint(rules: &Rules) -> u64 {
    let sources: u64 = env!("SOURCES").parse().unwrap_or(0);
    sources.rotate_left(17) ^ rules.checksum
}

pub fn encode(message: &impl Serialize) -> Vec<u8> {
    // Es gibt nichts, was sich nicht schreiben ließe.
    postcard::to_allocvec(message).unwrap_or_default()
}

/// `None`, wenn die Bytes keine solche Nachricht ergeben
pub fn decode<T: DeserializeOwned>(bytes: &[u8]) -> Option<T> {
    match postcard::take_from_bytes(bytes) {
        Ok((message, [])) => Some(message),
        _ => None,
    }
}

/// Kürzt und entfernt, was sich nicht anzeigen lässt.
pub fn tidy(text: &str, longest: usize) -> String {
    let is_odd = |c: &char| {
        c.is_control()
            || matches!(c, '\u{200B}'..='\u{200F}' | '\u{202A}'..='\u{202E}' | '\u{2060}'..='\u{206F}' | '\u{FEFF}')
    };
    let text: String = text.chars().filter(|c| !is_odd(c)).take(longest).collect();
    text.trim().into()
}
