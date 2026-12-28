// SPDX-License-Identifier: GPL-3.0-or-later
//! Fahren: Aufträge, Wege, Ausweichen.

use super::{Contact, EntityId, PlayerId, REACH, TICKS_PER_SECOND, Unit, World};
use super::{Place, base, progress, supply};
use crate::map::{Map, PARKING_DISTANCE};
use crate::num::{Angle, Fx, Vec2, percent};
use crate::rules::{Role, Rules, UnitType};

/// Abstand, ab dem ein Zwischenpunkt als erreicht gilt.
const WAYPOINT_RADIUS: Fx = Fx::const_from_int(2);
/// Abstand, ab dem das Ziel als erreicht gilt.
const ARRIVAL_RADIUS: Fx = Fx::lit("0.3");
/// Wer so nah am Ziel nicht weiterkommt, ist angekommen: Der Platz ist besetzt.
const CROWDED_RADIUS: Fx = Fx::const_from_int(12);
/// Größte Verschiebung pro Tick, wenn sich zwei Fahrzeuge überlappen.
const MAX_PUSH: Fx = Fx::lit("0.5");
/// Verfolger halten bei diesem Anteil der Reichweite an, damit das Ziel nicht sofort entwischt.
const CHASE_RANGE: Fx = Fx::lit("0.9");

const FULL_SPEED_ANGLE: u32 = Angle::from_degrees(8).0;
const HALF_SPEED_ANGLE: u32 = Angle::from_degrees(30).0;

const RENEW_INTERVAL: u32 = TICKS_PER_SECOND;
const STUCK_ARRIVED: u32 = 10;
const STUCK_REPATH: u32 = 45;
/// So lange darf sich ein festsitzendes Fahrzeug an eigenen vorbeischieben. Sonst blockieren sich
/// Kolonnen, die sich an einer Engstelle begegnen, für immer.
const SQUEEZE_TICKS: u32 = 3 * TICKS_PER_SECOND;

/// Weg zu einem Ziel, das sich bewegen oder verschwinden kann. Er wird jede Sekunde erneuert.
#[derive(Clone, Debug, Default, Hash)]
pub struct Route {
    pub(super) path: Vec<Vec2>,
    renew_in: u32,
}

