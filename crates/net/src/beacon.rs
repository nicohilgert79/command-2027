// SPDX-License-Identifier: GPL-3.0-or-later
//! Suche nach Partien im eigenen Netz: Wer mitspielen will, ruft alle Rechner, und jeder Gastgeber antwortet.

use std::io;
use std::net::{IpAddr, Ipv4Addr, SocketAddr, UdpSocket};
use std::sync::{Arc, Mutex, PoisonError};
use std::thread;
use std::time::{Duration, Instant};

use serde::{Deserialize, Serialize};

use crate::protocol::{decode, encode};

/// Auf dem ersten freien dieser Ports hört ein Gastgeber. So stören sich auch zwei am selben Rechner nicht.
pub const PORTS: std::ops::Range<u16> = 27028..27032;
const CALL: &[u8] = b"C2027? 1";
const ANSWER: &[u8] = b"C2027! 1";
const CALL_PAUSE: Duration = Duration::from_millis(1500);
/// Wer so lange nicht antwortet, verschwindet von der Liste.
const FORGET_TIME: Duration = Duration::from_secs(5);
/// Mehr passt nicht auf die Seite, und so füllt niemand den Speicher.
const MOST_FOUND: usize = 32;

/// Was ein Gastgeber über seine Partie verrät
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct Banner {
    /// Unterscheidet Partien, auch wenn sie unter mehreren Adressen antworten
    pub id: u64,
    pub fingerprint: u64,
    pub port: u16,
    pub host: String,
    pub map: String,
    pub people: u8,
    pub places: u8,
    pub is_playing: bool,
}

/// Antwortet auf Rufe, bis `goes_on` nein sagt.
pub fn answer_calls(banner: &Arc<Mutex<Banner>>, goes_on: impl Fn() -> bool + Send + 'static) {
    let sockets = PORTS.map(|port| UdpSocket::bind((Ipv4Addr::UNSPECIFIED, port)));
    let Some(socket) = sockets.filter_map(Result::ok).next() else {
        return;
    };
    let pause = Some(Duration::from_millis(500));
    if socket.set_read_timeout(pause).is_err() {
        return;
    }
    let banner = banner.clone();
    thread::spawn(move || {
        let mut buffer = [0; 64];
        while goes_on() {
            // Unter Windows kommt hier auch ein Fehler an, wenn ein Rufer schon weg ist.
            let Ok((length, from)) = socket.recv_from(&mut buffer) else {
                continue;
            };
            if &buffer[..length] == CALL && is_nearby(from.ip()) {
                let banner = banner.lock().unwrap_or_else(PoisonError::into_inner);
                let answer = [ANSWER, &encode(&*banner)].concat();
                drop(banner);
                let _ = socket.send_to(&answer, from);
            }
        }
    });
}

/// Rufe von außerhalb des eigenen Netzes bleiben unbeantwortet.
fn is_nearby(address: IpAddr) -> bool {
    match address {
        IpAddr::V4(a) => a.is_private() || a.is_loopback() || a.is_link_local(),
        IpAddr::V6(a) => a.is_loopback(),
    }
}

/// Eine gefundene Partie
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Found {
    pub address: SocketAddr,
    pub banner: Banner,
}

/// Sucht, solange er lebt.
pub struct Finder {
    socket: UdpSocket,
    targets: Vec<Ipv4Addr>,
    called: Option<Instant>,
    found: Vec<(Found, Instant)>,
}

impl Finder {
    /// `own` sind die Adressen dieses Rechners.
    pub fn new(own: &[Ipv4Addr]) -> io::Result<Self> {
        let socket = UdpSocket::bind((Ipv4Addr::UNSPECIFIED, 0))?;
        socket.set_nonblocking(true)?;
        socket.set_broadcast(true)?;
        // An alle geht nur über einen Anschluss hinaus. Darum bekommt jedes eigene Netz seinen eigenen Ruf.
        let nets = own.iter().filter(|a| a.is_private() || a.is_link_local());
        let nets = nets.map(|a| {
            let [a, b, c, _] = a.octets();
            Ipv4Addr::new(a, b, c, 255)
        });
        let mut targets = vec![Ipv4Addr::BROADCAST, Ipv4Addr::LOCALHOST];
        targets.extend(nets);
        targets.sort();
        targets.dedup();
        Ok(Self {
            socket,
            targets,
            called: None,
            found: Vec::new(),
        })
    }

    /// Ruft ab und zu, sammelt die Antworten und liefert, was es gerade gibt.
    pub fn poll(&mut self) -> Vec<Found> {
        if self.called.is_none_or(|at| at.elapsed() >= CALL_PAUSE) {
            self.called = Some(Instant::now());
            for target in &self.targets {
                for port in PORTS {
                    let _ = self.socket.send_to(CALL, (*target, port));
                }
            }
        }
        let mut buffer = [0; 1024];
        // Nicht endlos, falls jemand schneller schickt, als hier gelesen wird.
        for _ in 0..200 {
            let (length, from) = match self.socket.recv_from(&mut buffer) {
                Ok(answer) => answer,
                Err(error) if error.kind() == io::ErrorKind::WouldBlock => break,
                Err(_) => continue,
            };
            let content = buffer[..length].strip_prefix(ANSWER);
            if let Some(banner) = content.and_then(decode::<Banner>) {
                self.note(from.ip(), banner);
            }
        }
        self.found.retain(|(_, at)| at.elapsed() < FORGET_TIME);
        self.found.iter().map(|(found, _)| found.clone()).collect()
    }

    fn note(&mut self, from: IpAddr, banner: Banner) {
        let address = SocketAddr::new(from, banner.port);
        let known = self
            .found
            .iter_mut()
            .find(|(f, _)| f.banner.id == banner.id);
        if let Some((found, at)) = known {
            // Die Adresse im Netz ist nützlicher als die, die nur hier gilt.
            if found.address.ip().is_loopback() {
                found.address = address;
            }
            found.banner = banner;
            *at = Instant::now();
        } else if self.found.len() < MOST_FOUND {
            self.found.push((Found { address, banner }, Instant::now()));
        }
    }
}
