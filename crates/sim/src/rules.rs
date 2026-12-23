// SPDX-License-Identifier: GPL-3.0-or-later
//! Spielregeln aus Textdateien. In den Dateien stehen nur ganze Zahlen mit Einheit im Namen;
//! hier werden sie geprüft und in Meter und Ticks umgerechnet.

use std::collections::{BTreeMap, BTreeSet};
use std::fmt;

use serde::Deserialize;
use serde::de::DeserializeOwned;

use crate::num::{Angle, Fx};
use crate::world::TICKS_PER_SECOND;

#[derive(Debug)]
pub struct DataError(pub String);

impl fmt::Display for DataError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.0)
    }
}

impl std::error::Error for DataError {}

pub(crate) fn parse<T: DeserializeOwned>(file: &str, text: &str) -> Result<T, DataError> {
    ron::from_str(text).map_err(|e| DataError(format!("{file}: {e}")))
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Deserialize)]
pub enum Faction {
    Usa,
    Europe,
    China,
    Russia,
}

impl Faction {
    pub const ALL: [Self; 4] = [Self::Usa, Self::Europe, Self::China, Self::Russia];

    pub fn name(self) -> &'static str {
        match self {
            Self::Usa => "USA",
            Self::Europe => "Europa",
            Self::China => "China",
            Self::Russia => "Russland",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Deserialize)]
pub enum Role {
    MainBattleTank,
    InfantryFightingVehicle,
}

impl Role {
    pub const ALL: [Self; 2] = [Self::MainBattleTank, Self::InfantryFightingVehicle];

    pub fn name(self) -> &'static str {
        match self {
            Self::MainBattleTank => "Kampfpanzer",
            Self::InfantryFightingVehicle => "Schützenpanzer",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Deserialize)]
pub enum DamageKind {
    /// Wuchtgeschoss aus einer Panzerkanone.
    Penetrator,
    /// Maschinenkanone mittleren Kalibers.
    Autocannon,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Deserialize)]
pub enum Armor {
    Heavy,
    Light,
}

/// Es gibt absichtlich keinen Wert für Prototypen: Was nicht bei der Truppe ist, kommt nicht
/// ins Spiel.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Deserialize)]
pub enum ServiceStatus {
    InService,
}

/// Beleg dafür, dass es die Einheit so wirklich gibt.
#[derive(Clone, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Reality {
    pub status: ServiceStatus,
    pub armament: String,
    pub source: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct UnitFile {
    id: String,
    name: String,
    faction: Faction,
    role: Role,
    armor: Armor,
    hit_points: i32,
    speed_cm_s: u32,
    acceleration_cm_s2: u32,
    turn_deg_s: u32,
    radius_cm: u32,
    weapon: String,
    reality: Reality,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct WeaponFile {
    id: String,
    name: String,
    damage: i32,
    damage_kind: DamageKind,
    range_m: u32,
    /// Größte Abweichung vom Zielpunkt bei voller Reichweite.
    scatter_cm: u32,
    projectile_speed_m_s: u32,
    turret_turn_deg_s: u32,
    reload_ms: u32,
    burst: u32,
    burst_interval_ms: u32,
}

#[derive(Clone, Debug)]
pub struct UnitType {
    pub id: String,
    pub name: String,
    pub faction: Faction,
    pub role: Role,
    pub armor: Armor,
    pub hit_points: i32,
    /// Meter pro Tick.
    pub speed: Fx,
    /// Meter pro Tick².
    pub acceleration: Fx,
    /// Drehung pro Tick in der Einheit von [`Angle`].
    pub turn: u32,
    pub radius: Fx,
    /// Index in [`Rules::weapons`].
    pub weapon: usize,
    pub reality: Reality,
}

#[derive(Clone, Debug)]
pub struct WeaponType {
    pub id: String,
    pub name: String,
    pub damage: i32,
    pub damage_kind: DamageKind,
    pub range: Fx,
    pub scatter: Fx,
    /// Meter pro Tick.
    pub projectile_speed: Fx,
    /// Drehung pro Tick in der Einheit von [`Angle`].
    pub turret_turn: u32,
    pub reload: u32,
    pub burst: u32,
    pub burst_interval: u32,
}

#[derive(Clone, Debug)]
pub struct Rules {
    pub units: Vec<UnitType>,
    pub weapons: Vec<WeaponType>,
    /// Wirkung in Prozent.
    damage: BTreeMap<(DamageKind, Armor), i32>,
}

impl Rules {
    pub fn from_ron(units: &str, weapons: &str, damage: &str) -> Result<Self, DataError> {
        let units: Vec<UnitFile> = parse("units.ron", units)?;
        let weapons: Vec<WeaponFile> = parse("weapons.ron", weapons)?;
        let damage: BTreeMap<(DamageKind, Armor), i32> = parse("damage.ron", damage)?;

        let weapons: Vec<WeaponType> = weapons
            .into_iter()
            .map(WeaponFile::check)
            .collect::<Result<_, _>>()?;
        require_unique("weapons.ron", weapons.iter().map(|w| w.id.as_str()))?;

        let units: Vec<UnitType> = units
            .into_iter()
            .map(|u| u.check(&weapons))
            .collect::<Result<_, _>>()?;
        require_unique("units.ron", units.iter().map(|u| u.id.as_str()))?;

        for weapon in &weapons {
            for unit in &units {
                if !damage.contains_key(&(weapon.damage_kind, unit.armor)) {
                    return Err(DataError(format!(
                        "damage.ron: Eintrag für {:?} gegen {:?} fehlt",
                        weapon.damage_kind, unit.armor
                    )));
                }
            }
        }
        Ok(Self {
            units,
            weapons,
            damage,
        })
    }

    pub fn damage_against(&self, weapon: &WeaponType, armor: Armor) -> i32 {
        weapon.damage * self.damage[&(weapon.damage_kind, armor)] / 100
    }

    /// Index der ersten Einheit einer Fraktion mit dieser Rolle.
    pub fn find(&self, faction: Faction, role: Role) -> Option<usize> {
        self.units
            .iter()
            .position(|u| u.faction == faction && u.role == role)
    }
}

fn require_unique<'a>(file: &str, ids: impl Iterator<Item = &'a str>) -> Result<(), DataError> {
    let mut seen = BTreeSet::new();
    for id in ids {
        if !seen.insert(id) {
            return Err(DataError(format!("{file}: Kennung „{id}“ ist doppelt")));
        }
    }
    Ok(())
}

