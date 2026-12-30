// SPDX-License-Identifier: GPL-3.0-or-later
//! Verlauf einer Partie für die Auswertung: Zahlen in festen Abständen, denkwürdige Augenblicke und die
//! Gefechte. Alles entsteht aus dem Zustand und den Ereignissen der Welt, ohne sie zu verändern. Eine
//! Wiederholung schreibt deshalb dieselbe Chronik noch einmal.

use std::collections::BTreeSet;

use serde::{Deserialize, Serialize};

use crate::num::{Fx, Vec2};
use crate::world::{Event, PlayerId, TICKS_PER_SECOND, Thing, World};

/// In diesem Abstand hält eine Partie den Stand aller Spieler fest.
pub const INTERVAL: u32 = 5 * TICKS_PER_SECOND;
/// So oft wird nachgesehen, wer noch lebt.
const ROLL_CALL: u32 = 10;
/// Verluste so kurz nacheinander und so nah beieinander gehören zum selben Gefecht.
const LULL: u32 = 15 * TICKS_PER_SECOND;
const NEARBY: Fx = Fx::const_from_int(70);

/// Stand eines Spielers zu einem Zeitpunkt. Bis auf die Stärke zählt alles seit Beginn.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct Sample {
    /// Wert der bewaffneten Einheiten. Beschädigte zählen nur mit dem Anteil, der ihnen geblieben ist.
    pub strength: u32,
    pub income: u32,
    pub spent: u32,
    /// Wert der verlorenen und der zerstörten Einheiten und Gebäude
    pub lost: u32,
    pub destroyed: u32,
}

/// Was sich zu merken lohnt.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum Deed {
    /// Zum ersten Mal steht ein Gebäude dieses Typs.
    Built(usize),
    /// Eine Kommandozentrale ist zerstört. Der Spieler ist der, der sie verlor.
    Fallen(usize),
    /// Ziviles Gebäude besetzt
    Captured(usize),
    /// Ziviles Gebäude zerstört
    Razed(usize),
    /// Stufe eines Entwicklungswegs erworben
    Researched(usize),
    /// Zum ersten Mal ein Schlag aus der Ferne mit dieser Waffe
    Strike(usize),
    /// Der Spieler hat verloren.
    Beaten,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Moment {
    pub tick: u32,
    pub player: PlayerId,
    pub at: Vec2,
    pub deed: Deed,
}

/// Verluste, die zeitlich und räumlich zusammengehören
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Clash {
    pub begin: u32,
    pub end: u32,
    /// Hier fiel das meiste.
    pub at: Vec2,
    /// Wert der Verluste je Spieler
    pub lost: Vec<u32>,
}

impl Clash {
    pub fn worth(&self) -> u32 {
        self.lost.iter().sum()
    }

    /// Haben auf beiden Seiten welche verloren? Ein Überfall auf Wehrlose ist kein Gefecht.
    fn is_mutual(&self) -> bool {
        self.lost.iter().filter(|l| **l > 0).count() > 1
    }
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct Chronicle {
    history: Vec<Vec<Sample>>,
    moments: Vec<Moment>,
    clashes: Vec<Clash>,
    /// Gebäude, die je Spieler schon einmal standen, und Schläge, die er schon führte
    seen: BTreeSet<(u8, usize)>,
    struck: BTreeSet<(u8, usize)>,
    beaten: BTreeSet<u8>,
}

impl Chronicle {
    pub fn new(world: &World) -> Self {
        let players = world.player_count();
        let standing = world.structures().iter();
        let mut chronicle = Self {
            history: vec![Vec::new(); players],
            seen: standing.map(|s| (s.owner.0, s.kind)).collect(),
            ..Self::default()
        };
        chronicle.measure(world);
        chronicle
    }

    /// Werte eines Spielers im Abstand von [`INTERVAL`]
    pub fn history(&self, player: PlayerId) -> &[Sample] {
        let history = self.history.get(usize::from(player.0));
        history.map_or(&[], Vec::as_slice)
    }

    pub fn moments(&self) -> &[Moment] {
        &self.moments
    }

    /// Die größten Gefechte, in zeitlicher Reihenfolge
    pub fn battles(&self, most: usize) -> Vec<&Clash> {
        let mut battles: Vec<&Clash> = self.clashes.iter().filter(|c| c.is_mutual()).collect();
        battles.sort_by_key(|c| (std::cmp::Reverse(c.worth()), c.begin));
        battles.truncate(most);
        battles.sort_by_key(|c| c.begin);
        battles
    }

