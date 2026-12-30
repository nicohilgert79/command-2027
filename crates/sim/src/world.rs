// SPDX-License-Identifier: GPL-3.0-or-later
//! Spielzustand und der feste Ablauf eines Ticks.

mod airdrop;
mod annex;
mod base;
mod berth;
mod care;
mod combat;
mod decoy;
mod develop;
mod fire_field;
mod flares;
mod house;
mod landmark;
mod ledger;
mod mines;
mod movement;
mod oil;
mod pads;
mod pilots;
mod plans;
mod progress;
mod recon;
mod ruin;
mod sight;
mod site;
mod smoke;
mod supply;
mod teams;
mod terms;
mod timber;
mod traffic;
mod wings;
mod works;

use serde::{Deserialize, Serialize};

use std::cmp::Reverse;
use std::collections::BTreeSet;
use std::hash::{Hash, Hasher};
use std::sync::Arc;

pub use airdrop::{FALL_TICKS, Zone};
pub use base::{Power, Structure};
pub use berth::Berth;
pub use combat::{Gun, Projectile};
pub use decoy::Decoy;
pub use develop::Study;
pub use flares::Flares;
pub use house::House;
pub use landmark::{CLAIM_RADIUS, CLAIM_TICKS, Claim, Landmark};
pub use ledger::{Expense, Ledger, Source, Thing};
pub use mines::Mines;
pub use movement::{Order, Route};
pub use oil::{FIELD_SIZE, Leg, Pipeline, PipelinePlan, PipelineProblem, Well};
pub use pads::{CLIMB, Hover, PADS, Pad};
pub use pilots::Drones;
pub use plans::{Habit, Habits, Plan, Task};
pub use progress::{Barrier, Duel, Hold, Record, Strike, Wound};
pub use ruin::Ruin;
pub use sight::View;
pub use site::Refusal;
pub use smoke::{CLOUD_RADIUS, CLOUD_TICKS, Cloud, SMOKE_RELOAD};
pub use supply::{BOX_VALUE, DEPOT_SIZE, Depot};
pub use teams::{MOST_PLAYERS, Teams};
pub use terms::{Disclosure, Goal, Terms};
pub use timber::FELLING;
pub use wings::{STANDS, Stage, Wing};
pub use works::{LinePiece, LinePlan};

use crate::hash::StateHasher;
use crate::map::{Area, CELL_SIZE, Facing, Gait, Map};
use crate::num::{Angle, Fx, Vec2};
use crate::rng::Rng;
use crate::rules::{Armor, DataError, Faction, Role, Rules};
use crate::scenario::Scenario;
use crate::upgrades::Bonus;
use sight::Sight;
use teams::{Players, bit};
use traffic::Helm;

pub const TICKS_PER_SECOND: u32 = 30;

/// So nah muss ein Pionier an die Baustelle und ein Transporter ans Lager heran. Von jeder Zelle
/// der Fahrspur aus, auch an der Ecke, ist das erfüllt.
const REACH: Fx = Fx::const_from_int(9);

/// Kennung einer Einheit, eines Gebäudes oder eines Nachschublagers.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub struct EntityId(pub u32);

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub struct PlayerId(pub u8);

