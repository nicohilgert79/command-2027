// SPDX-License-Identifier: GPL-3.0-or-later
//! Zivile Gebäude, die Trupps besetzen: Krankenhaus, Funkturm, Raffinerie und Bahnhof. Was mit ihnen im
//! Gefecht geschieht, steht in `ruin`.

use serde::{Deserialize, Serialize};

use super::ledger::Source;
use super::{EntityId, Event, PlayerId, Ruin, TICKS_PER_SECOND, World, Wound};
use crate::map::{Area, Facing, Gait};
use crate::num::{Fx, Vec2};
use crate::rules::DataError;

/// So nah am Gebäude muss ein Trupp stehen, um es zu besetzen.
pub const CLAIM_RADIUS: Fx = Fx::const_from_int(12);
/// So lange braucht er dafür.
pub const CLAIM_TICKS: u32 = 10 * TICKS_PER_SECOND;
/// Wer es besetzen will, geht so nahe heran.
const APPROACH: Fx = Fx::const_from_int(6);

/// Ziviles Gebäude. Es bleibt bei dem, der es zuletzt besetzt hat, auch wenn der Trupp weiterzieht.
#[derive(Clone, Debug, Hash, Serialize, Deserialize)]
pub struct Landmark {
    pub id: EntityId,
    /// Index in [`crate::Rules::landmarks`]
    pub kind: usize,
    pub area: Area,
    pub holder: Option<PlayerId>,
    pub claim: Option<Claim>,
    /// Bleibt 0, wenn es niemand zerstören kann.
    pub hit_points: i32,
    /// Letzter Treffer
    pub wound: Option<Wound>,
    pub ruin: Option<Ruin>,
}

/// Ein Trupp ist dabei, das Gebäude zu besetzen.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Claim {
    pub player: PlayerId,
    pub ticks: u32,
    /// Auch ein Gegner steht am Gebäude, deshalb geht es nicht voran.
    pub is_contested: bool,
}

impl Landmark {
    /// Wo jemand, der von `from` kommt, das Gebäude erreicht
    pub fn approach(&self, from: Vec2) -> Vec2 {
        let edge = self.area.nearest_point(from);
        let way = from - edge;
        let length = way.length();
        if length == 0 {
            return edge;
        }
        edge + way * (APPROACH.min(length) / length)
    }
}

impl World {
    /// Stellt die zivilen Gebäude der Karte auf.
    pub(super) fn add_landmarks(&mut self) -> Result<(), DataError> {
        for (symbol, at) in self.map.landmarks().to_vec() {
            let error = |problem: &str| {
                let message = format!("Karte: „{symbol}“ bei {} m, {} m {problem}", at.x, at.y);
                DataError(message)
            };
            let mut kinds = self.rules.landmarks.iter();
            let kind = kinds.position(|k| k.symbol == symbol);
            let kind = kind.ok_or_else(|| error("ist kein bekanntes Gebäude"))?;
            let area = Area::around(at, self.rules.landmarks[kind].size);
            if !self.map.is_buildable(area) {
                return Err(error("hat zu wenig Platz"));
            }
            self.map.occupy(area, Facing::default());
            let profile = &self.rules.landmarks[kind].bulk;
            self.map.erect(profile, area, Facing::default());
            let id = self.new_id();
            self.landmarks.push(Landmark {
                id,
                kind,
                area,
                holder: None,
                claim: None,
                hit_points: self.rules.landmarks[kind].hit_points,
                wound: None,
                ruin: None,
            });
        }
        for sight in &mut self.sights {
            sight.landmarks.clone_from(&self.landmarks);
        }
        Ok(())
    }

    /// Alle zivilen Gebäude in der Reihenfolge ihrer Kennungen
    pub fn landmarks(&self) -> &[Landmark] {
        &self.landmarks
    }

    /// Trupps besetzen, wo sie ungestört stehen, nur keine Ruinen. Danach kommt an, was fällig ist.
    pub(super) fn hold_landmarks(&mut self) {
        let Self {
            rules,
            units,
            landmarks,
            teams,
            events,
            tick,
            ..
        } = self;
        let mut due = Vec::new();
        for landmark in landmarks.iter_mut().filter(|l| l.ruin.is_none()) {
            let on_ground = |k: usize| !rules.units[k].flies();
            let near = units.iter().filter(|u| {
                let is_near = landmark.area.is_within(u.pos, CLAIM_RADIUS);
                is_near && u.is_outside() && u.is_real() && on_ground(u.kind)
            });
            let near: Vec<_> = near.collect();
            let walks = |k: usize| rules.units[k].gait() == Gait::Walking;
            let squads = near.iter().filter(|u| walks(u.kind));
            let claimants = squads
                .map(|u| u.owner)
                .filter(|p| landmark.holder.is_none_or(|h| teams.are_foes(h, *p)));
            // Wer schon dabei ist, bleibt es, solange er dort steht.
            let earlier = landmark.claim;
            let is_later = |p: &PlayerId| (earlier.is_none_or(|c| c.player != *p), *p);
            landmark.claim = claimants.min_by_key(is_later).map(|player| {
                let is_contested = near.iter().any(|u| teams.are_foes(u.owner, player));
                let ticks = earlier.filter(|c| c.player == player);
                let ticks = ticks.map_or(0, |c| c.ticks) + u32::from(!is_contested);
                Claim {
                    player,
                    ticks,
                    is_contested,
                }
            });
            if let Some(claim) = landmark.claim.filter(|c| c.ticks >= CLAIM_TICKS) {
                events.push(Event::Occupied {
                    landmark: landmark.id,
                    player: claim.player,
                    previous: landmark.holder,
                });
                landmark.holder = Some(claim.player);
                landmark.claim = None;
            }
            let delivery = rules.landmarks[landmark.kind].delivery;
            let arrived = delivery.filter(|d| (*tick + 1).is_multiple_of(d.interval));
            if let (Some(holder), Some(delivery)) = (landmark.holder, arrived) {
                due.push((holder, landmark.id, delivery.supplies));
            }
        }
        for (holder, id, supplies) in due {
            self.deliver(holder, id, Source::Landmark, supplies);
        }
    }
}
