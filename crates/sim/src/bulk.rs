// SPDX-License-Identifier: GPL-3.0-or-later
//! Was so hoch ist, dass kein flacher Schuss darüber hinweggeht: Häuser, Gebäude und Felsen.

use std::collections::BTreeSet;

use serde::{Deserialize, Serialize};

use crate::map::{Area, CELL_SIZE, Cell, Facing, cell_at};
use crate::num::{Fx, Vec2};

/// So weit reichen Mauern und Felsen nicht an den Rand ihrer Zellen heran.
const MARGIN: Fx = Fx::ONE;
/// Kürzere Lücken zwischen zwei Stücken entstehen nur durch Rundung.
const SEAM: Fx = Fx::lit("0.25");

const SOLID: u8 = 1;
/// Zu jeder Seite einer Zelle das Bit, das dort den Rand des Hindernisses markiert
const SIDES: [(i32, i32, u8); 4] = [(-1, 0, 2), (1, 0, 4), (0, -1, 8), (0, 1, 16)];

/// Welche Zellen einer Fläche hoch bebaut sind, zeilenweise und mit dem Tor nach Süden
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Profile {
    size: (i32, i32),
    cells: Vec<bool>,
}

impl Profile {
    /// Alle Zellen sind hoch oder keine.
    pub fn uniform(size: (i32, i32), is_solid: bool) -> Self {
        Self {
            size,
            cells: vec![is_solid; (size.0 * size.1) as usize],
        }
    }

    /// `#` ist hoch, `.` ist flach. Liefert nichts, wenn die Zeilen nicht zur Größe passen.
    pub fn from_rows(size: (i32, i32), rows: &[String]) -> Option<Self> {
        let is_row = |row: &String| row.chars().count() as i32 == size.0;
        let is_known = |symbol| matches!(symbol, '#' | '.');
        let fits = rows.len() as i32 == size.1 && rows.iter().all(is_row);
        (fits && rows.iter().flat_map(|r| r.chars()).all(is_known)).then(|| Self {
            size,
            cells: rows
                .iter()
                .flat_map(|r| r.chars())
                .map(|c| c == '#')
                .collect(),
        })
    }

    /// Die hohen Zellen eines Gebäudes auf dieser Fläche, dessen Tor nach `facing` zeigt
    fn cells_on(&self, area: Area, facing: Facing) -> impl Iterator<Item = Cell> {
        let (width, depth) = self.size;
        let corner = area.cells().next().unwrap_or_default();
        let turned = move |(x, y): Cell| match facing {
            Facing::South => (x, y),
            Facing::West => (depth - 1 - y, x),
            Facing::North => (width - 1 - x, depth - 1 - y),
            Facing::East => (y, width - 1 - x),
        };
        let cells = self
            .cells
            .iter()
            .enumerate()
            .filter(|(_, is_solid)| **is_solid);
        cells.map(move |(index, _)| {
            let (x, y) = turned((index as i32 % width, index as i32 / width));
            (corner.0 + x, corner.1 + y)
        })
    }
}

/// Raster aller hohen Hindernisse einer Karte
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Bulk {
    width: i32,
    /// 0 für freie Zellen, sonst [`SOLID`] und die Ränder aus [`SIDES`]
    cells: Vec<u8>,
}

impl Bulk {
    pub fn new(width: i32, height: i32) -> Self {
        Self {
            width,
            cells: vec![0; (width * height) as usize],
        }
    }

    fn index(&self, (x, y): Cell) -> Option<usize> {
        let is_inside = (0..self.width).contains(&x) && y >= 0;
        let index = is_inside.then(|| (y * self.width + x) as usize);
        index.filter(|i| *i < self.cells.len())
    }

    fn at(&self, cell: Cell) -> u8 {
        self.index(cell).map_or(0, |i| self.cells[i])
    }

    /// Errichtet ein Hindernis aus diesen Zellen. Zu anderen daneben bleibt eine Lücke.
    pub(crate) fn raise(&mut self, cells: impl Iterator<Item = Cell>) {
        let cells: BTreeSet<Cell> = cells.collect();
        for cell in &cells {
            let is_edge = |(dx, dy, _): &&(i32, i32, u8)| {
                let beside = (cell.0 + dx, cell.1 + dy);
                !cells.contains(&beside)
            };
            let edges = SIDES.iter().filter(is_edge).map(|(_, _, bit)| bit);
            let bits = edges.fold(SOLID, |bits, bit| bits | bit);
            if let Some(index) = self.index(*cell) {
                self.cells[index] = bits;
            }
        }
    }

