// SPDX-License-Identifier: GPL-3.0-or-later
//! Fahren: Aufträge, Wege, Ausweichen.

use std::cmp::Reverse;

use serde::{Deserialize, Serialize};

use super::traffic::{self, Helm, Road, Shape};
use super::{Contact, EntityId, PlayerId, REACH, Structure, TICKS_PER_SECOND, Unit, World};
use super::{Place, base, find, pads, progress, ruin, supply};
use crate::map::{Gait, Map, PARKING_DISTANCE};
use crate::num::{Angle, Fx, Vec2, percent};
use crate::rules::{Mobility, Role, Rules, UnitType, WeaponType};
use crate::upgrades::Bonus;

/// Abstand, ab dem ein Zwischenpunkt als erreicht gilt.
const WAYPOINT_RADIUS: Fx = Fx::const_from_int(2);
/// Abstand, ab dem das Ziel als erreicht gilt.
const ARRIVAL_RADIUS: Fx = Fx::lit("0.3");
/// Wer so nah am Ziel nicht weiterkommt, ist angekommen: Der Platz ist besetzt.
const CROWDED_RADIUS: Fx = Fx::const_from_int(12);
/// Ist ihr Platz frei, bittet auf den letzten Metern davor niemand mehr andere um ihren: Wer dort steht,
/// gehört meist zur selben Gruppe. Erst wenn es nicht weitergeht, muss er weg.
const LAST_METRES: Fx = Fx::const_from_int(20);
const PATIENCE: u32 = 30;
/// Von so weit her kommt eine Gruppe aus Sicht ihrer Plätze.
const ARRIVAL_WAY: Fx = Fx::const_from_int(60);
/// Größte Verschiebung pro Tick, wenn sich zwei Fahrzeuge trotz allem überlappen.
const MAX_PUSH: Fx = Fx::lit("0.2");
/// Liegt der übernächste Punkt frei vor ihr, muss eine Einheit einem Zwischenpunkt nur so nahe kommen.
const PASSED_RADIUS: Fx = Fx::const_from_int(9);
/// Abstand, den Begleiter halten
const ESCORT_DISTANCE: Fx = Fx::const_from_int(13);
/// Verfolger halten bei diesem Anteil der Reichweite an, damit das Ziel nicht sofort entwischt.
const CHASE_RANGE: Fx = Fx::lit("0.9");
/// Beim Angriffsmarsch rücken Schützen bis auf diesen Anteil ihrer Reichweite an ihr Ziel heran.
const CLOSING_RANGE: Fx = Fx::lit("0.8");
/// So viel Platz braucht eine Schusslinie auf jeder Seite, bevor jemand dafür stehen bleibt.
const ELBOW_ROOM: Fx = Fx::lit("0.8");

const FULL_SPEED_ANGLE: u32 = Angle::from_degrees(8).0;
const HALF_SPEED_ANGLE: u32 = Angle::from_degrees(30).0;

const RENEW_INTERVAL: u32 = TICKS_PER_SECOND;
/// Ab hier lenkt ein Radfahrzeug nicht mehr ein, sondern setzt zurück.
const WIDE_ANGLE: u32 = Angle::from_degrees(105).0;
/// Liegt ein nahes Ziel so weit hinten, geht es rückwärts bis dorthin.
const BACK_ANGLE: u32 = Angle::from_degrees(130).0;
/// Rückwärts geht es, bis die Nase so weit herum ist.
const NARROW_ANGLE: u32 = Angle::from_degrees(60).0;
/// Halbmesser des Wendekreises von Radfahrzeugen und die Drehung je gefahrenem Meter dabei:
/// 2³² / (2π · 6,5)
const TURN_RADIUS: Fx = Fx::lit("6.5");
const TURN_PER_METRE: u64 = 105_164_010;
/// So genau treffen Radfahrzeuge einen Punkt im Gelände.
const WHEELED_ARRIVAL: Fx = Fx::lit("1.2");
/// Liegt das Ziel so nahe hinter ihnen, drehen Fahrzeuge nicht um.
const REVERSE_DISTANCE: Fx = Fx::const_from_int(26);
/// Tempo im Rückwärtsgang und in engen Kurven, in Prozent
const REVERSE_PACE: i32 = 50;
const CURVE_PACE: i32 = 45;

/// So viel vom Tempo bleibt in Prozent, solange ein Kettenfahrzeug eine Wand eindrückt.
const RAMMING_PACE: i32 = 25;

/// War hinter ihnen kein Platz, versuchen sie es so lange nicht noch einmal.
const FORWARD_TICKS: u32 = 45;

/// So oft prüft, wer ausweicht, ob sein Weg noch frei vor ihm liegt.
const ASTRAY_CHECK: u32 = 10;

/// Kommt eine Einheit nahe am Ziel so lange nicht voran, bleibt sie dort.
const STUCK_ARRIVED: u32 = 10;
/// Wer lange auf der Stelle tritt, bleibt nahe am Ziel, wo er ist, setzt sonst ein Stück zurück und
/// sucht sich zuletzt einen neuen Weg. Gezählt wie in [`Helm::watch_progress`].
const STALLED_ARRIVED: u32 = 150;
/// So viele Ticks lang sucht sie höchstens nach einem Weg auf ihren Platz, wenn er schon nahe ist.
const LONGEST_ARRIVAL: u32 = 14 * TICKS_PER_SECOND;
/// Danach bleibt sie auch auf den letzten Metern davor stehen, etwa wenn ein Gegner auf ihrem Platz steht.
const LONGEST_APPROACH: u32 = 20 * TICKS_PER_SECOND;
const STALLED_BACK: u32 = 150;
const STALLED_REPATH: u32 = 260;
/// So lange rangieren Räder, bevor sie sich auf der Stelle drehen dürfen.
const STALLED_PIVOT: u32 = 90;
/// So lange setzt sie zurück.
const BACKING_TICKS: u32 = 24;
/// So lange darf sich ein festsitzendes Fahrzeug an eigenen vorbeischieben. Sonst blockieren sich
/// Kolonnen, die sich an einer Engstelle begegnen, für immer.
const SQUEEZE_TICKS: u32 = 3 * TICKS_PER_SECOND;

