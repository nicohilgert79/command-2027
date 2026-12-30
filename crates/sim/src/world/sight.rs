// SPDX-License-Identifier: GPL-3.0-or-later
//! Nebel des Krieges: was jeder Spieler sieht und woran er sich erinnert.

use serde::{Deserialize, Serialize};

use super::pilots::CAMERA_SIGHT;
use super::recon::Trace;
use super::{
    Barrier, Contact, Depot, Disclosure, EntityId, Hold, House, Landmark, LinePlan, PipelinePlan,
    PipelineProblem, Place, Player, PlayerId, Players, Power, Refusal, Structure, Unit, World, bit,
    find, progress, recon,
};
use crate::cells::CellSet;
use crate::map::{Area, CELL_SIZE, Cell, Costs, Facing, Map, Terrain, cell_at};
use crate::num::{Angle, Fx, Vec2};
use crate::rules::{Form, Rules};

/// Von einer Baustelle aus sieht man nur die nächste Umgebung, in Zellen.
const SITE_SIGHT: i32 = 6;
/// Wer kein Gebäude mehr hat, wird überall gesehen, so viele Zellen weit um jedes Fahrzeug.
/// Sonst müsste man am Ende einer Partie einzelne versteckte Fahrzeuge suchen.
const EXPOSED_SIGHT: i32 = 2;
/// Aus dieser Nähe entdeckt jeder auch getarnte Einheiten, in Zellen.
const REVEAL_SIGHT: i32 = 7;
pub(super) const REVEAL_RANGE: Fx = Fx::const_from_int((REVEAL_SIGHT * CELL_SIZE) as i64);

/// Wissen eines Spielers über die Karte.
#[derive(Clone, Debug, Hash, Serialize, Deserialize)]
pub(super) struct Sight {
    /// Gerade einsehbar.
    visible: CellSet,
    /// Nah genug, um auch Getarntes zu entdecken. Teil von `visible`.
    revealed: CellSet,
    /// Schon einmal gesehen.
    explored: CellSet,
    /// Fremde Gebäude, so wie sie zuletzt aussahen. Sichtbare sind immer aktuell.
    structures: Vec<Structure>,
    /// Entdeckte Nachschublager mit dem zuletzt gesehenen Bestand.
    depots: Vec<Depot>,
    /// Alle zivilen Gebäude. Wo sie stehen, ist bekannt, wer sie hält, nur so wie zuletzt gesehen.
    pub(super) landmarks: Vec<Landmark>,
    /// Das eigene Team
    ours: Players,
    /// Ebenso alle Häuser
    pub(super) houses: Vec<House>,
    /// Gerodete Zellen, die er gesehen hat, und solche, von denen er noch nichts weiß
    pub(super) clearings: Vec<Cell>,
    pub(super) unnoticed: Vec<Cell>,
    /// Geschütze, die ein Radar beim Schießen geortet hat.
    pub(super) traces: Vec<Trace>,
    /// Fremde Einheiten, deren Standort auch ohne Sicht bekannt ist, nach Kennung sortiert.
    pub(super) located: Vec<EntityId>,
}

impl Sight {
    /// Von Anfang an ist die ganze Landschaft bekannt, mit allen Lagern.
    pub(super) fn learn_terrain(&mut self, depots: &[Depot]) {
        self.explored.fill();
        self.depots = depots.to_vec();
    }

    pub(super) fn new(map: &Map) -> Self {
        Self {
            visible: CellSet::new(map),
            revealed: CellSet::new(map),
            explored: CellSet::new(map),
            structures: Vec::new(),
            depots: Vec::new(),
            landmarks: Vec::new(),
            ours: 0,
            houses: Vec::new(),
            clearings: Vec::new(),
            unnoticed: Vec::new(),
            traces: Vec::new(),
            located: Vec::new(),
        }
    }

    pub(super) fn sees(&self, pos: Vec2) -> bool {
        self.visible.contains(pos)
    }

