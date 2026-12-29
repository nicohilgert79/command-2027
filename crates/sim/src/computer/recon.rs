// SPDX-License-Identifier: GPL-3.0-or-later
//! Aufklärung des Computergegners: Spähwagen, Drohnentrupps, Artillerieradare und Störsender.

use serde::{Deserialize, Serialize};

use super::{Turn, is_idle};
use crate::num::{Fx, Vec2};
use crate::rules::{Role, WeaponType};
use crate::world::{Command, EntityId, Habit, TICKS_PER_SECOND, Unit};

/// Ab dieser Stärke der Truppe leistet er sich Drohnentrupps, Radare und Störsender.
const ARMY_FOR_SCOUTS: usize = 1;
const ARMY_FOR_TEAMS: usize = 4;
const ARMY_FOR_VEHICLES: usize = 5;
/// So lange wartet er, bis er etwas Verlorenes ersetzt.
const REPLACEMENT_PAUSE: u32 = 150 * TICKS_PER_SECOND;
/// Wer so nah an seinem Posten steht, bleibt dort.
const POST_RADIUS: Fx = Fx::const_from_int(16);
/// Drohnentrupps und Störsender bleiben so weit hinter der Spitze eines Angriffs. Erst mit deutlich
/// mehr Abstand rücken sie nach, denn unterwegs nützen sie nichts.
const TEAM_BEHIND: Fx = Fx::const_from_int(26);
const FOLLOW_RADIUS: Fx = Fx::const_from_int(44);

/// Radar und Störsender dürfen weiter weg stehen, dafür aber nicht im Weg.
const QUIET_RADIUS: Fx = Fx::const_from_int(30);
/// So weit halten sie sich von den Wegen der Transporter fern.
const LANE_WIDTH: Fx = Fx::const_from_int(18);

/// Was den Computergegner bedroht. Er merkt sich nur, was er selbst erlebt hat.
#[derive(Clone, Copy, Debug, Default, Serialize, Deserialize)]
pub(super) struct Threats {
    /// Bewaffnete Fluggeräte oder Schläge aus der Ferne
    pub(super) air: bool,
    /// Flugzeuge oder ein Fliegerhorst
    pub(super) wings: bool,
    pub(super) drones: bool,
    pub(super) guns: bool,
}

/// Wann er eine Rolle zuletzt bestellt hat
pub(super) type Orders = Vec<(Role, u32)>;

impl<'a> Turn<'a> {
    /// Alles, was für die Truppe Ausschau hält, je Art einmal.
    pub(super) fn equip_scouts(&mut self) -> Option<()> {
        // Der letzte Nachschub gehört den Panzern.
        if !self.has_income() {
            return Some(());
        }
        let strength = self.strength(self.army().into_iter());
        let is_big = |size| self.style.scouts && strength >= size;
        let wanted = [
            (Role::ReconDrone, true),
            (Role::ScoutVehicle, is_big(ARMY_FOR_SCOUTS)),
            (Role::DroneTeam, is_big(ARMY_FOR_TEAMS)),
            (
                Role::CounterBatteryRadar,
                self.threats.guns && is_big(ARMY_FOR_VEHICLES),
            ),
            (
                Role::Jammer,
                self.threats.drones && is_big(ARMY_FOR_VEHICLES),
            ),
        ];
        for (role, _) in wanted.into_iter().filter(|(_, is_wanted)| *is_wanted) {
            let now = self.view.tick();
            let is_early = |(r, tick): &(Role, u32)| *r == role && now < tick + REPLACEMENT_PAUSE;
            // Drohnen gehören zu jedem Angriff und werden sofort ersetzt.
            let waits = role != Role::ReconDrone && self.orders.iter().any(is_early);
            let has_one = self.with_role(role).next().is_some() || self.queued(|r| r == role) > 0;
            if waits || has_one {
                continue;
            }
            let count = self.commands.len();
            self.produce(role, |_| true)?;
            if self.commands.len() > count {
                self.orders.retain(|(r, _)| *r != role);
                self.orders.push((role, now));
            }
        }
        Some(())
    }

