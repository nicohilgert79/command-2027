// SPDX-License-Identifier: GPL-3.0-or-later
//! Flugzeuge: Sie stehen auf dem Fliegerhorst, starten zum Einsatz, greifen an und kehren zurück, um
//! neu beladen zu werden.
//!
//! Jeder Stellplatz hat seine eigene Bahn. Gelandet wird von hinten über den Horst, gestartet nach
//! vorne, deshalb stehen sich Flugzeuge am Boden nie im Weg. In der Luft bleiben sie immer in
//! Bewegung: Wer auf etwas wartet, kreist.

use serde::{Deserialize, Serialize};

use super::pads::{CLIMB, service_of};
use super::plans::Task;
use super::sight::Sight;
use super::{Contact, EntityId, Order, Place, Structure, TICKS_PER_SECOND, Unit, World, find};
use crate::map::{Facing, Map};
use crate::num::{Angle, Fx, Vec2};
use crate::rules::{Armor, Role, Rules, Sortie, UnitType, WeaponType};

/// Wo die Flugzeuge stehen, gemessen von der Mitte des Horsts: zur Seite und nach vorne. Zwischen den
/// inneren Bahnen steht der Turm. Die äußeren Plätze liegen weiter hinten, so kommen sich die Flügel
/// nicht in die Quere.
pub const STANDS: [(Fx, Fx); 4] = [
    (Fx::lit("-11.1"), Fx::lit("-1.5")),
    (Fx::lit("-4.9"), Fx::lit("2.5")),
    (Fx::lit("4.9"), Fx::lit("2.5")),
    (Fx::lit("11.1"), Fx::lit("-1.5")),
];
/// Nach dieser Strecke ist ein startendes Flugzeug frei und darf abdrehen.
const DEPARTURE: Fx = Fx::const_from_int(42);
/// So weit hinter ihrem Stellplatz beginnt die Landung.
const APPROACH: Fx = Fx::const_from_int(78);
/// So nahe muss es dem Anflugpunkt dafür kommen.
const GATE_RADIUS: Fx = Fx::const_from_int(14);
/// Auf dem letzten Stück gleicht es den Rest der seitlichen Abweichung aus.
const FLARE: Fx = Fx::const_from_int(30);
/// Vom Anflugpunkt an zielt es auf einen Punkt so weit voraus auf der Bahn.
const LOOK_AHEAD: Fx = Fx::const_from_int(20);
/// Ab hier rollt es, vorher ist es in der Luft.
const TOUCH_DOWN: Fx = Fx::const_from_int(13);
/// Beschleunigung beim Start und Verzögerung bei der Landung in Metern je Tick².
const THRUST: Fx = Fx::lit("0.02");
const BRAKES: Fx = Fx::lit("0.018");
/// Tempo beim Landeanflug in Prozent
const APPROACH_PACE: i32 = 60;
/// Halbmesser, in dem wartende Flugzeuge kreisen
const HOLDING: Fx = Fx::const_from_int(30);
/// Wer dichter als zwei Wendekreise neben seinem Ziel ist, käme kreisend nie hin. Er holt erst so viel
/// Abstand, bevor er wendet.
const TOO_CLOSE: Fx = Fx::const_from_int(58);
const RUN_IN: Fx = Fx::const_from_int(78);
/// So weit über seine Reichweite hinaus sucht sich ein kreisendes Flugzeug selbst Ziele.
const HUNT: Fx = Fx::const_from_int(45);
/// Nähert sich ein fremdes Fluggerät dem Horst so weit, starten die Jäger von selbst.
pub const ALARM_RADIUS: Fx = Fx::const_from_int(150);
/// Zugabe auf die Zeit für den Heimweg
const RESERVE: u32 = 7 * TICKS_PER_SECOND;
/// Danach ist ein beschädigtes Flugzeug auf dem Horst wieder heil.
const REPAIR_SECONDS: i32 = 60;
const SCAN_INTERVAL: u32 = 5;
const WIDE: u32 = Angle::from_degrees(60).0;

/// Was ein Flugzeug gerade tut.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum Stage {
    /// Steht auf seinem Platz, wird beladen oder wartet auf einen Auftrag.
    Parked,
    Starting,
    Aloft,
    Landing,
}

