// SPDX-License-Identifier: GPL-3.0-or-later
//! Zielen, Schießen, Schaden.

use serde::{Deserialize, Serialize};

use super::ledger::Thing;
use super::pilots::WORTHWHILE;
use super::progress::Loss;
use super::{
    Contact, EntityId, Event, Order, Place, Player, PlayerId, Route, Sight, Structure,
    TICKS_PER_SECOND, Unit, World, Wound, find, progress, wings,
};
use crate::ground::Threat;
use crate::map::Map;
use crate::num::{Angle, Fx, Vec2, percent};
use crate::rng::Rng;
use crate::rules::{Armor, Faction, Flight, Form, Rules, WeaponType};
use crate::upgrades::Bonus;

const AIM_TOLERANCE: u32 = Angle::from_degrees(2).0;
const SCAN_INTERVAL: u32 = 5;
/// Untätige Einheiten in diesem Umkreis kommen Beschossenen zu Hilfe.
const HELP_RADIUS: Fx = Fx::const_from_int(60);
/// So lange verrät ein Schuss den Schützen, auch wenn er getarnt steht.
const EXPOSURE: u32 = 3 * TICKS_PER_SECOND;
/// Am Rand des Wirkungskreises bleibt dieser Teil des Schadens, in Prozent.
const EDGE_DAMAGE: i64 = 30;

/// So tief schlägt ein Geschoss in eine Mauer ein.
const WALL_DEPTH: Fx = Fx::lit("0.1");

/// Waffe im Turm eines Fahrzeugs, in der Hand eines Trupps oder auf einem Gebäude.
#[derive(Clone, Debug, Hash, Serialize, Deserialize)]
pub struct Gun {
    /// Richtung auf der Karte, unabhängig davon, wohin die Einheit fährt.
    pub direction: Angle,
    pub target: Option<EntityId>,
    /// Punkt am Boden, der statt eines Ziels beschossen wird
    spot: Option<Vec2>,
    reload: u32,
    burst_left: u32,
}

#[derive(Clone, Debug, Hash, Serialize, Deserialize)]
pub struct Projectile {
    pub owner: PlayerId,
    pub shooter: EntityId,
    pub by: Thing,
    pub weapon: usize,
    pub pos: Vec2,
    pub velocity: Vec2,
    pub ticks_left: u32,
    /// Ganze Flugzeit in Ticks.
    pub flight: u32,
    /// Vom Boden oder aus der Luft abgefeuert, und wo es einschlägt.
    pub from_air: bool,
    pub airborne: bool,
    /// Wirkung in Prozent der normalen.
    pub(super) power: i32,
    /// Ziel, dem eine Lenkwaffe folgt.
    pub(super) target: Option<EntityId>,
    /// Drohne, die ein Trupp selbst ins Ziel steuert.
    pub is_piloted: bool,
    /// Ferngelenkt, aber die Verbindung ist abgerissen.
    pub(super) is_jammed: bool,
    /// Ihr Ziel hat sich schon einmal eingenebelt.
    pub(super) has_met_smoke: bool,
    /// Ihr Ziel hat schon einmal Täuschkörper ausgestoßen.
    pub(super) has_met_flares: bool,
}

impl Projectile {
    pub fn target(&self) -> Option<EntityId> {
        self.target
    }

    fn threat(&self, weapon: &WeaponType) -> Threat {
        if matches!(weapon.flight, Flight::Ballistic | Flight::Falling) {
            Threat::Blast
        } else if self.from_air {
            Threat::Air
        } else {
            Threat::Direct
        }
    }
}

/// Wer gerade zielt oder schießt.
struct Shooter<'a> {
    id: EntityId,
    what: Thing,
    owner: PlayerId,
    pos: Vec2,
    /// Abstand der Mündung von der Mitte.
    reach: Fx,
    airborne: bool,
    weapon_index: usize,
    weapon: &'a WeaponType,
    bonus: Bonus,
    /// Weiter reicht der Blick durch den Nebel nicht. Haubitzen zielen ohnehin nach Karte.
    haze: Option<Fx>,
    /// Trupp, der seine Drohnen einzeln steuert.
    is_pilot: bool,
    map: &'a Map,
}

