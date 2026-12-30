// SPDX-License-Identifier: GPL-3.0-or-later
//! Computergegner.
//!
//! Er sieht die Welt nur durch den Nebel des Krieges ([`View`]) und gibt dieselben Befehle wie ein
//! Mensch, ohne Sondervorteile bei Bauzeit oder Schaden. Die Stufen ([`Difficulty`])
//! unterscheiden sich darin, wie schnell er entscheidet, wie viel er ausbaut und wie geschickt er
//! angreift. Nur die höchste bekommt zusätzlichen Nachschub ([`Difficulty::subsidy`]). Wie er
//! vorgeht und worauf er setzt, bestimmt die [`Strategy`]. Er rechnet nach
//! denselben Regeln wie der übrige Kern, deshalb kann er im Mehrspielermodus auf jedem Rechner
//! mitlaufen.

mod adapt;
mod annex;
mod assault;
mod care;
mod counter;
mod develop;
mod house;
mod landmark;
mod level;
mod progress;
mod raid;
mod recon;
mod strategy;
mod wings;
mod works;

use serde::{Deserialize, Serialize};

use crate::map::{Area, CELL_SIZE, Facing};
use crate::num::{Fx, Vec2};
use crate::rng::Rng;
use crate::rules::{Flight, Role, Rules, StructureType};
use crate::world::{
    Command, Depot, EntityId, Event, FIELD_SIZE, Order, PlayerCommand, PlayerId, Refusal,
    Structure, TICKS_PER_SECOND, Unit, View, World,
};
use adapt::Ledger;
use assault::Column;
use counter::{Merits, Sightings};
pub use level::Difficulty;
use level::{Provision, Style};
use raid::Raid;
use recon::{Orders, Threats};
use strategy::Expansion;
pub use strategy::{Focus, Stance, Strategy};

/// Feindliche Fahrzeuge in diesem Umkreis um ein eigenes Gebäude werden abgewehrt.
const ALARM_RADIUS: Fx = Fx::const_from_int(80);
/// So weit weg hilft er einem Verbündeten.
const ALLY_RADIUS: Fx = Fx::const_from_int(260);
/// Wer mehr Nachschub hat, als er verbauen kann, gibt in diesem Abstand einem armen Verbündeten ab.
const GENEROUS: u32 = 5000;
const POOR_ALLY: u32 = 800;
const GIFT: u32 = 1000;
const GIFT_INTERVAL: u32 = 15 * TICKS_PER_SECOND;
/// Ein Zentrum versorgt Lager in diesem Umkreis.
const SERVICE_RADIUS: Fx = Fx::const_from_int(80);
/// So nah an gegnerischen Gebäuden wird kein Nachschubzentrum gebaut.
const ENEMY_RADIUS: Fx = Fx::const_from_int(100);
/// Abstand der Front und des Sammelplatzes vom Startplatz. Weiter draußen stünden sich auf kleinen Karten zwei
/// Truppen so nah gegenüber, dass sie sich einzeln aufrieben, statt gesammelt anzugreifen.
const GATHER_DISTANCE: Fx = Fx::const_from_int(45);
/// So weit um den Sammelplatz soll kein eigenes Gebäude stehen, sonst versperrt die Truppe neuen Fahrzeugen die
/// Gassen.
const GATHER_ROOM: Fx = Fx::const_from_int(30);
/// Richtungen, in denen er den Sammelplatz sucht: geradeaus zum Gegner, dann 30 und 60 Grad zur Seite. Längs und
/// quer, in Prozent.
const GATHER_WAYS: [(i32, i32); 5] = [(100, 0), (87, 50), (87, -50), (50, 87), (50, -87)];
/// Er bleibt bei seinem Sammelplatz, bis ein anderer um so viele Gebäude freier ist oder die Front weiter weg
/// liegt. Sonst führe die Truppe zwischen zwei gleich guten hin und her.
const GATHER_INERTIA: usize = 2;
const GATHER_REACH: Fx = Fx::const_from_int(60);
/// Länger darf der Weg von der Basis dorthin nicht sein, etwa um einen See herum.
const GATHER_DETOUR: Fx = Fx::const_from_int(90);
/// Wer so nah an zwei Gebäuden zugleich steht, versperrt eine Gasse.
const LANE: Fx = Fx::const_from_int(12);
/// Hat sich der Sammelplatz weiter verschoben, bekommen auch die Fabriken den neuen.
const RALLY_SLACK: Fx = Fx::const_from_int(6);
/// Wer weiter vom Sammelplatz entfernt untätig herumsteht, wird zurückgeholt.
const GATHER_RADIUS: Fx = Fx::const_from_int(40);
/// So viele Ticks wartet er darauf, dass seine Truppe noch wächst.
const PATIENCE: u32 = 150 * TICKS_PER_SECOND;
/// Nach so langer Pause genügt ihm eine Welle von der Größe der ersten. Sonst wartete er auf eine
/// Übermacht, die nie kommt.
const LONGEST_PAUSE: u32 = 6 * 60 * TICKS_PER_SECOND;
/// So viele Zellen weit wird um den Wunschort herum ein Bauplatz gesucht.
const SITE_SEARCH: i32 = 16;
/// So nah am Lager muss jedes weitere Nachschubzentrum stehen.
const CENTRE_SEARCH: i32 = 16;
/// Nach so vielen Ticks sucht er dort noch einmal nach einem Bauplatz.
const SURVEY: u32 = 15 * TICKS_PER_SECOND;
/// Einen Fliegerhorst und eine Abwurfzone braucht niemand zu Fuß zu erreichen, sie dürfen weiter draußen liegen.
const BASE_SEARCH: i32 = 26;
/// Ein Lager mit weniger Kisten lohnt kein neues Zentrum. Sind alle versorgten Lager zusammen so
/// leer, wird es Zeit für das nächste.
const POOR_DEPOT: u32 = 60;
/// Zusätzliche Gebäude entstehen erst mit so viel Nachschub über den Baupreis hinaus.
const EXPANSION_RESERVE: u32 = 1000;
/// Ab diesem Vorrat wird ein zweites Fahrzeug vorbestellt.
const RICH: u32 = 3000;
/// So lange wartet er, bis er nach einem verlorenen Kundschafter den nächsten losschickt.
const SCOUT_PAUSE: u32 = 60 * TICKS_PER_SECOND;
/// In diesem Umkreis um ein freies Lager hält er Platz für ein Nachschubzentrum.
const DEPOT_ROOM: Fx = Fx::const_from_int(68);
/// Wer früh erweitert, tut es ab dieser Stärke der Truppe auch vor dem ersten großen Angriff.
const ARMY_FOR_EXPANSION: usize = 5;
/// So viel Truppe muss vor jedem Zentrum nach dem zweiten stehen, sonst fehlt sie beim ersten Angriff.
const ARMY_PER_CENTRE: usize = 15;
/// Je Förderturm braucht er so viel Truppe, damit er ihn halten kann, je Abwurfzone deutlich mehr.
const ARMY_PER_WELL: usize = 3;
const ARMY_PER_ZONE: usize = 10;
/// Sind die Lager auf seiner Seite nur noch zu so viel Prozent voll, sorgt er auch mit dieser kleinen Truppe vor.
const NEARLY_EMPTY: u32 = 30;
const LEAST_GUARD: usize = 3;
/// Teurere Pipelines lohnen sich nicht.
const LONGEST_PIPELINE: u32 = 1200;
/// So weit soll eine Stellung zum Gegner hin freies Schussfeld haben, und so viele Meter ist der Bauplatz
/// für jede von neun Richtungen weiter weg, in der ein Haus oder Felsen steht.
const FIELD_OF_FIRE: Fx = Fx::const_from_int(56);
const BLIND_SHOT: i32 = 5;
/// Pioniere bleiben so weit von Bewaffneten entfernt, wenn sie eine Pipeline flicken.
const DANGER_RADIUS: Fx = Fx::const_from_int(60);
/// Rollen, aus denen er seine Truppe zusammenstellt.
const ARMY: [Role; 9] = [
    Role::MainBattleTank,
    Role::InfantryFightingVehicle,
    Role::Infantry,
    Role::AntiTankTeam,
    Role::AttackDroneTeam,
    Role::Artillery,
    Role::AttackHelicopter,
    Role::AirDefence,
    Role::CombatDrone,
];
/// Wer Störangriffe fährt, baut Schützenpanzer mit diesem Anteil, bis der Trupp vollzählig ist.
const RAIDER_SHARE: usize = 6;
/// Ab dieser Stärke der Truppe kommt der erste Ausbau, für jeden weiteren braucht es mehr.
const FIRST_EXPANSION: usize = 2;
const NEXT_EXPANSION: usize = 2;
/// So viel Nachschub zählt bei der Stärke der Truppe als ein Panzer.
const TANK_WORTH: u32 = 1000;
/// Drohnen halten diesen Abstand zu den Angreifern, die sie begleiten.
const ESCORT_RADIUS: Fx = Fx::const_from_int(25);
/// Abstand der Punkte in Zellen, an denen er nach Lagern und versteckten Gegnern sucht.
const SEARCH_GRID: i32 = 8;

