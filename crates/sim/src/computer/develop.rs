// SPDX-License-Identifier: GPL-3.0-or-later
//! Forschung, Nebelwände und Attrappen des Computergegners.

use super::{Command, EXPANSION_RESERVE, Turn};
use crate::num::{Fx, Vec2};
use crate::projects::Project;
use crate::rules::Form;
use crate::world::{Order, Structure, Unit};

/// Vorher ist die Truppe wichtiger als ihre Ausrüstung, und für jede weitere Forschung muss sie größer
/// sein.
const ARMY_FOR_PROJECT: usize = 8;
const NEXT_PROJECT: usize = 2;
/// So viel müssen die Einheiten, denen sie hilft, zusammen wert sein, gemessen am Preis der Forschung.
const WORTHWHILE_PROJECT: u32 = 2;
/// Ab diesem Vielfachen wartet er nicht, bis reichlich Nachschub da ist.
const URGENT_PROJECT: u32 = 7;
/// Täuschkörper retten teure Maschinen ganz, statt nur einen Teil des Schadens abzuhalten. Ihr Nutzen zählt darum
/// so viel mal.
const RESCUE: u32 = 3;
/// Mit weniger Trefferpunkten (in Prozent) nebelt sich ein, wer gerade beschossen wird.
const SMOKE_BELOW: i32 = 60;
/// Attrappen stehen so weit vor dem Sammelplatz und so weit neben der Gasse für die eigenen Fahrzeuge.
const DECOYS_AHEAD: i32 = 22;
const DECOYS_ASIDE: i32 = 24;
const DECOYS_APART: i32 = 14;

impl<'a> Turn<'a> {
    /// Beginnt die Forschung, die seiner jetzigen Truppe am meisten nützt.
    pub(super) fn develop(&mut self) -> Option<()> {
        let running = |s: &&&Structure| s.study.is_some();
        let own = self.structures(|_| true);
        let count = self.view.player().projects.len() + own.iter().filter(running).count();
        let strength = self.strength(self.army().into_iter());
        if count >= self.style.projects || strength < ARMY_FOR_PROJECT + NEXT_PROJECT * count {
            return Some(());
        }
        let projects = self.rules.projects.iter().enumerate();
        let best = projects
            .filter_map(|(index, project)| {
                let host = own.iter().find(|s| {
                    s.alarm(self.view.tick()) == 0 && self.view.can_develop(s.id, index)
                })?;
                let worth = self.use_of(project);
                (worth >= project.cost * WORTHWHILE_PROJECT).then_some((worth, index, host.id))
            })
            .max_by_key(|(worth, index, _)| (*worth, std::cmp::Reverse(*index)));
        let Some((worth, project, structure)) = best else {
            return Some(());
        };
        let cost = self.rules.projects[project].cost;
        // Was sich vielfach auszahlt, darf an die Rücklage gehen.
        let reserve = if worth >= cost * URGENT_PROJECT {
            EXPANSION_RESERVE / 4
        } else {
            EXPANSION_RESERVE
        };
        if self.supplies < cost + reserve {
            return Some(());
        }
        if self.pay(cost)? {
            self.commands.push(Command::Develop { structure, project });
        }
        Some(())
    }

    /// Preis aller eigenen Einheiten, denen die Forschung hilft. Schutz vor Drohnen zählt erst, wenn der
    /// Gegner welche einsetzt.
    fn use_of(&self, project: &Project) -> u32 {
        let helps = |unit: &&&Unit| {
            let role = self.role(unit);
            let mut boosts = project.boosts.iter().filter(|(r, _)| *r == role);
            project.conceals.contains(&role)
                || boosts.any(|(_, bonus)| bonus.cage == 0 || self.threats.drones)
        };
        let units = self.units.iter().filter(helps);
        let helped: u32 = units.map(|u| self.rules.units[u.kind].cost).sum();
        let flying = self.units.iter().filter(|u| {
            let role = self.role(u);
            project.flares.iter().any(|(r, _)| *r == role)
        });
        let saved: u32 = flying.map(|u| self.rules.units[u.kind].cost).sum();
        helped + saved * RESCUE
    }

    /// Wer auf dem Rückzug beschossen wird, nebelt sich ein. Wer weiterkämpft, sähe im Rauch selbst nichts.
    pub(super) fn lay_smoke(&mut self) {
        if !self.style.smokes {
            return;
        }
        let tick = self.view.tick();
        let in_trouble = |u: &&&Unit| {
            let kind = &self.rules.units[u.kind];
            let is_ready = kind.has_smoke && u.smoke_reload == 0 && !u.smoked && u.is_outside();
            is_ready
                && u.wound.is_some_and(|w| w.alarm(tick) > 0)
                && u.hit_points * 100 < kind.hit_points * SMOKE_BELOW
                && matches!(u.order, Order::Move { attack: false, .. })
        };
        let units: Vec<_> = self.units.iter().filter(in_trouble).map(|u| u.id).collect();
        if !units.is_empty() {
            self.commands.push(Command::Smoke { units });
        }
    }

    /// Stellt neben der Gasse durch seine Stellung Attrappen auf und ersetzt zerstörte.
    pub(super) fn set_decoys(&mut self, at: impl Fn(i32, i32) -> Vec2) -> Option<()> {
        let is_own = |u: &&Unit| u.owner == self.player && !u.is_real();
        let standing: Vec<Vec2> = self.view.units().filter(is_own).map(|u| u.pos).collect();
        let sites = self.own_works(Form::Decoy).count();
        if sites > 0 || standing.len() >= self.style.decoys {
            return Some(());
        }
        let Some(kind) = self.work_kind(Form::Decoy) else {
            return Some(());
        };
        let spots = (0..self.style.decoys as i32).map(|i| {
            let side = if i % 2 == 0 { 1 } else { -1 };
            at(DECOYS_AHEAD, side * (DECOYS_ASIDE + i / 2 * DECOYS_APART))
        });
        let near = Fx::from_num(DECOYS_APART / 2);
        let free = |at: &Vec2| !standing.iter().any(|s| s.is_within(*at, near));
        let Some(at) = spots.into_iter().find(free) else {
            return Some(());
        };
        let cost = self.rules.structures[kind].cost;
        if self.is_dangerous(at) || self.supplies < cost + EXPANSION_RESERVE {
            return Some(());
        }
        self.build(|t| t.form == Form::Decoy, at, |_| Fx::ZERO)
    }
}