/// Zustand eines Flugzeugs, das von einem Fliegerhorst aus kämpft
#[derive(Clone, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Wing {
    /// Fehlt, wenn es ihn nicht mehr gibt.
    pub base: Option<EntityId>,
    pub stand: u32,
    pub stage: Stage,
    /// So oft kann es noch schießen.
    pub ammo: u32,
    /// So viele Ticks kann es noch in der Luft bleiben.
    pub fuel: u32,
    /// Fortschritt der Abfertigung in Ticks
    pub(super) serviced: u32,
    /// Fliegt es gerade geradeaus weiter, um Abstand für den nächsten Anflug zu gewinnen?
    extends: bool,
}

impl Wing {
    fn ready(sortie: &Sortie, base: EntityId, stand: u32) -> Self {
        Self {
            base: Some(base),
            stand,
            stage: Stage::Parked,
            ammo: sortie.payload,
            fuel: sortie.endurance,
            serviced: sortie.rearm,
            extends: false,
        }
    }

    /// Voll beladen und betankt am Boden?
    pub fn is_ready(&self, sortie: &Sortie) -> bool {
        self.stage == Stage::Parked && self.serviced >= sortie.rearm
    }

    /// Wie weit die Abfertigung ist: Der Stand richtet sich nach dem, was am meisten fehlt.
    fn touch_down(&mut self, sortie: &Sortie) {
        self.stage = Stage::Parked;
        let ammo = sortie.rearm * self.ammo / sortie.payload;
        let fuel = u64::from(sortie.rearm) * u64::from(self.fuel) / u64::from(sortie.endurance);
        self.serviced = ammo.min(fuel as u32);
    }
}

/// Fertiger Fliegerhorst.
struct Base {
    id: EntityId,
    centre: Vec2,
    facing: Facing,
    stands: u32,
}

impl Base {
    fn of(structure: &Structure, rules: &Rules) -> Option<Self> {
        let stands = rules.structures[structure.kind].stands;
        (stands > 0 && structure.is_complete(rules)).then(|| Self {
            id: structure.id,
            centre: structure.area.centre(),
            facing: structure.facing,
            stands,
        })
    }

    fn lane(&self, stand: u32) -> Lane {
        let place = STANDS[stand as usize % STANDS.len()];
        Lane::of(self.centre, self.facing, place)
    }
}

/// Bahn eines Stellplatzes oder Landeplatzes
#[derive(Clone, Copy)]
pub(super) struct Lane {
    pub stand: Vec2,
    pub ahead: Vec2,
    pub aside: Vec2,
    pub heading: Angle,
}

impl Lane {
    /// `place` liegt so weit neben und vor der Mitte `centre` des Gebäudes.
    pub fn of(centre: Vec2, facing: Facing, place: (Fx, Fx)) -> Self {
        let ahead = facing.direction();
        let aside = -ahead.perp();
        Self {
            stand: centre + aside * place.0 + ahead * place.1,
            ahead,
            aside,
            heading: facing.angle(),
        }
    }

    /// Ort im System der Bahn: wie weit vor dem Stellplatz und wie weit daneben.
    pub fn locate(&self, pos: Vec2) -> (Fx, Fx) {
        let way = pos - self.stand;
        (dot(way, self.ahead), dot(way, self.aside))
    }
}

fn dot(a: Vec2, b: Vec2) -> Fx {
    a.x * b.x + a.y * b.y
}

/// Was ein Flugzeug von der Welt wissen muss.
struct Sky<'a> {
    rules: &'a Rules,
    map: &'a Map,
    contacts: &'a [Contact],
    sight: &'a Sight,
    tick: u32,
}

impl World {
    /// Flugzeuge, die auf diesem Horst zu Hause sind, auch die in der Luft.
    pub fn wings_of(&self, base: EntityId) -> impl Iterator<Item = &Unit> {
        let units = self.units.iter();
        units.filter(move |u| u.wing.as_ref().is_some_and(|w| w.base == Some(base)))
    }

    /// Freie Stellplätze, die bestellten Flugzeuge haben ihren schon.
    pub fn free_stands(&self, structure: &Structure) -> u32 {
        let stands = self.rules.structures[structure.kind].stands;
        let ordered = structure.queue.iter();
        let ordered = ordered.filter(|kind| self.rules.units[**kind].is_jet());
        let taken = self.wings_of(structure.id).count() + ordered.count();
        stands.saturating_sub(taken as u32)
    }

