// SPDX-License-Identifier: GPL-3.0-or-later
//! Karte als Raster, Wegfindung und Aufstellung von Gruppen.

use std::cmp::Reverse;
use std::collections::{BinaryHeap, VecDeque};

use serde::{Deserialize, Serialize};

use crate::bulk::{Bulk, Profile};
use crate::cells::CellSet;
use crate::num::{Angle, Fx, Vec2};
use crate::rules::{DataError, HouseType};
use crate::world::PlayerId;

/// Kantenlänge einer Zelle in Metern.
pub const CELL_SIZE: i32 = 4;
/// So weit müssen Parkplätze auseinanderliegen.
pub const PARKING_DISTANCE: Fx = Fx::const_from_int(7);
/// Kantenlänge eines Grundstücks in Zellen
const LOT: i32 = 3;
/// Abstand zweier Trupps im selben Graben, knapp unter zwei Zellen.
const TRENCH_SPACING: Fx = Fx::lit("7.9");
/// So viele freie Zellen braucht eine Fahrspur: eine zum Fahren und auf jeder Seite eine Zelle
/// Abstand.
pub const CLEARANCE: i32 = 3;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Deserialize, Serialize)]
pub enum Terrain {
    Ground,
    Rock,
    Water,
    /// Befahrbar. Wer dort baut, muss erst roden.
    Forest,
    Hill,
    Road,
    /// Loser Sand, tiefer Schnee oder Schlamm.
    Soft,
    /// Häuser und Gärten. Wo ein Haus steht, sagt [`Map::lots`], dazwischen fährt man hindurch.
    Town,
    /// Schützengraben. Er kommt auf der Karte nicht vor, sondern liegt über dem übrigen Boden, siehe
    /// [`Map::has_trench`].
    Trench,
}

impl Terrain {
    pub const COUNT: usize = 9;

    /// Alle Zeichen, aus denen eine Karte besteht, außer Lagern, Startpunkten und zivilen Gebäuden.
    /// Auf `h`, `H`, `R` und `T` stehen die Häuser aus [`crate::Rules::houses`], siehe [`Map::lots`]. `g`
    /// sind Gleise, `P` ist ein Parkplatz.
    fn from_symbol(symbol: char) -> Option<Self> {
        Some(match symbol {
            '.' | 'g' => Self::Ground,
            '#' => Self::Rock,
            '~' => Self::Water,
            'f' => Self::Forest,
            '^' => Self::Hill,
            '=' | 'P' => Self::Road,
            ':' => Self::Soft,
            'h' | 'H' | 'R' | 'T' => Self::Town,
            _ => return None,
        })
    }

    pub(crate) fn is_passable(self) -> bool {
        !matches!(self, Self::Rock | Self::Water)
    }
}

/// Wer unterwegs ist. Panzersperren halten nur Fahrzeuge auf.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Gait {
    /// Auf Rädern. Dem steht am meisten im Weg, deshalb gilt es auch für gemischte Gruppen.
    #[default]
    Driving,
    /// Auf Ketten, notfalls durch dünne Mauern hindurch
    Crushing,
    /// Zu Fuß, auch zwischen den Häusern
    Walking,
}

impl Gait {
    const ALL: [Self; 3] = [Self::Driving, Self::Crushing, Self::Walking];

    /// Wie sie sich fortbewegt, solange ihr Weg nicht durch eine Wand führt
    pub(crate) fn sparing(self) -> Self {
        match self {
            Self::Crushing => Self::Driving,
            other => other,
        }
    }
}

/// Woraus ein Haus besteht, das Fahrzeugen im Weg steht.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum Wall {
    /// Ketten brechen hindurch.
    Thin,
    Solid,
}

/// Was es kostet, eine Zelle weit über jede Art von Boden zu fahren. Je langsamer, desto teurer.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Costs {
    by_terrain: [u32; Terrain::COUNT],
    pub gait: Gait,
    /// Ein Bit für den Spieler, dessen Wissen über Minen zählt
    party: u8,
}

impl Costs {
    const NORMAL: u32 = 10;
    /// Zuschlag für eine Zelle voller Minen: Dafür lohnt ein Umweg von 120 Metern.
    const DANGER: u32 = 300;
    /// Zuschlag für eine Zelle mit einem Haus. Es einzudrücken dauert so lange wie ein Umweg von fünfzig Metern.
    const BREAKING: u32 = 40;
    /// Trupps gehen lieber durch einen Graben als daneben her.
    const COVERED: u32 = 6;
    /// Überall gleich schnell
    pub const PLAIN: Self = Self {
        by_terrain: [Self::NORMAL; Terrain::COUNT],
        gait: Gait::Driving,
        party: 0,
    };

    /// Macht einen Bogen um alle Minen, die dieser Spieler kennt.
    pub(crate) fn avoiding(self, player: PlayerId) -> Self {
        let party = match self.gait {
            Gait::Driving | Gait::Crushing => 1 << player.0.min(7),
            Gait::Walking => 0,
        };
        Self { party, ..self }
    }

    /// `paces` ist das Tempo in Prozent in der Reihenfolge von [`Terrain`].
    pub fn from_paces(paces: [i32; Terrain::COUNT], gait: Gait) -> Self {
        let mut by_terrain = paces.map(|pace| {
            let pace = pace.max(1).unsigned_abs();
            ((Self::NORMAL * 100 + pace / 2) / pace).max(1)
        });
        if gait == Gait::Walking {
            by_terrain[Terrain::Trench as usize] = Self::COVERED;
        }
        Self {
            by_terrain,
            gait,
            party: 0,
        }
    }

    fn of(&self, terrain: Terrain) -> u32 {
        self.by_terrain[terrain as usize]
    }

    fn lowest(&self) -> u32 {
        self.by_terrain.into_iter().min().unwrap_or(Self::NORMAL)
    }
}

pub(crate) type Cell = (i32, i32);

/// Himmelsrichtung, in die das Tor eines Gebäudes zeigt. Süden ist auf der Karte unten.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum Facing {
    #[default]
    South,
    West,
    North,
    East,
}

impl Facing {
    /// Der Reihe nach, wie sie sich beim Drehen im Uhrzeigersinn ergeben.
    pub const ALL: [Self; 4] = [Self::South, Self::West, Self::North, Self::East];

    /// Richtung, in die `way` ungefähr zeigt, entweder nach Osten und Westen oder nach Norden und Süden
    pub fn towards(way: Vec2, is_sideways: bool) -> Self {
        match (is_sideways, way.x < 0, way.y < 0) {
            (true, true, _) => Self::West,
            (true, false, _) => Self::East,
            (false, _, true) => Self::North,
            (false, _, false) => Self::South,
        }
    }

