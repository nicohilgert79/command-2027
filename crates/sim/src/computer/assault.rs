// SPDX-License-Identifier: GPL-3.0-or-later
//! Wie der Computergegner einen Angriff führt: Er sammelt sich vor dem Ziel, vereint sein Feuer und bricht
//! ab, wenn nichts mehr zu gewinnen ist.

use std::collections::BTreeMap;

use serde::{Deserialize, Serialize};

use super::{Turn, is_idle};
use crate::num::{Fx, Vec2};
use crate::rules::{Armor, Flight};
use crate::world::{Command, EntityId, Order, Structure, TICKS_PER_SECOND, Unit};

/// So weit vor bekannten Gebäuden des Gegners sammelt sich ein Angriff.
const STANDOFF: Fx = Fx::const_from_int(100);
/// Näher an der eigenen Basis lohnt sich das Sammeln nicht.
const SHORTEST_MARCH: Fx = Fx::const_from_int(50);
/// Schritte, in denen er den Weg dorthin absucht
const STRIDE: Fx = Fx::const_from_int(8);
/// Wer so nah am Sammelpunkt ist, gehört dazu.
const TOGETHER: Fx = Fx::const_from_int(34);
/// So viel Prozent der Truppe müssen da sein.
const QUORUM: u64 = 80;
/// Länger wartet niemand auf Nachzügler. Der Marsch selbst kommt je Meter dazu.
const LAGGARDS: u32 = 25 * TICKS_PER_SECOND;
const TICKS_PER_METRE: u32 = TICKS_PER_SECOND / 5;
/// Wer so nah an der Spitze ist, zählt beim Vergleich der Kräfte.
const FRAY: Fx = Fx::const_from_int(75);
/// Weiter vorn sieht er die Verteidiger noch kommen.
const FRAY_AHEAD: Fx = Fx::const_from_int(95);
/// So viel müssen Verteidiger wert sein, damit er vor ihnen umkehrt.
const FEARSOME: u64 = 2500;
/// Ein neues Ziel muss um so viel Prozent besser sein, damit eine Einheit dafür umschwenkt.
const INERTIA: u64 = 140;

/// Einheiten, die zu einem Angriff unterwegs sind und sich vor dem Ziel sammeln
#[derive(Clone, Debug, Serialize, Deserialize)]
pub(super) struct Column {
    pub(super) units: Vec<EntityId>,
    at: Vec2,
    /// Dann geht es auch ohne die Nachzügler los.
    deadline: u32,
}

/// Ein Gegner, auf den sich das Feuer vereinen lässt
struct Mark {
    id: EntityId,
    cost: u64,
    hit_points: u64,
    armor: Armor,
    airborne: bool,
    /// Schaden, der ihm in dieser Runde schon zugedacht ist
    claimed: u64,
}

