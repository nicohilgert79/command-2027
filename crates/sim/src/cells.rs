// SPDX-License-Identifier: GPL-3.0-or-later
//! Menge von Zellen der Karte, zum Beispiel alle gerade einsehbaren.

use serde::{Deserialize, Serialize};

use crate::map::{Area, Cell, Map, cell_at};
use crate::num::Vec2;

#[derive(Clone, Debug, Hash, Serialize, Deserialize)]
pub struct CellSet {
    width: i32,
    height: i32,
    cells: Vec<bool>,
}

impl CellSet {
    pub fn new(map: &Map) -> Self {
        let (width, height) = (map.width(), map.height());
        Self {
            width,
            height,
            cells: vec![false; (width * height) as usize],
        }
    }

    /// Nimmt eine Zelle auf der Karte auf. Liefert, ob sie neu ist.
    pub(crate) fn insert(&mut self, (x, y): Cell) -> bool {
        !std::mem::replace(&mut self.cells[(y * self.width + x) as usize], true)
    }

    pub fn clear(&mut self) {
        self.cells.fill(false);
    }

    /// Nimmt die ganze Karte auf.
    pub fn fill(&mut self) {
        self.cells.fill(true);
    }

    pub fn add_all(&mut self, other: &Self) {
        for (cell, added) in self.cells.iter_mut().zip(&other.cells) {
            *cell |= added;
        }
    }

    /// Nimmt alle Zellen auf, die höchstens `radius` Zellen von der Zelle unter `centre`
    /// entfernt sind.
    pub fn add_disc(&mut self, centre: Vec2, radius: i32) {
        let (x, y) = cell_at(centre);
        // Der kleine Zuschlag macht den Kreis runder.
        let limit = radius * radius + radius;
        let mut half = radius;
        for dy in 0..=radius {
            while half * half + dy * dy > limit {
                half -= 1;
            }
            self.add_row(y - dy, x - half, x + half);
            self.add_row(y + dy, x - half, x + half);
        }
    }

    /// Zellen `from` bis einschließlich `to` einer Zeile, soweit sie auf der Karte liegen.
    fn add_row(&mut self, y: i32, from: i32, to: i32) {
        let (from, to) = (from.max(0), to.min(self.width - 1));
        if (0..self.height).contains(&y) && from <= to {
            let row = y * self.width;
            self.cells[(row + from) as usize..=(row + to) as usize].fill(true);
        }
    }

    fn has(&self, (x, y): Cell) -> bool {
        (0..self.width).contains(&x)
            && (0..self.height).contains(&y)
            && self.cells[(y * self.width + x) as usize]
    }

    pub fn contains(&self, pos: Vec2) -> bool {
        self.has(cell_at(pos))
    }

    /// Gehört mindestens eine Zelle der Fläche dazu?
    pub fn touches(&self, area: Area) -> bool {
        area.cells().any(|c| self.has(c))
    }

    /// Gehört die ganze Fläche dazu?
    pub fn covers(&self, area: Area) -> bool {
        area.cells().all(|c| self.has(c))
    }

    /// Alle Zellen der Karte, zeilenweise von oben links.
    pub fn as_slice(&self) -> &[bool] {
        &self.cells
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn empty() -> CellSet {
        CellSet::new(&Map::from_text(&vec![".".repeat(30); 30].join("\n")).unwrap())
    }

    #[test]
    fn disc_is_round_and_symmetric() {
        let mut set = empty();
        set.add_disc(Vec2::from_metres(62, 62), 10);
        let count = set.as_slice().iter().filter(|c| **c).count();
        // Kreisfläche: 10² · π
        assert!((300..360).contains(&count), "{count} Zellen");
        for y in 0..30 {
            for x in 0..30 {
                assert_eq!(set.has((x, y)), set.has((y, x)));
                assert_eq!(set.has((x, y)), set.has((30 - x, y)), "{x}, {y}");
            }
        }
        assert!(set.has((25, 15)) && !set.has((26, 15)));
    }

    #[test]
    fn disc_at_the_edge_stays_on_the_map() {
        let mut set = empty();
        for (x, y) in [
            (0, 0),
            (119, 0),
            (0, 119),
            (119, 119),
            (-90, 60),
            (500, 500),
        ] {
            set.add_disc(Vec2::from_metres(x, y), 8);
        }
        assert!(set.has((0, 0)) && set.has((29, 29)));
        assert!(!set.has((-1, 0)) && !set.has((15, 15)));
    }

    #[test]
    fn areas_are_touched_or_covered() {
        let mut set = empty();
        set.add_disc(Vec2::from_metres(62, 62), 4);
        let near = Area::around(Vec2::from_metres(62, 62), (3, 3));
        let edge = Area::around(Vec2::from_metres(78, 62), (3, 3));
        let far = Area::around(Vec2::from_metres(102, 62), (3, 3));
        assert!(set.covers(near) && set.touches(near));
        assert!(!set.covers(edge) && set.touches(edge));
        assert!(!set.touches(far));
    }
}
