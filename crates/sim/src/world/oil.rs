// SPDX-License-Identifier: GPL-3.0-or-later
//! Öl: Fördertürme auf den Ölfeldern der Karte und Pipelines zum nächsten Nachschubzentrum.
//!
//! Eine Pipeline besteht aus kurzen Stücken. Jedes ist ein eigenes, flaches Gebäude: Man fährt
//! darüber hinweg, es lässt sich aber zerstören und reparieren. Der Turm fördert auch ohne sie.

use serde::{Deserialize, Serialize};

use super::base::next_site;
use super::{EntityId, Event, Order, PlayerId, REACH, Structure, TICKS_PER_SECOND, World};
use crate::map::{Area, Costs, cell_at, cell_centre};
use crate::num::{Fx, Vec2};
use crate::rules::{Form, Role};

/// Breite und Tiefe eines Ölfelds in Zellen, so groß ist auch der Förderturm.
pub const FIELD_SIZE: (i32, i32) = (5, 5);
/// Größte Länge eines Stücks der Pipeline.
const PIPE_LENGTH: Fx = Fx::const_from_int(12);
/// So viel Nachschub schreibt ein Turm auf einmal gut.
const PAYOUT: u32 = 100;

/// Stand eines Förderturms, bei allen anderen Gebäuden leer.
#[derive(Clone, Debug, Default, Hash, Serialize, Deserialize)]
pub struct Well {
    pub pipeline: Option<Pipeline>,
    /// Ist die Pipeline fertig und unversehrt?
    pub connected: bool,
    /// Gefördert und noch nicht gutgeschrieben, in Nachschub mal Ticks je Minute.
    pumped: u32,
}

/// Verlauf einer Pipeline vom Turm zum Zentrum.
#[derive(Clone, Debug, Hash, Serialize, Deserialize)]
pub struct Pipeline {
    pub centre: EntityId,
    legs: Vec<Leg>,
}

/// Gerades Stück einer Pipeline.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Leg {
    pub from: Vec2,
    pub to: Vec2,
}

impl Leg {
    pub(super) fn area(self) -> Area {
        Area::cell(cell_at((self.from + self.to) / Fx::from_num(2)))
    }
}

/// Was für eine vollständige Pipeline noch fehlt.
#[derive(Clone, Debug)]
pub struct PipelinePlan {
    pub cost: u32,
    /// Wurde schon einmal eine dorthin gelegt?
    pub is_repair: bool,
    pipeline: Pipeline,
    missing: Vec<Leg>,
    /// Pionier, der sich darum kümmert. `None`, wenn alle anderweitig bauen.
    engineer: Option<EntityId>,
}

/// Warum sich keine Pipeline legen lässt.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PipelineProblem {
    /// Kein eigener, fertiger Förderturm.
    NoWell,
    /// Sie ist fertig und unversehrt.
    Complete,
    /// Kein fertiges Nachschubzentrum.
    NoCentre,
    NoRoute,
    NoEngineer,
    /// Zu wenig Nachschub, so viel kostet sie.
    Unaffordable(u32),
}

