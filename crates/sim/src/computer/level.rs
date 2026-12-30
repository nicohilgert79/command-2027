// SPDX-License-Identifier: GPL-3.0-or-later
//! Die sechs Stufen des Computergegners und was sie unterscheidet.

use serde::{Deserialize, Serialize};

use super::strategy::Stance;
use crate::world::TICKS_PER_SECOND;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum Difficulty {
    Recruit,
    Easy,
    Medium,
    Hard,
    Elite,
    Overwhelming,
}

impl Difficulty {
    pub const ALL: [Self; 6] = [
        Self::Recruit,
        Self::Easy,
        Self::Medium,
        Self::Hard,
        Self::Elite,
        Self::Overwhelming,
    ];

    pub fn name(self) -> &'static str {
        match self {
            Self::Recruit => "Rekrut",
            Self::Easy => "Leicht",
            Self::Medium => "Mittel",
            Self::Hard => "Schwer",
            Self::Elite => "Elite",
            Self::Overwhelming => "Übermacht",
        }
    }

    /// So viel Prozent mehr Nachschub bekommt der Computer. Alle Stufen bis auf die letzte spielen nach
    /// denselben Regeln wie ein Mensch.
    pub fn subsidy(self) -> u32 {
        if self == Self::Overwhelming { 30 } else { 0 }
    }

    pub(super) fn style(self) -> Style {
        let seconds = |s: u32| s * TICKS_PER_SECOND;
        match self {
            Self::Recruit => Style {
                interval: seconds(5),
                trucks: 1,
                engineers: 1,
                centres: 1,
                factories: 1,
                airfields: 0,
                posts: 0,
                wells: 0,
                landmarks: 0,
                has_early_barracks: false,
                zones: 0,
                provides: None,
                army: 6,
                first_wave: 3,
                wave_growth: 0,
                musters: None,
                peace: seconds(9 * 60),
                upgrades: 0,
                has_workshop: false,
                annexes: 0,
                bunkers: 0,
                minefields: 0,
                decoys: 0,
                projects: 0,
                smokes: false,
                carries: false,
                scouts: false,
                retreat: 0,
                wings: 0,
                raiders: 0,
                gathers: false,
                breaks_off: 0,
                aims: false,
                counters: false,
                adapts: false,
                opens_wide: false,
                expands_early: false,
                starts_on_focus: false,
            },
            Self::Easy => Style {
                interval: seconds(3),
                trucks: 2,
                engineers: 1,
                centres: 1,
                factories: 1,
                airfields: 0,
                posts: 0,
                wells: 1,
                landmarks: 1,
                has_early_barracks: true,
                zones: 0,
                provides: None,
                army: 7,
                first_wave: 4,
                wave_growth: 1,
                musters: None,
                peace: seconds(6 * 60),
                upgrades: 1,
                has_workshop: false,
                annexes: 1,
                bunkers: 0,
                minefields: 0,
                decoys: 0,
                projects: 0,
                smokes: false,
                carries: false,
                scouts: false,
                retreat: 0,
                wings: 0,
                raiders: 0,
                gathers: false,
                breaks_off: 0,
                aims: false,
                counters: false,
                adapts: false,
                opens_wide: false,
                expands_early: false,
                starts_on_focus: false,
            },
            Self::Medium => Style {
                interval: seconds(3) / 2,
                trucks: 3,
                engineers: 2,
                centres: 2,
                factories: 2,
                airfields: 1,
                posts: 1,
                wells: 2,
                landmarks: 2,
                has_early_barracks: true,
                zones: 4,
                provides: Some(Provision { from: 75, guard: 5 }),
                army: 18,
                first_wave: 6,
                wave_growth: 2,
                musters: None,
                peace: seconds(4 * 60),
                upgrades: 5,
                has_workshop: true,
                annexes: 4,
                bunkers: 1,
                minefields: 1,
                decoys: 1,
                projects: 2,
                smokes: true,
                carries: true,
                scouts: true,
                retreat: 20,
                wings: 3,
                raiders: 0,
                gathers: false,
                breaks_off: 0,
                aims: false,
                counters: false,
                adapts: true,
                opens_wide: false,
                expands_early: false,
                starts_on_focus: true,
            },
            Self::Hard => Style {
                interval: seconds(1) / 2,
                trucks: 4,
                engineers: 3,
                centres: 3,
                factories: 3,
                airfields: 1,
                posts: 2,
                wells: 4,
                landmarks: usize::MAX,
                has_early_barracks: false,
                zones: 4,
                // Früher fehlten ihm beim ersten Angriff die Panzer.
                provides: Some(Provision {
                    from: 60,
                    guard: 10,
                }),
                army: 45,
                // Lieber spät und mit Übermacht: Kleinere Wellen verpuffen an der Verteidigung.
                first_wave: 18,
                wave_growth: 3,
                musters: Some(seconds(3 * 60)),
                peace: seconds(2 * 60),
                upgrades: usize::MAX,
                has_workshop: true,
                annexes: usize::MAX,
                bunkers: 2,
                minefields: 2,
                decoys: 3,
                projects: usize::MAX,
                smokes: true,
                carries: true,
                scouts: true,
                retreat: 35,
                wings: 4,
                raiders: 0,
                gathers: false,
                breaks_off: 0,
                aims: false,
                counters: false,
                adapts: true,
                opens_wide: false,
                expands_early: false,
                starts_on_focus: true,
            },
            Self::Elite | Self::Overwhelming => Style {
                interval: seconds(1) / 10,
                trucks: 5,
                engineers: 4,
                first_wave: 28,
                retreat: 45,
                gathers: true,
                breaks_off: 50,
                aims: true,
                counters: true,
                opens_wide: true,
                expands_early: true,
                ..Self::Hard.style()
            },
        }
    }
}

