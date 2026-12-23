// SPDX-License-Identifier: GPL-3.0-or-later
//! Spielzustand und der feste Ablauf eines Ticks.

use std::hash::{Hash, Hasher};
use std::sync::Arc;

use crate::hash::StateHasher;
use crate::map::Map;
use crate::num::{Angle, Fx, Vec2};
use crate::rng::Rng;
use crate::rules::{DataError, Rules, UnitType, WeaponType};
use crate::scenario::Scenario;

pub const TICKS_PER_SECOND: u32 = 30;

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
const AIM_TOLERANCE: u32 = Angle::from_degrees(2).0;

const SCAN_INTERVAL: u32 = 5;
const REPATH_INTERVAL: u32 = TICKS_PER_SECOND;
const STUCK_ARRIVED: u32 = 10;
const STUCK_REPATH: u32 = 45;

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct UnitId(pub u32);

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct PlayerId(pub u8);

/// Alles, was ein Spieler tun kann. Nur Befehle verändern den Lauf der Simulation.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Command {
    Move {
        units: Vec<UnitId>,
        to: Vec2,
        /// Unterwegs anhalten und kämpfen, sobald ein Gegner in Reichweite ist.
        attack: bool,
    },
    Attack {
        units: Vec<UnitId>,
        target: UnitId,
    },
    Stop {
        units: Vec<UnitId>,
    },
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct PlayerCommand {
    pub player: PlayerId,
    pub command: Command,
}

/// Was im letzten Tick passiert ist, nur für Darstellung und Ton.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Event {
    Fired {
        unit: UnitId,
        weapon: usize,
        direction: Angle,
    },
    Impact {
        pos: Vec2,
        weapon: usize,
        hit: Option<UnitId>,
    },
    Destroyed {
        unit: UnitId,
        pos: Vec2,
    },
}

#[derive(Clone, Debug, Hash)]
pub enum Order {
    Idle,
    Move {
        path: Vec<Vec2>,
        attack: bool,
    },
    Attack {
        target: UnitId,
        path: Vec<Vec2>,
        repath_in: u32,
    },
}

#[derive(Clone, Debug, Hash)]
pub struct Unit {
    pub id: UnitId,
    pub owner: PlayerId,
    /// Index in [`Rules::units`].
    pub kind: usize,
    pub pos: Vec2,
    /// Tatsächliche Bewegung im letzten Tick.
    pub velocity: Vec2,
    pub heading: Angle,
    /// Richtung des Turms auf der Karte, unabhängig von der Wanne.
    pub turret: Angle,
    pub hit_points: i32,
    pub order: Order,
    pub target: Option<UnitId>,
    speed: Fx,
    reload: u32,
    burst_left: u32,
    stuck: u32,
}

#[derive(Clone, Debug, Hash)]
pub struct Projectile {
    pub owner: PlayerId,
    pub shooter: UnitId,
    pub weapon: usize,
    pub pos: Vec2,
    pub velocity: Vec2,
    pub ticks_left: u32,
}

/// Momentaufnahme einer Einheit, damit während eines Schritts alle dasselbe sehen.
struct Contact {
    id: UnitId,
    owner: PlayerId,
    pos: Vec2,
    velocity: Vec2,
}

#[derive(Clone, Debug)]
pub struct World {
    rules: Arc<Rules>,
    map: Arc<Map>,
    tick: u32,
    rng: Rng,
    next_id: u32,
    players: u8,
    /// Aufsteigend nach Kennung sortiert.
    units: Vec<Unit>,
    projectiles: Vec<Projectile>,
    events: Vec<Event>,
}

impl World {
    pub fn new(rules: Arc<Rules>, map: Arc<Map>, scenario: &Scenario) -> Result<Self, DataError> {
        if scenario.players.len() > map.starts().len() {
            return Err(DataError(format!(
                "{}: {} Spieler, aber nur {} Startpunkte",
                scenario.name,
                scenario.players.len(),
                map.starts().len()
            )));
        }
        let mut world = Self {
            rng: Rng::new(scenario.seed),
            tick: 0,
            next_id: 1,
            players: scenario.players.len() as u8,
            units: Vec::new(),
            projectiles: Vec::new(),
            events: Vec::new(),
            rules,
            map,
        };
        let starts = world.map.starts().to_vec();
        for (index, (faction, start)) in scenario.players.iter().zip(starts).enumerate() {
            let total: u32 = scenario.army.iter().map(|s| s.count).sum();
            let slots = world.map.formation(start, total as usize);
            if slots.len() < total as usize {
                return Err(DataError(format!(
                    "{}: zu wenig Platz an Startpunkt {}",
                    scenario.name,
                    index + 1
                )));
            }
            let mut slots = slots.into_iter();
            for squad in &scenario.army {
                let kind = world.rules.find(*faction, squad.role).ok_or_else(|| {
                    DataError(format!(
                        "{} hat keinen {}",
                        faction.name(),
                        squad.role.name()
                    ))
                })?;
                for pos in slots.by_ref().take(squad.count as usize) {
                    world.spawn(PlayerId(index as u8), kind, pos);
                }
            }
        }
        Ok(world)
    }

