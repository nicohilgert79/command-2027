// SPDX-License-Identifier: GPL-3.0-or-later
//! Bauplätze: Wo darf ein Gebäude stehen, und warum nicht?
//!
//! Zwischen zwei Gebäuden genügt eine Zelle Abstand. Damit trotzdem alles erreichbar bleibt, hält
//! jedes Tor seine Fahrspur frei, und kein Neubau darf ein Stück der Karte abschneiden.

use std::collections::VecDeque;

use super::{Depot, FIELD_SIZE, Leg, PlayerId, Structure, Unit, World};
use crate::map::{Area, CELL_SIZE, CLEARANCE, Cell, Facing, Terrain, cell_at};
use crate::num::{Fx, Vec2};
use crate::rules::{Form, StructureType};

/// Freie Zellen zwischen einem Gebäude und allem anderen.
const GAP: i32 = 1;
/// Freie Zellen zwischen Nachschubzentrum und Lager. Sonst stünden die Transporter dazwischen
/// und bräuchten gar nicht zu fahren.
const DEPOT_DISTANCE: i32 = 7;
/// So viele Zellen weit rückt [`World::nearest_site`] einen Bauplatz zurecht.
const SNAP: i32 = 4;
/// Aus dieser Entfernung zur Mitte springt ein Förderturm auf ein Ölfeld.
const FIELD_SNAP: Fx = Fx::const_from_int(24);

/// Warum sich ein Gebäude nicht anlegen lässt.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Refusal {
    /// So ein Gebäude gibt es nicht.
    Unknown,
    /// Dieses Gebäude (Index in [`Rules::structures`]) muss zuerst fertig sein.
    ///
    /// [`Rules::structures`]: crate::rules::Rules::structures
    Requires(usize),
    Unaffordable,
    /// Ragt über den Kartenrand oder liegt direkt daran.
    OffMap,
    /// Ein Teil der Fläche ist noch nicht erkundet.
    Unexplored,
    /// Zu nah an einem Nachschublager.
    NearDepot,
    /// Zu nah an einem zivilen Gebäude, Trupps kämen nicht mehr heran.
    NearLandmark,
    /// Fels oder Wasser im Weg.
    Terrain,
    /// Hier gibt es nichts zu roden.
    NoForest,
    Town,
    NearBuilding,
    /// Steht vor dem Tor eines anderen Gebäudes.
    BlocksGate,
    /// Vor dem eigenen Tor ist kein Platz.
    NoExit,
    /// Fremde Einheiten stehen auf dem Platz.
    Occupied,
    /// Danach käme man irgendwo nicht mehr hin.
    CutsOff,
    /// Mehr davon sind nicht erlaubt.
    Limit,
    /// Fördertürme stehen nur auf Ölfeldern.
    NoOil,
    /// Ölfelder bleiben Fördertürmen vorbehalten.
    OnOilField,
    OnPipeline,
    /// Hier verläuft schon ein Graben.
    Duplicate,
}

/// Alles, was beim Bauen im Weg stehen kann, soweit es ein Spieler weiß.
pub(super) struct Layout<'a> {
    world: &'a World,
    player: PlayerId,
    /// Kennt der Betrachter auch, was im Nebel liegt?
    knows_all: bool,
    structures: Vec<&'a Structure>,
    depots: Vec<&'a Depot>,
    /// Orte fremder Einheiten am Boden.
    foreign: Vec<Vec2>,
    /// Befahrbare Zellen, auf denen nichts steht.
    free: Vec<bool>,
    /// Zellen, auf denen die Mitte eines Fahrzeugs stehen darf.
    open: Vec<bool>,
}

impl<'a> Layout<'a> {
    /// Was dieser Spieler weiß.
    pub(super) fn known(world: &'a World, player: PlayerId) -> Self {
        let sight = world.sight_of(player);
        let teams = world.teams;
        let own = world.structures.iter();
        let own = own.filter(|s| teams.are_allied(s.owner, player));
        let structures = own.chain(sight.structures()).collect();
        let depots = sight.depots().iter().collect();
        let foreign = |u: &&Unit| sight.spots_unit(u);
        Self::new(world, player, false, structures, depots, foreign)
    }

    /// Wie es wirklich ist.
    pub(super) fn actual(world: &'a World, player: PlayerId) -> Self {
        let structures = world.structures.iter().collect();
        let depots = world.depots.iter().collect();
        Self::new(world, player, true, structures, depots, |_| true)
    }