    /// Stellt ein Gebäude auf die Fläche.
    pub(crate) fn erect(&mut self, profile: &Profile, area: Area, facing: Facing) {
        self.raise(profile.cells_on(area, facing));
    }

    /// Räumt alles von der Fläche.
    pub(crate) fn level(&mut self, area: Area) {
        for cell in area.cells() {
            if let Some(index) = self.index(cell) {
                self.cells[index] = 0;
            }
        }
    }

    /// Steht genau hier etwas Hohes?
    pub fn is_solid(&self, pos: Vec2) -> bool {
        self.at(cell_at(pos)) != 0 && self.clip(cell_at(pos), pos, Vec2::ZERO).is_some()
    }

    /// Wo ein flacher Schuss auf dem Weg von `from` nach `to` hängen bleibt. Das Hindernis, in dem er
    /// beginnt, und das, in dem er endet, zählen nicht: Aus einem Haus schießt man heraus, und wer auf
    /// ein Gebäude zielt, trifft es.
    pub fn obstacle(&self, from: Vec2, to: Vec2) -> Option<Vec2> {
        let (first, last) = self.first_wall(from, to)?;
        (last < 1).then(|| from + (to - from) * first)
    }

    /// Wie [`Self::obstacle`], nur zählt auch das Hindernis, in dem der Weg endet.
    pub fn shadow(&self, from: Vec2, to: Vec2) -> Option<Vec2> {
        let (first, _) = self.first_wall(from, to)?;
        Some(from + (to - from) * first)
    }

    /// Zu welchem Teil des Wegs die Linie in das erste Hindernis eintritt und wo sie es verlässt. Das
    /// Hindernis, in dem sie beginnt, zählt nicht.
    fn first_wall(&self, from: Vec2, to: Vec2) -> Option<(Fx, Fx)> {
        let way = to - from;
        let length = way.length();
        if length <= 0 {
            return None;
        }
        let seam = SEAM / length;
        let mut run: Option<(Fx, Fx)> = None;
        let mut cell = cell_at(from);
        let last = cell_at(to);
        // Zu welchem Teil des Wegs die Linie den nächsten Rand der Zelle kreuzt
        let crossing = |edge: i32, from: Fx, way: Fx| {
            let edge = Fx::from_num(edge * CELL_SIZE);
            if way == 0 {
                Fx::MAX
            } else {
                (edge - from).saturating_div(way)
            }
        };
        loop {
            if self.at(cell) != 0
                && let Some((start, end)) = self.clip(cell, from, way)
            {
                run = match run {
                    Some((first, before)) if start <= before + seam => Some((first, end)),
                    Some(wall) if wall.0 > 0 => return Some(wall),
                    _ => Some((start, end)),
                };
            } else if run.is_some_and(|(first, _)| first > 0) {
                return run;
            }
            if cell == last {
                break;
            }
            let (right, down) = (way.x > 0, way.y > 0);
            let across = crossing(cell.0 + i32::from(right), from.x, way.x);
            let along = crossing(cell.1 + i32::from(down), from.y, way.y);
            // Wer in einer Richtung schon da ist, geht nur noch in der anderen weiter.
            if cell.1 == last.1 || cell.0 != last.0 && across <= along {
                cell.0 += if right { 1 } else { -1 };
            } else {
                cell.1 += if down { 1 } else { -1 };
            }
        }
        run.filter(|(first, _)| *first > 0)
    }