/// Alles, was ein Spieler tun kann. Nur Befehle verändern den Lauf der Simulation. Unzulässige
/// Befehle bewirken nichts.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum Command {
    Move {
        units: Vec<EntityId>,
        to: Vec2,
        /// Unterwegs anhalten und kämpfen, sobald ein Gegner in Reichweite ist.
        attack: bool,
    },
    Attack {
        units: Vec<EntityId>,
        target: EntityId,
    },
    /// Einen Punkt am Boden beschießen, bis etwas anderes befohlen wird.
    Bombard {
        units: Vec<EntityId>,
        at: Vec2,
    },
    Stop {
        units: Vec<EntityId>,
    },
    /// Neues Gebäude anlegen. Es kostet sofort seinen vollen Preis und belegt den Platz.
    Build {
        units: Vec<EntityId>,
        /// Index in [`Rules::structures`].
        kind: usize,
        at: Vec2,
        /// Dorthin zeigt das Tor.
        facing: Facing,
    },
    /// Eigene Baustelle fortsetzen oder beschädigtes Gebäude reparieren, auch ein ziviles. Der Wiederaufbau
    /// einer Ruine kostet Nachschub.
    Work {
        units: Vec<EntityId>,
        structure: EntityId,
    },
    /// Dauerbefehl ein- oder ausschalten.
    Habit {
        units: Vec<EntityId>,
        habit: Habit,
        on: bool,
    },
    /// Auftrag, der nach allen anderen an die Reihe kommt.
    Append {
        units: Vec<EntityId>,
        task: Task,
    },
    /// Zwischen dem jetzigen Ort und `to` Streife gehen.
    Patrol {
        units: Vec<EntityId>,
        to: Vec2,
        /// Weiterer Punkt einer Streife, statt sie neu zu beginnen
        more: bool,
    },
    /// Eine eigene Einheit begleiten und verteidigen.
    Escort {
        units: Vec<EntityId>,
        target: EntityId,
    },
    /// Hubschrauber und größere Drohnen landen auf diesem Heeresflugplatz.
    Land {
        units: Vec<EntityId>,
        structure: EntityId,
    },
    /// Zur nächsten Werkstatt, zum nächsten Lazarett oder Landeplatz, sonst zur Kommandozentrale.
    Retreat {
        units: Vec<EntityId>,
    },
    /// Trupps besetzen ein eigenes Gebäude oder steigen in ein eigenes Fahrzeug.
    Board {
        units: Vec<EntityId>,
        carrier: EntityId,
    },
    /// Alle verlassen das Gebäude oder Fahrzeug.
    Unload {
        carrier: EntityId,
    },
    /// Nur dieser Trupp steigt aus.
    Alight {
        squad: EntityId,
    },
    /// Graben oder Panzersperre von einem Punkt zum anderen ziehen.
    Fortify {
        units: Vec<EntityId>,
        /// Index in [`Rules::structures`]
        kind: usize,
        from: Vec2,
        to: Vec2,
    },
    /// Zwischen Nachschublager und Nachschubzentrum pendeln. `at` ist eines von beiden.
    Supply {
        units: Vec<EntityId>,
        at: EntityId,
    },
    Produce {
        structure: EntityId,
        /// Index in [`Rules::units`].
        kind: usize,
    },
    /// Auftrag an dieser Stelle der Warteschlange streichen.
    Cancel {
        structure: EntityId,
        index: usize,
    },
    /// Sammelpunkt für neue Fahrzeuge.
    Rally {
        structure: EntityId,
        to: Vec2,
    },
    /// Gebäude verkaufen oder Bau abbrechen.
    Sell {
        structure: EntityId,
    },
    /// Eigenen Förderturm mit dem nächsten Nachschubzentrum verbinden oder die Pipeline flicken.
    Pipeline {
        structure: EntityId,
    },
    /// Ausbau eines fertigen Gebäudes kaufen, zum Beispiel das Lazarett der Kaserne. Jedes hat nur
    /// Platz für einen.
    Extend {
        structure: EntityId,
        /// Index in [`StructureType::annexes`]
        ///
        /// [`StructureType::annexes`]: crate::rules::StructureType::annexes
        annex: usize,
    },
    /// Stufe eines Entwicklungswegs mit Punkten erwerben.
    Research {
        /// Index in [`Rules::upgrades`].
        upgrade: usize,
    },
    /// Forschung in einem fertigen Gebäude beginnen.
    Develop {
        structure: EntityId,
        /// Index in [`Rules::projects`]
        project: usize,
    },
    /// Laufende Forschung abbrechen.
    Abandon {
        structure: EntityId,
    },
    /// Nebelwerfer zünden.
    Smoke {
        units: Vec<EntityId>,
    },
    /// Einem Verbündeten Nachschub schenken.
    Donate {
        to: PlayerId,
        supplies: u32,
    },
    /// Schlag aus der Ferne auf einen erkundeten Ort.
    Strike {
        /// Index in [`Rules::weapons`].
        weapon: usize,
        at: Vec2,
    },
}

impl Command {
    /// Alle Orte, die in diesem Befehl stehen
    fn places(&self) -> [Option<Vec2>; 2] {
        match self {
            Self::Move { to, .. } | Self::Patrol { to, .. } | Self::Rally { to, .. } => {
                [Some(*to), None]
            }
            Self::Bombard { at, .. } | Self::Build { at, .. } | Self::Strike { at, .. } => {
                [Some(*at), None]
            }
            Self::Append {
                task: Task::Move { to, .. },
                ..
            } => [Some(*to), None],
            Self::Fortify { from, to, .. } => [Some(*from), Some(*to)],
            _ => [None, None],
        }
    }

    /// Verlangt er, auf etwas zu schießen?
    fn is_hostile(&self) -> bool {
        match self {
            Self::Attack { .. } | Self::Bombard { .. } | Self::Strike { .. } => true,
            Self::Append { task, .. } => matches!(task, Task::Attack { .. }),
            _ => false,
        }
    }