    /// Nach jedem Tick
    pub fn note(&mut self, world: &World) {
        for event in world.events() {
            self.note_event(world, event);
        }
        if world.tick().is_multiple_of(INTERVAL) {
            self.measure(world);
        }
        if world.tick().is_multiple_of(ROLL_CALL) || world.winner().is_some() {
            self.note_beaten(world);
        }
    }

    fn note_beaten(&mut self, world: &World) {
        for index in 0..world.player_count() as u8 {
            let player = PlayerId(index);
            if !self.beaten.contains(&index) && !world.is_alive(player) {
                self.beaten.insert(index);
                self.moments.push(Moment {
                    tick: world.tick(),
                    player,
                    at: world.player(player).map_or(Vec2::ZERO, |p| p.start),
                    deed: Deed::Beaten,
                });
            }
        }
    }

    fn note_event(&mut self, world: &World, event: &Event) {
        let mut moment = |player: PlayerId, at: Vec2, deed: Deed| {
            self.moments.push(Moment {
                tick: world.tick(),
                player,
                at,
                deed,
            });
        };
        let start = |player: PlayerId| world.player(player).map_or(Vec2::ZERO, |p| p.start);
        match *event {
            Event::Completed { structure } => {
                let site = world.structure(structure);
                if let Some(site) =
                    site.filter(|s| s.form.is_building() && self.seen.insert((s.owner.0, s.kind)))
                {
                    moment(site.owner, site.area.centre(), Deed::Built(site.kind));
                }
            }
            Event::Occupied {
                landmark, player, ..
            } => {
                let taken = world.landmarks().iter().find(|l| l.id == landmark);
                if let Some(taken) = taken {
                    moment(player, taken.area.centre(), Deed::Captured(taken.kind));
                }
            }
            Event::Razed {
                landmark, player, ..
            } => {
                if let Some(ruin) = world.landmark(landmark) {
                    moment(player, ruin.area.centre(), Deed::Razed(ruin.kind));
                }
            }
            Event::Researched { player, upgrade } => {
                moment(player, start(player), Deed::Researched(upgrade));
            }
            Event::Strike { player, weapon, at } if self.struck.insert((player.0, weapon)) => {
                moment(player, at, Deed::Strike(weapon));
            }
            Event::Destroyed {
                owner,
                pos,
                what,
                is_decoy: false,
                ..
            } => {
                if what == Thing::Structure(world.base_kind()) {
                    moment(owner, pos, Deed::Fallen(world.base_kind()));
                }
                self.note_loss(world, owner, pos, what.cost(world.rules()));
            }
            _ => {}
        }
    }

    fn note_loss(&mut self, world: &World, owner: PlayerId, at: Vec2, worth: u32) {
        let tick = world.tick();
        let mut recent = self.clashes.iter_mut().rev();
        let known = recent.find(|c| c.end + LULL >= tick && c.at.is_within(at, NEARBY));
        let clash = match known {
            Some(clash) => clash,
            None => {
                self.clashes.push(Clash {
                    begin: tick,
                    end: tick,
                    at,
                    lost: vec![0; self.history.len()],
                });
                self.clashes.last_mut().expect("gerade angefügt")
            }
        };
        // Der Ort wandert mit, teure Verluste ziehen ihn stärker an.
        let before = clash.worth();
        let sum = Fx::from_num(before + worth).max(Fx::ONE);
        clash.at = clash.at + (at - clash.at) * (Fx::from_num(worth) / sum);
        clash.end = tick;
        clash.lost[usize::from(owner.0)] += worth;
    }

    fn measure(&mut self, world: &World) {
        let rules = world.rules();
        for (index, values) in self.history.iter_mut().enumerate() {
            let player = PlayerId(index as u8);
            let Some(state) = world.player(player) else {
                continue;
            };
            let own = world.units().iter().filter(|u| u.owner == player);
            let armed = own.map(|u| (&rules.units[u.kind], u));
            let armed = armed.filter(|(kind, _)| kind.weapon.is_some());
            let strength = armed.map(|(kind, u)| {
                let left = u64::from(u.hit_points.max(0).unsigned_abs());
                (u64::from(kind.cost) * left / u64::from(kind.hit_points.unsigned_abs())) as u32
            });
            let record = &state.record;
            values.push(Sample {
                strength: strength.sum(),
                income: record.ledger.total_income(),
                spent: record.ledger.total_spent(),
                lost: record.lost_worth,
                destroyed: record.worth,
            });
        }
    }
}
