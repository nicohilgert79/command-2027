// SPDX-License-Identifier: GPL-3.0-or-later
//! Fortschritt während einer Partie: Punkte für Erfolge, Entwicklungswege und Schläge aus der
//! Ferne.

use std::collections::BTreeMap;

use serde::{Deserialize, Serialize};

use super::ledger::{self, Ledger, Thing};
use super::{EntityId, Event, Player, PlayerId, Projectile, Structure, TICKS_PER_SECOND, Unit};
use super::{Terms, World, combat, wings};
use crate::map::Map;
use crate::num::{Fx, Vec2};
use crate::rules::{Flight, Rules, WeaponType};
use crate::upgrades::Bonus;

/// So viel Nachschub muss ein zerstörter Gegner gekostet haben, damit es einen Punkt gibt.
const WORTH_OF_POINT: u32 = 100;
/// Wer so lange nicht getroffen wurde, gilt nicht mehr als beschossen: Er kommt zur Instandsetzung
/// und lässt sich verkaufen.
const CALM: u32 = 10 * TICKS_PER_SECOND;
/// Schläge kommen von so weit hinter dem eigenen Startplatz.
const LAUNCH_DISTANCE: Fx = Fx::const_from_int(70);
/// Ein Sprengkopf mit Suchkopf nimmt das nächste Ziel in diesem Umkreis um den gewählten Punkt.
const SEEKER_RADIUS: Fx = Fx::const_from_int(16);
/// So lange braucht eine Flugabwehr nach einem Versuch, einen Schlag abzufangen.
const INTERCEPT_PAUSE: u32 = 2 * TICKS_PER_SECOND;

/// Warum ein Spieler eine Stufe nicht erwerben kann.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Barrier {
    Owned,
    /// Bringt nur einen Schlag, und die gibt es in dieser Partie nicht.
    Banned,
    /// Gehört zu einer anderen Nation.
    Foreign,
    /// Der Spieler hat sich auf diesen Weg festgelegt (Index in [`Rules::paths`]).
    Closed(usize),
    /// Diese Stufe (Index in [`Rules::upgrades`]) kommt vorher.
    Requires(usize),
    /// Dafür braucht es dieses Gebäude (Index in [`Rules::structures`]), fertig gebaut.
    Structure(usize),
    Points,
}

/// Warum ein Schlag gerade nicht möglich ist.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Hold {
    /// Der Spieler verfügt nicht darüber.
    Unavailable,
    /// Noch nicht wieder bereit.
    Reloading,
    /// Das Ziel ist nicht erkundet.
    Unexplored,
    /// Es herrscht noch Frieden.
    Truce,
}

/// Schlag, den ein Spieler anfordern kann, zum Beispiel ein Marschflugkörper.
#[derive(Clone, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Strike {
    /// Index in [`Rules::weapons`].
    pub weapon: usize,
    /// Ticks, bis der Schlag wieder bereit ist.
    pub reload: u32,
    /// Geschosse, die vom laufenden Schlag noch fehlen, und wohin sie gehen.
    left: u32,
    target: Vec2,
    pause: u32,
}

/// Wer eine Einheit oder ein Gebäude zuletzt getroffen hat.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Wound {
    pub owner: PlayerId,
    pub shooter: EntityId,
    /// Womit. Der Schütze kann schon tot sein, wenn sein Geschoss einschlägt.
    pub by: Thing,
    pub tick: u32,
}

impl Wound {
    /// So viele Ticks lang gilt der Getroffene noch als beschossen.
    pub fn alarm(self, tick: u32) -> u32 {
        (self.tick + CALM).saturating_sub(tick)
    }
}

