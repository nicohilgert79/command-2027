// SPDX-License-Identifier: GPL-3.0-or-later
//! Startaufstellung einer Partie.

use serde::{Deserialize, Serialize};

use crate::map::Map;
use crate::num::Vec2;
use crate::rules::{DataError, Faction, Role, parse};
use crate::world::{MOST_PLAYERS, Terms};

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Scenario {
    pub name: String,
    pub seed: u64,
    pub players: Vec<Faction>,
    /// Team je Spieler. 0 oder keine Angabe heißt, dass er für sich kämpft.
    #[serde(default)]
    pub teams: Vec<u8>,
    /// Startpunkt je Spieler, gezählt ab 0. Ohne Angabe beginnt der erste an Punkt 1, der zweite an Punkt 2
    /// und so weiter.
    #[serde(default)]
    pub starts: Vec<usize>,
    /// Nachschub, mit dem jeder Spieler beginnt.
    pub supplies: u32,
    /// Punkte für Erweiterungen, mit denen jeder Spieler beginnt.
    #[serde(default)]
    pub points: u32,
    /// Kisten in jedem Lager der Karte.
    pub depot_boxes: u32,
    /// Kennung des Gebäudes, das am Startpunkt steht.
    pub base: String,
    /// Truppe, mit der jeder Spieler beginnt.
    pub army: Vec<Squad>,
    /// Was vom üblichen Gefecht abweicht
    #[serde(default)]
    pub terms: Terms,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Squad {
    pub role: Role,
    pub count: u32,
}

impl Scenario {
    pub fn from_ron(text: &str) -> Result<Self, DataError> {
        parse("Szenario", text)
    }

    /// Startplatz jedes Spielers auf dieser Karte
    pub(crate) fn starts_on(&self, map: &Map) -> Result<Vec<Vec2>, String> {
        let count = self.players.len();
        let places = map.starts();
        if count > places.len() || count > MOST_PLAYERS {
            return Err(format!(
                "{count} Spieler, aber nur {} Startpunkte",
                places.len().min(MOST_PLAYERS)
            ));
        }
        let chosen = |player: usize| self.starts.get(player).copied().unwrap_or(player);
        let mut starts = Vec::new();
        for player in 0..count {
            let start = places.get(chosen(player));
            let start = start.ok_or_else(|| format!("Startpunkt {} fehlt", chosen(player) + 1))?;
            if starts.contains(start) {
                return Err(format!(
                    "Startpunkt {} ist doppelt vergeben",
                    chosen(player) + 1
                ));
            }
            starts.push(*start);
        }
        Ok(starts)
    }
}
