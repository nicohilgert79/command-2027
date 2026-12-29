// SPDX-License-Identifier: GPL-3.0-or-later
//! Vermittelt Partien über das Internet, ohne selbst etwas davon zu verstehen.
//!
//! Zu Hause ist kaum ein Rechner von außen zu erreichen. Darum melden sich Gastgeber und Gäste beide hier. Der
//! Gastgeber bekommt einen Raumcode. Nennt ihn ein Gast, holt der Gastgeber ihn mit einer zweiten Verbindung
//! ab, und von da an reicht der Server nur noch Bytes hin und her.
//!
//! Vorher sprechen beide Seiten in Zeilen:
//!
//! ```text
//! Gastgeber  C2027 1 HOST [CODE]    CODE abc     danach je Gast GUEST abc
//! Gast       C2027 1 JOIN CODE      GO | NO …
//! Gastgeber  C2027 1 TAKE KENNUNG   GO | NO …
//! ```

mod line;
mod rooms;

use std::io::{self, Read, Write};
use std::net::{IpAddr, Shutdown, TcpListener, TcpStream};
use std::sync::Arc;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::thread;
use std::time::{Duration, Instant};

pub use line::Lines;
pub use rooms::{ALPHABET, CODE_LENGTH, Rooms};

/// Damit beginnt jede erste Zeile, samt Version des Verfahrens.
pub const GREETING: &str = "C2027 1";
pub const DEFAULT_PORT: u16 = 27027;
/// So oft meldet sich der Gastgeber, und nach so langer Stille gilt er als verschwunden.
pub const BEAT_PAUSE: Duration = Duration::from_secs(20);
const SILENCE: Duration = Duration::from_secs(70);
/// So lange darf die erste Zeile auf sich warten lassen.
const GREETING_TIME: Duration = Duration::from_secs(10);
/// So lange wartet ein Gast darauf, dass ihn der Gastgeber abholt.
const PICKUP_TIME: Duration = Duration::from_secs(15);
/// Zwischen Gastgeber und Gast ist alle zwei Sekunden etwas zu hören.
const IDLE: Duration = Duration::from_secs(60);
/// Mehr Verbindungen auf einmal nimmt der Server nicht an, insgesamt und von einer Adresse.
const MOST_LINES: usize = 600;
const MOST_PER_ADDRESS: usize = 40;
/// Die Threads tun wenig, der übliche Platz von acht Megabyte wäre verschwendet.
const STACK: usize = 128 * 1024;

/// Nimmt Verbindungen an, bis der Rechner ausgeht.
pub fn serve(listener: &TcpListener) {
    let rooms = Arc::new(Rooms::default());
    let lines = Arc::new(AtomicUsize::new(0));
    for stream in listener.incoming() {
        let Ok(stream) = stream else {
            // Etwa zu viele offene Dateien. Das legt sich vielleicht.
            thread::sleep(Duration::from_millis(100));
            continue;
        };
        let Ok(address) = stream.peer_addr().map(|a| household(a.ip())) else {
            continue;
        };
        if lines.fetch_add(1, Ordering::Relaxed) >= MOST_LINES {
            lines.fetch_sub(1, Ordering::Relaxed);
            continue;
        }
        let (rooms, lines) = (rooms.clone(), lines.clone());
        let work = {
            let lines = lines.clone();
            move || {
                let _ = attend(stream, address, &rooms);
                lines.fetch_sub(1, Ordering::Relaxed);
            }
        };
        if thread::Builder::new()
            .stack_size(STACK)
            .spawn(work)
            .is_err()
        {
            lines.fetch_sub(1, Ordering::Relaxed);
        }
    }
}

/// Wie viel eine Richtung einer Verbindung übertragen darf. Eine Partie braucht einige Kilobyte je Sekunde und ab
/// und zu einen Spielstand am Stück. Wer viel mehr schickt, spielt nicht, und den bremst es.
struct Budget {
    left: f64,
    since: Instant,
}

impl Budget {
    const MOST: f64 = 8.0 * 1024.0 * 1024.0;
    const PER_SECOND: f64 = 64.0 * 1024.0;

    fn new(now: Instant) -> Self {
        Self {
            left: Self::MOST,
            since: now,
        }
    }

    /// Bucht so viele Bytes ab und sagt, wie lange die nächsten warten müssen.
    fn spend(&mut self, bytes: usize, now: Instant) -> Duration {
        let gained = (now - self.since).as_secs_f64() * Self::PER_SECOND;
        self.left = (self.left + gained).min(Self::MOST) - bytes as f64;
        self.since = now;
        Duration::from_secs_f64((-self.left / Self::PER_SECOND).max(0.0))
    }
}

/// Unter IPv6 hat jeder Anschluss sehr viele Adressen. Gezählt werden sie wie eine.
fn household(address: IpAddr) -> IpAddr {
    match address.to_canonical() {
        IpAddr::V6(address) => {
            let network = address.to_bits() >> 64 << 64;
            IpAddr::V6(network.into())
        }
        address => address,
    }
}