/// Bilanz eines Spielers für die Auswertung am Ende.
#[derive(Clone, Debug, Default, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Record {
    /// Ausgelieferte Einheiten
    pub produced: u32,
    pub units_lost: u32,
    pub units_destroyed: u32,
    /// Was die zerstörten Einheiten und Gebäude gekostet haben
    pub worth: u32,
    pub structures_lost: u32,
    pub structures_destroyed: u32,
    /// Abgelieferter Nachschub
    pub delivered: u32,
    /// Typ (Index in [`Rules::units`]) und Erfahrung der erfolgreichsten Einheit, auch wenn sie
    /// inzwischen gefallen ist.
    pub best: Option<(usize, u32)>,
    /// Was die verlorenen Einheiten und Gebäude gekostet haben
    pub lost_worth: u32,
    /// Fertige und verlorene Stücke je Typ. Womit die Partie begann, zählt nur bei den verlorenen mit.
    pub built: BTreeMap<Thing, u32>,
    pub lost: BTreeMap<Thing, u32>,
    /// Was der Spieler wie oft zerstört hat
    pub duels: BTreeMap<Duel, u32>,
    pub ledger: Ledger,
}

/// Wer womit gegen was gewann. Das Opfer gehörte `foe`, denn dieselben Typen können mehrere besitzen.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub struct Duel {
    pub by: Thing,
    pub foe: PlayerId,
    pub what: Thing,
}

/// Etwas, das gerade zerstört wurde.
pub(super) struct Loss {
    pub(super) owner: PlayerId,
    pub(super) wound: Option<Wound>,
    pub(super) what: Thing,
}

impl Player {
    pub fn has(&self, upgrade: usize) -> bool {
        self.upgrades.contains(&upgrade)
    }

    /// Was von der Entwicklung des Spielers her gegen diese Stufe spricht.
    fn barrier(&self, rules: &Rules, terms: &Terms, upgrade: usize) -> Result<(), Barrier> {
        let step = &rules.upgrades[upgrade];
        let path = &rules.paths[step.path];
        if path.faction != self.faction {
            return Err(Barrier::Foreign);
        }
        if self.has(upgrade) {
            return Err(Barrier::Owned);
        }
        if terms.bans(rules, upgrade) {
            return Err(Barrier::Banned);
        }
        if let Some(closed) = self.closed_by(rules, step.path).filter(|_| step.commits()) {
            return Err(Barrier::Closed(closed));
        }
        let before = path.steps[..step.step].iter();
        let before = before
            .copied()
            .find(|s| !self.has(*s) && !terms.bans(rules, *s));
        if let Some(before) = before {
            return Err(Barrier::Requires(before));
        }
        Ok(())
    }

    /// Weg, der diesen verschließt, weil sich der Spieler auf ihn festgelegt hat.
    pub fn closed_by(&self, rules: &Rules, path: usize) -> Option<usize> {
        let owned = self.upgrades.iter().map(|u| &rules.upgrades[*u]);
        let mut chosen = owned.filter(|u| u.commits()).map(|u| u.path);
        chosen.find(|other| rules.paths[*other].closes.contains(&path))
    }

    /// Steht dem Spieler diese Einheit (Index in [`Rules::units`]) zur Verfügung?
    pub fn may_build(&self, rules: &Rules, unit: usize) -> bool {
        let kind = &rules.units[unit];
        kind.faction == self.faction && kind.unlocked_by.is_none_or(|u| self.has(u))
    }
}

/// Zuschlag auf die Reichweite in Prozent für Trupps in einem Bunker
const BUNKER_RANGE: i32 = 25;

/// Zuschläge, die gerade für eine Einheit gelten: aus der Entwicklung, durch ihren Rang und ihren
/// Standort.
pub(super) fn bonus_of(rules: &Rules, players: &[Player], map: &Map, unit: &Unit) -> Bonus {
    let player = &players[usize::from(unit.owner.0)];
    let kind = &rules.units[unit.kind];
    let footing = kind.footing(map, unit.pos);
    // Aus einem Bunker schießt man aufgelegt und weiter, sonst käme jeder Angreifer an dessen Wand
    // heran, ohne selbst in Reichweite zu geraten.
    let rest = match unit.aboard {
        Some(berth) if berth.fights => BUNKER_RANGE,
        _ => 0,
    };
    let ground = Bonus {
        sight: footing.sight,
        range: footing.range + rest,
        armor: unit.plating,
        ..Bonus::default()
    };
    let rank = unit.rank.checked_sub(1).map(|r| rules.ranks[r].bonus);
    player.bonuses[kind.role as usize] + ground + rank.unwrap_or_default()
}