/// Ort auf der Karte, an dem der Computer nachsehen kann.
#[derive(Clone, Copy, Debug, Serialize, Deserialize)]
struct Lookout {
    at: Vec2,
    /// Tick, in dem er den Ort zuletzt eingesehen hat.
    seen: Option<u32>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Computer {
    player: PlayerId,
    level: Difficulty,
    strategy: Strategy,
    /// Folgt aus Stufe und Haltung
    style: Style,
    /// Seit welchem Tick er welche Strategie verfolgt
    history: Vec<(u32, Strategy)>,
    /// Wo die Partie begann. Hier entsteht auch eine verlorene Basis neu.
    home: Option<Vec2>,
    /// Dort wartet die Truppe gerade.
    gathering_place: Option<Vec2>,
    /// Ausgelost zu Beginn: wohin er sich wendet, wenn zwei Orte gleich gut sind
    luck: u64,
    lookouts: Vec<Lookout>,
    /// Fahrzeug, das nach Lagern sucht.
    scout: Option<EntityId>,
    /// Vorher fährt kein neuer Kundschafter los.
    next_scout: u32,
    /// Kampffahrzeuge, die gerade angreifen. Alle anderen schützen die Basis.
    attackers: Vec<EntityId>,
    /// Die nächste Welle, solange sie sich noch vor dem Ziel sammelt
    column: Option<Column>,
    raid: Option<Raid>,
    /// Vorher beginnt kein neuer Störangriff.
    next_raid: u32,
    waves: usize,
    /// Bilanz vor dem laufenden Angriff
    ledger: Option<Ledger>,
    /// Gescheiterte Angriffe nacheinander
    failures: u32,
    /// Tick des letzten Strategiewechsels
    changed: u32,
    sightings: Sightings,
    /// Größte Stärke der Reserve seit dem letzten Angriff und seit wann sie nicht mehr wächst
    peak: (usize, u32),
    /// Tick des letzten Angriffs
    last_wave: u32,
    threats: Threats,
    orders: Orders,
    surveys: Surveys,
}

/// Lager, an denen er nach einem Bauplatz gesucht hat: wann zuletzt, und ob es einen gibt
type Surveys = Vec<(EntityId, u32, bool)>;

impl Computer {
    /// Ein Gegner mit ausgewogener Haltung
    pub fn new(player: PlayerId, level: Difficulty, focus: Focus) -> Self {
        let stance = Stance::Balanced;
        Self::with(player, level, Strategy { stance, focus })
    }

    pub fn with(player: PlayerId, level: Difficulty, strategy: Strategy) -> Self {
        Self {
            player,
            level,
            strategy,
            style: level.style().with(strategy.stance),
            history: vec![(0, strategy)],
            home: None,
            gathering_place: None,
            luck: 0,
            lookouts: Vec::new(),
            scout: None,
            next_scout: 0,
            attackers: Vec::new(),
            column: None,
            raid: None,
            next_raid: 0,
            waves: 0,
            ledger: None,
            failures: 0,
            changed: 0,
            sightings: Sightings::default(),
            surveys: Surveys::new(),
            peak: (0, 0),
            last_wave: 0,
            threats: Threats::default(),
            orders: Orders::new(),
        }
    }

    pub fn player(&self) -> PlayerId {
        self.player
    }

    pub fn level(&self) -> Difficulty {
        self.level
    }

    /// Seit welchem Tick er welche Strategie verfolgt, die jetzige zuletzt
    pub fn history(&self) -> &[(u32, Strategy)] {
        &self.history
    }

    fn adopt(&mut self, strategy: Strategy, tick: u32) {
        self.strategy = strategy;
        self.style = self.level.style().with(self.strategy.stance);
        self.changed = tick;
        self.history.push((tick, strategy));
    }

    /// Befehle für den nächsten Tick, meistens keine.
    pub fn commands(&mut self, world: &World) -> Vec<PlayerCommand> {
        self.watch(world);
        // Mehrere Computergegner entscheiden in verschiedenen Ticks, nur zum ersten Mal gleichzeitig.
        let shifted = world.tick() + u32::from(self.player.0);
        if self.home.is_some() && !shifted.is_multiple_of(self.style.interval) {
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
                self.luck = Rng::new(view.luck() ^ u64::from(self.player.0)).next_u64();
                *self.home.insert(home)
            }
        };
        for lookout in &mut self.lookouts {
            if view.sees(lookout.at) {
                lookout.seen = Some(view.tick());
            }
        }

        let rules = view.rules();
        let foreign = view.units().filter(|u| view.is_foe(u.owner));
        for unit in foreign.filter(|u| !view.is_known_decoy(u)) {
            let kind = &rules.units[unit.kind];
            self.threats.air |= kind.flies() && kind.weapon.is_some();
            self.threats.wings |= kind.is_jet();
            self.threats.drones |= kind.has_drone() && kind.flies() || kind.drones.is_some();
            self.threats.guns |= kind.role == Role::Artillery;
        }
        // Wer einen Fliegerhorst sieht, muss nicht erst auf die Flugzeuge warten.
        let mut foreign = view.structures().filter(|s| view.is_foe(s.owner));
        self.threats.wings |= foreign.any(|s| rules.structures[s.kind].stands > 0);
        self.threats.air |= self.threats.wings;

        self.sightings.update(view);

        let lookouts = self.lookouts.clone();
        let mut turn = Turn::new(view, self.player, self.style, home, lookouts);
        let merits = self.sightings.merits(rules, |index| turn.best(ARMY[index]));
        let is_over = self.attackers.is_empty() && self.column.is_none() && self.ledger.is_some();
        self.reconsider(&turn, merits.as_ref(), is_over);
        turn.style = self.style;
        if self.waves > 0 {
            turn.style.musters = None;
        }
        turn.merits = merits.filter(|_| self.style.counters);
        turn.focus = self.strategy.focus;
        turn.threats = self.threats;
        turn.luck = self.luck;
        turn.gathering_place = turn.pick_gathering_place(self.gathering_place);
        self.gathering_place = Some(turn.gathering_place);
        turn.rival = turn.pick_rival(self.last_wave);
        turn.orders = std::mem::take(&mut self.orders);
        turn.surveys = std::mem::take(&mut self.surveys);
        turn.research();
        if !view.is_truce() {
            turn.strike();
        }
        turn.employ_engineers();
        turn.employ_trucks();
        turn.raise_supplies();
        turn.spend();
        turn.share();
        self.command_army(&mut turn);
        let hunters = self.raid.as_ref().map_or(&[][..], |raid| &raid.units);
        turn.concentrate_fire(hunters);
        turn.lay_smoke();
        if !view.is_truce() {
            turn.fly_sorties();
        }
        self.orders = std::mem::take(&mut turn.orders);
        self.surveys = std::mem::take(&mut turn.surveys);
        let player = self.player;
        let commands = turn.commands.into_iter();
        commands
            .map(|command| PlayerCommand { player, command })
            .collect()
    }

    /// Merkt sich, womit ihn der Gegner beschießt.
    fn watch(&mut self, world: &World) {
        let weapons = &world.rules().weapons;
        let is_own = |id: EntityId| {
            let unit = world.unit(id).map(|u| u.owner);
            unit.or(world.structure(id).map(|s| s.owner)) == Some(self.player)
        };
        for event in world.events() {
            match event {
                // Vor einem Schlag wird jeder gewarnt. Auch dagegen hilft Flugabwehr.
                Event::Strike { player, weapon, .. }
                    if world.teams().are_foes(*player, self.player) =>
                {
                    self.threats.air = true;
                    self.threats.drones |= weapons[*weapon].is_drone;
                }
                Event::Impact {
                    weapon,
                    hit: Some(id),
                    ..
                } if weapons[*weapon].flight == Flight::Ballistic && is_own(*id) => {
                    self.threats.guns = true;
                }
                _ => {}
            }
        }
    }

