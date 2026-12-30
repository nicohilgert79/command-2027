// SPDX-License-Identifier: GPL-3.0-or-later
//! Zivile Gebäude im Gefecht: Sie nehmen Schaden, werden zur Ruine, brennen und lassen sich wieder aufbauen.

use serde::{Deserialize, Serialize};

use super::base::{REPAIR_TICKS, TEND_RADIUS};
use super::ledger::Expense;
use super::{
    EntityId, Event, Landmark, Place, PlayerId, Projectile, REACH, TICKS_PER_SECOND, Teams, Unit,
    World, Wound,
};
use crate::rules::{Armor, Role, Rules};

/// Was von einem zerstörten Gebäude übrig ist
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Ruin {
    /// So viele Ticks brennt es noch.
    pub fire: u32,
    /// Geleistete Arbeit am Wiederaufbau in Ticks. `None`, solange niemand dafür bezahlt hat.
    pub rebuilt: Option<u32>,
}

impl Landmark {
    /// Steht es noch, und kann es jemand zerstören?
    pub(super) fn is_vulnerable(&self) -> bool {
        self.ruin.is_none() && self.hit_points > 0
    }

    /// So viele Ticks lang gilt es noch als beschossen.
    pub fn alarm(&self, tick: u32) -> u32 {
        self.wound.map_or(0, |wound| wound.alarm(tick))
    }

    /// Beschädigt oder im Wiederaufbau?
    pub fn needs_work(&self, rules: &Rules) -> bool {
        match self.ruin {
            Some(ruin) => ruin.rebuilt.is_some(),
            None => self.hit_points < rules.landmarks[self.kind].hit_points,
        }
    }

    /// Dürfen Pioniere dieses Spielers daran arbeiten? Ein Gebäude des Gegners bessert niemand aus.
    pub(super) fn is_open_to(&self, player: PlayerId, teams: Teams) -> bool {
        self.holder.is_none_or(|p| teams.are_allied(p, player))
    }
}

impl World {
    fn landmark_index(&self, id: EntityId) -> Option<usize> {
        self.landmarks.binary_search_by_key(&id, |l| l.id).ok()
    }

    pub fn landmark(&self, id: EntityId) -> Option<&Landmark> {
        self.landmark_index(id).map(|i| &self.landmarks[i])
    }

    /// Schaden eines Einschlags an zivilen Gebäuden ringsum. `is_miss` heißt, dass er sonst nichts getroffen
    /// hat. Eigene und verbündete bleiben verschont. Liefert, wem die getroffenen gehören.
    pub(super) fn batter_landmarks(
        &mut self,
        shell: &Projectile,
        is_miss: bool,
        luck: i32,
    ) -> Vec<PlayerId> {
        let weapon = &self.rules.weapons[shell.weapon];
        if shell.airborne || !is_miss && weapon.splash == 0 {
            return Vec::new();
        }
        let armor = Armor::Building;
        let damage = self.rules.damage_against(weapon, armor, shell.power, luck);
        let mut victims = Vec::new();
        for landmark in &mut self.landmarks {
            let gap = (landmark.area.nearest_point(shell.pos) - shell.pos).length();
            let is_ours = |p| self.teams.are_allied(p, shell.owner);
            if !landmark.is_vulnerable()
                || gap > weapon.splash
                || landmark.holder.is_some_and(is_ours)
            {
                continue;
            }
            landmark.hit_points = (landmark.hit_points - weapon.weaken(damage, gap)).max(0);
            landmark.wound = Some(Wound {
                owner: shell.owner,
                shooter: shell.shooter,
                by: shell.by,
                tick: self.tick,
            });
            victims.extend(landmark.holder);
            if landmark.hit_points == 0 {
                let kind = &self.rules.landmarks[landmark.kind];
                landmark.ruin = Some(Ruin {
                    fire: kind.fire.map_or(0, |fire| fire.ticks),
                    rebuilt: None,
                });
                landmark.claim = None;
                // Der Schutt liegt im Weg wie vorher das Gebäude, aber man schießt darüber hinweg.
                self.map.level(landmark.area);
                self.events.push(Event::Razed {
                    landmark: landmark.id,
                    player: shell.owner,
                    previous: landmark.holder.take(),
                });
            }
        }
        victims
    }

