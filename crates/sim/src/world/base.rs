// SPDX-License-Identifier: GPL-3.0-or-later
//! Basisbau: Gebäude anlegen, errichten, reparieren, verkaufen und darin Fahrzeuge bauen.

use serde::{Deserialize, Serialize};

use super::supply::fetch_supplies;
use std::collections::VecDeque;

use super::ledger::{self, Expense, Source, Thing};
use super::{
    EntityId, Event, Gun, Leg, Mines, Order, Place, PlayerId, REACH, Study, TICKS_PER_SECOND, Unit,
    Well, World, Wound, Zone,
};
use crate::map::{Area, CELL_SIZE, Facing};
use crate::num::{Fx, Vec2};
use crate::rules::{Form, LINES, Role, Rules, StructureType};
use crate::world::annex::Extension;
use crate::world::site::Layout;

/// So weit fährt ein Pionier von sich aus zur nächsten Baustelle.
const SITE_RADIUS: Fx = Fx::const_from_int(120);
/// Längste Warteschlange eines Gebäudes.
pub const MAX_QUEUE: usize = 9;
/// Ein Pionier braucht so lange, um ein fast zerstörtes Gebäude instand zu setzen.
pub(super) const REPAIR_TICKS: i32 = 60 * TICKS_PER_SECOND as i32;
/// Erlös beim Verkauf in Prozent des Preises. Ein Baustopp bringt alles zurück. Schäden mindern beides.
pub(super) const SELL_PERCENT: u32 = 50;
/// So weit um seinen Posten sucht ein Pionier mit Auto-Reparatur nach Schäden.
pub const TEND_RADIUS: Fx = Fx::const_from_int(90);
/// Eine neue Baustelle hat diesen Bruchteil der vollen Trefferpunkte.
const SITE_FRACTION: i32 = 10;

#[derive(Clone, Debug, Hash, Serialize, Deserialize)]
pub struct Structure {
    pub id: EntityId,
    pub owner: PlayerId,
    /// Index in [`Rules::structures`].
    pub kind: usize,
    pub area: Area,
    /// Dorthin zeigt das Tor.
    pub facing: Facing,
    pub hit_points: i32,
    /// Geleistete Bauzeit in Ticks.
    pub built: u32,
    /// Bestellte Fahrzeuge als Index in [`Rules::units`], vorne steht das aktuelle.
    // Kein `Vec`: Der schreibt Zahlen als Rohbytes in die Prüfsumme, die dann von der Wortbreite
    // abhinge.
    pub queue: VecDeque<usize>,
    /// Fortschritt der vordersten Fahrzeuge in Ticks. Ohne Fließband entsteht nur das erste.
    pub production: [u32; LINES],
    pub rally: Option<Vec2>,
    /// Nur bei bewaffneten Gebäuden von Bedeutung.
    pub gun: Gun,
    /// Letzter Treffer.
    pub wound: Option<Wound>,
    pub well: Well,
    pub form: Form,
    /// Verlauf eines Stücks von Pipeline, Graben oder Sperre.
    pub leg: Option<Leg>,
    /// Förderturm, zu dem ein Stück Pipeline gehört.
    pub feeds: Option<EntityId>,
    pub mines: Mines,
    pub zone: Zone,
    /// Ausbau, sobald einer bestellt ist.
    pub annex: Option<Extension>,
    /// Laufende Forschung
    pub study: Option<Study>,
    /// Waldfelder, die für diese Baustelle noch zu roden sind
    pub trees: u32,
    /// Ticks Arbeit am nächsten davon
    pub(super) felling: u32,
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

impl Structure {
    /// Was ein Gegner von außen erkennt, also ohne Warteschlange und Sammelpunkt.
    pub(super) fn appearance(&self) -> Self {
        Self {
            queue: VecDeque::new(),
            production: [0; LINES],
            rally: None,
            gun: Gun::pointing(self.gun.direction),
            wound: None,
            well: Well::default(),
            zone: Zone::default(),
            study: None,
            ..self.clone()
        }
    }

    pub fn is_complete(&self, rules: &Rules) -> bool {
        self.built >= self.kind(rules).build_ticks
    }

    /// So viele Ticks lang gilt es noch als beschossen, solange lässt es sich nicht verkaufen.
    pub fn alarm(&self, tick: u32) -> u32 {
        self.wound.map_or(0, |wound| wound.alarm(tick))
    }