    fn new(
        world: &'a World,
        player: PlayerId,
        knows_all: bool,
        structures: Vec<&'a Structure>,
        depots: Vec<&'a Depot>,
        notices: impl Fn(&&Unit) -> bool,
    ) -> Self {
        let map = &world.map;
        let whole = map.area();
        let passable = whole.cells().map(|c| map.terrain_of(c).is_passable());
        let mut free: Vec<bool> = passable.collect();
        let standing = structures.iter().filter(|s| !s.form.lies_flat());
        let areas = standing.map(|s| s.area);
        let landmarks = world.landmarks.iter().map(|l| l.area);
        for area in areas.chain(depots.iter().map(|d| d.area)).chain(landmarks) {
            for cell in area.cells() {
                free[map.index(cell)] = false;
            }
        }
        let is_free = |c| map.contains(c) && free[map.index(c)];
        let is_open = |c| map.walls_in(c).is_none() && Area::cell(c).grown(1).cells().all(is_free);
        let open = whole.cells().map(is_open).collect();
        let foreign = world.units.iter().filter(|u| u.owner != player);
        let foreign = foreign.filter(|u| u.is_outside());
        let foreign = foreign.filter(|u| !world.flies(u)).filter(notices);
        Self {
            player,
            knows_all,
            structures,
            depots,
            foreign: foreign.map(|u| u.pos).collect(),
            free,
            open,
            world,
        }
    }

    fn is_free(&self, cell: Cell) -> bool {
        let map = &self.world.map;
        map.contains(cell) && self.free[map.index(cell)]
    }

    fn is_open(&self, cell: Cell) -> bool {
        let map = &self.world.map;
        map.contains(cell) && self.open[map.index(cell)]
    }