/// Weg zu einem Ziel, das sich bewegen oder verschwinden kann. Er wird jede Sekunde erneuert.
#[derive(Clone, Debug, Default, Hash, Serialize, Deserialize)]
pub struct Route {
    pub(super) path: Vec<Vec2>,
    renew_in: u32,
}

#[derive(Clone, Debug, Hash, Serialize, Deserialize)]
pub enum Order {
    Idle,
    Move {
        path: Vec<Vec2>,
        attack: bool,
    },
    Attack {
        target: EntityId,
        route: Route,
    },
    /// Einen Punkt am Boden beschießen.
    Bombard {
        at: Vec2,
        route: Route,
    },
    /// Gebäude errichten oder reparieren.
    Work {
        structure: EntityId,
        route: Route,
        /// Aus eigenem Antrieb, also durch die Auto-Reparatur
        by_itself: bool,
    },
    /// Einer eigenen Einheit folgen.
    Escort {
        unit: EntityId,
        route: Route,
    },
    /// Auf einem Heeresflugplatz landen. Danach gilt die Einheit als untätig.
    Land {
        base: EntityId,
        route: Route,
    },
    /// In ein eigenes Fahrzeug oder Gebäude steigen.
    Board {
        carrier: EntityId,
        route: Route,
    },
    /// Zwischen Lager und Nachschubzentrum pendeln.
    Supply {
        depot: EntityId,
        /// Auf dem Weg zum Nachschubzentrum statt zum Lager.
        returning: bool,
        /// So lange wird schon geladen oder entladen.
        waited: u32,
        route: Route,
    },
    /// Nachschub abwerfen: geradeaus über die Zone hinweg und jenseits der Karte verschwinden.
    Airdrop {
        /// Fehlt nach dem Abwurf.
        zone: Option<EntityId>,
        /// Hier gehen die Kisten von Bord.
        at: Vec2,
        exit: Vec2,
    },
}

impl Order {
    pub(super) fn work(structure: EntityId) -> Self {
        Self::Work {
            structure,
            route: Route::default(),
            by_itself: false,
        }
    }

    fn tend(structure: EntityId) -> Self {
        Self::Work {
            structure,
            route: Route::default(),
            by_itself: true,
        }
    }
}

impl World {
    pub(super) fn move_group(
        &mut self,
        player: PlayerId,
        units: &[EntityId],
        to: Vec2,
        attack: bool,
    ) {
        for (index, to) in self.places(self.owned(player, units), to) {
            let unit = &mut self.units[index];
            unit.drive_to(&self.rules.units[unit.kind], &self.map, to, attack);
        }
    }

    /// Wo jede Einheit steht, wenn alle zusammen dorthin fahren
    pub(super) fn places(&self, movers: Vec<usize>, to: Vec2) -> Vec<(usize, Vec2)> {
        let flies = |i: &usize| self.rules.units[self.units[*i].kind].flies();
        let (air, ground): (Vec<usize>, Vec<usize>) = movers.into_iter().partition(flies);
        // Wer Trupps auf einen Graben schickt, will sie darin haben.
        let on_foot = |i: &usize| self.gait_of(*i) == Gait::Walking;
        let (squads, mut others): (Vec<usize>, Vec<usize>) = ground.into_iter().partition(on_foot);
        let slots = self.map.trench_formation(to, squads.len());
        let mut places = self.assign(squads.clone(), slots);
        others.extend((squads.iter()).filter(|i| !places.iter().any(|(placed, _)| placed == *i)));
        let gait = if others.iter().all(on_foot) {
            Gait::Walking
        } else {
            Gait::Driving
        };
        let slots = self.map.formation(to, others.len(), gait);
        let slots = self.rear_first(&others, slots);
        places.extend(self.assign(others, slots));
        let slots = self.map.air_formation(to, air.len());
        places.extend(self.assign(air, slots));
        places
    }

    pub(super) fn gait_of(&self, unit: usize) -> Gait {
        self.rules.units[self.units[unit].kind].gait()
    }

    /// Ordnet die Plätze so, dass die hintersten zuerst vergeben werden. Bekäme der Vorderste den Platz in der
    /// Mitte, stünde er den Nachkommenden im Weg und müsste noch einmal zur Seite. Im Graben zählt das nicht, dort
    /// kommt man aneinander vorbei.
    fn rear_first(&self, movers: &[usize], mut slots: Vec<Vec2>) -> Vec<Vec2> {
        let Some(goal) = slots.first().copied().filter(|_| slots.len() > 1) else {
            return slots;
        };
        let distance = |i: &usize| {
            let unit = &self.units[*i];
            ((unit.pos - goal).length_sq_raw(), unit.id)
        };
        let Some(lead) = movers.iter().copied().min_by_key(distance) else {
            return slots;
        };
        // Es zählt, woher der Weg am Ende kommt, nicht, wo die Gruppe losfährt.
        let lead = &self.units[lead];
        let kind = &self.rules.units[lead.kind];
        let path = kind.find_path(&self.map, lead.owner, lead.pos, goal);
        let way = path.get(1).copied().unwrap_or(lead.pos) - goal;
        let origin = goal + way * (ARRIVAL_WAY / way.length().max(Fx::ONE));
        slots.sort_by_key(|slot| Reverse((*slot - origin).length_sq_raw()));
        slots
    }

    /// Verteilt die Einheiten auf die Plätze.
    fn assign(&self, mut movers: Vec<usize>, slots: Vec<Vec2>) -> Vec<(usize, Vec2)> {
        let mut places = Vec::with_capacity(movers.len());
        for slot in slots {
            // Der jeweils Nächste bekommt den Platz, das vermeidet gekreuzte Wege.
            let Some(nearest) = (0..movers.len()).min_by_key(|m| {
                let unit = &self.units[movers[*m]];
                ((unit.pos - slot).length_sq_raw(), unit.id)
            }) else {
                break;
            };
            places.push((movers.swap_remove(nearest), slot));
        }
        places
    }

    /// Freier Parkplatz in der Nähe, auf den auch niemand anderes zufährt.
    pub(super) fn free_spot(&self, around: Vec2) -> Vec2 {
        let taken: Vec<Vec2> = self.units.iter().map(Unit::destination).collect();
        self.map
            .formation(around, taken.len() * 4 + 1, Gait::Driving)
            .into_iter()
            .find(|slot| !taken.iter().any(|t| t.is_within(*slot, PARKING_DISTANCE)))
            .unwrap_or(around)
    }