    fn command_army(&mut self, turn: &mut Turn) {
        let gathering_place = turn.gathering_place;
        for factory in turn.structures(makes_army) {
            let is_current = |at: Vec2| at.is_within(gathering_place, RALLY_SLACK);
            if !factory.rally.is_some_and(is_current) {
                turn.commands.push(Command::Rally {
                    structure: factory.id,
                    to: gathering_place,
                });
            }
        }

        let mut army = turn.army();
        // Wer keinen Nachwuchs mehr bekommt, schont sich nicht.
        let stations = if turn.can_grow() {
            turn.stations()
        } else {
            army.extend(turn.with_role(Role::ScoutVehicle));
            turn.set_silence(false);
            Vec::new()
        };
        let is_fit = |id: &EntityId| {
            let mut own = turn.units.iter();
            let unit = own.find(|u| u.id == *id);
            // Wer mitfährt, bleibt dabei.
            unit.is_some_and(|u| !u.is_outside() || !turn.gives_up(&stations, u))
        };
        self.attackers.retain(is_fit);
        if let Some(column) = &mut self.column {
            column.units.retain(is_fit);
        }
        if let Some(raid) = &mut self.raid {
            raid.units.retain(is_fit);
        }
        self.send_scout(turn, &army);
        let mut reserve: Vec<&Unit> = army
            .iter()
            .copied()
            .filter(|u| !self.is_away(u.id) && self.scout != Some(u.id))
            .collect();
        self.raid = turn.raid(self.raid.take(), &mut self.next_raid, &mut reserve);
        // Wer selbst in Ruhe gelassen wird, hilft dem nächsten Verbündeten.
        let intruder = turn.intruder().or_else(|| turn.plight_of_ally());
        let intruder = intruder.filter(|_| !turn.view.is_truce());
        if intruder.is_none() {
            let patients: Vec<_> = reserve
                .iter()
                .filter_map(|u| Some((*u, turn.haven(&stations, u)?)))
                .collect();
            reserve.retain(|u| !patients.iter().any(|(patient, _)| patient.id == u.id));
            turn.send_to_care(&stations, &patients);
            turn.occupy(&mut reserve);
        }
        if let Some(intruder) = intruder {
            turn.attack_towards(reserve.into_iter(), intruder);
        } else if self.column.is_none() && self.is_time_to_attack(turn, &reserve) {
            turn.mount(&reserve);
            self.waves += 1;
            self.peak = (0, turn.view.tick());
            self.last_wave = turn.view.tick();
            self.ledger.get_or_insert_with(|| Ledger::open(turn));
            turn.rival = turn.pick_rival(self.last_wave);
            let goal = turn.target(turn.gathering_place);
            let goal = goal.filter(|_| turn.style.gathers && turn.can_grow());
            self.column = goal.and_then(|goal| turn.form_column(&reserve, goal));
            if self.column.is_none() {
                self.attackers.extend(reserve.iter().map(|u| u.id));
            }
        } else {
            turn.man_works(&mut reserve);
            turn.man_houses(&mut reserve);
            let lanes = turn.structures(is_base);
            let is_stray = |at: Vec2| {
                let near = lanes.iter().filter(|s| s.area.is_within(at, LANE));
                let blocks = !at.is_within(gathering_place, GATHER_ROOM / 2) && near.count() >= 2;
                blocks || !at.is_within(gathering_place, GATHER_RADIUS)
            };
            let strays = reserve.iter().filter(|u| is_idle(u) && is_stray(u.pos));
            let units: Vec<EntityId> = strays.map(|u| u.id).collect();
            turn.order_move(units, gathering_place, false);
        }

        if let Some(column) = self.column.take() {
            if turn.march(&column) {
                self.attackers.extend(column.units);
            } else {
                self.column = Some(column);
            }
        }
        let attackers = army.iter().filter(|u| self.attackers.contains(&u.id));
        let mut attackers: Vec<&Unit> = attackers.copied().collect();
        let marching = self.column.iter().flat_map(|c| &c.units);
        let marching: Vec<EntityId> = marching.chain(&self.attackers).copied().collect();
        turn.dismount(&marching);
        let lead = turn.lead(&attackers);
        if lead.is_some_and(|lead| turn.can_grow() && turn.is_outmatched(&attackers, lead)) {
            let home = turn.gathering_place;
            turn.order_move(std::mem::take(&mut self.attackers), home, false);
            attackers.clear();
        }
        let waiting = attackers.iter().copied();
        let waiting: Vec<&Unit> = waiting
            .filter(|u| is_idle(u) && !turn.waits_for_squad(u))
            .collect();
        if let Some(target) = waiting.first().and_then(|u| turn.target(u.pos)) {
            turn.attack_towards(waiting.into_iter(), target);
        }
        let lead = self.escort(turn, &attackers);
        if turn.can_grow() {
            turn.post_scouts(lead, self.scout);
        }
    }

    /// Ist die Einheit mit einem Angriff unterwegs?
    fn is_away(&self, id: EntityId) -> bool {
        let column = self.column.iter().flat_map(|c| &c.units);
        let raid = self.raid.iter().flat_map(|r| &r.units);
        self.attackers
            .iter()
            .chain(column)
            .chain(raid)
            .any(|u| *u == id)
    }

    /// Drohnen fliegen mit der Spitze des Angriffs, damit die Artillerie etwas sieht. Liefert, wo
    /// die Spitze ist.
    fn escort(&self, turn: &mut Turn, attackers: &[&Unit]) -> Option<Vec2> {
        let lead = turn.lead(attackers)?;
        let drones = turn.with_role(Role::ReconDrone);
        let drones = drones
            .filter(|u| self.scout != Some(u.id) && !u.pos.is_within(lead, ESCORT_RADIUS))
            .map(|u| u.id)
            .collect();
        turn.order_move(drones, lead, false);
        Some(lead)
    }

    /// Lässt ein Fahrzeug nach Lagern suchen, sobald kein bekanntes mehr frei ist.
    fn send_scout(&mut self, turn: &mut Turn, army: &[&Unit]) {
        let now = turn.view.tick();
        let mut scouts = army.to_vec();
        scouts.extend(turn.with_role(Role::ReconDrone));
        scouts.extend(turn.with_role(Role::ScoutVehicle));
        let is_lost = |id| !scouts.iter().any(|u| u.id == id);
        if self.scout.is_some_and(is_lost) {
            self.scout = None;
            self.next_scout = now + SCOUT_PAUSE;
        }
        // Ist nichts mehr zu gewinnen, wird jedes Fahrzeug für den Angriff gebraucht.
        let blocked = turn.unbuildable_depot();
        let is_curious = blocked.is_some() || turn.free_depots().is_empty() || turn.lacks_oil();
        let goal = blocked.or_else(|| turn.unexplored_place());
        let Some(goal) = goal.filter(|_| is_curious && turn.can_grow()) else {
            self.scout = None;
            return;
        };
        let current = scouts.iter().find(|u| self.scout == Some(u.id));
        let sent = match current {
            Some(scout) => is_idle(scout).then_some(scout),
            None if now < self.next_scout => None,
            // Drohnen und Spähwagen sind dafür gemacht. Schützenpanzer sehen weiter als Panzer
            // und kosten weniger.
            None => scouts
                .iter()
                .filter(|u| !self.is_away(u.id))
                .min_by_key(|u| {
                    let rank = match turn.role(u) {
                        Role::ReconDrone => 0,
                        Role::ScoutVehicle => 1,
                        Role::InfantryFightingVehicle => 2,
                        Role::MainBattleTank => 3,
                        _ => 4,
                    };
                    (rank, (u.pos - goal).length_sq_raw(), u.id)
                }),
        };
        if let Some(scout) = sent {
            self.scout = Some(scout.id);
            turn.order_move(vec![scout.id], goal, false);
        }
    }