    /// Alles, was Platz wegnimmt
    fn standing(&self) -> impl Iterator<Item = &'a Structure> {
        let structures = self.structures.iter().copied();
        structures.filter(|s| !s.form.lies_flat())
    }

    fn pipes(&self) -> impl Iterator<Item = &'a Structure> {
        let structures = self.structures.iter().copied();
        structures.filter(|s| s.form == Form::Pipeline)
    }

    /// Rechnet von jetzt an mit einer weiteren Panzersperre auf dieser Fläche.
    pub(super) fn add_barrier(&mut self, area: Area) {
        let map = &self.world.map;
        for cell in area.cells() {
            self.free[map.index(cell)] = false;
        }
        for cell in area.grown(1).cells().filter(|c| map.contains(*c)) {
            self.open[map.index(cell)] = false;
        }
    }

    /// Passt ein Stück Graben oder Panzersperre hierher?
    pub(super) fn check_line(&self, form: Form, leg: Leg) -> Result<(), Refusal> {
        let map = &self.world.map;
        let area = leg.area();
        let cells: Vec<Cell> = if matches!(form, Form::Trench | Form::Clearing) {
            leg.cells().collect()
        } else {
            area.cells().collect()
        };
        let touches = |a: Area| cells.iter().any(|c| a.contains_cell(*c));
        if !cells
            .iter()
            .all(|c| Area::cell(*c).grown(GAP).cells().all(|c| map.contains(c)))
        {
            return Err(Refusal::OffMap);
        }
        let sight = self.world.sight_of(self.player);
        if !self.knows_all && !cells.iter().all(|c| sight.has_explored(Area::cell(*c))) {
            return Err(Refusal::Unexplored);
        }
        if form == Form::Clearing {
            let trees = self.world.trees_on(leg.swathe());
            return if trees > 0 {
                Ok(())
            } else {
                Err(Refusal::NoForest)
            };
        }
        let mut oil = map.oil_fields().iter();
        if oil.any(|field| touches(Area::around(*field, FIELD_SIZE))) {
            return Err(Refusal::OnOilField);
        }
        let distance = if form == Form::Barrier {
            CLEARANCE
        } else {
            GAP
        };
        if self.depots.iter().any(|d| touches(d.area.grown(distance))) {
            return Err(Refusal::NearDepot);
        }
        let mut landmarks = self.world.landmarks.iter();
        if landmarks.any(|l| touches(l.area.grown(distance))) {
            return Err(Refusal::NearLandmark);
        }
        for cell in &cells {
            match map.terrain_of(*cell) {
                Terrain::Rock | Terrain::Water => return Err(Refusal::Terrain),
                Terrain::Town => return Err(Refusal::Town),
                _ => {}
            }
        }
        let is_near = |s: &Structure| {
            let is_bunker = self.world.rules.structures[s.kind].garrison > 0;
            let may_touch = !s.form.is_building() || is_bunker && form == Form::Trench;
            let gap = if may_touch { 0 } else { GAP };
            touches(s.area.grown(gap))
        };
        if self.standing().any(is_near) {
            return Err(Refusal::NearBuilding);
        }
        if self
            .pipes()
            .any(|s| cells.iter().any(|c| s.runs_through(Area::cell(*c))))
        {
            return Err(Refusal::OnPipeline);
        }
        if form == Form::Trench {
            let dug = self.structures.iter().filter(|s| s.form == Form::Trench);
            let dug: Vec<Cell> = dug.filter_map(|s| s.leg).flat_map(Leg::cells).collect();
            if cells.iter().all(|c| dug.contains(c)) {
                return Err(Refusal::Duplicate);
            }
            return Ok(());
        }
        let is_kept = |s: &&Structure| {
            let kind = &self.world.rules.structures[s.kind];
            yard(kind, s.area, s.facing).is_some_and(&touches)
        };
        if self.structures.iter().any(is_kept) {
            return Err(Refusal::BlocksGate);
        }
        // Zwei Sperren dürfen sich berühren, deshalb zählt nur, wer genau hier steht.
        if self
            .foreign
            .iter()
            .any(|pos| area.grown(GAP).contains(*pos))
        {
            return Err(Refusal::Occupied);
        }
        if self.cuts_off(area) {
            return Err(Refusal::CutsOff);
        }
        Ok(())
    }

    /// Passt das Gebäude hierher?
    pub(super) fn check(&self, kind: usize, area: Area, facing: Facing) -> Result<(), Refusal> {
        let map = &self.world.map;
        let kind = &self.world.rules.structures[kind];
        let around = area.grown(GAP);
        if !around.cells().all(|c| map.contains(c)) {
            return Err(Refusal::OffMap);
        }
        if !self.knows_all && !self.world.sight_of(self.player).has_explored(area) {
            return Err(Refusal::Unexplored);
        }
        let oil: Vec<Area> = map
            .oil_fields()
            .iter()
            .map(|f| Area::around(*f, FIELD_SIZE))
            .collect();
        if kind.well.is_some() {
            if !oil.contains(&area) {
                return Err(Refusal::NoOil);
            }
        } else if oil.iter().any(|field| field.overlaps(around)) {
            return Err(Refusal::OnOilField);
        }
        // Auch wer dort nichts abliefert, lässt den Transportern ihre Fahrspur.
        let distance = if kind.takes_supplies {
            DEPOT_DISTANCE
        } else {
            CLEARANCE
        };
        let is_near = |d: &&Depot| d.area.grown(distance).overlaps(area);
        if self.depots.iter().any(is_near) {
            return Err(Refusal::NearDepot);
        }
        let mut landmarks = self.world.landmarks.iter();
        if landmarks.any(|l| l.area.grown(CLEARANCE).overlaps(area)) {
            return Err(Refusal::NearLandmark);
        }
        if !around.cells().all(|c| map.terrain_of(c).is_passable()) {
            return Err(Refusal::Terrain);
        }
        if area.cells().any(|c| map.terrain_of(c) == Terrain::Town) {
            return Err(Refusal::Town);
        }
        let mut standing = self.standing();
        if standing.any(|s| s.area.overlaps(around)) {
            return Err(Refusal::NearBuilding);
        }
        // Auf einem Ölfeld weicht die Leitung dem Turm.
        if kind.well.is_none() && self.pipes().any(|s| s.area.overlaps(area)) {
            return Err(Refusal::OnPipeline);
        }
        // Ein Turm kann nicht ausweichen, er darf in die Ladezone eines Zentrums ragen.
        let is_kept = |s: &&Structure| {
            let other = &self.world.rules.structures[s.kind];
            let kept = if kind.well.is_some() {
                exit(other, s.area, s.facing)
            } else {
                yard(other, s.area, s.facing)
            };
            kept.is_some_and(|kept| kept.overlaps(area))
        };
        if self.structures.iter().any(is_kept) {
            return Err(Refusal::BlocksGate);
        }
        // Auf Minen baut niemand, auch nicht auf eigene, und zwei Felder überlappen sich nicht.
        let is_mined = |s: &&&Structure| {
            matches!(s.form, Form::Minefield | Form::Decoy) && s.area.overlaps(area)
        };
        if self.structures.iter().any(|s| is_mined(&s)) {
            return Err(Refusal::NearBuilding);
        }
        if kind.form.lies_flat() {
            return Ok(());
        }
        let is_oil = |c: Cell| oil.iter().any(|field| field.contains_cell(c));
        let is_exit = |c: Cell| exit(kind, area, facing).is_some_and(|e| e.contains_cell(c));
        let mut taken = yard(kind, area, facing)
            .into_iter()
            .flat_map(Area::cells)
            .filter(|c| !self.is_free(*c));
        if taken.any(|c| is_exit(c) || !is_oil(c)) {
            return Err(Refusal::NoExit);
        }
        if self.foreign.iter().any(|pos| around.contains(*pos)) {
            return Err(Refusal::Occupied);
        }
        if self.cuts_off(area) {
            return Err(Refusal::CutsOff);
        }
        Ok(())
    }

    /// Passt rundherum noch eine Fahrspur dazwischen?
    pub(super) fn is_roomy(&self, area: Area) -> bool {
        area.grown(CLEARANCE).cells().all(|c| self.is_free(c))
    }

    /// Wäre nach dem Bau etwas unerreichbar, wo man jetzt noch hinkommt?
    fn cuts_off(&self, area: Area) -> bool {
        let blocked = area.grown(GAP);
        let is_open = |c: Cell| self.is_open(c) && !blocked.contains_cell(c);
        // Von außen muss der Pionier heran, an den Neubau und weiterhin an jeden Nachbarn.
        let is_reachable = |a: Area| a.grown(2).rim().any(is_open);
        let neighbours = self.standing().map(|s| s.area);
        let mut neighbours = neighbours.filter(|a| a.grown(2).overlaps(blocked));
        if !is_reachable(area) || !neighbours.all(is_reachable) {
            return true;
        }
        // Was der Neubau trennt, berührt den Kreis von Zellen um ihn herum. Es genügt also, dass
        // alle offenen Stücke dieses Kreises verbunden bleiben.
        let rim: Vec<Cell> = blocked.grown(1).rim().collect();
        let starts = (0..rim.len()).filter(|i| {
            let before = rim[(i + rim.len() - 1) % rim.len()];
            is_open(rim[*i]) && !is_open(before)
        });
        let pieces: Vec<Cell> = starts.map(|i| rim[i]).collect();
        let Some((first, others)) = pieces.split_first() else {
            return false;
        };
        let after = self.reach(*first, others, is_open);
        after.iter().any(|reached| !reached) && {
            let before = self.reach(*first, others, |c| self.is_open(c));
            before
                .iter()
                .zip(&after)
                .any(|(before, after)| *before && !after)
        }
    }

    /// Welche der Zellen in `goals` sind von `start` aus über offene Zellen zu erreichen?
    fn reach(&self, start: Cell, goals: &[Cell], is_open: impl Fn(Cell) -> bool) -> Vec<bool> {
        let map = &self.world.map;
        let mut found = vec![false; goals.len()];
        let mut seen = vec![false; self.open.len()];
        let mut queue = VecDeque::from([start]);
        seen[map.index(start)] = true;
        while let Some((x, y)) = queue.pop_front() {
            if let Some(index) = goals.iter().position(|goal| *goal == (x, y)) {
                found[index] = true;
            }
            if found.iter().all(|f| *f) {
                break;
            }
            for next in [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)] {
                if is_open(next) && !seen[map.index(next)] {
                    seen[map.index(next)] = true;
                    queue.push_back(next);
                }
            }
        }
        found
    }
}

