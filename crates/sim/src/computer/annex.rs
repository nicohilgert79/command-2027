// SPDX-License-Identifier: GPL-3.0-or-later
//! Welche Ausbauten der Computergegner kauft.

use super::{Command, EXPANSION_RESERVE, Focus, RICH, Turn};
use crate::rules::{Annex, Patients, Role, StructureType};
use crate::world::{Structure, Unit};

/// Ab so vielen Trupps lohnt sich ein Lazarett.
const SQUADS_FOR_HOSPITAL: usize = 3;
/// Vorher ist die Truppe wichtiger als ihre Ausrüstung.
const ARMY_FOR_ANNEX: usize = 9;
/// Für jeden weiteren Ausbau muss sie um so viel größer sein.
const NEXT_ANNEX: usize = 3;
/// Ab so vielen Maschinen lohnt sich der Ausbau eines Flugplatzes. Mit dem Schwerpunkt Luft genügt eine weniger.
const WINGS_FOR_ANNEX: usize = 3;
/// Unter diesem Zustand in Prozent gilt ein Flugplatz als beschossen.
const SHELLED: i32 = 80;
/// Eine zweite Laderampe zahlt sich nur an einem Lager mit so vielen Kisten aus.
const FULL_DEPOT: u32 = 120;

impl<'a> Turn<'a> {
    /// Kauft den nächsten Ausbau, wenn die Truppe groß genug und Nachschub übrig ist.
    pub(super) fn extend(&mut self) -> Option<()> {
        let extended = |s: &&Structure| s.annex.is_some();
        let own = self.structures(|t| !t.annexes.is_empty());
        let is_wish = |s: &&&Structure| s.planned_annex(self.rules).is_some_and(|a| a.power <= 0);
        let count = own.iter().filter(is_wish).count();
        let strength = self.strength(self.army().into_iter());
        if count >= self.style.annexes {
            return Some(());
        }
        let is_squad = |u: &&Unit| Patients::Squads.include(&self.rules.units[u.kind]);
        let squads = self.units.iter().copied().filter(is_squad).count();
        let wants_hospital = squads >= SQUADS_FOR_HOSPITAL && !self.has_hospital(&own);
        if !wants_hospital && strength < ARMY_FOR_ANNEX + NEXT_ANNEX * count {
            return Some(());
        }
        let free = own.into_iter().filter(|s| !extended(s));
        let free = free.filter(|s| s.is_complete(self.rules) && s.alarm(self.view.tick()) == 0);
        let mut wishes: Vec<(usize, &Structure, usize)> = free
            .filter_map(|s| {
                let (rank, choice) = self.wish(s, wants_hospital)?;
                Some((rank, s, choice))
            })
            .collect();
        wishes.sort_by_key(|(rank, s, _)| (*rank, s.id));
        let Some((_, host, choice)) = wishes.first().copied() else {
            return Some(());
        };
        let annex = &self.rules.structures[host.kind].annexes[choice];
        if self.supplies < annex.cost + EXPANSION_RESERVE {
            return Some(());
        }
        self.build_power(annex.power.min(0))?;
        if self.pay(annex.cost)? {
            self.order_annex(host, choice);
        }
        Some(())
    }

    fn has_hospital(&self, own: &[&Structure]) -> bool {
        let cares = |annex: &Annex| annex.care.is_some();
        own.iter()
            .any(|s| s.planned_annex(self.rules).is_some_and(cares))
    }

