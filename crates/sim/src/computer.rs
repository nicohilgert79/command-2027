// SPDX-License-Identifier: GPL-3.0-or-later
//! Computergegner.
//!
//! Er sieht die Welt nur durch den Nebel des Krieges ([`View`]) und gibt dieselben Befehle wie ein
//! Mensch, ohne Sondervorteile bei Nachschub, Bauzeit oder Schaden. Die Schwierigkeitsgrade unterscheiden sich nur darin, wie
//! schnell er entscheidet, wie viel er ausbaut und wann er angreift. Er rechnet nach denselben
//! Regeln wie der übrige Kern, deshalb kann er im Mehrspielermodus auf jedem Rechner mitlaufen.

use crate::map::{Area, CELL_SIZE};
use crate::num::{Fx, Vec2};
use crate::rules::{Role, Rules, StructureType};
use crate::world::{
    Command, Depot, EntityId, Order, PlayerCommand, PlayerId, Structure, TICKS_PER_SECOND, Unit,
    View, World,
};

/// Feindliche Fahrzeuge in diesem Umkreis um ein eigenes Gebäude werden abgewehrt.
const ALARM_RADIUS: Fx = Fx::const_from_int(80);
/// Ein Zentrum versorgt Lager in diesem Umkreis.
const SERVICE_RADIUS: Fx = Fx::const_from_int(80);
/// So nah an gegnerischen Gebäuden wird kein Nachschubzentrum gebaut.
const ENEMY_RADIUS: Fx = Fx::const_from_int(100);
/// Abstand des Sammelplatzes von der Basis in Richtung Gegner.
const GATHER_DISTANCE: Fx = Fx::const_from_int(45);
/// Wer weiter vom Sammelplatz entfernt untätig herumsteht, wird zurückgeholt.
const GATHER_RADIUS: Fx = Fx::const_from_int(40);
/// So viele Zellen weit wird um den Wunschort herum ein Bauplatz gesucht.
const SITE_SEARCH: i32 = 16;
/// Ein Lager mit weniger Kisten lohnt kein neues Zentrum. Sind alle versorgten Lager zusammen so
/// leer, wird es Zeit für das nächste.
const POOR_DEPOT: u32 = 60;
/// Erst mit so viel Nachschub über den Baupreis hinaus entstehen zusätzliche Fahrzeugwerke.
const FACTORY_RESERVE: u32 = 1200;
/// Ab diesem Vorrat wird ein zweites Fahrzeug vorbestellt.
const RICH: u32 = 3000;
/// So lange wartet er, bis er nach einem verlorenen Kundschafter den nächsten losschickt.
const SCOUT_PAUSE: u32 = 60 * TICKS_PER_SECOND;
/// Abstand der Punkte in Zellen, an denen er nach Lagern und versteckten Gegnern sucht.
const SEARCH_GRID: i32 = 8;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Difficulty {
    Easy,
    Medium,
    Hard,
}

impl Difficulty {
    pub const ALL: [Self; 3] = [Self::Easy, Self::Medium, Self::Hard];

    pub fn name(self) -> &'static str {
        match self {
            Self::Easy => "Leicht",
            Self::Medium => "Mittel",
            Self::Hard => "Schwer",
        }
    }

    fn style(self) -> Style {
        let seconds = |s: u32| s * TICKS_PER_SECOND;
        match self {
            Self::Easy => Style {
                interval: seconds(3),
                trucks: 2,
                centres: 1,
                factories: 1,
                army: 8,
                first_wave: 4,
                wave_growth: 1,
                peace: seconds(6 * 60),
            },
            Self::Medium => Style {
                interval: seconds(1),
                trucks: 3,
                centres: 2,
                factories: 2,
                army: 20,
                first_wave: 6,
                wave_growth: 2,
                peace: seconds(4 * 60),
            },
            Self::Hard => Style {
                interval: seconds(1) / 2,
                trucks: 4,
                centres: 3,
                factories: 3,
                army: 40,
                first_wave: 8,
                wave_growth: 3,
                peace: seconds(2 * 60),
            },
        }
    }
}