impl World {
    /// Kann der Spieler diese Stufe jetzt erwerben?
    pub fn barrier(&self, player: PlayerId, upgrade: usize) -> Result<(), Barrier> {
        let state = &self.players[usize::from(player.0)];
        let step = &self.rules.upgrades[upgrade];
        state.barrier(&self.rules, &self.terms, upgrade)?;
        let centre = self.rules.research_centre();
        if let Some(centre) = centre.filter(|_| step.commits()) {
            let mut own = self.structures.iter().filter(|s| s.owner == player);
            if !own.any(|s| s.kind == centre && s.is_complete(&self.rules)) {
                return Err(Barrier::Structure(centre));
            }
        }
        if state.points < step.cost {
            return Err(Barrier::Points);
        }
        Ok(())
    }

    pub(super) fn research(&mut self, player: PlayerId, upgrade: usize) {
        if upgrade >= self.rules.upgrades.len() || self.barrier(player, upgrade).is_err() {
            return;
        }
        let state = &mut self.players[usize::from(player.0)];
        let step = &self.rules.upgrades[upgrade];
        state.points -= step.cost;
        state.upgrades.insert(upgrade);
        for (role, bonus) in &step.boosts {
            let sum = &mut state.bonuses[*role as usize];
            *sum = *sum + *bonus;
        }
        if let Some(weapon) = step.strike.filter(|_| !self.terms.no_strikes) {
            state.strikes.push(Strike {
                weapon,
                reload: 0,
                left: 0,
                target: Vec2::ZERO,
                pause: 0,
            });
        }
        self.events.push(Event::Researched { player, upgrade });
    }

    /// Kann der Spieler dort zuschlagen?
    pub fn check_strike(&self, player: PlayerId, weapon: usize, at: Vec2) -> Result<(), Hold> {
        let strikes = self.player(player).map(|p| p.strikes.iter());
        let strike = strikes.and_then(|mut s| s.find(|s| s.weapon == weapon));
        let strike = strike.ok_or(Hold::Unavailable)?;
        if self.is_truce() {
            return Err(Hold::Truce);
        }
        if strike.reload > 0 {
            return Err(Hold::Reloading);
        }
        if !self.sight_of(player).knows_ground(at) {
            return Err(Hold::Unexplored);
        }
        Ok(())
    }

    pub(super) fn call_strike(&mut self, player: PlayerId, weapon: usize, at: Vec2) {
        let at = self.map.clamp(at);
        // Wer geschlagen ist, hat niemanden mehr, der ihn anfordern könnte.
        if !self.is_alive(player) || self.check_strike(player, weapon, at).is_err() {
            return;
        }
        let kind = &self.rules.weapons[weapon];
        let strikes = &mut self.players[usize::from(player.0)].strikes;
        for strike in strikes.iter_mut().filter(|s| s.weapon == weapon) {
            strike.reload = kind.reload;
            strike.left = kind.burst;
            strike.target = at;
            strike.pause = 0;
        }
        self.events.push(Event::Strike { player, weapon, at });
    }