    fn spawn(&mut self, owner: PlayerId, kind: usize, pos: Vec2) {
        let heading = (self.map.centre() - pos).angle();
        self.units.push(Unit {
            id: UnitId(self.next_id),
            owner,
            kind,
            pos,
            velocity: Vec2::ZERO,
            heading,
            turret: heading,
            hit_points: self.rules.units[kind].hit_points,
            order: Order::Idle,
            target: None,
            speed: Fx::ZERO,
            reload: 0,
            burst_left: 0,
            stuck: 0,
        });
        self.next_id += 1;
    }

    pub fn rules(&self) -> &Rules {
        &self.rules
    }

    pub fn map(&self) -> &Map {
        &self.map
    }

    pub fn tick(&self) -> u32 {
        self.tick
    }

    pub fn units(&self) -> &[Unit] {
        &self.units
    }

    pub fn projectiles(&self) -> &[Projectile] {
        &self.projectiles
    }

    /// Ereignisse des letzten Ticks.
    pub fn events(&self) -> &[Event] {
        &self.events
    }

    pub fn unit(&self, id: UnitId) -> Option<&Unit> {
        self.unit_index(id).map(|i| &self.units[i])
    }

    fn unit_index(&self, id: UnitId) -> Option<usize> {
        self.units.binary_search_by_key(&id, |u| u.id).ok()
    }

    /// Sieger, sobald nur noch ein Spieler Einheiten hat.
    pub fn winner(&self) -> Option<PlayerId> {
        let first = self.units.first()?.owner;
        (self.players > 1 && self.units.iter().all(|u| u.owner == first)).then_some(first)
    }

    /// Prüfsumme über alles, was den weiteren Verlauf beeinflusst.
    pub fn state_hash(&self) -> u64 {
        // Ohne `..`, damit ein neues Feld hier einen Übersetzungsfehler auslöst.
        let Self {
            rules: _,
            map: _,
            events: _,
            tick,
            rng,
            next_id,
            players,
            units,
            projectiles,
        } = self;
        let mut hasher = StateHasher::default();
        (tick, rng, next_id, players).hash(&mut hasher);
        (units, projectiles).hash(&mut hasher);
        hasher.finish()
    }

    /// Rechnet einen Tick. Die Reihenfolge der Befehle muss auf allen Rechnern gleich sein.
    pub fn step(&mut self, commands: &[PlayerCommand]) {
        self.events.clear();
        for command in commands {
            self.apply(command);
        }
        let before = self.contacts();
        self.choose_targets(&before);
        self.drive(&before);
        self.separate();
        self.measure_movement(&before);
        self.fire();
        self.fly();
        self.remove_destroyed();
        self.tick += 1;
    }

    fn contacts(&self) -> Vec<Contact> {
        self.units
            .iter()
            .map(|u| Contact {
                id: u.id,
                owner: u.owner,
                pos: u.pos,
                velocity: u.velocity,
            })
            .collect()
    }

    fn apply(&mut self, PlayerCommand { player, command }: &PlayerCommand) {
        match command {
            Command::Move { units, to, attack } => {
                let mut movers = self.owned(*player, units);
                for slot in self.map.formation(*to, movers.len()) {
                    // Der jeweils Nächste bekommt den Platz, das vermeidet gekreuzte Wege.
                    let Some(nearest) = (0..movers.len()).min_by_key(|m| {
                        let unit = &self.units[movers[*m]];
                        ((unit.pos - slot).length_sq_raw(), unit.id)
                    }) else {
                        break;
                    };
                    let unit = &mut self.units[movers.swap_remove(nearest)];
                    unit.order = Order::Move {
                        path: self.map.find_path(unit.pos, slot),
                        attack: *attack,
                    };
                    unit.stuck = 0;
                }
            }
            Command::Attack { units, target } => {
                if self.unit(*target).is_none_or(|t| t.owner == *player) {
                    return;
                }
                for index in self.owned(*player, units) {
                    self.units[index].attack(*target);
                }
            }
            Command::Stop { units } => {
                for index in self.owned(*player, units) {
                    self.units[index].order = Order::Idle;
                    self.units[index].target = None;
                }
            }
        }
    }