fn require_positive(owner: &str, fields: &[(&str, i64)]) -> Result<(), DataError> {
    match fields.iter().find(|(_, value)| *value <= 0) {
        Some((field, _)) => Err(DataError(format!(
            "{owner}: {field} muss größer als 0 sein"
        ))),
        None => Ok(()),
    }
}

fn metres_from_cm(cm: u32) -> Fx {
    Fx::from_num(cm) / 100
}

fn ticks_from_ms(ms: u32) -> u32 {
    (ms * TICKS_PER_SECOND).div_ceil(1000)
}

fn turn_per_tick(degrees_per_second: u32) -> u32 {
    Angle::from_degrees(degrees_per_second).0 / TICKS_PER_SECOND
}

impl WeaponFile {
    fn check(self) -> Result<WeaponType, DataError> {
        require_positive(
            &format!("weapons.ron, {}", self.id),
            &[
                ("damage", self.damage.into()),
                ("range_m", self.range_m.into()),
                ("projectile_speed_m_s", self.projectile_speed_m_s.into()),
                ("turret_turn_deg_s", self.turret_turn_deg_s.into()),
                ("reload_ms", self.reload_ms.into()),
                ("burst", self.burst.into()),
            ],
        )?;
        Ok(WeaponType {
            id: self.id,
            name: self.name,
            damage: self.damage,
            damage_kind: self.damage_kind,
            range: Fx::from_num(self.range_m),
            scatter: metres_from_cm(self.scatter_cm),
            projectile_speed: Fx::from_num(self.projectile_speed_m_s)
                / Fx::from_num(TICKS_PER_SECOND),
            turret_turn: turn_per_tick(self.turret_turn_deg_s),
            reload: ticks_from_ms(self.reload_ms),
            burst: self.burst,
            burst_interval: ticks_from_ms(self.burst_interval_ms),
        })
    }
}

impl UnitFile {
    fn check(self, weapons: &[WeaponType]) -> Result<UnitType, DataError> {
        let owner = format!("units.ron, {}", self.id);
        require_positive(
            &owner,
            &[
                ("hit_points", self.hit_points.into()),
                ("speed_cm_s", self.speed_cm_s.into()),
                ("acceleration_cm_s2", self.acceleration_cm_s2.into()),
                ("turn_deg_s", self.turn_deg_s.into()),
                ("radius_cm", self.radius_cm.into()),
            ],
        )?;
        // Die Wegfindung hält genau eine Zelle Abstand zu Hindernissen.
        if self.radius_cm > crate::map::CELL_SIZE as u32 * 100 {
            return Err(DataError(format!(
                "{owner}: radius_cm ist größer als eine Zelle"
            )));
        }
        if self.reality.armament.trim().is_empty() || !self.reality.source.starts_with("https://") {
            return Err(DataError(format!(
                "{owner}: Bewaffnung und Quelle müssen belegt sein"
            )));
        }
        let weapon = weapons
            .iter()
            .position(|w| w.id == self.weapon)
            .ok_or_else(|| DataError(format!("{owner}: Waffe „{}“ gibt es nicht", self.weapon)))?;
        let ticks = Fx::from_num(TICKS_PER_SECOND);
        Ok(UnitType {
            id: self.id,
            name: self.name,
            faction: self.faction,
            role: self.role,
            armor: self.armor,
            hit_points: self.hit_points,
            speed: metres_from_cm(self.speed_cm_s) / ticks,
            acceleration: metres_from_cm(self.acceleration_cm_s2) / ticks / ticks,
            turn: turn_per_tick(self.turn_deg_s),
            radius: metres_from_cm(self.radius_cm),
            weapon,
            reality: self.reality,
        })
    }
}