    /// Nach dem Anlegen eines Gebäudes: Wer untätig darin steht, macht Platz, und wer
    /// hindurchfahren wollte, bekommt einen neuen Weg.
    pub(super) fn reroute(&mut self) {
        for index in 0..self.units.len() {
            let unit = &self.units[index];
            let kind = &self.rules.units[unit.kind];
            if kind.flies() || !unit.is_outside() || !unit.is_real() {
                continue;
            }
            let goal = match &unit.order {
                Order::Idle if !kind.fits(&self.map, unit.pos) => self.free_spot(unit.pos),
                Order::Move { path, .. }
                    if !self.map.is_path_clear(unit.pos, path, kind.gait()) =>
                {
                    path[0]
                }
                _ => continue,
            };
            let attack = matches!(unit.order, Order::Move { attack: true, .. });
            self.units[index].drive_to(kind, &self.map, goal, attack);
        }
    }

    pub(super) fn drive(&mut self, contacts: &[Contact]) {
        let before: Vec<Vec2> = self.units.iter().map(|u| u.pos).collect();
        self.follow_orders(contacts);
        self.assign_pads();
        self.use_pads();
        self.fly_wings(contacts);
        self.separate();
        self.measure_movement(&before);
    }

    fn follow_orders(&mut self, contacts: &[Contact]) {
        let Self {
            units,
            structures,
            houses,
            landmarks,
            map,
            rules,
            sights,
            players,
            teams,
            tick,
            ..
        } = self;
        let tick = *tick;
        // Wo jeder steht oder hinfährt, damit sich niemand auf denselben Platz stellt.
        let mut taken: Vec<Option<Vec2>> = units.iter().map(|u| Some(u.destination())).collect();
        let worked_on: Vec<EntityId> = units.iter().filter_map(Unit::workplace).collect();
        let next_repair = |engineer: &Unit| {
            let next = base::next_repair(structures, rules, tick, engineer, &worked_on);
            next.or_else(|| ruin::next_repair(landmarks, rules, tick, engineer, &worked_on))
        };
        let road = Road::new(map, rules, *teams, units);
        for (index, unit) in units.iter_mut().enumerate() {
            if !unit.is_outside() || unit.wing.is_some() || !unit.is_real() || unit.is_low() {
                continue;
            }
            let kind = &rules.units[unit.kind];
            if unit.is_piloting() {
                // Befehle führt er aus, sobald seine Drohne angekommen ist.
                unit.brake(kind);
                continue;
            }
            taken[index] = None;
            let others = || taken.iter().flatten().copied();
            let sight = &sights[teams.of(unit.owner)];
            let bonus = progress::bonus_of(rules, players, map, unit);
            unit.pace = (100 + bonus.speed) * kind.footing(map, unit.pos).pace / 100;
            if unit.rams(kind, map).is_some() {
                unit.pace = unit.pace * RAMMING_PACE / 100;
            }
            unit.take_next_task(kind, map);
            unit.keep_post();
            unit.order = match std::mem::replace(&mut unit.order, Order::Idle) {
                // Zum Beispiel nach einem Haltbefehl im Tor
                Order::Idle if !kind.fits(map, unit.pos) => {
                    let path = map.exit(unit.pos, kind.gait()).into_iter().collect();
                    let attack = false;
                    Order::Move { path, attack }
                }
                Order::Idle => {
                    if !unit.step_aside(kind, &road) {
                        unit.helm.stalled = 0;
                        unit.brake(kind);
                    }
                    if unit.habits.tends && (tick + unit.id.0).is_multiple_of(TICKS_PER_SECOND) {
                        let next = next_repair(unit);
                        next.map_or(Order::Idle, Order::tend)
                    } else {
                        Order::Idle
                    }
                }
                // Zum Schießen anhalten, aber nicht in einem Gebäude
                Order::Move { path, attack }
                    if attack
                        && kind.fits(map, unit.pos)
                        && (unit.gun.target)
                            .is_some_and(|t| !unit.closes_in(rules, bonus, find(contacts, t))) =>
                {
                    unit.brake(kind);
                    Order::Move { path, attack }
                }
                Order::Move { mut path, attack } => {
                    unit.follow(kind, &road, &mut path, Some(kind.precision()));
                    if path.is_empty() {
                        Order::Idle
                    } else {
                        Order::Move { path, attack }
                    }
                }
                Order::Airdrop { zone, at, exit } => {
                    unit.speed = kind.speed;
                    unit.pos += unit.heading.unit() * unit.speed;
                    Order::Airdrop { zone, at, exit }
                }
                Order::Attack { target, mut route } => {
                    let range = rules.range_of(unit, bonus) * CHASE_RANGE;
                    let contact = find(contacts, target).filter(|c| !c.airborne);
                    let weapon = rules.weapon_of(unit).filter(|_| contact.is_some());
                    let goal = sight.place_of(contacts, target);
                    unit.close_in(kind, &road, &mut route, goal, range, weapon);
                    Order::Attack { target, route }
                }
                Order::Bombard { at, mut route } => {
                    let range = rules.range_of(unit, bonus) * CHASE_RANGE;
                    let goal = Some(Place::Point(at));
                    unit.close_in(kind, &road, &mut route, goal, range, rules.weapon_of(unit));
                    Order::Bombard { at, route }
                }
                Order::Escort {
                    unit: ward,
                    mut route,
                } => {
                    let goal = find(contacts, ward).map(|c| c.place);
                    let range = ESCORT_DISTANCE;
                    unit.approach(kind, &road, &mut route, goal, range, std::iter::empty());
                    match goal {
                        Some(_) => Order::Escort { unit: ward, route },
                        None => Order::Idle,
                    }
                }
                Order::Land { base, mut route } => {
                    let home = structures.iter().find(|s| s.id == base);
                    let pad = unit.hover.and_then(|h| h.pad).filter(|p| p.base == base);
                    let (goal, range) = match (home, pad) {
                        (Some(home), Some(pad)) => {
                            let entry = home.entry(kind, pad.stand);
                            (Some(Place::Point(entry)), ARRIVAL_RADIUS)
                        }
                        (home, _) => (home.map(|s| Place::Area(s.area)), pads::HOLDING),
                    };
                    unit.approach(kind, &road, &mut route, goal, range, std::iter::empty());
                    if goal.is_some() {
                        Order::Land { base, route }
                    } else {
                        Order::Idle
                    }
                }
                Order::Board { carrier, mut route } => {
                    let house = houses.iter().find(|h| h.id == carrier && h.is_standing());
                    let house = house.map(|h| Place::Area(h.area));
                    let goal = house.or_else(|| find(contacts, carrier).map(|c| c.place));
                    // Wer schon im Graben steht, bleibt bis zum Bunker darin.
                    let end = match goal {
                        Some(Place::Area(area)) if map.has_trench(unit.pos) => {
                            map.trench_beside(area, unit.pos)
                        }
                        _ => None,
                    };
                    let (target, range) = match end {
                        Some(end) => (Some(Place::Point(end)), ARRIVAL_RADIUS),
                        None => (goal, REACH),
                    };
                    unit.approach(kind, &road, &mut route, target, range, std::iter::empty());
                    match goal {
                        Some(_) => Order::Board { carrier, route },
                        None => Order::Idle,
                    }
                }
                Order::Work {
                    structure,
                    mut route,
                    by_itself,
                } => {
                    let site = structures.iter().find(|s| s.id == structure);
                    let is_mined = |s: &&Structure| teams.are_foes(s.owner, unit.owner);
                    let site = site.filter(|s| is_mined(s) || s.needs_work(rules));
                    let site = site.filter(|s| !by_itself || s.alarm(tick) == 0);
                    let landmark = landmarks.iter().find(|l| l.id == structure);
                    let landmark = landmark.filter(|l| {
                        l.needs_work(rules)
                            && l.is_open_to(unit.owner, *teams)
                            && (!by_itself || l.alarm(tick) == 0)
                    });
                    let goal = site.map(|s| s.area).or(landmark.map(|l| l.area));
                    let goal = goal.map(Place::Area);
                    unit.approach(kind, &road, &mut route, goal, REACH, others());
                    if goal.is_some() {
                        Order::Work {
                            structure,
                            route,
                            by_itself,
                        }
                    } else if by_itself {
                        let next = next_repair(unit);
                        next.map_or_else(|| unit.way_back(kind, map), Order::tend)
                    } else {
                        // Fertig. Wer mehrere Baustellen angelegt hat, bekommt sie alle gebaut.
                        base::next_site(structures, rules, unit.owner, unit.pos)
                            .map_or(Order::Idle, Order::work)
                    }
                }
                Order::Supply {
                    depot,
                    returning,
                    waited,
                    mut route,
                } => {
                    let goal = if returning {
                        supply::nearest_centre(structures, rules, unit.owner, unit.pos)
                            .map(|c| c.area)
                    } else {
                        sight.depot(depot).map(|d| d.area)
                    };
                    let goal = goal.map(Place::Area);
                    unit.approach(kind, &road, &mut route, goal, REACH, others());
                    Order::Supply {
                        depot,
                        returning,
                        waited,
                        route,
                    }
                }
            };
            taken[index] = Some(unit.destination());
        }
        road.grant(units, rules);
    }

