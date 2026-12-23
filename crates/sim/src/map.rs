// SPDX-License-Identifier: GPL-3.0-or-later
//! Karte als Raster, Wegfindung und Aufstellung von Gruppen.

use std::cmp::Reverse;
use std::collections::{BinaryHeap, VecDeque};

use crate::num::{Fx, Vec2};
use crate::rules::DataError;

/// Kantenlänge einer Zelle in Metern.
pub const CELL_SIZE: i32 = 4;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Terrain {
    Ground,
    Rock,
    Water,
}

type Cell = (i32, i32);

#[derive(Clone, Debug)]
pub struct Map {
    width: i32,
    height: i32,
    terrain: Vec<Terrain>,
    /// Zellen, deren Mitte ein Fahrzeug nicht erreichen darf. Um jedes Hindernis und um den
    /// Kartenrand bleibt eine Zelle frei, damit niemand mit der Kette im Felsen steht.
    blocked: Vec<bool>,
    starts: Vec<Vec2>,
}

/// Nachbarn mit Kosten, die geraden Schritte zuerst.
const NEIGHBOURS: [(i32, i32, u32); 8] = [
    (1, 0, 10),
    (-1, 0, 10),
    (0, 1, 10),
    (0, -1, 10),
    (1, 1, 14),
    (1, -1, 14),
    (-1, 1, 14),
    (-1, -1, 14),
];

impl Map {
    /// Liest eine Karte: `.` Boden, `#` Fels, `~` Wasser, `1` bis `9` Startpunkte.
    pub fn from_text(text: &str) -> Result<Self, DataError> {
        let error = |message: String| DataError(format!("Karte: {message}"));
        let rows: Vec<&str> = text.lines().filter(|l| !l.trim().is_empty()).collect();
        let height = rows.len();
        let width = rows.first().map_or(0, |r| r.chars().count());
        if !(8..=512).contains(&width) || !(8..=512).contains(&height) {
            return Err(error(format!(
                "{width}×{height} Zellen, erlaubt sind 8 bis 512"
            )));
        }

        let mut terrain = Vec::with_capacity(width * height);
        let mut starts = Vec::new();
        for (y, row) in rows.iter().enumerate() {
            if row.chars().count() != width {
                return Err(error(format!("Zeile {} hat eine andere Länge", y + 1)));
            }
            for (x, symbol) in row.chars().enumerate() {
                terrain.push(match symbol {
                    '.' => Terrain::Ground,
                    '#' => Terrain::Rock,
                    '~' => Terrain::Water,
                    '1'..='9' => {
                        starts.push((symbol, cell_centre((x as i32, y as i32))));
                        Terrain::Ground
                    }
                    _ => return Err(error(format!("unbekanntes Zeichen „{symbol}“"))),
                });
            }
        }
        starts.sort_by_key(|(symbol, _)| *symbol);
        if starts.windows(2).any(|pair| pair[0].0 == pair[1].0) {
            return Err(error("Startpunkt ist doppelt vergeben".into()));
        }

        let mut map = Self {
            width: width as i32,
            height: height as i32,
            blocked: vec![false; terrain.len()],
            terrain,
            starts: starts.into_iter().map(|(_, pos)| pos).collect(),
        };
        for y in 0..map.height {
            for x in 0..map.width {
                let free = (-1..=1).all(|dy| {
                    (-1..=1).all(|dx| map.terrain((x + dx, y + dy)) == Some(Terrain::Ground))
                });
                let index = map.index((x, y));
                map.blocked[index] = !free;
            }
        }
        Ok(map)
    }

    pub fn width(&self) -> i32 {
        self.width
    }

    pub fn height(&self) -> i32 {
        self.height
    }

    pub fn starts(&self) -> &[Vec2] {
        &self.starts
    }

    pub fn centre(&self) -> Vec2 {
        Vec2::from_metres(self.width * CELL_SIZE / 2, self.height * CELL_SIZE / 2)
    }

    pub fn terrain(&self, cell: Cell) -> Option<Terrain> {
        self.contains(cell).then(|| self.terrain[self.index(cell)])
    }

    /// Darf der Mittelpunkt eines Fahrzeugs hier stehen?
    pub fn is_open(&self, pos: Vec2) -> bool {
        self.is_open_cell(cell_at(pos))
    }

    fn contains(&self, (x, y): Cell) -> bool {
        (0..self.width).contains(&x) && (0..self.height).contains(&y)
    }