    /// Stellt ein neues Flugzeug auf einen freien Platz seines Horsts. Liefert, ob es einen gab.
    pub(super) fn park_new(&mut self, base: usize, kind: usize) -> bool {
        let structure = &self.structures[base];
        let owner = structure.owner;
        let (Some(home), Some(sortie)) = (
            Base::of(structure, &self.rules),
            self.rules.units[kind].sortie,
        ) else {
            return false;
        };
        let taken: Vec<u32> = self.stands_taken(home.id);
        let Some(stand) = (0..home.stands).find(|s| !taken.contains(s)) else {
            return false;
        };
        let lane = home.lane(stand);
        self.spawn(owner, kind, lane.stand, lane.heading);
        let unit = self.units.last_mut().expect("gerade angefügt");
        unit.wing = Some(Wing::ready(&sortie, home.id, stand));
        true
    }

    fn stands_taken(&self, base: EntityId) -> Vec<u32> {
        let wings = self.wings_of(base).filter_map(|u| u.wing.as_ref());
        wings.map(|w| w.stand).collect()
    }

    /// Ist die Einheit gerade in der Luft? Geparkte Flugzeuge und gelandete Hubschrauber sind es nicht.
    pub fn is_aloft(&self, unit: &Unit) -> bool {
        is_aloft(&self.rules.units[unit.kind], unit)
    }

    /// Anteil der Reiseflughöhe von 0 bis 1, nur für die Darstellung.
    pub fn lift_of(&self, unit: &Unit) -> Fx {
        if let Some(hover) = unit.hover {
            return Fx::from_num(hover.height) / Fx::from_num(CLIMB);
        }
        let Some(wing) = &unit.wing else {
            return Fx::ONE;
        };
        let base = wing.base.and_then(|id| self.structure(id));
        let lane = base.and_then(|s| Base::of(s, &self.rules));
        let along = lane.map(|b| b.lane(wing.stand).locate(unit.pos).0);
        let along = along.unwrap_or(APPROACH);
        let share = match wing.stage {
            Stage::Parked => Fx::ZERO,
            Stage::Aloft => Fx::ONE,
            Stage::Starting => (along - TOUCH_DOWN) / Fx::from_num(60),
            Stage::Landing => (-along - TOUCH_DOWN) / (APPROACH - TOUCH_DOWN),
        };
        share.clamp(Fx::ZERO, Fx::ONE)
    }

    /// Bewegt alle Flugzeuge einen Tick und lässt sie ihre Ziele wählen.
    pub(super) fn fly_wings(&mut self, contacts: &[Contact]) {
        if self.units.iter().all(|u| u.wing.is_none()) {
            return;
        }
        self.settle_homeless();
        let Self {
            units,
            structures,
            map,
            rules,
            sights,
            teams,
            tick,
            ..
        } = self;
        let bases: Vec<Base> = structures
            .iter()
            .filter_map(|s| Base::of(s, rules))
            .collect();
        for unit in units.iter_mut() {
            let Some(mut wing) = unit.wing.take() else {
                continue;
            };
            let sky = Sky {
                rules,
                map,
                contacts,
                sight: &sights[teams.of(unit.owner)],
                tick: *tick,
            };
            let kind = &rules.units[unit.kind];
            let home = wing.base.and_then(|id| bases.iter().find(|b| b.id == id));
            match home {
                Some(home) => {
                    let lane = home.lane(wing.stand);
                    unit.fly(kind, &mut wing, &lane, &sky);
                }
                None => {
                    let own = structures.iter().filter(|s| s.owner == unit.owner);
                    let nearest =
                        own.min_by_key(|s| ((s.area.centre() - unit.pos).length_sq_raw(), s.id));
                    let anchor = nearest.map_or(unit.pos, |s| s.area.centre());
                    unit.stray(kind, &mut wing, anchor, &sky);
                }
            }
            unit.wing = Some(wing);
        }
    }

    /// Wer seinen Horst verloren hat, sucht sich einen freien Platz auf einem anderen.
    fn settle_homeless(&mut self) {
        for index in 0..self.units.len() {
            let unit = &self.units[index];
            let Some(wing) = &unit.wing else {
                continue;
            };
            if wing.base.is_some_and(|id| self.structure(id).is_some()) {
                continue;
            }
            let owner = unit.owner;
            let own = self.structures.iter().filter(|s| s.owner == owner);
            let bases = own.filter_map(|s| Some((s, Base::of(s, &self.rules)?)));
            let place = bases
                .filter(|(s, _)| self.free_stands(s) > 0)
                .find_map(|(_, base)| {
                    let taken = self.stands_taken(base.id);
                    let stand = (0..base.stands).find(|s| !taken.contains(s))?;
                    Some((base.id, stand))
                });
            let wing = self.units[index].wing.as_mut().expect("gerade geprüft");
            wing.base = place.map(|(base, _)| base);
            wing.stand = place.map_or(0, |(_, stand)| stand);
        }
    }

