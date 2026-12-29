// SPDX-License-Identifier: GPL-3.0-or-later
//! Verbindet den [`Host`] mit dem Netz. Läuft in einem eigenen Thread, damit die Partie der anderen weitergeht,
//! wenn das Bild beim Gastgeber einmal hängt.

use std::collections::BTreeMap;
use std::io;
use std::net::{Ipv4Addr, TcpListener, TcpStream};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{Receiver, RecvTimeoutError, Sender, channel};
use std::sync::{Arc, Mutex, PoisonError};
use std::thread;
use std::time::{Duration, Instant};

use crate::beacon::{Banner, answer_calls};
use crate::client::Client;
use crate::host::{Host, new_key};
use crate::link::{Outlet, read_all, write_from};
use crate::protocol::{
    ClientId, GUEST_LIMIT, Reason, STRANGER_LIMIT, ToGuest, ToHost, decode, encode,
};
use crate::relay::{Room, keep_room};

pub const DEFAULT_PORT: u16 = 27027;
/// Ist der übliche Port belegt, kommt einer der nächsten.
const PORTS_TRIED: u16 = 10;
/// So lange darf jemand brauchen, um sich vorzustellen, und so viele dürfen es gleichzeitig versuchen.
const GREETING_TIME: Duration = Duration::from_secs(10);
const MOST_STRANGERS: usize = 16;

/// Wo Gäste hereinkommen
#[derive(Clone, Debug, Default)]
pub struct Entrance {
    /// Vermittlungsserver für Gäste aus dem Internet, mit Port. Im eigenen Netz ist jede Partie zu finden.
    pub relay: Option<String>,
    /// Ein bestimmter Port, etwa weil nur der freigegeben ist
    pub port: Option<u16>,
}

enum Event {
    Arrived(TcpStream),
    Frame(u64, Vec<u8>),
    Gone(u64),
}

/// Eine laufende Runde. Endet sie, sind alle Gäste getrennt.
pub struct Server {
    stop: Arc<AtomicBool>,
    port: u16,
    banner: Arc<Mutex<Banner>>,
    room: Arc<Mutex<Room>>,
}

impl Server {
    /// Eröffnet eine Runde. Der [`Client`] gehört dem Spieler an diesem Rechner.
    pub fn open(fingerprint: u64, name: &str, entrance: &Entrance) -> io::Result<(Self, Client)> {
        let listener = listen(entrance.port)?;
        listener.set_nonblocking(true)?;
        let port = listener.local_addr()?.port();
        let banner = Arc::new(Mutex::new(Banner {
            id: new_key()[0],
            fingerprint,
            port,
            host: name.into(),
            people: 1,
            ..Banner::default()
        }));
        let server = Self {
            stop: Arc::default(),
            port,
            banner: banner.clone(),
            room: Arc::default(),
        };
        let (events, inbox) = channel();
        let goes_on = || {
            let stop = server.stop.clone();
            move || !stop.load(Ordering::Relaxed)
        };

        let (accept, is_open) = (events.clone(), goes_on());
        thread::spawn(move || {
            while is_open() {
                match listener.accept() {
                    Ok((stream, _)) => drop(accept.send(Event::Arrived(stream))),
                    Err(_) => thread::sleep(Duration::from_millis(50)),
                }
            }
        });
        answer_calls(&banner, goes_on());
        if let Some(relay) = entrance.relay.clone() {
            let (arrive, is_open, room) = (events.clone(), goes_on(), server.room.clone());
            thread::spawn(move || {
                let report = |state| *room.lock().unwrap_or_else(PoisonError::into_inner) = state;
                keep_room(&relay, is_open, report, move |stream| {
                    drop(arrive.send(Event::Arrived(stream)));
                });
            });
        }

        // Der Gastgeber selbst hat die erste Verbindung.
        let (to_host, from_host) = Outlet::local();
        let (to_client, for_client) = Outlet::local();
        let own = events.clone();
        thread::spawn(move || {
            for content in from_host {
                let content = Arc::try_unwrap(content).unwrap_or_else(|c| (*c).clone());
                if own.send(Event::Frame(0, content)).is_err() {
                    return;
                }
            }
            let _ = own.send(Event::Gone(0));
        });
        let host = Host::new(fingerprint, name, new_key());
        let desk = Desk {
            host,
            lines: BTreeMap::from([(
                0,
                Line {
                    outlet: to_client,
                    id: ClientId::HOST,
                    is_known: true,
                },
            )]),
            next_line: 1,
            events,
            banner,
        };
        let stop = server.stop.clone();
        thread::Builder::new()
            .name("Gastgeber".into())
            .spawn(move || {
                desk.run(&inbox, &stop);
                stop.store(true, Ordering::Relaxed);
            })?;
        Ok((server, Client::local(to_host, for_client)))
    }

    pub fn port(&self) -> u16 {
        self.port
    }

    pub fn room(&self) -> Room {
        let room = self.room.lock();
        room.unwrap_or_else(PoisonError::into_inner).clone()
    }