#[derive(Clone, Debug, Hash)]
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
    /// Gebäude errichten oder reparieren.
    Work {
        structure: EntityId,
        route: Route,
        /// Aus eigenem Antrieb, also durch die Auto-Reparatur
        by_itself: bool,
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
        let movers = self.owned(player, units);
        let flies = |i: &usize| self.rules.units[self.units[*i].kind].flies();
        let (air, ground): (Vec<usize>, Vec<usize>) = movers.into_iter().partition(flies);
        let slots = self.map.formation(to, ground.len());
        self.assign(ground, slots, attack);
        let slots = self.map.air_formation(to, air.len());
        self.assign(air, slots, attack);
    }

    /// Schickt jede Einheit an einen der Plätze.
    fn assign(&mut self, mut movers: Vec<usize>, slots: Vec<Vec2>, attack: bool) {
        for slot in slots {
            // Der jeweils Nächste bekommt den Platz, das vermeidet gekreuzte Wege.
            let Some(nearest) = (0..movers.len()).min_by_key(|m| {
                let unit = &self.units[movers[*m]];
                ((unit.pos - slot).length_sq_raw(), unit.id)
            }) else {
                break;
            };
            let unit = &mut self.units[movers.swap_remove(nearest)];
            unit.drive_to(&self.rules.units[unit.kind], &self.map, slot, attack);
        }
    }

    /// Freier Parkplatz in der Nähe, auf den auch niemand anderes zufährt.
    pub(super) fn free_spot(&self, around: Vec2) -> Vec2 {
        let taken: Vec<Vec2> = self.units.iter().map(Unit::destination).collect();
        self.map
            .formation(around, taken.len() * 4 + 1)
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
            if kind.flies() {
                continue;
            }
            let goal = match &unit.order {
                Order::Idle if !self.map.is_open(unit.pos) => self.free_spot(unit.pos),
                Order::Move { path, .. } if !self.map.is_path_clear(unit.pos, path) => path[0],
                _ => continue,
            };
            let attack = matches!(unit.order, Order::Move { attack: true, .. });
            self.units[index].drive_to(kind, &self.map, goal, attack);
        }
    }

    pub(super) fn drive(&mut self, contacts: &[Contact]) {
        let before: Vec<Vec2> = self.units.iter().map(|u| u.pos).collect();
        self.follow_orders(contacts);
        self.separate();
        self.measure_movement(&before);
    }

    fn follow_orders(&mut self, contacts: &[Contact]) {
        let Self {
            units,
            structures,
            map,
            rules,
            sights,
            players,
            tick,
            ..
        } = self;
        let tick = *tick;
        // Wo jeder steht oder hinfährt, damit sich niemand auf denselben Platz stellt.
        let mut taken: Vec<Option<Vec2>> = units.iter().map(|u| Some(u.destination())).collect();
        let worked_on: Vec<EntityId> = units.iter().filter_map(Unit::workplace).collect();
        for (index, unit) in units.iter_mut().enumerate() {
            taken[index] = None;
            let others = || taken.iter().flatten().copied();
            let kind = &rules.units[unit.kind];
            let sight = &sights[usize::from(unit.owner.0)];
            let bonus = progress::bonus_of(rules, players, map, unit);
            unit.pace = (100 + bonus.speed) * kind.footing(map, unit.pos).pace / 100;
            unit.keep_post();
            unit.order = match std::mem::replace(&mut unit.order, Order::Idle) {
                // Zum Beispiel nach einem Haltbefehl im Tor
                Order::Idle if !kind.fits(map, unit.pos) => {
                    let path = map.exit(unit.pos).into_iter().collect();
                    let attack = false;
                    Order::Move { path, attack }
                }
                Order::Idle => {
                    unit.brake(kind);
                    if unit.tends && (tick + unit.id.0).is_multiple_of(TICKS_PER_SECOND) {
                        let next = base::next_repair(structures, rules, tick, unit, &worked_on);
                        next.map_or(Order::Idle, Order::tend)
                    } else {
                        Order::Idle
                    }
                }
                // Zum Schießen anhalten, aber nicht in einem Gebäude
                Order::Move { path, attack }
                    if attack && unit.gun.target.is_some() && kind.fits(map, unit.pos) =>
                {
                    unit.brake(kind);
                    Order::Move { path, attack }
                }
                Order::Move { mut path, attack } => {
                    unit.follow(kind, map, &mut path);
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
                    let goal = sight.place_of(contacts, target);
                    unit.approach(kind, map, &mut route, goal, range, std::iter::empty());
                    Order::Attack { target, route }
                }
                Order::Work {
                    structure,
                    mut route,
                    by_itself,
                } => {
                    let site = structures.iter().find(|s| s.id == structure);
                    let site = site.filter(|s| s.needs_work(rules));
                    let site = site.filter(|s| !by_itself || s.alarm(tick) == 0);
                    let goal = site.map(|s| Place::Area(s.area));
                    unit.approach(kind, map, &mut route, goal, REACH, others());
                    if goal.is_some() {
                        Order::Work {
                            structure,
                            route,
                            by_itself,
                        }
                    } else if by_itself {
                        let next = base::next_repair(structures, rules, tick, unit, &worked_on);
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
                    } else {
                        sight.depot(depot).map(|d| d.area)
                    };
                    let goal = goal.map(Place::Area);
                    unit.approach(kind, map, &mut route, goal, REACH, others());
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
    }

    /// Schiebt überlappende Fahrzeuge auseinander.
    fn separate(&mut self) {
        for i in 1..self.units.len() {
            let (left, right) = self.units.split_at_mut(i);
            let b = &mut right[0];
            for a in left {
                if a.owner == b.owner && (a.squeeze > 0 || b.squeeze > 0) {
                    continue;
                }
                let (kind_a, kind_b) = (&self.rules.units[a.kind], &self.rules.units[b.kind]);
                // Transportflugzeuge fliegen weit über allem anderen.
                let is_high = [kind_a, kind_b].iter().any(|k| k.role == Role::CargoPlane);
                if kind_a.flies() != kind_b.flies() || is_high {
                    continue;
                }
                let gap = kind_a.radius + kind_b.radius;
                let delta = b.pos - a.pos;
                if delta.x.abs() >= gap || delta.y.abs() >= gap {
                    continue;
                }
                let distance = delta.length();
                if distance >= gap {
                    continue;
                }
                let normal = if distance == 0 {
                    Vec2::from_metres(1, 0)
                } else {
                    delta / distance
                };
                let amount = ((gap - distance) / 2).min(MAX_PUSH);
                let mut push = normal * amount;
                if a.speed > 0 && b.speed > 0 {
                    // Wer sich frontal begegnet, weicht zur gleichen Seite aus.
                    push += normal.perp() * (amount / 4);
                }
                slide(kind_a, &self.map, &mut a.pos, -push);
                slide(kind_b, &self.map, &mut b.pos, push);
            }
        }
    }

    fn measure_movement(&mut self, before: &[Vec2]) {
        for (unit, old) in self.units.iter_mut().zip(before) {
            unit.velocity = unit.pos - *old;
            unit.squeeze = unit.squeeze.saturating_sub(1);
            let driving = unit.speed > self.rules.units[unit.kind].speed / 4;
            if driving && unit.velocity.length() < unit.speed / 4 {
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
                path: kind.find_path(map, self.pos, post),
                attack: false,
            },
            _ => Order::Idle,
        }
    }

    /// `kind` ist der eigene Typ der Einheit.
    pub(super) fn drive_to(&mut self, kind: &UnitType, map: &Map, to: Vec2, attack: bool) {
        self.order = Order::Move {
            path: kind.find_path(map, self.pos, to),
            attack,
        };
        self.stuck = 0;
    }

    /// Wo die Einheit nach ihrem Auftrag stehen wird, soweit sich das sagen lässt.
    fn destination(&self) -> Vec2 {
        let path = match &self.order {
            Order::Idle => return self.pos,
            Order::Airdrop { exit, .. } => return *exit,
            Order::Move { path, .. } => path,
            Order::Attack { route, .. }
            | Order::Work { route, .. }
            | Order::Supply { route, .. } => &route.path,
        };
        path.first().copied().unwrap_or(self.pos)
    }

    fn brake(&mut self, kind: &UnitType) {
        self.speed = (self.speed - kind.acceleration * 3).max(Fx::ZERO);
    }

    /// Steht die Einheit in Reichweite von `place` und nicht mehr in einem Gebäude?
    pub(super) fn has_reached(&self, rules: &Rules, map: &Map, place: Place, range: Fx) -> bool {
        place.is_within(self.pos, range) && rules.units[self.kind].fits(map, self.pos)
    }

    /// Fährt bis auf `range` Meter an das Ziel heran und wartet dort. An einem Gebäude sucht
    /// sich die Einheit einen Platz mit Abstand zu `taken`.
    fn approach(
        &mut self,
        kind: &UnitType,
        map: &Map,
        route: &mut Route,
        goal: Option<Place>,
        range: Fx,
        taken: impl Iterator<Item = Vec2>,
    ) {
        let has_reached =
            |goal: &Place| goal.is_within(self.pos, range) && kind.fits(map, self.pos);
        let Some(goal) = goal.filter(|goal| !has_reached(goal)) else {
            *route = Route::default();
            self.brake(kind);
            return;
        };
        // Solange die Einheit aus einem Gebäude fährt, bleibt der Weg durch das Tor gültig.
        if route.renew_in == 0 && (route.path.is_empty() || kind.fits(map, self.pos)) {
            route.path = match goal {
                Place::Point(pos) => kind.find_path(map, self.pos, pos),
                Place::Area(area) if kind.flies() => vec![area.nearest_point(self.pos)],
                Place::Area(area) => map.find_path_beside(self.pos, area, taken, &kind.costs),
            };
            route.renew_in = RENEW_INTERVAL;
        }
        route.renew_in = route.renew_in.saturating_sub(1);
        self.follow(kind, map, &mut route.path);
    }

    /// Fährt den Weg ein Stück ab und entfernt erreichte Punkte. Ist er danach leer, ist das
    /// Fahrzeug am Ziel.
    fn follow(&mut self, kind: &UnitType, map: &Map, path: &mut Vec<Vec2>) {
        while path.len() > 1
            && path
                .last()
                .is_some_and(|p| self.pos.is_within(*p, WAYPOINT_RADIUS))
        {
            path.pop();
        }
        if self.stuck >= STUCK_REPATH && !path.is_empty() {
            *path = kind.find_path(map, self.pos, path[0]);
            self.stuck = 0;
            self.squeeze = SQUEEZE_TICKS;
        }
        let Some(next) = path.last().copied() else {
            self.brake(kind);
            return;
        };

        let delta = next - self.pos;
        let distance = delta.length();
        let last_leg = path.len() == 1;
        // Wer noch im Gebäude steht, drückt weiter, bis das Tor frei ist.
        let crowded =
            self.stuck >= STUCK_ARRIVED && distance < CROWDED_RADIUS && kind.fits(map, self.pos);
        if last_leg && (distance <= self.speed.max(ARRIVAL_RADIUS) || crowded) {
            path.clear();
            self.speed = Fx::ZERO;
            return;
        }

        let off = self.heading.turn_towards(delta.angle(), kind.turn);
        let top = percent(kind.speed, self.pace);
        let mut wanted = match off {
            0..FULL_SPEED_ANGLE => top,
            FULL_SPEED_ANGLE..HALF_SPEED_ANGLE => top / 2,
            _ => Fx::ZERO,
        };
        if last_leg {
            // Bremsweg: v² = 2·a·s
            wanted = wanted.min((kind.acceleration * distance * 2).sqrt());
        }
        self.speed = if self.speed < wanted {
            (self.speed + kind.acceleration).min(wanted)
        } else {
            (self.speed - kind.acceleration * 3).max(wanted)
        };
        slide(kind, map, &mut self.pos, self.heading.unit() * self.speed);
    }
}

impl UnitType {
    /// Kann die Einheit hier sein, ohne in einem Hindernis zu stecken?
    fn fits(&self, map: &Map, pos: Vec2) -> bool {
        self.flies() || map.is_open(pos)
    }

    /// Weg wie in [`Map::find_path`]. Was fliegt, nimmt den geraden.
    fn find_path(&self, map: &Map, from: Vec2, to: Vec2) -> Vec<Vec2> {
        if self.flies() {
            vec![map.clamp(to)]
        } else {
            map.find_path(from, to, &self.costs)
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
    let inside = !map.is_open(*pos);
    if let Some(step) = [step, along_x, along_y]
        .into_iter()
        .find(|s| inside || map.is_open(*pos + *s))
    {
        *pos += step;
    }
}

#[cfg(test)]
mod tests {
    use std::sync::Arc;

    use super::*;
    use crate::rules::{Faction, RuleFiles, Rules};
    use crate::scenario::Scenario;
    use crate::world::Event;

    const FILES: RuleFiles = RuleFiles {
        units: include_str!("../../../../game/data/units.ron"),
        weapons: include_str!("../../../../game/data/weapons.ron"),
        damage: include_str!("../../../../game/data/damage.ron"),
        structures: include_str!("../../../../game/data/structures.ron"),
        upgrades: include_str!("../../../../game/data/upgrades.ron"),
        terrain: include_str!("../../../../game/data/terrain.ron"),
        ranks: include_str!("../../../../game/data/ranks.ron"),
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
