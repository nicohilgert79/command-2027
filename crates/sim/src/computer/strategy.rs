// SPDX-License-Identifier: GPL-3.0-or-later
//! Haltung und Schwerpunkt des Computergegners.

use serde::{Deserialize, Serialize};

use super::ARMY;
use crate::rng::Rng;
use crate::rules::Role;
use crate::world::PlayerId;

/// Wie er die Partie angeht
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum Stance {
    /// Früh und oft angreifen, kaum Stellungen
    Offensive,
    Balanced,
    /// Stellungen ausbauen und erst mit großer Übermacht kommen
    Defensive,
    /// Ein schneller Trupp jagt Transporter, Fördertürme und Nachschubzentren.
    Raiding,
}

impl Stance {
    pub const ALL: [Self; 4] = [
        Self::Offensive,
        Self::Balanced,
        Self::Defensive,
        Self::Raiding,
    ];

    pub fn name(self) -> &'static str {
        match self {
            Self::Offensive => "Offensiv",
            Self::Balanced => "Ausgewogen",
            Self::Defensive => "Defensiv",
            Self::Raiding => "Störangriffe",
        }
    }
}

/// Worauf er setzt. Danach richten sich die Reihenfolge der Gebäude und die Zusammensetzung der Truppe.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum Focus {
    Armour,
    Infantry,
    Air,
    Artillery,
    Drones,
}

/// Gebäude, die neue Kampfeinheiten bringen.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Expansion {
    Factory,
    Barracks,
    Airfield,
}

impl Focus {
    pub const ALL: [Self; 5] = [
        Self::Armour,
        Self::Infantry,
        Self::Air,
        Self::Artillery,
        Self::Drones,
    ];

    pub fn name(self) -> &'static str {
        match self {
            Self::Armour => "Panzer",
            Self::Infantry => "Infanterie",
            Self::Air => "Luft",
            Self::Artillery => "Artillerie",
            Self::Drones => "Drohnen",
        }
    }

    /// Schwerpunkt für einen Startwert, für jeden Spieler ein anderer.
    pub fn pick(seed: u64, player: PlayerId) -> Self {
        let count = Self::ALL.len() as u64;
        Self::ALL[((seed % count + u64::from(player.0)) % count) as usize]
    }

    /// Ausbau nach dem ersten Fahrzeugwerk, der Reihe nach.
    pub(super) fn expansions(self) -> [Expansion; 4] {
        use Expansion::{Airfield, Barracks, Factory};
        match self {
            Self::Armour | Self::Artillery => [Factory, Barracks, Airfield, Factory],
            Self::Infantry | Self::Drones => [Barracks, Factory, Airfield, Factory],
            Self::Air => [Airfield, Barracks, Factory, Factory],
        }
    }

    /// Anteil jeder Rolle an der Truppe. Flugabwehr kommt nur dazu, wenn der Gegner fliegt,
    /// Kampfdrohnen erst, wenn es sie gibt.
    pub(super) fn mix(self) -> [(Role, usize); 9] {
        let shares = match self {
            Self::Armour => [6, 3, 2, 2, 1, 2, 1, 3, 1],
            Self::Infantry => [5, 3, 3, 4, 2, 2, 1, 3, 1],
            Self::Air => [5, 3, 1, 1, 1, 1, 3, 3, 2],
            Self::Artillery => [6, 3, 2, 2, 1, 3, 1, 3, 1],
            Self::Drones => [5, 3, 2, 2, 2, 2, 1, 3, 3],
        };
        let mut shares = shares.into_iter();
        ARMY.map(|role| (role, shares.next().unwrap_or(0)))
    }

    /// Platz des bevorzugten Entwicklungswegs unter denen einer Nation.
    pub(super) fn preferred_path(self) -> usize {
        match self {
            Self::Armour => 0,
            Self::Air | Self::Drones => 1,
            Self::Infantry | Self::Artillery => 2,
        }
    }
}

/// Haltung und Schwerpunkt zusammen
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Strategy {
    pub stance: Stance,
    pub focus: Focus,
}

impl Strategy {
    /// Lost aus, was nicht vorgegeben ist.
    pub fn draw(stance: Option<Stance>, focus: Option<Focus>, seed: u64, player: PlayerId) -> Self {
        let mut rng = Rng::new(seed ^ (u64::from(player.0) + 1) << 32);
        let random = Stance::ALL[rng.below(Stance::ALL.len() as u32) as usize];
        Self {
            stance: stance.unwrap_or(random),
            focus: focus.unwrap_or_else(|| Focus::pick(seed, player)),
        }
    }
}