    /// Lässt Schläge nachladen und schickt die Geschosse angeforderter los.
    pub(super) fn launch(&mut self) {
        let haste = self.strike_haste();
        for (index, haste) in haste.into_iter().enumerate() {
            let player = PlayerId(index as u8);
            // Bruchteile gehen reihum in ganzen Ticks auf.
            let due = |tick: u32| u64::from(tick) * (100 + haste as u64) / 100;
            let passed = (due(self.tick + 1) - due(self.tick)) as u32;
            for strike in 0..self.players[index].strikes.len() {
                let state = &mut self.players[index].strikes[strike];
                state.reload = state.reload.saturating_sub(passed);
                if state.left == 0 {
                    continue;
                }
                if state.pause > 0 {
                    state.pause -= 1;
                    continue;
                }
                let weapon = &self.rules.weapons[state.weapon];
                state.left -= 1;
                state.pause = weapon.burst_interval;
                let (kind, target) = (state.weapon, state.target);
                let projectile = self.missile(player, kind, target);
                self.projectiles.push(projectile);
            }
        }
    }

    fn missile(&mut self, player: PlayerId, weapon: usize, at: Vec2) -> Projectile {
        let kind = &self.rules.weapons[weapon];
        let from = launch_site(&self.map, self.players[usize::from(player.0)].start);
        let scatter = kind.scatter * self.rng.fraction();
        let mut at = at + self.rng.angle().unit() * scatter;
        let target = (kind.flight == Flight::Guided)
            .then(|| self.seek(player, kind, at))
            .flatten();
        if let Some(unit) = target.and_then(|id| self.unit(id)) {
            at = unit.pos;
        }
        Projectile::launched(player, weapon, kind, from, at, target)
    }

    /// Wertvollste sichtbare Einheit eines Gegners nahe dem gewählten Punkt.
    fn seek(&self, player: PlayerId, weapon: &WeaponType, at: Vec2) -> Option<EntityId> {
        let sight = self.sight_of(player);
        let taken = |id: EntityId| {
            let mut own = self.projectiles.iter().filter(|p| p.owner == player);
            own.any(|p| p.target() == Some(id))
        };
        let units = self.units.iter().filter(|u| {
            self.teams.are_foes(u.owner, player)
                && weapon.can_hit(self.is_aloft(u))
                && u.pos.is_within(at, SEEKER_RADIUS)
                && sight.spots_unit(u)
        });
        let worth = |u: &Unit| {
            let kind = &self.rules.units[u.kind];
            i64::from(kind.cost) * i64::from(self.rules.effect(weapon, wings::armor_of(kind, u)))
        };
        units
            .max_by_key(|u| (!taken(u.id), worth(u), std::cmp::Reverse(u.id)))
            .map(|u| u.id)
    }

    /// Flugabwehr versucht, vorbeifliegende Schläge abzuschießen.
    pub(super) fn intercept(&mut self) {
        let is_target = |p: &Projectile, rules: &Rules| rules.weapons[p.weapon].interception > 0;
        if !self.projectiles.iter().any(|p| is_target(p, &self.rules)) {
            return;
        }
        let powered = self.powered();
        let Self {
            rules,
            rng,
            players,
            teams,
            units,
            structures,
            projectiles,
            events,
            ..
        } = self;
        projectiles.retain(|shell| {
            let kind = &rules.weapons[shell.weapon];
            if kind.interception == 0 {
                return true;
            }
            let batteries = units
                .iter_mut()
                .filter(|u| teams.are_foes(u.owner, shell.owner) && u.wing.is_none())
                .filter_map(|u| {
                    rules.units[u.kind]
                        .weapon
                        .map(|w| (u.id, u.pos, w, &mut u.gun))
                });
            let posts = structures
                .iter_mut()
                .filter(|s| teams.are_foes(s.owner, shell.owner) && s.is_complete(rules))
                .filter(|s| rules.structures[s.kind].power >= 0 || powered[usize::from(s.owner.0)])
                .filter_map(|s| {
                    let faction = players[usize::from(s.owner.0)].faction;
                    let weapon = rules.weapon_on(&rules.structures[s.kind], faction)?;
                    Some((s.id, s.area.centre(), weapon, &mut s.gun))
                });
            for (id, pos, weapon, gun) in batteries.chain(posts) {
                let battery = &rules.weapons[weapon];
                let is_air_defence = battery.can_hit(true) && !battery.can_hit(false);
                if !is_air_defence || !shell.pos.is_within(pos, battery.range) || !gun.is_loaded() {
                    continue;
                }
                gun.discharge((shell.pos - pos).angle(), INTERCEPT_PAUSE);
                events.push(Event::Fired {
                    shooter: id,
                    weapon,
                    direction: gun.direction,
                });
                if rng.below(100) < kind.interception {
                    events.push(Event::Intercepted {
                        owner: shell.owner,
                        pos: shell.pos,
                        weapon: shell.weapon,
                        airborne: true,
                    });
                    return false;
                }
            }
            true
        });
    }