    /// Notbehelf, falls jemand trotz Vorsicht einem anderen zu nahe kommt: schiebt überlappende
    /// Fahrzeuge auseinander. Wer steht, den schiebt keiner weg.
    fn separate(&mut self) {
        for i in 1..self.units.len() {
            let (left, right) = self.units.split_at_mut(i);
            let b = &mut right[0];
            for a in left {
                if self.teams.are_allied(a.owner, b.owner) && (a.squeeze > 0 || b.squeeze > 0)
                    || !a.is_outside()
                    || !b.is_outside()
                {
                    continue;
                }
                let (kind_a, kind_b) = (&self.rules.units[a.kind], &self.rules.units[b.kind]);
                let is_high = traffic::is_high(kind_a) || traffic::is_high(kind_b);
                if kind_a.flies() != kind_b.flies() || is_high || a.is_low() || b.is_low() {
                    continue;
                }
                let is_in_trench = |u: &Unit, kind| Road::is_in_trench(&self.map, kind, u.pos);
                if is_in_trench(a, kind_a) && is_in_trench(b, kind_b) {
                    continue;
                }
                let far = kind_a.radius + kind_b.radius;
                let delta = b.pos - a.pos;
                if delta.x.abs() >= far || delta.y.abs() >= far {
                    continue;
                }
                let outline = |u: &Unit, kind| (Shape::of(kind), u.pos, u.heading.unit());
                let Some((normal, depth)) =
                    traffic::overlap(outline(a, kind_a), outline(b, kind_b))
                else {
                    continue;
                };
                let moves = |u: &Unit| u.speed > 0 && u.is_real();
                let (share_a, share_b) = match (moves(a), moves(b)) {
                    _ if !a.is_real() => (0, 2),
                    _ if !b.is_real() => (2, 0),
                    (true, false) => (2, 0),
                    (false, true) => (0, 2),
                    _ => (1, 1),
                };
                let amount = (depth / 2).min(MAX_PUSH);
                let mut push = normal * amount;
                if share_a == share_b && a.speed > 0 {
                    // Wer sich frontal begegnet, weicht zur gleichen Seite aus.
                    let hand = if self.map.is_mirrored(a.pos) { -1 } else { 1 };
                    push += normal.perp() * (amount / 4 * hand);
                }
                slide(kind_a, &self.map, &mut a.pos, -push * Fx::from_num(share_a));
                slide(kind_b, &self.map, &mut b.pos, push * Fx::from_num(share_b));
            }
        }
    }

    fn measure_movement(&mut self, before: &[Vec2]) {
        for (unit, old) in self.units.iter_mut().zip(before) {
            unit.velocity = unit.pos - *old;
            unit.squeeze = unit.squeeze.saturating_sub(1);
            let driving = unit.speed > self.rules.units[unit.kind].speed / 4;
            let held_up = driving && unit.velocity.length() < unit.speed / 4;
            if held_up || unit.helm.waits {
                unit.stuck += 1;
            } else {
                unit.stuck = unit.stuck.saturating_sub(1);
            }
        }
    }
}