    /// Trefferpunkte eines Gebäudes nach so vielen Ticks Bauzeit, wenn nie etwas getroffen hat.
    fn sound(&self, built: u32, rules: &Rules) -> i32 {
        let kind = self.kind(rules);
        let start = kind.hit_points / SITE_FRACTION;
        let grown = i64::from(kind.hit_points - start);
        start + (grown * i64::from(built) / i64::from(kind.build_ticks)) as i32
    }

    /// Nachschub für Verkauf oder Bauabbruch. Bestellte Fahrzeuge zählen voll, das Gebäude nach seinem
    /// Zustand.
    pub fn refund(&self, rules: &Rules) -> u32 {
        let kind = self.kind(rules);
        let price = kind.cost + self.planned_annex(rules).map_or(0, |a| a.cost);
        let percent = if self.is_complete(rules) {
            SELL_PERCENT
        } else {
            100
        };
        let whole = self.sound(self.built, rules).max(1);
        let left = self.hit_points.clamp(0, whole);
        let value = i64::from(price * percent / 100) * i64::from(left) / i64::from(whole);
        let ordered: u32 = self.queue.iter().map(|k| rules.units[*k].cost).sum();
        let study = self.study.map_or(0, |s| rules.projects[s.project].cost);
        value as u32 + ordered + study
    }

    /// Nimmt einen Auftrag aus der Warteschlange, die hinteren rücken auf.
    fn take_from_queue(&mut self, position: usize) -> Option<usize> {
        if position < LINES {
            self.production.copy_within(position + 1.., position);
            self.production[LINES - 1] = 0;
        }
        self.queue.remove(position)
    }

    /// Unfertig oder beschädigt?
    pub fn needs_work(&self, rules: &Rules) -> bool {
        !self.is_complete(rules) || self.hit_points < self.kind(rules).hit_points
    }

    /// Mitte einer Zelle auf dem Vorplatz, ein Stück vor dem Tor.
    pub(crate) fn in_front(&self) -> Vec2 {
        let size = self.area.size();
        let depth = match self.facing {
            Facing::South | Facing::North => size.y,
            Facing::West | Facing::East => size.x,
        };
        let way = depth / 2 + Fx::from_num(4 * CELL_SIZE + CELL_SIZE / 2);
        self.area.centre() + self.facing.direction() * way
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
        self.hit_points += self.sound(self.built + 1, rules) - self.sound(self.built, rules);
        self.built += 1;
        self.is_complete(rules)
    }
}

impl World {
    pub(super) fn build(
        &mut self,
        player: PlayerId,
        units: &[EntityId],
        kind: usize,
        at: Vec2,
        facing: Facing,
    ) {
        let engineers = self.owned_with(player, units, Role::Engineer);
        if engineers.is_empty() {
            return;
        }
        let Ok(area) = self.placement(player, kind, at, facing) else {
            return;
        };
        let actual = Layout::actual(self, player);
        if actual.check(kind, area, facing).is_err() {
            // Etwas Ungesehenes steht im Weg. Das stellt sich erst vor Ort heraus.
            for engineer in engineers {
                let unit = &mut self.units[engineer];
                let kind = &self.rules.units[unit.kind];
                unit.drive_to(kind, &self.map, area.centre(), false);
            }
            return;
        }
        let structure = &self.rules.structures[kind];
        self.spend(player, expense_of(structure.form), structure.cost);
        let index = if self.rules.structures[kind].form.lies_flat() {
            self.found(player, kind, area, facing)
        } else {
            self.add_structure(player, kind, area, facing)
        };
        let id = self.structures[index].id;
        self.fill_trenches(area);
        for engineer in engineers {
            self.units[engineer].work_on(id);
        }
        self.reroute();
    }

    /// Legt eine Baustelle an und liefert ihren Index.
    pub(super) fn add_structure(
        &mut self,
        owner: PlayerId,
        kind: usize,
        area: Area,
        facing: Facing,
    ) -> usize {
        self.map.occupy(area, facing);
        self.found(owner, kind, area, facing)
    }