impl World {
    /// Was es kostet, den Turm anzuschließen oder seine Pipeline zu flicken.
    pub fn plan_pipeline(
        &self,
        player: PlayerId,
        well: EntityId,
    ) -> Result<PipelinePlan, PipelineProblem> {
        let index = self.owned_structure(player, well);
        let tower = index.map(|i| &self.structures[i]);
        let is_well = |s: &&Structure| {
            self.rules.structures[s.kind].well.is_some() && s.is_complete(&self.rules)
        };
        let tower = tower.filter(is_well).ok_or(PipelineProblem::NoWell)?;
        let kind = self.pipe_kind().ok_or(PipelineProblem::NoRoute)?;
        let own: Vec<&Structure> = self.pipes_of(well).collect();
        let is_whole = |s: &&&Structure| !s.needs_work(&self.rules);
        if tower.well.connected && own.iter().all(|s| is_whole(&s)) {
            return Err(PipelineProblem::Complete);
        }

        let laid = tower.well.pipeline.as_ref();
        let laid = laid.filter(|p| self.is_open_centre(player, p.centre));
        let pipeline = match laid {
            Some(pipeline) => pipeline.clone(),
            None => self.survey(player, tower.area)?,
        };
        let is_laid = |leg: &Leg| own.iter().any(|s| s.leg == Some(*leg));
        let legs = pipeline.legs.iter().copied();
        let missing: Vec<Leg> = legs.filter(|leg| !is_laid(leg)).collect();

        let mut engineers = self
            .units
            .iter()
            .filter(|u| u.owner == player && self.rules.units[u.kind].role == Role::Engineer);
        if engineers.clone().next().is_none() {
            return Err(PipelineProblem::NoEngineer);
        }
        let engineer = engineers
            .by_ref()
            .filter(|u| !matches!(u.order, Order::Work { .. }))
            .min_by_key(|u| ((u.pos - tower.area.centre()).length_sq_raw(), u.id));
        let cost = self.rules.structures[kind].cost * missing.len() as u32;
        if self.players[usize::from(player.0)].supplies < cost {
            return Err(PipelineProblem::Unaffordable(cost));
        }
        Ok(PipelinePlan {
            cost,
            is_repair: laid.is_some(),
            pipeline,
            missing,
            engineer: engineer.map(|u| u.id),
        })
    }

    /// Legt alle fehlenden Stücke als Baustellen an und schickt einen Pionier hin.
    pub(super) fn lay_pipeline(&mut self, player: PlayerId, well: EntityId) {
        let Ok(plan) = self.plan_pipeline(player, well) else {
            return;
        };
        let (Some(index), Some(kind)) = (self.structure_index(well), self.pipe_kind()) else {
            return;
        };
        *self.supplies_of(player) -= plan.cost;
        self.structures[index].well.pipeline = Some(plan.pipeline);
        // Von einer alten Leitung zu einem zerstörten Zentrum bleibt nur, was noch passt.
        self.remove_loose_pipes();
        for leg in plan.missing {
            self.found(player, kind, leg.area(), Default::default());
            let site = self.structures.last_mut().expect("gerade angefügt");
            site.feeds = Some(well);
            site.leg = Some(leg);
            self.count_trees(self.structures.len() - 1);
        }
        let engineer = plan.engineer.and_then(|id| self.unit_index(id));
        if let Some(engineer) = engineer {
            let pos = self.units[engineer].pos;
            let sites = self.pipes_of(well).filter(|s| s.needs_work(&self.rules));
            let nearest = sites
                .min_by_key(|s| ((s.area.centre() - pos).length_sq_raw(), s.id))
                .map(|s| s.id);
            let site = nearest.or_else(|| next_site(&self.structures, &self.rules, player, pos));
            if let Some(site) = site {
                self.units[engineer].work_on(site);
            }
        }
    }

    fn pipe_kind(&self) -> Option<usize> {
        self.rules
            .structures
            .iter()
            .position(|t| t.form == Form::Pipeline)
    }

    fn pipes_of(&self, well: EntityId) -> impl Iterator<Item = &Structure> {
        let structures = self.structures.iter();
        structures.filter(move |s| s.feeds == Some(well))
    }

    fn is_open_centre(&self, player: PlayerId, id: EntityId) -> bool {
        self.owned_structure(player, id).is_some_and(|i| {
            let centre = &self.structures[i];
            self.rules.structures[centre.kind].takes_supplies && centre.is_complete(&self.rules)
        })
    }

