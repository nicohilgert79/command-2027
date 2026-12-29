// SPDX-License-Identifier: GPL-3.0-or-later
//! Entwicklungswege: Erweiterungen, die ein Spieler mit Punkten aus Erfolgen im Gefecht erwirbt.
//!
//! Jede Nation hat mehrere Wege aus aufeinanderfolgenden Stufen. Die erste Stufe steht immer
//! offen. Mit der zweiten legt sich ein Spieler fest: Sie verschließt die Wege, die in `closes`
//! stehen.

use std::ops::Add;

use serde::{Deserialize, Serialize};

use crate::rules::{DataError, Faction, Flight, Reality, Role, UnitType, WeaponType, parse};

/// Ab dieser Stufe (gezählt ab 0) schließt ein Weg andere aus.
const COMMITTED: usize = 1;

/// Zuschläge in Prozent auf die Werte einer Einheit.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash, Deserialize, Serialize)]
#[serde(default, deny_unknown_fields)]
pub struct Bonus {
    pub damage: i32,
    /// So viel weniger Schaden nimmt die Einheit.
    pub armor: i32,
    pub speed: i32,
    /// So viel schneller lädt sie nach.
    pub reload: i32,
    pub sight: i32,
    pub range: i32,
    /// So viel kleiner ist die Streuung.
    pub accuracy: i32,
    /// Aussicht, eine anfliegende Lenkwaffe abzuschießen oder abzulenken.
    pub intercept: i32,
    /// Trefferpunkte, die eine Einheit außer Gefecht in einer Minute zurückgewinnt.
    pub repair: i32,
    /// So viel weniger Schaden richten Drohnen an ihr an.
    pub cage: i32,
}

impl Add for Bonus {
    type Output = Self;

    fn add(self, other: Self) -> Self {
        Self {
            damage: self.damage + other.damage,
            armor: self.armor + other.armor,
            speed: self.speed + other.speed,
            reload: self.reload + other.reload,
            sight: self.sight + other.sight,
            range: self.range + other.range,
            accuracy: self.accuracy + other.accuracy,
            intercept: self.intercept + other.intercept,
            repair: self.repair + other.repair,
            cage: self.cage + other.cage,
        }
    }
}

impl Bonus {
    /// Benannte Werte, die nicht 0 sind, für die Anzeige.
    pub fn entries(self) -> impl Iterator<Item = (&'static str, i32)> {
        [
            ("Schaden", self.damage),
            ("Schutz", self.armor),
            ("Tempo", self.speed),
            ("Feuergeschwindigkeit", self.reload),
            ("Sicht", self.sight),
            ("Reichweite", self.range),
            ("Treffgenauigkeit", self.accuracy),
            ("Abfangen von Lenkwaffen", self.intercept),
            ("Instandsetzung je Minute", self.repair),
            ("Schutz vor Drohnen", self.cage),
        ]
        .into_iter()
        .filter(|(_, value)| *value != 0)
    }

    pub(crate) fn is_moderate(&self) -> bool {
        self.values().iter().all(|v| (0..=100).contains(v))
    }

    fn values(&self) -> [i32; 10] {
        [
            self.damage,
            self.armor,
            self.speed,
            self.reload,
            self.sight,
            self.range,
            self.accuracy,
            self.intercept,
            self.repair,
            self.cage,
        ]
    }
}

/// Entwicklungsweg einer Nation.
#[derive(Clone, Debug)]
pub struct Path {
    pub id: String,
    pub name: String,
    pub text: String,
    pub faction: Faction,
    /// Wege, die sich mit der zweiten Stufe verschließen, als Index in [`crate::Rules::paths`].
    pub closes: Vec<usize>,
    /// Stufen in ihrer Reihenfolge, als Index in [`crate::Rules::upgrades`].
    pub steps: Vec<usize>,
}

/// Eine Stufe eines Entwicklungswegs.
#[derive(Clone, Debug)]
pub struct Upgrade {
    pub id: String,
    pub name: String,
    pub text: String,
    /// Index in [`crate::Rules::paths`].
    pub path: usize,
    /// Stufe im Weg, gezählt ab 0.
    pub step: usize,
    /// Preis in Punkten.
    pub cost: u32,
    /// Einheiten, die es erst danach gibt, als Index in [`crate::Rules::units`].
    pub unlocks: Vec<usize>,
    pub boosts: Vec<(Role, Bonus)>,
    /// Waffe eines Schlags, den der Spieler danach anfordern kann, als Index in
    /// [`crate::Rules::weapons`]. Ihre Nachladezeit ist die Pause zwischen zwei Schlägen.
    pub strike: Option<usize>,
    pub reality: Reality,
}

impl Upgrade {
    /// Legt sich ein Spieler mit dieser Stufe fest?
    pub fn commits(&self) -> bool {
        self.step >= COMMITTED
    }
}

/// Rang einer Einheit, die sich im Gefecht bewährt hat.
#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Rank {
    pub name: String,
    /// So viel müssen die zerstörten Gegner gekostet haben, in Prozent des eigenen Preises.
    pub worth: u32,
    /// Alle Zuschläge dieses Rangs, nicht zusätzlich zu denen davor.
    pub bonus: Bonus,
}

