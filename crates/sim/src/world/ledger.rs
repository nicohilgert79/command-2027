// SPDX-License-Identifier: GPL-3.0-or-later
//! Kassenbuch eines Spielers: woher sein Nachschub kam, wohin er ging, und wer wen zerstört hat. Die
//! Auswertung am Ende liest nur, was hier steht.

use std::collections::BTreeMap;

use serde::{Deserialize, Serialize};

use super::{EntityId, Event, PlayerId, World};
use crate::rules::Rules;

/// Einheit, Gebäude oder Schlag aus der Ferne, gezählt nach Typ. Die Zahl ist der Index in
/// [`Rules::units`], [`Rules::structures`] oder [`Rules::weapons`].
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum Thing {
    Unit(usize),
    Structure(usize),
    Strike(usize),
}

impl Thing {
    /// Preis eines Stücks. Schläge kosten keinen Nachschub.
    pub fn cost(self, rules: &Rules) -> u32 {
        match self {
            Self::Unit(kind) => rules.units[kind].cost,
            Self::Structure(kind) => rules.structures[kind].cost,
            Self::Strike(_) => 0,
        }
    }
}

/// Woher Nachschub kommt.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Source {
    /// Transporter bringen ihn von einem Lager.
    Depot,
    Oil,
    Airdrop,
    /// Raffinerie und Bahnhof
    Landmark,
    /// Verkaufte Gebäude
    Sale,
    /// Geschenk eines Verbündeten
    Gift,
}

/// Wofür er ausgegeben wird.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Expense {
    Units,
    Structures,
    /// Gräben, Sperren, Minen, Attrappen und Pipelines
    Works,
    /// Ausbauten und Forschung
    Projects,
    Gift,
}

/// Einnahmen und Ausgaben seit Beginn, je Posten in der Reihenfolge von [`Source::ALL`] und
/// [`Expense::ALL`]
#[derive(Clone, Debug, Default, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Ledger {
    income: [u32; Source::ALL.len()],
    spent: [u32; Expense::ALL.len()],
}

impl Source {
    pub const ALL: [Self; 6] = [
        Self::Depot,
        Self::Oil,
        Self::Airdrop,
        Self::Landmark,
        Self::Sale,
        Self::Gift,
    ];

    pub fn name(self) -> &'static str {
        match self {
            Self::Depot => "Lager",
            Self::Oil => "Öl",
            Self::Airdrop => "Abwürfe",
            Self::Landmark => "Zivile Gebäude",
            Self::Sale => "Verkäufe",
            Self::Gift => "Geschenke",
        }
    }
}

impl Expense {
    pub const ALL: [Self; 5] = [
        Self::Units,
        Self::Structures,
        Self::Works,
        Self::Projects,
        Self::Gift,
    ];

    pub fn name(self) -> &'static str {
        match self {
            Self::Units => "Einheiten",
            Self::Structures => "Gebäude",
            Self::Works => "Stellungen",
            Self::Projects => "Ausbau und Forschung",
            Self::Gift => "Geschenke",
        }
    }
}

impl Ledger {
    pub fn income(&self) -> &[u32] {
        &self.income
    }

    pub fn spent(&self) -> &[u32] {
        &self.spent
    }

    pub fn total_income(&self) -> u32 {
        self.income.iter().sum()
    }

    pub fn total_spent(&self) -> u32 {
        self.spent.iter().sum()
    }
}

/// Zählt eins dazu.
pub(super) fn count<K: Ord>(counts: &mut BTreeMap<K, u32>, key: K) {
    *counts.entry(key).or_default() += 1;
}

impl World {
    /// Zieht den Preis ab. Der Aufrufer hat geprüft, dass genug da ist.
    pub(super) fn spend(&mut self, player: PlayerId, expense: Expense, cost: u32) {
        let state = &mut self.players[usize::from(player.0)];
        state.supplies -= cost;
        state.record.ledger.spent[expense as usize] += cost;
    }

    /// Erstattet den vollen Preis von etwas, das nie entstand. In der Bilanz taucht es dann nicht auf.
    pub(super) fn refund(&mut self, player: PlayerId, expense: Expense, cost: u32) {
        let state = &mut self.players[usize::from(player.0)];
        state.supplies += cost;
        state.record.ledger.spent[expense as usize] -= cost;
    }

    pub(super) fn earn(&mut self, player: PlayerId, source: Source, supplies: u32) {
        let state = &mut self.players[usize::from(player.0)];
        state.supplies += supplies;
        state.record.ledger.income[source as usize] += supplies;
    }

    /// Schreibt dem Spieler Nachschub gut, den eine Einheit oder ein Gebäude eingebracht hat.
    pub(super) fn deliver(&mut self, player: PlayerId, by: EntityId, source: Source, load: u32) {
        let state = &mut self.players[usize::from(player.0)];
        let supplies = load * (100 + state.subsidy) / 100;
        state.record.delivered += supplies;
        self.earn(player, source, supplies);
        self.events.push(Event::Delivered { by, supplies });
    }
}
