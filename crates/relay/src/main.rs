// SPDX-License-Identifier: GPL-3.0-or-later
//! Vermittlungsserver für Partien über das Internet. Aufruf: `rts-relay [ADRESSE:PORT]`

use std::net::TcpListener;
use std::process::ExitCode;

fn main() -> ExitCode {
    let address = std::env::args().nth(1);
    let address = address.unwrap_or_else(|| format!("[::]:{}", rts_relay::DEFAULT_PORT));
    match TcpListener::bind(&address) {
        Ok(listener) => {
            println!("Vermittle auf {address}");
            rts_relay::serve(&listener);
            ExitCode::SUCCESS
        }
        Err(error) => {
            eprintln!("{address}: {error}");
            ExitCode::FAILURE
        }
    }
}