    /// Belädt, betankt und repariert geparkte Flugzeuge. `running` sagt je Spieler, ob sein Strom
    /// reicht.
    pub(super) fn service_wings(&mut self, running: &[bool]) {
        let (tick, structures) = (self.tick, &self.structures);
        for unit in &mut self.units {
            let kind = &self.rules.units[unit.kind];
            let (Some(wing), Some(sortie)) = (&mut unit.wing, &kind.sortie) else {
                continue;
            };
            if wing.stage != Stage::Parked || !running[usize::from(unit.owner.0)] {
                continue;
            }
            let base = structures.iter().find(|s| Some(s.id) == wing.base);
            let service = service_of(&self.rules, base);
            // Bruchteile eines Ticks gehen reihum in ganzen auf.
            let extra = |tick: u32| u64::from(tick) * u64::from(service) / 100;
            let work = 1 + (extra(tick + 1) - extra(tick)) as u32;
            wing.serviced = (wing.serviced + work).min(sortie.rearm);
            let share = |whole: u32| {
                (u64::from(whole) * u64::from(wing.serviced) / u64::from(sortie.rearm)) as u32
            };
            wing.ammo = wing.ammo.max(share(sortie.payload));
            wing.fuel = wing.fuel.max(share(sortie.endurance));
            if (tick + unit.id.0).is_multiple_of(TICKS_PER_SECOND) {
                let gain = (kind.hit_points / REPAIR_SECONDS).max(1);
                let gain = gain + gain * service as i32 / 100;
                unit.hit_points = (unit.hit_points + gain).min(kind.hit_points);
            }
        }
    }

    /// Wer einen Horst verkauft, verkauft die Flugzeuge darauf mit. Liefert ihren Erlös.
    pub(super) fn sell_parked_wings(&mut self, base: EntityId, percent: u32) -> u32 {
        let mut value = 0;
        let rules = &self.rules;
        self.units.retain(|unit| {
            let is_parked = |w: &Wing| w.stage == Stage::Parked && w.base == Some(base);
            let stays = !unit.wing.as_ref().is_some_and(is_parked);
            if !stays {
                value += worth_of(rules, unit, percent);
            }
            stays
        });
        value
    }

    /// Was der Verkauf dieses Gebäudes einbringt, samt der Flugzeuge darauf.
    pub fn refund_for(&self, structure: &Structure) -> u32 {
        let parked = self.wings_of(structure.id).filter(|u| !self.is_aloft(u));
        let wings: u32 = parked
            .map(|u| worth_of(&self.rules, u, super::base::SELL_PERCENT))
            .sum();
        structure.refund(&self.rules) + wings
    }
}

/// Erlös eines gebrauchten Flugzeugs nach seinem Zustand
fn worth_of(rules: &Rules, unit: &Unit, percent: u32) -> u32 {
    let kind = &rules.units[unit.kind];
    let left = unit.hit_points.max(0).unsigned_abs();
    kind.cost * percent / 100 * left / kind.hit_points.unsigned_abs()
}

/// `kind` ist der eigene Typ der Einheit.
pub(super) fn is_aloft(kind: &UnitType, unit: &Unit) -> bool {
    let is_parked = |w: &Wing| w.stage == Stage::Parked;
    kind.flies()
        && !unit.wing.as_ref().is_some_and(is_parked)
        && unit.hover.is_none_or(|h| h.is_aloft())
}

/// Womit man es bei der Einheit zu tun hat: Am Boden halten Fluggeräte nichts aus.
pub(super) fn armor_of(kind: &UnitType, unit: &Unit) -> Armor {
    if kind.flies() && !is_aloft(kind, unit) {
        Armor::None
    } else {
        kind.armor
    }
}

impl Unit {
    /// Darf sie in diesem Augenblick schießen? Flugzeuge können das nur in der Luft und mit
    /// Bewaffnung unter den Flügeln.
    pub(super) fn is_armed_now(&self) -> bool {
        let wing = self.wing.as_ref();
        let is_ready = wing.is_none_or(|w| w.stage == Stage::Aloft && w.ammo > 0);
        self.is_real() && is_ready && !self.is_low() && self.can_launch()
    }