    /// Kennt der Spieler den Standort dieser fremden Einheit? `hidden` heißt, dass sie getarnt ist.
    pub(super) fn spots(&self, id: EntityId, pos: Vec2, hidden: bool) -> bool {
        let set = if hidden {
            &self.revealed
        } else {
            &self.visible
        };
        set.contains(pos) || self.has_located(id)
    }

    pub(super) fn spots_unit(&self, unit: &Unit) -> bool {
        self.spots(unit.id, unit.pos, unit.hidden)
    }

    pub(super) fn sees_part_of(&self, area: Area) -> bool {
        self.visible.touches(area)
    }

    pub(super) fn has_explored(&self, area: Area) -> bool {
        self.explored.covers(area)
    }

    pub(super) fn knows_ground(&self, pos: Vec2) -> bool {
        self.explored.contains(pos)
    }

    pub(super) fn depots(&self) -> &[Depot] {
        &self.depots
    }

    /// Entdecktes Lager, auch wenn es inzwischen unbemerkt leer geworden ist.
    pub(super) fn depot(&self, id: EntityId) -> Option<&Depot> {
        self.depots.iter().find(|d| d.id == id)
    }

    /// Wo der Spieler das fremde Ziel vermutet. Fahrzeuge muss er dafür sehen, an Gebäude
    /// erinnert er sich.
    pub(super) fn place_of(&self, contacts: &[Contact], target: EntityId) -> Option<Place> {
        let known = self.structures.iter().find(|s| s.id == target);
        let known = known.map(|s| s.area);
        let known = known.or_else(|| self.held_house(target));
        let known = known.or_else(|| self.held_landmark(target));
        known.map(Place::Area).or_else(|| {
            let contact = find(contacts, target)?;
            match contact.place {
                Place::Point(pos) if self.spots(target, pos, contact.hidden) => Some(contact.place),
                _ => None,
            }
        })
    }

    pub(super) fn knows_structure(&self, id: EntityId) -> bool {
        self.structures.iter().any(|s| s.id == id)
    }

    /// Grundstück dieses Hauses, wenn es dem Spieler als besetzt bekannt ist
    pub(super) fn held_house(&self, id: EntityId) -> Option<Area> {
        let index = self.houses.binary_search_by_key(&id, |h| h.id).ok()?;
        let house = &self.houses[index];
        house.holder.map(|_| house.area)
    }

    /// Grundfläche dieses zivilen Gebäudes, wenn es ein Gegner hält, soweit bekannt, und es zerstörbar ist
    pub(super) fn held_landmark(&self, id: EntityId) -> Option<Area> {
        let index = self.landmarks.binary_search_by_key(&id, |l| l.id).ok()?;
        let landmark = &self.landmarks[index];
        let is_foe = |p| self.ours & bit(p) == 0;
        let is_target = landmark.is_vulnerable() && landmark.holder.is_some_and(is_foe);
        is_target.then_some(landmark.area)
    }

    /// Fremde Gebäude, so wie sie zuletzt aussahen.
    pub(super) fn structures(&self) -> &[Structure] {
        &self.structures
    }
}