    fn index(&self, (x, y): Cell) -> usize {
        (y * self.width + x) as usize
    }

    fn is_open_cell(&self, cell: Cell) -> bool {
        self.contains(cell) && !self.blocked[self.index(cell)]
    }

    /// Nächste befahrbare Zelle, auch wenn der Punkt im Hindernis oder neben der Karte liegt.
    fn nearest_open(&self, pos: Vec2) -> Option<Cell> {
        let (x, y) = cell_at(pos);
        let cell = (x.clamp(0, self.width - 1), y.clamp(0, self.height - 1));
        if self.is_open_cell(cell) {
            return Some(cell);
        }
        let centre = cell_centre(cell);
        (0..self.height)
            .flat_map(|y| (0..self.width).map(move |x| (x, y)))
            .filter(|c| self.is_open_cell(*c))
            .min_by_key(|c| ((cell_centre(*c) - centre).length_sq_raw(), c.1, c.0))
    }

    /// Weg von `from` nach `to` als Wegpunkte in umgekehrter Reihenfolge, der nächste steht also
    /// am Ende. Ist das Ziel nicht erreichbar, endet der Weg so nah wie möglich davor.
    pub fn find_path(&self, from: Vec2, to: Vec2) -> Vec<Vec2> {
        let (Some(start), Some(goal)) = (self.nearest_open(from), self.nearest_open(to)) else {
            return Vec::new();
        };
        let cells = self.search(start, goal);
        let reached = cells[0] == goal;

        let mut points: Vec<Vec2> = cells.into_iter().map(cell_centre).collect();
        if reached && self.is_open(to) {
            points[0] = to;
        }
        let first = points.len() - 1;
        points[first] = from;
        self.straighten(&points)
    }

    /// A* über das Raster. Liefert die Zellen vom Ziel zurück zum Start.
    fn search(&self, start: Cell, goal: Cell) -> Vec<Cell> {
        const UNSEEN: u32 = u32::MAX;
        let estimate = |(x, y): Cell| {
            let (dx, dy) = ((x - goal.0).unsigned_abs(), (y - goal.1).unsigned_abs());
            10 * dx.max(dy) + 4 * dx.min(dy)
        };
        let mut cost = vec![UNSEEN; self.terrain.len()];
        let mut parent = vec![start; self.terrain.len()];
        // Der Zellindex am Ende macht die Reihenfolge bei Gleichstand eindeutig.
        let mut open = BinaryHeap::new();
        let mut best = (estimate(start), start);
        cost[self.index(start)] = 0;
        open.push(Reverse((
            estimate(start),
            estimate(start),
            self.index(start),
        )));

        while let Some(Reverse((total, remaining, index))) = open.pop() {
            let cell = (index as i32 % self.width, index as i32 / self.width);
            if total > cost[index] + remaining {
                continue;
            }
            if remaining < best.0 {
                best = (remaining, cell);
            }
            if cell == goal {
                break;
            }
            for (dx, dy, step) in NEIGHBOURS {
                let next = (cell.0 + dx, cell.1 + dy);
                // Schräg nur, wenn beide angrenzenden Zellen frei sind.
                if !self.is_open_cell(next)
                    || !self.is_open_cell((cell.0 + dx, cell.1))
                    || !self.is_open_cell((cell.0, cell.1 + dy))
                {
                    continue;
                }
                let next_index = self.index(next);
                let next_cost = cost[index] + step;
                if next_cost < cost[next_index] {
                    cost[next_index] = next_cost;
                    parent[next_index] = cell;
                    let h = estimate(next);
                    open.push(Reverse((next_cost + h, h, next_index)));
                }
            }
        }

        let mut cells = vec![best.1];
        let mut cell = best.1;
        while cell != start {
            cell = parent[self.index(cell)];
            cells.push(cell);
        }
        cells
    }

    /// Entfernt Zwischenpunkte, die sich auf gerader Linie überspringen lassen.
    fn straighten(&self, points: &[Vec2]) -> Vec<Vec2> {
        let mut result = Vec::new();
        let mut anchor = points.len() - 1;
        while anchor > 0 {
            let mut next = anchor - 1;
            while next > 0 && self.is_clear(points[anchor], points[next - 1]) {
                next -= 1;
            }
            result.push(points[next]);
            anchor = next;
        }
        if result.is_empty() {
            result.push(points[0]);
        }
        result.reverse();
        result
    }