    fn fly(&mut self, kind: &UnitType, wing: &mut Wing, lane: &Lane, sky: &Sky) {
        let sortie = kind.sortie.as_ref().expect("Flugzeug");
        match wing.stage {
            Stage::Parked => {
                self.pos = lane.stand;
                self.heading = lane.heading;
                self.speed = Fx::ZERO;
                self.gun.target = None;
                self.scramble(kind, wing, lane.stand, sky);
                if !wing.is_ready(sortie) && !self.is_alarmed(kind, wing, sortie) {
                    return;
                }
                self.forget_fallen(sky);
                self.take_next_task(kind, sky.map);
                if !matches!(self.order, Order::Idle) {
                    wing.stage = Stage::Starting;
                }
            }
            Stage::Starting => {
                self.speed = (self.speed + THRUST).min(kind.speed);
                self.pos += lane.ahead * self.speed;
                if lane.locate(self.pos).0 >= DEPARTURE {
                    wing.stage = Stage::Aloft;
                }
            }
            Stage::Aloft => {
                wing.fuel = wing.fuel.saturating_sub(1);
                let way = (self.pos - lane.stand).length() + APPROACH;
                let needed = (way / kind.speed).to_num::<u32>() + RESERVE;
                let can_go_on = wing.ammo > 0 && wing.fuel > needed;
                if !can_go_on {
                    self.come_back_for(sky);
                    self.break_off();
                } else if matches!(self.order, Order::Idle) {
                    self.scramble(kind, wing, lane.stand, sky);
                    self.take_next_task(kind, sky.map);
                }
                self.pursue(kind, wing, sky);
                if matches!(self.order, Order::Idle) {
                    let entry = lane.stand - lane.ahead * APPROACH;
                    self.run_in(kind, wing, sky.map, Place::Point(entry));
                    if self.pos.is_within(entry, GATE_RADIUS) {
                        wing.stage = Stage::Landing;
                    }
                }
            }
            Stage::Landing => {
                wing.fuel = wing.fuel.saturating_sub(1);
                let (along, aside) = lane.locate(self.pos);
                let is_high = along < -FLARE;
                let is_wanted = !matches!(self.order, Order::Idle);
                if is_high && is_wanted && wing.ammo > 0 && wing.fuel > 2 * RESERVE {
                    wing.stage = Stage::Aloft;
                    return;
                }
                self.gun.target = None;
                if is_high {
                    let mark = lane.stand + lane.ahead * (along + LOOK_AHEAD);
                    self.cruise(kind, sky.map, mark, APPROACH_PACE);
                    return;
                }
                self.heading.turn_towards(lane.heading, kind.turn * 2);
                // So schnell, dass es gerade noch bis zum Stellplatz bremsen kann
                let left = -along;
                if self.speed * self.speed > BRAKES * 2 * left {
                    self.speed -= BRAKES;
                }
                self.speed = self.speed.max(Fx::lit("0.06"));
                self.pos += lane.ahead * self.speed - lane.aside * (aside / 7);
                if left <= self.speed {
                    self.pos = lane.stand;
                    self.heading = lane.heading;
                    self.speed = Fx::ZERO;
                    wing.touch_down(sortie);
                }
            }
        }
    }

    /// Flugzeug ohne Horst: Es kreist, bis der Treibstoff ausgeht oder ein neuer Platz frei wird.
    fn stray(&mut self, kind: &UnitType, wing: &mut Wing, anchor: Vec2, sky: &Sky) {
        wing.stage = Stage::Aloft;
        wing.fuel = wing.fuel.saturating_sub(1);
        if wing.ammo == 0 {
            self.break_off();
        }
        self.pursue(kind, wing, sky);
        if matches!(self.order, Order::Idle) {
            self.circle(kind, sky.map, anchor);
        }
        if wing.fuel == 0 {
            self.hit_points = 0;
        }
    }

    /// Merkt sich ein Gebäude, das noch steht, für den nächsten Anflug. Was fahren kann, ist bis dahin
    /// weg.
    fn come_back_for(&mut self, sky: &Sky) {
        if let Order::Attack { target, .. } = self.order
            && let Some(Place::Area(_)) = sky.sight.place_of(sky.contacts, target)
        {
            self.plan.tasks.push_front(Task::Attack { target });
        }
    }

