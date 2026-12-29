// SPDX-License-Identifier: GPL-3.0-or-later
//! Offene Räume und Gäste, die auf ihren Gastgeber warten.

use std::collections::HashMap;
use std::hash::{BuildHasher, RandomState};
use std::io::{self, Write};
use std::net::{IpAddr, TcpStream};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};
use std::time::{Duration, Instant};

/// Ohne Zeichen, die man am Telefon verwechselt: kein I, L, O, 0 und 1.
pub const ALPHABET: &[u8] = b"23456789ABCDEFGHJKMNPQRSTUVWXYZ";
/// Bei 31 hoch 6 Möglichkeiten trifft niemand durch Raten einen offenen Raum.
pub const CODE_LENGTH: usize = 6;
const MOST_ROOMS: usize = 100;
/// So oft darf sich eine Adresse in zehn Minuten im Code irren.
const MOST_MISSES: u32 = 20;
const MISS_TIME: Duration = Duration::from_secs(600);

#[derive(Default)]
pub struct Rooms(Mutex<State>);

#[derive(Default)]
struct State {
    /// Verbindung zum Gastgeber je Code. Mehrere Threads schreiben ihm, darum geht es nur der Reihe nach.
    rooms: HashMap<String, Arc<Mutex<TcpStream>>>,
    waiting: HashMap<String, TcpStream>,
    /// Offene Verbindungen je Adresse
    lines: HashMap<IpAddr, usize>,
    /// Falsche Codes je Adresse und seit wann
    misses: HashMap<IpAddr, (Instant, u32)>,
}

impl Rooms {
    fn state(&self) -> MutexGuard<'_, State> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }

    pub(crate) fn admit(&self, address: IpAddr, most: usize) -> bool {
        let mut state = self.state();
        let count = state.lines.entry(address).or_default();
        *count += 1;
        let is_welcome = *count <= most;
        drop(state);
        if !is_welcome {
            self.dismiss(address);
        }
        is_welcome
    }

    pub(crate) fn dismiss(&self, address: IpAddr) {
        let mut state = self.state();
        if let Some(count) = state.lines.get_mut(&address) {
            *count -= 1;
            if *count == 0 {
                state.lines.remove(&address);
            }
        }
    }

    /// Eröffnet einen Raum. Nach einer Unterbrechung will der Gastgeber seinen alten Code wieder.
    pub(crate) fn open(&self, wanted: Option<&str>, host: TcpStream) -> Option<String> {
        let mut state = self.state();
        if state.rooms.len() >= MOST_ROOMS {
            return None;
        }
        let is_code =
            |code: &&str| code.len() == CODE_LENGTH && code.bytes().all(|b| ALPHABET.contains(&b));
        let wanted = wanted.filter(is_code).map(String::from);
        let codes = wanted.into_iter().chain(std::iter::repeat_with(new_code));
        let code = codes.into_iter().find(|c| !state.rooms.contains_key(c))?;
        let host = Arc::new(Mutex::new(host));
        state.rooms.insert(code.clone(), host);
        Some(code)
    }

    pub(crate) fn close(&self, code: &str) {
        self.state().rooms.remove(code);
    }

    /// Schickt dem Gastgeber eine Zeile. Nimmt er sie nicht an, hält das nur seinen eigenen Raum auf.
    pub(crate) fn write(&self, code: &str, line: &str) -> io::Result<()> {
        let host = self.state().rooms.get(code).cloned();
        let host = host.ok_or(io::ErrorKind::NotConnected)?;
        let mut host = host.lock().unwrap_or_else(PoisonError::into_inner);
        host.write_all(line.as_bytes())
    }

    /// Stellt einen Gast vor die Tür und klingelt. Liefert die Kennung, mit der er abzuholen ist, oder `None`,
    /// wenn es den Raum nicht gibt.
    pub(crate) fn wait(&self, code: &str, guest: TcpStream) -> Option<String> {
        let code = code.to_ascii_uppercase();
        let token = format!("{:016x}{:016x}", chance(), chance());
        if !self.state().rooms.contains_key(&code) {
            return None;
        }
        self.state().waiting.insert(token.clone(), guest);
        if self.write(&code, &format!("GUEST {token}\n")).is_err() {
            self.state().waiting.remove(&token);
            return None;
        }
        Some(token)
    }

    pub(crate) fn pick_up(&self, token: &str) -> Option<TcpStream> {
        self.state().waiting.remove(token)
    }

    pub(crate) fn may_guess(&self, address: IpAddr) -> bool {
        let mut state = self.state();
        state
            .misses
            .retain(|_, (since, _)| since.elapsed() < MISS_TIME);
        let misses = state.misses.get(&address);
        misses.is_none_or(|(_, count)| *count < MOST_MISSES)
    }

    pub(crate) fn note_miss(&self, address: IpAddr) {
        let mut state = self.state();
        let entry = state.misses.entry(address);
        entry.or_insert((Instant::now(), 0)).1 += 1;
    }
}

/// Zufall vom Betriebssystem
fn chance() -> u64 {
    RandomState::new().hash_one(0_u8)
}

fn new_code() -> String {
    let mut chance = chance();
    let letters = (0..CODE_LENGTH).map(|_| {
        let letter = ALPHABET[(chance % ALPHABET.len() as u64) as usize];
        chance /= ALPHABET.len() as u64;
        char::from(letter)
    });
    letters.collect()
}