impl World {
    /// Rechnet die Sicht aller Spieler neu aus. Steht am Ende jedes Ticks, damit Spieler und
    /// Computer genau das wissen, was bei ihrem nächsten Befehl gilt.
    pub(super) fn look_around(&mut self) {
        let powered = self.powered();
        let Self {
            rules,
            units,
            structures,
            depots,
            landmarks,
            houses,
            players,
            teams,
            sights,
            map,
            tick,
            clouds,
            projectiles,
            terms,
            ..
        } = self;
        for unit in units.iter_mut() {
            unit.exposed = unit.exposed.saturating_sub(1);
            unit.settle();
            let kind = &rules.units[unit.kind];
            let conceals = kind.footing(map, unit.pos).conceals;
            let has_net = players[usize::from(unit.owner.0)]
                .veiled
                .contains(&kind.role);
            let lies_low = (kind.lies_low || has_net) && unit.is_set_up() && unit.is_real();
            unit.smoked = !kind.flies() && clouds.iter().any(|c| c.covers(unit.pos));
            unit.hidden = unit.smoked || (conceals || lies_low) && unit.exposed == 0;
        }
        let emitters = recon::emitters(rules, *teams, units);
        for unit in units.iter_mut() {
            unit.lose_link(&rules.units[unit.kind], &emitters);
        }
        let mut found_mines = false;
        for field in structures.iter_mut().filter(|s| s.form == Form::Minefield) {
            let owner = field.owner;
            let foreign = units.iter().filter(|u| teams.are_foes(u.owner, owner));
            for unit in foreign.filter(|u| u.is_outside()) {
                let range = Fx::from_num(rules.units[unit.kind].mine_sight(unit) * CELL_SIZE);
                if range > 0 && field.area.is_within(unit.pos, range) {
                    found_mines |= field.reveal_to(teams.allies_of(unit.owner));
                }
            }
        }
        for (index, sight) in sights.iter_mut().enumerate() {
            let is_ours = |player: PlayerId| teams.of(player) == index;
            let ours = teams.members_of(index);
            sight.ours = ours;
            sight.visible.clear();
            sight.revealed.clear();
            let mut look = |at: Vec2, radius: i32| {
                sight.visible.add_disc(at, radius);
                sight.revealed.add_disc(at, radius.min(REVEAL_SIGHT));
            };
            let mut watches = Vec::new();
            let is_blind = |u: &Unit| u.aboard.is_some_and(|b| !b.fights) || !u.is_real();
            for unit in units.iter().filter(|u| !is_blind(u)) {
                let radius = if is_ours(unit.owner) {
                    let bonus = progress::bonus_of(rules, players, map, unit);
                    let radius = rules.units[unit.kind].sight_of(unit) * (100 + bonus.sight) / 100;
                    radius.min(if unit.smoked { REVEAL_SIGHT } else { radius })
                } else if (structures.iter()).any(|s| s.owner == unit.owner && s.form.is_building())
                {
                    continue;
                } else {
                    EXPOSED_SIGHT
                };
                look(unit.pos, radius);
            }
            let steered = projectiles.iter().filter(|p| p.is_steered());
            for drone in steered.filter(|p| is_ours(p.owner)) {
                look(drone.pos, CAMERA_SIGHT);
            }
            for structure in structures.iter().filter(|s| is_ours(s.owner)) {
                let has_power = powered[usize::from(structure.owner.0)];
                let perks = structure.perks(rules);
                let radius = if !structure.is_complete(rules) {
                    SITE_SIGHT
                } else if has_power {
                    let extended = perks.sight_m as i32 / CELL_SIZE;
                    rules.structures[structure.kind].sight.max(extended)
                } else {
                    rules.structures[structure.kind].sight
                };
                look(structure.area.centre(), radius);
                if perks.air_watch_m > 0 && has_power {
                    watches.push((structure.area.centre(), Fx::from_num(perks.air_watch_m)));
                }
            }
            for landmark in landmarks.iter().filter(|l| l.holder.is_some_and(is_ours)) {
                let kind = &rules.landmarks[landmark.kind];
                look(landmark.area.centre(), kind.sight);
                if kind.air_watch > 0 {
                    watches.push((landmark.area.centre(), kind.air_watch));
                }
            }
            if terms.disclosure == Disclosure::Everything {
                sight.visible.fill();
            }
            for unit in units.iter_mut().filter(|u| !is_ours(u.owner)) {
                if let Some(decoy) = &mut unit.decoy
                    && sight.revealed.contains(unit.pos)
                {
                    decoy.known_to |= ours;
                }
            }
            sight.explored.add_all(&sight.visible);
            sight.locate(ours, units, &emitters, *tick);
            sight.watch_sky(ours, units, rules, &watches);

            // Was gerade einsehbar ist, wird durch den wahren Stand ersetzt. Dabei verschwindet
            // auch, was es nicht mehr gibt.
            let visible = &sight.visible;
            let noticed = |c: &mut Cell| visible.touches(Area::cell(*c));
            sight
                .clearings
                .extend(sight.unnoticed.extract_if(.., noticed));
            sight.structures.retain(|s| !visible.touches(s.area));
            let foreign = structures.iter().filter(|s| !is_ours(s.owner));
            let known = foreign.filter(|s| s.is_known_to_any(ours));
            let seen = known.filter(|s| visible.touches(s.area));
            sight.structures.extend(seen.map(Structure::appearance));
            sight.structures.sort_unstable_by_key(|s| s.id);
            sight.depots.retain(|d| !visible.touches(d.area));
            let seen = depots.iter().filter(|d| visible.touches(d.area));
            sight.depots.extend(seen.cloned());
            sight.depots.sort_unstable_by_key(|d| d.id);
            for (known, landmark) in sight.landmarks.iter_mut().zip(landmarks.iter()) {
                // Wer eins verliert, erfährt es auch.
                let was_own = known.holder.is_some_and(is_ours);
                if was_own || visible.touches(landmark.area) {
                    known.clone_from(landmark);
                } else {
                    known.claim = None;
                }
            }
            for (known, house) in sight.houses.iter_mut().zip(houses.iter()) {
                let is_involved = [known.holder, house.holder]
                    .into_iter()
                    .flatten()
                    .any(is_ours);
                if known != house && (is_involved || visible.touches(house.area)) {
                    known.clone_from(house);
                }
            }
        }
        if found_mines {
            self.mark_mines();
        }
    }