impl Shooter<'_> {
    fn range(&self) -> Fx {
        self.weapon.reach(self.bonus)
    }

    fn has_in_range(&self, place: Place) -> bool {
        let too_close = self.weapon.min_range;
        let haze = self
            .haze
            .filter(|_| self.weapon.flight != Flight::Ballistic);
        haze.is_none_or(|haze| place.is_within(self.pos, haze))
            && place.is_within(self.pos, self.range())
            && (too_close == 0 || !place.is_within(self.pos, too_close))
    }

    /// Steht nichts zwischen der Waffe und ihrem Ziel? Was hoch oder im Bogen fliegt, kommt überall
    /// hin.
    fn has_line_to(&self, place: Place, airborne: bool) -> bool {
        self.airborne || airborne || self.weapon.has_line(self.map, self.pos, place)
    }

    fn can_hit(&self, contact: &Contact) -> bool {
        contact.is_foe_of(self.owner)
            && self.weapon.can_hit(contact.airborne)
            && self.has_in_range(contact.place)
            && self.has_line_to(contact.place, contact.airborne)
    }
}

impl World {
    pub(super) fn attack_group(&mut self, player: PlayerId, ids: &[EntityId], target: EntityId) {
        // Angreifen lässt sich nur, was der Spieler sieht oder als Gebäude in Erinnerung hat.
        let sight = self.sight_of(player);
        let unit = self
            .unit(target)
            .filter(|u| self.teams.are_foes(u.owner, player));
        let is_target = |s: &Structure| s.form.is_target();
        let aboard = unit.is_some_and(|u| !u.is_outside());
        if aboard || !self.structure(target).is_none_or(is_target) {
            return;
        }
        let is_known = sight.knows_structure(target)
            || self.is_foe_in(player, target)
            || sight.held_landmark(target).is_some();
        if !unit.is_some_and(|u| sight.spots_unit(u)) && !is_known {
            return;
        }
        let airborne = unit.is_some_and(|u| self.is_aloft(u));
        for index in self.owned(player, ids) {
            let weapon = self.rules.weapon_of(&self.units[index]);
            if weapon.is_some_and(|w| w.can_hit(airborne)) {
                self.units[index].attack(target);
            }
        }
    }

    /// Steht das Ziel in Reichweite und nichts dazwischen?
    pub(super) fn has_shot(&self, unit: &Unit, target: EntityId) -> bool {
        let Some(shooter) = self.rules.shooter(unit, &self.players, &self.map) else {
            return false;
        };
        let target = match (self.unit(target), self.structure(target)) {
            (Some(unit), _) => (Place::Point(unit.pos), self.is_aloft(unit)),
            (_, Some(structure)) => (Place::Area(structure.area), false),
            _ => match self.landmark(target) {
                Some(landmark) => (Place::Area(landmark.area), false),
                None => return false,
            },
        };
        let (place, airborne) = target;
        shooter.weapon.can_hit(airborne)
            && shooter.has_in_range(place)
            && shooter.has_line_to(place, airborne)
    }

    /// Beschießt einen Punkt, auch wenn dort niemand zu sehen ist.
    pub(super) fn bombard(&mut self, player: PlayerId, ids: &[EntityId], at: Vec2) {
        for index in self.owned(player, ids) {
            let unit = &mut self.units[index];
            let weapon = self.rules.units[unit.kind].weapon;
            if weapon.is_some_and(|w| self.rules.weapons[w].can_hit(false)) {
                unit.order = Order::Bombard {
                    at,
                    route: Route::default(),
                };
                unit.stuck = 0;
            }
        }
    }