/// Fläche, die für die Fahrzeuge des Gebäudes frei bleiben muss: vor dem Tor eine Fahrspur, um ein
/// Nachschubzentrum ganz herum, denn dort halten viele Transporter.
fn yard(kind: &StructureType, area: Area, facing: Facing) -> Option<Area> {
    if kind.takes_supplies {
        Some(area.grown(CLEARANCE))
    } else {
        exit(kind, area, facing)
    }
}

/// Fahrspur vor dem Tor.
fn exit(kind: &StructureType, area: Area, facing: Facing) -> Option<Area> {
    (!kind.produces.is_empty()).then(|| area.front(facing, CLEARANCE))
}

impl World {
    /// Lässt sich das Gebäude hier anlegen, soweit der Spieler das wissen kann? Liefert die Fläche,
    /// die es einnehmen würde. Sein Tor zeigt nach `facing`.
    pub fn placement(
        &self,
        player: PlayerId,
        kind: usize,
        at: Vec2,
        facing: Facing,
    ) -> Result<Area, Refusal> {
        let size = self.may_place(player, kind)?;
        let area = Area::around(at, facing.turn(size));
        let layout = Layout::known(self, player);
        layout.check(kind, area, facing).map(|()| area)
    }

    /// Wie [`Self::placement`], rückt den Bauplatz aber um einige Meter zurecht, wenn er genau dort
    /// nicht passt.
    pub fn nearest_site(
        &self,
        player: PlayerId,
        kind: usize,
        at: Vec2,
        facing: Facing,
    ) -> Result<Area, Refusal> {
        let size = facing.turn(self.may_place(player, kind)?);
        let layout = Layout::known(self, player);
        let area = Area::around(at, size);
        let refusal = match layout.check(kind, area, facing) {
            Ok(()) => return Ok(area),
            Err(refusal) => refusal,
        };
        if self.rules.structures[kind].well.is_some() {
            let sight = self.sight_of(player);
            let fields = self.map.oil_fields().iter().filter(|field| {
                let is_known = sight.has_explored(Area::cell(cell_at(**field)));
                is_known && field.is_within(at, FIELD_SNAP)
            });
            let nearest = fields.min_by_key(|field| (**field - at).length_sq_raw());
            let area = Area::around(*nearest.ok_or(refusal)?, size);
            return layout.check(kind, area, facing).map(|()| area);
        }
        let line = -SNAP..=SNAP;
        let steps = line.clone().flat_map(|y| line.clone().map(move |x| (x, y)));
        let mut steps: Vec<(i32, i32)> = steps.collect();
        steps.sort_by_key(|(x, y)| (x * x + y * y, *y, *x));
        let sites = steps.into_iter().map(|(x, y)| {
            let way = Vec2::from_metres(x * CELL_SIZE, y * CELL_SIZE);
            Area::around(area.centre() + way, size)
        });
        let mut fitting = sites.filter(|site| layout.check(kind, *site, facing).is_ok());
        fitting.next().ok_or(refusal)
    }