impl Unit {
    /// Gebäude, an dem die Einheit arbeiten soll
    fn workplace(&self) -> Option<EntityId> {
        match self.order {
            Order::Work { structure, .. } => Some(structure),
            _ => None,
        }
    }

    /// Merkt sich, wo die Einheit steht, solange sie keinen Befehl hat. Dorthin kehrt sie zurück, wenn
    /// sie sich aus eigenem Antrieb entfernt.
    fn keep_post(&mut self) {
        if !matches!(self.order, Order::Idle) {
            // Mit einem neuen Auftrag ist vergessen, wem sie gerade Platz gemacht hat. Sonst führe sie danach
            // erst dorthin.
            self.helm.aside = None;
        }
        match self.order {
            Order::Idle => _ = self.post.get_or_insert(self.pos),
            Order::Work {
                by_itself: true, ..
            } => {}
            _ => self.post = None,
        }
    }

    /// Auftrag, zum Posten zurückzukehren
    fn way_back(&self, kind: &UnitType, map: &Map) -> Order {
        match self.post {
            Some(post) if !self.pos.is_within(post, CROWDED_RADIUS) => Order::Move {
                path: kind.find_path(map, self.owner, self.pos, post),
                attack: false,
            },
            _ => Order::Idle,
        }
    }

    /// `kind` ist der eigene Typ der Einheit.
    pub(super) fn drive_to(&mut self, kind: &UnitType, map: &Map, to: Vec2, attack: bool) {
        self.order = Order::Move {
            path: kind.find_path(map, self.owner, self.pos, to),
            attack,
        };
        self.stuck = 0;
    }

    /// Wo die Einheit nach ihrem Auftrag stehen wird, soweit sich das sagen lässt.
    pub fn destination(&self) -> Vec2 {
        let path = match &self.order {
            Order::Idle => return self.pos,
            Order::Airdrop { exit, .. } => return *exit,
            Order::Move { path, .. } => path,
            Order::Attack { route, .. }
            | Order::Bombard { route, .. }
            | Order::Escort { route, .. }
            | Order::Land { route, .. }
            | Order::Board { route, .. }
            | Order::Work { route, .. }
            | Order::Supply { route, .. } => &route.path,
        };
        path.first().copied().unwrap_or(self.pos)
    }

    fn brake(&mut self, kind: &UnitType) {
        self.speed = (self.speed - kind.acceleration * 3).max(Fx::ZERO);
        let hovers = self.speed == 0 && !self.is_low();
        if kind.role == Role::AttackHelicopter && hovers && self.gun.is_aiming() {
            // Seine Waffen hängen fest am Rumpf, also folgt ihnen im Schwebeflug die Nase.
            self.heading.turn_towards(self.gun.direction, kind.turn);
        }
    }

    /// Steht die Einheit in Reichweite von `place` und nicht mehr in einem Gebäude?
    pub(super) fn has_reached(&self, rules: &Rules, map: &Map, place: Place, range: Fx) -> bool {
        place.is_within(self.pos, range) && rules.units[self.kind].fits(map, self.pos)
    }

    /// Fährt bis auf `range` Meter an ein Ziel heran und so weit um Häuser herum, dass `weapon` es trifft.
    fn close_in(
        &mut self,
        kind: &UnitType,
        road: &Road,
        route: &mut Route,
        goal: Option<Place>,
        range: Fx,
        weapon: Option<&WeaponType>,
    ) {
        let is_hidden = |goal: Place| {
            let Some(weapon) = weapon.filter(|_| !kind.flies()) else {
                return false;
            };
            // Links und rechts muss etwas Platz bleiben, sonst streift der Schuss die Ecke.
            let aim = goal.aim_point(self.pos);
            let way = aim - self.pos;
            let aside = way.perp() / way.length().max(Fx::ONE) * ELBOW_ROOM;
            [self.pos + aside, self.pos - aside]
                .into_iter()
                .any(|from| !weapon.has_line(road.map, from, goal))
        };
        let range = if goal.is_some_and(is_hidden) {
            Fx::ZERO
        } else {
            range
        };
        self.approach(kind, road, route, goal, range, std::iter::empty());
    }

    /// Fährt bis auf `range` Meter an das Ziel heran und wartet dort. An einem Gebäude sucht
    /// sich die Einheit einen Platz mit Abstand zu `taken`.
    fn approach(
        &mut self,
        kind: &UnitType,
        road: &Road,
        route: &mut Route,
        goal: Option<Place>,
        range: Fx,
        taken: impl Iterator<Item = Vec2>,
    ) {
        let map = road.map;
        let has_reached =
            |goal: &Place| goal.is_within(self.pos, range) && kind.fits(map, self.pos);
        let Some(goal) = goal.filter(|goal| !has_reached(goal)) else {
            *route = Route::default();
            self.helm = Helm::default();
            self.brake(kind);
            return;
        };
        // Solange die Einheit aus einem Gebäude fährt, bleibt der Weg durch das Tor gültig.
        if route.renew_in == 0 && (route.path.is_empty() || kind.fits(map, self.pos)) {
            match goal {
                Place::Point(pos) => route.path = kind.find_path(map, self.owner, self.pos, pos),
                Place::Area(area) if kind.flies() => {
                    route.path = vec![area.nearest_point(self.pos)];
                }
                Place::Area(area) => {
                    let taken: Vec<Vec2> = taken.collect();
                    // Ein Platz, der noch frei ist, bleibt es: Sonst rangieren Lastwagen hin und her.
                    let is_free = |spot: &Vec2| {
                        area.is_within(*spot, range)
                            && !taken.iter().any(|t| t.is_within(*spot, PARKING_DISTANCE))
                    };
                    if !route.path.first().is_some_and(is_free) {
                        let taken = taken.into_iter();
                        let costs = kind.costs.avoiding(self.owner);
                        route.path = map.find_path_beside(self.pos, area, taken, &costs);
                    }
                }
            }
            route.renew_in = RENEW_INTERVAL;
        }
        route.renew_in = route.renew_in.saturating_sub(1);
        self.follow(kind, road, &mut route.path, None);
    }