    pub(super) fn choose_targets(&mut self, contacts: &[Contact]) {
        let Self {
            rules,
            tick,
            players,
            units,
            structures,
            sights,
            teams,
            map,
            ..
        } = self;
        // Reihum suchen, damit nicht alle im selben Tick rechnen.
        let is_turn = |id: EntityId| (*tick + id.0).is_multiple_of(SCAN_INTERVAL);
        for unit in units.iter_mut() {
            unit.gun.spot = match unit.order {
                Order::Bombard { at, .. } => Some(at),
                _ => None,
            };
        }
        // Flugzeuge suchen sich ihre Ziele im Flug, siehe `fly_wings`.
        for unit in units.iter_mut().filter(|u| u.wing.is_none()) {
            let Some(shooter) = rules.shooter(unit, players, map) else {
                continue;
            };
            if unit.aboard.is_some_and(|b| !b.fights) || !unit.is_real() {
                unit.gun.target = None;
                continue;
            }
            let sight = &sights[teams.of(unit.owner)];
            if let Order::Attack { target, route } = &mut unit.order {
                if sight.place_of(contacts, *target).is_some() {
                    unit.gun.target = Some(*target);
                    continue;
                }
                unit.order = if find(contacts, *target).is_some() {
                    // Aus den Augen verloren: dorthin, wo es zuletzt war, und bekämpfen, was da ist
                    let path = std::mem::take(&mut route.path);
                    Order::Move { path, attack: true }
                } else {
                    Order::Idle
                };
            }
            if unit.habits.holds_fire || unit.gun.spot.is_some() {
                unit.gun.target = None;
                continue;
            }
            let scan = is_turn(unit.id);
            let idle = matches!(unit.order, Order::Idle);
            unit.gun
                .choose_target(rules, &shooter, contacts, sight, scan, idle);
        }
        for structure in structures {
            let faction = players[usize::from(structure.owner.0)].faction;
            if let Some(shooter) = rules.shooter_on(structure, faction, map) {
                let sight = &sights[teams.of(structure.owner)];
                let scan = is_turn(structure.id);
                let gun = &mut structure.gun;
                gun.choose_target(rules, &shooter, contacts, sight, scan, true);
            }
        }
    }

    pub(super) fn fire(&mut self) {
        let contacts = self.contacts();
        let powered = self.powered();
        let Self {
            rules,
            rng,
            players,
            units,
            structures,
            projectiles,
            events,
            map,
            ..
        } = self;
        // Liefert, ob geschossen wurde.
        let mut shoot = |gun: &mut Gun, shooter: &Shooter, rest: Option<Angle>| {
            let projectile = gun.operate(shooter, &contacts, rest, rng);
            let has_fired = projectile.is_some();
            if let Some(projectile) = projectile {
                events.push(Event::Fired {
                    shooter: shooter.id,
                    weapon: shooter.weapon_index,
                    direction: gun.direction,
                });
                projectiles.push(projectile);
            }
            has_fired
        };
        for unit in units {
            if unit.wing.is_some() {
                // Die Waffen eines Flugzeugs zeigen in Flugrichtung, nur ihr Suchkopf schwenkt.
                unit.gun.direction = unit.heading;
            }
            let shooter = rules.shooter(unit, players, map);
            match shooter.filter(|_| unit.is_armed_now()) {
                Some(shooter) => {
                    if shoot(&mut unit.gun, &shooter, Some(unit.heading)) {
                        unit.exposed = EXPOSURE;
                        if let Some(drones) = &mut unit.drones {
                            drones.launch();
                        }
                        if let Some(wing) = &mut unit.wing {
                            wing.ammo -= 1;
                        }
                    }
                }
                None if unit.drones.is_some() => {}
                None => unit.gun.direction = unit.heading,
            }
        }
        for structure in structures {
            let owner = usize::from(structure.owner.0);
            let needs_power = rules.structures[structure.kind].power < 0;
            if needs_power && !powered[owner] {
                continue;
            }
            if let Some(shooter) = rules.shooter_on(structure, players[owner].faction, map) {
                shoot(&mut structure.gun, &shooter, None);
            }
        }
    }

