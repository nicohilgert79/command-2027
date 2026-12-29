// SPDX-License-Identifier: GPL-3.0-or-later
//! Partien zwischen mehreren Rechnern.
//!
//! Alle rechnen dieselbe Partie, über das Netz wandern nur Befehle. Der Gastgeber bringt sie in eine
//! Reihenfolge und verteilt je Tick einen Zug ([`rts_sim::Turn`]). Er selbst spielt mit wie jeder Gast.
//!
//! - [`protocol`]: was sich Gastgeber und Gäste sagen
//! - [`host`]: die Entscheidungen des Gastgebers, ohne Netz und Uhr
//! - [`server`]: verbindet ihn mit dem Netz, in einem eigenen Thread
//! - [`client`]: die Seite jedes Spielers, auch die des Gastgebers
//! - [`link`]: Nachrichten über TCP
//! - [`beacon`]: Suche nach Partien im eigenen Netz
//! - [`relay`]: Vermittlung über das Internet

pub mod beacon;
pub mod client;
pub mod host;
pub mod link;
pub mod protocol;
pub mod relay;
pub mod server;

#[cfg(test)]
mod tests;

pub use client::{Client, Notice, Target};
pub use host::Host;
pub use protocol::{ClientId, Person, Reason, Standing, fingerprint};
pub use server::{Entrance, Server};