    /// Einheiten, die ein neuer Befehl alles andere vergessen lässt
    fn replaces_plans_of(&self) -> Option<&[EntityId]> {
        match self {
            Self::Move { units, .. }
            | Self::Attack { units, .. }
            | Self::Bombard { units, .. }
            | Self::Stop { units }
            | Self::Build { units, .. }
            | Self::Fortify { units, .. }
            | Self::Board { units, .. }
            | Self::Work { units, .. }
            | Self::Supply { units, .. }
            | Self::Escort { units, .. }
            | Self::Land { units, .. }
            | Self::Retreat { units } => Some(units),
            _ => None,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct PlayerCommand {
    pub player: PlayerId,
    pub command: Command,
}

/// Was im letzten Tick passiert ist, nur für Darstellung und Ton.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum Event {
    /// Eine Einheit oder ein Gebäude hat geschossen.
    Fired {
        shooter: EntityId,
        weapon: usize,
        direction: Angle,
    },
    Impact {
        pos: Vec2,
        /// Flugrichtung samt Tempo je Tick, bei Minen null
        way: Vec2,
        weapon: usize,
        hit: Option<EntityId>,
        /// In der Luft statt am Boden.
        airborne: bool,
    },
    /// Einheit oder Gebäude zerstört.
    Destroyed {
        id: EntityId,
        owner: PlayerId,
        pos: Vec2,
        what: Thing,
        /// Es war nur eine Attrappe.
        is_decoy: bool,
    },
    /// Gebäude fertiggestellt.
    Completed { structure: EntityId },
    /// Anbau eines Gebäudes fertiggestellt.
    Extended { structure: EntityId },
    /// Bestellte Einheit ausgeliefert.
    Produced { unit: EntityId, owner: PlayerId },
    /// Einheit im Rang gestiegen.
    Promoted {
        unit: EntityId,
        owner: PlayerId,
        rank: usize,
    },
    /// Nachschub eingebracht, von einem Transporter, einem Förderturm, einer Abwurfzone oder einem
    /// zivilen Gebäude.
    Delivered { by: EntityId, supplies: u32 },
    /// Ein ziviles Gebäude hat den Besitzer gewechselt.
    Occupied {
        landmark: EntityId,
        player: PlayerId,
        previous: Option<PlayerId>,
    },
    /// Ein ziviles Gebäude ist zerstört. `player` hat es getroffen, `previous` hielt es bis dahin.
    Razed {
        landmark: EntityId,
        player: PlayerId,
        previous: Option<PlayerId>,
    },
    /// Pioniere dieses Spielers haben ein ziviles Gebäude wieder aufgebaut.
    Restored {
        landmark: EntityId,
        player: PlayerId,
    },
    /// Die Pipeline eines Förderturms ist fertig oder wurde unterbrochen.
    Pipeline {
        structure: EntityId,
        connected: bool,
    },
    /// Ein Flugzeug hat Nachschub über einer Abwurfzone abgeworfen.
    Dropped { unit: EntityId, structure: EntityId },
    /// Stufe eines Entwicklungswegs erworben.
    Researched { player: PlayerId, upgrade: usize },
    /// Forschung eines Gebäudes abgeschlossen.
    Developed { player: PlayerId, project: usize },
    /// Eine Einheit hat sich eingenebelt.
    Smoked { unit: EntityId },
    /// Ein Fluggerät hat Täuschkörper ausgestoßen.
    Flared { unit: EntityId },
    /// Ein Verbündeter hat Nachschub geschenkt.
    Donated {
        from: PlayerId,
        to: PlayerId,
        supplies: u32,
    },
    /// Schlag aus der Ferne ausgelöst.
    Strike {
        player: PlayerId,
        weapon: usize,
        at: Vec2,
    },
    /// Ein Störsender hat eine anfliegende Drohne abgelenkt.
    Jammed {
        /// Wem die Drohne gehörte.
        owner: PlayerId,
        pos: Vec2,
        weapon: usize,
    },
    /// Geschoss vor dem Ziel abgeschossen.
    Intercepted {
        /// Wem das Geschoss gehörte.
        owner: PlayerId,
        pos: Vec2,
        weapon: usize,
        /// Hoch über dem Boden statt kurz vor dem Ziel.
        airborne: bool,
    },
}

#[derive(Clone, Debug, Hash, Serialize, Deserialize)]
pub struct Player {
    pub faction: Faction,
    /// Startplatz auf der Karte
    pub start: Vec2,
    pub supplies: u32,
    /// So viel Prozent mehr bringt ihm jede Lieferung.
    pub subsidy: u32,
    /// Lohn für zerstörte Gegner, der Preis für Erweiterungen.
    pub points: u32,
    /// Erworbene Stufen als Index in [`Rules::upgrades`].
    pub upgrades: BTreeSet<usize>,
    /// Schläge, die der Spieler anfordern kann.
    pub strikes: Vec<Strike>,
    /// Bilanz der bisherigen Partie.
    pub record: Record,
    /// Abgeschlossene Forschung als Index in [`Rules::projects`]
    pub projects: BTreeSet<usize>,
    /// Diese Rollen tarnen sich im Stand mit Netzen.
    veiled: BTreeSet<Role>,
    /// Zuschläge aus Stufen und Forschung, je Rolle.
    bonuses: [Bonus; Role::ALL.len()],
}

#[derive(Clone, Debug, Hash, Serialize, Deserialize)]
pub struct Unit {
    pub id: EntityId,
    pub owner: PlayerId,
    /// Index in [`Rules::units`].
    pub kind: usize,
    pub pos: Vec2,
    /// Tatsächliche Bewegung im letzten Tick.
    pub velocity: Vec2,
    pub heading: Angle,
    /// Turm oder starr eingebaute Waffe. Unbewaffnete haben nichts zu zielen.
    pub gun: Gun,
    pub hit_points: i32,
    pub order: Order,
    pub habits: Habits,
    /// Was sie danach noch vorhat
    pub plan: Plan,
    /// Hier steht sie ohne Befehl.
    post: Option<Vec2>,
    /// Geladene Kisten.
    pub cargo: u32,
    /// Letzter Treffer.
    pub wound: Option<Wound>,
    /// Preis der Gegner, die sie zerstört hat.
    pub experience: u32,
    /// Rang, gezählt ab 1. 0 heißt noch keiner. Die Ränge stehen in [`Rules::ranks`].
    pub rank: usize,
    /// Zusatzpanzerung ab Werk: So viel Prozent weniger Schaden nimmt sie.
    pub plating: i32,
    /// Steht getarnt und ist nur aus der Nähe zu entdecken.
    pub hidden: bool,
    /// Nur bei Trupps, die mit Drohnen angreifen.
    pub drones: Option<Drones>,
    /// Ein Störsender hat die Funkverbindung zu ihrer Drohne unterbrochen.
    pub jammed: bool,
    /// Sitzt in einem Fahrzeug oder Gebäude.
    pub aboard: Option<Berth>,
    /// Nur bei Flugzeugen, die einen Fliegerhorst brauchen.
    pub wing: Option<Wing>,
    /// Nur bei Hubschraubern und größeren Drohnen
    pub hover: Option<Hover>,
    pub flares: Flares,
    /// Sieht nur aus wie eine Einheit ihrer Art.
    pub decoy: Option<Decoy>,
    /// Ticks, bis die Nebelwerfer wieder geladen sind
    pub smoke_reload: u32,
    /// Steht gerade in einer Nebelwand.
    pub smoked: bool,
    /// So viele Ticks steht sie schon, bis ihr Gerät arbeitet.
    rest: u32,
    /// So viele Ticks lang verrät sich die Einheit noch durch ihren letzten Schuss.
    exposed: u32,
    speed: Fx,
    /// Mögliches Tempo in Prozent des Normalen.
    pace: i32,
    stuck: u32,
    /// So viele Ticks lang schiebt sich die Einheit an eigenen Fahrzeugen vorbei.
    squeeze: u32,
    helm: Helm,
}

/// Wo etwas ist: Fahrzeuge an einem Punkt, Gebäude auf einer Fläche.
#[derive(Clone, Copy, Debug)]
enum Place {
    Point(Vec2),
    Area(Area),
}

impl Place {
    /// Punkt, auf den man zielt. Bei Gebäuden etwas hinter der Wand, damit kleine Abweichungen
    /// noch treffen.
    fn aim_point(self, from: Vec2) -> Vec2 {
        match self {
            Self::Point(pos) => pos,
            Self::Area(area) => area.nearest_point_inside(from, Fx::from_num(2)),
        }
    }

    fn is_within(self, from: Vec2, range: Fx) -> bool {
        match self {
            Self::Point(pos) => pos.is_within(from, range),
            Self::Area(area) => area.is_within(from, range),
        }
    }
}

/// Momentaufnahme eines möglichen Ziels, damit während eines Schritts alle dasselbe sehen.
struct Contact {
    id: EntityId,
    /// Wer darauf schießt
    foes: Players,
    place: Place,
    velocity: Vec2,
    armor: Armor,
    airborne: bool,
    hidden: bool,
    /// Pipeline oder Sperre, die niemand von sich aus angreift, solange er etwas anderes vorhat.
    is_minor: bool,
    /// Ziviles Gebäude. Darauf schießt nur, wer den Befehl dazu hat, denn vielleicht will man es besetzen.
    is_civil: bool,
    /// Wehrt es sich? Solche Gebäude sind so dringend wie Einheiten.
    shoots: bool,
}

impl Contact {
    fn is_foe_of(&self, player: PlayerId) -> bool {
        self.foes & bit(player) != 0
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct World {
    /// Steht nicht im Spielstand, siehe [`World::set_rules`].
    #[serde(skip)]
    rules: Arc<Rules>,
    map: Map,
    tick: u32,
    rng: Rng,
    next_id: u32,
    players: Vec<Player>,
    teams: Teams,
    terms: Terms,
    /// Kommandozentrale, Index in [`Rules::structures`]
    base: usize,
    /// Einheiten, Gebäude und Lager sind aufsteigend nach Kennung sortiert.
    units: Vec<Unit>,
    structures: Vec<Structure>,
    depots: Vec<Depot>,
    landmarks: Vec<Landmark>,
    /// Auch eingestürzte bleiben in der Liste.
    houses: Vec<House>,
    projectiles: Vec<Projectile>,
    clouds: Vec<Cloud>,
    /// Was jedes Team sieht. Verbündete teilen alles, was sie wissen.
    sights: Vec<Sight>,
    events: Vec<Event>,
}

impl World {
    pub fn new(rules: Arc<Rules>, map: Map, scenario: &Scenario) -> Result<Self, DataError> {
        let error = |message: String| DataError(format!("{}: {message}", scenario.name));
        let starts = scenario.starts_on(&map).map_err(error)?;
        let teams = Teams::new(&scenario.teams);
        let count = (0..starts.len() as u8).map(|p| teams.of(PlayerId(p)));
        let count = count.max().map_or(0, |last| last + 1);
        let base = rules
            .find_structure(&scenario.base)
            .ok_or_else(|| error(format!("Gebäude „{}“ gibt es nicht", scenario.base)))?;
        let mut world = Self {
            rng: Rng::new(scenario.seed),
            tick: 0,
            next_id: 1,
            players: Vec::new(),
            teams,
            units: Vec::new(),
            structures: Vec::new(),
            depots: Vec::new(),
            landmarks: Vec::new(),
            houses: Vec::new(),
            projectiles: Vec::new(),
            clouds: Vec::new(),
            sights: vec![Sight::new(&map); count],
            events: Vec::new(),
            terms: scenario.terms,
            base,
            rules,
            map,
        };
        for (pos, facing) in world.map.depots().to_vec() {
            world.add_depot(pos, facing, scenario.depot_boxes)?;
        }
        world.add_landmarks()?;
        world.add_houses()?;
        for pos in world.map.oil_fields() {
            if !world.map.is_buildable(Area::around(*pos, FIELD_SIZE)) {
                let (x, y) = (pos.x, pos.y);
                return Err(error(format!("zu wenig Platz am Ölfeld bei {x} m, {y} m")));
            }
        }
        for (index, (faction, start)) in scenario.players.iter().zip(starts).enumerate() {
            let owner = PlayerId(index as u8);
            world.players.push(Player {
                faction: *faction,
                start,
                supplies: scenario.supplies,
                subsidy: 0,
                points: scenario.points,
                upgrades: BTreeSet::new(),
                projects: BTreeSet::new(),
                veiled: BTreeSet::new(),
                strikes: Vec::new(),
                record: Record::default(),
                bonuses: Default::default(),
            });
            let area = Area::around(start, world.rules.structures[base].size);
            if !world.map.is_buildable(area) {
                return Err(error(format!("zu wenig Platz an Startpunkt {}", index + 1)));
            }
            let facing = Self::gate_of(&world.map, start);
            let structure = world.add_structure(owner, base, area, facing);
            world.finish_structure(structure);

            let total: u32 = scenario.army.iter().map(|s| s.count).sum();
            let front = world.structures[structure].in_front();
            let mut slots = world
                .map
                .formation(front, total as usize * 3, Gait::Driving);
            if slots.len() < total as usize {
                return Err(error(format!("zu wenig Platz an Startpunkt {}", index + 1)));
            }
            // Wer vorne in der Liste steht, bekommt den Platz zur Mitte der Karte hin. So beginnen
            // beide Seiten einer Karte gleich, auch wenn eine auf dem Kopf steht.
            let way = world.map.centre() - start;
            slots.sort_by_key(|slot| {
                let off = *slot - front;
                let ahead = off.x * way.x + off.y * way.y;
                let aside = off.y * way.x - off.x * way.y;
                (off.length_sq_raw(), Reverse(ahead), aside)
            });
            let mut slots = slots.into_iter();
            let heading = way.angle();
            for squad in &scenario.army {
                let kind = world.rules.require(*faction, squad.role)?;
                for pos in slots.by_ref().take(squad.count as usize) {
                    world.spawn(owner, kind, pos, heading);
                }
            }
        }
        if scenario.terms.disclosure != Disclosure::Nothing {
            for sight in &mut world.sights {
                sight.learn_terrain(&world.depots);
            }
        }
        world.look_around();
        Ok(world)
    }

    /// Das Tor der ersten Zentrale zeigt zur Mitte der Karte, sonst hätte es ein Startplatz weiter als
    /// der andere. Liegen sich nur zwei gegenüber, genügen Norden und Süden.
    pub(crate) fn gate_of(map: &Map, start: Vec2) -> Facing {
        let way = map.centre() - start;
        Facing::towards(way, map.starts().len() > 2 && way.x.abs() > way.y.abs())
    }

    fn new_id(&mut self) -> EntityId {
        let id = EntityId(self.next_id);
        self.next_id += 1;
        id
    }

    /// Neue Einheit ohne Auftrag. Sie steht danach am Ende von `units`.
    fn spawn(&mut self, owner: PlayerId, kind: usize, pos: Vec2, heading: Angle) {
        let unit = Unit {
            id: self.new_id(),
            owner,
            kind,
            pos,
            velocity: Vec2::ZERO,
            heading,
            gun: Gun::pointing(heading),
            hit_points: self.rules.units[kind].hit_points,
            order: Order::Idle,
            habits: Habits::default(),
            plan: Plan::default(),
            post: None,
            cargo: 0,
            wound: None,
            experience: 0,
            rank: 0,
            plating: 0,
            hidden: false,
            drones: self.rules.units[kind].drones.map(|d| Drones::full(d.count)),
            jammed: false,
            aboard: None,
            wing: None,
            hover: self.rules.units[kind].needs_pad().then_some(Hover::ALOFT),
            flares: Flares::full(self.salvos_for(owner, kind)),
            decoy: None,
            smoke_reload: 0,
            smoked: false,
            rest: 0,
            exposed: 0,
            speed: Fx::ZERO,
            pace: 100,
            stuck: 0,
            squeeze: 0,
            helm: Helm::default(),
        };
        self.units.push(unit);
    }

    pub(crate) fn shared_rules(&self) -> Arc<Rules> {
        self.rules.clone()
    }

    pub(crate) fn set_rules(&mut self, rules: Arc<Rules>) {
        self.rules = rules;
    }

    pub fn rules(&self) -> &Rules {
        &self.rules
    }

    pub fn map(&self) -> &Map {
        &self.map
    }

    /// Dieser Spieler bekommt von jetzt an so viel Prozent mehr aus jeder Lieferung.
    pub fn subsidize(&mut self, player: PlayerId, percent: u32) {
        if let Some(state) = self.players.get_mut(usize::from(player.0)) {
            state.subsidy = percent;
        }
    }

    pub fn tick(&self) -> u32 {
        self.tick
    }

    pub fn player(&self, id: PlayerId) -> Option<&Player> {
        self.players.get(usize::from(id.0))
    }

    pub fn player_count(&self) -> usize {
        self.players.len()
    }

    /// Kommandozentrale, Index in [`Rules::structures`]
    pub fn base_kind(&self) -> usize {
        self.base
    }

    pub fn units(&self) -> &[Unit] {
        &self.units
    }

    pub fn structures(&self) -> &[Structure] {
        &self.structures
    }

    pub fn depots(&self) -> &[Depot] {
        &self.depots
    }

    pub fn projectiles(&self) -> &[Projectile] {
        &self.projectiles
    }

    /// Ereignisse des letzten Ticks.
    pub fn events(&self) -> &[Event] {
        &self.events
    }

    pub fn unit(&self, id: EntityId) -> Option<&Unit> {
        self.unit_index(id).map(|i| &self.units[i])
    }

    pub fn structure(&self, id: EntityId) -> Option<&Structure> {
        self.structure_index(id).map(|i| &self.structures[i])
    }

    fn unit_index(&self, id: EntityId) -> Option<usize> {
        self.units.binary_search_by_key(&id, |u| u.id).ok()
    }

    fn structure_index(&self, id: EntityId) -> Option<usize> {
        self.structures.binary_search_by_key(&id, |s| s.id).ok()
    }

    /// Prüfsumme über alles, was den weiteren Verlauf beeinflusst.
    pub fn state_hash(&self) -> u64 {
        // Ohne `..`, damit ein neues Feld hier einen Übersetzungsfehler auslöst.
        let Self {
            rules: _,
            // Belegte Zellen ergeben sich aus Gebäuden, Häusern und Lagern.
            map: _,
            events: _,
            tick,
            rng,
            next_id,
            players,
            teams,
            units,
            structures,
            depots,
            landmarks,
            houses,
            projectiles,
            clouds,
            sights,
            // Beide stehen von Anfang an fest.
            terms: _,
            base: _,
        } = self;
        let mut hasher = StateHasher::default();
        (tick, rng, next_id, players, teams).hash(&mut hasher);
        (units, structures, depots).hash(&mut hasher);
        (landmarks, houses).hash(&mut hasher);
        (projectiles, clouds, sights).hash(&mut hasher);
        hasher.finish()
    }

    /// Rechnet einen Tick. Die Reihenfolge der Befehle muss auf allen Rechnern gleich sein.
    pub fn step(&mut self, commands: &[PlayerCommand]) {
        self.events.clear();
        for command in commands {
            if usize::from(command.player.0) < self.players.len() {
                self.apply(command);
            }
        }
        let contacts = self.contacts();
        self.choose_targets(&contacts);
        self.drive(&contacts);
        self.crush();
        self.embark();
        self.settle_houses();
        self.trigger_mines();
        self.drop_supplies();
        self.work();
        self.drop_clearings();
        self.raise_decoys();
        self.clear_mines();
        self.haul();
        let running = self.running();
        self.produce(&running);
        self.service_wings(&running);
        self.load_flares(&running);
        self.grow_annexes(&running);
        self.advance_studies(&running);
        self.pump(&running);
        self.schedule_flights(&running);
        self.hold_landmarks();
        self.fire();
        self.trace_gunfire();
        self.launch();
        self.intercept();
        self.divert_drones();
        self.drift_smoke();
        self.blind_missiles();
        self.lure_missiles();
        self.burn();
        self.fly();
        self.ready_drones();
        self.lose_parked();
        self.remove_destroyed();
        self.dissolve_beaten();
        self.abandon_wrecks();
        self.settle_houses();
        self.maintain();
        self.look_around();
        self.tick += 1;
    }

    fn contacts(&self) -> Vec<Contact> {
        let is_peaceful = self.is_truce();
        let foes_of = |owner| {
            if is_peaceful {
                0
            } else {
                self.teams.foes_of(owner)
            }
        };
        let units = self.units.iter().filter(|u| u.is_outside());
        let units = units.map(|u| Contact {
            id: u.id,
            foes: foes_of(u.owner) & !u.decoy.map_or(0, |d| d.known_to),
            place: Place::Point(u.pos),
            velocity: u.velocity,
            armor: wings::armor_of(&self.rules.units[u.kind], u),
            airborne: self.is_aloft(u),
            hidden: u.hidden,
            is_minor: false,
            is_civil: false,
            shoots: true,
        });
        let berths = self.units.iter().filter_map(|u| u.aboard);
        let mut manned: Vec<EntityId> = berths.map(|b| b.carrier).collect();
        manned.sort_unstable();
        let structures = self.structures.iter();
        let targets = structures.filter(|s| s.form.is_target());
        let structures = targets.map(|s| Contact {
            id: s.id,
            foes: foes_of(s.owner),
            place: Place::Area(s.area),
            velocity: Vec2::ZERO,
            armor: Armor::Building,
            airborne: false,
            hidden: false,
            is_minor: !s.form.is_building(),
            is_civil: false,
            shoots: self.rules.structures[s.kind].armament.is_some()
                || manned.binary_search(&s.id).is_ok(),
        });
        let held = self.houses.iter().filter_map(|h| Some((h, h.holder?)));
        let held = held.map(|(house, owner)| Contact {
            id: house.id,
            foes: foes_of(owner),
            place: Place::Area(house.area),
            velocity: Vec2::ZERO,
            armor: Armor::Building,
            airborne: false,
            hidden: false,
            is_minor: false,
            is_civil: false,
            shoots: true,
        });
        let landmarks = self.landmarks.iter().filter(|l| l.is_vulnerable());
        let landmarks = landmarks.filter_map(|l| Some((l, l.holder?)));
        let landmarks = landmarks.map(|(landmark, owner)| Contact {
            id: landmark.id,
            foes: foes_of(owner),
            place: Place::Area(landmark.area),
            velocity: Vec2::ZERO,
            armor: Armor::Building,
            airborne: false,
            hidden: false,
            is_minor: false,
            is_civil: true,
            shoots: false,
        });
        let contacts = units.chain(structures).chain(held).chain(landmarks);
        let mut contacts: Vec<Contact> = contacts.collect();
        contacts.sort_unstable_by_key(|c| c.id);
        contacts
    }

    /// Lässt sich mit diesem Ort rechnen? Neben die Karte darf man klicken, dann gilt ihr Rand. Ein Befehl aus dem
    /// Netz kann aber alles enthalten, und bei sehr fernen Orten liefen die Quadrate der Abstände über.
    fn is_near(&self, at: Vec2) -> bool {
        const MARGIN_M: i32 = 1000;
        let edge = Fx::from_num(MARGIN_M);
        let end = |cells: i32| Fx::from_num(cells * CELL_SIZE + MARGIN_M);
        (-edge..=end(self.map.width())).contains(&at.x)
            && (-edge..=end(self.map.height())).contains(&at.y)
    }

    fn apply(&mut self, PlayerCommand { player, command }: &PlayerCommand) {
        let player = *player;
        if self.is_forbidden(command)
            || !command.places().iter().flatten().all(|p| self.is_near(*p))
        {
            return;
        }
        if let Some(units) = command.replaces_plans_of() {
            self.drop_plans(player, units);
        }
        match command {
            Command::Move { units, to, attack } => self.move_group(player, units, *to, *attack),
            Command::Attack { units, target } => self.attack_group(player, units, *target),
            Command::Bombard { units, at } => self.bombard(player, units, *at),
            Command::Stop { units } => {
                for index in self.owned(player, units) {
                    self.units[index].order = Order::Idle;
                    self.units[index].gun.target = None;
                }
            }
            Command::Build {
                units,
                kind,
                at,
                facing,
            } => self.build(player, units, *kind, *at, *facing),
            Command::Work { units, structure } => {
                // Auch bei Verbündeten packen sie mit an.
                let is_ours = |s: &Structure| self.teams.are_allied(s.owner, player);
                let has_work = |s: &Structure| is_ours(s) || self.is_clearable(player, s);
                if self.structure(*structure).is_some_and(has_work) {
                    for index in self.owned_with(player, units, Role::Engineer) {
                        self.units[index].work_on(*structure);
                    }
                } else {
                    self.mend(player, units, *structure);
                }
            }
            Command::Habit { units, habit, on } => self.set_habit(player, units, *habit, *on),
            Command::Append { units, task } => self.append(player, units, *task),
            Command::Patrol { units, to, more } => self.patrol(player, units, *to, *more),
            Command::Escort { units, target } => self.escort(player, units, *target),
            Command::Land { units, structure } => self.land(player, units, *structure),
            Command::Retreat { units } => self.retreat(player, units),
            Command::Board { units, carrier } => self.board(player, units, *carrier),
            Command::Unload { carrier } => self.unload(player, *carrier),
            Command::Alight { squad } => self.alight(player, *squad),
            Command::Fortify {
                units,
                kind,
                from,
                to,
            } => self.draw_line(player, units, *kind, *from, *to),
            Command::Supply { units, at } => self.start_hauling(player, units, *at),
            Command::Produce { structure, kind } => self.enqueue(player, *structure, *kind),
            Command::Cancel { structure, index } => self.cancel(player, *structure, *index),
            Command::Rally { structure, to } => {
                if let Some(index) = self.owned_structure(player, *structure) {
                    self.structures[index].rally = Some(*to);
                }
            }
            Command::Sell { structure } => self.sell(player, *structure),
            Command::Pipeline { structure } => self.lay_pipeline(player, *structure),
            Command::Extend { structure, annex } => self.extend(player, *structure, *annex),
            Command::Develop { structure, project } => self.develop(player, *structure, *project),
            Command::Abandon { structure } => self.abandon(player, *structure),
            Command::Smoke { units } => self.lay_smoke(player, units),
            Command::Research { upgrade } => self.research(player, *upgrade),
            Command::Donate { to, supplies } => self.donate(player, *to, *supplies),
            Command::Strike { weapon, at } => self.call_strike(player, *weapon, *at),
        }
    }

    fn supplies_of(&mut self, player: PlayerId) -> &mut u32 {
        &mut self.players[usize::from(player.0)].supplies
    }

    /// Indizes der genannten Einheiten, soweit sie leben, dem Spieler gehören und Befehle annehmen.
    fn owned(&self, player: PlayerId, ids: &[EntityId]) -> Vec<usize> {
        let mut indices: Vec<usize> = ids
            .iter()
            .filter_map(|id| self.unit_index(*id))
            .filter(|i| self.units[*i].owner == player)
            .filter(|i| !matches!(self.units[*i].order, Order::Airdrop { .. }))
            .filter(|i| self.units[*i].is_outside() && self.units[*i].is_real())
            .collect();
        indices.sort_unstable();
        indices.dedup();
        indices
    }

    fn owned_with(&self, player: PlayerId, ids: &[EntityId], role: Role) -> Vec<usize> {
        let mut indices = self.owned(player, ids);
        indices.retain(|i| self.rules.units[self.units[*i].kind].role == role);
        indices
    }

    fn owned_structure(&self, player: PlayerId, id: EntityId) -> Option<usize> {
        self.structure_index(id)
            .filter(|i| self.structures[*i].owner == player)
    }
}

fn find(contacts: &[Contact], id: EntityId) -> Option<&Contact> {
    contacts
        .binary_search_by_key(&id, |c| c.id)
        .ok()
        .map(|i| &contacts[i])
}