    /// Hat der Spieler genug Strom für seine Stellungen, oder wenigstens Notstrom?
    pub fn is_powered(&self, player: PlayerId) -> bool {
        let mut own = self.structures.iter().filter(|s| s.owner == player);
        !self.power(player).is_short() || own.any(|s| s.perks(&self.rules).backup)
    }

    pub(super) fn powered(&self) -> Vec<bool> {
        let players = 0..self.players.len();
        players
            .map(|p| self.is_powered(PlayerId(p as u8)))
            .collect()
    }

    pub(super) fn fly(&mut self) {
        let mut projectiles = std::mem::take(&mut self.projectiles);
        projectiles.retain_mut(|shell| {
            // Verschwindet das Ziel, fliegt die Lenkwaffe dorthin weiter, wo es war.
            if let Some(target) = shell.target.and_then(|id| self.unit(id)) {
                shell.velocity = (target.pos - shell.pos) / Fx::from_num(shell.ticks_left);
            }
            if let Some(wall) = self.wall_ahead(shell) {
                shell.pos = wall;
                shell.target = None;
                shell.ticks_left = 0;
            } else {
                shell.pos += shell.velocity;
                shell.ticks_left -= 1;
            }
            if shell.ticks_left == 0 {
                self.explode(shell);
            }
            shell.ticks_left > 0
        });
        self.projectiles = projectiles;
    }

    /// Mauer oder Fels, wogegen das Geschoss in diesem Tick prallt
    fn wall_ahead(&self, shell: &Projectile) -> Option<Vec2> {
        let is_flat = self.rules.weapons[shell.weapon].flies_flat();
        if shell.from_air || shell.airborne || !is_flat {
            return None;
        }
        // Erst am Ende des Wegs zeigt sich, in welchem Haus das Ziel selbst ist.
        let end = shell.pos + shell.velocity * Fx::from_num(shell.ticks_left);
        let wall = self.map.obstacle(shell.pos, end)?;
        let step = shell.velocity.length();
        // Ein kleines Stück hinein, damit der Einschlag sicher am Hindernis zählt
        let depth = shell.velocity / step.max(Fx::DELTA) * WALL_DEPTH;
        wall.is_within(shell.pos, step).then(|| wall + depth)
    }

    /// Schießt das Ziel die Lenkwaffe im letzten Augenblick ab?
    fn is_defeated(&mut self, shell: &Projectile) -> bool {
        let target = shell.target.and_then(|id| self.unit(id));
        let chance = target.map_or(0, |unit| {
            progress::bonus_of(&self.rules, &self.players, &self.map, unit).intercept
        });
        chance > 0 && (self.rng.below(100) as i32) < chance
    }

    fn explode(&mut self, shell: &Projectile) {
        if self.is_defeated(shell) {
            self.events.push(Event::Intercepted {
                owner: shell.owner,
                pos: shell.pos,
                weapon: shell.weapon,
                airborne: shell.airborne,
            });
            return;
        }
        let luck = self.rng.below(100) as i32;
        let hits = self.hits_of(shell, luck);
        let wound = Wound {
            owner: shell.owner,
            shooter: shell.shooter,
            by: shell.by,
            tick: self.tick,
        };
        for (id, damage) in &hits {
            if let Some(index) = self.unit_index(*id) {
                self.units[index].injure(*damage, wound);
            } else if let Some(index) = self.structure_index(*id) {
                self.structures[index].injure(*damage, wound);
            }
        }
        let mut shaken = self.batter_houses(shell, hits.is_empty(), luck);
        shaken.extend(self.batter_landmarks(shell, hits.is_empty(), luck));
        self.events.push(Event::Impact {
            pos: shell.pos,
            way: shell.velocity,
            weapon: shell.weapon,
            hit: hits.first().map(|(id, _)| *id),
            airborne: shell.airborne,
        });
        let owner_of = |id: EntityId| {
            let unit = self.unit(id).map(|u| u.owner);
            unit.or(self.structure(id).map(|s| s.owner))
        };
        let mut victims: Vec<PlayerId> = hits.iter().filter_map(|(id, _)| owner_of(*id)).collect();
        victims.extend(shaken);
        victims.sort_unstable();
        victims.dedup();
        for victim in victims {
            self.call_for_help(victim, shell);
        }
    }

