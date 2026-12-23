// SPDX-License-Identifier: GPL-3.0-or-later
//! Basisbau: Gebäude anlegen, errichten, reparieren, verkaufen und darin Fahrzeuge bauen.

use super::supply::fetch_supplies;
use std::collections::VecDeque;

use super::{
    Depot, EntityId, Event, Gun, Order, Place, PlayerId, REACH, TICKS_PER_SECOND, Unit, World,
    Wound,
};
use crate::map::{Area, CELL_SIZE, CLEARANCE};
use crate::num::{Angle, Fx, Vec2};
use crate::rules::{Role, Rules, StructureType};

/// Freie Zellen zwischen Nachschubzentrum und Lager. Sonst stünden die Transporter dazwischen
/// und bräuchten gar nicht zu fahren.
const DEPOT_DISTANCE: i32 = 7;
/// So weit fährt ein Pionier von sich aus zur nächsten Baustelle.
const SITE_RADIUS: Fx = Fx::const_from_int(120);
/// Längste Warteschlange eines Gebäudes.
pub const MAX_QUEUE: usize = 9;
/// Ein Pionier braucht so lange, um ein fast zerstörtes Gebäude instand zu setzen.
const REPAIR_TICKS: i32 = 60 * TICKS_PER_SECOND as i32;
/// Erlös beim Verkauf in Prozent des Preises. Ein Baustopp bringt alles zurück.
const SELL_PERCENT: u32 = 50;
/// Eine neue Baustelle hat diesen Bruchteil der vollen Trefferpunkte.
const SITE_FRACTION: i32 = 10;

#[derive(Clone, Debug, Hash)]
pub struct Structure {
    pub id: EntityId,
    pub owner: PlayerId,
    /// Index in [`Rules::structures`].
    pub kind: usize,
    pub area: Area,
    pub hit_points: i32,
    /// Geleistete Bauzeit in Ticks.
    pub built: u32,
    /// Bestellte Fahrzeuge als Index in [`Rules::units`], vorne steht das aktuelle.
    // Kein `Vec`: Der schreibt Zahlen als Rohbytes in die Prüfsumme, die dann von der Wortbreite
    // abhinge.
    pub queue: VecDeque<usize>,
    /// Fortschritt des aktuellen Fahrzeugs in Ticks.
    pub production: u32,
    pub rally: Option<Vec2>,
    /// Nur bei bewaffneten Gebäuden von Bedeutung.
    pub gun: Gun,
    /// Letzter Treffer.
    pub wound: Option<Wound>,
}

/// Strom eines Spielers. Baustellen erzeugen und verbrauchen noch nichts.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Power {
    pub produced: i32,
    pub used: i32,
}

impl Power {
    pub fn is_short(self) -> bool {
        self.produced < self.used
    }

    /// Arbeiten die Werke in diesem Tick? Bei Strommangel nur in dem Anteil der Ticks, für den der
    /// Strom reicht, mindestens aber in jedem dritten.
    fn runs(self, tick: u32) -> bool {
        if !self.is_short() {
            return true;
        }
        let (used, tick) = (i64::from(self.used), i64::from(tick));
        let produced = i64::from(self.produced).max((used + 2) / 3);
        (tick + 1) * produced / used > tick * produced / used
    }
}

/// Warum sich ein Gebäude nicht anlegen lässt.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Refusal {
    /// Dieses Gebäude (Index in [`Rules::structures`]) muss zuerst fertig sein.
    Requires(usize),
    Unaffordable,
    /// Ein Teil der Fläche ist noch nicht erkundet.
    Unexplored,
    /// Zu nah an einem Nachschublager.
    NearDepot,
    Blocked,
}

impl Structure {
    /// Was ein Gegner von außen erkennt, also ohne Warteschlange und Sammelpunkt.
    pub(super) fn appearance(&self) -> Self {
        Self {
            queue: VecDeque::new(),
            production: 0,
            rally: None,
            gun: Gun::pointing(self.gun.direction),
            wound: None,
            ..self.clone()
        }
    }

    pub fn is_complete(&self, rules: &Rules) -> bool {
        self.built >= self.kind(rules).build_ticks
    }