    pub fn angle(self) -> Angle {
        Angle::from_degrees(match self {
            Self::South => 90,
            Self::West => 180,
            Self::North => 270,
            Self::East => 0,
        })
    }

    pub fn direction(self) -> Vec2 {
        let (x, y) = self.step();
        Vec2::from_metres(x, y)
    }

    fn step(self) -> Cell {
        match self {
            Self::South => (0, 1),
            Self::West => (-1, 0),
            Self::North => (0, -1),
            Self::East => (1, 0),
        }
    }

    /// Breite und Tiefe eines Gebäudes auf der Karte, wenn sein Tor hierhin zeigt.
    pub fn turn(self, (width, depth): (i32, i32)) -> (i32, i32) {
        match self {
            Self::South | Self::North => (width, depth),
            Self::West | Self::East => (depth, width),
        }
    }
}

/// Rechteck aus ganzen Zellen, `max` gehört nicht mehr dazu.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Area {
    min: Cell,
    max: Cell,
}

impl Area {
    /// Fläche der angegebenen Größe, deren Mitte so nah wie möglich an `centre` liegt.
    pub fn around(centre: Vec2, (width, height): (i32, i32)) -> Self {
        // Gerade Größen haben ihre Mitte auf einer Zellgrenze, ungerade in einer Zelle.
        let half = Vec2::from_metres(width * CELL_SIZE / 2, height * CELL_SIZE / 2);
        let round = Vec2::from_metres(CELL_SIZE / 2, CELL_SIZE / 2);
        let min = cell_at(centre - half + round);
        Self {
            min,
            max: (min.0 + width, min.1 + height),
        }
    }

    pub(crate) fn cell(cell: Cell) -> Self {
        Self {
            min: cell,
            max: (cell.0 + 1, cell.1 + 1),
        }
    }

    /// Nach allen Seiten um `cells` Zellen vergrößert.
    pub fn grown(self, cells: i32) -> Self {
        Self {
            min: (self.min.0 - cells, self.min.1 - cells),
            max: (self.max.0 + cells, self.max.1 + cells),
        }
    }

    /// Streifen von `depth` Zellen vor der Seite, die nach `facing` zeigt.
    pub(crate) fn front(self, facing: Facing, depth: i32) -> Self {
        let (Self { min, max }, start, end) = (self, self.min, self.max);
        match facing {
            Facing::South => Self {
                min: (start.0, max.1),
                max: (end.0, max.1 + depth),
            },
            Facing::North => Self {
                min: (start.0, min.1 - depth),
                max: (end.0, min.1),
            },
            Facing::East => Self {
                min: (max.0, start.1),
                max: (max.0 + depth, end.1),
            },
            Facing::West => Self {
                min: (min.0 - depth, start.1),
                max: (min.0, end.1),
            },
        }
    }

    /// Die äußersten Zellen der Fläche im Kreis herum, jede grenzt an die nächste.
    pub(crate) fn rim(self) -> impl Iterator<Item = Cell> {
        let (left, top) = self.min;
        let (right, bottom) = (self.max.0 - 1, self.max.1 - 1);
        let along_top = (left..right).map(move |x| (x, top));
        let down = (top..bottom).map(move |y| (right, y));
        let along_bottom = (left + 1..=right).rev().map(move |x| (x, bottom));
        let up = (top + 1..=bottom).rev().map(move |y| (left, y));
        along_top.chain(down).chain(along_bottom).chain(up)
    }

    pub fn centre(self) -> Vec2 {
        (cell_corner(self.min) + cell_corner(self.max)) / Fx::from_num(2)
    }

    /// Breite und Tiefe in Metern.
    pub fn size(self) -> Vec2 {
        cell_corner(self.max) - cell_corner(self.min)
    }

    pub fn contains(self, pos: Vec2) -> bool {
        self.contains_cell(cell_at(pos))
    }

    pub(crate) fn contains_cell(self, cell: Cell) -> bool {
        self.distance_to_cell(cell) == (0, 0)
    }

    pub fn overlaps(self, other: Self) -> bool {
        self.min.0 < other.max.0
            && other.min.0 < self.max.0
            && self.min.1 < other.max.1
            && other.min.1 < self.max.1
    }

    pub fn nearest_point(self, to: Vec2) -> Vec2 {
        self.nearest_point_inside(to, Fx::ZERO)
    }

    /// Nächster Punkt, der mindestens `depth` Meter vom Rand entfernt in der Fläche liegt.
    pub fn nearest_point_inside(self, to: Vec2, depth: Fx) -> Vec2 {
        let inset = Vec2::new(depth, depth);
        let (min, max) = (cell_corner(self.min) + inset, cell_corner(self.max) - inset);
        Vec2::new(to.x.clamp(min.x, max.x), to.y.clamp(min.y, max.y))
    }

    pub fn is_within(self, pos: Vec2, range: Fx) -> bool {
        self.nearest_point(pos).is_within(pos, range)
    }

    pub(crate) fn cells(self) -> impl Iterator<Item = Cell> {
        (self.min.1..self.max.1).flat_map(move |y| (self.min.0..self.max.0).map(move |x| (x, y)))
    }