    /// Wen ein Geschoss am Ende seines Flugs trifft, mit dem Schaden. Vorne steht, was ihm am
    /// nächsten ist. Ohne Flächenwirkung ist es höchstens ein Ziel.
    fn hits_of(&self, shell: &Projectile, luck: i32) -> Vec<(EntityId, i32)> {
        let rules = &self.rules;
        let weapon = &rules.weapons[shell.weapon];
        let threat = shell.threat(weapon);
        // `protection` und `shelter` sind Prozent, die zusammen mehr als jedes für sich helfen.
        let is_drone = weapon.is_drone;
        let damage = |armor, protection: i32, shelter: i32, gap: Fx| {
            let power = shell.power * (100 - protection) * (100 - shelter) / 10_000;
            weapon.weaken(rules.damage_against(weapon, armor, power, luck), gap)
        };
        // (Abstand vom Rand des Ziels, Abstand von seiner Mitte, Kennung, Schaden)
        let mut hits = Vec::new();
        let units = self.units.iter().filter(|u| u.is_outside());
        for unit in units.filter(|u| self.teams.are_foes(u.owner, shell.owner)) {
            let kind = &rules.units[unit.kind];
            let limit = kind.radius + weapon.splash;
            if wings::is_aloft(kind, unit) == shell.airborne && unit.pos.is_within(shell.pos, limit)
            {
                let distance = (unit.pos - shell.pos).length();
                let gap = (distance - kind.radius).max(Fx::ZERO);
                if !unit.is_real() {
                    // Aus einer Attrappe ist nach jedem Treffer die Luft heraus.
                    hits.push((gap, distance, unit.id, unit.hit_points));
                    continue;
                }
                let bonus = progress::bonus_of(rules, &self.players, &self.map, unit);
                let cage = if is_drone { bonus.cage } else { 0 };
                let apron = self.apron_of(unit);
                let cover = apron.map_or(0, |s| s.perks(rules).cover);
                let open = (100 - bonus.armor) * (100 - cage) / 100;
                let protection = 100 - open * (100 - cover) / 100;
                let shelter = kind.footing(&self.map, unit.pos).shelter.against(threat);
                let armor = wings::armor_of(kind, unit);
                let damage = damage(armor, protection, shelter, gap);
                hits.push((gap, distance, unit.id, damage));
            }
        }
        // Einzelne Treffer gehen durch Fahrzeuge vor einem Gebäude nicht hindurch.
        if !shell.airborne && (hits.is_empty() || weapon.splash > 0) {
            let is_exposed = |s: &&Structure| match s.form {
                Form::Trench => false,
                Form::Minefield => weapon.splash > 0,
                _ => true,
            };
            let targets = self.structures.iter().filter(is_exposed);
            for structure in targets.filter(|s| self.teams.are_foes(s.owner, shell.owner)) {
                if structure.area.is_within(shell.pos, weapon.splash) {
                    let gap = (structure.area.nearest_point(shell.pos) - shell.pos).length();
                    let hardening = structure.perks(rules).hardening;
                    let damage = damage(Armor::Building, hardening, 0, gap);
                    hits.push((gap, Fx::MAX, structure.id, damage));
                }
            }
        }
        hits.sort_unstable();
        if weapon.splash == 0 {
            hits.truncate(1);
        }
        let hits = hits.into_iter();
        hits.map(|(_, _, id, damage)| (id, damage)).collect()
    }

