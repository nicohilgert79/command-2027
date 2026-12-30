// SPDX-License-Identifier: GPL-3.0-or-later
//! Rodung: Wo Wald steht, fällen Pioniere erst die Bäume, bevor sie bauen. Das kostet Zeit je Waldfeld. Der
//! Wald bleibt danach weg, samt Tarnung und Deckung.
//!
//! Eine Schneise ist nichts als Rodung. Sie wird wie ein Graben gezogen und verschwindet, sobald der letzte
//! Baum liegt.

use super::{Order, PlayerId, Structure, World};
use crate::map::{Area, Cell, Terrain, cell_centre};
use crate::num::Vec2;
use crate::rules::Form;

/// So viele Ticks braucht ein Pionier für ein Waldfeld.
pub const FELLING: u32 = 24;
/// So viele Zellen reicht eine Schneise von ihrer Mittellinie nach beiden Seiten. Zusammen passt eine
/// Fahrspur hindurch.
pub(super) const HALF_SWATHE: i32 = 1;

impl Structure {
    /// Auf diesen Zellen darf dafür kein Baum stehen.
    fn footprint(&self) -> Vec<Cell> {
        match (self.form, self.leg) {
            (Form::Trench | Form::Pipeline, Some(leg)) => leg.cells().collect(),
            (Form::Clearing, Some(leg)) => leg.swathe(),
            _ => self.area.cells().collect(),
        }
    }
}

impl World {
    fn is_wooded(&self, cell: Cell) -> bool {
        self.map.terrain_of(cell) == Terrain::Forest
    }

    pub(super) fn trees_on(&self, cells: impl IntoIterator<Item = Cell>) -> u32 {
        let wooded = cells.into_iter().filter(|c| self.is_wooded(*c));
        wooded.count() as u32
    }

    /// Wie viele Waldfelder auf dieser Fläche liegen.
    pub fn trees_in(&self, area: Area) -> u32 {
        self.trees_on(area.cells())
    }

    /// Zählt, was für eine neue Baustelle zu fällen ist.
    pub(super) fn count_trees(&mut self, index: usize) {
        self.structures[index].trees = self.trees_on(self.structures[index].footprint());
    }

    /// Ein Tick Arbeit eines Pioniers an den Bäumen einer Baustelle, die nächsten zuerst. Liefert `false`,
    /// wenn dort keine mehr stehen.
    pub(super) fn fell(&mut self, index: usize, from: Vec2) -> bool {
        if self.structures[index].trees == 0 {
            return false;
        }
        self.structures[index].felling += 1;
        if self.structures[index].felling < FELLING {
            return true;
        }
        self.structures[index].felling = 0;
        let cells = self.structures[index].footprint().into_iter();
        let nearest = cells
            .filter(|c| self.is_wooded(*c))
            .min_by_key(|c| ((cell_centre(*c) - from).length_sq_raw(), *c));
        if let Some(cell) = nearest {
            self.fell_cell(cell);
        }
        // Zwei Baustellen können sich ein Waldfeld teilen.
        for other in 0..self.structures.len() {
            if self.structures[other].trees > 0 {
                self.count_trees(other);
            }
        }
        true
    }

    fn fell_cell(&mut self, cell: Cell) {
        self.map.clear_forest(cell);
        for sight in &mut self.sights {
            sight.unnoticed.push(cell);
        }
    }

    /// Rodet alles auf einmal, für die Startaufstellung.
    pub(super) fn clear_site(&mut self, index: usize) {
        for cell in self.structures[index].footprint() {
            if self.is_wooded(cell) {
                self.fell_cell(cell);
            }
        }
        self.structures[index].trees = 0;
    }

    /// Fertige Schneisen sind keine Bauwerke mehr. Zieht der Spieler seine Pioniere von allen Baustellen ab,
    /// ist auch der Rest hinfällig.
    pub(super) fn drop_clearings(&mut self) {
        let Self {
            rules,
            structures,
            units,
            ..
        } = self;
        let is_manned = |owner: PlayerId| {
            let mut own = units.iter().filter(|u| u.owner == owner);
            own.any(|u| matches!(u.order, Order::Work { .. }))
        };
        structures
            .retain(|s| s.form != Form::Clearing || !s.is_complete(rules) && is_manned(s.owner));
    }

    /// Alle gerodeten Zellen, von denen dieser Spieler weiß, in der Reihenfolge, in der er davon erfuhr. Ohne
    /// Spieler alle.
    pub fn clearings(&self, player: Option<PlayerId>) -> &[Cell] {
        match player {
            Some(player) => &self.sight_of(player).clearings,
            None => self.map.clearings(),
        }
    }
}