    /// Streicht vor dem Start Ziele, die es nicht mehr gibt.
    fn forget_fallen(&mut self, sky: &Sky) {
        let is_there = |target| {
            let known = sky.sight.place_of(sky.contacts, target);
            known.is_some() || find(sky.contacts, target).is_some()
        };
        self.plan.tasks.retain(|task| match task {
            Task::Attack { target } => is_there(*target),
            _ => true,
        });
    }

    /// Bricht den Einsatz ab. Was danach noch anstand, folgt nach der Abfertigung.
    fn break_off(&mut self) {
        if let Order::Escort { unit, .. } = self.order {
            self.plan.tasks.push_front(Task::Escort { unit });
        }
        self.order = Order::Idle;
        self.gun.target = None;
    }

    /// Verfolgt seinen Auftrag in der Luft. Ohne einen bleibt es beim Kurs.
    fn pursue(&mut self, kind: &UnitType, wing: &mut Wing, sky: &Sky) {
        let centre = match &self.order {
            Order::Attack { target, .. } => {
                let target = *target;
                let place = sky.sight.place_of(sky.contacts, target);
                match (place, find(sky.contacts, target)) {
                    (Some(place), _) => {
                        self.gun.target = Some(target);
                        self.run_in(kind, wing, sky.map, place);
                    }
                    // Aus den Augen verloren: dort suchen, wo es zuletzt zu sehen war
                    (None, Some(_)) => {
                        self.gun.target = None;
                        let ahead = self.pos + self.heading.unit() * HOLDING;
                        self.drive_to(kind, sky.map, ahead, true);
                    }
                    (None, None) => self.order = Order::Idle,
                }
                return;
            }
            Order::Bombard { at, .. } => {
                let place = Place::Point(*at);
                self.gun.target = None;
                self.run_in(kind, wing, sky.map, place);
                return;
            }
            Order::Move { path, .. } => path.first().copied(),
            Order::Escort { unit, .. } => {
                let ward = find(sky.contacts, *unit);
                ward.map(|c| c.place.aim_point(self.pos))
            }
            _ => None,
        };
        let Some(centre) = centre else {
            self.order = Order::Idle;
            self.gun.target = None;
            return;
        };
        self.hunt(kind, centre, sky);
        let quarry = self.gun.target;
        let place = quarry.and_then(|id| sky.sight.place_of(sky.contacts, id));
        if let Some(place) = place {
            self.run_in(kind, wing, sky.map, place);
            return;
        }
        let waits = usize::from(self.plan.repeats);
        if matches!(self.order, Order::Move { .. })
            && self.plan.tasks.len() > waits
            && self.pos.is_within(centre, HOLDING)
        {
            // Der nächste Wegpunkt
            self.order = Order::Idle;
            self.take_next_task(kind, sky.map);
        }
        self.circle(kind, sky.map, centre);
    }

    /// Sucht sich ein Ziel um den Ort, an dem es kreist. Jäger tun das immer, Jagdbomber nur auf dem
    /// Angriffsmarsch.
    fn hunt(&mut self, kind: &UnitType, centre: Vec2, sky: &Sky) {
        let is_ready = match self.order {
            Order::Move { attack, .. } => attack || kind.role == Role::Fighter,
            _ => true,
        };
        if !is_ready || self.habits.holds_fire {
            self.gun.target = None;
            return;
        }
        let Some(weapon) = kind.weapon.map(|w| &sky.rules.weapons[w]) else {
            return;
        };
        let current = self.gun.target.and_then(|id| find(sky.contacts, id));
        if current.is_some_and(|c| self.is_prey(weapon, c, sky)) {
            return;
        }
        if self.gun.target.is_some() || (sky.tick + self.id.0).is_multiple_of(SCAN_INTERVAL) {
            let reach = weapon.range + HUNT;
            self.gun.target = self.best_prey(weapon, sky, |place| {
                place.is_within(centre, reach) || place.is_within(self.pos, weapon.range)
            });
        }
    }

    /// Kann und darf es dieses Ziel angreifen?
    fn is_prey(&self, weapon: &WeaponType, contact: &Contact, sky: &Sky) -> bool {
        contact.is_foe_of(self.owner)
            && !contact.is_minor
            && !contact.is_civil
            && weapon.can_hit(contact.airborne)
            && sky.sight.place_of(sky.contacts, contact.id).is_some()
    }