    /// Indizes der genannten Einheiten, soweit sie leben und dem Spieler gehören.
    fn owned(&self, player: PlayerId, ids: &[UnitId]) -> Vec<usize> {
        let mut indices: Vec<usize> = ids
            .iter()
            .filter_map(|id| self.unit_index(*id))
            .filter(|i| self.units[*i].owner == player)
            .collect();
        indices.sort_unstable();
        indices.dedup();
        indices
    }

    fn choose_targets(&mut self, contacts: &[Contact]) {
        for unit in &mut self.units {
            if let Order::Attack { target, .. } = unit.order {
                if find(contacts, target).is_some() {
                    unit.target = Some(target);
                    continue;
                }
                unit.order = Order::Idle;
            }
            let range = self.rules.weapon_of(unit).range;
            let in_range = |c: &Contact| unit.pos.is_within(c.pos, range);
            if unit
                .target
                .is_some_and(|id| find(contacts, id).is_some_and(in_range))
            {
                continue;
            }
            let lost = unit.target.take().is_some();
            // Reihum suchen, damit nicht alle im selben Tick rechnen.
            if lost || (self.tick + unit.id.0).is_multiple_of(SCAN_INTERVAL) {
                unit.target = contacts
                    .iter()
                    .filter(|c| c.owner != unit.owner && in_range(c))
                    .min_by_key(|c| ((c.pos - unit.pos).length_sq_raw(), c.id))
                    .map(|c| c.id);
            }
        }
    }

    fn drive(&mut self, contacts: &[Contact]) {
        for unit in &mut self.units {
            let kind = &self.rules.units[unit.kind];
            match std::mem::replace(&mut unit.order, Order::Idle) {
                Order::Idle => unit.brake(kind),
                Order::Move { path, attack } if attack && unit.target.is_some() => {
                    unit.brake(kind);
                    unit.order = Order::Move { path, attack };
                }
                Order::Move { mut path, attack } => {
                    unit.follow(kind, &self.map, &mut path);
                    if !path.is_empty() {
                        unit.order = Order::Move { path, attack };
                    }
                }
                Order::Attack {
                    target,
                    mut path,
                    mut repath_in,
                } => {
                    let range = self.rules.weapon_of(unit).range * CHASE_RANGE;
                    if let Some(enemy) = find(contacts, target) {
                        if unit.pos.is_within(enemy.pos, range) {
                            path.clear();
                            repath_in = 0;
                        } else if repath_in == 0 {
                            path = self.map.find_path(unit.pos, enemy.pos);
                            repath_in = REPATH_INTERVAL;
                        } else {
                            repath_in -= 1;
                        }
                    }
                    if path.is_empty() {
                        unit.brake(kind);
                    } else {
                        unit.follow(kind, &self.map, &mut path);
                    }
                    unit.order = Order::Attack {
                        target,
                        path,
                        repath_in,
                    };
                }
            }
        }
    }

    /// Schiebt überlappende Fahrzeuge auseinander.
    fn separate(&mut self) {
        for i in 1..self.units.len() {
            let (left, right) = self.units.split_at_mut(i);
            let b = &mut right[0];
            for a in left {
                let gap = self.rules.units[a.kind].radius + self.rules.units[b.kind].radius;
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
                slide(&self.map, &mut a.pos, -push);
                slide(&self.map, &mut b.pos, push);
            }
        }
    }

    fn measure_movement(&mut self, before: &[Contact]) {
        for (unit, old) in self.units.iter_mut().zip(before) {
            unit.velocity = unit.pos - old.pos;
            let driving = unit.speed > self.rules.units[unit.kind].speed / 4;
            if driving && unit.velocity.length() < unit.speed / 4 {
                unit.stuck += 1;
            } else {
                unit.stuck = unit.stuck.saturating_sub(1);
            }
        }
    }

    fn fire(&mut self) {
        let contacts = self.contacts();
        for unit in &mut self.units {
            let weapon = self.rules.weapon_of(unit);
            unit.reload = unit.reload.saturating_sub(1);
            let Some(target) = unit.target.and_then(|id| find(&contacts, id)) else {
                unit.turret
                    .turn_towards(unit.heading, weapon.turret_turn / 2);
                unit.burst_left = 0;
                continue;
            };
            let flight = flight_ticks(target.pos - unit.pos, weapon);
            let aim = target.pos + target.velocity * Fx::from_num(flight);
            let off = unit
                .turret
                .turn_towards((aim - unit.pos).angle(), weapon.turret_turn);
            let distance = (target.pos - unit.pos).length();
            if off > AIM_TOLERANCE || unit.reload > 0 || distance > weapon.range {
                continue;
            }

            let scatter = weapon.scatter * distance / weapon.range * self.rng.fraction();
            let impact = aim + self.rng.angle().unit() * scatter;
            let muzzle = unit.pos + unit.turret.unit() * self.rules.units[unit.kind].radius;
            let ticks_left = flight_ticks(impact - muzzle, weapon);
            let weapon_index = self.rules.units[unit.kind].weapon;
            self.projectiles.push(Projectile {
                owner: unit.owner,
                shooter: unit.id,
                weapon: weapon_index,
                pos: muzzle,
                velocity: (impact - muzzle) / Fx::from_num(ticks_left),
                ticks_left,
            });
            self.events.push(Event::Fired {
                unit: unit.id,
                weapon: weapon_index,
                direction: unit.turret,
            });
            if unit.burst_left == 0 {
                unit.burst_left = weapon.burst;
            }
            unit.burst_left -= 1;
            unit.reload = if unit.burst_left > 0 {
                weapon.burst_interval
            } else {
                weapon.reload
            };
        }
    }

