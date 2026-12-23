// SPDX-License-Identifier: GPL-3.0-or-later
//! Startaufstellung einer Partie.

use serde::Deserialize;

use crate::rules::{DataError, Faction, Role, parse};

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Scenario {
    pub name: String,
    /// Name der Kartendatei ohne Endung.
    pub map: String,
    pub seed: u64,
    /// Der erste Eintrag beginnt am Startpunkt 1 der Karte, der zweite an Punkt 2 und so weiter.
    pub players: Vec<Faction>,
    /// Truppe, mit der jeder Spieler beginnt.
    pub army: Vec<Squad>,
}

#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Squad {
    pub role: Role,
    pub count: u32,
}

impl Scenario {
    pub fn from_ron(text: &str) -> Result<Self, DataError> {
        parse("Szenario", text)
    }
}
