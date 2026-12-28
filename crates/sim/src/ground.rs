// SPDX-License-Identifier: GPL-3.0-or-later
//! Gelände als Vor- und Nachteil: Tempo, Sicht, Reichweite, Deckung und Tarnung.

use std::collections::BTreeMap;

use serde::Deserialize;

use crate::map::{Costs, Map, Terrain};
use crate::num::Vec2;
use crate::rules::{Armor, DataError, Mobility, UnitType, parse};

/// Woher ein Treffer kommt.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Threat {
    /// Von Fluggeräten und Schlägen aus der Ferne
    Air,
    /// Von Artillerie
    Blast,
    /// Von allem, was am Boden steht und sein Ziel sieht
    Direct,
}

/// So viel Prozent weniger Schaden, je nach Herkunft. Negative Werte bedeuten mehr.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Deserialize)]
#[serde(default, deny_unknown_fields)]
pub struct Shelter {
    pub air: i32,
    pub blast: i32,
    pub direct: i32,
}

impl Shelter {
    pub fn against(self, threat: Threat) -> i32 {
        match threat {
            Threat::Air => self.air,
            Threat::Blast => self.blast,
            Threat::Direct => self.direct,
        }
    }
}

/// Was ein Gelände für einen bestimmten Einheitentyp bedeutet.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Footing {
    /// Mögliches Tempo in Prozent.
    pub pace: i32,
    /// Zuschlag auf die Sichtweite in Prozent.
    pub sight: i32,
    /// Zuschlag auf die Reichweite in Prozent.
    pub range: i32,
    pub shelter: Shelter,
    /// Wer hier steht und nicht schießt, ist nur aus der Nähe zu sehen.
    pub conceals: bool,
}

impl Footing {
    /// Offener Boden, und für Fluggeräte jeder.
    pub const PLAIN: Self = Self {
        pace: 100,
        sight: 0,
        range: 0,
        shelter: Shelter {
            air: 0,
            blast: 0,
            direct: 0,
        },
        conceals: false,
    };

    /// Beides zugleich, zum Beispiel ein Graben auf einer Anhöhe: der bessere Schutz und das langsamere
    /// Tempo.
    fn joined(self, other: &Self) -> Self {
        let (a, b) = (self.shelter, other.shelter);
        Self {
            pace: self.pace.min(other.pace),
            sight: self.sight.max(other.sight),
            range: self.range.max(other.range),
            shelter: Shelter {
                air: a.air.max(b.air),
                blast: a.blast.max(b.blast),
                direct: a.direct.max(b.direct),
            },
            conceals: self.conceals || other.conceals,
        }
    }

    /// Benannte Abweichungen vom offenen Boden in Prozent, für die Anzeige.
    pub fn entries(self) -> impl Iterator<Item = (&'static str, i32)> {
        [
            ("Tempo", self.pace - 100),
            ("Sicht", self.sight),
            ("Reichweite", self.range),
            ("Schutz vor Luftangriffen", self.shelter.air),
            ("Schutz vor direktem Feuer", self.shelter.direct),
            ("Schutz vor Artillerie", self.shelter.blast),
        ]
        .into_iter()
        .filter(|(_, value)| *value != 0)
    }
}

/// Gelände mit Besonderheiten, wie es die Anzeige beschreibt.
#[derive(Clone, Debug)]
pub struct Ground {
    pub terrain: Terrain,
    pub name: String,
    pub text: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct GroundFile {
    terrain: Terrain,
    name: String,
    text: String,
    #[serde(default)]
    pace: BTreeMap<Mobility, i32>,
    #[serde(default)]
    sight: i32,
    #[serde(default)]
    range: i32,
    #[serde(default)]
    shelter: Vec<(Vec<Armor>, Shelter)>,
    /// Wen es verbirgt
    #[serde(default)]
    conceals: Vec<Armor>,
}

/// Liest die Geländearten und trägt bei jeder Einheit ein, was sie für sie bedeuten.
pub(crate) fn load(text: &str, units: &mut [UnitType]) -> Result<Vec<Ground>, DataError> {
    let files: Vec<GroundFile> = parse("terrain.ron", text)?;
    let mut grounds: Vec<Ground> = Vec::new();
    for file in files {
        file.check()?;
        if grounds.iter().any(|g| g.terrain == file.terrain) {
            let message = format!("terrain.ron: {} steht doppelt da", file.name);
            return Err(DataError(message));
        }
        for unit in units.iter_mut().filter(|u| !u.flies()) {
            unit.footings[file.terrain as usize] = file.footing(unit);
        }
        grounds.push(Ground {
            terrain: file.terrain,
            name: file.name,
            text: file.text,
        });
    }
    for unit in units {
        unit.costs = Costs::from_paces(unit.footings.map(|f| f.pace), unit.gait());
    }
    Ok(grounds)
}

impl GroundFile {
    fn check(&self) -> Result<(), DataError> {
        let error = |message: &str| {
            let name = &self.name;
            Err(DataError(format!("terrain.ron, {name}: {message}")))
        };
        if self.pace.contains_key(&Mobility::Air) {
            return error("Fluggeräte spüren kein Gelände");
        }
        if self.pace.values().any(|p| !(25..=200).contains(p)) {
            return error("pace liegt zwischen 25 und 200 Prozent");
        }
        if ![self.sight, self.range]
            .iter()
            .all(|v| (0..=100).contains(v))
        {
            return error("sight und range liegen zwischen 0 und 100 Prozent");
        }
        // Wer weiter schießt, als er sieht, braucht jemanden, der ihm Ziele zeigt.
        if self.range > self.sight {
            return error("range darf nicht größer als sight sein");
        }
        let parts = |s: &Shelter| [s.air, s.blast, s.direct];
        let mut shelters = self.shelter.iter().flat_map(|(_, s)| parts(s));
        if shelters.any(|v| !(-100..=90).contains(&v)) {
            return error("shelter liegt zwischen -100 und 90 Prozent");
        }
        Ok(())
    }

    fn footing(&self, unit: &UnitType) -> Footing {
        let mut shelters = self.shelter.iter();
        let shelter = shelters.find(|(armors, _)| armors.contains(&unit.armor));
        Footing {
            pace: self.pace.get(&unit.mobility).copied().unwrap_or(100),
            sight: self.sight,
            range: self.range,
            shelter: shelter.map_or(Shelter::default(), |(_, s)| *s),
            conceals: self.conceals.contains(&unit.armor),
        }
    }
}

impl UnitType {
    /// Was der Boden an dieser Stelle für die Einheit bedeutet.
    pub fn footing(&self, map: &Map, pos: Vec2) -> Footing {
        let ground = *self.footing_on(map.terrain_at(pos));
        if map.has_trench(pos) {
            ground.joined(self.footing_on(Terrain::Trench))
        } else {
            ground
        }
    }

    pub fn footing_on(&self, terrain: Terrain) -> &Footing {
        &self.footings[terrain as usize]
    }
}