    /// Unfertig oder beschädigt?
    pub fn needs_work(&self, rules: &Rules) -> bool {
        !self.is_complete(rules) || self.hit_points < self.kind(rules).hit_points
    }

    /// Punkt auf dem Vorplatz, ein Stück vor dem Tor.
    pub(super) fn in_front(&self) -> Vec2 {
        let way = self.area.size().y / 2 + Fx::from_num(4 * CELL_SIZE);
        self.area.centre() + Vec2::new(Fx::ZERO, way)
    }

    fn kind<'a>(&self, rules: &'a Rules) -> &'a StructureType {
        &rules.structures[self.kind]
    }

    /// Ein Tick Arbeit eines Pioniers. Liefert `true`, wenn der Bau damit fertig ist.
    fn work(&mut self, rules: &Rules) -> bool {
        let kind = self.kind(rules);
        let full = kind.hit_points;
        if self.is_complete(rules) {
            self.hit_points = (self.hit_points + (full / REPAIR_TICKS).max(1)).min(full);
            return false;
        }
        // Die Trefferpunkte wachsen gleichmäßig mit, Schaden während des Baus bleibt bestehen.
        let grown = i64::from(full - full / SITE_FRACTION);
        let share = |ticks: u32| (grown * i64::from(ticks) / i64::from(kind.build_ticks)) as i32;
        self.hit_points += share(self.built + 1) - share(self.built);
        self.built += 1;
        self.is_complete(rules)
    }
}

impl World {
    /// Lässt sich das Gebäude hier anlegen, soweit der Spieler das wissen kann? Liefert die Fläche,
    /// die es einnehmen würde.
    pub fn placement(&self, player: PlayerId, kind: usize, at: Vec2) -> Result<Area, Refusal> {
        let (Some(player_state), Some(structure)) =
            (self.player(player), self.rules.structures.get(kind))
        else {
            return Err(Refusal::Blocked);
        };
        if let Some(required) = structure.requires {
            let ready = |s: &Structure| {
                s.owner == player && s.kind == required && s.is_complete(&self.rules)
            };
            if !self.structures.iter().any(ready) {
                return Err(Refusal::Requires(required));
            }
        }
        if player_state.supplies < structure.cost {
            return Err(Refusal::Unaffordable);
        }
        let area = Area::around(at, structure.size);
        let sight = self.sight_of(player);
        if !sight.has_explored(area) {
            return Err(Refusal::Unexplored);
        }
        let near_depot = |d: &Depot| d.area.grown(DEPOT_DISTANCE).overlaps(area);
        if structure.takes_supplies && sight.depots().iter().any(near_depot) {
            return Err(Refusal::NearDepot);
        }
        // Eigene Fahrzeuge machen Platz, fremde nicht.
        let foreign =
            |u: &Unit| u.owner != player && !self.flies(u) && sight.spots(u.pos, u.hidden);
        let mut foreign = self.units.iter().filter(|u| foreign(u));
        if sight.remembers_obstacle(area.grown(CLEARANCE))
            || foreign.any(|u| area.grown(1).contains(u.pos))
            || !self.looks_buildable(player, area)
        {
            return Err(Refusal::Blocked);
        }
        Ok(area)
    }

    /// Ist der Platz frei, soweit der Spieler das wissen kann?
    fn looks_buildable(&self, player: PlayerId, area: Area) -> bool {
        if self.map.is_buildable(area) {
            return true;
        }
        let sight = self.sight_of(player);
        let structures = self.structures.iter();
        let structures = structures
            .filter(|s| s.owner != player && !sight.knows_structure(s.id))
            .map(|s| s.area);
        let depots = self.depots.iter();
        let depots = depots
            .filter(|d| sight.depot(d.id).is_none())
            .map(|d| d.area);
        let unknown: Vec<Area> = structures.chain(depots).collect();
        self.map.is_buildable_without(area, &unknown)
    }