    /// Rückt sie beim Angriffsmarsch weiter vor, obwohl sie schon schießen kann? Bliebe die erste Reihe
    /// am Rand ihrer Reichweite stehen, käme die zweite nicht zum Schuss. Haubitzen bleiben hinten.
    fn closes_in(&self, rules: &Rules, bonus: Bonus, target: Option<&Contact>) -> bool {
        let is_direct = rules.weapon_of(self).is_some_and(|w| w.min_range == 0);
        let reach = rules.range_of(self, bonus) * CLOSING_RANGE;
        is_direct && target.is_some_and(|c| !c.place.is_within(self.pos, reach))
    }

    /// Macht untätig Platz, wenn jemand darum gebeten hat, und kehrt danach zurück. Liefert, ob sie
    /// unterwegs ist.
    fn step_aside(&mut self, kind: &UnitType, road: &Road) -> bool {
        let Some(mut aside) = self.helm.aside.take() else {
            return false;
        };
        if self.gun.target.is_some() {
            return false;
        }
        if aside.path.is_empty() {
            aside.wait = aside.wait.saturating_sub(1);
            if aside.wait == 0 {
                // Der Heimweg ist kein neuer Gefallen: Danach ist die Sache erledigt.
                let post = self.post.unwrap_or(self.pos);
                if self.pos.is_within(post, WAYPOINT_RADIUS) {
                    return false;
                }
                aside.path = kind.find_path(road.map, self.owner, self.pos, post);
                aside.wait = 1;
            }
            self.helm.aside = Some(aside);
            return false;
        }
        self.follow(kind, road, &mut aside.path, Some(kind.precision()));
        self.helm.aside = Some(aside);
        true
    }

    /// Fährt den Weg ein Stück ab und entfernt erreichte Punkte. Ist er danach leer, ist das
    /// Fahrzeug am Ziel. `precision` sagt, wie genau es den letzten Punkt treffen muss. Ist dort kein
    /// Platz, gibt es sich mit einem in der Nähe zufrieden. Ohne Angabe zählt nur der Punkt selbst.
    fn follow(
        &mut self,
        kind: &UnitType,
        road: &Road,
        path: &mut Vec<Vec2>,
        precision: Option<Fx>,
    ) {
        let map = road.map;
        while path.len() > 1 && self.has_passed(kind, map, path) {
            path.pop();
        }
        if self.helm.astray % ASTRAY_CHECK == ASTRAY_CHECK - 1
            && let Some(next) = path.last()
            && !map.is_path_clear(self.pos, &[*next], kind.gait())
        {
            // Beim Ausweichen vom Weg abgekommen, und jetzt ist eine Ecke dazwischen
            *path = kind.find_path(map, self.owner, self.pos, path[0]);
        }
        // Geduld braucht nur, wer einen Platz in einer Gruppe hat. Ein Transporter am Lager verlöre damit Zeit.
        let last_metres = precision.map_or(CROWDED_RADIUS, |_| LAST_METRES);
        let arriving = matches!(path[..], [to] if to.is_within(self.pos, last_metres));
        self.helm.watch_progress(self.pos, self.speed, arriving);
        if self.helm.stalled >= STALLED_REPATH && !path.is_empty() {
            *path = kind.find_path(map, self.owner, self.pos, path[0]);
            self.helm.stalled = 0;
            self.squeeze = SQUEEZE_TICKS;
        }
        let Some(next) = path.last().copied() else {
            self.helm.waits = false;
            self.brake(kind);
            return;
        };

        let delta = next - self.pos;
        let distance = delta.length();
        let last_leg = path.len() == 1;
        // Wer noch im Gebäude steht, drückt weiter, bis das Tor frei ist.
        // Wer in den Graben soll, gibt nicht schon davor auf.
        let is_outside_trench = Road::is_in_trench(map, kind, next) && !map.has_trench(self.pos);
        let is_held_up = !is_outside_trench && self.stuck >= STUCK_ARRIVED
            || self.helm.stalled >= STALLED_ARRIVED
            || self.helm.arriving >= LONGEST_ARRIVAL;
        let crowded = precision.is_some()
            && is_held_up
            && (distance < CROWDED_RADIUS || self.helm.arriving >= LONGEST_APPROACH)
            && kind.fits(map, self.pos);
        let near = self.speed.max(precision.unwrap_or(ARRIVAL_RADIUS));
        if last_leg && (distance <= near || crowded) {
            path.clear();
            self.speed = Fx::ZERO;
            self.helm.waits = false;
            self.helm.reversing = false;
            self.helm.stalled = 0;
            self.helm.arriving = 0;
            return;
        }

        if (STALLED_BACK..STALLED_BACK + 2).contains(&self.helm.stalled) && kind.steers() {
            self.helm.backing = BACKING_TICKS;
        }
        if self.helm.backing > 0 {
            self.helm.backing -= 1;
            self.helm.waits = false;
            if self.back_up(kind, road) {
                return;
            }
            self.helm.backing = 0;
        }

        let aim = delta / distance;
        let must_ask = || self.helm.stalled > PATIENCE || road.is_taken(next, self.id);
        let is_far = !last_leg || distance > last_metres || distance > CROWDED_RADIUS && must_ask();
        let course = road.steer(self, kind, aim, distance, is_far);
        let mut top = percent(percent(kind.speed, self.pace), course.pace);
        if last_leg {
            // Bremsweg: v² = 2·a·s
            top = top.min((kind.acceleration * distance * 2).sqrt());
        }
        let wanted_reverse = self.wants_reverse(kind, road, course.direction, distance, last_leg);
        if wanted_reverse != self.helm.reversing {
            // Erst anhalten, dann den Gang wechseln
            if self.speed > kind.acceleration * 3 {
                self.brake(kind);
                self.roll(kind, map);
                return;
            }
            self.helm.reversing = wanted_reverse;
        }
        self.turn_and_go(kind, road, course.direction, top);
    }