    /// Was andere in ihrer Liste sehen
    pub fn announce(&self, map: &str, places: u8) {
        let mut banner = self.banner.lock().unwrap_or_else(PoisonError::into_inner);
        banner.map = map.chars().take(40).collect();
        banner.places = places;
    }
}

impl Drop for Server {
    fn drop(&mut self) {
        self.stop.store(true, Ordering::Relaxed);
    }
}

fn listen(port: Option<u16>) -> io::Result<TcpListener> {
    let ports = match port {
        Some(port) => port..=port,
        None => DEFAULT_PORT..=DEFAULT_PORT + PORTS_TRIED,
    };
    let mut result = Err(io::ErrorKind::AddrInUse.into());
    for port in ports {
        result = TcpListener::bind((Ipv4Addr::UNSPECIFIED, port));
        if result.is_ok() {
            break;
        }
    }
    result
}

struct Line {
    outlet: Outlet,
    id: ClientId,
    /// Hat er sich vorgestellt?
    is_known: bool,
}

/// Der Schreibtisch des Gastgebers: welche Verbindung zu wem gehört
struct Desk {
    host: Host,
    lines: BTreeMap<u64, Line>,
    next_line: u64,
    events: Sender<Event>,
    banner: Arc<Mutex<Banner>>,
}

impl Desk {
    fn run(mut self, inbox: &Receiver<Event>, stop: &AtomicBool) {
        let start = Instant::now();
        while !self.host.is_closed() {
            self.deliver();
            match inbox.recv_timeout(self.host.rest()) {
                Ok(event) => self.handle(event),
                Err(RecvTimeoutError::Timeout) => {}
                Err(RecvTimeoutError::Disconnected) => break,
            }
            self.host.advance(start.elapsed());
            if stop.load(Ordering::Relaxed) {
                self.host.close();
            }
        }
        self.deliver();
    }

    fn handle(&mut self, event: Event) {
        match event {
            Event::Arrived(stream) => {
                // Klappt es nicht, ist der Gast eben nicht gekommen.
                let _ = self.receive(stream);
            }
            Event::Frame(number, content) => self.read(number, &content),
            Event::Gone(number) => {
                if let Some(line) = self.lines.remove(&number).filter(|l| l.is_known) {
                    self.host.lose(line.id);
                }
            }
        }
    }

    fn receive(&mut self, stream: TcpStream) -> io::Result<()> {
        let strangers = self.lines.values().filter(|l| !l.is_known).count();
        if strangers >= MOST_STRANGERS {
            return Ok(());
        }
        // Unter Windows erbt sie die Eigenschaft des Horchers.
        stream.set_nonblocking(false)?;
        stream.set_read_timeout(Some(GREETING_TIME))?;
        let (outlet, messages) = Outlet::local();
        write_from(&stream, messages)?;
        let number = self.next_line;
        self.next_line += 1;
        let (events, control) = (self.events.clone(), stream.try_clone()?);
        thread::spawn(move || {
            read_all(stream, STRANGER_LIMIT, |content| {
                control.set_read_timeout(None).ok()?;
                let is_heard = events.send(Event::Frame(number, content)).is_ok();
                is_heard.then_some(GUEST_LIMIT)
            });
            let _ = events.send(Event::Gone(number));
        });
        let line = Line {
            outlet,
            id: self.host.next_id(),
            is_known: false,
        };
        self.lines.insert(number, line);
        Ok(())
    }

    fn read(&mut self, number: u64, content: &[u8]) {
        let Some(line) = self.lines.get_mut(&number) else {
            return;
        };
        let message = decode::<ToHost>(content);
        if line.is_known {
            match message {
                Some(message) => self.host.hear(line.id, message),
                None => self.hang_up(number),
            }
            return;
        }
        let Some(message) = message else {
            let refusal = encode(&ToGuest::Refused(Reason::OtherVersion));
            line.outlet.send(Arc::new(refusal));
            self.lines.remove(&number);
            return;
        };
        match self.host.greet(line.id, &message) {
            Some(id) => {
                line.id = id;
                line.is_known = true;
                // Vielleicht steht seine alte Verbindung noch, weil ihr Ende niemand bemerkt hat.
                self.lines.retain(|other, l| *other == number || l.id != id);
            }
            None => {
                self.deliver();
                self.lines.remove(&number);
            }
        }
    }

    fn hang_up(&mut self, number: u64) {
        if let Some(line) = self.lines.remove(&number) {
            self.host.lose(line.id);
        }
    }

    /// Verschickt, was der Gastgeber zu sagen hat.
    fn deliver(&mut self) {
        for message in self.host.take_outbox() {
            let lines = self.lines.iter();
            let mut line = lines.filter(|(_, l)| l.id == message.to).map(|(n, _)| *n);
            let Some(number) = line.next_back() else {
                continue;
            };
            self.lines[&number].outlet.send(message.content);
            if message.is_last {
                self.lines.remove(&number);
            }
        }
        let mut banner = self.banner.lock().unwrap_or_else(PoisonError::into_inner);
        banner.people = self.host.crowd() as u8;
        banner.is_playing = self.host.is_playing();
    }
}