    /// Brennende Ruinen beschädigen einmal in der Sekunde, was danebensteht, gleich wem es gehört.
    pub(super) fn burn(&mut self) {
        for landmark in &mut self.landmarks {
            let fire = self.rules.landmarks[landmark.kind].fire;
            let burning = landmark.ruin.as_mut().filter(|ruin| ruin.fire > 0);
            let Some((ruin, fire)) = burning.zip(fire) else {
                continue;
            };
            ruin.fire -= 1;
            if !ruin.fire.is_multiple_of(TICKS_PER_SECOND) {
                continue;
            }
            let loss = |full: i32| (full * fire.damage / 6000).max(1);
            let is_near = |place: Place| match place {
                Place::Point(pos) => landmark.area.is_within(pos, fire.radius),
                Place::Area(area) => {
                    let edge = area.nearest_point(landmark.area.centre());
                    landmark.area.is_within(edge, fire.radius)
                }
            };
            for unit in self.units.iter_mut().filter(|u| u.is_outside()) {
                let kind = &self.rules.units[unit.kind];
                if !super::wings::is_aloft(kind, unit) && is_near(Place::Point(unit.pos)) {
                    unit.hit_points -= loss(kind.hit_points);
                }
            }
            for structure in self.structures.iter_mut().filter(|s| s.form.is_building()) {
                if is_near(Place::Area(structure.area)) {
                    structure.hit_points -= loss(self.rules.structures[structure.kind].hit_points);
                }
            }
        }
    }

    /// Schickt Pioniere an ein ziviles Gebäude. Der Wiederaufbau einer Ruine kostet, was in den Regeln steht,
    /// das Ausbessern nichts.
    pub(super) fn mend(&mut self, player: PlayerId, ids: &[EntityId], landmark: EntityId) {
        let Some(index) = self.landmark_index(landmark) else {
            return;
        };
        let engineers = self.owned_with(player, ids, Role::Engineer);
        let landmark = &self.landmarks[index];
        if engineers.is_empty() || !landmark.is_open_to(player, self.teams) {
            return;
        }
        if let Some(ruin) = landmark.ruin.filter(|r| r.rebuilt.is_none()) {
            let cost = self.rules.landmarks[landmark.kind].cost;
            if ruin.fire > 0 || self.players[usize::from(player.0)].supplies < cost {
                return;
            }
            self.spend(player, Expense::Structures, cost);
            let rebuilt = Some(0);
            self.landmarks[index].ruin = Some(Ruin { fire: 0, rebuilt });
        }
        let id = self.landmarks[index].id;
        for engineer in engineers {
            self.units[engineer].work_on(id);
        }
    }

    /// Ein Pionier arbeitet einen Tick lang an einem zivilen Gebäude.
    pub(super) fn work_on_landmark(&mut self, engineer: usize, landmark: EntityId) {
        let Some(index) = self.landmark_index(landmark) else {
            return;
        };
        let unit = &self.units[engineer];
        let landmark = &mut self.landmarks[index];
        let place = Place::Area(landmark.area);
        if !landmark.needs_work(&self.rules)
            || !landmark.is_open_to(unit.owner, self.teams)
            || !unit.has_reached(&self.rules, &self.map, place, REACH)
        {
            return;
        }
        let kind = &self.rules.landmarks[landmark.kind];
        let Some(ruin) = &mut landmark.ruin else {
            let gain = (kind.hit_points / REPAIR_TICKS).max(1);
            landmark.hit_points = (landmark.hit_points + gain).min(kind.hit_points);
            return;
        };
        let built = ruin.rebuilt.unwrap_or(0) + 1;
        ruin.rebuilt = Some(built);
        if built >= kind.build_ticks {
            landmark.ruin = None;
            landmark.wound = None;
            landmark.hit_points = kind.hit_points;
            self.map
                .erect(&kind.bulk, landmark.area, Default::default());
            self.events.push(Event::Restored {
                landmark: landmark.id,
                player: unit.owner,
            });
        }
    }
}

/// Eigenes ziviles Gebäude, das ein Pionier mit Auto-Reparatur im Umkreis seines Postens als Nächstes
/// ausbessert, siehe [`super::base::next_repair`]
pub(super) fn next_repair(
    landmarks: &[Landmark],
    rules: &Rules,
    tick: u32,
    engineer: &Unit,
    busy: &[EntityId],
) -> Option<EntityId> {
    let post = engineer.post.unwrap_or(engineer.pos);
    let own = landmarks.iter().filter(|l| {
        l.holder == Some(engineer.owner) && l.needs_work(rules) && !busy.contains(&l.id)
    });
    own.filter(|l| l.alarm(tick) == 0 && l.area.is_within(post, TEND_RADIUS))
        .min_by_key(|l| ((l.area.centre() - engineer.pos).length_sq_raw(), l.id))
        .map(|l| l.id)
}