    /// Wie dringend ihm welcher Ausbau dieses Gebäudes ist, 0 zuerst. Nichts, wenn keiner lohnt.
    fn wish(&self, host: &Structure, wants_hospital: bool) -> Option<(usize, usize)> {
        let kind = &self.rules.structures[host.kind];
        let find = |wanted: &dyn Fn(&Annex) -> bool| kind.annexes.iter().position(wanted);
        if kind.produces.contains(&Role::Infantry) {
            return if wants_hospital {
                Some((0, find(&|a| a.care.is_some())?))
            } else {
                let trains = self.focus == Focus::Infantry;
                Some((3, find(&|a| a.perks.rank > 0)?)).filter(|_| trains)
            };
        }
        if kind.produces.contains(&Role::MainBattleTank) {
            // Doppelt so schnell bauen hilft nur, wenn auch das Doppelte zu bezahlen ist.
            return if self.supplies >= 2 * RICH {
                Some((1, find(&|a| a.perks.lines > 0)?))
            } else {
                Some((1, find(&|a| a.perks.plating > 0)?))
            };
        }
        if kind.takes_supplies {
            let mut depots = self.view.depots().iter();
            let is_worthwhile = depots.any(|d| super::serves(host, d) && d.boxes >= FULL_DEPOT);
            return Some((2, find(&|a| a.perks.haul > 0)?)).filter(|_| is_worthwhile);
        }
        if kind.produces.contains(&Role::Engineer) {
            let strikes = !self.view.player().strikes.is_empty();
            return Some(if strikes {
                (2, find(&|a| a.perks.strike_haste > 0)?)
            } else {
                (4, find(&|a| a.perks.sight_m > 0)?)
            });
        }
        if kind.stands + kind.pads > 0 {
            // Wer schon auf dem Boden getroffen wurde, baut Hangars, alle anderen laden lieber schneller.
            let is_hit = host.hit_points * 100 < kind.hit_points * SHELLED;
            let helps = |a: &Annex| {
                if is_hit {
                    a.perks.cover > 0
                } else {
                    a.perks.service > 0
                }
            };
            let guests = |u: &&&Unit| {
                let unit = &self.rules.units[u.kind];
                unit.is_jet() && kind.stands > 0 || unit.needs_pad() && kind.pads > 0
            };
            let flies_first = self.focus == Focus::Air;
            let wings = self.units.iter().filter(guests).count() + usize::from(flies_first);
            let rank = if flies_first { 1 } else { 3 };
            return Some((rank, find(&helps)?)).filter(|_| wings >= WINGS_FOR_ANNEX);
        }
        // Notstrom lohnt sich, sobald Stellungen am Netz hängen. Ein Kraftwerk damit genügt.
        let is_backed_up = self
            .structures(|_| true)
            .iter()
            .any(|s| s.planned_annex(self.rules).is_some_and(|a| a.perks.backup));
        let has_posts = !self.structures(|t| t.armament.is_some()).is_empty();
        let backup = find(&|a| a.perks.backup)?;
        (has_posts && !is_backed_up).then_some((3, backup))
    }

    /// Ein zweiter Block ist günstiger als ein neues Kraftwerk und braucht keinen Pionier. Liefert,
    /// ob einer bestellt oder schon im Bau ist.
    pub(super) fn boost_power(&mut self) -> Option<bool> {
        if self.style.annexes == 0 {
            return Some(false);
        }
        let more = |annex: &Annex| annex.power > 0;
        let plants = self.structures(|t: &StructureType| t.annexes.iter().any(more));
        let is_growing = |s: &&Structure| {
            let planned = s.planned_annex(self.rules).is_some_and(more);
            planned && s.annex(self.rules).is_none()
        };
        if plants.iter().any(is_growing) {
            return Some(true);
        }
        let mut free = plants.into_iter();
        let host = free.find(|s| s.annex.is_none() && s.is_complete(self.rules));
        let Some(host) = host else {
            return Some(false);
        };
        let annexes = &self.rules.structures[host.kind].annexes;
        let Some(choice) = annexes.iter().position(more) else {
            return Some(false);
        };
        let is_paid = self.pay(annexes[choice].cost)?;
        if is_paid {
            self.order_annex(host, choice);
        }
        Some(is_paid)
    }

    fn order_annex(&mut self, host: &Structure, annex: usize) {
        self.commands.push(Command::Extend {
            structure: host.id,
            annex,
        });
    }
}