    /// Sucht den Weg zum nächsten Nachschubzentrum und teilt ihn in Stücke.
    fn survey(&self, player: PlayerId, well: Area) -> Result<Pipeline, PipelineProblem> {
        let own = self.structures.iter().filter(|s| s.owner == player);
        let centre = own
            .filter(|s| self.is_open_centre(player, s.id))
            .min_by_key(|s| ((s.area.centre() - well.centre()).length_sq_raw(), s.id))
            .ok_or(PipelineProblem::NoCentre)?;
        // Die Leitung verlässt den Turm auf der Seite des Zentrums.
        let goal = centre.area.centre();
        let start = well.grown(2).rim().map(cell_centre);
        let start = start
            .filter(|pos| self.map.is_open(*pos))
            .min_by_key(|pos| ((*pos - goal).length_sq_raw(), pos.y, pos.x))
            .ok_or(PipelineProblem::NoRoute)?;
        let nobody = std::iter::empty();
        let mut path = self
            .map
            .find_path_beside(start, centre.area, nobody, &Costs::PLAIN);
        let end = *path.first().ok_or(PipelineProblem::NoRoute)?;
        if !centre.area.is_within(end, REACH) {
            return Err(PipelineProblem::NoRoute);
        }
        path.push(start);
        path.push(well.nearest_point_inside(start, Fx::ONE));
        path.reverse();
        path.push(centre.area.nearest_point_inside(end, Fx::ONE));
        let legs = path.windows(2).flat_map(|ends| split(ends[0], ends[1]));
        Ok(Pipeline {
            centre: centre.id,
            legs: legs.collect(),
        })
    }

    /// Entfernt Stücke, die zu keinem Turm mehr gehören.
    pub(super) fn remove_loose_pipes(&mut self) {
        let belongs = |well: EntityId, leg: Option<Leg>| {
            let well = self.structure(well);
            let pipeline = well.and_then(|w| w.well.pipeline.as_ref());
            pipeline.is_some_and(|p| leg.is_some_and(|leg| p.legs.contains(&leg)))
        };
        let loose = self
            .structures
            .iter()
            .filter(|s| s.feeds.is_some_and(|well| !belongs(well, s.leg)));
        let loose: Vec<EntityId> = loose.map(|s| s.id).collect();
        if !loose.is_empty() {
            self.structures.retain(|s| !loose.contains(&s.id));
        }
    }

    /// Alle Türme fördern einen Tick lang. `running` sagt je Spieler, ob sein Strom reicht.
    pub(super) fn pump(&mut self, running: &[bool]) {
        for index in 0..self.structures.len() {
            let tower = &self.structures[index];
            let Some(rates) = self.rules.structures[tower.kind].well else {
                continue;
            };
            if !tower.is_complete(&self.rules) {
                continue;
            }
            let (id, owner) = (tower.id, tower.owner);
            let connected = tower.well.pipeline.as_ref().is_some_and(|pipeline| {
                let whole = self.pipes_of(id).filter(|s| s.is_complete(&self.rules));
                self.is_open_centre(owner, pipeline.centre) && whole.count() == pipeline.legs.len()
            });
            let well = &mut self.structures[index].well;
            if connected != well.connected {
                well.connected = connected;
                let structure = id;
                self.events.push(Event::Pipeline {
                    structure,
                    connected,
                });
            }
            if !running[usize::from(owner.0)] {
                continue;
            }
            well.pumped += if connected {
                rates.piped_per_min
            } else {
                rates.income_per_min
            };
            let full = PAYOUT * 60 * TICKS_PER_SECOND;
            if well.pumped >= full {
                well.pumped -= full;
                self.deliver(owner, id, PAYOUT);
            }
        }
    }

    /// Schreibt dem Spieler Nachschub gut, den eine Einheit oder ein Gebäude eingebracht hat.
    pub(super) fn deliver(&mut self, player: PlayerId, by: EntityId, supplies: u32) {
        let state = &mut self.players[usize::from(player.0)];
        let supplies = supplies * (100 + state.subsidy) / 100;
        state.supplies += supplies;
        state.record.delivered += supplies;
        self.events.push(Event::Delivered { by, supplies });
    }
}

/// Teilt eine Strecke in gleich lange Stücke.
fn split(from: Vec2, to: Vec2) -> Vec<Leg> {
    let way = to - from;
    let count = (way.length() / PIPE_LENGTH).ceil().to_num::<i32>();
    let point = |i: i32| from + way * Fx::from_num(i) / Fx::from_num(count);
    (0..count)
        .map(|i| Leg {
            from: point(i),
            to: point(i + 1),
        })
        .collect()
}