    /// Wer untätig in der Nähe steht, greift den Schützen an, auch außer Reichweite. Ist der nicht
    /// zu sehen, geht es dorthin, wo sein Geschoss eingeschlagen ist.
    fn call_for_help(&mut self, owner: PlayerId, shell: &Projectile) {
        let sight = self.sight_of(owner);
        // Wer aus einem Bunker schießt, den bekämpft man samt Bunker.
        let berth = self.unit(shell.shooter).and_then(|u| u.aboard);
        let culprit = berth.map_or(shell.shooter, |b| b.carrier);
        let unit = self.unit(culprit);
        let is_visible = match unit {
            Some(unit) => sight.spots_unit(unit),
            None if self.structure(culprit).is_some() => sight.knows_structure(culprit),
            None if self.house(culprit).is_some() => self.is_foe_in(owner, culprit),
            None => return,
        };
        // Einem Flugzeug läuft niemand hinterher.
        if unit.is_some_and(|u| u.wing.is_some() && self.is_aloft(u)) {
            return;
        }
        let airborne = unit.is_some_and(|u| self.is_aloft(u));
        for unit in &mut self.units {
            let kind = &self.rules.units[unit.kind];
            let weapon = kind.weapon.map(|w| &self.rules.weapons[w]);
            if unit.owner == owner
                && unit.is_ready_to_help()
                && weapon.is_some_and(|w| w.can_hit(airborne))
                && unit.pos.is_within(shell.pos, HELP_RADIUS)
            {
                unit.plan_return();
                if is_visible {
                    unit.attack(culprit);
                } else {
                    unit.drive_to(kind, &self.map, shell.pos, true);
                }
            }
        }
    }

    pub(super) fn remove_destroyed(&mut self) {
        let events = &mut self.events;
        let mut losses = Vec::new();
        self.units.retain(|u| {
            if u.hit_points <= 0 {
                // Für eine Attrappe gibt es weder Punkte noch einen Eintrag in der Bilanz.
                if u.is_real() {
                    losses.push(Loss {
                        owner: u.owner,
                        wound: u.wound,
                        what: Thing::Unit(u.kind),
                    });
                }
                events.push(Event::Destroyed {
                    id: u.id,
                    owner: u.owner,
                    pos: u.pos,
                    what: Thing::Unit(u.kind),
                    is_decoy: !u.is_real(),
                });
            }
            u.hit_points > 0
        });
        let map = &mut self.map;
        let mut mines_gone = false;
        self.structures.retain(|s| {
            if s.hit_points <= 0 {
                if s.form == Form::Barrier {
                    map.set_barred(s.area, false);
                }
                mines_gone |= s.form == Form::Minefield;
                // Ein Loch in der Pipeline zählt nicht als verlorenes Gebäude.
                if s.form.is_building() {
                    map.vacate(s.area);
                    losses.push(Loss {
                        owner: s.owner,
                        wound: s.wound,
                        what: Thing::Structure(s.kind),
                    });
                }
                events.push(Event::Destroyed {
                    id: s.id,
                    owner: s.owner,
                    pos: s.area.centre(),
                    what: Thing::Structure(s.kind),
                    is_decoy: false,
                });
            }
            s.hit_points > 0
        });
        if mines_gone {
            self.mark_mines();
        }
        if losses.iter().any(|l| matches!(l.what, Thing::Structure(_))) {
            self.remove_loose_pipes();
        }
        self.award(&losses);
    }
}

impl Rules {
    pub(super) fn weapon_of(&self, unit: &Unit) -> Option<&WeaponType> {
        self.units[unit.kind].weapon.map(|w| &self.weapons[w])
    }

    /// Reichweite der Waffe, 0 ohne Waffe.
    pub(super) fn range_of(&self, unit: &Unit, bonus: Bonus) -> Fx {
        self.weapon_of(unit).map_or(Fx::ZERO, |w| w.reach(bonus))
    }