    fn is_time_to_attack(&mut self, turn: &Turn, reserve: &[&Unit]) -> bool {
        let wave = self.style.first_wave + self.waves * self.style.wave_growth;
        // Wer noch unterwegs ist, zählt zur Obergrenze. Mehr Reserve kommt also nicht zusammen.
        let units = turn.units.iter().copied();
        let away = turn.strength(units.filter(|u| self.is_away(u.id)));
        let wave = wave.min(self.style.army.saturating_sub(away + 1));
        let peace_is_over = turn.view.tick() >= self.style.peace && !turn.view.is_truce();
        let strength = turn.strength(reserve.iter().copied());
        let now = turn.view.tick();
        if strength > self.peak.0 {
            self.peak = (strength, now);
        }
        // Wächst die Truppe schon lange nicht mehr, wird sie es auch später nicht tun.
        let is_stuck = now - self.peak.1 > PATIENCE && strength * 2 >= self.style.first_wave;
        // Und wer nach verlustreichen Angriffen nur langsam wieder zu Kräften kommt, begnügt sich
        // mit der Stärke des ersten.
        let is_late = now - self.last_wave > LONGEST_PAUSE && strength >= self.style.first_wave;
        // Wer keine Verstärkung mehr bekommt, wartet auch nicht darauf.
        let ready = peace_is_over && (strength >= wave || is_stuck || is_late) || !turn.can_grow();
        ready && !reserve.is_empty()
    }
}

/// Gehört es zur Basis und nicht zu den Stellungen davor?
fn is_base(structure: &StructureType) -> bool {
    structure.armament.is_none() && structure.garrison == 0
}