/// Spielweise eines Schwierigkeitsgrads.
#[derive(Clone, Copy, Debug)]
struct Style {
    /// Ticks zwischen zwei Entscheidungen.
    interval: u32,
    /// Transporter je Nachschubzentrum.
    trucks: usize,
    /// So viele Zentren baut er, auch wenn die alten Lager noch voll sind.
    centres: usize,
    factories: usize,
    /// Größte Zahl an Kampffahrzeugen.
    army: usize,
    first_wave: usize,
    /// So viel größer als der letzte wird jeder Angriff.
    wave_growth: usize,
    /// Vorher greift er nicht an.
    peace: u32,
}

/// Ort auf der Karte, an dem der Computer nachsehen kann.
#[derive(Clone, Copy, Debug)]
struct Lookout {
    at: Vec2,
    /// Startplatz eines Gegners?
    is_start: bool,
    /// Tick, in dem er den Ort zuletzt eingesehen hat.
    seen: Option<u32>,
}

#[derive(Clone, Debug)]
pub struct Computer {
    player: PlayerId,
    style: Style,
    /// Wo die Partie begann. Hier entsteht auch eine verlorene Basis neu.
    home: Option<Vec2>,
    lookouts: Vec<Lookout>,
    /// Fahrzeug, das nach Lagern sucht.
    scout: Option<EntityId>,
    /// Vorher fährt kein neuer Kundschafter los.
    next_scout: u32,
    /// Kampffahrzeuge, die gerade angreifen. Alle anderen schützen die Basis.
    attackers: Vec<EntityId>,
    waves: usize,
}

impl Computer {
    pub fn new(player: PlayerId, difficulty: Difficulty) -> Self {
        Self {
            player,
            style: difficulty.style(),
            home: None,
            lookouts: Vec::new(),
            scout: None,
            next_scout: 0,
            attackers: Vec::new(),
            waves: 0,
        }
    }

    /// Befehle für den nächsten Tick, meistens keine.
    pub fn commands(&mut self, world: &World) -> Vec<PlayerCommand> {
        // Mehrere Computergegner entscheiden in verschiedenen Ticks.
        let shifted = world.tick() + u32::from(self.player.0);
        if !shifted.is_multiple_of(self.style.interval) {
            return Vec::new();
        }
        let Some(view) = world.view(self.player) else {
            return Vec::new();
        };
        let home = match self.home {
            Some(home) => home,
            None => {
                let Some(home) = start_position(view, self.player) else {
                    return Vec::new();
                };
                self.lookouts = lookouts(view, home);
                *self.home.insert(home)
            }
        };
        for lookout in &mut self.lookouts {
            if view.sees(lookout.at) {
                lookout.seen = Some(view.tick());
            }
        }

        let lookouts = self.lookouts.clone();
        let mut turn = Turn::new(view, self.player, self.style, home, lookouts);
        turn.employ_engineers();
        turn.employ_trucks();
        turn.raise_supplies();
        turn.spend();
        self.command_army(&mut turn);
        let player = self.player;
        let commands = turn.commands.into_iter();
        commands
            .map(|command| PlayerCommand { player, command })
            .collect()
    }

    fn command_army(&mut self, turn: &mut Turn) {
        let gathering_place = turn.gathering_place();
        for factory in turn.structures(|t| t.produces.contains(&Role::MainBattleTank)) {
            if factory.rally.is_none() {
                turn.commands.push(Command::Rally {
                    structure: factory.id,
                    to: gathering_place,
                });
            }
        }

        let army = turn.army();
        self.attackers.retain(|id| army.iter().any(|u| u.id == *id));
        self.send_scout(turn, &army);
        let reserve: Vec<&Unit> = army
            .iter()
            .copied()
            .filter(|u| !self.attackers.contains(&u.id) && self.scout != Some(u.id))
            .collect();
        if let Some(intruder) = turn.intruder() {
            turn.attack_towards(reserve.into_iter(), intruder);
        } else if self.is_time_to_attack(turn, reserve.len()) {
            self.attackers.extend(reserve.iter().map(|u| u.id));
            self.waves += 1;
        } else {
            let strays = reserve
                .iter()
                .filter(|u| is_idle(u) && !u.pos.is_within(gathering_place, GATHER_RADIUS));
            let units: Vec<EntityId> = strays.map(|u| u.id).collect();
            turn.order_move(units, gathering_place, false);
        }

        let attackers = army.iter().filter(|u| self.attackers.contains(&u.id));
        let waiting: Vec<&Unit> = attackers.copied().filter(|u| is_idle(u)).collect();
        if let Some(target) = waiting.first().and_then(|u| turn.target(u.pos)) {
            turn.attack_towards(waiting.into_iter(), target);
        }
    }