    fn shooter<'a>(&'a self, unit: &Unit, players: &[Player], map: &'a Map) -> Option<Shooter<'a>> {
        let kind = &self.units[unit.kind];
        kind.weapon.map(|weapon_index| Shooter {
            id: unit.id,
            what: Thing::Unit(unit.kind),
            owner: unit.owner,
            pos: unit.pos,
            reach: kind.radius,
            airborne: kind.flies(),
            weapon_index,
            weapon: &self.weapons[weapon_index],
            bonus: progress::bonus_of(self, players, map, unit),
            haze: unit.haze().filter(|_| !kind.flies()),
            is_pilot: unit.drones.is_some(),
            map,
        })
    }

    /// Bewaffnetes Gebäude, sobald es fertig ist.
    fn shooter_on<'a>(
        &'a self,
        structure: &Structure,
        faction: Faction,
        map: &'a Map,
    ) -> Option<Shooter<'a>> {
        let kind = &self.structures[structure.kind];
        let weapon_index = self.weapon_on(kind, faction)?;
        structure.is_complete(self).then(|| Shooter {
            id: structure.id,
            what: Thing::Structure(structure.kind),
            owner: structure.owner,
            pos: structure.area.centre(),
            reach: Fx::ONE,
            airborne: false,
            weapon_index,
            weapon: &self.weapons[weapon_index],
            bonus: Bonus::default(),
            haze: None,
            is_pilot: false,
            map,
        })
    }
}

impl WeaponType {
    /// Was von einem Schaden so weit neben dem Einschlag übrig bleibt
    pub(super) fn weaken(&self, damage: i32, gap: Fx) -> i32 {
        if gap <= 0 || self.splash == 0 {
            return damage;
        }
        let lost = (gap / self.splash * (100 - EDGE_DAMAGE)).to_num::<i32>();
        damage * (100 - lost) / 100
    }

    /// Steht von hier aus nichts im Weg, wogegen ihr Geschoss prallen würde?
    pub(super) fn has_line(&self, map: &Map, from: Vec2, place: Place) -> bool {
        !self.flies_flat() || map.obstacle(from, place.aim_point(from)).is_none()
    }

    fn reach(&self, bonus: Bonus) -> Fx {
        percent(self.range, 100 + bonus.range)
    }
}

impl Unit {
    pub(super) fn attack(&mut self, target: EntityId) {
        self.order = Order::Attack {
            target,
            route: Route::default(),
        };
        self.stuck = 0;
    }
}

impl Gun {
    pub(super) fn pointing(direction: Angle) -> Self {
        Self {
            direction,
            target: None,
            spot: None,
            reload: 0,
            burst_left: 0,
        }
    }

    pub(super) fn is_aiming(&self) -> bool {
        self.spot.is_some() || self.target.is_some()
    }

    pub(super) fn is_loaded(&self) -> bool {
        self.reload == 0
    }

    /// Ein Schuss außer der Reihe in diese Richtung. Danach vergeht `pause`, bis der nächste
    /// möglich ist.
    pub(super) fn discharge(&mut self, direction: Angle, pause: u32) {
        self.direction = direction;
        self.reload = pause;
        self.burst_left = 0;
    }

    /// Behält ein Ziel in Reichweite, sonst sucht die Waffe das lohnendste. `scan` ist in den
    /// Ticks wahr, in denen gesucht wird. Nur wer nichts anderes vorhat (`idle`), nimmt sich auch
    /// Pipelines vor.
    fn choose_target(
        &mut self,
        rules: &Rules,
        shooter: &Shooter,
        contacts: &[Contact],
        sight: &Sight,
        scan: bool,
        idle: bool,
    ) {
        let is_possible = |c: &Contact| {
            (idle || !c.is_minor)
                && !c.is_civil
                && (!shooter.is_pilot || rules.effect(shooter.weapon, c.armor) >= WORTHWHILE)
                && shooter.can_hit(c)
                && match c.place {
                    Place::Point(pos) => sight.spots(c.id, pos, c.hidden),
                    Place::Area(_) => sight.place_of(contacts, c.id).is_some(),
                }
        };
        let current = self.target.and_then(|id| find(contacts, id));
        let current = current.filter(|c| is_possible(c));
        // Fahrzeuge schießen zurück, Gebäude laufen nicht weg.
        if current.is_some_and(|c| matches!(c.place, Place::Point(_))) {
            return;
        }
        let lost = self.target.is_some() && current.is_none();
        if lost || scan {
            self.target = contacts
                .iter()
                .filter(|c| is_possible(c))
                .min_by_key(|c| {
                    let distance = (c.place.aim_point(shooter.pos) - shooter.pos).length();
                    let effect = i64::from(rules.effect(shooter.weapon, c.armor).max(1));
                    let is_building = matches!(c.place, Place::Area(_)) && !c.shoots;
                    // Was die Waffe doppelt so stark trifft, darf doppelt so weit weg sein.
                    (is_building, c.is_minor, distance * 100 / effect, c.id)
                })
                .map(|c| c.id);
        }
    }

