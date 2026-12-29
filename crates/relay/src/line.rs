// SPDX-License-Identifier: GPL-3.0-or-later
//! Kurze Zeilen über TCP.

use std::io::{self, Read};
use std::net::TcpStream;

/// Länger ist keine Zeile, sonst ist es kein Spiel.
const LONGEST: usize = 64;

/// Liest Zeile für Zeile und nie ein Byte zu viel, denn danach kommt vielleicht etwas anderes.
pub struct Lines {
    stream: TcpStream,
    /// Angefangene Zeile. Sie übersteht einen Zeitablauf.
    line: Vec<u8>,
}

impl Lines {
    pub fn new(stream: TcpStream) -> Self {
        Self {
            stream,
            line: Vec::new(),
        }
    }

    #[expect(clippy::should_implement_trait)]
    pub fn next(&mut self) -> io::Result<String> {
        loop {
            let mut byte = [0];
            self.stream.read_exact(&mut byte)?;
            if byte[0] == b'\n' {
                let line = std::mem::take(&mut self.line);
                return String::from_utf8(line).map_err(io::Error::other);
            }
            self.line.push(byte[0]);
            if self.line.len() > LONGEST {
                return Err(io::Error::other("Zeile zu lang"));
            }
        }
    }
}
