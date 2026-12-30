// SPDX-License-Identifier: GPL-3.0-or-later
//! Feldbefestigungen und Schneisen: Was ein Pionier als Linie über die Karte zieht.
//!
//! Jede Linie zerfällt in kurze Stücke, die einzeln entstehen. Sie folgen den Zellen der Karte, damit
//! Trupps im Graben genau darin gehen. Wo ein Stück nicht hinpasst, bleibt eine Lücke.

use std::collections::BTreeSet;

use super::ledger::Expense;
use super::site::Layout;
use super::timber::HALF_SWATHE;
use super::{EntityId, Leg, PlayerId, Refusal, Structure, World};
use crate::map::{Area, Cell, Facing, cell_at, cell_centre};
use crate::num::{Fx, Vec2};
use crate::rules::{Form, Role};

/// Längste Linie, die sich auf einmal ziehen lässt, in Zellen.
const LONGEST_LINE: usize = 32;
/// So viele Schritte in dieselbe Richtung fasst ein Stück Graben zusammen.
const PIECE_STEPS: usize = 3;

/// Eine geplante Linie.
#[derive(Clone, Debug, Default)]
pub struct LinePlan {
    pub pieces: Vec<LinePiece>,
    /// Preis aller Stücke, die sich bauen lassen.
    pub cost: u32,
    /// So viele Waldfelder sind dafür zu roden.
    pub trees: u32,
}

#[derive(Clone, Copy, Debug)]
pub struct LinePiece {
    pub leg: Leg,
    /// Warum es hier nicht geht.
    pub problem: Option<Refusal>,
    area: Area,
}

impl LinePlan {
    /// Warum kein einziges Stück passt.
    pub fn problem(&self) -> Option<Refusal> {
        let is_possible = self.pieces.iter().any(|p| p.problem.is_none());
        let first = self.pieces.iter().find_map(|p| p.problem);
        first.filter(|_| !is_possible)
    }
}

impl World {
    /// Was entsteht, wenn dieser Spieler von `from` nach `to` eine Linie zieht.
    pub fn plan_line(
        &self,
        player: PlayerId,
        kind: usize,
        from: Vec2,
        to: Vec2,
    ) -> Result<LinePlan, Refusal> {
        self.may_place(player, kind)?;
        let structure = &self.rules.structures[kind];
        if !structure.form.is_line() {
            return Err(Refusal::Unknown);
        }
        let mut layout = Layout::known(self, player);
        let is_trench = structure.form == Form::Trench;
        let snap = |at: Vec2| {
            let cell = cell_at(at);
            let around = Area::cell(cell).grown(1).cells();
            let ends = around.filter(|c| is_trench && self.map.has_trench_in(*c));
            let distance = |c: &Cell| ((cell_centre(*c) - at).length_sq_raw(), *c);
            // Neben einem Bunker mündet der Graben direkt an dessen Wand.
            let bunkers = self.structures.iter().filter(|s| {
                let is_own = s.owner == player && self.rules.structures[s.kind].garrison > 0;
                is_trench && is_own && s.area.grown(1).contains_cell(cell)
            });
            let walls = bunkers.flat_map(|s| s.area.grown(1).rim());
            ends.min_by_key(distance)
                .or_else(|| walls.min_by_key(distance))
                .unwrap_or(cell)
        };
        let cells = track(snap(from), snap(to));
        let is_clearing = structure.form == Form::Clearing;
        let pieces = if is_trench || is_clearing {
            runs(&cells)
        } else {
            posts(&cells)
        };
        let mut supplies = self.players[usize::from(player.0)].supplies;
        let mut plan = LinePlan::default();
        let mut felled: BTreeSet<Cell> = BTreeSet::new();
        for leg in pieces {
            let area = if is_clearing {
                leg.area().grown(HALF_SWATHE)
            } else {
                leg.area()
            };
            let mut check = layout.check_line(structure.form, leg);
            if check.is_ok() && supplies < structure.cost {
                check = Err(Refusal::Unaffordable);
            }
            if check.is_ok() {
                supplies -= structure.cost;
                plan.cost += structure.cost;
                if !structure.form.lies_flat() {
                    layout.add_barrier(area);
                }
                felled.extend(match structure.form {
                    Form::Clearing => leg.swathe(),
                    Form::Trench => leg.cells().collect(),
                    _ => area.cells().collect(),
                });
            }
            plan.pieces.push(LinePiece {
                leg,
                problem: check.err(),
                area,
            });
        }
        // Wo eine Schneise über freies Feld führt, gibt es dort nichts zu tun.
        if is_clearing && plan.problem().is_none() {
            plan.pieces.retain(|p| p.problem != Some(Refusal::NoForest));
        }
        plan.trees = self.trees_on(felled);
        Ok(plan)
    }

    /// Legt die Baustellen einer Linie an und schickt die Pioniere hin.
    pub(super) fn draw_line(
        &mut self,
        player: PlayerId,
        units: &[EntityId],
        kind: usize,
        from: Vec2,
        to: Vec2,
    ) {
        let engineers = self.owned_with(player, units, Role::Engineer);
        let Ok(plan) = self.plan_line(player, kind, from, to) else {
            return;
        };
        if engineers.is_empty() {
            return;
        }
        let form = self.rules.structures[kind].form;
        let mut sites = Vec::new();
        for piece in plan.pieces.iter().filter(|p| p.problem.is_none()) {
            // Etwas Ungesehenes im Weg lässt nur eine Lücke.
            if Layout::actual(self, player)
                .check_line(form, piece.leg)
                .is_err()
            {
                continue;
            }
            self.spend(player, Expense::Works, self.rules.structures[kind].cost);
            let index = self.found(player, kind, piece.area, Facing::default());
            self.structures[index].leg = Some(piece.leg);
            self.count_trees(index);
            if form == Form::Barrier {
                self.map.set_barred(piece.area, true);
            }
            sites.push((self.structures[index].id, piece.area.centre()));
        }
        for engineer in engineers {
            let unit = &mut self.units[engineer];
            let nearest = sites
                .iter()
                .min_by_key(|(id, at)| ((*at - unit.pos).length_sq_raw(), *id));
            if let Some((site, _)) = nearest {
                unit.work_on(*site);
            }
        }
        self.reroute();
    }