    /// Alle Bauplätze im Umkreis von `cells` Zellen um einen Ort, ob das Gebäude gerade zu bezahlen ist oder
    /// nicht. Wo rundherum noch eine Fahrspur bleibt, ist besser, und nur wenn es sonst keinen gibt, kommt der
    /// Wald in Frage. In der Liste stehen nur die besten.
    pub(super) fn sites_around(
        &self,
        player: PlayerId,
        kind: usize,
        near: Vec2,
        cells: i32,
        facing: Facing,
    ) -> Vec<Area> {
        let Ok(size) = self.is_available(player, kind) else {
            return Vec::new();
        };
        let size = facing.turn(size);
        let layout = Layout::known(self, player);
        let line = -cells..=cells;
        let sites = line.clone().flat_map(|y| line.clone().map(move |x| (x, y)));
        let sites = sites.map(|(x, y)| {
            let way = Vec2::from_metres(x * CELL_SIZE, y * CELL_SIZE);
            Area::around(near + way, size)
        });
        let fits = |a: &Area| layout.check(kind, *a, facing).is_ok();
        let (wooded, clear): (Vec<Area>, Vec<Area>) = sites.partition(|a| self.trees_in(*a) > 0);
        for sites in [clear, wooded] {
            let (roomy, narrow): (Vec<Area>, Vec<Area>) =
                sites.into_iter().partition(|a| layout.is_roomy(*a));
            for sites in [roomy, narrow] {
                let sites: Vec<Area> = sites.into_iter().filter(fits).collect();
                if !sites.is_empty() {
                    return sites;
                }
            }
        }
        Vec::new()
    }

    /// Hat der Spieler, was er für dieses Gebäude braucht? Liefert dessen Größe.
    pub(super) fn may_place(&self, player: PlayerId, kind: usize) -> Result<(i32, i32), Refusal> {
        let size = self.is_available(player, kind)?;
        let supplies = self.player(player).map_or(0, |state| state.supplies);
        if supplies < self.rules.structures[kind].cost {
            return Err(Refusal::Unaffordable);
        }
        Ok(size)
    }

    /// Dasselbe ohne den Preis
    fn is_available(&self, player: PlayerId, kind: usize) -> Result<(i32, i32), Refusal> {
        let Some(structure) = self.rules.structures.get(kind) else {
            return Err(Refusal::Unknown);
        };
        if structure.form == Form::Pipeline {
            return Err(Refusal::Unknown);
        }
        let own = self
            .structures
            .iter()
            .filter(|s| s.owner == player && s.kind == kind);
        if structure
            .limit
            .is_some_and(|limit| own.count() >= limit as usize)
        {
            return Err(Refusal::Limit);
        }
        if let Some(required) = structure.requires {
            let is_ready = |s: &Structure| {
                s.owner == player && s.kind == required && s.is_complete(&self.rules)
            };
            if !self.structures.iter().any(is_ready) {
                return Err(Refusal::Requires(required));
            }
        }
        Ok(structure.size)
    }
}