    /// Wie [`Self::add_structure`], aber der Boden bleibt befahrbar.
    pub(super) fn found(
        &mut self,
        owner: PlayerId,
        kind: usize,
        area: Area,
        facing: Facing,
    ) -> usize {
        let id = self.new_id();
        self.structures.push(Structure {
            id,
            owner,
            kind,
            area,
            facing,
            hit_points: self.rules.structures[kind].hit_points / SITE_FRACTION,
            built: 0,
            queue: VecDeque::new(),
            production: [0; LINES],
            rally: None,
            gun: Gun::pointing(facing.angle()),
            wound: None,
            well: Well::default(),
            form: self.rules.structures[kind].form,
            leg: None,
            feeds: None,
            mines: Mines::laid(
                self.rules.structures[kind].mines.map_or(0, |m| m.count),
                self.teams.allies_of(owner),
            ),
            zone: Zone::default(),
            annex: None,
            study: None,
            trees: 0,
            felling: 0,
        });
        let index = self.structures.len() - 1;
        self.count_trees(index);
        index
    }

    pub(super) fn flies(&self, unit: &Unit) -> bool {
        self.rules.units[unit.kind].flies()
    }

    /// Stellt ein Gebäude ohne Bauzeit fertig, nur für die Startaufstellung.
    pub(super) fn finish_structure(&mut self, index: usize) {
        self.clear_site(index);
        let structure = &mut self.structures[index];
        let kind = &self.rules.structures[structure.kind];
        structure.built = kind.build_ticks;
        structure.hit_points = kind.hit_points;
        self.raise_structure(index);
    }

    /// Ein fertiges Gebäude hält Schüsse auf, seine Baustelle noch nicht.
    fn raise_structure(&mut self, index: usize) {
        let structure = &self.structures[index];
        let profile = &self.rules.structures[structure.kind].bulk;
        self.map.erect(profile, structure.area, structure.facing);
    }

    /// Pioniere an ihrer Baustelle arbeiten einen Tick.
    pub(super) fn work(&mut self) {
        for i in 0..self.units.len() {
            let Order::Work { structure, .. } = self.units[i].order else {
                continue;
            };
            let Some(index) = self.structure_index(structure) else {
                self.work_on_landmark(i, structure);
                continue;
            };
            let site = &self.structures[index];
            if self.teams.are_foes(site.owner, self.units[i].owner) {
                continue;
            }
            let form = site.form;
            let place = Place::Area(site.area);
            if !self.units[i].has_reached(&self.rules, &self.map, place, REACH)
                || self.fell(index, self.units[i].pos)
            {
                continue;
            }
            let is_done = self.structures[index].work(&self.rules);
            if is_done && form == Form::Trench {
                self.mark_trenches();
            } else if is_done && form.is_building() {
                self.raise_structure(index);
                let site = &self.structures[index];
                let record = &mut self.players[usize::from(site.owner.0)].record;
                ledger::count(&mut record.built, Thing::Structure(site.kind));
                self.events.push(Event::Completed { structure });
                let faction = self.players[usize::from(site.owner.0)].faction;
                let gift = self.rules.structures[site.kind].comes_with;
                if let Some(kind) = gift.and_then(|role| self.rules.find(faction, role)) {
                    self.roll_out(index, kind);
                }
            }
        }
    }

    /// Gebäude, an dem die Einheit gerade baut oder ausbessert
    pub fn toils_at(&self, unit: &Unit) -> Option<EntityId> {
        let Order::Work { structure, .. } = unit.order else {
            return None;
        };
        let site = self.structure(structure).map(|s| s.area);
        let place = Place::Area(site.or_else(|| Some(self.landmark(structure)?.area))?);
        unit.has_reached(&self.rules, &self.map, place, REACH)
            .then_some(structure)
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
            self.spend(player, Expense::Units, cost);
            self.structures[index].queue.push_back(kind);
        }
    }

    fn can_produce(&self, index: usize, kind: usize) -> bool {
        let structure = &self.structures[index];
        let has_place = !self.rules.units[kind].is_jet() || self.free_stands(structure) > 0;
        has_place
            && structure.queue.len() < MAX_QUEUE
            && self.products(structure).any(|k| k == kind)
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
        if let Some(kind) = structure.take_from_queue(position) {
            self.refund(player, Expense::Units, self.rules.units[kind].cost);
        }
    }

    /// Verkauft ein Gebäude oder bricht seinen Bau ab. Unter Beschuss geht das nicht.
    pub(super) fn sell(&mut self, player: PlayerId, structure: EntityId) {
        let index = self.owned_structure(player, structure);
        let Some(index) = index.filter(|i| self.structures[*i].alarm(self.tick) == 0) else {
            return;
        };
        self.disembark(structure, 100);
        let wings = self.sell_parked_wings(structure, SELL_PERCENT);
        let structure = self.structures.remove(index);
        match structure.form {
            Form::Building => self.map.vacate(structure.area),
            Form::Barrier => self.map.set_barred(structure.area, false),
            Form::Trench => self.mark_trenches(),
            Form::Minefield => self.mark_mines(),
            Form::Pipeline | Form::Decoy | Form::Clearing => {}
        }
        self.remove_loose_pipes();
        let refund = structure.refund(&self.rules);
        if structure.is_complete(&self.rules) {
            self.earn(player, Source::Sale, refund + wings);
        } else {
            self.refund(player, expense_of(structure.form), refund);
        }
    }