    fn best_prey(
        &self,
        weapon: &WeaponType,
        sky: &Sky,
        is_near: impl Fn(Place) -> bool,
    ) -> Option<EntityId> {
        let contacts = sky.contacts.iter();
        let prey = contacts.filter(|c| is_near(c.place) && self.is_prey(weapon, c, sky));
        prey.min_by_key(|c| {
            let distance = (c.place.aim_point(self.pos) - self.pos).length();
            let effect = i64::from(sky.rules.effect(weapon, c.armor).max(1));
            let is_building = matches!(c.place, Place::Area(_)) && !c.shoots;
            (is_building, distance * 100 / effect, c.id)
        })
        .map(|c| c.id)
    }

    /// Alarmstart: Ein Jäger ohne Auftrag nimmt sich vor, was dem Horst zu nahe kommt.
    fn scramble(&mut self, kind: &UnitType, wing: &Wing, home: Vec2, sky: &Sky) {
        let is_free = matches!(self.order, Order::Idle) && self.plan.tasks.is_empty();
        if kind.role != Role::Fighter
            || !is_free
            || self.habits.holds
            || self.habits.holds_fire
            || wing.ammo * 2 < kind.sortie.map_or(0, |s| s.payload)
            || !(sky.tick + self.id.0).is_multiple_of(SCAN_INTERVAL)
        {
            return;
        }
        let Some(weapon) = kind.weapon.map(|w| &sky.rules.weapons[w]) else {
            return;
        };
        let intruder = self.best_prey(weapon, sky, |place| place.is_within(home, ALARM_RADIUS));
        if let Some(intruder) = intruder {
            self.attack(intruder);
        }
    }

    /// Startet ein Jäger, obwohl er noch nicht fertig beladen ist?
    fn is_alarmed(&self, kind: &UnitType, wing: &Wing, sortie: &Sortie) -> bool {
        kind.role == Role::Fighter
            && matches!(self.order, Order::Attack { .. })
            && wing.ammo * 2 >= sortie.payload
    }

    /// Fliegt auf das Ziel zu. Liegt es zu nah und zu weit neben dem Kurs, holt es erst Abstand.
    fn run_in(&mut self, kind: &UnitType, wing: &mut Wing, map: &Map, place: Place) {
        let at = place.aim_point(self.pos);
        let way = at - self.pos;
        let is_beside = self.heading.distance(way.angle()) > WIDE;
        let room = if wing.extends { RUN_IN } else { TOO_CLOSE };
        wing.extends = is_beside && self.pos.is_within(at, room);
        if wing.extends {
            let ahead = self.pos + self.heading.unit() * RUN_IN;
            self.cruise(kind, map, ahead, 100);
        } else {
            self.cruise(kind, map, at, 100);
        }
    }

    /// Kreist um einen Ort.
    fn circle(&mut self, kind: &UnitType, map: &Map, centre: Vec2) {
        let way = centre - self.pos;
        let distance = way.length().max(Fx::ONE);
        let inward = way / distance;
        // Außerhalb des Kreises geradewegs hin, auf ihm entlang seiner Bahn
        let pull = ((distance - HOLDING) / Fx::from_num(12)).clamp(-Fx::ONE, Fx::ONE);
        let along = inward.perp() * (Fx::ONE - pull.abs());
        self.cruise(kind, map, self.pos + (inward * pull + along) * HOLDING, 100);
    }

    /// Fliegt ein Stück und dreht dabei auf den Punkt zu. `pace` ist das Tempo in Prozent.
    fn cruise(&mut self, kind: &UnitType, map: &Map, to: Vec2, pace: i32) {
        let way = to - self.pos;
        if way.length_sq_raw() > 0 {
            self.heading.turn_towards(way.angle(), kind.turn);
        }
        let speed = kind.speed * Fx::from_num(pace) / 100;
        let change = (speed - self.speed).clamp(-kind.acceleration, kind.acceleration);
        self.speed += change;
        let next = self.pos + self.heading.unit() * self.speed;
        // Ein Stück weit darf es über den Rand der Karte hinaus. Das muss für den Anflug auf einen
        // Horst am Rand und den Bogen davor reichen.
        let back = map.clamp(next);
        let overshoot = next - back;
        let limit = Fx::const_from_int(180);
        self.pos = back
            + Vec2::new(
                overshoot.x.clamp(-limit, limit),
                overshoot.y.clamp(-limit, limit),
            );
    }
}