/// Vorsorge für die Zeit, wenn die Lager leer sind
#[derive(Clone, Copy, Debug, Serialize, Deserialize)]
pub(super) struct Provision {
    /// Beginnt, sobald die Lager auf seiner Seite nur noch zu so viel Prozent voll sind.
    pub(super) from: u32,
    /// So stark muss die Truppe dafür sein, in Panzern gerechnet.
    pub(super) guard: usize,
}

/// Spielweise eines Computergegners. Sie folgt aus der Stufe, die Haltung ([`Stance`]) verschiebt sie.
#[derive(Clone, Copy, Debug, Serialize, Deserialize)]
pub(super) struct Style {
    /// Ticks zwischen zwei Entscheidungen.
    pub(super) interval: u32,
    /// Transporter je Nachschubzentrum.
    pub(super) trucks: usize,
    /// Pioniere, sobald er sie bezahlen kann. Einer allein käme mit dem Bauen nicht nach.
    pub(super) engineers: usize,
    /// So viele Zentren baut er, auch wenn die alten Lager noch voll sind.
    pub(super) centres: usize,
    pub(super) factories: usize,
    pub(super) airfields: usize,
    /// Panzerabwehrstellungen vor der Basis, dazu ebenso viele gegen Luftangriffe.
    pub(super) posts: usize,
    /// Fördertürme.
    pub(super) wells: usize,
    /// Zivile Gebäude, die er besetzt.
    pub(super) landmarks: usize,
    /// Zieht er die Kaserne vor, solange zivile Gebäude frei sind? Wer auf einen großen Angriff hin
    /// baut, dem fehlen dann zu viele Panzer.
    pub(super) has_early_barracks: bool,
    /// Abwurfzonen für Versorgungsflüge.
    pub(super) zones: usize,
    /// Wann er für die Zeit nach den Lagern vorsorgt, `None` für nie
    pub(super) provides: Option<Provision>,
    /// Größte Stärke der Truppe, in Panzern gerechnet, ebenso wie die der Angriffe.
    pub(super) army: usize,
    pub(super) first_wave: usize,
    /// Ab diesem Tick kommt die erste Welle vor jedem weiteren Ausbau, bis sie losfährt.
    pub(super) musters: Option<u32>,
    /// So viel größer als der letzte wird jeder Angriff.
    pub(super) wave_growth: usize,
    /// Vorher greift er nicht an.
    pub(super) peace: u32,
    /// So viele Stufen von Entwicklungswegen erwirbt er höchstens.
    pub(super) upgrades: usize,
    pub(super) has_workshop: bool,
    /// Ausbauten an seinen Gebäuden, ohne die zweiten Blöcke der Kraftwerke
    pub(super) annexes: usize,
    /// Bunker. Wer welche baut, zieht davor auch einen Graben und Sperren.
    pub(super) bunkers: usize,
    /// Minenfelder auf dem Weg zum Gegner
    pub(super) minefields: usize,
    /// Panzerattrappen vor seiner Stellung
    pub(super) decoys: usize,
    /// Forschungen, die er an seinen Gebäuden betreibt
    pub(super) projects: usize,
    /// Nebelt er sich ein, wenn ihn eine Lenkwaffe anfliegt oder er sich zurückzieht?
    pub(super) smokes: bool,
    /// Nehmen seine Schützenpanzer Trupps mit?
    pub(super) carries: bool,
    /// Nutzt er Spähwagen, Drohnentrupps, Radare und Störsender?
    pub(super) scouts: bool,
    /// Angreifer mit weniger Trefferpunkten (in Prozent) fahren zur Instandsetzung zurück.
    pub(super) retreat: i32,
    /// Flugzeuge auf seinem Fliegerhorst. Ohne welche baut er auch keinen.
    pub(super) wings: usize,
    /// So viele Einheiten jagen seinem Gegner den Nachschub ab.
    pub(super) raiders: usize,
    /// Sammelt sich ein Angriff kurz vor dem Ziel, statt Fahrzeug für Fahrzeug einzutreffen?
    pub(super) gathers: bool,
    /// Er bricht ab, wenn die Angreifer an der Spitze weniger wert sind als so viel Prozent der
    /// Verteidiger. 0 heißt nie.
    pub(super) breaks_off: u32,
    /// Vereinen mehrere ihr Feuer auf das Ziel, das am meisten bringt?
    pub(super) aims: bool,
    /// Baut er das, was gegen die gesehenen Einheiten des Gegners am besten wirkt?
    pub(super) counters: bool,
    /// Wechselt er die Strategie, wenn sie nicht aufgeht?
    pub(super) adapts: bool,
    /// Baut er das zweite Nachschubzentrum vor dem ersten Fahrzeugwerk?
    pub(super) opens_wide: bool,
    /// Baut er die nächste Produktionsstätte, sobald sie zu bezahlen ist, statt erst einen Vorrat anzulegen?
    pub(super) expands_early: bool,
    /// Gilt das wenigstens für das erste Gebäude auf seinem Plan, also meistens das seines Schwerpunkts?
    pub(super) starts_on_focus: bool,
}

impl Style {
    pub(super) fn with(self, stance: Stance) -> Self {
        let share = |value: usize, percent: usize| (value * percent).div_ceil(100);
        match stance {
            Stance::Balanced => self,
            Stance::Offensive => Self {
                first_wave: share(self.first_wave, 85),
                peace: self.peace * 8 / 10,
                posts: self.posts / 2,
                bunkers: 0,
                minefields: 0,
                decoys: 0,
                projects: self.projects / 2,
                breaks_off: self.breaks_off * 6 / 10,
                ..self
            },
            Stance::Defensive => Self {
                // Der Nachschub steckt in den Stellungen.
                army: share(self.army, 85),
                first_wave: share(self.first_wave, 125).min(self.army - 1),
                peace: self.peace * 21 / 20,
                posts: self.posts + self.posts / 2,
                bunkers: self.bunkers + 1,
                minefields: self.minefields + 1,
                ..self
            },
            Stance::Raiding => Self {
                raiders: if self.first_wave > 10 { 3 } else { 2 },
                ..self
            },
        }
    }
}