    /// Überträgt alle fertigen Gräben auf die Karte.
    pub(super) fn mark_trenches(&mut self) {
        let rules = &self.rules;
        let trenches = self.structures.iter();
        let trenches = trenches.filter(|s| s.form == Form::Trench && s.is_complete(rules));
        let cells = trenches.filter_map(|s| s.leg).flat_map(Leg::cells);
        self.map.set_trenches(cells);
    }

    /// Schüttet Gräben zu, wo ein Gebäude hinkommt. Was davor liegt, bleibt offen.
    pub(super) fn fill_trenches(&mut self, area: Area) {
        let mut is_changed = false;
        self.structures.retain_mut(|s| {
            if s.form != Form::Trench || !s.runs_through(area) {
                return true;
            }
            is_changed = true;
            let rest = s.leg.and_then(|leg| leg.outside(area));
            if let Some(leg) = rest {
                s.leg = Some(leg);
                s.area = leg.area();
            }
            rest.is_some()
        });
        if is_changed {
            self.mark_trenches();
        }
    }
}

impl Structure {
    /// Berührt das Stück Graben oder Pipeline diese Fläche?
    pub(super) fn runs_through(&self, area: Area) -> bool {
        self.leg
            .is_some_and(|leg| leg.cells().any(|c| area.contains_cell(c)))
    }
}

impl Leg {
    /// Zellen, durch die es verläuft.
    pub(super) fn cells(self) -> impl Iterator<Item = Cell> {
        track(cell_at(self.from), cell_at(self.to)).into_iter()
    }

    /// Zellen einer Schneise mit dieser Mittellinie
    pub(super) fn swathe(self) -> Vec<Cell> {
        let around = self
            .cells()
            .flat_map(|c| Area::cell(c).grown(HALF_SWATHE).cells());
        let cells: BTreeSet<Cell> = around.collect();
        cells.into_iter().collect()
    }

    /// Der längste Teil außerhalb der Fläche, wenn er mehr als eine Zelle umfasst
    fn outside(self, area: Area) -> Option<Self> {
        let cells: Vec<Cell> = self.cells().collect();
        let parts = cells.split(|c| area.contains_cell(*c));
        let longest = parts.max_by_key(|part| part.len())?;
        (longest.len() > 1).then(|| Self {
            from: cell_centre(longest[0]),
            to: cell_centre(longest[longest.len() - 1]),
        })
    }
}

/// Zellen auf dem geraden Weg zwischen zwei Zellen. Jede grenzt an die nächste, auch über Eck.
fn track(from: Cell, to: Cell) -> Vec<Cell> {
    let (dx, dy) = (to.0 - from.0, to.1 - from.1);
    let steps = dx.abs().max(dy.abs());
    let at = |distance: i32, i: i32| {
        // Kaufmännisch gerundet, in beide Richtungen gleich
        let twice = 2 * distance * i;
        (twice.abs() + steps) / (2 * steps) * twice.signum()
    };
    let cells = (0..=steps).map(|i| {
        if steps == 0 {
            from
        } else {
            (from.0 + at(dx, i), from.1 + at(dy, i))
        }
    });
    cells.take(LONGEST_LINE).collect()
}

/// Fasst Zellen zu geraden Stücken zusammen, von Mitte zu Mitte.
fn runs(cells: &[Cell]) -> Vec<Leg> {
    let step = |i: usize| (cells[i].0 - cells[i - 1].0, cells[i].1 - cells[i - 1].1);
    let mut legs = Vec::new();
    let mut start = 0;
    // Ein einzelner Klick rodet um diesen Punkt.
    if let [only] = cells {
        let at = cell_centre(*only);
        legs.push(Leg { from: at, to: at });
    }
    for i in 1..cells.len() {
        let ends = i + 1 == cells.len() || i - start == PIECE_STEPS || step(i + 1) != step(i);
        if ends {
            legs.push(Leg {
                from: cell_centre(cells[start]),
                to: cell_centre(cells[i]),
            });
            start = i;
        }
    }
    legs
}

/// Ein Stück je Zelle, quer zur Linie gedacht. Es reicht zur Hälfte in jede Nachbarzelle.
fn posts(cells: &[Cell]) -> Vec<Leg> {
    let last = cells.len() - 1;
    let along = |i: usize| {
        let (a, b) = (cells[i.saturating_sub(1)], cells[(i + 1).min(last)]);
        let way = cell_centre(b) - cell_centre(a);
        let length = way.length();
        if length == 0 {
            Vec2::from_metres(2, 0)
        } else {
            way * Fx::from_num(2) / length
        }
    };
    let posts = cells.iter().enumerate();
    posts
        .map(|(i, cell)| Leg {
            from: cell_centre(*cell) - along(i),
            to: cell_centre(*cell) + along(i),
        })
        .collect()
}