    /// Ist die gerade Strecke befahrbar? Geprüft wird alle halbe Meter.
    fn is_clear(&self, from: Vec2, to: Vec2) -> bool {
        let delta = to - from;
        let steps = (delta.length() * 2).to_num::<i32>() + 1;
        let step = delta / Fx::from_num(steps);
        (1..=steps).all(|i| self.is_open(from + step * Fx::from_num(i)))
    }

    /// Standplätze für `count` Fahrzeuge rund um einen Punkt, alle von dort aus erreichbar.
    pub fn formation(&self, around: Vec2, count: usize) -> Vec<Vec2> {
        let Some(centre) = self.nearest_open(around) else {
            return Vec::new();
        };
        let mut slots = Vec::with_capacity(count);
        let mut seen = vec![false; self.terrain.len()];
        let mut queue = VecDeque::from([centre]);
        seen[self.index(centre)] = true;
        while let Some(cell) = queue.pop_front() {
            if slots.len() == count {
                break;
            }
            // Jede zweite Zelle in beiden Richtungen ergibt acht Meter Abstand.
            if (cell.0 - centre.0) % 2 == 0 && (cell.1 - centre.1) % 2 == 0 {
                slots.push(cell_centre(cell));
            }
            for (dx, dy, _) in NEIGHBOURS {
                let next = (cell.0 + dx, cell.1 + dy);
                if self.is_open_cell(next) && !seen[self.index(next)] {
                    seen[self.index(next)] = true;
                    queue.push_back(next);
                }
            }
        }
        slots
    }
}

fn cell_at(pos: Vec2) -> Cell {
    let cell = |v: Fx| v.to_num::<i32>().div_euclid(CELL_SIZE);
    (cell(pos.x.floor()), cell(pos.y.floor()))
}

fn cell_centre((x, y): Cell) -> Vec2 {
    let centre = |v: i32| v * CELL_SIZE + CELL_SIZE / 2;
    Vec2::from_metres(centre(x), centre(y))
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Zwei Kammern, verbunden durch eine Lücke unten.
    const WALL: &str = "\
        ................\n\
        .1.....#.....2..\n\
        .......#........\n\
        .......#........\n\
        .......#........\n\
        .......#........\n\
        ................\n\
        ................\n\
        ................\n\
        ................\n";

    #[test]
    fn path_leads_around_the_wall() {
        let map = Map::from_text(WALL).unwrap();
        let (from, to) = (map.starts()[0], map.starts()[1]);
        let mut path = map.find_path(from, to);
        assert_eq!(path[0], to);
        assert!(path.len() > 1, "die Mauer erzwingt einen Umweg");
        path.push(from);
        for leg in path.windows(2) {
            assert!(map.is_clear(leg[1], leg[0]));
        }
    }

    #[test]
    fn straight_path_has_a_single_waypoint() {
        let map = Map::from_text(WALL).unwrap();
        let to = Vec2::from_metres(15, 30);
        assert_eq!(map.find_path(Vec2::from_metres(9, 9), to), [to]);
    }

    #[test]
    fn unreachable_goal_ends_as_close_as_possible() {
        let closed = WALL.replace("................\n", ".......#........\n");
        let map = Map::from_text(&closed).unwrap();
        let from = map.starts()[0];
        let end = map.find_path(from, map.starts()[1])[0];
        assert!(map.is_open(end));
        assert!(end.x < 28 && end.x > from.x);
    }

    #[test]
    fn goal_inside_an_obstacle_moves_to_open_ground() {
        let map = Map::from_text(WALL).unwrap();
        let end = map.find_path(map.starts()[0], Vec2::from_metres(30, 10))[0];
        assert!(map.is_open(end));
    }

    #[test]
    fn formation_slots_are_distinct_and_open() {
        let map = Map::from_text(WALL).unwrap();
        let slots = map.formation(map.starts()[0], 6);
        assert_eq!(slots.len(), 6);
        for (i, slot) in slots.iter().enumerate() {
            assert!(map.is_open(*slot));
            assert!(!slots[..i].contains(slot));
        }
    }

    #[test]
    fn broken_maps_are_rejected() {
        assert!(Map::from_text("....\n....").is_err());
        assert!(Map::from_text(&WALL.replace('2', "1")).is_err());
        assert!(Map::from_text(&WALL.replace('2', "?")).is_err());
        assert!(Map::from_text(&WALL.replace("#.....2..", "#.....2.")).is_err());
    }
}
