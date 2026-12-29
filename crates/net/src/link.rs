// SPDX-License-Identifier: GPL-3.0-or-later
//! Nachrichten über TCP: erst die Länge als vier Bytes, dann der Inhalt. Jede Verbindung hat einen Thread zum
//! Lesen und einen zum Schreiben, damit das Spiel nie auf das Netz wartet.

use std::io::{self, Read, Write};
use std::net::{Shutdown, TcpStream};
use std::sync::Arc;
use std::sync::mpsc::{Receiver, Sender, channel};
use std::thread;
use std::time::Duration;

/// Wer so lange nichts annimmt, ist nicht mehr da.
const WRITE_TIMEOUT: Duration = Duration::from_secs(15);

/// Schreibende Seite einer Verbindung. Endet sie, wird noch alles verschickt und dann getrennt.
#[derive(Clone, Debug)]
pub struct Outlet(Sender<Arc<Vec<u8>>>);

impl Outlet {
    /// Eine Verbindung innerhalb dieses Programms
    pub fn local() -> (Self, Receiver<Arc<Vec<u8>>>) {
        let (sender, receiver) = channel();
        (Self(sender), receiver)
    }

    /// Ist die Verbindung schon weg, geht die Nachricht verloren. Das meldet dann die lesende Seite.
    pub fn send(&self, content: Arc<Vec<u8>>) {
        let _ = self.0.send(content);
    }
}

/// Startet den schreibenden Thread. Er verschickt, was über den zugehörigen [`Outlet`] kommt.
pub fn write_from(stream: &TcpStream, messages: Receiver<Arc<Vec<u8>>>) -> io::Result<()> {
    let mut stream = stream.try_clone()?;
    stream.set_nodelay(true)?;
    stream.set_write_timeout(Some(WRITE_TIMEOUT))?;
    let work = move || {
        for content in messages {
            if write_frame(&mut stream, &content).is_err() {
                break;
            }
        }
        let _ = stream.shutdown(Shutdown::Both);
    };
    thread::Builder::new()
        .name("Netz schreiben".into())
        .spawn(work)?;
    Ok(())
}

/// Liest, bis die Verbindung endet, am besten in einem eigenen Thread. `take` bekommt jede Nachricht und sagt, wie groß die nächste sein darf, oder
/// `None`, um aufzuhören.
pub fn read_all(
    mut stream: TcpStream,
    mut limit: usize,
    mut take: impl FnMut(Vec<u8>) -> Option<usize>,
) {
    while let Ok(content) = read_frame(&mut stream, limit) {
        match take(content) {
            Some(next) => limit = next,
            None => break,
        }
    }
    let _ = stream.shutdown(Shutdown::Both);
}

fn write_frame(stream: &mut impl Write, content: &[u8]) -> io::Result<()> {
    let length = u32::try_from(content.len()).map_err(io::Error::other)?;
    // In einem Stück, sonst wird aus jeder Nachricht mehr als ein Paket.
    let mut frame = Vec::with_capacity(content.len() + 4);
    frame.extend(length.to_le_bytes());
    frame.extend(content);
    stream.write_all(&frame)
}

fn read_frame(stream: &mut impl Read, limit: usize) -> io::Result<Vec<u8>> {
    let mut length = [0; 4];
    stream.read_exact(&mut length)?;
    let length = u32::from_le_bytes(length) as usize;
    if length > limit {
        return Err(io::Error::other("Nachricht zu groß"));
    }
    // Der Platz wächst mit dem, was wirklich ankommt, nicht mit dem, was jemand ankündigt.
    let mut content = Vec::new();
    stream.take(length as u64).read_to_end(&mut content)?;
    if content.len() < length {
        return Err(io::ErrorKind::UnexpectedEof.into());
    }
    Ok(content)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn frames_survive_and_oversized_ones_do_not() {
        let mut bytes = Vec::new();
        write_frame(&mut bytes, b"Hallo").unwrap();
        write_frame(&mut bytes, b"").unwrap();
        let mut stream = bytes.as_slice();
        assert_eq!(read_frame(&mut stream, 5).unwrap(), b"Hallo");
        assert_eq!(read_frame(&mut stream, 5).unwrap(), b"");
        assert!(read_frame(&mut stream, 5).is_err(), "nichts mehr da");
        assert!(read_frame(&mut bytes.as_slice(), 4).is_err(), "zu groß");
        assert!(read_frame(&mut &bytes[..7], 5).is_err(), "abgeschnitten");
    }
}