    /// Ist der nächste Zwischenpunkt erledigt? In seiner Nähe genügt es, wenn der übernächste frei vor
    /// der Einheit liegt, denn auf dem Punkt selbst könnte jemand stehen.
    fn has_passed(&self, kind: &UnitType, map: &Map, path: &[Vec2]) -> bool {
        let (next, after) = (path[path.len() - 1], path[path.len() - 2]);
        // Im Graben kürzt niemand über die Brustwehr ab, und kein Panzer durch ein Haus.
        let may_cut = !map.has_trench(next);
        let gait = kind.gait().sparing();
        self.pos.is_within(next, WAYPOINT_RADIUS)
            || may_cut
                && self.pos.is_within(next, PASSED_RADIUS)
                && map.is_path_clear(self.pos, &[after], gait)
    }

    /// Lohnt der Rückwärtsgang? Räder können nicht auf der Stelle drehen, und für ein paar Meter
    /// dreht auch ein Panzer nicht um.
    fn wants_reverse(
        &mut self,
        kind: &UnitType,
        road: &Road,
        direction: Vec2,
        distance: Fx,
        last_leg: bool,
    ) -> bool {
        self.helm.forward = self.helm.forward.saturating_sub(1);
        if !kind.steers() || !kind.fits(road.map, self.pos) || self.helm.forward > 0 {
            return false;
        }
        let mut heading = self.heading;
        let off = heading.turn_towards(direction.angle(), 0);
        let is_wheeled = kind.mobility == Mobility::Wheeled;
        let limit = match (is_wheeled, self.helm.reversing) {
            (_, true) => NARROW_ANGLE,
            (true, false) => WIDE_ANGLE,
            (false, false) => BACK_ANGLE,
        };
        let is_short = last_leg && distance < REVERSE_DISTANCE;
        let mut room = kind.radius + Fx::from_num(2);
        if is_short {
            room = room.min(distance);
        }
        let circles = is_wheeled && self.would_circle(direction * distance);
        let is_behind = off > limit && (is_wheeled || is_short);
        if !is_behind && !circles {
            return false;
        }
        // Ketten drehen das Heck auf der Stelle zum Ziel, Räder rollen dorthin, wo es gerade hinzeigt.
        let back = if is_wheeled {
            -self.heading.unit()
        } else {
            direction
        };
        if !road.is_free(self, kind, back, room) {
            self.helm.forward = FORWARD_TICKS;
            return false;
        }
        if !self.helm.reversing {
            self.helm.backs_in = is_short && off > BACK_ANGLE;
        } else if circles {
            // Auch rückwärts käme sie nur im Kreis herum: erst die Nase zum Ziel schwenken.
            self.helm.backs_in = false;
        }
        true
    }

    /// Liegt der Punkt `way` neben der Einheit so nahe, dass sie ihn vorwärts nur umkreisen würde?
    fn would_circle(&self, way: Vec2) -> bool {
        let nose = self.heading.unit();
        let side = (way.x * nose.perp().x + way.y * nose.perp().y).signum();
        let slack = if self.helm.reversing { 1 } else { 0 };
        way.is_within(
            nose.perp() * (TURN_RADIUS * side),
            TURN_RADIUS - Fx::from_num(1 - slack),
        )
    }

    /// Lenkt in Richtung `direction` und fährt je nach Gang vorwärts oder rückwärts, höchstens mit
    /// Tempo `top`.
    fn turn_and_go(&mut self, kind: &UnitType, road: &Road, direction: Vec2, top: Fx) {
        // Wo es zum Wenden zu eng ist, dreht zur Not auch ein Lastwagen auf der Stelle.
        let is_wheeled = kind.mobility == Mobility::Wheeled
            && road.map.is_open(self.pos)
            && self.helm.stalled < STALLED_PIVOT;
        // Zu einem nahen Ziel geht es gerade zurück, sonst schwenkt dabei die Nase herum.
        let backs_straight = self.helm.reversing && self.helm.backs_in;
        let course = if backs_straight {
            -direction
        } else {
            direction
        };
        let nose = self.heading.unit();
        let blocked = is_wheeled
            && !self.helm.reversing
            && !road.map.is_open(self.pos + nose * (kind.radius + Fx::ONE));
        let turn = if is_wheeled && !blocked {
            let reach = u64::try_from(self.speed.max(Fx::lit("0.03")).to_bits()).unwrap_or(0);
            let limit = (reach * TURN_PER_METRE) >> 32;
            kind.turn.min(u32::try_from(limit).unwrap_or(u32::MAX))
        } else {
            kind.turn
        };
        let off = self.heading.turn_towards(course.angle(), turn);
        let wanted = if self.helm.reversing {
            match off {
                _ if !backs_straight => percent(top, CURVE_PACE),
                0..HALF_SPEED_ANGLE => percent(top, REVERSE_PACE),
                _ if is_wheeled => percent(top, CURVE_PACE),
                _ => Fx::ZERO,
            }
        } else {
            match off {
                0..FULL_SPEED_ANGLE => top,
                FULL_SPEED_ANGLE..HALF_SPEED_ANGLE => top / 2,
                _ if is_wheeled && !blocked => percent(top, CURVE_PACE),
                _ => Fx::ZERO,
            }
        };
        self.helm.turning = wanted == 0;
        self.change_speed(kind, wanted);
        self.roll(kind, road.map);
    }

    /// Setzt gerade zurück. Liefert, ob dahinter Platz ist.
    fn back_up(&mut self, kind: &UnitType, road: &Road) -> bool {
        let behind = -self.heading.unit();
        if !road.is_free(self, kind, behind, kind.radius + Fx::from_num(2)) {
            return false;
        }
        if !self.helm.reversing {
            self.speed = Fx::ZERO;
            self.helm.reversing = true;
        }
        self.change_speed(kind, percent(kind.speed, REVERSE_PACE / 2));
        self.roll(kind, road.map);
        true
    }

    fn change_speed(&mut self, kind: &UnitType, wanted: Fx) {
        self.speed = if self.speed < wanted {
            (self.speed + kind.acceleration).min(wanted)
        } else {
            (self.speed - kind.acceleration * 3).max(wanted)
        };
    }

    /// Rollt einen Tick lang in Fahrtrichtung.
    fn roll(&mut self, kind: &UnitType, map: &Map) {
        let way = self.heading.unit() * self.speed;
        let step = if self.helm.reversing { -way } else { way };
        slide(kind, map, &mut self.pos, step);
    }
}