    fn fly(&mut self) {
        let mut projectiles = std::mem::take(&mut self.projectiles);
        projectiles.retain_mut(|shell| {
            shell.pos += shell.velocity;
            shell.ticks_left -= 1;
            if shell.ticks_left == 0 {
                self.explode(shell);
            }
            shell.ticks_left > 0
        });
        self.projectiles = projectiles;
    }

    fn explode(&mut self, shell: &Projectile) {
        let rules = &self.rules;
        let hit = self
            .units
            .iter_mut()
            .filter(|u| u.owner != shell.owner)
            .filter(|u| u.pos.is_within(shell.pos, rules.units[u.kind].radius))
            .min_by_key(|u| ((u.pos - shell.pos).length_sq_raw(), u.id));
        self.events.push(Event::Impact {
            pos: shell.pos,
            weapon: shell.weapon,
            hit: hit.as_ref().map(|u| u.id),
        });
        if let Some(unit) = hit {
            let armor = rules.units[unit.kind].armor;
            unit.hit_points -= rules.damage_against(&rules.weapons[shell.weapon], armor);
            // Wer untätig beschossen wird, wehrt sich auch gegen Schützen außer Reichweite.
            if matches!(unit.order, Order::Idle) && unit.target.is_none() {
                unit.attack(shell.shooter);
            }
        }
    }

    fn remove_destroyed(&mut self) {
        let events = &mut self.events;
        self.units.retain(|u| {
            if u.hit_points <= 0 {
                events.push(Event::Destroyed {
                    unit: u.id,
                    pos: u.pos,
                });
            }
            u.hit_points > 0
        });
    }
}

impl Rules {
    fn weapon_of(&self, unit: &Unit) -> &WeaponType {
        &self.weapons[self.units[unit.kind].weapon]
    }
}

impl Unit {
    fn attack(&mut self, target: UnitId) {
        self.order = Order::Attack {
            target,
            path: Vec::new(),
            repath_in: 0,
        };
        self.stuck = 0;
    }

    fn brake(&mut self, kind: &UnitType) {
        self.speed = (self.speed - kind.acceleration * 3).max(Fx::ZERO);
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
            *path = map.find_path(self.pos, path[0]);
            self.stuck = 0;
        }
        let Some(next) = path.last().copied() else {
            self.brake(kind);
            return;
        };

        let delta = next - self.pos;
        let distance = delta.length();
        let last_leg = path.len() == 1;
        let crowded = self.stuck >= STUCK_ARRIVED && distance < CROWDED_RADIUS;
        if last_leg && (distance <= self.speed.max(ARRIVAL_RADIUS) || crowded) {
            path.clear();
            self.speed = Fx::ZERO;
            return;
        }

        let off = self.heading.turn_towards(delta.angle(), kind.turn);
        let mut wanted = match off {
            0..FULL_SPEED_ANGLE => kind.speed,
            FULL_SPEED_ANGLE..HALF_SPEED_ANGLE => kind.speed / 2,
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
        slide(map, &mut self.pos, self.heading.unit() * self.speed);
    }
}

fn find(contacts: &[Contact], id: UnitId) -> Option<&Contact> {
    contacts
        .binary_search_by_key(&id, |c| c.id)
        .ok()
        .map(|i| &contacts[i])
}

fn flight_ticks(way: Vec2, weapon: &WeaponType) -> u32 {
    (way.length() / weapon.projectile_speed)
        .ceil()
        .to_num::<u32>()
        .max(1)
}

/// Bewegt einen Punkt und gleitet dabei an Hindernissen entlang.
fn slide(map: &Map, pos: &mut Vec2, step: Vec2) {
    let along_x = Vec2::new(step.x, Fx::ZERO);
    let along_y = Vec2::new(Fx::ZERO, step.y);
    if let Some(step) = [step, along_x, along_y]
        .into_iter()
        .find(|s| map.is_open(*pos + *s))
    {
        *pos += step;
    }
}