/// Entstehen in dem Gebäude Kampfeinheiten?
fn makes_army(structure: &StructureType) -> bool {
    ARMY.iter().any(|role| structure.produces.contains(role))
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
    focus: Focus,
    merits: Option<Merits>,
    threats: Threats,
    orders: Orders,
    surveys: Surveys,
    luck: u64,
    /// Dort wartet die Truppe auf den nächsten Angriff.
    gathering_place: Vec2,
    /// Wen die laufende Angriffswelle trifft, wenn es mehrere Gegner gibt
    rival: Option<PlayerId>,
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
            units: view
                .units()
                .filter(|u| u.owner == player && u.is_real())
                .collect(),
            supplies: view.player().supplies,
            engineers: Vec::new(),
            focus: Focus::Armour,
            merits: None,
            threats: Threats::default(),
            orders: Orders::new(),
            surveys: Surveys::new(),
            luck: 0,
            gathering_place: home,
            rival: None,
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

    /// Alle Kampfeinheiten, die gerade Befehle annehmen, also ohne Besatzungen. Spähwagen sollen
    /// nicht kämpfen.
    fn army(&self) -> Vec<&'a Unit> {
        let units = self.units.iter().copied().filter(|u| u.is_outside());
        units.filter(|u| ARMY.contains(&self.role(u))).collect()
    }

    /// Wert der Einheiten, in Panzern gerechnet.
    fn strength(&self, units: impl Iterator<Item = &'a Unit>) -> usize {
        let worth: u32 = units.map(|u| self.rules.units[u.kind].cost).sum();
        (worth / TANK_WORTH) as usize
    }

    /// Eigene Gebäude, auch unfertige. Pipelines zählen hier nicht.
    fn structures(&self, wanted: impl Fn(&StructureType) -> bool) -> Vec<&'a Structure> {
        let structures = self.view.structures().filter(|s| s.form.is_building());
        structures
            .filter(|s| s.owner == self.player && wanted(&self.rules.structures[s.kind]))
            .collect()
    }

    /// Eigene Stücke von Pipelines.
    fn pipes(&self) -> impl Iterator<Item = (&'a Structure, EntityId)> {
        let own = self.view.structures().filter(|s| s.owner == self.player);
        own.filter_map(|s| Some((s, s.feeds?)))
    }

    /// Entdeckte Gebäude der Gegner ohne Pipelines.
    fn enemy_structures(&self) -> impl Iterator<Item = &'a Structure> {
        let structures = self.view.structures();
        structures.filter(|s| self.view.is_foe(s.owner) && s.form.is_building())
    }

    /// Sichtbare Einheiten der Gegner, die etwas ausrichten können. Drohnen und Transportflugzeuge
    /// lohnen keinen Marsch, und Flugzeugen läuft niemand nach.
    fn enemy_units(&self) -> impl Iterator<Item = &'a Unit> {
        let foreign = self.view.units().filter(|u| self.view.is_foe(u.owner));
        // Auf eine Attrappe fällt er herein, bis er sie aus der Nähe gesehen hat.
        let foreign = foreign.filter(|u| !self.view.is_known_decoy(u));
        foreign.filter(|u| !self.role(u).is_guest() && u.wing.is_none())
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
        // Wer an einer Pipeline arbeitet, macht von selbst mit dem nächsten Stück weiter.
        let mut served: Vec<EntityId> = self
            .pipes()
            .filter(|(s, _)| worked_on.contains(&s.id))
            .map(|(_, well)| well)
            .collect();
        let mut structures = self.structures(|_| true);
        structures.extend(self.pipes().map(|(s, _)| s));
        for structure in structures {
            let is_site = !structure.is_complete(self.rules);
            if !structure.needs_work(self.rules) || worked_on.contains(&structure.id) {
                continue;
            }
            if let Some(well) = structure.feeds {
                if served.contains(&well) || self.is_dangerous(structure.area.centre()) {
                    continue;
                }
                served.push(well);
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
        self.work_in_the_field(&worked_on, &mut free);
        self.mend_landmarks(&mut free);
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

    /// Kommt auch ohne Transporter Nachschub herein?
    fn has_steady_income(&self) -> bool {
        let sources = self.structures(|t| t.well.is_some() || t.airdrop.is_some());
        sources.iter().any(|s| s.is_complete(self.rules))
    }

    /// Kommt Nachschub herein?
    fn has_income(&self) -> bool {
        if self.has_steady_income() {
            return true;
        }
        let mut trucks = self.with_role(Role::SupplyTruck);
        trucks.any(|u| matches!(u.order, Order::Supply { .. }))
            && !self.structures(|t| t.takes_supplies).is_empty()
    }

    /// Beste eigene Einheit mit dieser Rolle, die es schon gibt. Als Maß gilt der Preis.
    fn best(&self, role: Role) -> Option<usize> {
        let player = self.view.player();
        let units = self.rules.units.iter().enumerate();
        units
            .filter(|(index, u)| u.role == role && player.may_build(self.rules, *index))
            .max_by_key(|(index, u)| (u.cost, std::cmp::Reverse(*index)))
            .map(|(index, _)| index)
    }

    /// Preis der besten eigenen Einheit mit dieser Rolle.
    fn price(&self, role: Role) -> u32 {
        let kind = self.best(role);
        kind.map_or(0, |kind| self.rules.units[kind].cost)
    }

    /// Verkauft ein entbehrliches Gebäude, wenn sonst nichts mehr geht: für den ersten neuen
    /// Transporter, für ein neues Nachschubzentrum oder, wenn auch das nicht mehr reicht oder alle
    /// Lager leer sind, für die letzten Panzer.
    fn raise_supplies(&mut self) {
        // Wer Öl fördert, kann warten.
        if self.has_steady_income() {
            return;
        }
        let is_truck = |r: Role| r == Role::SupplyTruck;
        let has_truck = self.with_role(Role::SupplyTruck).next().is_some();
        let factories = self.structures(|t| t.produces.contains(&Role::MainBattleTank));
        let is_left = !self.view.depots().is_empty();
        let has_centre = !self.structures(|t| t.takes_supplies).is_empty();
        let new_start = self.can_start_over().filter(|_| is_left && !has_centre);
        let (needed, price) = match self.supplied_depots().first() {
            Some(_) if has_truck || self.queued(is_truck) > 0 => return,
            Some((centre, _)) => (Some(*centre), Some(self.price(Role::SupplyTruck))),
            None if is_left && has_centre => return,
            None if new_start.is_some() => new_start.unzip(),
            // Vielleicht findet der Kundschafter noch eines.
            None if self.unexplored_place().is_some() && !self.army().is_empty() => return,
            None => {
                let price = self.price(Role::InfantryFightingVehicle);
                (factories.first().copied(), Some(price))
            }
        };
        let Some(needed) = needed.filter(|_| price.is_some_and(|price| self.supplies < price))
        else {
            return;
        };
        let spare = self
            .structures(|_| true)
            .into_iter()
            .filter(|s| s.id != needed.id && s.alarm(self.view.tick()) == 0)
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

    /// Reicht alles zusammen noch für einen Pionier und ein Nachschubzentrum? Liefert die Zentrale, die
    /// dafür stehen bleiben muss, und den Preis.
    fn can_start_over(&self) -> Option<(&'a Structure, u32)> {
        let headquarters = self.structures(|t| t.produces.contains(&Role::Engineer));
        let headquarters = *headquarters.first()?;
        let (_, centre) = self.structure_kind(|t| t.takes_supplies)?;
        let engineer = match self.with_role(Role::Engineer).next() {
            Some(_) => 0,
            None => self.price(Role::Engineer),
        };
        let others = self.structures(|_| true).into_iter();
        let others = others.filter(|s| s.id != headquarters.id);
        let worth: u32 = others.map(|s| s.refund(self.rules)).sum();
        let price = engineer + centre.cost;
        (self.supplies + worth >= price).then_some((headquarters, price))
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
        if self.style.opens_wide && centres == 1 {
            self.build_centre()?;
        }
        self.produce_trucks(2)?;
        let factory_power = self.structure_kind(is_factory).map_or(0, |(_, t)| t.power);
        self.build_power(if factories == 0 { factory_power } else { 0 })?;
        if factories == 0 {
            self.build_factory()?;
        }
        self.produce_trucks(self.style.trucks)?;
        // Sonst träfe ihn die erste Welle eines schnelleren Gegners, während er noch ausbaut.
        let is_early = self.expands_now();
        if is_early
            && factories > 0
            && centres >= self.style.centres.min(2)
            && self.strength(self.army().into_iter()) >= ARMY_FOR_EXPANSION
        {
            self.expand()?;
        }
        let musters = self.style.musters;
        if musters.is_some_and(|from| self.view.tick() >= from)
            && self.strength(self.army().into_iter()) < self.style.first_wave
        {
            // Eine Werkstatt bringt schon den ersten Verletzten zurück und zählt darum zur Truppe.
            self.provide_care()?;
            self.produce_army()?;
        }

        // Auf großen Karten bohrt mancher nach Öl, bevor er sich ausbreitet. Täten alle dasselbe, entschiede
        // auf jedem Startplatz immer dieselbe Kleinigkeit.
        if self.view.starts().len() > 2 && self.luck & 2 != 0 {
            self.drill()?;
        }

        // Neue Zentren, bevor die alten Lager leer sind. Eines genügt auf einmal.
        let supplied = self.supplied_depots();
        let near = supplied.iter().filter(|(c, d)| serves(c, d));
        let boxes: u32 = near.map(|(_, depot)| depot.boxes).sum();
        let is_building = self
            .structures(is_centre)
            .iter()
            .any(|c| !c.is_complete(self.rules));
        let guard = self.strength(self.army().into_iter());
        let wants_more = centres < self.style.centres
            && self.army().len() >= 2 * centres
            && guard >= ARMY_PER_CENTRE * centres.saturating_sub(1);
        if centres > 0 && !is_building && (boxes < POOR_DEPOT || wants_more) {
            self.build_centre()?;
        }
        self.provide_income()?;
        let is_engineer = |r: Role| r == Role::Engineer;
        let engineers = self.with_role(Role::Engineer).count() + self.queued(is_engineer);
        if engineers < self.style.engineers && self.supplies > RICH * 2 {
            self.produce(Role::Engineer, |_| true)?;
        }
        self.connect_wells();
        self.study()?;
        self.drill()?;
        self.expand()?;
        self.provide_care()?;
        self.extend()?;
        self.develop()?;
        self.fortify()?;
        self.dig_in()?;
        self.call_flights()?;
        self.equip_scouts()?;
        self.equip_wings()?;
        self.produce_army()
    }

    /// Geht der nächste Ausbau den Panzern vor?
    fn expands_now(&self) -> bool {
        self.style.expands_early || self.style.starts_on_focus && !self.is_on_focus()
    }

    /// Reihenfolge der Ausbauten
    fn plan(&self) -> [Expansion; 4] {
        let mut plan = self.focus.expansions();
        if self.style.has_early_barracks && self.has_open_landmarks() {
            // Nur Trupps können sie besetzen.
            plan.sort_by_key(|e| *e != Expansion::Barracks);
        }
        plan
    }

    /// Hat er das Gebäude, das als erstes auf dem Plan steht?
    fn is_on_focus(&self) -> bool {
        let role = match self.plan()[0] {
            Expansion::Factory => return true,
            Expansion::Barracks => Role::Infantry,
            Expansion::Airfield => Role::AttackHelicopter,
        };
        !self.structures(|t| t.produces.contains(&role)).is_empty()
    }

    /// Baut das nächste Gebäude nach dem Plan des Schwerpunkts, sobald die Truppe groß genug ist.
    fn expand(&mut self) -> Option<()> {
        let count = |turn: &Self, role| turn.structures(|t| t.produces.contains(&role)).len();
        let mut built = [
            count(self, Role::MainBattleTank),
            count(self, Role::Infantry),
            count(self, Role::AttackHelicopter),
        ];
        // Das erste Werk steht schon außerhalb des Plans.
        let Some(more) = built[0].checked_sub(1) else {
            return Some(());
        };
        built[0] = more;
        let is_early = self.expands_now();
        let reserve = if is_early { 0 } else { EXPANSION_RESERVE };
        let limits = [self.style.factories - 1, 1, self.style.airfields];
        let mut planned = [0; 3];
        let mut needed = FIRST_EXPANSION;
        for expansion in self.plan() {
            let (kind, role) = match expansion {
                Expansion::Factory => (0, Role::MainBattleTank),
                Expansion::Barracks => (1, Role::Infantry),
                Expansion::Airfield => (2, Role::AttackHelicopter),
            };
            planned[kind] += 1;
            if planned[kind] > limits[kind] {
                continue;
            }
            if built[kind] < planned[kind] {
                if self.strength(self.army().into_iter()) >= needed {
                    let wanted = |t: &StructureType| t.produces.contains(&role);
                    self.build_with_power(wanted, self.home, reserve)?;
                }
                break;
            }
            needed += NEXT_EXPANSION;
        }
        Some(())
    }

    /// Bekannte Ölfelder ohne Turm, die nächsten zuerst.
    fn free_fields(&self) -> Vec<Vec2> {
        let is_free = |at: &Vec2| {
            let mut structures = self.view.structures();
            !structures.any(|s| !s.form.lies_flat() && s.area.contains(*at))
                && !self.is_near_enemy(*at)
        };
        let mut fields: Vec<Vec2> = self.view.oil_fields().filter(is_free).collect();
        fields.sort_unstable_by_key(|at| ((*at - self.home).length_sq_raw(), self.tie(*at)));
        fields
    }

    /// Fehlt ihm noch ein Ölfeld, das er nicht kennt?
    fn lacks_oil(&self) -> bool {
        self.structures(|t| t.well.is_some()).len() < self.style.wells
            && self.free_fields().is_empty()
    }

    /// Nächstes freies Ölfeld, das sich gefahrlos erreichen lässt
    fn open_field(&self) -> Option<Vec2> {
        self.free_fields().into_iter().find(|at| {
            let area = Area::around(*at, FIELD_SIZE);
            !self.is_dangerous(*at) && is_reachable(self.view, self.home, area)
        })
    }

    /// Förderturm auf dem nächsten freien Ölfeld.
    fn drill(&mut self) -> Option<()> {
        let is_well = |t: &StructureType| t.well.is_some();
        let count = self.structures(is_well).len();
        let strength = self.strength(self.army().into_iter());
        if count >= self.style.wells || strength < ARMY_PER_WELL * count + FIRST_EXPANSION {
            return Some(());
        }
        match self.open_field() {
            Some(field) => self.build_with_power(is_well, field, EXPANSION_RESERVE / 2),
            None => Some(()),
        }
    }

    /// Schließt fertige Türme an oder flickt ihre Pipelines, solange Pioniere frei sind.
    fn connect_wells(&mut self) {
        for well in self.structures(|t| t.well.is_some()) {
            if self.engineers.is_empty() {
                return;
            }
            let Ok(plan) = self.view.plan_pipeline(well.id) else {
                continue;
            };
            // Ohne neue Stücke wird nur gearbeitet, das regelt `employ_engineers`.
            let worthwhile = 1..=LONGEST_PIPELINE;
            let reserve = EXPANSION_RESERVE / 2;
            if !worthwhile.contains(&plan.cost)
                || self.supplies < plan.cost + reserve
                || self.is_dangerous(well.area.centre())
            {
                continue;
            }
            self.supplies -= plan.cost;
            self.engineers.pop();
            self.commands.push(Command::Pipeline { structure: well.id });
        }
    }

    /// Abwurfzonen, sobald die Truppe groß genug ist.
    fn call_flights(&mut self) -> Option<()> {
        let is_zone = |t: &StructureType| t.airdrop.is_some();
        let count = self.structures(is_zone).len();
        let strength = self.strength(self.army().into_iter());
        if count < self.style.zones && strength >= ARMY_PER_ZONE * (count + 1) {
            self.build_with_power(is_zone, self.home, EXPANSION_RESERVE)?;
        }
        Some(())
    }

    /// Gehen die Lager auf seiner Seite zur Neige, kommt jetzt, was danach noch Nachschub bringt: Öl, und wenn es
    /// davon nicht mehr gibt, Versorgungsflüge. Darauf spart er, solange noch genug hereinkommt.
    fn provide_income(&mut self) -> Option<()> {
        let Some(Provision { from, guard }) = self.style.provides else {
            return Some(());
        };
        let left = self.view.home_stock().unwrap_or(100);
        let guard = if left <= NEARLY_EMPTY {
            LEAST_GUARD
        } else {
            guard
        };
        if left > from
            || self.strength(self.army().into_iter()) < guard
            || self.engineers.is_empty()
            || self.intruder().is_some()
        {
            return Some(());
        }
        let is_well = |t: &StructureType| t.well.is_some();
        let is_zone = |t: &StructureType| t.airdrop.is_some();
        let lifts = |t: &StructureType| t.produces.contains(&Role::AttackHelicopter);
        if self.structures(is_well).len() < self.style.wells
            && let Some(field) = self.open_field()
        {
            return self.save_for(is_well, field);
        }
        // Ohne Heeresflugplatz gibt es keine Abwurfzone.
        if self.structures(lifts).is_empty() {
            return self.save_for(lifts, self.home);
        }
        let zones = self.structures(is_zone);
        if zones.len() < self.style.zones && zones.iter().all(|z| z.is_complete(self.rules)) {
            return self.save_for(is_zone, self.home);
        }
        Some(())
    }

    /// Baut das Gebäude, sobald der Nachschub dafür reicht. Bis dahin wartet alles Unwichtigere (`None`).
    fn save_for(&mut self, wanted: impl Fn(&StructureType) -> bool, near: Vec2) -> Option<()> {
        let Some((kind, structure)) = self.structure_kind(&wanted) else {
            return Some(());
        };
        let site = self.view.placement(kind, self.home, Facing::default());
        if matches!(site, Err(Refusal::Requires(_))) {
            return Some(());
        }
        if self.supplies < structure.cost {
            return (!self.has_income()).then_some(());
        }
        self.build_with_power(wanted, near, 0)
    }

    /// Stehen dort bewaffnete Gegner?
    fn is_dangerous(&self, at: Vec2) -> bool {
        let mut armed = self.enemy_units();
        armed.any(|u| {
            self.rules.units[u.kind].weapon.is_some() && u.pos.is_within(at, DANGER_RADIUS)
        })
    }

    /// Stellungen auf der Seite des Gegners.
    fn fortify(&mut self) -> Option<()> {
        let strength = self.strength(self.army().into_iter());
        let front = self.front();
        let against_air = if self.threats.air {
            self.style.posts
        } else {
            0
        };
        for (role, wanted) in [
            (Role::AirDefence, against_air),
            (Role::AntiTankTeam, self.style.posts),
        ] {
            let is_post = |t: &StructureType| t.armament == Some(role);
            let count = self.structures(is_post).len();
            if count < wanted && strength >= 4 * (count + 1) {
                self.build_with_power(is_post, front, EXPANSION_RESERVE)?;
            }
        }
        Some(())
    }

    /// Baut ein Gebäude, und vorher den Strom dafür, wenn danach noch `reserve` übrig bleibt.
    fn build_with_power(
        &mut self,
        wanted: impl Fn(&StructureType) -> bool,
        near: Vec2,
        reserve: u32,
    ) -> Option<()> {
        let Some((kind, structure)) = self.structure_kind(&wanted) else {
            return Some(());
        };
        let site = self.view.placement(kind, self.home, Facing::default());
        if matches!(site, Err(Refusal::Requires(_))) || self.supplies < structure.cost + reserve {
            return Some(());
        }
        self.build_power(structure.power.min(0))?;
        // Wer nach unten schießt, braucht freies Schussfeld zum Gegner hin.
        let is_gun = structure.garrison > 0 || structure.armament == Some(Role::AntiTankTeam);
        let (view, front) = (self.view, self.enemy_direction());
        self.build(wanted, near, |site| {
            let blind = if is_gun {
                view.blind_shots(site, front, FIELD_OF_FIRE)
            } else {
                0
            };
            Fx::from_num(blind * BLIND_SHOT)
        })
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
        let limit = if self.supplies > RICH * 2 { 2 } else { 1 };
        let producer = self
            .structures(|t| t.produces.contains(&role))
            .into_iter()
            .filter(|s| s.is_complete(self.rules) && s.queue.len() < limit && place(s))
            .min_by_key(|s| (s.queue.len(), s.id));
        let Some(structure) = producer else {
            return Some(());
        };
        let Some(kind) = self.best(role) else {
            return Some(());
        };
        if self.pay(self.rules.units[kind].cost)? {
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

    /// Hält alle Werke beschäftigt und nähert sich dabei [`Focus::mix`]. Was schon
    /// reichlich da ist, bauen nur die Fahrzeugwerke, die nie stillstehen sollen.
    fn produce_army(&mut self) -> Option<()> {
        let mut index = 0..ARMY.len();
        let carriers = self.with_role(Role::InfantryFightingVehicle).count();
        let quick = if carriers <= self.style.raiders && self.style.raiders > 0 {
            RAIDER_SHARE
        } else {
            0
        };
        let mix = self.focus.mix().map(|(role, share)| {
            let is_quick = role == Role::InfantryFightingVehicle;
            let share = if is_quick { share.max(quick) } else { share };
            let merit = self.merits.as_ref().zip(index.next()).map(|(m, i)| m[i]);
            match role {
                Role::AirDefence if !self.threats.air => (role, 0),
                _ if self.best(role).is_none() => (role, 0),
                // Flugabwehr richtet sich nach dem, was fliegt, nicht nach dem ganzen Heer.
                Role::AirDefence => (role, share * 100),
                _ => (
                    role,
                    share * merit.map_or(100, |merit| lean(merit) as usize),
                ),
            }
        });
        let mut counts =
            mix.map(|(role, _)| self.with_role(role).count() + self.queued(|r| r == role));
        let whole: usize = mix.iter().map(|(_, share)| share).sum();
        let mut strength = self.strength(self.army().into_iter());
        let has_factory = !self
            .structures(|t| t.produces.contains(&Role::MainBattleTank))
            .is_empty();
        // Zivile Gebäude besetzen nur Trupps. Einen gibt es darum auch noch, wenn die Truppe schon steht.
        let walks = |r: Role| r == Role::Infantry;
        let squads = self.with_role(Role::Infantry).count() + self.queued(walks);
        let lacks_squad = squads == 0 && self.style.landmarks > 0 && self.has_open_landmarks();
        for producer in self.structures(makes_army) {
            let kind = &self.rules.structures[producer.kind];
            if strength >= self.style.army
                && !(lacks_squad && kind.produces.contains(&Role::Infantry))
            {
                continue;
            }
            // Ohne Einnahmen gibt es, was noch bezahlbar ist.
            let affordable = |role| self.price(role) <= self.supplies || self.has_income();
            let choice = (0..mix.len())
                .filter(|i| mix[*i].1 > 0 && kind.produces.contains(&mix[*i].0))
                .filter(|i| affordable(mix[*i].0))
                .min_by_key(|i| ((counts[*i] + 1) * 10_000 / mix[*i].1, *i));
            let Some(choice) = choice else {
                continue;
            };
            let (role, share) = mix[choice];
            let total: usize = counts.iter().sum();
            let is_factory = kind.produces.contains(&Role::MainBattleTank);
            // Ohne Fahrzeugwerk muss reichen, was die übrigen liefern.
            if has_factory && !is_factory && counts[choice] * whole > share * (total + 2) {
                continue;
            }
            let orders = self.commands.len();
            self.produce(role, |s| s.id == producer.id)?;
            if self.commands.len() > orders {
                counts[choice] += 1;
                strength += (self.price(role) / TANK_WORTH) as usize;
            }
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

    /// Liegt der Ort bei einem bekannten Gebäude des Gegners? Fördertürme stehen weit verstreut und
    /// sagen nichts darüber, wo er stark ist.
    fn is_near_enemy(&self, at: Vec2) -> bool {
        self.enemy_structures()
            .filter(|s| self.rules.structures[s.kind].well.is_none())
            .any(|s| s.area.is_within(at, ENEMY_RADIUS))
    }

    /// Bekannte Lager, die sich lohnen und noch niemand nutzt, die nächsten zuerst.
    fn free_depots(&self) -> Vec<&'a Depot> {
        // Auch an den Lagern der Verbündeten ist kein Platz mehr.
        let allied = self
            .view
            .structures()
            .filter(|s| self.view.is_ally(s.owner));
        let is_centre = |s: &&Structure| self.rules.structures[s.kind].takes_supplies;
        let centres: Vec<&Structure> = allied.filter(is_centre).collect();
        let mut depots: Vec<&Depot> = self.view.depots().iter().collect();
        depots.retain(|depot| {
            depot.boxes >= POOR_DEPOT
                && !centres.iter().any(|c| serves(c, depot))
                && !self.is_near_enemy(depot.area.centre())
        });
        let way = |d: &Depot| d.area.centre() - self.home;
        depots.sort_unstable_by_key(|d| (way(d).length_sq_raw(), self.tie(d.area.centre())));
        depots
    }

    /// Nächster unerkundeter Ort, an dem noch ein Lager liegen könnte.
    fn unexplored_place(&self) -> Option<Vec2> {
        let places = self.lookouts.iter().map(|l| l.at);
        places
            .filter(|at| !self.view.has_explored(*at) && !self.is_near_enemy(*at))
            .min_by_key(|at| ((*at - self.home).length_sq_raw(), self.tie(*at)))
    }

    /// Nächstes freies Lager, an dem noch kein Bauplatz bekannt ist. Meistens ist dort nicht genug erkundet.
    fn unbuildable_depot(&self) -> Option<Vec2> {
        let is_bad = |d: &&Depot| {
            self.surveys
                .iter()
                .any(|(id, _, fits)| *id == d.id && !fits)
        };
        let depots = self.free_depots();
        let first = depots.first().copied();
        first.filter(is_bad).map(|d| d.area.centre())
    }

    /// Gibt es an dem Lager Platz für ein Nachschubzentrum? Ohne die Frage sparte er umsonst darauf.
    fn has_room(&mut self, depot: &Depot) -> bool {
        let now = self.view.tick();
        self.surveys.retain(|(_, tick, _)| now - *tick < SURVEY);
        if let Some((.., fits)) = self.surveys.iter().find(|(id, ..)| *id == depot.id) {
            return *fits;
        }
        let Some((kind, _)) = self.structure_kind(|t| t.takes_supplies) else {
            return false;
        };
        let (at, facing) = (depot.area.centre(), Facing::default());
        let sites = self.view.sites_around(kind, at, CENTRE_SEARCH, facing);
        self.surveys.push((depot.id, now, !sites.is_empty()));
        !sites.is_empty()
    }

    /// Nachschubzentrum am nächsten freien Lager.
    fn build_centre(&mut self) -> Option<()> {
        let mut depots = self.free_depots().into_iter();
        let (view, home) = (self.view, self.home);
        let depot = depots.find(|d| self.has_room(d) && is_reachable(view, home, d.area));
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
        let own = self.structures(|_| true).into_iter();
        let current: i32 = own.map(|s| s.power(self.rules)).sum();
        if current + planned >= 0 || self.boost_power()? {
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
        // An freien Lagern soll noch ein Nachschubzentrum Platz finden.
        let mut reserved = self.free_depots();
        if structure.takes_supplies {
            reserved.clear();
        }
        let crowding = |site: Vec2| {
            let is_reserved = |d: &&Depot| d.area.centre().is_within(site, DEPOT_ROOM);
            Fx::from_num(if reserved.iter().any(is_reserved) {
                40
            } else {
                0
            })
        };
        // Weit weg vom Lager und mitten auf der Karte lohnt sich kein weiteres Nachschubzentrum.
        let is_extra =
            structure.takes_supplies && !self.structures(|t| t.takes_supplies).is_empty();
        let reach = if is_extra {
            CENTRE_SEARCH
        } else if structure.stands > 0 || structure.airdrop.is_some() {
            BASE_SEARCH
        } else {
            SITE_SEARCH
        };
        // Tore auf die Seite des Gegners, und unter gleich guten Plätzen den vorderen: So sind beide
        // Startplätze gleich viel wert.
        let front = self.enemy_start();
        let way = front - self.home;
        // Liegt er genau schräg, entscheidet die Mitte der Karte. Sonst zeigten die Tore auf manchen
        // Startplätzen zu ihr hin und auf anderen an ihr vorbei.
        let inwards = self.view.centre() - self.home;
        let spread = |way: Vec2| way.x.abs().cmp(&way.y.abs());
        let is_sideways = self.view.starts().len() > 2 && spread(way).then(spread(inwards)).is_gt();
        let facing = Facing::towards(way, is_sideways);
        let sites = self.view.sites_around(kind, near, reach, facing);
        let site = sites.into_iter().map(Area::centre).min_by_key(|site| {
            let distance = (*site - near).length();
            let way = (*site - front).length_sq_raw();
            (
                distance + penalty(*site) + crowding(*site),
                way,
                self.tie(*site),
            )
        });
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
        self.commands.push(Command::Build {
            units,
            kind,
            at,
            facing,
        });
        Some(())
    }

    // --- Kampf ---

    /// Dort wartet die Truppe: so weit vor der Basis wie die Front, aber zu der Seite hin, auf der die wenigsten
    /// eigenen Gebäude stehen. `last` ist der bisherige Platz.
    fn pick_gathering_place(&self, last: Option<Vec2>) -> Vec2 {
        let front = self.front();
        let way = front - self.home;
        // Welche Seite bei Gleichstand gilt, ist ausgelost, siehe `dig_in`.
        let side = if self.luck & 8 == 0 { 1 } else { -1 };
        let share = |percent: i32| Fx::from_num(percent) / 100;
        let places = GATHER_WAYS.map(|(ahead, aside)| {
            self.home + way * share(ahead) + way.perp() * share(aside * side)
        });
        let own = self.structures(is_base);
        let crowd = |at: Vec2| {
            let near = own.iter().filter(|s| s.area.is_within(at, GATHER_ROOM));
            near.count()
        };
        // Bei mehreren Gegnern liegt der nächste oft schon seitlich. Noch weiter zur Seite stünde die Truppe dann
        // hinter der Basis.
        let inward = self.view.centre() - self.home;
        let is_ahead = |at: Vec2| {
            let off = at - self.home;
            at == front || off.x * inward.x + off.y * inward.y >= 0
        };
        let places = places.into_iter().filter(|at| is_ahead(*at));
        let mut places: Vec<_> = places.map(|at| (crowd(at), at)).collect();
        places.sort_by_key(|(crowd, _)| *crowd);
        let is_fine = |at: &Vec2| {
            at.is_within(front, GATHER_REACH) && crowd(*at) < places[0].0 + GATHER_INERTIA
        };
        if let Some(last) = last.filter(is_fine) {
            return last;
        }
        let mut places = places.into_iter().map(|(_, at)| at);
        places.find(|at| self.is_near_by_road(*at)).unwrap_or(front)
    }

    /// Kommt man von der Basis ohne weiten Umweg genau dorthin?
    fn is_near_by_road(&self, at: Vec2) -> bool {
        let path = self.view.find_path(self.home, at);
        let arrives = path
            .first()
            .is_some_and(|end| end.is_within(at, Fx::from_num(CELL_SIZE)));
        let mut from = self.home;
        let mut length = Fx::ZERO;
        for next in path.iter().rev() {
            length += (*next - from).length();
            from = *next;
        }
        arrives && length <= GATHER_DETOUR
    }

    /// Hier verlaufen Graben und Sperren, hier stehen Bunker und Werkstatt: vor der Basis auf der Seite des
    /// Gegners. Solange von ihm nichts zu sehen war, ist das die Richtung seines Startplatzes.
    fn front(&self) -> Vec2 {
        let way = self.enemy_direction() - self.home;
        let distance = way.length().max(GATHER_DISTANCE);
        self.home + way / distance * GATHER_DISTANCE
    }

    /// Wo er den nächsten Gegner vermutet
    fn enemy_direction(&self) -> Vec2 {
        let nearest = self.nearest_enemy_structure(self.home);
        nearest.unwrap_or_else(|| self.enemy_start())
    }

    /// Entscheidet zwischen gleich guten Orten, von jeder Hälfte der Karte aus gesehen gleich. Bei mehr als
    /// zwei Startplätzen zählt, was weiter vorne liegt, und dann die ausgeloste Seite.
    fn tie(&self, at: Vec2) -> (Fx, Fx) {
        let centre = self.view.centre();
        if self.view.starts().len() > 2 {
            let (axis, off) = (centre - self.home, at - self.home);
            let ahead = off.x * axis.x + off.y * axis.y;
            let aside = off.x * axis.y - off.y * axis.x;
            return (
                -ahead,
                if self.luck.is_multiple_of(2) {
                    aside
                } else {
                    -aside
                },
            );
        }
        if self.home.y > centre.y {
            (-at.y, -at.x)
        } else {
            (at.y, at.x)
        }
    }

    /// Startplätze aller Gegner, die noch leben
    fn enemy_starts(&self) -> impl Iterator<Item = Vec2> {
        let foes = self.view.others().filter(|(id, _)| self.view.is_foe(*id));
        foes.map(|(_, player)| player.start)
    }

    /// Startplatz des nächsten Gegners
    fn enemy_start(&self) -> Vec2 {
        let nearest = |at: &Vec2| ((*at - self.home).length_sq_raw(), self.tie(*at));
        let start = self.enemy_starts().min_by_key(nearest);
        start.unwrap_or(self.view.centre())
    }

    /// Nächstes sichtbares Fahrzeug des Gegners, das einem eigenen Gebäude zu nahe kommt. Ein Haus, in
    /// dem er sich verschanzt hat, zählt genauso. Solange Frieden herrscht, darf jeder überall stehen.
    fn intruder(&self) -> Option<Vec2> {
        if self.view.is_truce() {
            return None;
        }
        // Abgelegene Fördertürme muss er selbst nicht verteidigen, sonst käme er nie zum Angriff.
        let own = self.structures(|t| t.well.is_none());
        let units = self.enemy_units().map(|u| (u.id, u.pos));
        let houses = self.enemy_houses().map(|h| (h.id, h.area.centre()));
        units
            .chain(houses)
            .filter(|(_, at)| own.iter().any(|s| s.area.is_within(*at, ALARM_RADIUS)))
            .min_by_key(|(id, at)| ((*at - self.home).length_sq_raw(), *id))
            .map(|(_, at)| at)
    }

    /// Dasselbe bei einem Verbündeten in der Nähe
    fn plight_of_ally(&self) -> Option<Vec2> {
        let allied = self.view.structures().filter(|s| {
            let is_worth_it = s.form.is_building() && self.rules.structures[s.kind].well.is_none();
            s.owner != self.player && self.view.is_ally(s.owner) && is_worth_it
        });
        let near: Vec<&Structure> = allied
            .filter(|s| s.area.is_within(self.home, ALLY_RADIUS))
            .collect();
        self.enemy_units()
            .filter(|u| near.iter().any(|s| s.area.is_within(u.pos, ALARM_RADIUS)))
            .min_by_key(|u| ((u.pos - self.home).length_sq_raw(), u.id))
            .map(|u| u.pos)
    }

    /// Schenkt Überschüssiges dem ärmsten Verbündeten, der gerade nichts bauen kann.
    fn share(&mut self) {
        // In jedem Abstand liegt genau eine Entscheidung.
        let is_time = self.view.tick() % GIFT_INTERVAL < self.style.interval;
        if self.supplies < GENEROUS || !is_time {
            return;
        }
        let allies = self.view.others().filter(|(id, _)| self.view.is_ally(*id));
        let poorest = allies.min_by_key(|(id, player)| (player.supplies, *id));
        if let Some((to, _)) = poorest.filter(|(_, player)| player.supplies < POOR_ALLY) {
            self.supplies -= GIFT;
            self.commands.push(Command::Donate { to, supplies: GIFT });
        }
    }

    fn nearest_enemy_structure(&self, from: Vec2) -> Option<Vec2> {
        let places = self.enemy_structures().map(|s| s.area.centre());
        places.min_by_key(|p| ((*p - from).length_sq_raw(), self.tie(*p)))
    }

    /// Sucht unter mehreren Gegnern einen in der Nähe aus. Nähme er immer den nächsten, bekämen manche
    /// Startplätze nie Besuch. `chance` ändert sich mit jeder Angriffswelle.
    fn pick_rival(&self, chance: u32) -> Option<PlayerId> {
        let foes = self.view.others().filter(|(id, _)| self.view.is_foe(*id));
        let mut foes: Vec<(u128, PlayerId)> = foes
            .map(|(id, player)| ((player.start - self.home).length_sq_raw(), id))
            .collect();
        if foes.len() < 2 {
            return None;
        }
        foes.sort();
        let limit = foes[0].0 * 2;
        foes.retain(|(distance, _)| *distance <= limit);
        let mut rng = Rng::new(self.luck ^ u64::from(chance));
        Some(foes[rng.below(foes.len() as u32) as usize].1)
    }

    /// Was vom ausgesuchten Gegner bekannt ist, sonst sein Startplatz, solange dort niemand nachgesehen hat
    fn target_of_rival(&self, from: Vec2) -> Option<Vec2> {
        let rival = self.rival?;
        let (_, player) = self.view.others().find(|(id, _)| *id == rival)?;
        let known = self.enemy_structures().filter(|s| s.owner == rival);
        let nearest = known
            .map(|s| s.area.centre())
            .min_by_key(|p| ((*p - from).length_sq_raw(), self.tie(*p)));
        nearest.or_else(|| {
            let mut lookouts = self.lookouts.iter();
            lookouts
                .any(|l| l.at == player.start && l.seen.is_none())
                .then_some(player.start)
        })
    }

    /// Spitze eines Angriffs
    fn lead(&self, attackers: &[&Unit]) -> Option<Vec2> {
        let target = attackers.first().and_then(|u| self.target(u.pos))?;
        let nearest = attackers
            .iter()
            .min_by_key(|u| ((u.pos - target).length_sq_raw(), u.id));
        Some(nearest.map_or(target, |u| u.pos))
    }

    /// Angriffsziel: das nächste bekannte Gebäude des Gegners, sonst das nächste sichtbare
    /// Fahrzeug oder besetzte Haus. Fehlt jede Spur, geht es dorthin, wo er am ehesten steckt und am längsten niemand
    /// nachgesehen hat.
    fn target(&self, from: Vec2) -> Option<Vec2> {
        if let Some(target) = self.target_of_rival(from) {
            return Some(target);
        }
        let distance = |p: Vec2| ((p - from).length_sq_raw(), self.tie(p));
        let units = self.enemy_units().map(|u| u.pos);
        let hideouts = self.enemy_houses().map(|h| h.area.centre());
        self.nearest_enemy_structure(from)
            .or_else(|| units.chain(hideouts).min_by_key(|p| distance(*p)))
            .or_else(|| {
                let starts: Vec<Vec2> = self.enemy_starts().collect();
                let is_start = |l: &Lookout| starts.contains(&l.at);
                let lookouts = self.lookouts.iter();
                lookouts
                    .min_by_key(|l| (l.seen, !is_start(l), distance(l.at)))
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
                        | Command::Pipeline { .. }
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

/// Anteil einer Rolle in Prozent des üblichen, wenn sie sich so gut schlägt
fn lean(merit: u32) -> u32 {
    (merit * merit / 25).clamp(30, 300)
}

/// Weder Auftrag noch Ziel?
fn is_idle(unit: &Unit) -> bool {
    matches!(unit.order, Order::Idle) && unit.gun.target.is_none()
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
    // Mittig verteilt, damit das Raster von beiden Seiten der Karte gleich aussieht
    let steps = |cells: i32| {
        let count = (cells / SEARCH_GRID).max(1);
        let first = (cells - (count - 1) * SEARCH_GRID) * CELL_SIZE / 2;
        (0..count).map(move |i| first + i * SEARCH_GRID * CELL_SIZE)
    };
    let (width, height) = view.map_size();
    let grid = steps(height)
        .flat_map(|y| steps(width).map(move |x| (x, y)))
        .map(|(x, y)| Vec2::from_metres(x, y));
    let region = view.region(home);
    starts
        .chain(grid)
        .filter(|at| region.touches(Area::around(*at, (1, 1)).grown(4)))
        .map(|at| Lookout { at, seen: None })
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
