// SPDX-License-Identifier: GPL-3.0-or-later
//! Partien über den Vermittlungsserver: Der Gastgeber hält einen Raum offen und holt seine Gäste dort ab, der
//! Gast nennt den Code. Wie das geht, steht in [`rts_relay`].

use std::io::{self, Write};
use std::net::TcpStream;
use std::thread;
use std::time::Duration;

use rts_relay::{BEAT_PAUSE, GREETING, Lines};

use crate::client::dial;
use crate::protocol::Reason;

/// So lange darf der Server für eine Antwort brauchen. Ein Gast wartet auch darauf, dass er abgeholt wird.
const ANSWER_TIME: Duration = Duration::from_secs(20);
const RETRY_PAUSE: Duration = Duration::from_secs(5);

/// Was aus dem Raum im Internet geworden ist
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub enum Room {
    /// Die Partie ist nur im eigenen Netz zu finden.
    #[default]
    None,
    Asking,
    Open(String),
    /// Der Server antwortet nicht. Es wird weiter versucht.
    Unreachable,
}

/// Bittet um Einlass. Danach spricht am anderen Ende der Gastgeber.
pub fn join(stream: TcpStream, code: &str) -> Result<TcpStream, Reason> {
    let code: String = code.chars().filter(char::is_ascii_alphanumeric).collect();
    ask(stream, &format!("JOIN {code}")).map_err(|_| Reason::NoSuchRoom)
}

/// Stellt eine Bitte und wartet auf die Zusage.
fn ask(mut stream: TcpStream, request: &str) -> io::Result<TcpStream> {
    stream.set_nodelay(true)?;
    stream.set_read_timeout(Some(ANSWER_TIME))?;
    stream.write_all(format!("{GREETING} {request}\n").as_bytes())?;
    match Lines::new(stream.try_clone()?).next()?.as_str() {
        "GO" => {
            stream.set_read_timeout(None)?;
            Ok(stream)
        }
        other => Err(io::Error::other(other.to_owned())),
    }
}

/// Hält einen Raum offen, bis `goes_on` nein sagt. `report` erfährt, wie es um ihn steht, und `arrive` bekommt
/// jeden Gast.
pub fn keep_room(
    relay: &str,
    goes_on: impl Fn() -> bool,
    report: impl Fn(Room),
    arrive: impl Fn(TcpStream) + Clone + Send + 'static,
) {
    let mut code = String::new();
    while goes_on() {
        if code.is_empty() {
            report(Room::Asking);
        }
        let _ = host(relay, &mut code, &goes_on, &report, &arrive);
        if goes_on() {
            report(Room::Unreachable);
            thread::sleep(RETRY_PAUSE);
        }
    }
}

fn host(
    relay: &str,
    code: &mut String,
    goes_on: &impl Fn() -> bool,
    report: &impl Fn(Room),
    arrive: &(impl Fn(TcpStream) + Clone + Send + 'static),
) -> io::Result<()> {
    let mut stream = dial(relay).ok_or(io::ErrorKind::NotConnected)?;
    // Kurz, damit der Raum bald verschwindet, wenn die Runde endet.
    stream.set_read_timeout(Some(Duration::from_millis(500)))?;
    stream.write_all(format!("{GREETING} HOST {code}\n").as_bytes())?;
    let mut lines = Lines::new(stream.try_clone()?);
    let mut quiet = Duration::ZERO;
    let mut unanswered = 0;
    while goes_on() {
        let line = match lines.next() {
            Ok(line) => line,
            // Unter Windows heißt ein Zeitablauf anders als unter Linux.
            Err(error)
                if matches!(
                    error.kind(),
                    io::ErrorKind::WouldBlock | io::ErrorKind::TimedOut
                ) =>
            {
                quiet += Duration::from_millis(500);
                if quiet >= BEAT_PAUSE {
                    if unanswered == 2 {
                        return Err(error);
                    }
                    unanswered += 1;
                    quiet = Duration::ZERO;
                    stream.write_all(b"BEAT\n")?;
                }
                continue;
            }
            Err(error) => return Err(error),
        };
        unanswered = 0;
        match line.split_once(' ') {
            Some(("CODE", given)) => {
                *code = given.into();
                report(Room::Open(code.clone()));
            }
            Some(("GUEST", token)) => {
                let (relay, request) = (relay.to_owned(), format!("TAKE {token}"));
                let arrive = arrive.clone();
                thread::spawn(move || {
                    if let Some(stream) = dial(&relay)
                        && let Ok(stream) = ask(stream, &request)
                    {
                        arrive(stream);
                    }
                });
            }
            Some(("NO", reason)) => return Err(io::Error::other(reason.to_owned())),
            _ => {}
        }
    }
    Ok(())
}
