// SPDX-License-Identifier: GPL-3.0-or-later
//! Spielregeln aus Textdateien. In den Dateien stehen nur ganze Zahlen mit Einheit im Namen;
//! hier werden sie geprüft und in Meter und Ticks umgerechnet.

use std::collections::{BTreeMap, BTreeSet};
use std::fmt;
use std::hash::{Hash, Hasher};

use ron::extensions::Extensions;
use serde::de::DeserializeOwned;
use serde::{Deserialize, Serialize};

use crate::bulk::Profile;
use crate::ground::{self, Footing, Ground};
use crate::hash::StateHasher;
use crate::map::{CELL_SIZE, Costs, Gait, Terrain, Wall};
use crate::num::{Angle, Fx};
use crate::projects::{self, Project};
use crate::upgrades::{self, Path, Rank, Upgrade};
use crate::world::{FIELD_SIZE, PADS, STANDS, TICKS_PER_SECOND};

#[derive(Debug)]
pub struct DataError(pub String);

impl fmt::Display for DataError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.0)
    }
}

impl std::error::Error for DataError {}

pub(crate) fn parse<T: DeserializeOwned>(file: &str, text: &str) -> Result<T, DataError> {
    // Damit lassen sich optionale Felder ohne `Some(…)` schreiben.
    let options = ron::Options::default().with_default_extension(Extensions::IMPLICIT_SOME);
    options
        .from_str(text)
        .map_err(|e| DataError(format!("{file}: {e}")))
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Deserialize, Serialize)]
pub enum Faction {
    Usa,
    Europe,
    China,
    Russia,
    Ukraine,
}

impl Faction {
    pub const ALL: [Self; 5] = [
        Self::Usa,
        Self::Europe,
        Self::China,
        Self::Russia,
        Self::Ukraine,
    ];

    pub fn name(self) -> &'static str {
        match self {
            Self::Usa => "USA",
            Self::Europe => "Europa",
            Self::China => "China",
            Self::Russia => "Russland",
            Self::Ukraine => "Ukraine",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Deserialize, Serialize)]
pub enum Role {
    /// Errichtet und repariert Gebäude.
    Engineer,
    /// Holt Kisten aus den Nachschublagern.
    SupplyTruck,
    MainBattleTank,
    InfantryFightingVehicle,
    /// Sieht weit und ist im Stand schwer zu entdecken.
    ScoutVehicle,
    /// Panzerhaubitze: schießt weiter, als sie sieht.
    Artillery,
    /// Bekämpft nur Luftziele.
    AirDefence,
    /// Ortet feuernde Geschütze.
    CounterBatteryRadar,
    /// Unterbricht im Umkreis den Funk fremder Drohnen und verrät dabei seinen Standort.
    Jammer,
    Infantry,
    AntiTankTeam,
    /// Zwei Soldaten mit einer kleinen Aufklärungsdrohne.
    DroneTeam,
    /// Zwei Soldaten, die kleine Angriffsdrohnen ins Ziel steuern.
    AttackDroneTeam,
    AttackHelicopter,
    /// Unbewaffnet, sieht aber sehr weit.
    ReconDrone,
    /// Große Drohne mit Lenkwaffen, die lange über dem Gefecht bleibt.
    CombatDrone,
    /// Bekämpft andere Flugzeuge und Hubschrauber, startet und landet auf einem Fliegerhorst.
    Fighter,
    /// Greift Ziele am Boden an, startet und landet auf einem Fliegerhorst.
    StrikeAircraft,
    /// Transportflugzeug, das Nachschub abwirft. Niemand kann es lenken.
    CargoPlane,
}

impl Role {
    /// Hält das Feld nicht: Wer nur noch solche hat, ist geschlagen, und niemand marschiert ihretwegen los.
    pub fn is_guest(self) -> bool {
        matches!(self, Self::ReconDrone | Self::CargoPlane)
    }

    pub const ALL: [Self; 19] = [
        Self::Engineer,
        Self::SupplyTruck,
        Self::MainBattleTank,
        Self::InfantryFightingVehicle,
        Self::ScoutVehicle,
        Self::Artillery,
        Self::AirDefence,
        Self::CounterBatteryRadar,
        Self::Jammer,
        Self::Infantry,
        Self::AntiTankTeam,
        Self::DroneTeam,
        Self::AttackDroneTeam,
        Self::AttackHelicopter,
        Self::ReconDrone,
        Self::CombatDrone,
        Self::Fighter,
        Self::StrikeAircraft,
        Self::CargoPlane,
    ];

    /// Muss nicht jede Nation von Anfang an haben.
    pub fn is_optional(self) -> bool {
        self == Self::CombatDrone
    }

    pub fn name(self) -> &'static str {
        match self {
            Self::Engineer => "Pionierfahrzeug",
            Self::SupplyTruck => "Transporter",
            Self::MainBattleTank => "Kampfpanzer",
            Self::InfantryFightingVehicle => "Schützenpanzer",
            Self::ScoutVehicle => "Spähwagen",
            Self::Artillery => "Panzerhaubitze",
            Self::AirDefence => "Flugabwehr",
            Self::CounterBatteryRadar => "Artillerieradar",
            Self::Jammer => "Störsender",
            Self::Infantry => "Schützengruppe",
            Self::AntiTankTeam => "Panzerabwehrtrupp",
            Self::DroneTeam => "Drohnentrupp",
            Self::AttackDroneTeam => "Angriffsdrohnentrupp",
            Self::AttackHelicopter => "Kampfhubschrauber",
            Self::ReconDrone => "Aufklärungsdrohne",
            Self::CombatDrone => "Kampfdrohne",
            Self::Fighter => "Jagdflugzeug",
            Self::StrikeAircraft => "Jagdbomber",
            Self::CargoPlane => "Transportflugzeug",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Deserialize)]
pub enum DamageKind {
    /// Wuchtgeschoss aus einer Panzerkanone.
    Penetrator,
    /// Maschinenkanone mittleren Kalibers.
    Autocannon,
    /// Gewehre und Maschinengewehre.
    SmallArms,
    /// Hohlladung einer Panzerabwehrlenkwaffe.
    ShapedCharge,
    /// Sprenggranate der Artillerie.
    HighExplosive,
    /// Bombe oder schwere Lenkwaffe eines Flugzeugs: gegen Panzer stärker, gegen Gebäude schwächer als
    /// eine Granate.
    Bomb,
    /// Flugabwehrrakete oder Flugabwehrkanone.
    AntiAir,
}

/// Wie ein Geschoss fliegt.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Deserialize)]
pub enum Flight {
    /// Geradeaus dorthin, wo das Ziel beim Einschlag vermutlich ist.
    #[default]
    Direct,
    /// Folgt seinem Ziel.
    Guided,
    /// Im hohen Bogen, auch auf Ziele, die nur andere sehen.
    Ballistic,
    /// Bombe, die aus einem Flugzeug fällt oder gleitet.
    Falling,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Deserialize)]