    pub(super) fn build(&mut self, player: PlayerId, units: &[EntityId], kind: usize, at: Vec2) {
        let engineers = self.owned_with(player, units, Role::Engineer);
        if engineers.is_empty() {
            return;
        }
        let Ok(area) = self.placement(player, kind, at) else {
            return;
        };
        let foreign =
            |u: &Unit| u.owner != player && !self.flies(u) && area.grown(1).contains(u.pos);
        if !self.map.is_buildable(area) || self.units.iter().any(foreign) {
            // Etwas Ungesehenes steht im Weg. Das stellt sich erst vor Ort heraus.
            for engineer in engineers {
                let unit = &mut self.units[engineer];
                let kind = &self.rules.units[unit.kind];
                unit.drive_to(kind, &self.map, area.centre(), false);
            }
            return;
        }
        *self.supplies_of(player) -= self.rules.structures[kind].cost;
        let index = self.add_structure(player, kind, area);
        for engineer in engineers {
            self.units[engineer].work_on(self.structures[index].id);
        }
        self.reroute();
    }

    /// Legt eine Baustelle an und liefert ihren Index.
    pub(super) fn add_structure(&mut self, owner: PlayerId, kind: usize, area: Area) -> usize {
        self.map.set_occupied(area, true);
        let id = self.new_id();
        self.structures.push(Structure {
            id,
            owner,
            kind,
            area,
            hit_points: self.rules.structures[kind].hit_points / SITE_FRACTION,
            built: 0,
            queue: VecDeque::new(),
            production: 0,
            rally: None,
            gun: Gun::pointing(Angle::from_degrees(90)),
            wound: None,
        });
        self.structures.len() - 1
    }

    fn flies(&self, unit: &Unit) -> bool {
        self.rules.units[unit.kind].flies()
    }

    /// Stellt ein Gebäude ohne Bauzeit fertig, nur für die Startaufstellung.
    pub(super) fn finish_structure(&mut self, index: usize) {
        let structure = &mut self.structures[index];
        let kind = &self.rules.structures[structure.kind];
        structure.built = kind.build_ticks;
        structure.hit_points = kind.hit_points;
    }

    /// Pioniere an ihrer Baustelle arbeiten einen Tick.
    pub(super) fn work(&mut self) {
        for i in 0..self.units.len() {
            let Order::Work { structure, .. } = self.units[i].order else {
                continue;
            };
            let Some(index) = self.structure_index(structure) else {
                continue;
            };
            let site = &mut self.structures[index];
            if self.units[i].has_reached(&self.rules, &self.map, Place::Area(site.area), REACH)
                && site.work(&self.rules)
            {
                self.events.push(Event::Completed { structure });
                let faction = self.players[usize::from(site.owner.0)].faction;
                let gift = self.rules.structures[site.kind].comes_with;
                if let Some(kind) = gift.and_then(|role| self.rules.find(faction, role)) {
                    self.roll_out(index, kind);
                }
            }
        }
    }

    pub(super) fn enqueue(&mut self, player: PlayerId, structure: EntityId, kind: usize) {
        let Some(index) = self.owned_structure(player, structure) else {
            return;
        };
        let Some(unit) = self.rules.units.get(kind) else {
            return;
        };
        let cost = unit.cost;
        if self.can_produce(index, kind) && *self.supplies_of(player) >= cost {
            *self.supplies_of(player) -= cost;
            self.structures[index].queue.push_back(kind);
        }
    }

    fn can_produce(&self, index: usize, kind: usize) -> bool {
        let structure = &self.structures[index];
        structure.queue.len() < MAX_QUEUE && self.products(structure).any(|k| k == kind)
    }

    /// Fahrzeuge, die das Gebäude bauen kann, als Index in [`Rules::units`].
    pub fn products(&self, structure: &Structure) -> impl Iterator<Item = usize> {
        let roles = &self.rules.structures[structure.kind].produces;
        let player = &self.players[usize::from(structure.owner.0)];
        let complete = structure.is_complete(&self.rules);
        let units = self.rules.units.iter().enumerate();
        units
            .filter(move |(_, u)| complete && roles.contains(&u.role))
            .filter(|(index, _)| player.may_build(&self.rules, *index))
            .map(|(index, _)| index)
    }

