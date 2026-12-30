// SPDX-License-Identifier: GPL-3.0-or-later
//! Ausbauten: Jedes Gebäude hat Platz für einen, und der Spieler wählt, welcher es wird.

use serde::{Deserialize, Serialize};

use super::ledger::Expense;
use super::{EntityId, Event, PlayerId, Structure, World};
use crate::rules::{Annex, Mobility, Perks, Rules, UnitType};

/// Gewählter Ausbau eines Gebäudes
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Extension {
    /// Index in [`StructureType::annexes`]
    ///
    /// [`StructureType::annexes`]: crate::rules::StructureType::annexes
    pub choice: usize,
    /// Geleistete Bauzeit in Ticks
    pub built: u32,
}

impl Structure {
    /// Bestellter Ausbau, auch wenn er noch wächst.
    pub fn planned_annex<'a>(&self, rules: &'a Rules) -> Option<&'a Annex> {
        let annexes = &rules.structures[self.kind].annexes;
        self.annex.map(|extension| &annexes[extension.choice])
    }

    /// Fertiger Ausbau
    pub fn annex<'a>(&self, rules: &'a Rules) -> Option<&'a Annex> {
        let built = self.annex.map_or(0, |extension| extension.built);
        self.planned_annex(rules)
            .filter(|annex| built >= annex.build_ticks)
    }

    /// Was der fertige Ausbau bringt, ohne einen lauter Nullen.
    pub fn perks(&self, rules: &Rules) -> Perks {
        self.annex(rules)
            .map_or(Perks::default(), |annex| annex.perks)
    }

    /// Strom, den es samt Ausbau erzeugt, negativ beim Verbrauch. Verbrauch zählt ab der Bestellung,
    /// Erzeugung erst, wenn der Ausbau fertig ist.
    pub fn power(&self, rules: &Rules) -> i32 {
        let used = self.planned_annex(rules).map_or(0, |a| a.power.min(0));
        let produced = self.annex(rules).map_or(0, |a| a.power.max(0));
        rules.structures[self.kind].power + used + produced
    }
}

impl World {
    /// Beginnt einen Ausbau an einem fertigen Gebäude.
    pub(super) fn extend(&mut self, player: PlayerId, structure: EntityId, choice: usize) {
        let Some(index) = self.owned_structure(player, structure) else {
            return;
        };
        let structure = &self.structures[index];
        let Some(annex) = self.rules.structures[structure.kind].annexes.get(choice) else {
            return;
        };
        let cost = annex.cost;
        let is_possible = structure.is_complete(&self.rules) && structure.annex.is_none();
        if is_possible && *self.supplies_of(player) >= cost {
            self.spend(player, Expense::Projects, cost);
            self.structures[index].annex = Some(Extension { choice, built: 0 });
        }
    }

    /// Lässt alle Ausbauten einen Tick wachsen.
    pub(super) fn grow_annexes(&mut self, running: &[bool]) {
        for structure in &mut self.structures {
            let Some(annex) = structure.planned_annex(&self.rules) else {
                continue;
            };
            let Some(extension) = &mut structure.annex else {
                continue;
            };
            // Wer Strom bringt, darf nicht selbst auf ihn warten.
            let works = running[usize::from(structure.owner.0)] || annex.power > 0;
            if extension.built >= annex.build_ticks || !works {
                continue;
            }
            extension.built += 1;
            if extension.built == annex.build_ticks {
                self.events.push(Event::Extended {
                    structure: structure.id,
                });
            }
        }
    }

    /// Gibt einer Einheit mit, was das Gebäude `index` seinen Neuen bietet.
    pub(super) fn equip(&mut self, unit: usize, index: usize) {
        let perks = self.structures[index].perks(&self.rules);
        let unit = &mut self.units[unit];
        let kind = &self.rules.units[unit.kind];
        if perks.fits_plates(kind) {
            unit.plating = perks.plating;
        }
        if perks.rank > 0 && kind.mobility == Mobility::Foot {
            let worth = self.rules.ranks[perks.rank - 1].worth;
            unit.experience = (kind.cost * worth).div_ceil(100);
            unit.rank = self.rules.rank_of(unit.kind, unit.experience);
        }
    }

    /// Um wie viel Prozent schneller Schläge jedes Spielers laden
    pub(super) fn strike_haste(&self) -> Vec<i32> {
        let powered = self.powered();
        let mut haste = vec![0; self.players.len()];
        for structure in &self.structures {
            let owner = usize::from(structure.owner.0);
            if powered[owner] {
                haste[owner] = haste[owner].max(structure.perks(&self.rules).strike_haste);
            }
        }
        haste
    }
}

impl Perks {
    fn fits_plates(self, kind: &UnitType) -> bool {
        self.plating > 0 && !kind.flies() && kind.mobility != Mobility::Foot
    }
}