impl<'a> Turn<'a> {
    /// Stellt die Einheiten zu einem Angriff auf, der sich vor dem Ziel sammelt. Nichts, wenn der Weg dafür zu
    /// kurz ist.
    pub(super) fn form_column(&self, units: &[&Unit], goal: Vec2) -> Option<Column> {
        let from = self.gathering_place();
        let path = self.view.find_path(from, goal);
        let known: Vec<&Structure> = self.enemy_structures().collect();
        let standoff = STANDOFF;
        let is_close = |at: Vec2| {
            at.is_within(goal, standoff) || known.iter().any(|s| s.area.is_within(at, standoff))
        };
        let (mut at, mut walked) = (from, Fx::ZERO);
        'march: for next in path.iter().rev() {
            while at != *next {
                let way = *next - at;
                let length = way.length();
                let ahead = if length <= STRIDE {
                    *next
                } else {
                    at + way * STRIDE / length
                };
                if is_close(ahead) {
                    break 'march;
                }
                at = ahead;
                walked += length.min(STRIDE);
            }
        }
        let march = walked.to_num::<u32>() * TICKS_PER_METRE;
        (walked >= SHORTEST_MARCH).then(|| Column {
            units: units.iter().map(|u| u.id).collect(),
            at,
            deadline: self.view.tick() + march + LAGGARDS,
        })
    }

    /// Führt die Kolonne zum Sammelpunkt. Liefert, ob es von dort losgehen kann.
    pub(super) fn march(&mut self, column: &Column) -> bool {
        let own = self.units.iter().copied();
        let members: Vec<&Unit> = own.filter(|u| column.units.contains(&u.id)).collect();
        let whole: u64 = members.iter().map(|u| self.worth(u)).sum();
        let near = members
            .iter()
            .filter(|u| u.pos.is_within(column.at, TOGETHER));
        let present: u64 = near.map(|u| self.worth(u)).sum();
        if present * 100 >= whole * QUORUM || self.view.tick() >= column.deadline {
            return true;
        }
        let away = members.iter().copied();
        let away: Vec<&Unit> = away
            .filter(|u| is_idle(u) && !u.pos.is_within(column.at, TOGETHER / 2))
            .filter(|u| u.is_outside() && !self.waits_for_squad(u))
            .collect();
        self.attack_towards(away.into_iter(), column.at);
        false
    }

    /// Preis einer Einheit, gemessen an ihren restlichen Trefferpunkten
    pub(super) fn worth(&self, unit: &Unit) -> u64 {
        let kind = &self.rules.units[unit.kind];
        let left = u64::from(unit.hit_points.max(0).unsigned_abs());
        u64::from(kind.cost) * left / u64::from(kind.hit_points.unsigned_abs())
    }

    /// Bewaffnete Gegner im Umkreis, in Nachschub
    pub(super) fn opposition(&self, at: Vec2, radius: Fx) -> u64 {
        let units = self.enemy_units().filter(|u| u.pos.is_within(at, radius));
        let armed = units.filter(|u| self.rules.units[u.kind].weapon.is_some());
        let posts = self.enemy_structures().filter(|s| {
            let kind = &self.rules.structures[s.kind];
            let shoots = kind.armament.is_some() || kind.garrison > 0;
            shoots && s.is_complete(self.rules) && s.area.is_within(at, radius)
        });
        let posts = posts.map(|s| u64::from(self.rules.structures[s.kind].cost));
        armed.map(|u| self.worth(u)).sum::<u64>() + posts.sum::<u64>()
    }

    /// Steht der Angriff vor einer Übermacht? `lead` ist seine Spitze.
    pub(super) fn is_outmatched(&self, attackers: &[&Unit], lead: Vec2) -> bool {
        if self.style.breaks_off == 0 {
            return false;
        }
        let near = attackers.iter().filter(|u| u.pos.is_within(lead, FRAY));
        let own: u64 = near.map(|u| self.worth(u)).sum();
        let foe = self.opposition(lead, FRAY_AHEAD);
        foe >= FEARSOME && own * 100 < foe * u64::from(self.style.breaks_off)
    }

    /// Lässt alle, die gerade kämpfen, auf das schießen, was am schnellsten den größten Verlust bringt. Von
    /// selbst nimmt jeder nur das Nächste. `hunters` haben ein eigenes Ziel.
    pub(super) fn concentrate_fire(&mut self, hunters: &[EntityId]) {
        if !self.style.aims {
            return;
        }
        let fighters: Vec<&Unit> = self
            .units
            .iter()
            .copied()
            .filter(|u| u.is_outside() && u.wing.is_none() && u.drones.is_none())
            .filter(|u| u.gun.target.is_some() && !u.habits.holds_fire)
            .filter(|u| !hunters.contains(&u.id))
            .collect();
        if fighters.is_empty() {
            return;
        }
        let mut marks = self.marks();
        let mut orders: BTreeMap<EntityId, Vec<EntityId>> = BTreeMap::new();
        for unit in fighters {
            let kind = &self.rules.units[unit.kind];
            let Some(weapon) = kind.weapon.map(|w| &self.rules.weapons[w]) else {
                continue;
            };
            // Haubitzen treffen ohnehin nur, was stehen bleibt.
            if weapon.flight == Flight::Ballistic {
                continue;
            }
            let volley = |mark: &Mark| {
                let effect = self.rules.effect(weapon, mark.armor).max(0);
                let damage = (weapon.damage * effect / 100).unsigned_abs();
                u64::from(damage) * u64::from(weapon.burst)
            };
            let score = |mark: &Mark| {
                let left = mark.hit_points.saturating_sub(mark.claimed);
                if left == 0 || !weapon.can_hit(mark.airborne) {
                    return 0;
                }
                mark.cost * volley(mark).min(left) * 1000 / mark.hit_points.max(1)
            };
            let current = marks.iter().position(|m| Some(m.id) == unit.gun.target);
            let mut ranked: Vec<(u64, usize)> = marks
                .iter()
                .enumerate()
                .map(|(index, mark)| (score(mark), index))
                .filter(|(score, _)| *score > 0)
                .collect();
            ranked.sort_unstable_by_key(|(score, index)| (std::cmp::Reverse(*score), *index));
            let threshold = current.map_or(0, |index| score(&marks[index])) * INERTIA / 100;
            let better = ranked
                .into_iter()
                .take_while(|(score, _)| *score > threshold);
            let best = better
                .map(|(_, index)| index)
                .find(|index| self.view.has_shot(unit, marks[*index].id));
            if let Some(chosen) = best.or(current) {
                marks[chosen].claimed += volley(&marks[chosen]);
                let target = marks[chosen].id;
                let is_ordered =
                    matches!(unit.order, Order::Attack { target: t, .. } if t == target);
                if best.is_some() && !is_ordered {
                    orders.entry(target).or_default().push(unit.id);
                }
            }
        }
        for (target, units) in orders {
            self.commands.push(Command::Attack { units, target });
        }
    }

    /// Alles Bewaffnete des Gegners, das zu sehen ist
    fn marks(&self) -> Vec<Mark> {
        let foreign = self.view.units().filter(|u| self.view.is_foe(u.owner));
        let foreign = foreign.filter(|u| !self.view.is_known_decoy(u) && u.is_outside());
        let units = foreign.filter_map(|u| {
            let kind = &self.rules.units[u.kind];
            kind.weapon?;
            Some(Mark {
                id: u.id,
                cost: kind.cost.into(),
                hit_points: u.hit_points.max(1).unsigned_abs().into(),
                armor: kind.armor,
                airborne: self.view.is_aloft(u),
                claimed: 0,
            })
        });
        let posts = self.enemy_structures().filter_map(|s| {
            let kind = &self.rules.structures[s.kind];
            kind.armament?;
            Some(Mark {
                id: s.id,
                cost: kind.cost.into(),
                hit_points: s.hit_points.max(1).unsigned_abs().into(),
                armor: Armor::Building,
                airborne: false,
                claimed: 0,
            })
        });
        units.chain(posts).collect()
    }
}