    pub fn power(&self, player: PlayerId) -> Power {
        let mut power = Power::default();
        let own = self.structures.iter().filter(|s| s.owner == player);
        for structure in own.filter(|s| s.is_complete(&self.rules)) {
            let amount = structure.power(&self.rules);
            power.produced += amount.max(0);
            power.used -= amount.min(0);
        }
        power
    }

    /// Arbeiten die Gebäude jedes Spielers in diesem Tick?
    pub(super) fn running(&self) -> Vec<bool> {
        let players = 0..self.players.len();
        players
            .map(|p| self.power(PlayerId(p as u8)).runs(self.tick))
            .collect()
    }

    /// Lässt alle Warteschlangen einen Tick laufen.
    pub(super) fn produce(&mut self, running: &[bool]) {
        for index in 0..self.structures.len() {
            if !running[usize::from(self.structures[index].owner.0)] {
                continue;
            }
            let structure = &mut self.structures[index];
            let area = structure.area;
            let lines = 1 + structure.perks(&self.rules).lines;
            let mut finished = None;
            for (line, kind) in structure.queue.iter().enumerate().take(lines).rev() {
                let duration = self.rules.units[*kind].build_ticks;
                let progress = &mut structure.production[line];
                *progress = (*progress + 1).min(duration);
                if *progress == duration {
                    finished = Some(line);
                }
            }
            // Erst wenn das Tor frei ist, kommt das nächste Fahrzeug heraus.
            let is_inside = |u: &Unit| !self.flies(u) && area.contains(u.pos);
            let Some(line) = finished.filter(|_| !self.units.iter().any(is_inside)) else {
                continue;
            };
            if let Some(kind) = self.structures[index].take_from_queue(line) {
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
        let heading = structure.facing.angle();
        let spot = self.free_spot(structure.rally.unwrap_or(structure.in_front()));

        let record = &mut self.players[usize::from(owner.0)].record;
        record.produced += 1;
        ledger::count(&mut record.built, Thing::Unit(kind));
        let is_jet = self.rules.units[kind].is_jet();
        if is_jet {
            if !self.park_new(index, kind) {
                return;
            }
        } else {
            self.spawn(owner, kind, centre, heading);
        }
        if self.rules.units[kind].needs_pad() {
            self.set_on_pad(self.units.len() - 1, index);
        }
        self.equip(self.units.len() - 1, index);
        let unit = self.units.last_mut().expect("gerade angefügt");
        self.events.push(Event::Produced {
            unit: unit.id,
            owner,
        });
        if is_jet {
            return;
        }
        match supply_run {
            Some(order) => unit.order = order,
            None => unit.drive_to(&self.rules.units[kind], &self.map, spot, false),
        }
    }
}

fn expense_of(form: Form) -> Expense {
    if form.is_building() {
        Expense::Structures
    } else {
        Expense::Works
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

/// Was ein Pionier mit Auto-Reparatur im Umkreis seines Postens als Nächstes ausbessert. Beschossene
/// Gebäude meidet er. `busy` sind Gebäude, an denen schon jemand arbeitet.
pub(super) fn next_repair(
    structures: &[Structure],
    rules: &Rules,
    tick: u32,
    engineer: &Unit,
    busy: &[EntityId],
) -> Option<EntityId> {
    let post = engineer.post.unwrap_or(engineer.pos);
    structures
        .iter()
        .filter(|s| s.owner == engineer.owner && s.is_complete(rules) && s.needs_work(rules))
        .filter(|s| s.alarm(tick) == 0 && s.area.is_within(post, TEND_RADIUS))
        .min_by_key(|s| {
            let distance = (s.area.nearest_point(engineer.pos) - engineer.pos).length_sq_raw();
            (busy.contains(&s.id), distance, s.id)
        })
        .map(|s| s.id)
}

impl Unit {
    pub(super) fn work_on(&mut self, structure: EntityId) {
        self.order = Order::work(structure);
        self.stuck = 0;
    }
}