    /// Punkte für den Spieler und Erfahrung für die Einheit, die etwas zerstört hat.
    pub(super) fn award(&mut self, losses: &[Loss]) {
        for loss in losses {
            let cost = loss.what.cost(&self.rules);
            let is_unit = matches!(loss.what, Thing::Unit(_));
            let record = &mut self.players[usize::from(loss.owner.0)].record;
            record.lost_worth += cost;
            ledger::count(&mut record.lost, loss.what);
            if is_unit {
                record.units_lost += 1;
            } else {
                record.structures_lost += 1;
            }
            let Some(wound) = loss.wound else {
                continue;
            };
            let victor = &mut self.players[usize::from(wound.owner.0)];
            victor.points += cost / WORTH_OF_POINT;
            victor.record.worth += cost;
            let duel = Duel {
                by: wound.by,
                foe: loss.owner,
                what: loss.what,
            };
            ledger::count(&mut victor.record.duels, duel);
            if is_unit {
                victor.record.units_destroyed += 1;
            } else {
                victor.record.structures_destroyed += 1;
            }
            // Schläge, Gebäude und Gefallene sammeln keine Erfahrung.
            let Some(index) = self.unit_index(wound.shooter) else {
                continue;
            };
            let unit = &mut self.units[index];
            unit.experience += cost;
            let best = &mut self.players[usize::from(unit.owner.0)].record.best;
            if best.is_none_or(|(_, experience)| experience < unit.experience) {
                *best = Some((unit.kind, unit.experience));
            }
            let rank = self.rules.rank_of(unit.kind, unit.experience);
            if rank > unit.rank {
                unit.rank = rank;
                self.events.push(Event::Promoted {
                    unit: unit.id,
                    owner: unit.owner,
                    rank,
                });
            }
        }
    }
}

/// Von hier kommen die Schläge eines Spielers: jenseits des Kartenrands hinter seinem Startplatz.
pub(super) fn launch_site(map: &Map, start: Vec2) -> Vec2 {
    let way = start - map.centre();
    start + way / way.length().max(Fx::ONE) * LAUNCH_DISTANCE
}

impl Structure {
    pub(super) fn injure(&mut self, damage: i32, wound: Wound) {
        self.hit_points -= damage;
        self.wound = Some(wound);
    }
}

impl Unit {
    pub(super) fn injure(&mut self, damage: i32, wound: Wound) {
        self.hit_points -= damage;
        self.wound = Some(wound);
    }
}

impl Projectile {
    fn launched(
        owner: PlayerId,
        weapon: usize,
        kind: &WeaponType,
        from: Vec2,
        at: Vec2,
        target: Option<EntityId>,
    ) -> Self {
        let flight = combat::flight_ticks(at - from, kind);
        Self {
            owner,
            // Kein Schütze auf der Karte
            shooter: EntityId(0),
            by: Thing::Strike(weapon),
            weapon,
            pos: from,
            velocity: (at - from) / Fx::from_num(flight),
            ticks_left: flight,
            flight,
            from_air: true,
            airborne: false,
            power: 100,
            target,
            is_piloted: false,
            is_jammed: false,
            has_met_smoke: false,
            has_met_flares: false,
        }
    }
}