    /// Lässt ein Fahrzeug nach Lagern suchen, sobald kein bekanntes mehr frei ist.
    fn send_scout(&mut self, turn: &mut Turn, army: &[&Unit]) {
        let now = turn.view.tick();
        let is_lost = |id| !army.iter().any(|u| u.id == id);
        if self.scout.is_some_and(is_lost) {
            self.scout = None;
            self.next_scout = now + SCOUT_PAUSE;
        }
        // Ist nichts mehr zu gewinnen, wird jedes Fahrzeug für den Angriff gebraucht.
        let goal = turn.unexplored_place();
        let Some(goal) = goal.filter(|_| turn.free_depots().is_empty() && turn.can_grow()) else {
            self.scout = None;
            return;
        };
        let current = army.iter().find(|u| self.scout == Some(u.id));
        let sent = match current {
            Some(scout) => is_idle(scout).then_some(scout),
            None if now < self.next_scout => None,
            // Schützenpanzer sehen weiter und kosten weniger.
            None => army
                .iter()
                .filter(|u| !self.attackers.contains(&u.id))
                .min_by_key(|u| {
                    let is_tank = turn.role(u) == Role::MainBattleTank;
                    (is_tank, (u.pos - goal).length_sq_raw(), u.id)
                }),
        };
        if let Some(scout) = sent {
            self.scout = Some(scout.id);
            turn.order_move(vec![scout.id], goal, false);
        }
    }

    fn is_time_to_attack(&self, turn: &Turn, reserve: usize) -> bool {
        let wave = self.style.first_wave + self.waves * self.style.wave_growth;
        // Wer noch unterwegs ist, zählt zur Obergrenze. Mehr Reserve kommt also nicht zusammen.
        let wave = wave.min(self.style.army.saturating_sub(self.attackers.len()));
        let peace_is_over = turn.view.tick() >= self.style.peace;
        // Wer keine Verstärkung mehr bekommt, wartet auch nicht darauf.
        let ready = peace_is_over && reserve >= wave || !turn.can_grow();
        ready && reserve > 0
    }
}

/// Eine Entscheidungsrunde: die Lage aus Sicht des Spielers und die Befehle, die daraus folgen.
struct Turn<'a> {
    view: View<'a>,
    rules: &'a Rules,
    player: PlayerId,
    style: Style,
    home: Vec2,
    lookouts: Vec<Lookout>,
    /// Eigene Einheiten.
    units: Vec<&'a Unit>,
    /// Nachschub nach Abzug der Ausgaben dieser Runde.
    supplies: u32,
    /// Pioniere, die für eine neue Baustelle frei sind.
    engineers: Vec<EntityId>,
    commands: Vec<Command>,
}

impl<'a> Turn<'a> {
    fn new(
        view: View<'a>,
        player: PlayerId,
        style: Style,
        home: Vec2,
        lookouts: Vec<Lookout>,
    ) -> Self {
        Self {
            view,
            rules: view.rules(),
            player,
            style,
            home,
            lookouts,
            units: view.units().filter(|u| u.owner == player).collect(),
            supplies: view.player().supplies,
            engineers: Vec::new(),
            commands: Vec::new(),
        }
    }

    fn role(&self, unit: &Unit) -> Role {
        self.rules.units[unit.kind].role
    }