pub enum Targets {
    #[default]
    Ground,
    Air,
    Any,
}

/// Womit sich eine Einheit fortbewegt.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Deserialize)]
pub enum Mobility {
    Tracked,
    Wheeled,
    Foot,
    /// Fliegt über alles hinweg.
    Air,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Deserialize)]
pub enum Armor {
    Heavy,
    Light,
    /// Ungepanzert, zum Beispiel Lastwagen.
    None,
    Infantry,
    Aircraft,
    Building,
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

impl Reality {
    pub(crate) fn check(&self, owner: &str) -> Result<(), DataError> {
        if self.armament.trim().is_empty() || !self.source.starts_with("https://") {
            return Err(DataError(format!(
                "{owner}: Bewaffnung und Quelle müssen belegt sein"
            )));
        }
        Ok(())
    }
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct UnitFile {
    id: String,
    name: String,
    faction: Faction,
    role: Role,
    armor: Armor,
    mobility: Mobility,
    hit_points: i32,
    speed_cm_s: u32,
    acceleration_cm_s2: u32,
    turn_deg_s: u32,
    radius_cm: u32,
    sight_m: u32,
    /// So weit reicht der Blick mit einer Drohne. Ohne Funkverbindung bleibt es bei `sight_m`.
    #[serde(default)]
    drone_sight_m: u32,
    #[serde(default)]
    lies_low: bool,
    #[serde(default)]
    radar_m: u32,
    #[serde(default)]
    jamming_m: u32,
    cost: u32,
    build_s: u32,
    /// Fehlt bei unbewaffneten Fahrzeugen.
    #[serde(default)]
    weapon: Option<String>,
    /// Kisten, die ein Transporter fasst.
    #[serde(default)]
    cargo: u32,
    #[serde(default)]
    seats: u32,
    #[serde(default)]
    has_smoke: bool,
    #[serde(default)]
    sortie: Option<SortieFile>,
    #[serde(default)]
    drones: Option<DronesFile>,
    reality: Reality,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct DronesFile {
    count: u32,
    assembly_s: u32,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct SortieFile {
    payload: u32,
    endurance_s: u32,
    rearm_s: u32,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct StructureFile {
    id: String,
    name: String,
    group: StructureGroup,
    /// Breite und Tiefe in Zellen.
    size: (i32, i32),
    hit_points: i32,
    sight_m: u32,
    cost: u32,
    build_s: u32,
    /// Erzeugter Strom, negativ beim Verbrauch.
    #[serde(default)]
    power: i32,
    #[serde(default)]
    requires: Option<String>,
    #[serde(default)]
    produces: Vec<Role>,
    #[serde(default)]
    comes_with: Option<Role>,
    #[serde(default)]
    takes_supplies: bool,
    /// Rolle, deren Waffe auf dem Gebäude steht.
    #[serde(default)]
    armament: Option<Role>,
    #[serde(default)]
    well: Option<WellType>,
    #[serde(default)]
    form: Form,
    #[serde(default)]
    garrison: u32,
    /// Hohe und flache Zellen. Ohne Angabe ist ein Gebäude überall hoch, alles andere flach.
    #[serde(default)]
    bulk: Option<Vec<String>>,
    #[serde(default)]
    decoy: Option<Role>,
    #[serde(default)]
    mines: Option<MinesFile>,
    #[serde(default)]
    airdrop: Option<AirdropFile>,
    #[serde(default)]
    care: Option<CareFile>,
    #[serde(default)]
    stands: u32,
    #[serde(default)]
    pads: u32,
    #[serde(default)]
    annexes: Vec<AnnexFile>,
    #[serde(default)]
    is_research_centre: bool,
    #[serde(default)]
    limit: Option<u32>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct CareFile {
    patients: Patients,
    /// Entfällt, wenn sie dafür landen müssen.
    #[serde(default)]
    radius_m: u32,
    percent_per_min: i32,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct AnnexFile {
    id: String,
    name: String,
    cost: u32,
    build_s: u32,
    #[serde(default)]
    power: i32,
    #[serde(default)]
    care: Option<CareFile>,
    #[serde(default)]
    perks: Perks,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct MinesFile {
    count: u32,
    types: BTreeMap<Faction, MineFile>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct MineFile {
    weapon: String,
    /// Beleg, dass es die Mine so gibt
    source: String,
}

impl MinesFile {
    fn check(self, owner: &str, weapons: &[WeaponType]) -> Result<MineType, DataError> {
        let mut mines = MineType {
            weapons: [0; Faction::ALL.len()],
            count: self.count,
        };
        for (slot, faction) in mines.weapons.iter_mut().zip(Faction::ALL) {
            let mine = self.types.get(&faction);
            let mine = mine.filter(|m| m.source.starts_with("https://"));
            let weapon = mine.and_then(|m| weapons.iter().position(|w| w.id == m.weapon));
            *slot = weapon.filter(|_| self.count > 0).ok_or_else(|| {
                DataError(format!(
                    "{owner}: keine belegte Mine für {}",
                    faction.name()
                ))
            })?;
        }
        Ok(mines)
    }
}

/// Nachschub, der in festem Takt kommt
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct AirdropFile {
    supplies: u32,
    every_s: u32,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct LandmarkFile {
    id: String,
    name: String,
    symbol: char,
    size: (i32, i32),
    #[serde(default)]
    bulk: Option<Vec<String>>,
    sight_m: u32,
    #[serde(default)]
    air_watch_m: u32,
    #[serde(default)]
    care: Option<CareFile>,
    #[serde(default)]
    delivery: Option<AirdropFile>,
    #[serde(default)]
    hit_points: i32,
    #[serde(default)]
    cost: u32,
    #[serde(default)]
    build_s: u32,
    #[serde(default)]
    fire: Option<FireFile>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct FireFile {
    radius_m: u32,
    burns_s: u32,
    percent_per_min: u32,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct HouseFile {
    id: String,
    name: String,
    symbol: char,
    hit_points: i32,
    #[serde(default)]
    garrison: u32,
    #[serde(default)]
    thin: bool,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct WeaponFile {
    id: String,
    name: String,
    damage: i32,
    damage_kind: DamageKind,
    #[serde(default)]
    targets: Targets,
    #[serde(default)]
    flight: Flight,
    range_m: u32,
    /// Näher heran trifft die Waffe nicht.
    #[serde(default)]
    min_range_m: u32,
    /// Umkreis, in dem ein Einschlag wirkt. 0 trifft nur ein Ziel.
    #[serde(default)]
    splash_cm: u32,
    /// Größte Abweichung vom Zielpunkt bei voller Reichweite.
    scatter_cm: u32,
    projectile_speed_m_s: u32,
    turret_turn_deg_s: u32,
    reload_ms: u32,
    burst: u32,
    burst_interval_ms: u32,
    /// Aussicht einer Flugabwehr in Prozent, das Geschoss mit einem Versuch abzuschießen.
    #[serde(default)]
    interception: u32,
    /// Ferngelenkt, deshalb durch Störsender abzulenken.
    #[serde(default)]
    is_drone: bool,
    /// Aussicht in Prozent, dass Täuschkörper eine Flugabwehrrakete ablenken
    #[serde(default)]
    lure: u32,
}

#[derive(Clone, Debug)]
pub struct UnitType {
    pub id: String,
    pub name: String,
    pub faction: Faction,
    pub role: Role,
    pub armor: Armor,
    pub mobility: Mobility,
    pub hit_points: i32,
    /// Meter pro Tick.
    pub speed: Fx,
    /// Meter pro Tick².
    pub acceleration: Fx,
    /// Drehung pro Tick in der Einheit von [`Angle`].
    pub turn: u32,
    pub radius: Fx,
    /// Sichtweite in Zellen.
    pub sight: i32,
    /// Sichtweite einer Drohne in Zellen, 0 ohne Drohne.
    pub drone_sight: i32,
    /// Im Stand nur aus der Nähe zu entdecken, solange sie nicht schießt.
    pub lies_low: bool,
    /// In diesem Umkreis ortet sie im Stand feuernde Geschütze, 0 heißt gar nicht.
    pub radar: Fx,
    /// In diesem Umkreis stört sie im Stand fremde Drohnen, 0 heißt gar nicht.
    pub jamming: Fx,
    pub cost: u32,
    pub build_ticks: u32,
    /// Index in [`Rules::weapons`].
    pub weapon: Option<usize>,
    /// Kisten, die das Fahrzeug fasst. Nur bei Transportern größer als 0.
    pub cargo: u32,
    /// So viele Trupps fahren mit.
    pub seats: u32,
    /// Trägt sie Nebelwerfer?
    pub has_smoke: bool,
    /// Nur bei Flugzeugen, die einen Fliegerhorst brauchen.
    pub sortie: Option<Sortie>,
    /// Nur bei Trupps, die mit Drohnen angreifen. Ihre Waffe ist dann eine davon.
    pub drones: Option<DroneKit>,
    /// Index der Stufe in [`Rules::upgrades`], ohne die es die Einheit nicht gibt.
    pub unlocked_by: Option<usize>,
    /// Vor- und Nachteile je Gelände, siehe [`UnitType::footing`].
    pub(crate) footings: [Footing; Terrain::COUNT],
    /// Danach sucht sich die Einheit ihren Weg.
    pub costs: Costs,
    pub reality: Reality,
}

/// Was ein Flugzeug auf einem Einsatz leistet, bevor es zurückkehren muss.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Sortie {
    /// So oft kann es schießen oder werfen.
    pub payload: u32,
    /// Höchstens so viele Ticks bleibt es in der Luft.
    pub endurance: u32,
    /// So viele Ticks dauert es am Boden, bis es wieder voll beladen ist.
    pub rearm: u32,
}

/// Angriffsdrohnen, die ein Trupp mitführt.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct DroneKit {
    /// Höchstens so viele hat er startklar.
    pub count: u32,
    /// So viele Ticks braucht er im Stand für die nächste.
    pub assembly: u32,
}

impl UnitType {
    pub fn flies(&self) -> bool {
        self.mobility == Mobility::Air
    }

    /// Flugzeug, das nur von einem Fliegerhorst aus kämpft?
    pub fn is_jet(&self) -> bool {
        self.sortie.is_some()
    }

    /// Landet auf dem Heeresflugplatz. Kleine Aufklärungsdrohnen fängt der Trupp mit der Hand oder im Netz.
    pub fn needs_pad(&self) -> bool {
        matches!(self.role, Role::AttackHelicopter | Role::CombatDrone)
    }

    /// Kann nicht auf der Stelle schweben und braucht zum Landen einen Anflug.
    pub fn glides(&self) -> bool {
        self.role == Role::CombatDrone
    }

    pub fn gait(&self) -> Gait {
        match self.mobility {
            Mobility::Foot => Gait::Walking,
            Mobility::Tracked => Gait::Crushing,
            Mobility::Wheeled | Mobility::Air => Gait::Driving,
        }
    }
}

/// Gebäude. Alle Fraktionen bauen dieselben, was darin entsteht, hängt von der Fraktion ab.
#[derive(Clone, Debug)]
pub struct StructureType {
    pub id: String,
    pub name: String,
    pub group: StructureGroup,
    /// Breite und Tiefe in Zellen.
    pub size: (i32, i32),
    pub hit_points: i32,
    /// Sichtweite in Zellen, gemessen ab der Mitte.
    pub sight: i32,
    pub cost: u32,
    pub build_ticks: u32,
    /// Erzeugter Strom, negativ beim Verbrauch.
    pub power: i32,
    /// Index des Gebäudes, das vorher fertig sein muss.
    pub requires: Option<usize>,
    pub produces: Vec<Role>,
    /// Fahrzeug, das es zur Fertigstellung gratis dazugibt.
    pub comes_with: Option<Role>,
    /// Transporter liefern hier ihre Kisten ab.
    pub takes_supplies: bool,
    /// Auf dem Gebäude steht die Waffe, die in der Fraktion diese Rolle führt. Braucht es Strom,
    /// schweigt sie bei Strommangel.
    pub armament: Option<Role>,
    /// Steht nur auf einem Ölfeld und fördert.
    pub well: Option<WellType>,
    pub form: Form,
    /// So viele Trupps können es besetzen und daraus schießen.
    pub garrison: u32,
    /// Wo es so hoch ist, dass es Schüsse aufhält
    pub bulk: Profile,
    /// Diese Rolle täuscht eine Attrappe vor.
    pub decoy: Option<Role>,
    pub mines: Option<MineType>,
    /// Hier werfen Transportflugzeuge Nachschub ab.
    pub airdrop: Option<Airdrop>,
    /// Wen es in seiner Nähe instand setzt oder behandelt.
    pub care: Option<Care>,
    /// Stellplätze für Flugzeuge. Mehr kann es nicht versorgen und auch nicht bauen.
    pub stands: u32,
    /// Landeplätze für Hubschrauber und größere Drohnen
    pub pads: u32,
    /// Ausbauten, von denen der Spieler einen dazukaufen kann.
    pub annexes: Vec<Annex>,
    /// Ohne so ein Gebäude bleibt es bei der ersten Stufe jedes Entwicklungswegs.
    pub is_research_centre: bool,
    /// So viele darf ein Spieler gleichzeitig haben.
    pub limit: Option<u32>,
}

/// Womit ein Gebäude im Baumenü zusammensteht.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Deserialize)]
pub enum StructureGroup {
    Economy,
    Military,
    Fortification,
}

/// Wie ein Bauwerk in der Landschaft steht.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash, Deserialize, Serialize)]
pub enum Form {
    /// Richtiges Gebäude. Wer keines mehr hat, verliert.
    #[default]
    Building,
    /// Stück einer Pipeline. Nur [`Command::Pipeline`] legt es an.
    ///
    /// [`Command::Pipeline`]: crate::Command::Pipeline
    Pipeline,
    /// Stück eines Schützengrabens. Er deckt und tarnt jeden Trupp darin, auch einen fremden.
    Trench,
    /// Hält Fahrzeuge auf, Trupps gehen hindurch.
    Barrier,
    /// Vergräbt sich im Boden. Fremde Fahrzeuge lösen Minen aus.
    Minefield,
    /// Wird, sobald sie steht, zu einer Einheit, die nur so aussieht.
    Decoy,
    /// Schneise im Wald: Rodung, ohne dass danach etwas gebaut wird
    Clearing,
}

impl Form {
    pub fn is_building(self) -> bool {
        self == Self::Building
    }

    /// Kommen Fahrzeuge darüber hinweg?
    pub fn lies_flat(self) -> bool {
        matches!(
            self,
            Self::Pipeline | Self::Trench | Self::Minefield | Self::Decoy | Self::Clearing
        )
    }

    /// Kann man es angreifen? Minen trifft nur, was in der Nähe hochgeht.
    pub fn is_target(self) -> bool {
        !matches!(self, Self::Trench | Self::Minefield | Self::Clearing)
    }

    /// Zieht man es als Linie über die Karte?
    pub fn is_line(self) -> bool {
        matches!(self, Self::Trench | Self::Barrier | Self::Clearing)
    }
}

/// Wem Werkstatt, Lazarett und Heeresflugplatz helfen.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Deserialize)]
pub enum Patients {
    /// Alles, was fährt
    Vehicles,
    Squads,
    /// Hubschrauber und größere Drohnen, sobald sie auf einem Landeplatz stehen
    Aircraft,
}

impl Patients {
    pub fn include(self, unit: &UnitType) -> bool {
        match self {
            Self::Vehicles => !unit.flies() && unit.mobility != Mobility::Foot,
            Self::Squads => unit.mobility == Mobility::Foot,
            Self::Aircraft => unit.needs_pad(),
        }
    }
}

/// Hilfe für eigene Einheiten in der Nähe eines Gebäudes.
#[derive(Clone, Copy, Debug)]
pub struct Care {
    pub patients: Patients,
    /// Umkreis in Metern, gemessen ab dem Rand des Gebäudes, 0 für [`Patients::Aircraft`].
    pub radius: Fx,
    /// Trefferpunkte in Prozent, die eine Einheit in einer Minute zurückgewinnt.
    pub repair: i32,
}

/// So viele Einheiten baut ein Gebäude höchstens zugleich.
pub const LINES: usize = 2;

/// Ausbau eines Gebäudes. Er entsteht von selbst, ohne Pionier.
#[derive(Clone, Debug)]
pub struct Annex {
    pub id: String,
    pub name: String,
    pub cost: u32,
    pub build_ticks: u32,
    /// Erzeugter Strom, negativ beim Verbrauch.
    pub power: i32,
    pub care: Option<Care>,
    pub perks: Perks,
}

/// Was ein Ausbau außer Strom und Pflege bringt. 0 heißt: nichts.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Deserialize)]
#[serde(default, deny_unknown_fields)]
pub struct Perks {
    /// So viele Einheiten entstehen zusätzlich zur gleichen Zeit.
    pub lines: usize,
    /// Fahrzeuge, die hier entstehen, nehmen so viel Prozent weniger Schaden.
    pub plating: i32,
    /// Trupps, die hier ausgebildet werden, beginnen mit diesem Rang.
    pub rank: usize,
    /// Stellungen, Werkstätten und Ausbauten arbeiten auch bei Strommangel.
    pub backup: bool,
    /// Transporter liefern hier so viel Prozent mehr ab und sind doppelt so schnell entladen.
    pub haul: i32,
    /// Das Gebäude nimmt so viel Prozent weniger Schaden.
    pub hardening: i32,
    /// Sichtweite des Gebäudes
    pub sight_m: u32,
    /// In diesem Umkreis bleibt kein fremdes Fluggerät verborgen.
    pub air_watch_m: u32,
    /// Schläge laden so viel Prozent schneller nach.
    pub strike_haste: i32,
    /// Maschinen am Boden nehmen so viel Prozent weniger Schaden und überstehen angeschlagen, wenn der
    /// Platz zerstört wird.
    pub cover: i32,
    /// Maschinen am Boden sind so viel Prozent schneller beladen und instand gesetzt.
    pub service: i32,
}

/// Förderung eines Ölturms in Nachschub je Minute.
#[derive(Clone, Copy, Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct WellType {
    pub income_per_min: u32,
    /// Mit Pipeline.
    pub piped_per_min: u32,
}

/// Inhalt eines Minenfelds.
#[derive(Clone, Copy, Debug)]
pub struct MineType {
    /// Je Fraktion ein Index in [`Rules::weapons`]
    weapons: [usize; Faction::ALL.len()],
    pub count: u32,
}

impl MineType {
    pub fn weapon_of(&self, faction: Faction) -> usize {
        self.weapons[faction as usize]
    }
}

#[derive(Clone, Copy, Debug)]
pub struct Airdrop {
    pub supplies: u32,
    /// Ticks zwischen zwei Flügen.
    pub interval: u32,
}

/// Ziviles Gebäude auf der Karte, das Trupps besetzen.
#[derive(Clone, Debug)]
pub struct LandmarkType {
    pub id: String,
    pub name: String,
    /// Buchstabe auf der Karte
    pub symbol: char,
    /// Breite und Tiefe in Zellen.
    pub size: (i32, i32),
    /// Wo es so hoch ist, dass es Schüsse aufhält
    pub bulk: Profile,
    /// Sichtweite in Zellen.
    pub sight: i32,
    /// In diesem Umkreis bleibt kein fremdes Fluggerät verborgen.
    pub air_watch: Fx,
    pub care: Option<Care>,
    pub delivery: Option<Delivery>,
    /// 0, wenn es niemand zerstören kann
    pub hit_points: i32,
    /// Was der Wiederaufbau kostet und wie lange ein Pionier dafür braucht, in Ticks
    pub cost: u32,
    pub build_ticks: u32,
    /// So brennt die Ruine.
    pub fire: Option<Fire>,
}

/// Brand, der alles beschädigt, was danebensteht
#[derive(Clone, Copy, Debug)]
pub struct Fire {
    /// Abstand vom Rand der Ruine
    pub radius: Fx,
    pub ticks: u32,
    /// Schaden in Prozent der vollen Trefferpunkte je Minute
    pub damage: i32,
}

/// Haus in einer Ortschaft
#[derive(Clone, Debug)]
pub struct HouseType {
    pub id: String,
    pub name: String,
    /// Zeichen auf der Karte
    pub symbol: char,
    pub hit_points: i32,
    /// So viele Trupps finden darin Platz.
    pub garrison: u32,
    /// Brechen Kettenfahrzeuge hindurch?
    pub wall: Wall,
}

/// Nachschub, der regelmäßig eintrifft.
#[derive(Clone, Copy, Debug)]
pub struct Delivery {
    pub supplies: u32,
    /// Ticks zwischen zwei Lieferungen.
    pub interval: u32,
}

#[derive(Clone, Debug)]
pub struct WeaponType {
    pub id: String,
    pub name: String,
    pub damage: i32,
    pub damage_kind: DamageKind,
    pub targets: Targets,
    pub flight: Flight,
    pub range: Fx,
    pub min_range: Fx,
    /// Umkreis der Wirkung, 0 trifft nur ein Ziel.
    pub splash: Fx,
    pub scatter: Fx,
    /// Meter pro Tick.
    pub projectile_speed: Fx,
    /// Drehung pro Tick in der Einheit von [`Angle`].
    pub turret_turn: u32,
    pub reload: u32,
    pub burst: u32,
    pub burst_interval: u32,
    /// Aussicht einer Flugabwehr in Prozent, das Geschoss mit einem Versuch abzuschießen.
    pub interception: u32,
    /// Ferngelenkt, deshalb durch Störsender abzulenken.
    pub is_drone: bool,
    /// Aussicht in Prozent, dass Täuschkörper sie von ihrem Ziel ablenken. Wärmesucher folgen einer
    /// Fackel leicht, Kommandolenkung kaum. 0 heißt: Sie folgt keinem Ziel in der Luft.
    pub lure: u32,
}

impl WeaponType {
    /// Kann die Waffe ein Ziel am Boden oder in der Luft bekämpfen?
    pub fn can_hit(&self, airborne: bool) -> bool {
        match self.targets {
            Targets::Any => true,
            Targets::Air => airborne,
            Targets::Ground => !airborne,
        }
    }

    /// Fliegt ihr Geschoss dicht über dem Boden, sodass Häuser und Felsen im Weg sind? Von Drohnen
    /// und allem, was im Bogen fliegt, sieht das Hindernis nur die Unterseite.
    pub fn flies_flat(&self) -> bool {
        matches!(self.flight, Flight::Direct | Flight::Guided) && !self.is_drone
    }
}

/// Inhalt der Regeldateien.
#[derive(Clone, Copy, Debug)]
pub struct RuleFiles<'a> {
    pub units: &'a str,
    pub weapons: &'a str,
    pub damage: &'a str,
    pub structures: &'a str,
    pub upgrades: &'a str,
    pub terrain: &'a str,
    pub ranks: &'a str,
    pub landmarks: &'a str,
    pub houses: &'a str,
    pub projects: &'a str,
}

#[derive(Clone, Debug, Default)]
pub struct Rules {
    /// Prüfsumme über alle Regeldateien. Spielstände passen nur zu den Regeln, mit denen sie entstanden.
    pub checksum: u64,
    pub units: Vec<UnitType>,
    pub structures: Vec<StructureType>,
    pub weapons: Vec<WeaponType>,
    pub paths: Vec<Path>,
    pub upgrades: Vec<Upgrade>,
    /// Gelände, das sich von offenem Boden unterscheidet.
    pub grounds: Vec<Ground>,
    /// Ränge in aufsteigender Reihenfolge.
    pub ranks: Vec<Rank>,
    pub landmarks: Vec<LandmarkType>,
    pub houses: Vec<HouseType>,
    /// Forschung, die Gebäude gegen Nachschub betreiben.
    pub projects: Vec<Project>,
    /// Wirkung in Prozent.
    damage: BTreeMap<(DamageKind, Armor), i32>,
}

impl Rules {
    pub fn from_ron(files: &RuleFiles) -> Result<Self, DataError> {
        let units: Vec<UnitFile> = parse("units.ron", files.units)?;
        let weapons: Vec<WeaponFile> = parse("weapons.ron", files.weapons)?;
        let damage: BTreeMap<(DamageKind, Armor), i32> = parse("damage.ron", files.damage)?;
        let structures: Vec<StructureFile> = parse("structures.ron", files.structures)?;

        let weapons: Vec<WeaponType> = weapons
            .into_iter()
            .map(WeaponFile::check)
            .collect::<Result<_, _>>()?;
        require_unique("weapons.ron", weapons.iter().map(|w| w.id.as_str()))?;

        let mut units: Vec<UnitType> = units
            .into_iter()
            .map(|u| u.check(&weapons))
            .collect::<Result<_, _>>()?;
        require_unique("units.ron", units.iter().map(|u| u.id.as_str()))?;
        let (paths, upgrades) = upgrades::load(files.upgrades, &mut units, &weapons)?;
        let grounds = ground::load(files.terrain, &mut units)?;

        for weapon in &weapons {
            for armor in units.iter().map(|u| u.armor).chain([Armor::Building]) {
                if weapon.can_hit(armor == Armor::Aircraft)
                    && !damage.contains_key(&(weapon.damage_kind, armor))
                {
                    return Err(DataError(format!(
                        "damage.ron: Eintrag für {:?} gegen {armor:?} fehlt",
                        weapon.damage_kind
                    )));
                }
            }
        }

        let ids: Vec<String> = structures.iter().map(|s| s.id.clone()).collect();
        require_unique("structures.ron", ids.iter().map(String::as_str))?;
        let structures: Vec<StructureType> = structures
            .into_iter()
            .map(|s| s.check(&ids, &weapons))
            .collect::<Result<_, _>>()?;

        let landmarks: Vec<LandmarkFile> = parse("landmarks.ron", files.landmarks)?;
        let landmarks: Vec<LandmarkType> = landmarks
            .into_iter()
            .map(LandmarkFile::check)
            .collect::<Result<_, _>>()?;
        require_unique("landmarks.ron", landmarks.iter().map(|l| l.id.as_str()))?;

        let houses: Vec<HouseFile> = parse("houses.ron", files.houses)?;
        let houses: Vec<HouseType> = houses
            .into_iter()
            .map(HouseFile::check)
            .collect::<Result<_, _>>()?;
        require_unique("houses.ron", houses.iter().map(|h| h.id.as_str()))?;

        let texts = [
            files.units,
            files.weapons,
            files.damage,
            files.structures,
            files.upgrades,
            files.terrain,
            files.ranks,
            files.landmarks,
            files.houses,
            files.projects,
        ];
        let mut checksum = StateHasher::default();
        texts.hash(&mut checksum);
        let rules = Self {
            checksum: checksum.finish(),
            projects: projects::load(files.projects, &structures)?,
            units,
            structures,
            weapons,
            paths,
            upgrades,
            grounds,
            ranks: upgrades::load_ranks(files.ranks)?,
            landmarks,
            houses,
            damage,
        };
        for structure in &rules.structures {
            let roles = structure.produces.iter().chain(&structure.comes_with);
            for role in roles.filter(|r| !r.is_optional()) {
                for faction in Faction::ALL {
                    let unit = &rules.units[rules.require(faction, *role)?];
                    if unit.unlocked_by.is_some() {
                        let (id, faction) = (&unit.id, faction.name());
                        let message = format!("upgrades.ron: {id} braucht {faction} von Anfang an");
                        return Err(DataError(message));
                    }
                }
            }
            for (faction, role) in Faction::ALL.into_iter().zip([structure.decoy; 5]) {
                if let Some(role) = role {
                    rules.require(faction, role)?;
                }
            }
            for faction in Faction::ALL
                .into_iter()
                .filter(|_| structure.airdrop.is_some())
            {
                rules.require(faction, Role::CargoPlane)?;
            }
            for faction in Faction::ALL
                .into_iter()
                .filter(|_| structure.armament.is_some())
            {
                let weapon = rules.weapon_on(structure, faction).ok_or_else(|| {
                    let (id, faction) = (&structure.id, faction.name());
                    DataError(format!("structures.ron, {id}: keine Waffe für {faction}"))
                })?;
                let sight = Fx::from_num(structure.sight * CELL_SIZE);
                if sight < rules.weapons[weapon].range + Fx::from_num(2 * CELL_SIZE) {
                    let id = &structure.id;
                    let message =
                        format!("structures.ron, {id}: sight_m reicht nicht für die Waffe");
                    return Err(DataError(message));
                }
            }
        }
        Ok(rules)
    }

    /// Wirkung einer Waffe auf eine Panzerung in Prozent, 0 bei unerreichbaren Zielen.
    pub fn effect(&self, weapon: &WeaponType, armor: Armor) -> i32 {
        let effect = self.damage.get(&(weapon.damage_kind, armor));
        effect.copied().unwrap_or(0)
    }

    /// Schaden eines Treffers. `power` sind Zu- und Abschläge in Prozent, 100 ändert nichts. `luck`
    /// von 0 bis 99 entscheidet, ob ein Bruchteil auf- oder abgerundet wird. So richten auch
    /// schwache Treffer im Mittel genau so viel an, wie die Tabelle sagt.
    pub fn damage_against(&self, weapon: &WeaponType, armor: Armor, power: i32, luck: i32) -> i32 {
        (weapon.damage * self.effect(weapon, armor) * power / 100 + luck) / 100
    }

    /// So viele Ticks braucht eine Einheit, um eine unversehrte andere zu zerstören, wenn jeder
    /// Schuss trifft. Nichts, wenn ihre Waffe sie nicht erreicht. Beides sind Indizes in
    /// [`Rules::units`].
    pub fn time_to_destroy(&self, attacker: usize, target: usize) -> Option<u32> {
        let attacker = &self.units[attacker];
        let weapon = &self.weapons[attacker.weapon?];
        let target = &self.units[target];
        let effect = self.effect(weapon, target.armor);
        if effect <= 0 || !weapon.can_hit(target.flies()) {
            return None;
        }
        let shot = u32::try_from(weapon.damage * effect).ok()?;
        let shots = (u32::try_from(target.hit_points).ok()? * 100).div_ceil(shot.max(1));
        // Der erste Schuss fällt sofort, zwischen den Salven wird nachgeladen.
        let salvos = (shots - 1) / weapon.burst;
        // Sind die Drohnen eines Trupps verbraucht, muss er jede weitere erst zusammenbauen.
        let missing = |kit: DroneKit| shots.saturating_sub(kit.count) * kit.assembly;
        let assembly = attacker.drones.map_or(0, missing);
        Some(assembly + salvos * weapon.reload + (shots - 1 - salvos) * weapon.burst_interval)
    }

    /// Waffe auf einem Gebäude dieser Fraktion.
    pub fn weapon_on(&self, structure: &StructureType, faction: Faction) -> Option<usize> {
        let unit = self.find(faction, structure.armament?)?;
        self.units[unit].weapon
    }

    /// Index der ersten Einheit einer Fraktion mit dieser Rolle, möglichst eine, die es von Anfang
    /// an gibt.
    pub fn find(&self, faction: Faction, role: Role) -> Option<usize> {
        let units = self.units.iter().enumerate();
        units
            .filter(|(_, u)| u.faction == faction && u.role == role)
            .min_by_key(|(index, u)| (u.unlocked_by.is_some(), *index))
            .map(|(index, _)| index)
    }

    /// Wie [`Self::find`], aber eine fehlende Einheit ist ein Fehler in den Spieldaten.
    pub(crate) fn require(&self, faction: Faction, role: Role) -> Result<usize, DataError> {
        self.find(faction, role)
            .ok_or_else(|| DataError(format!("{}: {} fehlt", faction.name(), role.name())))
    }

    /// Rang für zerstörte Gegner im Wert von `experience`, gezählt ab 1. 0 heißt noch keiner.
    pub fn rank_of(&self, kind: usize, experience: u32) -> usize {
        let cost = u64::from(self.units[kind].cost);
        let has_earned = |r: &&Rank| u64::from(experience) * 100 >= cost * u64::from(r.worth);
        self.ranks.iter().take_while(has_earned).count()
    }

    pub fn find_structure(&self, id: &str) -> Option<usize> {
        self.structures.iter().position(|s| s.id == id)
    }

    /// Gebäude, ohne das es bei der ersten Stufe jedes Entwicklungswegs bleibt.
    pub fn research_centre(&self) -> Option<usize> {
        self.structures.iter().position(|s| s.is_research_centre)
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

fn cells_from_metres(metres: u32) -> i32 {
    metres as i32 / CELL_SIZE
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
        if self.min_range_m >= self.range_m {
            return Err(DataError(format!(
                "weapons.ron, {}: min_range_m muss kleiner als range_m sein",
                self.id
            )));
        }
        let is_missile = self.targets == Targets::Air && self.flight == Flight::Guided;
        if is_missile != (self.lure > 0) || self.lure > 90 {
            return Err(DataError(format!(
                "weapons.ron, {}: lure gehört zu Flugabwehrraketen und ist höchstens 90",
                self.id
            )));
        }
        Ok(WeaponType {
            id: self.id,
            name: self.name,
            damage: self.damage,
            damage_kind: self.damage_kind,
            targets: self.targets,
            flight: self.flight,
            range: Fx::from_num(self.range_m),
            min_range: Fx::from_num(self.min_range_m),
            splash: metres_from_cm(self.splash_cm),
            scatter: metres_from_cm(self.scatter_cm),
            projectile_speed: Fx::from_num(self.projectile_speed_m_s)
                / Fx::from_num(TICKS_PER_SECOND),
            turret_turn: turn_per_tick(self.turret_turn_deg_s),
            reload: ticks_from_ms(self.reload_ms),
            burst: self.burst,
            burst_interval: ticks_from_ms(self.burst_interval_ms),
            interception: self.interception,
            is_drone: self.is_drone,
            lure: self.lure,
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
                ("sight_m", self.sight_m.into()),
                ("cost", self.cost.into()),
                ("build_s", self.build_s.into()),
            ],
        )?;
        if (self.role == Role::SupplyTruck) != (self.cargo > 0) {
            return Err(DataError(format!(
                "{owner}: cargo gehört zu Transportern und nur zu ihnen"
            )));
        }
        if (self.mobility == Mobility::Air) != (self.armor == Armor::Aircraft) {
            return Err(DataError(format!(
                "{owner}: Was fliegt, hat die Panzerung Aircraft, und nur das"
            )));
        }
        let is_jet = matches!(self.role, Role::Fighter | Role::StrikeAircraft);
        if is_jet != self.sortie.is_some() {
            return Err(DataError(format!(
                "{owner}: sortie gehört zu Flugzeugen eines Fliegerhorsts und nur zu ihnen"
            )));
        }
        if let Some(sortie) = &self.sortie {
            let fields = [
                ("payload", sortie.payload.into()),
                ("endurance_s", sortie.endurance_s.into()),
                ("rearm_s", sortie.rearm_s.into()),
            ];
            require_positive(&owner, &fields)?;
        }
        if (self.role == Role::AttackDroneTeam) != self.drones.is_some() {
            return Err(DataError(format!(
                "{owner}: drones gehört zu Angriffsdrohnentrupps und nur zu ihnen"
            )));
        }
        if let Some(drones) = &self.drones {
            let fields = [
                ("count", drones.count.into()),
                ("assembly_s", drones.assembly_s.into()),
            ];
            require_positive(&owner, &fields)?;
        }
        // Die Wegfindung hält genau eine Zelle Abstand zu Hindernissen.
        if self.radius_cm > CELL_SIZE as u32 * 100 {
            return Err(DataError(format!(
                "{owner}: radius_cm ist größer als eine Zelle"
            )));
        }
        self.reality.check(&owner)?;
        let find_weapon = |id: &String| {
            let index = weapons.iter().position(|w| w.id == *id);
            index.ok_or_else(|| DataError(format!("{owner}: Waffe „{id}“ gibt es nicht")))
        };
        let weapon = self.weapon.as_ref().map(find_weapon).transpose()?;
        if self.drones.is_some() && !weapon.is_some_and(|w| weapons[w].is_drone) {
            return Err(DataError(format!(
                "{owner}: weapon muss eine Drohne sein, also is_drone haben"
            )));
        }
        // Wer in Reichweite hat, was er nicht sieht, schösse in den Nebel. Die Zugabe gleicht aus,
        // dass die Sicht in ganzen Zellen rechnet. Nur Artillerie und Drohnen verlassen sich auf andere.
        let relies_on_others =
            |w: usize| weapons[w].flight == Flight::Ballistic || weapons[w].is_drone;
        let direct = weapon.filter(|w| !relies_on_others(*w));
        let range = direct.map_or(Fx::ZERO, |w| weapons[w].range);
        let sight = self.sight_m.max(self.drone_sight_m);
        if Fx::from_num(sight) < range + Fx::from_num(2 * CELL_SIZE) {
            return Err(DataError(format!(
                "{owner}: sight_m muss mindestens {} m größer sein als die Reichweite der Waffe",
                2 * CELL_SIZE
            )));
        }
        let ticks = Fx::from_num(TICKS_PER_SECOND);
        Ok(UnitType {
            id: self.id,
            name: self.name,
            faction: self.faction,
            role: self.role,
            armor: self.armor,
            mobility: self.mobility,
            hit_points: self.hit_points,
            speed: metres_from_cm(self.speed_cm_s) / ticks,
            acceleration: metres_from_cm(self.acceleration_cm_s2) / ticks / ticks,
            turn: turn_per_tick(self.turn_deg_s),
            radius: metres_from_cm(self.radius_cm),
            sight: cells_from_metres(self.sight_m),
            drone_sight: cells_from_metres(self.drone_sight_m),
            lies_low: self.lies_low,
            radar: Fx::from_num(self.radar_m),
            jamming: Fx::from_num(self.jamming_m),
            cost: self.cost,
            build_ticks: self.build_s * TICKS_PER_SECOND,
            weapon,
            cargo: self.cargo,
            seats: self.seats,
            has_smoke: self.has_smoke,
            sortie: self.sortie.map(|sortie| Sortie {
                payload: sortie.payload,
                endurance: sortie.endurance_s * TICKS_PER_SECOND,
                rearm: sortie.rearm_s * TICKS_PER_SECOND,
            }),
            drones: self.drones.map(|drones| DroneKit {
                count: drones.count,
                assembly: drones.assembly_s * TICKS_PER_SECOND,
            }),
            unlocked_by: None,
            footings: [Footing::PLAIN; Terrain::COUNT],
            costs: Costs::PLAIN,
            reality: self.reality,
        })
    }
}

impl CareFile {
    fn check(self, owner: &str) -> Result<Care, DataError> {
        require_positive(owner, &[("percent_per_min", self.percent_per_min.into())])?;
        if (self.radius_m == 0) != (self.patients == Patients::Aircraft) {
            return Err(DataError(format!(
                "{owner}: radius_m braucht jede Pflege, außer für Fluggeräte"
            )));
        }
        Ok(Care {
            patients: self.patients,
            radius: Fx::from_num(self.radius_m),
            repair: self.percent_per_min,
        })
    }
}

/// Welche Zellen eines Gebäudes hoch sind. Ohne Zeilen sind es alle oder keine.
fn profile(
    owner: &str,
    size: (i32, i32),
    is_high: bool,
    rows: Option<Vec<String>>,
) -> Result<Profile, DataError> {
    match rows {
        None => Ok(Profile::uniform(size, is_high)),
        Some(rows) => Profile::from_rows(size, &rows).ok_or_else(|| {
            let (width, depth) = size;
            DataError(format!(
                "{owner}: bulk braucht {depth} Zeilen zu {width} Zeichen, `#` für hoch und `.` für flach"
            ))
        }),
    }
}

impl LandmarkFile {
    fn check(self) -> Result<LandmarkType, DataError> {
        let owner = format!("landmarks.ron, {}", self.id);
        let side = self.size.0.min(self.size.1).into();
        require_positive(&owner, &[("size", side), ("sight_m", self.sight_m.into())])?;
        if let Some(delivery) = &self.delivery {
            let fields = [
                ("supplies", delivery.supplies.into()),
                ("every_s", delivery.every_s.into()),
            ];
            require_positive(&owner, &fields)?;
        }
        if self.hit_points != 0 {
            let fields = [
                ("hit_points", self.hit_points.into()),
                ("cost", self.cost.into()),
                ("build_s", self.build_s.into()),
            ];
            require_positive(&owner, &fields)?;
        }
        if let Some(fire) = &self.fire {
            let fields = [
                ("radius_m", fire.radius_m.into()),
                ("burns_s", fire.burns_s.into()),
                ("percent_per_min", fire.percent_per_min.into()),
            ];
            require_positive(&owner, &fields)?;
        }
        Ok(LandmarkType {
            care: self.care.map(|care| care.check(&owner)).transpose()?,
            id: self.id,
            name: self.name,
            symbol: self.symbol,
            size: self.size,
            bulk: profile(&owner, self.size, true, self.bulk)?,
            sight: cells_from_metres(self.sight_m),
            air_watch: Fx::from_num(self.air_watch_m),
            delivery: self.delivery.map(|delivery| Delivery {
                supplies: delivery.supplies,
                interval: delivery.every_s * TICKS_PER_SECOND,
            }),
            hit_points: self.hit_points,
            cost: self.cost,
            build_ticks: self.build_s * TICKS_PER_SECOND,
            fire: self.fire.map(|fire| Fire {
                radius: Fx::from_num(fire.radius_m),
                ticks: fire.burns_s * TICKS_PER_SECOND,
                damage: fire.percent_per_min as i32,
            }),
        })
    }
}

impl HouseFile {
    fn check(self) -> Result<HouseType, DataError> {
        let owner = format!("houses.ron, {}", self.id);
        require_positive(&owner, &[("hit_points", self.hit_points.into())])?;
        Ok(HouseType {
            id: self.id,
            name: self.name,
            symbol: self.symbol,
            hit_points: self.hit_points,
            garrison: self.garrison,
            wall: if self.thin { Wall::Thin } else { Wall::Solid },
        })
    }
}

impl AnnexFile {
    fn check(self, owner: &str) -> Result<Annex, DataError> {
        let owner = format!("{owner}, {}", self.name);
        let fields = [("cost", self.cost.into()), ("build_s", self.build_s.into())];
        require_positive(&owner, &fields)?;
        let perks = self.perks;
        let shares = [perks.plating, perks.hardening, perks.cover];
        if perks.lines >= LINES || shares.iter().any(|share| *share >= 100) {
            return Err(DataError(format!("{owner}: perks sind zu hoch")));
        }
        Ok(Annex {
            care: self.care.map(|care| care.check(&owner)).transpose()?,
            id: self.id,
            name: self.name,
            cost: self.cost,
            build_ticks: self.build_s * TICKS_PER_SECOND,
            power: self.power,
            perks,
        })
    }
}

impl StructureFile {
    /// `ids` sind die Kennungen aller Gebäude in der Reihenfolge der Datei.
    fn check(self, ids: &[String], weapons: &[WeaponType]) -> Result<StructureType, DataError> {
        let owner = format!("structures.ron, {}", self.id);
        require_positive(
            &owner,
            &[
                ("size", self.size.0.min(self.size.1).into()),
                ("hit_points", self.hit_points.into()),
                ("sight_m", self.sight_m.into()),
                ("build_s", self.build_s.into()),
            ],
        )?;
        // Eine Schneise kostet nur Zeit.
        if self.form != Form::Clearing {
            require_positive(&owner, &[("cost", self.cost.into())])?;
        }
        let find = |id: &String| {
            let index = ids.iter().position(|other| other == id);
            index
                .filter(|_| *id != self.id)
                .ok_or_else(|| DataError(format!("{owner}: Voraussetzung „{id}“ gibt es nicht")))
        };
        let requires = self.requires.as_ref().map(find).transpose()?;
        if self.well.is_some() && self.size != FIELD_SIZE {
            let (width, depth) = FIELD_SIZE;
            return Err(DataError(format!(
                "{owner}: Fördertürme sind so groß wie ein Ölfeld, {width} mal {depth} Zellen"
            )));
        }
        if let Some(airdrop) = &self.airdrop {
            let fields = [
                ("supplies", airdrop.supplies.into()),
                ("every_s", airdrop.every_s.into()),
            ];
            require_positive(&owner, &fields)?;
        }
        if self.stands as usize > STANDS.len() {
            return Err(DataError(format!(
                "{owner}: stands ist höchstens {}",
                STANDS.len()
            )));
        }
        if self.pads as usize > PADS.len() {
            return Err(DataError(format!(
                "{owner}: pads ist höchstens {}",
                PADS.len()
            )));
        }
        let tends_aircraft = (self.care.as_ref()).is_some_and(|c| c.patients == Patients::Aircraft);
        if tends_aircraft != (self.pads > 0) {
            return Err(DataError(format!(
                "{owner}: Zu Landeplätzen gehört Pflege für Fluggeräte und umgekehrt"
            )));
        }
        let mines = self.mines.map(|mines| mines.check(&owner, weapons));
        let mines = mines.transpose()?;
        if mines.is_some() != (self.form == Form::Minefield) {
            return Err(DataError(format!("{owner}: mines gehört zu Minenfeldern")));
        }
        if self.decoy.is_some() != (self.form == Form::Decoy) {
            return Err(DataError(format!("{owner}: decoy gehört zu Attrappen")));
        }
        let care = self.care.map(|care| care.check(&owner)).transpose()?;
        let annexes = self.annexes.into_iter().map(|annex| annex.check(&owner));
        let annexes = annexes.collect::<Result<_, _>>()?;
        Ok(StructureType {
            id: self.id,
            name: self.name,
            group: self.group,
            size: self.size,
            hit_points: self.hit_points,
            sight: cells_from_metres(self.sight_m),
            cost: self.cost,
            build_ticks: self.build_s * TICKS_PER_SECOND,
            power: self.power,
            requires,
            produces: self.produces,
            comes_with: self.comes_with,
            takes_supplies: self.takes_supplies,
            armament: self.armament,
            well: self.well,
            form: self.form,
            garrison: self.garrison,
            bulk: profile(&owner, self.size, self.form.is_building(), self.bulk)?,
            decoy: self.decoy,
            mines,
            airdrop: self.airdrop.map(|airdrop| Airdrop {
                supplies: airdrop.supplies,
                interval: airdrop.every_s * TICKS_PER_SECOND,
            }),
            care,
            stands: self.stands,
            pads: self.pads,
            annexes,
            is_research_centre: self.is_research_centre,
            limit: self.limit,
        })
    }
}
