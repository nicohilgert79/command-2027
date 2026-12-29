// SPDX-License-Identifier: GPL-3.0-or-later
//! Was der Computergegner vom Heer des anderen gesehen hat und was dagegen am besten wirkt.

use std::collections::BTreeMap;

use serde::{Deserialize, Serialize};

use super::ARMY;
use super::strategy::Focus;
use crate::rules::Rules;
use crate::world::{EntityId, TICKS_PER_SECOND, View};

/// Was er so lange nicht mehr gesehen hat, zählt nicht mehr.
const MEMORY: u32 = 4 * 60 * TICKS_PER_SECOND;
/// Mit weniger gesehenem Nachschub traut er sich kein Urteil zu.
const ENOUGH: u64 = 5000;
/// So lange braucht eine Einheit im Mittel, bis sie überhaupt schießt.
const AIMING: u64 = 60;

/// Bewaffnete Einheiten des Gegners mit ihrem Typ und dem Tick, in dem er sie zuletzt gesehen hat
#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub(super) struct Sightings(BTreeMap<EntityId, (usize, u32)>);

/// Wie gut sich jede Rolle aus [`ARMY`] gegen das bekannte Heer schlägt, 0 bis 100. Bei 50 tauscht sie eins zu
/// eins.
pub(super) type Merits = [u32; ARMY.len()];

impl Sightings {
    /// Merkt sich, was gerade zu sehen ist.
    pub(super) fn update(&mut self, view: View) {
        let now = view.tick();
        let foreign = view.units().filter(|u| view.is_foe(u.owner));
        for unit in foreign.filter(|u| !view.is_known_decoy(u)) {
            if view.rules().units[unit.kind].weapon.is_some() {
                self.0.insert(unit.id, (unit.kind, now));
            }
        }
        self.0.retain(|_, (_, seen)| now - *seen < MEMORY);
    }

    /// Wert der gesehenen Einheiten je Typ
    fn army(&self, rules: &Rules) -> Vec<(usize, u64)> {
        let mut worth = BTreeMap::new();
        for (kind, _) in self.0.values() {
            *worth.entry(*kind).or_insert(0) += u64::from(rules.units[*kind].cost);
        }
        worth.into_iter().collect()
    }

    /// Nichts, solange er zu wenig gesehen hat.
    pub(super) fn merits(
        &self,
        rules: &Rules,
        best: impl Fn(usize) -> Option<usize>,
    ) -> Option<Merits> {
        let army = self.army(rules);
        let whole: u64 = army.iter().map(|(_, worth)| worth).sum();
        if whole < ENOUGH {
            return None;
        }
        let mut merits = [0; ARMY.len()];
        for (index, merit) in merits.iter_mut().enumerate() {
            let Some(own) = best(index) else { continue };
            let sum = army
                .iter()
                .map(|(foe, worth)| worth * exchange(rules, own, *foe));
            *merit = (sum.sum::<u64>() / whole) as u32;
        }
        Some(merits)
    }
}

/// Anteil am Tausch, wenn beide aufeinandertreffen: 100, wenn nur die eigene Einheit etwas ausrichtet.
fn exchange(rules: &Rules, own: usize, foe: usize) -> u64 {
    let cost = |kind: usize| u64::from(rules.units[kind].cost.max(1));
    // Zerstörter Nachschub je Tick und eingesetztem Nachschub
    let harm = |by: usize, to: usize| {
        let time = rules.time_to_destroy(by, to);
        time.map_or(0, |t| {
            cost(to) * 1_000_000 / ((u64::from(t) + AIMING) * cost(by))
        })
    };
    let (dealt, taken) = (harm(own, foe), harm(foe, own));
    match dealt + taken {
        0 => 25,
        both => dealt * 100 / both,
    }
}

/// Wie gut eine ganze Truppe dieses Schwerpunkts passt
pub(super) fn fit(focus: Focus, merits: &Merits) -> u32 {
    let mix = focus.mix();
    let shares = mix.iter().zip(merits).filter(|(_, merit)| **merit > 0);
    let (sum, whole) = shares.fold((0, 0), |(sum, whole), ((_, share), merit)| {
        let share = *share as u32;
        (sum + share * merit, whole + share)
    });
    sum / whole.max(1)
}