    fn with_role(&self, role: Role) -> impl Iterator<Item = &'a Unit> {
        let units = self.units.iter().copied();
        units.filter(move |u| self.role(u) == role)
    }

    fn army(&self) -> Vec<&'a Unit> {
        let units = self.units.iter().copied();
        units
            .filter(|u| self.rules.units[u.kind].weapon.is_some())
            .collect()
    }

    /// Eigene Gebäude, auch unfertige.
    fn structures(&self, wanted: impl Fn(&StructureType) -> bool) -> Vec<&'a Structure> {
        let structures = self.view.structures();
        structures
            .filter(|s| s.owner == self.player && wanted(&self.rules.structures[s.kind]))
            .collect()
    }

    /// Entdeckte Gebäude der Gegner.
    fn enemy_structures(&self) -> impl Iterator<Item = &'a Structure> {
        let structures = self.view.structures();
        structures.filter(|s| s.owner != self.player)
    }

    /// Bestellte, noch nicht gebaute Fahrzeuge dieser Rolle.
    fn queued(&self, wanted: impl Fn(Role) -> bool) -> usize {
        let structures = self.structures(|_| true).into_iter();
        structures
            .flat_map(|s| &s.queue)
            .filter(|kind| wanted(self.rules.units[**kind].role))
            .count()
    }

    // --- Wirtschaft ---

    /// Verteilt Pioniere auf verwaiste Baustellen und beschädigte Gebäude.
    fn employ_engineers(&mut self) {
        let is_site = |id: EntityId| {
            let structure = self.view.structure(id);
            structure.is_some_and(|s| !s.is_complete(self.rules))
        };
        let mut worked_on = Vec::new();
        let mut free = Vec::new();
        for unit in self.with_role(Role::Engineer) {
            match unit.order {
                Order::Work { structure, .. } if is_site(structure) => worked_on.push(structure),
                _ => free.push(unit),
            }
        }
        for structure in self.structures(|_| true) {
            let is_site = !structure.is_complete(self.rules);
            if !structure.needs_work(self.rules) || worked_on.contains(&structure.id) {
                continue;
            }
            let from = structure.area.centre();
            let nearest = (0..free.len())
                .filter(|i| is_site || is_idle(free[*i]))
                .min_by_key(|i| ((free[*i].pos - from).length_sq_raw(), free[*i].id));
            if let Some(index) = nearest {
                // Wer nur repariert, darf danach trotzdem ein neues Gebäude beginnen.
                let engineer = if is_site {
                    free.remove(index)
                } else {
                    free[index]
                };
                self.commands.push(Command::Work {
                    units: vec![engineer.id],
                    structure: structure.id,
                });
            }
        }
        self.engineers = free.iter().map(|u| u.id).collect();
    }

    /// Schickt untätige Transporter zu dem versorgten Lager, an dem am wenigsten los ist.
    fn employ_trucks(&mut self) {
        let mut stops: Vec<(usize, EntityId)> = self
            .supplied_depots()
            .into_iter()
            .map(|(_, depot)| (self.trucks_at(depot.id), depot.id))
            .collect();
        let trucks = self.with_role(Role::SupplyTruck);
        let idle: Vec<EntityId> = trucks.filter(|u| is_idle(u)).map(|u| u.id).collect();
        for truck in idle {
            let Some((count, depot)) = stops.iter_mut().min() else {
                return;
            };
            *count += 1;
            self.commands.push(Command::Supply {
                units: vec![truck],
                at: *depot,
            });
        }
    }

    fn trucks_at(&self, wanted: EntityId) -> usize {
        self.with_role(Role::SupplyTruck)
            .filter(|u| matches!(u.order, Order::Supply { depot, .. } if depot == wanted))
            .count()
    }

    /// Fertige Nachschubzentren mit dem nächsten Lager in ihrer Nähe. Liegt keines nahe genug,
    /// ist das kürzeste Paar besser als nichts.
    fn supplied_depots(&self) -> Vec<(&'a Structure, &'a Depot)> {
        let centres = self.structures(|t| t.takes_supplies).into_iter();
        let mut pairs: Vec<_> = centres
            .filter(|c| c.is_complete(self.rules))
            .filter_map(|centre| {
                let depots = self.view.depots().iter();
                depots
                    .min_by_key(|d| (distance_sq(centre, d), d.id))
                    .map(|depot| (centre, depot))
            })
            .collect();
        pairs.sort_by_key(|(centre, depot)| (distance_sq(centre, depot), centre.id));
        let near = pairs.iter().filter(|(c, d)| serves(c, d)).count();
        pairs.truncate(near.max(1));
        pairs
    }

    /// Kommt Nachschub herein?
    fn has_income(&self) -> bool {
        let mut trucks = self.with_role(Role::SupplyTruck);
        trucks.any(|u| matches!(u.order, Order::Supply { .. }))
            && !self.structures(|t| t.takes_supplies).is_empty()
    }

    /// Preis des eigenen Fahrzeugs mit dieser Rolle.
    fn price(&self, role: Role) -> u32 {
        let kind = self.rules.find(self.view.player().faction, role);
        kind.map_or(0, |kind| self.rules.units[kind].cost)
    }

    /// Verkauft ein entbehrliches Gebäude, wenn sonst nichts mehr geht: für den ersten neuen
    /// Transporter oder, wenn alle Lager leer sind, für die letzten Panzer.
    fn raise_supplies(&mut self) {
        let is_truck = |r: Role| r == Role::SupplyTruck;
        let has_truck = self.with_role(Role::SupplyTruck).next().is_some();
        let factories = self.structures(|t| t.produces.contains(&Role::MainBattleTank));
        let (needed, price) = match self.supplied_depots().first() {
            Some(_) if has_truck || self.queued(is_truck) > 0 => return,
            Some((centre, _)) => (Some(*centre), self.price(Role::SupplyTruck)),
            None if !self.view.depots().is_empty() => return,
            // Vielleicht findet der Kundschafter noch eines.
            None if self.unexplored_place().is_some() && !self.army().is_empty() => return,
            None => {
                let price = self.price(Role::InfantryFightingVehicle);
                (factories.first().copied(), price)
            }
        };
        let Some(needed) = needed.filter(|_| self.supplies < price) else {
            return;
        };
        let spare = self
            .structures(|_| true)
            .into_iter()
            .filter(|s| s.id != needed.id)
            .min_by_key(|s| {
                let kind = &self.rules.structures[s.kind];
                (!kind.takes_supplies, kind.cost, s.id)
            });
        if let Some(spare) = spare {
            self.commands.push(Command::Sell {
                structure: spare.id,
            });
        }
    }

    /// Gibt den Nachschub der Reihe nach für das Wichtigste aus. Muss er für einen Posten erst
    /// sparen, liefert der `None`, und alles Unwichtigere wartet.
    fn spend(&mut self) -> Option<()> {
        let is_headquarters = |t: &StructureType| t.produces.contains(&Role::Engineer);
        let is_factory = |t: &StructureType| t.produces.contains(&Role::MainBattleTank);
        let is_centre = |t: &StructureType| t.takes_supplies;

        self.produce_trucks(1)?;
        if self.with_role(Role::Engineer).next().is_none()
            && self.queued(|r| r == Role::Engineer) == 0
        {
            self.produce(Role::Engineer, |_| true)?;
        }
        let factories = self.structures(is_factory).len();
        // Solange noch ein Werk steht, sind bei einem Angriff Panzer wichtiger als Gebäude.
        if factories > 0 && self.intruder().is_some() {
            self.produce_army()?;
        }
        if self.structures(is_headquarters).is_empty() {
            self.build(is_headquarters, self.home, |_| Fx::ZERO)?;
        }
        let centres = self.structures(is_centre).len();
        if centres == 0 {
            self.build_centre()?;
        }
        self.produce_trucks(2)?;
        let factory_power = self.structure_kind(is_factory).map_or(0, |(_, t)| t.power);
        self.build_power(if factories == 0 { factory_power } else { 0 })?;
        if factories == 0 {
            self.build_factory()?;
        }
        self.produce_trucks(self.style.trucks)?;

        // Neue Zentren, bevor die alten Lager leer sind. Eines genügt auf einmal.
        let supplied = self.supplied_depots();
        let near = supplied.iter().filter(|(c, d)| serves(c, d));
        let boxes: u32 = near.map(|(_, depot)| depot.boxes).sum();
        let is_building = self
            .structures(is_centre)
            .iter()
            .any(|c| !c.is_complete(self.rules));
        let wants_more = centres < self.style.centres && self.army().len() >= 2 * centres;
        if centres > 0 && !is_building && (boxes < POOR_DEPOT || wants_more) {
            self.build_centre()?;
        }
        if (1..self.style.factories).contains(&factories) {
            let cost = self.structure_kind(is_factory).map(|(_, t)| t.cost);
            if cost.is_some_and(|cost| self.supplies >= cost + FACTORY_RESERVE) {
                self.build_power(factory_power)?;
                self.build_factory()?;
            }
        }
        self.produce_army()
    }

    /// Zieht den Preis ab. Reicht der Nachschub nicht, lohnt sich Sparen (`None`) nur, solange
    /// welcher hereinkommt.
    fn pay(&mut self, cost: u32) -> Option<bool> {
        match self.supplies.checked_sub(cost) {
            Some(rest) => {
                self.supplies = rest;
                Some(true)
            }
            None if self.has_income() => None,
            None => Some(false),
        }
    }

    /// Bestellt ein Fahrzeug in dem Gebäude mit der kürzesten Warteschlange, falls eines frei ist.
    fn produce(&mut self, role: Role, place: impl Fn(&Structure) -> bool) -> Option<()> {
        let limit = if self.supplies > RICH { 2 } else { 1 };
        let producer = self
            .structures(|t| t.produces.contains(&role))
            .into_iter()
            .filter(|s| s.is_complete(self.rules) && s.queue.len() < limit && place(s))
            .min_by_key(|s| (s.queue.len(), s.id));
        let Some(structure) = producer else {
            return Some(());
        };
        let units = &self.rules.units;
        let kind = self
            .view
            .products(structure)
            .find(|k| units[*k].role == role)?;
        if self.pay(units[kind].cost)? {
            self.commands.push(Command::Produce {
                structure: structure.id,
                kind,
            });
        }
        Some(())
    }

    fn produce_trucks(&mut self, wanted: usize) -> Option<()> {
        for (centre, depot) in self.supplied_depots() {
            if self.trucks_at(depot.id) + centre.queue.len() < wanted {
                self.produce(Role::SupplyTruck, |s| s.id == centre.id)?;
            }
        }
        Some(())
    }

    /// Hält alle Werke beschäftigt. Auf zwei Kampfpanzer kommt ein Schützenpanzer, ohne
    /// Einnahmen auch mehr, wenn es für einen Kampfpanzer nicht reicht.
    fn produce_army(&mut self) -> Option<()> {
        let count = |turn: &Self, role| turn.with_role(role).count() + turn.queued(|r| r == role);
        let mut tanks = count(self, Role::MainBattleTank);
        let mut carriers = count(self, Role::InfantryFightingVehicle);
        for factory in self.structures(|t| t.produces.contains(&Role::MainBattleTank)) {
            if tanks + carriers >= self.style.army {
                break;
            }
            let short = self.supplies < self.price(Role::MainBattleTank) && !self.has_income();
            let role = if tanks > 2 * carriers || short {
                carriers += 1;
                Role::InfantryFightingVehicle
            } else {
                tanks += 1;
                Role::MainBattleTank
            };
            self.produce(role, |s| s.id == factory.id)?;
        }
        Some(())
    }

    // --- Basisbau ---

    fn structure_kind(
        &self,
        wanted: impl Fn(&StructureType) -> bool,
    ) -> Option<(usize, &'a StructureType)> {
        self.rules
            .structures
            .iter()
            .enumerate()
            .find(|(_, t)| wanted(t))
    }

    /// Liegt der Ort bei einem bekannten Gebäude des Gegners?
    fn is_near_enemy(&self, at: Vec2) -> bool {
        self.enemy_structures()
            .any(|s| s.area.is_within(at, ENEMY_RADIUS))
    }

    /// Bekannte Lager, die sich lohnen und noch niemand nutzt, die nächsten zuerst.
    fn free_depots(&self) -> Vec<&'a Depot> {
        let centres = self.structures(|t| t.takes_supplies);
        let mut depots: Vec<&Depot> = self.view.depots().iter().collect();
        depots.retain(|depot| {
            depot.boxes >= POOR_DEPOT
                && !centres.iter().any(|c| serves(c, depot))
                && !self.is_near_enemy(depot.area.centre())
        });
        depots.sort_unstable_by_key(|d| ((d.area.centre() - self.home).length_sq_raw(), d.id));
        depots
    }

    /// Nächster unerkundeter Ort, an dem noch ein Lager liegen könnte.
    fn unexplored_place(&self) -> Option<Vec2> {
        let places = self.lookouts.iter().map(|l| l.at);
        places
            .filter(|at| !self.view.has_explored(*at) && !self.is_near_enemy(*at))
            .min_by_key(|at| ((*at - self.home).length_sq_raw(), at.y, at.x))
    }

    /// Nachschubzentrum am nächsten freien Lager.
    fn build_centre(&mut self) -> Option<()> {
        let depots = self.free_depots();
        let depot = depots
            .iter()
            .find(|d| is_reachable(self.view, self.home, d.area));
        let Some(depot) = depot.map(|d| d.area.centre()) else {
            return Some(());
        };
        let home = self.home;
        // Am Lager, und zwar auf der eigenen Seite
        self.build(
            |t| t.takes_supplies,
            depot,
            move |site| (site - home).length() / 4,
        )
    }

    /// Kraftwerk, falls der Strom für alle Gebäude samt Baustellen nicht reicht. `planned` ist der
    /// Bedarf des nächsten Gebäudes, als negative Zahl.
    fn build_power(&mut self, planned: i32) -> Option<()> {
        let kinds = self.structures(|_| true).into_iter();
        let current: i32 = kinds.map(|s| self.rules.structures[s.kind].power).sum();
        if current + planned >= 0 {
            return Some(());
        }
        self.build(
            |t| t.power > 0 && t.requires.is_some(),
            self.home,
            |_| Fx::ZERO,
        )
    }

    /// Fahrzeugwerk nahe der Basis, aber nicht zwischen einem Zentrum und seinem Lager.
    fn build_factory(&mut self) -> Option<()> {
        let supplied = self.supplied_depots();
        let detour = move |site: Vec2| {
            let blocks = |(centre, depot): &(&Structure, &Depot)| {
                let middle = (centre.area.centre() + depot.area.centre()) / Fx::from_num(2);
                site.is_within(middle, Fx::from_num(9 * CELL_SIZE))
            };
            Fx::from_num(if supplied.iter().any(blocks) { 40 } else { 0 })
        };
        let is_factory = |t: &StructureType| t.produces.contains(&Role::MainBattleTank);
        self.build(is_factory, self.home, detour)
    }

    /// Legt das Gebäude am günstigsten Platz in der Nähe an, falls ein Pionier frei ist.
    /// `penalty` ist ein Zuschlag in Metern auf den Abstand zum Wunschort.
    fn build(
        &mut self,
        wanted: impl Fn(&StructureType) -> bool,
        near: Vec2,
        penalty: impl Fn(Vec2) -> Fx,
    ) -> Option<()> {
        let Some((kind, structure)) = self.structure_kind(wanted) else {
            return Some(());
        };
        if self.engineers.is_empty() {
            return Some(());
        }
        if !self.pay(structure.cost)? {
            return Some(());
        }
        let offsets = -SITE_SEARCH..=SITE_SEARCH;
        let site = offsets
            .clone()
            .flat_map(|y| offsets.clone().map(move |x| (x, y)))
            .map(|(x, y)| near + Vec2::from_metres(x * CELL_SIZE, y * CELL_SIZE))
            .filter_map(|at| self.view.placement(kind, at).ok())
            .map(Area::centre)
            .min_by_key(|site| ((*site - near).length() + penalty(*site), site.y, site.x));
        let Some(at) = site else {
            // Kein Platz, oder die Kommandozentrale fehlt: Der Nachschub bleibt für anderes.
            self.supplies += structure.cost;
            return Some(());
        };
        let nearest = self.with_role(Role::Engineer);
        let nearest = nearest
            .filter(|u| self.engineers.contains(&u.id))
            .min_by_key(|u| ((u.pos - at).length_sq_raw(), u.id))
            .map(|u| u.id);
        self.engineers.retain(|id| Some(*id) != nearest);
        let units = nearest.into_iter().collect();
        self.commands.push(Command::Build { units, kind, at });
        Some(())
    }

    // --- Kampf ---

    /// Sammelplatz vor der Basis auf der Seite des Gegners. Solange von ihm nichts zu sehen war,
    /// ist das die Richtung seines Startplatzes.
    fn gathering_place(&self) -> Vec2 {
        let mut starts = self.lookouts.iter().filter(|l| l.is_start);
        let enemy = self
            .nearest_enemy_structure(self.home)
            .or_else(|| starts.next().map(|l| l.at))
            .unwrap_or(self.view.centre());
        let way = enemy - self.home;
        let distance = way.length().max(GATHER_DISTANCE);
        self.home + way / distance * GATHER_DISTANCE
    }

    /// Nächstes sichtbares Fahrzeug des Gegners, das einem eigenen Gebäude zu nahe kommt.
    fn intruder(&self) -> Option<Vec2> {
        let own = self.structures(|_| true);
        let foreign = self.view.units();
        foreign
            .filter(|u| u.owner != self.player)
            .filter(|u| own.iter().any(|s| s.area.is_within(u.pos, ALARM_RADIUS)))
            .min_by_key(|u| ((u.pos - self.home).length_sq_raw(), u.id))
            .map(|u| u.pos)
    }

    fn nearest_enemy_structure(&self, from: Vec2) -> Option<Vec2> {
        let places = self.enemy_structures().map(|s| s.area.centre());
        places.min_by_key(|p| ((*p - from).length_sq_raw(), p.y, p.x))
    }

    /// Angriffsziel: das nächste bekannte Gebäude des Gegners, sonst das nächste sichtbare
    /// Fahrzeug. Fehlt jede Spur, geht es dorthin, wo er am ehesten steckt und am längsten niemand
    /// nachgesehen hat.
    fn target(&self, from: Vec2) -> Option<Vec2> {
        let distance = |p: Vec2| ((p - from).length_sq_raw(), p.y, p.x);
        let units = self.view.units().filter(|u| u.owner != self.player);
        self.nearest_enemy_structure(from)
            .or_else(|| units.map(|u| u.pos).min_by_key(|p| distance(*p)))
            .or_else(|| {
                let lookouts = self.lookouts.iter();
                lookouts
                    .min_by_key(|l| (l.seen, !l.is_start, distance(l.at)))
                    .map(|l| l.at)
            })
    }

    /// Kann noch etwas nachkommen? Erst aussagekräftig, wenn die Ausgaben der Runde feststehen.
    fn can_grow(&self) -> bool {
        let has_engineer = self.with_role(Role::Engineer).next().is_some();
        let mut structures = self.structures(|_| true).into_iter();
        self.has_income()
            || structures.any(|s| !s.queue.is_empty() || has_engineer && !s.is_complete(self.rules))
            || self.commands.iter().any(|command| {
                matches!(
                    command,
                    Command::Produce { .. }
                        | Command::Build { .. }
                        | Command::Sell { .. }
                        | Command::Supply { .. }
                )
            })
    }

    /// Angriffsmarsch für alle, die gerade nicht kämpfen.
    fn attack_towards(&mut self, units: impl Iterator<Item = &'a Unit>, to: Vec2) {
        let is_free =
            |u: &&Unit| is_idle(u) || matches!(u.order, Order::Move { attack: false, .. });
        let units: Vec<EntityId> = units.filter(is_free).map(|u| u.id).collect();
        self.order_move(units, to, true);
    }

    fn order_move(&mut self, units: Vec<EntityId>, to: Vec2, attack: bool) {
        if !units.is_empty() {
            self.commands.push(Command::Move { units, to, attack });
        }
    }
}