fn attend(stream: TcpStream, address: IpAddr, rooms: &Rooms) -> io::Result<()> {
    stream.set_nodelay(true)?;
    stream.set_read_timeout(Some(GREETING_TIME))?;
    stream.set_write_timeout(Some(GREETING_TIME))?;
    if !rooms.admit(address, MOST_PER_ADDRESS) {
        return refuse(&stream, "BUSY");
    }
    let result = answer(stream, address, rooms);
    rooms.dismiss(address);
    result
}

fn answer(stream: TcpStream, address: IpAddr, rooms: &Rooms) -> io::Result<()> {
    let mut lines = Lines::new(stream.try_clone()?);
    let line = lines.next()?;
    let Some(request) = line.strip_prefix(GREETING) else {
        return refuse(&stream, "VERSION");
    };
    let mut words = request.split_whitespace();
    match (words.next(), words.next()) {
        (Some("HOST"), wanted) => host(stream, lines, wanted, rooms),
        (Some("JOIN"), Some(code)) => join(stream, code, address, rooms),
        (Some("TAKE"), Some(token)) => take(stream, token, rooms),
        _ => refuse(&stream, "VERSION"),
    }
}

fn refuse(mut stream: &TcpStream, reason: &str) -> io::Result<()> {
    stream.write_all(format!("NO {reason}\n").as_bytes())
}

/// Hält den Raum offen, solange sich der Gastgeber meldet.
fn host(
    stream: TcpStream,
    mut lines: Lines,
    wanted: Option<&str>,
    rooms: &Rooms,
) -> io::Result<()> {
    let Some(code) = rooms.open(wanted, stream.try_clone()?) else {
        return refuse(&stream, "FULL");
    };
    let mut listen = || {
        rooms.write(&code, &format!("CODE {code}\n"))?;
        stream.set_read_timeout(Some(SILENCE))?;
        loop {
            lines.next()?;
            rooms.write(&code, "BEAT\n")?;
            // Ein Spiel meldet sich alle zwanzig Sekunden. Öfter zu antworten wäre nur Last.
            thread::sleep(Duration::from_secs(1));
        }
    };
    let result = listen();
    rooms.close(&code);
    let _ = stream.shutdown(Shutdown::Both);
    result
}

/// Meldet dem Gastgeber einen Gast. Holt er ihn nicht ab, war es das.
fn join(stream: TcpStream, code: &str, address: IpAddr, rooms: &Rooms) -> io::Result<()> {
    if !rooms.may_guess(address) {
        return refuse(&stream, "BUSY");
    }
    let Some(token) = rooms.wait(code, stream.try_clone()?) else {
        rooms.note_miss(address);
        return refuse(&stream, "ROOM");
    };
    thread::sleep(PICKUP_TIME);
    match rooms.pick_up(&token) {
        Some(stream) => refuse(&stream, "ROOM"),
        None => Ok(()),
    }
}

/// Der Gastgeber holt einen Gast ab. Von jetzt an gehen alle Bytes durch.
fn take(mut host: TcpStream, token: &str, rooms: &Rooms) -> io::Result<()> {
    let Some(mut guest) = rooms.pick_up(token) else {
        return refuse(&host, "ROOM");
    };
    for stream in [&mut host, &mut guest] {
        stream.write_all(b"GO\n")?;
        stream.set_read_timeout(Some(IDLE))?;
        stream.set_write_timeout(Some(IDLE))?;
    }
    let (back_from, back_to) = (guest.try_clone()?, host.try_clone()?);
    let back = move || pass_on(back_from, back_to);
    let back = thread::Builder::new().stack_size(STACK).spawn(back)?;
    pass_on(host, guest);
    let _ = back.join();
    Ok(())
}

/// Reicht weiter, bis eine Seite aufhört, und trennt dann beide.
fn pass_on(mut from: TcpStream, mut to: TcpStream) {
    let mut buffer = [0; 16 * 1024];
    let mut budget = Budget::new(Instant::now());
    while let Ok(count @ 1..) = from.read(&mut buffer) {
        if to.write_all(&buffer[..count]).is_err() {
            break;
        }
        thread::sleep(budget.spend(count, Instant::now()));
    }
    let _ = from.shutdown(Shutdown::Both);
    let _ = to.shutdown(Shutdown::Both);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_match_flows_and_a_flood_is_slowed() {
        let start = Instant::now();
        let after = |ms: u64| start + Duration::from_millis(ms);
        let mut budget = Budget::new(start);
        for i in 0..100_000 {
            assert_eq!(budget.spend(1000, after(i * 33)), Duration::ZERO);
        }
        // Ein großer Spielstand geht sofort durch.
        let end = 100_000 * 33;
        assert_eq!(budget.spend(6 << 20, after(end)), Duration::ZERO);
        // Ein Dauerstrom läuft bald nur noch so schnell, wie das Guthaben wächst.
        let mut budget = Budget::new(start);
        let mut time = Duration::ZERO;
        for _ in 0..2048 {
            time += budget.spend(16 * 1024, start + time);
        }
        let expected = ((32 << 20) as f64 - Budget::MOST) / Budget::PER_SECOND;
        assert!((time.as_secs_f64() - expected).abs() < 1.0, "{time:?}");
    }
}