    /// Von welchem bis zu welchem Teil des Wegs die Linie durch das Hohe in dieser Zelle verläuft
    fn clip(&self, cell: Cell, from: Vec2, way: Vec2) -> Option<(Fx, Fx)> {
        let bits = self.at(cell);
        let margin = |bit: u8| if bits & bit != 0 { MARGIN } else { Fx::ZERO };
        let corner = Vec2::from_metres(cell.0 * CELL_SIZE, cell.1 * CELL_SIZE);
        let size = Fx::from_num(CELL_SIZE);
        let slabs = [
            (corner.x, from.x, way.x, SIDES[0].2, SIDES[1].2),
            (corner.y, from.y, way.y, SIDES[2].2, SIDES[3].2),
        ];
        let (mut start, mut end) = (Fx::ZERO, Fx::ONE);
        for (edge, from, way, before, behind) in slabs {
            let (low, high) = (edge + margin(before), edge + size - margin(behind));
            if way == 0 {
                if from < low || from > high {
                    return None;
                }
                continue;
            }
            let low = (low - from).saturating_div(way);
            let high = (high - from).saturating_div(way);
            start = start.max(low.min(high));
            end = end.min(low.max(high));
        }
        (start <= end).then_some((start, end))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn at(x: i32, y: i32) -> Vec2 {
        Vec2::from_metres(x, y)
    }

    fn house(corner: Cell) -> impl Iterator<Item = Cell> {
        let cells = (0..3).flat_map(|y| (0..3).map(move |x| (x, y)));
        cells.map(move |(x, y)| (corner.0 + x, corner.1 + y))
    }

    /// Zwei Häuser nebeneinander, von (20, 20) bis (32, 32) und von (32, 20) bis (44, 32)
    fn street() -> Bulk {
        let mut bulk = Bulk::new(30, 20);
        bulk.raise(house((5, 5)));
        bulk.raise(house((8, 5)));
        bulk
    }

    fn assert_stop(bulk: &Bulk, from: Vec2, to: Vec2, wall: Vec2) {
        let stop = bulk.obstacle(from, to).expect("nichts im Weg");
        assert!(stop.is_within(wall, Fx::lit("0.001")), "{stop:?}");
    }

    #[test]
    fn walls_stop_what_crosses_them() {
        let bulk = street();
        assert_stop(&bulk, at(4, 26), at(60, 26), at(21, 26));
        assert_stop(&bulk, at(60, 26), at(4, 26), at(43, 26));
        assert_stop(&bulk, at(26, 60), at(26, 4), at(26, 31));
        assert_eq!(bulk.obstacle(at(4, 10), at(60, 10)), None);
        // Schräg an der Ecke vorbei und mitten durch
        assert_eq!(bulk.obstacle(at(10, 22), at(24, 8)), None);
        assert!(bulk.obstacle(at(10, 40), at(50, 14)).is_some());
    }

    #[test]
    fn alleys_between_houses_are_open() {
        let bulk = street();
        assert_eq!(bulk.obstacle(at(32, 10), at(32, 50)), None);
        assert!(bulk.obstacle(at(34, 10), at(34, 50)).is_some());
        assert_eq!(bulk.obstacle(at(20, 10), at(20, 50)), None);
    }

    #[test]
    fn nothing_blocks_the_way_out_of_a_house_or_into_it() {
        let bulk = street();
        // Aus dem ersten Haus nach Westen, aber nicht durch das zweite nach Osten
        assert_eq!(bulk.obstacle(at(26, 26), at(4, 26)), None);
        assert_stop(&bulk, at(26, 26), at(60, 26), at(33, 26));
        assert_eq!(bulk.obstacle(at(4, 26), at(24, 26)), None);
        assert_stop(&bulk, at(4, 26), at(36, 26), at(21, 26));
        assert_eq!(bulk.obstacle(at(25, 25), at(27, 28)), None);
    }

    #[test]
    fn both_directions_agree() {
        let bulk = street();
        let mut rng = crate::rng::Rng::new(3);
        let mut blocked = 0;
        for _ in 0..4000 {
            let mut pick = |limit: u32| Fx::from_num(rng.below(limit * 16)) / 16;
            let (from, to) = (Vec2::new(pick(80), pick(60)), Vec2::new(pick(80), pick(60)));
            let (there, back) = (bulk.obstacle(from, to), bulk.obstacle(to, from));
            assert_eq!(there.is_some(), back.is_some(), "{from:?} {to:?}");
            blocked += u32::from(there.is_some());
        }
        assert!((400..2000).contains(&blocked), "{blocked}");
    }

    #[test]
    fn profiles_turn_with_the_gate() {
        let rows = ["##.".to_string(), "...".to_string()];
        let profile = Profile::from_rows((3, 2), &rows).unwrap();
        let on = |facing: Facing| {
            let area = Area::around(at(22, 22), facing.turn((3, 2)));
            let corner = area.cells().next().unwrap();
            let cells = profile.cells_on(area, facing);
            let mut cells: Vec<Cell> = cells.map(|c| (c.0 - corner.0, c.1 - corner.1)).collect();
            cells.sort_unstable();
            cells
        };
        assert_eq!(on(Facing::South), [(0, 0), (1, 0)]);
        assert_eq!(on(Facing::West), [(1, 0), (1, 1)]);
        assert_eq!(on(Facing::North), [(1, 1), (2, 1)]);
        assert_eq!(on(Facing::East), [(0, 1), (0, 2)]);
        assert!(Profile::from_rows((3, 1), &rows).is_none());
    }
}
