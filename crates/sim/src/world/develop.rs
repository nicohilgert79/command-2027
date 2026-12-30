// SPDX-License-Identifier: GPL-3.0-or-later
//! Forschung an Gebäuden, siehe [`crate::projects`].

use serde::{Deserialize, Serialize};

use super::ledger::Expense;
use super::{EntityId, Event, PlayerId, World};

/// Laufende Forschung eines Gebäudes. Es arbeitet daneben normal weiter.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Study {
    /// Index in [`Rules::projects`]
    ///
    /// [`Rules::projects`]: crate::Rules::projects
    pub project: usize,
    /// Geleistete Arbeit in Ticks
    pub done: u32,
}

impl World {
    /// Lässt sich diese Forschung hier beginnen? Der Preis zählt dabei nicht.
    pub fn can_develop(&self, player: PlayerId, structure: EntityId, project: usize) -> bool {
        let Some(project_type) = self.rules.projects.get(project) else {
            return false;
        };
        let state = &self.players[usize::from(player.0)];
        if project_type.gear(state.faction).is_none() || state.projects.contains(&project) {
            return false;
        }
        let host = self.structure(structure);
        let host = host.filter(|s| s.owner == player && project_type.structures.contains(&s.kind));
        let mut own = self.structures.iter().filter(|s| s.owner == player);
        host.is_some_and(|s| s.is_complete(&self.rules) && s.study.is_none())
            && !own.any(|s| s.study.is_some_and(|study| study.project == project))
    }

    pub(super) fn develop(&mut self, player: PlayerId, structure: EntityId, project: usize) {
        if !self.can_develop(player, structure, project) {
            return;
        }
        let cost = self.rules.projects[project].cost;
        if *self.supplies_of(player) < cost {
            return;
        }
        self.spend(player, Expense::Projects, cost);
        if let Some(index) = self.structure_index(structure) {
            self.structures[index].study = Some(Study { project, done: 0 });
        }
    }

    /// Bricht die Forschung ab und erstattet den vollen Preis.
    pub(super) fn abandon(&mut self, player: PlayerId, structure: EntityId) {
        let Some(index) = self.owned_structure(player, structure) else {
            return;
        };
        if let Some(study) = self.structures[index].study.take() {
            let cost = self.rules.projects[study.project].cost;
            self.refund(player, Expense::Projects, cost);
        }
    }

    /// Treibt alle Forschung einen Tick voran.
    pub(super) fn advance_studies(&mut self, running: &[bool]) {
        for index in 0..self.structures.len() {
            let structure = &mut self.structures[index];
            let owner = structure.owner;
            let Some(study) = &mut structure.study else {
                continue;
            };
            if !running[usize::from(owner.0)] {
                continue;
            }
            study.done += 1;
            let project = &self.rules.projects[study.project];
            if study.done < project.ticks {
                continue;
            }
            let number = study.project;
            structure.study = None;
            let player = &mut self.players[usize::from(owner.0)];
            player.projects.insert(number);
            player.veiled.extend(&project.conceals);
            for (role, bonus) in &project.boosts {
                let sum = &mut player.bonuses[*role as usize];
                *sum = *sum + *bonus;
            }
            for unit in self.units.iter_mut().filter(|u| u.owner == owner) {
                let role = self.rules.units[unit.kind].role;
                let kits = project.flares.iter().filter(|(r, _)| *r == role);
                unit.flares.left += kits.map(|(_, salvos)| *salvos).sum::<u32>();
            }
            self.events.push(Event::Developed {
                player: owner,
                project: number,
            });
        }
    }
}
