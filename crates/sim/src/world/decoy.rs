// SPDX-License-Identifier: GPL-3.0-or-later
//! Attrappen. Ein Pionier stellt sie auf, danach steht dort scheinbar ein echtes Fahrzeug.
//!
//! Für die Simulation ist eine Attrappe eine Einheit, die nichts kann. Gegner und Computer sehen ihr
//! das nicht an, bis einer von ihnen nahe herankommt. Jeder Treffer zerstört sie.

use std::sync::Arc;

use serde::{Deserialize, Serialize};

use super::teams::{Players, bit};
use super::{PlayerId, Structure, Unit, World};
use crate::map::Area;
use crate::rules::{Form, Role, Rules};

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Decoy {
    /// Gegner, die nicht mehr darauf hereinfallen
    pub(super) known_to: Players,
}

impl Unit {
    /// Kann sie etwas ausrichten? Das gilt für alle außer Attrappen.
    pub fn is_real(&self) -> bool {
        self.decoy.is_none()
    }

    /// Hat dieser Gegner die Attrappe durchschaut?
    pub(super) fn is_exposed_to(&self, player: PlayerId) -> bool {
        self.decoy.is_some_and(|d| d.known_to & bit(player) != 0)
    }
}

impl World {
    /// Weiß dieser Spieler, dass die Einheit eine Attrappe ist?
    pub fn is_known_decoy(&self, player: PlayerId, unit: &Unit) -> bool {
        let is_ours = self.teams.are_allied(unit.owner, player);
        !unit.is_real() && is_ours || unit.is_exposed_to(player)
    }

    /// Ersetzt fertige Baustellen von Attrappen durch das, was sie vortäuschen.
    pub(super) fn raise_decoys(&mut self) {
        self.fold_decoys();
        let rules = Arc::clone(&self.rules);
        let is_done = |s: &Structure| s.form == Form::Decoy && s.is_complete(&rules);
        while let Some(index) = self.structures.iter().position(is_done) {
            let site = self.structures.remove(index);
            let role = self.rules.structures[site.kind].decoy;
            if let Some(kind) = role.and_then(|role| self.best_of(site.owner, role)) {
                self.spawn(site.owner, kind, site.area.centre(), site.facing.angle());
                let decoy = self.units.last_mut().expect("gerade angefügt");
                decoy.decoy = Some(Decoy::default());
            }
        }
    }

    /// Neuestes Modell dieser Rolle, das der Spieler bauen könnte
    fn best_of(&self, player: PlayerId, role: Role) -> Option<usize> {
        let state = &self.players[usize::from(player.0)];
        let units = self.rules.units.iter().enumerate();
        units
            .filter(|(index, u)| u.role == role && state.may_build(&self.rules, *index))
            .max_by_key(|(index, u)| (u.cost, std::cmp::Reverse(*index)))
            .map(|(index, _)| index)
    }

    /// Räumt eigene Attrappen weg, wo gebaut wird.
    fn fold_decoys(&mut self) {
        if self.units.iter().all(Unit::is_real) {
            return;
        }
        let standing = self.structures.iter().filter(|s| !s.form.lies_flat());
        let sites: Vec<(PlayerId, Area)> = standing.map(|s| (s.owner, s.area.grown(1))).collect();
        let is_built_over = |u: &Unit| {
            let mut sites = sites.iter();
            sites.any(|(owner, area)| *owner == u.owner && area.contains(u.pos))
        };
        self.units.retain(|u| u.is_real() || !is_built_over(u));
    }
}

impl Rules {
    /// Gebäude, mit dem man eine Attrappe dieser Rolle aufstellt
    pub fn decoy_of(&self, role: Role) -> Option<usize> {
        self.structures.iter().position(|s| s.decoy == Some(role))
    }
}