/// Liest die Ränge in aufsteigender Reihenfolge.
pub(crate) fn load_ranks(text: &str) -> Result<Vec<Rank>, DataError> {
    let ranks: Vec<Rank> = parse("ranks.ron", text)?;
    let mut last = 0;
    for rank in &ranks {
        let error = |message: &str| Err(DataError(format!("ranks.ron, {}: {message}", rank.name)));
        if rank.worth <= last {
            return error("worth muss von Rang zu Rang steigen");
        }
        if !rank.bonus.is_moderate() {
            return error("Zuschläge liegen zwischen 0 und 100 Prozent");
        }
        // Wer weiter schießt, als er sieht, braucht jemanden, der ihm Ziele zeigt.
        if rank.bonus.range > 0 {
            return error("range gibt es nicht durch Ränge");
        }
        last = rank.worth;
    }
    Ok(ranks)
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct PathFile {
    id: String,
    name: String,
    text: String,
    faction: Faction,
    #[serde(default)]
    closes: Vec<String>,
    steps: Vec<UpgradeFile>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct UpgradeFile {
    id: String,
    name: String,
    text: String,
    cost: u32,
    #[serde(default)]
    unlocks: Vec<String>,
    #[serde(default)]
    boosts: Vec<(Vec<Role>, Bonus)>,
    #[serde(default)]
    strike: Option<String>,
    reality: Reality,
}

/// Liest die Entwicklungswege und merkt an den Einheiten an, welche Stufe sie freischaltet.
pub(crate) fn load(
    text: &str,
    units: &mut [UnitType],
    weapons: &[WeaponType],
) -> Result<(Vec<Path>, Vec<Upgrade>), DataError> {
    let files: Vec<PathFile> = parse("upgrades.ron", text)?;
    let ids: Vec<(String, Faction)> = files.iter().map(|p| (p.id.clone(), p.faction)).collect();
    let closed: Vec<Vec<String>> = files.iter().map(|p| p.closes.clone()).collect();
    let (mut paths, mut upgrades) = (Vec::new(), Vec::new());
    for (index, file) in files.into_iter().enumerate() {
        let error = |message: &str| Err(DataError(format!("upgrades.ron, {}: {message}", file.id)));
        if ids[..index].iter().any(|(id, _)| *id == file.id) {
            return error("Kennung ist doppelt");
        }
        let mut closes = Vec::new();
        for id in &file.closes {
            let other = ids.iter().position(|(other, _)| other == id);
            match other {
                Some(other) if other != index && ids[other].1 == file.faction => {
                    // Sonst käme es darauf an, welchen der beiden Wege man zuerst einschlägt.
                    if !closed[other].contains(&file.id) {
                        return error(&format!("„{id}“ muss den Weg ebenfalls verschließen"));
                    }
                    closes.push(other);
                }
                _ => return error(&format!("„{id}“ ist kein anderer Weg derselben Nation")),
            }
        }
        let mut steps = Vec::new();
        for (step, file_step) in file.steps.into_iter().enumerate() {
            steps.push(upgrades.len());
            let upgrade = file_step.check(index, step, file.faction, units, weapons)?;
            if upgrades.iter().any(|u: &Upgrade| u.id == upgrade.id) {
                let message = format!("upgrades.ron, {}: Kennung ist doppelt", upgrade.id);
                return Err(DataError(message));
            }
            for unit in &upgrade.unlocks {
                units[*unit].unlocked_by = Some(upgrades.len());
            }
            upgrades.push(upgrade);
        }
        paths.push(Path {
            id: file.id,
            name: file.name,
            text: file.text,
            faction: file.faction,
            closes,
            steps,
        });
    }
    Ok((paths, upgrades))
}

impl UpgradeFile {
    fn check(
        self,
        path: usize,
        step: usize,
        faction: Faction,
        units: &[UnitType],
        weapons: &[WeaponType],
    ) -> Result<Upgrade, DataError> {
        let error = |message: String| DataError(format!("upgrades.ron, {}: {message}", self.id));
        if self.cost == 0 {
            return Err(error("cost muss größer als 0 sein".into()));
        }
        self.reality.check(&format!("upgrades.ron, {}", self.id))?;
        let mut unlocks = Vec::new();
        for id in &self.unlocks {
            let unit = units
                .iter()
                .position(|u| u.id == *id && u.faction == faction && u.unlocked_by.is_none());
            let message = || format!("„{id}“ ist keine noch freie Einheit der Nation");
            unlocks.push(unit.ok_or_else(|| error(message()))?);
        }
        let strike = match &self.strike {
            Some(id) => {
                let weapon = weapons.iter().position(|w| w.id == *id);
                Some(weapon.ok_or_else(|| error(format!("Waffe „{id}“ gibt es nicht")))?)
            }
            None => None,
        };
        let boosts: Vec<(Role, Bonus)> = self
            .boosts
            .iter()
            .flat_map(|(roles, bonus)| roles.iter().map(|role| (*role, *bonus)))
            .collect();
        for (_, bonus) in &boosts {
            if !bonus.is_moderate() {
                return Err(error("Zuschläge liegen zwischen 0 und 100 Prozent".into()));
            }
        }
        if unlocks.is_empty() && boosts.is_empty() && strike.is_none() {
            return Err(error("bewirkt nichts".into()));
        }
        // Was mehr als die eigene Sicht braucht, bekommt nur Artillerie.
        let is_artillery = |role: Role| {
            let mut own = units
                .iter()
                .filter(|u| u.faction == faction && u.role == role);
            own.all(|u| {
                u.weapon
                    .is_some_and(|w| weapons[w].flight == Flight::Ballistic)
            })
        };
        if boosts
            .iter()
            .any(|(role, b)| b.range > 0 && !is_artillery(*role))
        {
            return Err(error("range gibt es nur für Artillerie".into()));
        }
        Ok(Upgrade {
            id: self.id,
            name: self.name,
            text: self.text,
            path,
            step,
            cost: self.cost,
            unlocks,
            boosts,
            strike,
            reality: self.reality,
        })
    }
}