impl UnitType {
    /// Kann die Einheit hier sein, ohne in einem Hindernis zu stecken?
    fn fits(&self, map: &Map, pos: Vec2) -> bool {
        self.flies() || map.is_open_for(pos, self.gait())
    }

    /// So nahe kommt sie einem Punkt, zu dem man sie schickt. Räder rangieren nicht um jeden Meter.
    fn precision(&self) -> Fx {
        if self.mobility == Mobility::Wheeled {
            WHEELED_ARRIVAL
        } else {
            ARRIVAL_RADIUS
        }
    }

    /// Hat sie ein Lenkrad oder Ketten? Dann kann sie auch zurücksetzen.
    fn steers(&self) -> bool {
        matches!(self.mobility, Mobility::Tracked | Mobility::Wheeled)
    }

    /// Weg wie in [`Map::find_path`]. Was fliegt, nimmt den geraden.
    fn find_path(&self, map: &Map, owner: PlayerId, from: Vec2, to: Vec2) -> Vec<Vec2> {
        if self.flies() {
            vec![map.clamp(to)]
        } else {
            map.find_path(from, to, &self.costs.avoiding(owner))
        }
    }
}

/// Bewegt einen Punkt und gleitet dabei an Hindernissen entlang. Wer in einem Gebäude steht,
/// darf sich frei bewegen, sonst käme er nicht heraus.
fn slide(kind: &UnitType, map: &Map, pos: &mut Vec2, step: Vec2) {
    if kind.flies() {
        *pos = map.clamp(*pos + step);
        return;
    }
    let along_x = Vec2::new(step.x, Fx::ZERO);
    let along_y = Vec2::new(Fx::ZERO, step.y);
    let is_open = |pos: Vec2| map.is_open_for(pos, kind.gait());
    let inside = !is_open(*pos);
    if let Some(step) = [step, along_x, along_y]
        .into_iter()
        .find(|s| inside || is_open(*pos + *s))
    {
        *pos += step;
    }
}

#[cfg(test)]
mod tests {
    use std::sync::Arc;

    use super::*;
    use crate::rules::{Faction, Role, RuleFiles, Rules};
    use crate::scenario::Scenario;
    use crate::world::{Event, Terms};

    const FILES: RuleFiles = RuleFiles {
        units: include_str!("../../../../game/data/units.ron"),
        weapons: include_str!("../../../../game/data/weapons.ron"),
        damage: include_str!("../../../../game/data/damage.ron"),
        structures: include_str!("../../../../game/data/structures.ron"),
        upgrades: include_str!("../../../../game/data/upgrades.ron"),
        terrain: include_str!("../../../../game/data/terrain.ron"),
        ranks: include_str!("../../../../game/data/ranks.ron"),
        landmarks: include_str!("../../../../game/data/landmarks.ron"),
        houses: include_str!("../../../../game/data/houses.ron"),
        projects: include_str!("../../../../game/data/projects.ron"),
    };
    const MAP: &str = include_str!("testdata/engstelle.txt");

    /// In dieser Stellung an der engsten Stelle einer früheren Karte standen in einer Partie zwischen
    /// Transportern und Panzern alle für immer still.
    #[test]
    fn jam_in_a_narrow_gap_dissolves() {
        // Das Nachschubzentrum steht jenseits der Engstelle.
        let mut rows: Vec<String> = MAP.replace('1', ".").lines().map(String::from).collect();
        rows[14].replace_range(46..47, "1");
        let scenario = Scenario {
            points: 0,
            name: "Stau".into(),
            seed: 1,
            players: vec![Faction::Russia],
            supplies: 0,
            depot_boxes: 1000,
            base: "supply_centre".into(),
            army: Vec::new(),
            teams: Vec::new(),
            starts: Vec::new(),
            terms: Terms::default(),
        };
        let rules = Arc::new(Rules::from_ron(&FILES).unwrap());
        let map = Map::from_text(&rows.join("\n")).unwrap();
        let mut world = World::new(rules, map, &scenario).unwrap();
        let near = |d: &&supply::Depot| d.area.is_within(Vec2::from_metres(122, 70), Fx::ONE);
        let depot = world.depots.iter().find(near).unwrap().id;

        // Ort in Dezimetern, Fahrtrichtung in Grad
        let trucks = [
            (1446, 952, 257, false),
            (1520, 949, 206, false),
            (1510, 1016, 241, false),
            (1403, 956, 341, true),
            (1441, 1018, 284, false),
            (1479, 885, 162, false),
            (1408, 888, 45, true),
        ];
        let tanks = [(1438, 828, 105), (1376, 834, 47), (1475, 903, 53)];
        let place = |world: &mut World, role, (x, y): (i32, i32), degrees| {
            let kind = world.rules.find(Faction::Russia, role).unwrap();
            let pos = Vec2::new(Fx::from_num(x) / 10, Fx::from_num(y) / 10);
            world.spawn(PlayerId(0), kind, pos, Angle::from_degrees(degrees));
            world.units.len() - 1
        };
        for (x, y, degrees, returning) in trucks {
            let index = place(&mut world, Role::SupplyTruck, (x, y), degrees);
            let unit = &mut world.units[index];
            unit.cargo = if returning { 4 } else { 0 };
            unit.order = Order::Supply {
                depot,
                returning,
                waited: 0,
                route: Route::default(),
            };
        }
        for (x, y, degrees) in tanks {
            let index = place(&mut world, Role::MainBattleTank, (x, y), degrees);
            let kind = &world.rules.units[world.units[index].kind];
            world.units[index].drive_to(kind, &world.map, Vec2::from_metres(290, 70), false);
        }

        let mut deliveries = 0;
        for _ in 0..90 * TICKS_PER_SECOND {
            world.step(&[]);
            let is_delivery = |e: &&Event| matches!(e, Event::Delivered { .. });
            deliveries += world.events().iter().filter(is_delivery).count();
        }
        assert!(deliveries >= 7, "nur {deliveries} Lieferungen");
        for unit in world.units.iter().skip(trucks.len()) {
            assert!(matches!(unit.order, Order::Idle), "{unit:?} fährt noch");
        }
    }
}