    /// Richtet die Waffe einen Tick lang aus und schießt, wenn alles bereit ist. Ohne Ziel dreht
    /// sie sich nach `rest`.
    fn operate(
        &mut self,
        shooter: &Shooter,
        contacts: &[Contact],
        rest: Option<Angle>,
        rng: &mut Rng,
    ) -> Option<Projectile> {
        let weapon = shooter.weapon;
        self.reload = self.reload.saturating_sub(1);
        let target = self.target.and_then(|id| find(contacts, id));
        // Ein Punkt am Boden bewegt sich nicht und lenkt auch keine Lenkwaffe.
        let mark = match (self.spot, target) {
            (Some(at), _) => Some((Place::Point(at), Vec2::ZERO, false, None)),
            (None, Some(t)) => Some((t.place, t.velocity, t.airborne, Some(t.id))),
            _ => None,
        };
        let Some((place, velocity, airborne, target)) = mark else {
            if let Some(rest) = rest {
                self.direction.turn_towards(rest, weapon.turret_turn / 2);
            }
            self.burst_left = 0;
            return None;
        };
        let guided = weapon.flight == Flight::Guided;
        let mut aim = place.aim_point(shooter.pos);
        if !guided {
            let flight = flight_ticks(aim - shooter.pos, weapon);
            aim += velocity * Fx::from_num(flight);
        }
        let way = aim - shooter.pos;
        let off = self.direction.turn_towards(way.angle(), weapon.turret_turn);
        if off > AIM_TOLERANCE
            || self.reload > 0
            || !shooter.has_in_range(place)
            || !shooter.has_line_to(place, airborne)
        {
            return None;
        }

        let bonus = shooter.bonus;
        let spread = percent(weapon.scatter, 100 - bonus.accuracy);
        let scatter = spread * way.length() / shooter.range() * rng.fraction();
        let impact = aim + rng.angle().unit() * scatter;
        let muzzle = shooter.pos + self.direction.unit() * shooter.reach;
        let flight = flight_ticks(impact - muzzle, weapon);
        if self.burst_left == 0 {
            self.burst_left = weapon.burst;
        }
        self.burst_left -= 1;
        self.reload = if self.burst_left > 0 {
            weapon.burst_interval
        } else {
            weapon.reload * 100 / (100 + bonus.reload.unsigned_abs())
        };
        Some(Projectile {
            owner: shooter.owner,
            shooter: shooter.id,
            by: shooter.what,
            weapon: shooter.weapon_index,
            pos: muzzle,
            velocity: (impact - muzzle) / Fx::from_num(flight),
            ticks_left: flight,
            flight,
            from_air: shooter.airborne,
            airborne,
            power: 100 + bonus.damage,
            target: target.filter(|_| guided),
            is_piloted: shooter.is_pilot,
            is_jammed: false,
            has_met_smoke: false,
            has_met_flares: false,
        })
    }
}

pub(super) fn flight_ticks(way: Vec2, weapon: &WeaponType) -> u32 {
    (way.length() / weapon.projectile_speed)
        .ceil()
        .to_num::<u32>()
        .max(1)
}