    pub(super) fn sight_of(&self, player: PlayerId) -> &Sight {
        &self.sights[self.teams.of(player)]
    }

    /// Die Welt, wie dieser Spieler sie kennt. `None`, wenn es ihn nicht gibt.
    pub fn view(&self, player: PlayerId) -> Option<View<'_>> {
        self.player(player).map(|state| View {
            world: self,
            state,
            sight: self.sight_of(player),
            player,
        })
    }
}

/// Die Welt aus der Sicht eines Spielers. Anzeige und Computergegner benutzen nur sie, deshalb
/// kann keiner von beiden verraten oder ausnutzen, was im Nebel liegt.
///
/// Das Gelände mit den Startplätzen gilt als bekannt, die Lage der Nachschublager nicht.
#[derive(Clone, Copy)]
pub struct View<'a> {
    world: &'a World,
    state: &'a Player,
    sight: &'a Sight,
    player: PlayerId,
}

impl<'a> View<'a> {
    pub fn rules(self) -> &'a Rules {
        self.world.rules()
    }

    /// Breite und Höhe der Karte in Zellen.
    pub fn map_size(self) -> (i32, i32) {
        (self.world.map.width(), self.world.map.height())
    }

    pub fn starts(self) -> &'a [Vec2] {
        self.world.map.starts()
    }

    /// Art des Bodens, sie ist wie die ganze Landschaft von Anfang an bekannt. Wo jemand unbemerkt gerodet
    /// hat, glaubt der Spieler noch an Wald.
    pub fn terrain_at(self, pos: Vec2) -> Terrain {
        let terrain = self.world.map.terrain_at(pos);
        if terrain == Terrain::Ground && self.sight.unnoticed.contains(&cell_at(pos)) {
            return Terrain::Forest;
        }
        terrain
    }

    pub fn centre(self) -> Vec2 {
        self.world.map.centre()
    }

    /// Zufall für den Computergegner, der die Partie nicht verändert. Bis zum ersten Zufallsereignis hängt er
    /// nur von der Partie ab.
    pub fn luck(self) -> u64 {
        self.world.rng.clone().next_u64()
    }

    /// Weg wie in [`Map::find_path`], das Ziel steht vorne.
    pub fn find_path(self, from: Vec2, to: Vec2) -> Vec<Vec2> {
        self.world.map.find_path(from, to, &Costs::PLAIN)
    }

    /// Wohin man von dort aus fahren kann
    pub(crate) fn region(self, from: Vec2) -> CellSet {
        self.world.map.region(from, Costs::PLAIN.gait)
    }

    pub fn tick(self) -> u32 {
        self.world.tick()
    }

    pub fn id(self) -> PlayerId {
        self.player
    }

    pub fn player(self) -> &'a Player {
        self.state
    }

    /// Gehört dieser Spieler zum eigenen Team? Für den Spieler selbst gilt das auch.
    pub fn is_ally(self, player: PlayerId) -> bool {
        self.world.teams.are_allied(self.player, player)
    }

    pub fn is_foe(self, player: PlayerId) -> bool {
        !self.is_ally(player)
    }

    /// Alle anderen Spieler, die noch leben, mit ihrem Startplatz. Beides ist kein Geheimnis.
    pub fn others(self) -> impl Iterator<Item = (PlayerId, &'a Player)> {
        let players = self.world.players.iter().enumerate();
        let players = players.map(|(i, state)| (PlayerId(i as u8), state));
        players.filter(move |(id, _)| *id != self.player && self.world.is_alive(*id))
    }

    pub fn power(self) -> Power {
        self.world.power(self.player)
    }

    pub fn sees(self, pos: Vec2) -> bool {
        self.sight.sees(pos)
    }

    pub fn sees_part_of(self, area: Area) -> bool {
        self.sight.sees_part_of(area)
    }

    pub fn has_explored(self, pos: Vec2) -> bool {
        self.sight.explored.contains(pos)
    }

    /// Einsehbare Zellen der Karte.
    pub fn visible(self) -> &'a CellSet {
        &self.sight.visible
    }

    /// Zellen, die der Spieler schon einmal gesehen hat.
    pub fn explored(self) -> &'a CellSet {
        &self.sight.explored
    }

    /// Einheiten des eigenen Teams und sichtbare fremde. Fremde an Bord bleiben verborgen.
    pub fn units(self) -> impl Iterator<Item = &'a Unit> {
        let units = self.world.units().iter();
        units.filter(move |u| self.is_ally(u.owner) || u.is_outside() && self.sight.spots_unit(u))
    }

    /// Kennt der Spieler den Standort der Einheit nur durch ein Radar oder ihre Störsignale?
    pub fn has_located(self, unit: &Unit) -> bool {
        self.sight.has_located(unit.id)
    }

    /// Gebäude des eigenen Teams, danach fremde, so wie sie zuletzt aussahen.
    pub fn structures(self) -> impl Iterator<Item = &'a Structure> {
        let own = self.world.structures().iter();
        own.filter(move |s| self.is_ally(s.owner))
            .chain(&self.sight.structures)
    }

    pub fn structure(self, id: EntityId) -> Option<&'a Structure> {
        self.structures().find(|s| s.id == id)
    }

    /// Entdeckte Lager mit dem zuletzt gesehenen Bestand.
    pub fn depots(self) -> &'a [Depot] {
        &self.sight.depots
    }

    /// Wie viel Prozent noch in den Lagern sind, die näher am eigenen Startplatz liegen als an jedem anderen.
    /// Wo noch niemand war, gelten sie als voll. `None`, wenn es dort nie welche gab.
    pub fn home_stock(self) -> Option<u32> {
        let mine = self.world.player(self.player)?.start;
        let starts = self.world.players.iter().map(|p| p.start);
        let others: Vec<Vec2> = starts.filter(|start| *start != mine).collect();
        let is_near = |at: Vec2| {
            let way = (at - mine).length_sq_raw();
            others
                .iter()
                .all(|other| way < (at - *other).length_sq_raw())
        };
        // Leere Lager verschwinden, auf der Karte stehen sie weiter.
        let share = |at: Vec2| {
            let known = self.depots().iter();
            match known.min_by_key(|d| (d.area.centre() - at).length_sq_raw()) {
                Some(depot) if depot.area.is_within(at, Fx::ONE) => {
                    depot.boxes * 100 / depot.initial_boxes
                }
                _ if self.has_explored(at) => 0,
                _ => 100,
            }
        };
        let places = self.world.map.depots().iter().map(|(at, _)| *at);
        let shares: Vec<u32> = places.filter(|at| is_near(*at)).map(share).collect();
        shares.iter().sum::<u32>().checked_div(shares.len() as u32)
    }

    /// Alle zivilen Gebäude mit dem Besitzer, der zuletzt zu sehen war
    pub fn landmarks(self) -> &'a [Landmark] {
        &self.sight.landmarks
    }

    /// Alle Häuser in dem Zustand, der zuletzt zu sehen war
    pub fn houses(self) -> &'a [House] {
        &self.sight.houses
    }

    /// Bekannte Ölfelder.
    pub fn oil_fields(self) -> impl Iterator<Item = Vec2> {
        let fields = self.world.map.oil_fields().iter().copied();
        fields.filter(move |field| self.has_explored(*field))
    }

    pub fn plan_pipeline(self, well: EntityId) -> Result<PipelinePlan, PipelineProblem> {
        self.world.plan_pipeline(self.player, well)
    }

    pub fn plan_line(self, kind: usize, from: Vec2, to: Vec2) -> Result<LinePlan, Refusal> {
        self.world.plan_line(self.player, kind, from, to)
    }

    /// Eigene Trupps in diesem Fahrzeug oder Gebäude
    pub fn crew_of(self, carrier: EntityId) -> impl Iterator<Item = &'a Unit> {
        let crew = self.world.crew_of(carrier);
        crew.filter(move |u| u.owner == self.player)
    }

    /// Verläuft hier ein fertiger Graben, den der Spieler kennt?
    /// Wie viele von neun Schüssen, die eine Stellung hier im Halbkreis um `towards` abgibt, bleiben nach
    /// weniger als `range` Metern hängen?
    pub(crate) fn blind_shots(self, at: Vec2, towards: Vec2, range: Fx) -> i32 {
        let middle = (towards - at).angle();
        let is_blind = |step: &i32| {
            let turn = Angle::from_degrees(20 * step.unsigned_abs());
            let angle = Angle(if *step < 0 {
                middle.0.wrapping_sub(turn.0)
            } else {
                middle.0.wrapping_add(turn.0)
            });
            let end = at + angle.unit() * range;
            self.world.map.shadow(at, end).is_some()
        };
        (-4..=4).filter(is_blind).count() as i32
    }

    pub fn has_trench(self, pos: Vec2) -> bool {
        self.world.map.has_trench(pos) && self.has_explored(pos)
    }

    pub fn placement(self, kind: usize, at: Vec2, facing: Facing) -> Result<Area, Refusal> {
        self.world.placement(self.player, kind, at, facing)
    }

    /// Bauplätze wie in [`World::sites_around`].
    pub fn sites_around(self, kind: usize, near: Vec2, cells: i32, facing: Facing) -> Vec<Area> {
        self.world
            .sites_around(self.player, kind, near, cells, facing)
    }

    pub fn is_truce(self) -> bool {
        self.world.is_truce()
    }

    pub fn barrier(self, upgrade: usize) -> Result<(), Barrier> {
        self.world.barrier(self.player, upgrade)
    }

    pub fn check_strike(self, weapon: usize, at: Vec2) -> Result<(), Hold> {
        self.world.check_strike(self.player, weapon, at)
    }

    pub fn products(self, structure: &'a Structure) -> impl Iterator<Item = usize> {
        self.world.products(structure)
    }

    /// Freie Stellplätze eines eigenen Fliegerhorsts
    pub fn free_stands(self, structure: &Structure) -> u32 {
        self.world.free_stands(structure)
    }

    /// Weiß der Spieler, dass diese Einheit nur eine Attrappe ist?
    pub fn is_known_decoy(self, unit: &Unit) -> bool {
        self.world.is_known_decoy(self.player, unit)
    }

    pub fn can_develop(self, structure: EntityId, project: usize) -> bool {
        self.world.can_develop(self.player, structure, project)
    }

    /// Könnte diese eigene Einheit das Ziel treffen, ohne sich zu bewegen?
    pub(crate) fn has_shot(self, unit: &Unit, target: EntityId) -> bool {
        self.world.has_shot(unit, target)
    }

    /// Ist diese sichtbare Einheit in der Luft?
    pub fn is_aloft(self, unit: &Unit) -> bool {
        self.world.is_aloft(unit)
    }
}