    pub(super) fn cancel(&mut self, player: PlayerId, structure: EntityId, position: usize) {
        let Some(index) = self.owned_structure(player, structure) else {
            return;
        };
        let structure = &mut self.structures[index];
        if let Some(kind) = structure.queue.remove(position) {
            if position == 0 {
                structure.production = 0;
            }
            *self.supplies_of(player) += self.rules.units[kind].cost;
        }
    }

    pub(super) fn sell(&mut self, player: PlayerId, structure: EntityId) {
        let Some(index) = self.owned_structure(player, structure) else {
            return;
        };
        let structure = self.structures.remove(index);
        self.map.set_occupied(structure.area, false);
        let price = self.rules.structures[structure.kind].cost;
        let mut refund = if structure.is_complete(&self.rules) {
            price * SELL_PERCENT / 100
        } else {
            price
        };
        refund += structure
            .queue
            .iter()
            .map(|kind| self.rules.units[*kind].cost)
            .sum::<u32>();
        *self.supplies_of(player) += refund;
    }

    pub fn power(&self, player: PlayerId) -> Power {
        let mut power = Power::default();
        let own = self.structures.iter().filter(|s| s.owner == player);
        for structure in own.filter(|s| s.is_complete(&self.rules)) {
            let amount = structure.kind(&self.rules).power;
            power.produced += amount.max(0);
            power.used -= amount.min(0);
        }
        power
    }

    /// Lässt alle Warteschlangen einen Tick laufen.
    pub(super) fn produce(&mut self) {
        let players = 0..self.players.len();
        let running: Vec<bool> = players
            .map(|p| self.power(PlayerId(p as u8)).runs(self.tick))
            .collect();
        for index in 0..self.structures.len() {
            if !running[usize::from(self.structures[index].owner.0)] {
                continue;
            }
            let structure = &mut self.structures[index];
            let Some(kind) = structure.queue.front().copied() else {
                continue;
            };
            let duration = self.rules.units[kind].build_ticks;
            structure.production = (structure.production + 1).min(duration);
            let area = structure.area;
            // Erst wenn das Tor frei ist, kommt das nächste Fahrzeug heraus.
            let finished = structure.production == duration;
            let is_inside = |u: &Unit| !self.flies(u) && area.contains(u.pos);
            if finished && !self.units.iter().any(is_inside) {
                let structure = &mut self.structures[index];
                structure.queue.pop_front();
                structure.production = 0;
                self.roll_out(index, kind);
            }
        }
    }

    /// Ein neues Fahrzeug fährt aus dem Gebäude. Transporter beginnen sofort mit der Arbeit,
    /// alle anderen fahren zum Sammelpunkt.
    fn roll_out(&mut self, index: usize, kind: usize) {
        let structure = &self.structures[index];
        let (owner, centre) = (structure.owner, structure.area.centre());
        let supply_run = (self.rules.units[kind].role == Role::SupplyTruck)
            .then(|| fetch_supplies(self.sight_of(owner), centre))
            .flatten();
        let spot = self.free_spot(structure.rally.unwrap_or(structure.in_front()));

        self.players[usize::from(owner.0)].record.produced += 1;
        self.spawn(owner, kind, centre, Angle::from_degrees(90));
        let unit = self.units.last_mut().expect("gerade angefügt");
        self.events.push(Event::Produced {
            unit: unit.id,
            owner,
        });
        match supply_run {
            Some(order) => unit.order = order,
            None => unit.drive_to(&self.rules.units[kind], &self.map, spot, false),
        }
    }
}

/// Nächste unfertige Baustelle dieses Spielers im Umkreis.
pub(super) fn next_site(
    structures: &[Structure],
    rules: &Rules,
    owner: PlayerId,
    from: Vec2,
) -> Option<EntityId> {
    structures
        .iter()
        .filter(|s| s.owner == owner && !s.is_complete(rules))
        .filter(|s| s.area.is_within(from, SITE_RADIUS))
        .min_by_key(|s| ((s.area.nearest_point(from) - from).length_sq_raw(), s.id))
        .map(|s| s.id)
}

impl Unit {
    pub(super) fn work_on(&mut self, structure: EntityId) {
        self.order = Order::work(structure);
        self.stuck = 0;
    }
}