    /// Abstand einer Zelle in Spalten und Zeilen, innerhalb der Fläche null.
    fn distance_to_cell(self, (x, y): Cell) -> (i32, i32) {
        let outside = |v: i32, min: i32, max: i32| (min - v).max(v - max + 1).max(0);
        (
            outside(x, self.min.0, self.max.0),
            outside(y, self.min.1, self.max.1),
        )
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Map {
    width: i32,
    height: i32,
    terrain: Vec<Terrain>,
    /// Zellen, auf denen ein Gebäude oder Nachschublager steht, und wohin dessen Tor zeigt.
    occupied: Vec<Option<Facing>>,
    /// Zellen mit einer Panzersperre
    barred: Vec<bool>,
    /// Zellen mit einem Graben
    trenches: Vec<bool>,
    /// Zellen, auf denen Wald stand, bis ihn jemand rodete
    clearings: Vec<Cell>,
    /// Zellen mit Minen: ein Bit je Spieler, der sie fürchten muss und davon weiß
    dangers: Vec<u8>,
    /// Zellen mit einem Haus. Es steht mitten auf seinem Grundstück, darum bleibt rundherum keine Zelle
    /// frei.
    walls: Vec<Option<Wall>>,
    /// Was flache Schüsse aufhält
    bulk: Bulk,
    /// Zellen, deren Mitte niemand erreichen darf, der sich so fortbewegt, in der Reihenfolge von
    /// [`Gait`]. Um jedes Hindernis und um den Kartenrand bleibt eine Zelle frei, damit niemand mit der
    /// Kette im Felsen steht.
    blocked: [Vec<bool>; 3],
    starts: Vec<Vec2>,
    depots: Vec<(Vec2, Facing)>,
    oil_fields: Vec<Vec2>,
    /// Zivile Gebäude mit ihrem Buchstaben
    landmarks: Vec<(char, Vec2)>,
    /// Häuser mit ihrem Zeichen
    lots: Vec<(char, Area)>,
}

/// So viel teurer darf ein gerades Stück Weg sein als das eckige aus der Suche.
const DETOUR: Fx = Fx::lit("1.03");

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
    /// Liest eine Karte: `.` Boden, `#` Fels, `~` Wasser, `f` Wald, `^` Hügel, `=` Straße, `:`
    /// weicher Boden, `$` Nachschublager, `o` Ölfeld, `1` bis `9` Startpunkte, dazu die Zeichen einer
    /// Ortschaft aus [`Terrain`]. Jeder andere große Buchstabe ist die Mitte eines zivilen Gebäudes
    /// aus [`crate::Rules::landmarks`]. Zeilen, die mit `!` beginnen, beschreiben die Karte nur für die
    /// Anzeige.
    pub fn from_text(text: &str) -> Result<Self, DataError> {
        let error = |message: String| DataError(format!("Karte: {message}"));
        let is_row = |line: &&str| !line.trim().is_empty() && !line.starts_with('!');
        let rows: Vec<&str> = text.lines().filter(is_row).collect();
        let height = rows.len();
        let width = rows.first().map_or(0, |r| r.chars().count());
        if !(8..=512).contains(&width) || !(8..=512).contains(&height) {
            return Err(error(format!(
                "{width}×{height} Zellen, erlaubt sind 8 bis 512"
            )));
        }

        let mut terrain = Vec::with_capacity(width * height);
        let mut starts = Vec::new();
        let mut depots = Vec::new();
        let mut oil_fields = Vec::new();
        let mut landmarks = Vec::new();
        for (y, row) in rows.iter().enumerate() {
            if row.chars().count() != width {
                return Err(error(format!("Zeile {} hat eine andere Länge", y + 1)));
            }
            for (x, symbol) in row.chars().enumerate() {
                terrain.push(match symbol {
                    '$' | '%' => {
                        let facing = if symbol == '$' {
                            Facing::South
                        } else {
                            Facing::East
                        };
                        depots.push((cell_centre((x as i32, y as i32)), facing));
                        Terrain::Ground
                    }
                    'o' => {
                        oil_fields.push(cell_centre((x as i32, y as i32)));
                        Terrain::Ground
                    }
                    '1'..='9' => {
                        starts.push((symbol, cell_centre((x as i32, y as i32))));
                        Terrain::Ground
                    }
                    _ => match Terrain::from_symbol(symbol) {
                        Some(terrain) => terrain,
                        None if symbol.is_ascii_uppercase() => {
                            landmarks.push((symbol, cell_centre((x as i32, y as i32))));
                            Terrain::Ground
                        }
                        None => return Err(error(format!("unbekanntes Zeichen „{symbol}“"))),
                    },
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
            occupied: vec![None; terrain.len()],
            barred: vec![false; terrain.len()],
            trenches: vec![false; terrain.len()],
            clearings: Vec::new(),
            dangers: vec![0; terrain.len()],
            walls: vec![None; terrain.len()],
            bulk: Bulk::new(width as i32, height as i32),
            blocked: Gait::ALL.map(|_| vec![false; terrain.len()]),
            terrain,
            starts: starts.into_iter().map(|(_, pos)| pos).collect(),
            depots,
            oil_fields,
            landmarks,
            lots: find_lots(&rows),
        };
        map.update_blocked(map.area());
        map.raise_rocks();
        Ok(map)
    }

    /// Die ganze Karte. Ihre Zellen folgen aufeinander wie in [`Self::index`].
    pub(crate) fn area(&self) -> Area {
        Area {
            min: (0, 0),
            max: (self.width, self.height),
        }
    }

    /// Belegt die Fläche mit einem Gebäude, dessen Tor nach `facing` zeigt.
    pub fn occupy(&mut self, area: Area, facing: Facing) {
        self.set_occupied(area, Some(facing));
    }

    /// Gibt die Fläche wieder frei.
    pub fn vacate(&mut self, area: Area) {
        self.set_occupied(area, None);
        self.bulk.level(area);
    }

    /// Von jetzt an hält das Gebäude auf dieser Fläche Schüsse auf.
    pub(crate) fn erect(&mut self, profile: &Profile, area: Area, facing: Facing) {
        self.bulk.erect(profile, area, facing);
    }

    /// Was auf dieser Fläche steht, ist nur noch flach.
    pub(crate) fn level(&mut self, area: Area) {
        self.bulk.level(area);
    }

    /// Wo ein flacher Schuss hängen bleibt, siehe [`Bulk::obstacle`]
    pub fn obstacle(&self, from: Vec2, to: Vec2) -> Option<Vec2> {
        self.bulk.obstacle(from, to)
    }

    /// Wie [`Self::obstacle`], auch wenn der Weg erst in einem Hindernis endet
    pub(crate) fn shadow(&self, from: Vec2, to: Vec2) -> Option<Vec2> {
        self.bulk.shadow(from, to)
    }

    /// Ist hier eine Mauer oder ein hoher Fels?
    pub fn is_walled(&self, pos: Vec2) -> bool {
        self.bulk.is_solid(pos)
    }

    /// Nur mitten in einer Gruppe von Felsen liegen hohe Brocken, am Rand sind es niedrige Steine.
    fn raise_rocks(&mut self) {
        let is_rock = |cell: Cell| self.contains(cell) && self.terrain_of(cell) == Terrain::Rock;
        let is_high = |cell: &Cell| {
            let beside = NEIGHBOURS[..4].iter();
            let beside = beside.filter(|(dx, dy, _)| is_rock((cell.0 + dx, cell.1 + dy)));
            is_rock(*cell) && beside.count() >= 2
        };
        let high: Vec<Cell> = self.area().cells().filter(is_high).collect();
        self.bulk.raise(high.into_iter());
    }

    fn set_occupied(&mut self, area: Area, occupied: Option<Facing>) {
        for cell in area.cells() {
            if self.contains(cell) {
                let index = self.index(cell);
                self.occupied[index] = occupied;
            }
        }
        self.update_blocked(area.grown(1));
    }

    fn update_blocked(&mut self, area: Area) {
        for cell in area.cells() {
            if self.contains(cell) {
                let index = self.index(cell);
                let around = || Area::cell(cell).grown(1).cells();
                let is_barred = |c: Cell| self.contains(c) && self.barred[self.index(c)];
                let blocked = !around().all(|c| self.is_free(c));
                let drives = !blocked && !around().any(is_barred);
                let wall = self.walls[index];
                self.blocked[Gait::Driving as usize][index] = !drives || wall.is_some();
                self.blocked[Gait::Crushing as usize][index] = !drives || wall == Some(Wall::Solid);
                self.blocked[Gait::Walking as usize][index] = blocked;
            }
        }
    }

    /// Stellt eine Panzersperre auf die Fläche oder räumt sie weg.
    pub(crate) fn set_barred(&mut self, area: Area, barred: bool) {
        for cell in area
            .cells()
            .filter(|c| self.contains(*c))
            .collect::<Vec<_>>()
        {
            let index = self.index(cell);
            self.barred[index] = barred;
        }
        self.update_blocked(area.grown(1));
    }

    /// Fällt den Wald auf dieser Zelle.
    pub(crate) fn clear_forest(&mut self, cell: Cell) {
        if self.terrain_of(cell) == Terrain::Forest {
            let index = self.index(cell);
            self.terrain[index] = Terrain::Ground;
            self.clearings.push(cell);
        }
    }

    pub(crate) fn clearings(&self) -> &[Cell] {
        &self.clearings
    }

    /// Stellt ein Haus auf die Fläche oder räumt es weg.
    pub(crate) fn set_walls(&mut self, area: Area, wall: Option<Wall>) {
        for cell in area.cells() {
            let index = self.index(cell);
            self.walls[index] = wall;
        }
        if wall.is_some() {
            self.bulk.raise(area.cells());
        } else {
            self.bulk.level(area);
        }
        self.update_blocked(area);
    }

    /// Stellt auf jedes Grundstück sein Haus. Ohne diesen Schritt sind Ortschaften nur Boden.
    pub fn build_houses(&mut self, houses: &[HouseType]) -> Result<(), DataError> {
        for (symbol, area) in self.lots.clone() {
            let house = houses.iter().find(|h| h.symbol == symbol);
            let house = house.ok_or_else(|| {
                DataError(format!("houses.ron: kein Haus für das Zeichen „{symbol}“"))
            })?;
            self.set_walls(area, Some(house.wall));
        }
        Ok(())
    }

    /// Mauern des Hauses, das hier steht
    pub(crate) fn walls_at(&self, pos: Vec2) -> Option<Wall> {
        self.walls_in(cell_at(pos))
    }

    pub(crate) fn walls_in(&self, cell: Cell) -> Option<Wall> {
        self.walls[self.contains(cell).then(|| self.index(cell))?]
    }

    /// Ersetzt alle Gräben durch die auf diesen Zellen.
    pub(crate) fn set_trenches(&mut self, cells: impl Iterator<Item = Cell>) {
        self.trenches.fill(false);
        for cell in cells {
            if self.contains(cell) {
                let index = self.index(cell);
                self.trenches[index] = true;
            }
        }
    }

    /// Ersetzt alle bekannten Minenfelder.
    pub(crate) fn set_dangers(&mut self, fields: impl Iterator<Item = (Area, u8)>) {
        self.dangers.fill(0);
        for (area, parties) in fields {
            for cell in area
                .cells()
                .filter(|c| self.contains(*c))
                .collect::<Vec<_>>()
            {
                let index = self.index(cell);
                self.dangers[index] |= parties;
            }
        }
    }

    /// Verläuft hier ein fertiger Schützengraben?
    pub fn has_trench(&self, pos: Vec2) -> bool {
        self.has_trench_in(cell_at(pos))
    }

    pub(crate) fn has_trench_in(&self, cell: Cell) -> bool {
        self.contains(cell) && self.trenches[self.index(cell)]
    }

    /// Begehbare Stelle eines Grabens, der bis an dieses Gebäude reicht, möglichst nahe bei `to`
    pub(crate) fn trench_beside(&self, area: Area, to: Vec2) -> Option<Vec2> {
        let cells = area.grown(2).cells();
        let trench =
            cells.filter(|c| self.has_trench_in(*c) && self.is_open_cell(*c, Gait::Walking));
        let nearest = trench.min_by_key(|c| ((cell_centre(*c) - to).length_sq_raw(), *c));
        nearest.map(cell_centre)
    }

    /// Plätze für `count` Trupps in dem Graben, der durch diesen Ort verläuft, von dort aus nach außen.
    pub(crate) fn trench_formation(&self, around: Vec2, count: usize) -> Vec<Vec2> {
        let start = cell_at(around);
        let mut found = if self.has_trench_in(start) {
            vec![start]
        } else {
            Vec::new()
        };
        let mut next = 0;
        while let Some((x, y)) = found.get(next).copied() {
            next += 1;
            for (dx, dy, _) in NEIGHBOURS {
                let cell = (x + dx, y + dy);
                let is_new = self.has_trench_in(cell) && !found.contains(&cell);
                if is_new && self.is_open_cell(cell, Gait::Walking) {
                    found.push(cell);
                }
            }
        }
        let mut slots: Vec<Vec2> = Vec::new();
        for cell in found.into_iter().map(cell_centre) {
            if slots.len() < count && !slots.iter().any(|s| s.is_within(cell, TRENCH_SPACING)) {
                slots.push(cell);
            }
        }
        slots
    }

    /// Art des Bodens. Neben der Karte ist alles Fels.
    pub fn terrain_at(&self, pos: Vec2) -> Terrain {
        self.terrain_of(cell_at(pos))
    }

    pub(crate) fn terrain_of(&self, cell: Cell) -> Terrain {
        if self.contains(cell) {
            self.terrain[self.index(cell)]
        } else {
            Terrain::Rock
        }
    }

    /// Befahrbarer Boden ohne Gebäude?
    fn is_free(&self, cell: Cell) -> bool {
        self.contains(cell)
            && self.terrain[self.index(cell)].is_passable()
            && !self.is_occupied(cell)
    }

    /// Ist rund um die Fläche Platz für eine Fahrspur und auf ihr selbst kein Wald? Das gilt für
    /// alles, was zu Beginn auf der Karte steht. Spieler dürfen enger bauen, siehe `World::placement`.
    pub fn is_buildable(&self, area: Area) -> bool {
        let mut cells = area.grown(CLEARANCE).cells();
        cells.all(|c| self.is_free(c))
            && area.cells().all(|c| self.terrain_of(c) != Terrain::Forest)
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

    /// Mittelpunkte der Nachschublager.
    pub fn depots(&self) -> &[(Vec2, Facing)] {
        &self.depots
    }

    /// Mittelpunkte der Ölfelder.
    pub fn oil_fields(&self) -> &[Vec2] {
        &self.oil_fields
    }

    /// Zivile Gebäude: ihr Buchstabe und ihre Mitte
    pub fn landmarks(&self) -> &[(char, Vec2)] {
        &self.landmarks
    }

    /// Häuser: ihr Zeichen und ihr Grundstück
    pub fn lots(&self) -> &[(char, Area)] {
        &self.lots
    }

    pub fn centre(&self) -> Vec2 {
        Vec2::from_metres(self.width * CELL_SIZE / 2, self.height * CELL_SIZE / 2)
    }

    /// Nächster Punkt auf der Karte, eine Zelle vom Rand entfernt.
    pub fn clamp(&self, pos: Vec2) -> Vec2 {
        let margin = Fx::from_num(CELL_SIZE);
        self.area().nearest_point_inside(pos, margin)
    }

    pub fn is_inside(&self, pos: Vec2) -> bool {
        self.contains(cell_at(pos))
    }

    /// Darf der Mittelpunkt eines Fahrzeugs hier stehen?
    pub fn is_open(&self, pos: Vec2) -> bool {
        self.is_open_for(pos, Gait::Driving)
    }

    /// Wie [`Self::is_open`], auch für Trupps
    pub fn is_open_for(&self, pos: Vec2, gait: Gait) -> bool {
        self.is_open_cell(cell_at(pos), gait)
    }

    pub(crate) fn contains(&self, (x, y): Cell) -> bool {
        (0..self.width).contains(&x) && (0..self.height).contains(&y)
    }

    pub(crate) fn index(&self, (x, y): Cell) -> usize {
        (y * self.width + x) as usize
    }

    fn is_open_cell(&self, cell: Cell, gait: Gait) -> bool {
        self.contains(cell) && !self.blocked[gait as usize][self.index(cell)]
    }

    /// Was es kostet, diese Zelle zu durchqueren
    fn cost_of(&self, index: usize, costs: &Costs) -> u32 {
        let terrain = if self.trenches[index] {
            Terrain::Trench
        } else {
            self.terrain[index]
        };
        let danger = if self.dangers[index] & costs.party == 0 {
            0
        } else {
            Costs::DANGER
        };
        let is_in_the_way = costs.gait == Gait::Crushing && self.walls[index].is_some();
        costs.of(terrain) + danger + if is_in_the_way { Costs::BREAKING } else { 0 }
    }

    /// Nächste befahrbare Zelle, auch wenn der Punkt im Hindernis oder neben der Karte liegt.
    fn nearest_open(&self, pos: Vec2, gait: Gait) -> Option<Cell> {
        let (x, y) = cell_at(pos);
        let cell = (x.clamp(0, self.width - 1), y.clamp(0, self.height - 1));
        if self.is_open_cell(cell, gait) {
            return Some(cell);
        }
        let centre = cell_centre(cell);
        let sign = if cell.1 * 2 >= self.height { -1 } else { 1 };
        (0..self.height)
            .flat_map(|y| (0..self.width).map(move |x| (x, y)))
            .filter(|c| self.is_open_cell(*c, gait))
            .min_by_key(|c| {
                (
                    (cell_centre(*c) - centre).length_sq_raw(),
                    sign * c.1,
                    sign * c.0,
                )
            })
    }

    /// Wo ein Weg beginnt. Aus einem Gebäude geht es immer durch das Tor.
    fn way_out(&self, from: Vec2, gait: Gait) -> Option<Cell> {
        let gate = self.gate(cell_at(from), gait);
        gate.or_else(|| self.nearest_open(from, gait))
    }

    /// Erste befahrbare Zelle vor dem Tor des Gebäudes, das auf dieser Zelle steht.
    fn gate(&self, inside: Cell, gait: Gait) -> Option<Cell> {
        if !self.contains(inside) {
            return None;
        }
        let (dx, dy) = self.occupied[self.index(inside)]?.step();
        let mut line = (1..).map(|i| (inside.0 + dx * i, inside.1 + dy * i));
        let (x, y) = line.find(|c| !self.is_occupied(*c))?;
        // Direkt am Gebäude ist die Zelle noch gesperrt, die nächste ist die Fahrspur.
        let lane = (x + dx, y + dy);
        self.is_open_cell(lane, gait).then_some(lane)
    }

    /// Nächster befahrbarer Punkt für jemanden, der in einem Gebäude steht.
    pub fn exit(&self, from: Vec2, gait: Gait) -> Option<Vec2> {
        self.way_out(from, gait).map(cell_centre)
    }

    fn is_occupied(&self, cell: Cell) -> bool {
        self.contains(cell) && self.occupied[self.index(cell)].is_some()
    }

    /// Weg von `from` nach `to` als Wegpunkte in umgekehrter Reihenfolge, der nächste steht also
    /// am Ende. Ist das Ziel nicht erreichbar, endet der Weg so nah wie möglich davor. Umwege lohnen
    /// sich, wenn der Boden dort laut `costs` besser ist.
    pub fn find_path(&self, from: Vec2, to: Vec2, costs: &Costs) -> Vec<Vec2> {
        let gait = costs.gait;
        let ends = (self.way_out(from, gait), self.nearest_open(to, gait));
        let (Some(start), Some(goal)) = ends else {
            return Vec::new();
        };
        let cells = self.search(start, Area::cell(goal), costs, |_| true);
        let exact = (cells[0] == goal && self.is_open_for(to, gait)).then_some(to);
        self.smooth(from, &cells, exact, costs)
    }

    /// Weg bis dicht an ein Gebäude oder Lager heran, aufgebaut wie bei [`Self::find_path`].
    /// Der Platz am Ende hält Abstand zu allen Punkten in `taken`.
    pub fn find_path_beside(
        &self,
        from: Vec2,
        area: Area,
        taken: impl Iterator<Item = Vec2>,
        costs: &Costs,
    ) -> Vec<Vec2> {
        let Some(start) = self.way_out(from, costs.gait) else {
            return Vec::new();
        };
        let area = area.grown(2);
        let taken: Vec<Vec2> = taken
            .filter(|t| area.is_within(*t, PARKING_DISTANCE))
            .collect();
        let is_free = |pos| !taken.iter().any(|t| t.is_within(pos, PARKING_DISTANCE));
        // Ist alles besetzt, stellt man sich dahinter an, statt die ganze Karte abzusuchen.
        let full = !area
            .cells()
            .any(|c| self.is_open_cell(c, costs.gait) && is_free(cell_centre(c)));
        let cells = self.search(start, area, costs, |pos| full || is_free(pos));
        self.smooth(from, &cells, None, costs)
    }

    /// Macht aus den Zellen von [`Self::search`] Wegpunkte. `end` ersetzt die Mitte der letzten.
    fn smooth(&self, from: Vec2, cells: &[Cell], end: Option<Vec2>, costs: &Costs) -> Vec<Vec2> {
        let mut points: Vec<Vec2> = cells.iter().map(|c| cell_centre(*c)).collect();
        points[0] = end.unwrap_or(points[0]);
        if points.len() > 1 && self.is_open_for(from, costs.gait) {
            points.pop();
        }
        points.push(from);
        self.straighten(&points, costs)
    }

    /// A* über das Raster zu einer beliebigen Zelle in `goal`, deren Mitte `is_free` ist.
    /// Liefert die Zellen vom Ziel zurück zum Start.
    fn search(
        &self,
        start: Cell,
        goal: Area,
        costs: &Costs,
        is_free: impl Fn(Vec2) -> bool,
    ) -> Vec<Cell> {
        const UNSEEN: u32 = u32::MAX;
        let lowest = costs.lowest();
        let estimate = |cell: Cell| {
            let (dx, dy) = goal.distance_to_cell(cell);
            (10 * dx.max(dy) + 4 * dx.min(dy)) as u32 * lowest
        };
        let mut cost = vec![UNSEEN; self.terrain.len()];
        let mut parent = vec![start; self.terrain.len()];
        // Der Zellindex am Ende macht die Reihenfolge bei Gleichstand eindeutig. Aus der rechten und der unteren
        // Hälfte der Karte zählt er rückwärts, damit keine Seite bevorzugt wird.
        let width = self.width as usize;
        let is_right = start.0 > self.width / 2;
        let is_low = start.1 > self.height / 2;
        let turn =
            |i: usize, count: usize, is_turned: bool| if is_turned { count - 1 - i } else { i };
        let rank = |index: usize| {
            let (x, y) = (index % width, index / width);
            turn(y, self.height as usize, is_low) * width + turn(x, width, is_right)
        };
        let mut open = BinaryHeap::new();
        let mut best = (estimate(start), start);
        cost[self.index(start)] = 0;
        open.push(Reverse((
            estimate(start),
            estimate(start),
            rank(self.index(start)),
        )));

        while let Some(Reverse((total, remaining, index))) = open.pop() {
            let index = rank(index);
            let cell = (index as i32 % self.width, index as i32 / self.width);
            if total > cost[index] + remaining {
                continue;
            }
            if remaining < best.0 {
                best = (remaining, cell);
            }
            if remaining == 0 && is_free(cell_centre(cell)) {
                best = (remaining, cell);
                break;
            }
            for (dx, dy, step) in NEIGHBOURS {
                let next = (cell.0 + dx, cell.1 + dy);
                // Schräg nur, wenn beide angrenzenden Zellen frei sind.
                let corners = [next, (cell.0 + dx, cell.1), (cell.0, cell.1 + dy)];
                if !corners.iter().all(|c| self.is_open_cell(*c, costs.gait)) {
                    continue;
                }
                let next_index = self.index(next);
                let next_cost = cost[index] + step * self.cost_of(next_index, costs);
                if next_cost < cost[next_index] {
                    cost[next_index] = next_cost;
                    parent[next_index] = cell;
                    let h = estimate(next);
                    open.push(Reverse((next_cost + h, h, rank(next_index))));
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

    /// Alle Zellen, die man von dort aus erreicht. Viel schneller, als für jede einen Weg zu suchen.
    pub(crate) fn region(&self, from: Vec2, gait: Gait) -> CellSet {
        let mut region = CellSet::new(self);
        let mut open: Vec<Cell> = self.way_out(from, gait).into_iter().collect();
        for start in &open {
            region.insert(*start);
        }
        // Wo es schräg weitergeht, geht es auch über Eck, siehe [`Self::search`].
        while let Some((x, y)) = open.pop() {
            for (dx, dy, _) in &NEIGHBOURS[..4] {
                let next = (x + dx, y + dy);
                if self.is_open_cell(next, gait) && region.insert(next) {
                    open.push(next);
                }
            }
        }
        region
    }

    /// Wie weit es von dort zu jeder Zelle ist, in Zehnteln einer Zelle. `u32::MAX` heißt, dass kein Weg
    /// hinführt. Der Boden spielt keine Rolle.
    pub(crate) fn distances(&self, from: Vec2, gait: Gait) -> Vec<u32> {
        let mut ways = vec![u32::MAX; self.terrain.len()];
        let mut open = BinaryHeap::new();
        if let Some(start) = self.way_out(from, gait) {
            ways[self.index(start)] = 0;
            open.push(Reverse((0, start)));
        }
        while let Some(Reverse((way, (x, y)))) = open.pop() {
            if way > ways[self.index((x, y))] {
                continue;
            }
            for (dx, dy, step) in NEIGHBOURS {
                let corners = [(x + dx, y + dy), (x + dx, y), (x, y + dy)];
                if corners.iter().all(|c| self.is_open_cell(*c, gait)) {
                    let index = self.index(corners[0]);
                    if way + step < ways[index] {
                        ways[index] = way + step;
                        open.push(Reverse((way + step, corners[0])));
                    }
                }
            }
        }
        ways
    }

    /// Kann auf dieser Zelle ein Gebäude stehen, ohne dass jemand rodet?
    pub(crate) fn is_building_ground(&self, cell: Cell) -> bool {
        let index = self.index(cell);
        self.is_free(cell) && self.terrain[index] != Terrain::Forest && self.walls[index].is_none()
    }

    /// Entfernt Zwischenpunkte, die sich auf gerader Linie überspringen lassen, ohne dass der Weg
    /// dadurch über schlechteren Boden führt.
    fn straighten(&self, points: &[Vec2], costs: &Costs) -> Vec<Vec2> {
        // Kosten von jedem Punkt bis zum Ziel
        let mut left = vec![Fx::ZERO; points.len()];
        for i in 1..points.len() {
            left[i] = left[i - 1] + self.price(points[i], points[i - 1], costs);
        }
        let is_shortcut = |from: usize, to: usize| {
            let allowed = (left[from] - left[to]) * DETOUR + Fx::from_num(CELL_SIZE);
            self.is_clear(points[from], points[to], costs.gait)
                && self.price(points[from], points[to], costs) <= allowed
        };
        let mut result = Vec::new();
        let mut anchor = points.len() - 1;
        while anchor > 0 {
            let mut next = anchor - 1;
            while next > 0 && is_shortcut(anchor, next - 1) {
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

    /// Kosten der geraden Strecke, Hindernisse zählen nicht. Der Boden wird jeden Meter geprüft.
    fn price(&self, from: Vec2, to: Vec2, costs: &Costs) -> Fx {
        let delta = to - from;
        let length = delta.length();
        let steps = length.to_num::<i32>() + 1;
        let step = delta / Fx::from_num(steps);
        let cost = |i: i32| {
            let cell = cell_at(from + step * Fx::from_num(i));
            let is_inside = self.contains(cell);
            if is_inside {
                self.cost_of(self.index(cell), costs)
            } else {
                Costs::NORMAL
            }
        };
        let sum: u32 = (1..=steps).map(cost).sum();
        length * Fx::from_num(sum) / Fx::from_num(steps * Costs::NORMAL as i32)
    }

    /// Ist ein Weg in der Form von [`Self::find_path`] noch frei?
    pub fn is_path_clear(&self, from: Vec2, path: &[Vec2], gait: Gait) -> bool {
        let starts = path.iter().skip(1).chain([&from]);
        path.iter()
            .zip(starts)
            .all(|(to, from)| self.is_clear(*from, *to, gait))
    }

    /// Ist die gerade Strecke befahrbar? Geprüft wird alle halbe Meter.
    fn is_clear(&self, from: Vec2, to: Vec2, gait: Gait) -> bool {
        let delta = to - from;
        let steps = (delta.length() * 2).to_num::<i32>() + 1;
        let step = delta / Fx::from_num(steps);
        (1..=steps).all(|i| self.is_open_for(from + step * Fx::from_num(i), gait))
    }

    /// Plätze für `count` Fluggeräte rund um einen Punkt, in Ringen von innen nach außen.
    pub fn air_formation(&self, around: Vec2, count: usize) -> Vec<Vec2> {
        let centre = self.clamp(around);
        let slots = (0..).flat_map(|ring: i32| {
            let line = -ring..=ring;
            let cells = line
                .clone()
                .flat_map(move |y| line.clone().map(move |x| (x, y)));
            cells.filter(move |(x, y)| x.abs().max(y.abs()) == ring)
        });
        let spacing = 3 * CELL_SIZE;
        slots
            .map(|(x, y)| self.clamp(centre + Vec2::from_metres(x * spacing, y * spacing)))
            .take(count)
            .collect()
    }

    /// Teilt die Karte in acht Achtel um die Mitte, abwechselnd richtig herum und gespiegelt. Wer bei gleich guten
    /// Möglichkeiten in dem einen rechts und in dem anderen links anfängt, behandelt gedrehte und gespiegelte
    /// Startplätze gleich.
    pub fn is_mirrored(&self, at: Vec2) -> bool {
        let way = at - self.centre();
        (way.x > 0) ^ (way.y > 0) ^ (way.x.abs() > way.y.abs())
    }

    /// Standplätze für `count` Fahrzeuge rund um einen Punkt, alle von dort aus erreichbar.
    pub fn formation(&self, around: Vec2, count: usize, gait: Gait) -> Vec<Vec2> {
        let Some(centre) = self.nearest_open(around, gait) else {
            return Vec::new();
        };
        let mut slots = Vec::with_capacity(count);
        let mut seen = vec![false; self.terrain.len()];
        // Zuerst zur Mitte der Karte hin, damit alle Startplätze gleich viel wert sind.
        let way = self.centre() - cell_centre(centre);
        let mut neighbours = NEIGHBOURS;
        neighbours.sort_by_key(|(dx, dy, step)| {
            let ahead = way.x * Fx::from_num(*dx) + way.y * Fx::from_num(*dy);
            let aside = way.x * Fx::from_num(*dy) - way.y * Fx::from_num(*dx);
            (*step, Reverse(ahead), aside)
        });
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
            for (dx, dy, _) in neighbours {
                let next = (cell.0 + dx, cell.1 + dy);
                if self.is_open_cell(next, gait) && !seen[self.index(next)] {
                    seen[self.index(next)] = true;
                    queue.push_back(next);
                }
            }
        }
        slots
    }
}

/// Teilt die Ortschaften der Karte in Grundstücke auf. Was für ein ganzes nicht reicht, wird Garten.
fn find_lots(rows: &[&str]) -> Vec<(char, Area)> {
    let rows: Vec<Vec<char>> = rows.iter().map(|r| r.chars().collect()).collect();
    let mut used: Vec<Vec<bool>> = rows.iter().map(|r| vec![false; r.len()]).collect();
    let mut lots = Vec::new();
    for y in 0..rows.len() {
        for x in 0..rows[y].len() {
            let symbol = rows[y][x];
            let is_same = |(x, y): Cell| {
                let row = rows.get(y as usize);
                row.and_then(|r| r.get(x as usize)) == Some(&symbol)
            };
            let from = (x as i32, y as i32);
            let run = |dx, dy| {
                let line = (1..).map(|i| (from.0 + dx * i, from.1 + dy * i));
                line.take_while(|c| is_same(*c)).count() as i32 + 1
            };
            let (width, height) = match symbol {
                'h' | 'H' => (LOT, LOT),
                'R' | 'T' => (run(1, 0), run(0, 1)),
                _ => continue,
            };
            let lot = Area {
                min: from,
                max: (from.0 + width, from.1 + height),
            };
            let is_free = |c: Cell| is_same(c) && !used[c.1 as usize][c.0 as usize];
            if lot.cells().all(is_free) {
                for (x, y) in lot.cells() {
                    used[y as usize][x as usize] = true;
                }
                lots.push((symbol, lot));
            }
        }
    }
    lots
}

pub(crate) fn cell_at(pos: Vec2) -> Cell {
    let cell = |v: Fx| v.to_num::<i32>().div_euclid(CELL_SIZE);
    (cell(pos.x.floor()), cell(pos.y.floor()))
}

fn cell_corner((x, y): Cell) -> Vec2 {
    Vec2::from_metres(x * CELL_SIZE, y * CELL_SIZE)
}

pub(crate) fn cell_centre((x, y): Cell) -> Vec2 {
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

    fn open_ground(size: usize) -> Map {
        let row = ".".repeat(size);
        Map::from_text(&vec![row; size].join("\n")).unwrap()
    }

    #[test]
    fn path_leads_around_the_wall() {
        let map = Map::from_text(WALL).unwrap();
        let (from, to) = (map.starts()[0], map.starts()[1]);
        let mut path = map.find_path(from, to, &Costs::PLAIN);
        assert_eq!(path[0], to);
        assert!(path.len() > 1, "die Mauer erzwingt einen Umweg");
        path.push(from);
        for leg in path.windows(2) {
            assert!(map.is_clear(leg[1], leg[0], Gait::Driving));
        }
    }

    #[test]
    fn straight_path_has_a_single_waypoint() {
        let map = Map::from_text(WALL).unwrap();
        let to = Vec2::from_metres(15, 30);
        assert_eq!(
            map.find_path(Vec2::from_metres(9, 9), to, &Costs::PLAIN),
            [to]
        );
    }

    #[test]
    fn unreachable_goal_ends_as_close_as_possible() {
        let closed = WALL.replace("................\n", ".......#........\n");
        let map = Map::from_text(&closed).unwrap();
        let from = map.starts()[0];
        let end = map.find_path(from, map.starts()[1], &Costs::PLAIN)[0];
        assert!(map.is_open(end));
        assert!(end.x < 28 && end.x > from.x);
    }

    #[test]
    fn goal_inside_an_obstacle_moves_to_open_ground() {
        let map = Map::from_text(WALL).unwrap();
        let end = map.find_path(map.starts()[0], Vec2::from_metres(30, 10), &Costs::PLAIN)[0];
        assert!(map.is_open(end));
    }

    #[test]
    fn formation_slots_are_distinct_and_open() {
        let map = Map::from_text(WALL).unwrap();
        let slots = map.formation(map.starts()[0], 6, Gait::Driving);
        assert_eq!(slots.len(), 6);
        for (i, slot) in slots.iter().enumerate() {
            assert!(map.is_open(*slot));
            assert!(!slots[..i].contains(slot));
        }
    }

    #[test]
    fn paths_avoid_buildings_until_they_are_gone() {
        let mut map = open_ground(20);
        let (from, to) = (Vec2::from_metres(14, 40), Vec2::from_metres(66, 40));
        assert_eq!(map.find_path(from, to, &Costs::PLAIN), [to]);

        let area = Area::around(map.centre(), (3, 5));
        assert!(map.is_buildable(area));
        map.occupy(area, Facing::South);
        assert!(!map.is_buildable(area));
        let path = map.find_path(from, to, &Costs::PLAIN);
        assert!(path.len() > 1 && map.is_path_clear(from, &path, Gait::Driving));
        assert!(!map.is_path_clear(from, &[to], Gait::Driving));

        let beside = map.find_path_beside(from, area, [].into_iter(), &Costs::PLAIN)[0];
        assert!(map.is_open(beside) && area.is_within(beside, Fx::from_num(9)));

        let second = map.find_path_beside(from, area, [beside].into_iter(), &Costs::PLAIN)[0];
        assert!(!second.is_within(beside, PARKING_DISTANCE));
        assert!(map.is_open(second) && area.is_within(second, Fx::from_num(9)));

        map.vacate(area);
        assert_eq!(map.find_path(from, to, &Costs::PLAIN), [to]);
    }

    #[test]
    fn buildings_are_left_through_the_gate() {
        for facing in Facing::ALL {
            let mut map = open_ground(20);
            let area = Area::around(map.centre(), facing.turn((7, 5)));
            map.occupy(area, facing);
            // Das Ziel liegt auf der anderen Seite.
            let to = map.centre() - facing.direction() * Fx::from_num(30);
            let path = map.find_path(area.centre(), to, &Costs::PLAIN);
            let gate = path[path.len() - 1] - area.centre();
            assert!(map.is_open(path[path.len() - 1]));
            assert_eq!(gate, facing.direction() * gate.length(), "{facing:?}");
            assert!(gate.length() > 10);
        }
    }

    #[test]
    fn rim_and_front_lie_around_an_area() {
        let area = Area::around(cell_centre((10, 10)), (3, 5));
        let rim: Vec<Cell> = area.grown(1).rim().collect();
        assert_eq!(rim.len(), 2 * (5 + 7) - 4);
        for (i, cell) in rim.iter().enumerate() {
            assert!(area.grown(1).contains_cell(*cell) && !area.contains_cell(*cell));
            let next = rim[(i + 1) % rim.len()];
            assert_eq!((cell.0 - next.0).abs() + (cell.1 - next.1).abs(), 1);
        }
        for facing in Facing::ALL {
            let front = area.front(facing, 2);
            assert!(!front.overlaps(area) && front.overlaps(area.grown(1)));
            let way = front.centre() - area.centre();
            assert_eq!(way, facing.direction() * way.length(), "{facing:?}");
        }
    }

    #[test]
    fn buildings_need_room_all_around() {
        let mut map = open_ground(30);
        let at = |x, y| Area::around(cell_centre((x, y)), (5, 5));
        map.occupy(at(12, 12), Facing::South);
        assert!(!map.is_buildable(at(19, 12)), "zwei Zellen Abstand");
        assert!(map.is_buildable(at(20, 12)), "drei Zellen Abstand");
        assert!(!map.is_buildable(at(4, 24)), "zu nah am Kartenrand");
    }

    #[test]
    fn forests_are_open_to_traffic_but_not_to_buildings() {
        let mut rows = vec![".".repeat(30); 30];
        rows[12].replace_range(10..15, "ff:^=");
        let text = format!("!name Probe\n{}", rows.join("\n"));
        let map = Map::from_text(&text).unwrap();
        let at = |x, y| cell_centre((x, y));
        assert_eq!(map.terrain_at(at(11, 12)), Terrain::Forest);
        assert!(map.is_open(at(11, 12)));
        assert!(!map.is_buildable(Area::around(at(11, 12), (3, 3))));
        assert!(map.is_buildable(Area::around(at(13, 12), (3, 3))));
    }

    #[test]
    fn broken_maps_are_rejected() {
        assert!(Map::from_text("....\n....").is_err());
        assert!(Map::from_text(&WALL.replace('2', "1")).is_err());
        assert!(Map::from_text(&WALL.replace('2', "?")).is_err());
        assert!(Map::from_text(&WALL.replace("#.....2..", "#.....2.")).is_err());
    }
}
