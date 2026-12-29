// SPDX-License-Identifier: GPL-3.0-or-later
//! Wie der Computergegner seine Punkte ausgibt und Schläge einsetzt.

use super::{Focus, Turn};
use crate::num::Vec2;
use crate::rules::{Armor, Flight, WeaponType};
use crate::world::{Barrier, Command};

/// Ein Schlag muss voraussichtlich mindestens so viel Nachschub vernichten, sonst wartet der
/// Computer auf ein besseres Ziel.
const WORTHWHILE_STRIKE: i64 = 450;

/// Etwas, das ein Schlag treffen kann.
struct Mark {
    at: Vec2,
    cost: i64,
    hit_points: i64,
    armor: Armor,
}

impl Focus {
    /// Platz des bevorzugten Entwicklungswegs unter denen einer Nation.
    fn preferred_path(self) -> usize {
        match self {
            Self::Armour => 0,
            Self::Air => 1,
            Self::Infantry => 2,
        }
    }
}

impl Turn<'_> {
    /// Erwirbt die nächste Stufe, sobald die Punkte reichen. Fehlt für den bevorzugten Weg noch das
    /// Forschungszentrum, nimmt er solange die ersten Stufen der anderen.
    pub(super) fn research(&mut self) {
        for (upgrade, barrier) in self.next_steps() {
            match barrier {
                Ok(()) => {
                    self.commands.push(Command::Research { upgrade });
                    return;
                }
                // Darauf wird gespart.
                Err(Barrier::Points) => return,
                Err(_) => {}
            }
        }
    }

    /// Hält ihn auf dem Weg, den er gerade geht, nur noch ein fehlendes Forschungszentrum auf?
    pub(super) fn lacks_research_centre(&self) -> bool {
        let steps = self.next_steps().into_iter();
        let mut open = steps.filter_map(|(_, barrier)| match barrier {
            Ok(()) | Err(Barrier::Points) => Some(false),
            Err(Barrier::Structure(_)) => Some(true),
            Err(_) => None,
        });
        open.next().unwrap_or(false)
    }

    /// Nächste Stufe jedes Wegs und was sie noch verhindert: erst der Weg des Schwerpunkts bis zum
    /// Ende, dann die übrigen.
    fn next_steps(&self) -> Vec<(usize, Result<(), Barrier>)> {
        let player = self.view.player();
        if player.upgrades.len() >= self.style.upgrades {
            return Vec::new();
        }
        let paths = self.rules.paths.iter().enumerate();
        let own: Vec<usize> = paths
            .filter(|(_, p)| p.faction == player.faction)
            .map(|(index, _)| index)
            .collect();
        let Some(first) = own.get(self.focus.preferred_path()).or(own.first()) else {
            return Vec::new();
        };
        // Was sich mit dem ersten Weg ausschließt, kommt zuletzt.
        let closes = &self.rules.paths[*first].closes;
        let mut order = own.clone();
        order.sort_by_key(|path| (path != first, closes.contains(path)));
        let next = |path: usize| {
            let mut steps = self.rules.paths[path].steps.iter();
            let next = *steps.find(|s| !player.has(**s))?;
            Some((next, self.view.barrier(next)))
        };
        order.into_iter().filter_map(next).collect()
    }

    /// Setzt jeden bereiten Schlag dort ein, wo er am meisten zerstört.
    pub(super) fn strike(&mut self) {
        let ready = self.view.player().strikes.iter().filter(|s| s.reload == 0);
        let ready: Vec<usize> = ready.map(|s| s.weapon).collect();
        if ready.is_empty() {
            return;
        }
        let units = self.view.units().filter(|u| self.view.is_foe(u.owner));
        let units = units.filter(|u| !self.view.is_known_decoy(u));
        let units = units.map(|u| {
            let kind = &self.rules.units[u.kind];
            Mark {
                at: u.pos,
                cost: kind.cost.into(),
                hit_points: u.hit_points.into(),
                armor: kind.armor,
            }
        });
        let structures = self.enemy_structures().map(|s| Mark {
            at: s.area.centre(),
            cost: self.rules.structures[s.kind].cost.into(),
            hit_points: s.hit_points.into(),
            armor: Armor::Building,
        });
        let marks: Vec<Mark> = units.chain(structures).collect();
        for weapon in ready {
            let kind = &self.rules.weapons[weapon];
            let suitable = marks
                .iter()
                .filter(|m| self.view.has_explored(m.at) && !self.is_jammed(kind, m.at));
            let best = suitable
                .map(|mark| (self.harvest(kind, &marks, mark.at), mark.at))
                .max_by_key(|(worth, at)| (*worth, at.y, at.x));
            if let Some((_, at)) = best.filter(|(worth, _)| *worth >= WORTHWHILE_STRIKE) {
                self.commands.push(Command::Strike { weapon, at });
            }
        }
    }

    /// Wert dessen, was ein Schlag an diesem Ort voraussichtlich zerstört.
    fn harvest(&self, weapon: &WeaponType, marks: &[Mark], at: Vec2) -> i64 {
        let guided = weapon.flight == Flight::Guided;
        let reach = weapon.splash + weapon.scatter / 2;
        let hit = marks.iter().filter(|m| m.at.is_within(at, reach));
        let worth = hit.map(|mark| {
            let effect = i64::from(self.rules.effect(weapon, mark.armor));
            let damage = i64::from(weapon.damage) * effect / 100 * i64::from(weapon.burst);
            let share = mark.cost * damage.min(mark.hit_points) / mark.hit_points.max(1);
            // Zerstört zählt mehr als beschädigt.
            if damage >= mark.hit_points {
                share * 3 / 2
            } else {
                share
            }
        });
        // Suchköpfe nehmen sich einzelne Ziele, der Rest wirkt in der Fläche.
        if guided {
            worth.max().unwrap_or(0)
        } else {
            worth.sum()
        }
    }
}