    /// Weist allen, die gerade nichts zu tun haben, ihren Posten zu. `lead` ist die Spitze des
    /// Angriffs, `explorer` das Fahrzeug, das gerade die Karte erkundet.
    pub(super) fn post_scouts(&mut self, lead: Option<Vec2>, explorer: Option<EntityId>) {
        let front = self.gathering_place();
        let home = self.home;
        let towards = |share: i32| home + (front - home) * (Fx::from_num(share) / 100);
        let ahead = self.enemy_direction() - home;
        let watch = home + ahead * (Fx::from_num(38) / 100);
        let behind_lead = lead.map(|lead| {
            let way = home - lead;
            lead + way * TEAM_BEHIND / way.length().max(TEAM_BEHIND)
        });
        let follow = |post: Vec2, radius| match behind_lead {
            Some(at) => (at, FOLLOW_RADIUS),
            None => (post, radius),
        };
        let lanes = self.lanes();
        let posts = [
            // Auf dem Sammelplatz selbst würde die Truppe sie ständig beiseiteschieben.
            (Role::CounterBatteryRadar, (towards(45), QUIET_RADIUS)),
            (Role::Jammer, follow(towards(60), QUIET_RADIUS)),
            (Role::DroneTeam, follow(towards(150), POST_RADIUS)),
            (Role::ScoutVehicle, (watch, POST_RADIUS)),
        ];
        for (role, (post, radius)) in posts {
            let units = self.with_role(role).filter(|u| u.is_outside());
            let units = units.filter(|u| is_idle(u) && Some(u.id) != explorer);
            // Wer etwas aufbaut, meidet die Wege der Transporter.
            let is_quiet = radius == QUIET_RADIUS;
            let post = if is_quiet {
                quiet_place(&lanes, home, post)
            } else {
                post
            };
            let away = units.filter(|u| {
                let is_in_place = u.pos.is_within(post, radius);
                let stands_well = is_in_place && !(is_quiet && is_busy(&lanes, u.pos));
                !stands_well && self.comes_closer(u.pos, post)
            });
            let away = away.map(|u| u.id).collect();
            self.order_move(away, post, false);
        }
        // Wer schießt, verrät sich.
        self.set_silence(true);
    }

    /// Wege, auf denen Transporter pendeln
    fn lanes(&self) -> Vec<(Vec2, Vec2)> {
        let pairs = self.supplied_depots().into_iter();
        pairs
            .map(|(centre, depot)| (centre.area.centre(), depot.area.centre()))
            .collect()
    }

    /// Führt der Weg dorthin überhaupt näher heran? Steht auf dem Posten ein Gebäude, ist schon ein
    /// Platz daneben gut genug, sonst käme die Einheit nie zur Ruhe.
    fn comes_closer(&self, from: Vec2, to: Vec2) -> bool {
        let path = self.view.find_path(from, to);
        let end = path.first().copied().unwrap_or(from);
        (end - to).length() + POST_RADIUS / 2 < (from - to).length()
    }

    pub(super) fn set_silence(&mut self, on: bool) {
        let scouts = self.with_role(Role::ScoutVehicle);
        let units: Vec<EntityId> = scouts
            .filter(|u| u.habits.holds_fire != on)
            .map(|u| u.id)
            .collect();
        if !units.is_empty() {
            let habit = Habit::HoldFire;
            self.commands.push(Command::Habit { units, habit, on });
        }
    }

    /// Würde ein bekannter Störsender Drohnen an diesem Ort ablenken?
    pub(super) fn is_jammed(&self, weapon: &WeaponType, at: Vec2) -> bool {
        let covers = |u: &Unit| {
            let range = self.rules.units[u.kind].jamming;
            range > 0 && u.is_set_up() && u.pos.is_within(at, range)
        };
        let mut foreign = self.view.units().filter(|u| self.view.is_foe(u.owner));
        weapon.is_drone && foreign.any(covers)
    }
}

/// Kommen hier ständig Transporter vorbei?
fn is_busy(lanes: &[(Vec2, Vec2)], at: Vec2) -> bool {
    lanes.iter().any(|(from, to)| {
        let way = *to - *from;
        let length = way.length().max(Fx::ONE);
        let (ahead, step) = (way / length, at - *from);
        let along = (ahead.x * step.x + ahead.y * step.y).clamp(Fx::ZERO, length);
        at.is_within(*from + ahead * along, LANE_WIDTH)
    })
}

/// Ruhigster Platz neben dem gewünschten, möglichst nah daran.
fn quiet_place(lanes: &[(Vec2, Vec2)], home: Vec2, wanted: Vec2) -> Vec2 {
    let way = wanted - home;
    let side = way.perp() / way.length().max(Fx::ONE);
    let steps = [0, 20, -20, 40, -40, 60, -60];
    let mut places = steps
        .map(|step| wanted + side * Fx::from_num(step))
        .into_iter();
    places.find(|at| !is_busy(lanes, *at)).unwrap_or(wanted)
}