/// Weder Auftrag noch Ziel?
fn is_idle(unit: &Unit) -> bool {
    matches!(unit.order, Order::Idle) && unit.target.is_none()
}

fn distance_sq(centre: &Structure, depot: &Depot) -> impl Ord + use<> {
    (centre.area.centre() - depot.area.centre()).length_sq_raw()
}

fn serves(centre: &Structure, depot: &Depot) -> bool {
    centre.area.is_within(depot.area.centre(), SERVICE_RADIUS)
}

fn is_reachable(view: View, from: Vec2, area: Area) -> bool {
    let path = view.find_path(from, area.centre());
    let close = Fx::from_num(4 * CELL_SIZE);
    path.first().is_some_and(|end| area.is_within(*end, close))
}

/// Alle erreichbaren Orte, an denen sich das Nachsehen lohnen kann. Von der Karte kennt der
/// Computer nur Gelände und Startplätze.
fn lookouts(view: View, home: Vec2) -> Vec<Lookout> {
    // Der eigene Startplatz liegt unter oder direkt neben der Basis.
    let is_foreign = |start: &Vec2| !start.is_within(home, Fx::from_num(4 * CELL_SIZE));
    let starts = view.starts().iter().copied().filter(is_foreign);
    let steps = |cells: i32| (SEARCH_GRID / 2..cells).step_by(SEARCH_GRID as usize);
    let (width, height) = view.map_size();
    let grid = steps(height)
        .flat_map(|y| steps(width).map(move |x| (x, y)))
        .map(|(x, y)| Vec2::from_metres(x * CELL_SIZE, y * CELL_SIZE));
    starts
        .map(|at| (at, true))
        .chain(grid.map(|at| (at, false)))
        .filter(|(at, _)| is_reachable(view, home, Area::around(*at, (1, 1))))
        .map(|(at, is_start)| Lookout {
            at,
            is_start,
            seen: None,
        })
        .collect()
}

fn start_position(view: View, player: PlayerId) -> Option<Vec2> {
    let structures = view.structures().filter(|s| s.owner == player);
    let units = view.units().filter(|u| u.owner == player);
    structures
        .map(|s| s.area.centre())
        .chain(units.map(|u| u.pos))
        .next()
}
