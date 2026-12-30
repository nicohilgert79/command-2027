// SPDX-License-Identifier: GPL-3.0-or-later
//! Forschung an Gebäuden: Verbesserungen für bestimmte Einheiten, bezahlt mit Nachschub.
//!
//! Anders als die Entwicklungswege kosten sie keine Punkte, und keine schließt eine andere aus. Jede
//! wirkt bei allen Nationen gleich, aber jede Nation führt dafür ihr eigenes Gerät. Gibt es dafür keinen
//! Beleg, hat sie diese Forschung nicht.

use std::collections::BTreeMap;

use serde::Deserialize;

use crate::rules::{DataError, Faction, Reality, Role, StructureType, parse};
use crate::upgrades::Bonus;
use crate::world::TICKS_PER_SECOND;

/// Gerät, mit dem eine Nation die Verbesserung umsetzt.
#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Gear {
    pub name: String,
    pub reality: Reality,
}

#[derive(Clone, Debug)]
pub struct Project {
    pub id: String,
    pub name: String,
    pub text: String,
    /// Gebäude, in denen daran gearbeitet werden kann, als Index in [`crate::Rules::structures`]
    pub structures: Vec<usize>,
    pub cost: u32,
    pub ticks: u32,
    pub boosts: Vec<(Role, Bonus)>,
    /// Im Stand sind sie danach getarnt.
    pub conceals: Vec<Role>,
    /// Sie stoßen Täuschkörper aus, und so viele Salven haben sie dabei.
    pub flares: Vec<(Role, u32)>,
    gear: Vec<Option<Gear>>,
}

impl Project {
    /// Nichts, wenn die Nation kein belegtes Gerät dafür hat.
    pub fn gear(&self, faction: Faction) -> Option<&Gear> {
        self.gear[faction as usize].as_ref()
    }
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ProjectFile {
    id: String,
    name: String,
    text: String,
    structures: Vec<String>,
    cost: u32,
    time_s: u32,
    #[serde(default)]
    boosts: Vec<(Vec<Role>, Bonus)>,
    #[serde(default)]
    conceals: Vec<Role>,
    #[serde(default)]
    flares: Vec<(Vec<Role>, u32)>,
    gear: BTreeMap<Faction, Gear>,
}

pub(crate) fn load(text: &str, structures: &[StructureType]) -> Result<Vec<Project>, DataError> {
    let files: Vec<ProjectFile> = parse("projects.ron", text)?;
    let mut projects: Vec<Project> = Vec::new();
    for file in files {
        if projects.iter().any(|p| p.id == file.id) {
            return Err(DataError(format!(
                "projects.ron, {}: Kennung ist doppelt",
                file.id
            )));
        }
        projects.push(file.check(structures)?);
    }
    Ok(projects)
}

impl ProjectFile {
    fn check(self, structures: &[StructureType]) -> Result<Project, DataError> {
        let owner = format!("projects.ron, {}", self.id);
        let error = |message: String| DataError(format!("{owner}: {message}"));
        let find = |id: &String| {
            let hosts = structures.iter();
            let index = hosts
                .clone()
                .position(|s| s.id == *id && s.form.is_building());
            index.ok_or_else(|| error(format!("Gebäude „{id}“ gibt es nicht")))
        };
        let structures = self.structures.iter().map(find);
        let structures = structures.collect::<Result<Vec<usize>, _>>()?;
        if structures.is_empty() {
            return Err(error("structures ist leer".into()));
        }
        if self.cost == 0 || self.time_s == 0 {
            return Err(error("cost und time_s müssen größer als 0 sein".into()));
        }
        let boosts = self.boosts.into_iter();
        let boosts: Vec<(Role, Bonus)> = boosts
            .flat_map(|(roles, bonus)| roles.into_iter().map(move |role| (role, bonus)))
            .collect();
        if boosts.iter().any(|(_, bonus)| !bonus.is_moderate()) {
            return Err(error("Zuschläge liegen zwischen 0 und 100 Prozent".into()));
        }
        // Wer weiter schießt, als er sieht, braucht jemanden, der ihm Ziele zeigt.
        if boosts.iter().any(|(_, bonus)| bonus.range > 0) {
            return Err(error("range gibt es nicht durch Forschung".into()));
        }
        let flares = self.flares.into_iter();
        let flares: Vec<(Role, u32)> = flares
            .flat_map(|(roles, salvos)| roles.into_iter().map(move |role| (role, salvos)))
            .collect();
        if boosts.is_empty() && self.conceals.is_empty() && flares.iter().all(|(_, n)| *n == 0) {
            return Err(error("bewirkt nichts".into()));
        }
        let mut gear = Vec::new();
        let mut known = self.gear;
        for faction in Faction::ALL {
            let own = known.remove(&faction);
            if let Some(own) = &own {
                own.reality.check(&format!("{owner}, {}", faction.name()))?;
            }
            gear.push(own);
        }
        if gear.iter().all(Option::is_none) {
            return Err(error("keine Nation hat das Gerät".into()));
        }
        Ok(Project {
            id: self.id,
            name: self.name,
            text: self.text,
            structures,
            cost: self.cost,
            ticks: self.time_s * TICKS_PER_SECOND,
            boosts,
            conceals: self.conceals,
            flares,
            gear,
        })
    }
}
