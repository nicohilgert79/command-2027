// SPDX-License-Identifier: GPL-3.0-or-later
//! Dünne Schicht zwischen Simulationskern und Godot.
//!
//! Godot zeigt nur an und schickt Befehle. Umrechnungen in Fließkommazahlen passieren
//! ausschließlich hier und fließen nie in die Simulation zurück, außer als Zielpunkt eines
//! Befehls, der danach als Festkommazahl weitergegeben wird.
//!
//! Achsen: Die Simulation rechnet in x/y. In Godot wird daraus x/z, die Höhe ist dort y.

use std::f64::consts::TAU;
use std::sync::Arc;

use godot::prelude::*;
use rts_sim::map::CELL_SIZE;
use rts_sim::rules::{DataError, Faction, Role, RuleFiles};
use rts_sim::world::{Refusal, Structure};
use rts_sim::{
    Angle, Area, Command, Computer, Difficulty, EntityId, Event, Fx, Map, PlayerCommand, PlayerId,
    Rules, Scenario, TICKS_PER_SECOND, Vec2, World,
};

struct RtsExtension;

#[gdextension]
unsafe impl ExtensionLibrary for RtsExtension {}

/// So viele Ticks werden pro Bild höchstens nachgeholt. Danach läuft das Spiel langsamer,
/// statt sich an einem Rückstand festzufressen.
const MAX_CATCH_UP: f64 = 5.0;

/// Lage einer Einheit am Ende des vorigen Ticks, zum Überblenden zwischen zwei Ticks.
struct Pose {
    id: EntityId,
    pos: Vec2,
    heading: Angle,
    turret: Angle,
}

struct Game {
    world: World,
    previous: Vec<Pose>,
    computers: Vec<Computer>,
    commands: Vec<PlayerCommand>,
    events: Array<VarDictionary>,
    /// Vergangene, noch nicht simulierte Zeit in Ticks.
    clock: f64,
}

/// Eine laufende Partie. Methoden mit Text als Ergebnis liefern bei Erfolg einen leeren Text,
/// sonst die Fehlermeldung.
#[derive(GodotClass)]
#[class(init, base=RefCounted)]
struct RtsSimulation {
    rules: Option<Arc<Rules>>,
    game: Option<Game>,
}

#[godot_api]
impl RtsSimulation {
    #[func]
    fn load_rules(
        &mut self,
        units: String,
        weapons: String,
        damage: String,
        structures: String,
    ) -> GString {
        match Rules::from_ron(&RuleFiles {
            units: &units,
            weapons: &weapons,
            damage: &damage,
            structures: &structures,
        }) {
            Ok(rules) => {
                self.rules = Some(Arc::new(rules));
                GString::new()
            }
            Err(error) => message(&error),
        }
    }

    #[func]
    fn faction_names(&self) -> PackedStringArray {
        Faction::ALL.iter().map(|f| f.name().into()).collect()
    }

    /// Schwierigkeitsgrade für [`Self::start`].
    #[func]
    fn difficulty_names(&self) -> PackedStringArray {
        Difficulty::ALL.iter().map(|d| d.name().into()).collect()
    }

    /// Name der Karte, die ein Szenario braucht. Leer, wenn das Szenario fehlerhaft ist.
    #[func]
    fn map_name(&self, scenario: String) -> GString {
        match Scenario::from_ron(&scenario) {
            Ok(scenario) => scenario.map.as_str().into(),
            Err(error) => {
                godot_error!("{error}");
                GString::new()
            }
        }
    }

    /// Beginnt eine Partie. `factions` ersetzt die Fraktionen aus dem Szenario, sofern gesetzt.
    /// Alle Spieler außer dem ersten steuert der Computer. Bei `difficulty` -1 gibt er keine
    /// Befehle, seine Fahrzeuge wehren sich dann nur.
    #[func]
    fn start(
        &mut self,
        scenario: String,
        map: String,
        factions: PackedInt32Array,
        difficulty: i32,
    ) -> GString {
        match self.try_start(&scenario, &map, &factions, difficulty) {
            Ok(()) => GString::new(),
            Err(error) => message(&error),
        }
    }

    /// Lässt die Simulation um `delta` Sekunden weiterlaufen.
    #[func]
    fn advance(&mut self, delta: f64) {
        let Some(game) = &mut self.game else { return };
        game.clock = (game.clock + delta * f64::from(TICKS_PER_SECOND)).min(MAX_CATCH_UP);
        while game.clock >= 1.0 {
            game.clock -= 1.0;
            game.previous = poses(&game.world);
            let mut commands = std::mem::take(&mut game.commands);
            for computer in &mut game.computers {
                commands.extend(computer.commands(&game.world));
            }
            game.world.step(&commands);
            for event in game.world.events() {
                game.events.push(&event_to_dict(event));
            }
        }
    }

    /// Eigenschaften aller Einheitentypen. Der Index entspricht `kind` in [`Self::unit_ids`].
    #[func]
    fn unit_types(&self) -> Array<VarDictionary> {
        let Some(rules) = &self.rules else {
            return Array::new();
        };
        rules
            .units
            .iter()
            .map(|unit| {
                let weapon = unit.weapon.map(|w| rules.weapons[w].name.as_str());
                vdict! {
                    "id" => unit.id.as_str(),
                    "name" => unit.name.as_str(),
                    "faction" => unit.faction as i32,
                    "role" => unit.role.name(),
                    "builds" => unit.role == Role::Engineer,
                    "hauls" => unit.role == Role::SupplyTruck,
                    "armed" => unit.weapon.is_some(),
                    "heavy" => unit.role == Role::MainBattleTank,
                    "radius" => unit.radius.to_num::<f32>(),
                    "cost" => unit.cost,
                    "seconds" => unit.build_ticks / TICKS_PER_SECOND,
                    "weapon" => weapon.unwrap_or("unbewaffnet"),
                    "weapon_index" => index(unit.weapon),
                    "armament" => unit.reality.armament.as_str(),
                    "source" => unit.reality.source.as_str(),
                }
            })
            .collect()
    }

    /// Eigenschaften aller Gebäudetypen. `size` ist in Metern, `requires` ist ein Index in dieselbe Liste oder -1.
    #[func]
    fn structure_types(&self) -> Array<VarDictionary> {
        let Some(rules) = &self.rules else {
            return Array::new();
        };
        rules
            .structures
            .iter()
            .map(|structure| {
                vdict! {
                    "id" => structure.id.as_str(),
                    "name" => structure.name.as_str(),
                    "cost" => structure.cost,
                    "seconds" => structure.build_ticks / TICKS_PER_SECOND,
                    "requires" => index(structure.requires),
                    "takes_supplies" => structure.takes_supplies,
                    "size" => Vector2::new(structure.size.0 as f32, structure.size.1 as f32)
                        * CELL_SIZE as f32,
                }
            })
            .collect()
    }

    /// Alle Gebäude. `size` ist die Fläche in Metern, `health`, `built` und `progress` gehen von
    /// 0 bis 1. `products` und `queue` enthalten Indizes in [`Self::unit_types`].
    #[func]
    fn structures(&self) -> Array<VarDictionary> {
        let Some(game) = &self.game else {
            return Array::new();
        };
        let structures = game.world.structures().iter();
        structures
            .map(|structure| structure_to_dict(&game.world, structure))
            .collect()
    }

    /// Alle Nachschublager. `filling` geht von 0 bis 1.
    #[func]
    fn depots(&self) -> Array<VarDictionary> {
        let Some(game) = &self.game else {
            return Array::new();
        };
        let depots = game.world.depots().iter();
        depots
            .map(|depot| {
                vdict! {
                    "id" => depot.id.0,
                    "position" => point(depot.area.centre()),
                    "size" => point(depot.area.size()),
                    "boxes" => depot.boxes,
                    "filling" => depot.boxes as f32 / depot.initial_boxes as f32,
                }
            })
            .collect()
    }

    /// Nachschub eines Spielers.
    #[func]
    fn supplies(&self, player: u8) -> i64 {
        let game = self.game.as_ref();
        let player = game.and_then(|g| g.world.player(PlayerId(player)));
        player.map_or(0, |p| p.supplies.into())
    }

    /// Prüft einen Bauplatz. `position` ist die am Raster ausgerichtete Mitte, `problem` der
    /// Grund, warum es hier nicht geht, oder leer.
    #[func]
    fn placement(&self, player: u8, kind: u32, at: Vector2) -> VarDictionary {
        let (Some(game), Some(at)) = (&self.game, to_vec2(at)) else {
            return vdict! { "position" => at, "problem" => "Hier nicht" };
        };
        let types = &game.world.rules().structures;
        let kind = kind as usize;
        let snapped = types
            .get(kind)
            .map_or(at, |t| Area::around(at, t.size).centre());
        let problem = match game.world.placement(PlayerId(player), kind, at) {
            Ok(_) => String::new(),
            Err(Refusal::Requires(other)) => format!("Zuerst nötig: {}", types[other].name),
            Err(Refusal::Unaffordable) => "Zu wenig Nachschub".into(),
            Err(Refusal::NearDepot) => "Zu nah am Nachschublager".into(),
            Err(Refusal::Blocked) => "Hier ist kein Platz".into(),
        };
        vdict! { "position" => point(snapped), "problem" => problem.as_str() }
    }

    /// Je Einheit drei Zahlen: Kennung, Spieler, Typ.
    #[func]
    fn unit_ids(&self) -> PackedInt32Array {
        let Some(game) = &self.game else {
            return PackedInt32Array::new();
        };
        let units = game.world.units().iter();
        units
            .flat_map(|u| [u.id.0 as i32, i32::from(u.owner.0), u.kind as i32])
            .collect()
    }

    /// Je Einheit sechs Zahlen in der Reihenfolge von [`Self::unit_ids`]: x, z, Drehung der
    /// Wanne, Drehung des Turms (beide um die Hochachse), Zustand und Ladung von 0 bis 1.
    #[func]
    fn unit_poses(&self) -> PackedFloat32Array {
        let (Some(game), Some(rules)) = (&self.game, &self.rules) else {
            return PackedFloat32Array::new();
        };
        let mut values = Vec::with_capacity(game.world.units().len() * 6);
        for unit in game.world.units() {
            let old = game.previous.binary_search_by_key(&unit.id, |p| p.id);
            let (pos, heading, turret) = match old {
                Ok(i) => {
                    let old = &game.previous[i];
                    (old.pos, old.heading, old.turret)
                }
                Err(_) => (unit.pos, unit.heading, unit.turret),
            };
            let kind = &rules.units[unit.kind];
            values.extend([
                blend(pos.x, unit.pos.x, game.clock),
                blend(pos.y, unit.pos.y, game.clock),
                blend_rotation(heading, unit.heading, game.clock),
                blend_rotation(turret, unit.turret, game.clock),
                unit.hit_points as f32 / kind.hit_points as f32,
                unit.cargo as f32 / kind.cargo.max(1) as f32,
            ]);
        }
        values.into()
    }

    /// Je Geschoss drei Zahlen: x, z, Drehung um die Hochachse.
    #[func]
    fn projectiles(&self) -> PackedFloat32Array {
        let Some(game) = &self.game else {
            return PackedFloat32Array::new();
        };
        let shells = game.world.projectiles().iter();
        shells
            .flat_map(|shell| {
                let old = shell.pos - shell.velocity;
                [
                    blend(old.x, shell.pos.x, game.clock),
                    blend(old.y, shell.pos.y, game.clock),
                    rotation(shell.velocity.angle()),
                ]
            })
            .collect()
    }

    /// Alle Ereignisse seit dem letzten Aufruf.
    #[func]
    fn take_events(&mut self) -> Array<VarDictionary> {
        match &mut self.game {
            Some(game) => std::mem::take(&mut game.events),
            None => Array::new(),
        }
    }

    #[func]
    fn order_move(&mut self, player: u8, units: PackedInt32Array, to: Vector2, attack: bool) {
        if let Some(to) = to_vec2(to) {
            let units = id_list(&units);
            self.order(player, Command::Move { units, to, attack });
        }
    }

    #[func]
    fn order_attack(&mut self, player: u8, units: PackedInt32Array, target: u32) {
        let units = id_list(&units);
        let target = EntityId(target);
        self.order(player, Command::Attack { units, target });
    }

    #[func]
    fn order_stop(&mut self, player: u8, units: PackedInt32Array) {
        let units = id_list(&units);
        self.order(player, Command::Stop { units });
    }

    /// `kind` ist ein Index in [`Self::structure_types`].
    #[func]
    fn order_build(&mut self, player: u8, units: PackedInt32Array, kind: u32, at: Vector2) {
        if let Some(at) = to_vec2(at) {
            let units = id_list(&units);
            let kind = kind as usize;
            self.order(player, Command::Build { units, kind, at });
        }
    }

    /// Baustelle fortsetzen oder Gebäude reparieren.
    #[func]
    fn order_work(&mut self, player: u8, units: PackedInt32Array, structure: u32) {
        let units = id_list(&units);
        let structure = EntityId(structure);
        self.order(player, Command::Work { units, structure });
    }

    /// `at` ist ein Nachschublager oder ein eigenes Nachschubzentrum.
    #[func]
    fn order_supply(&mut self, player: u8, units: PackedInt32Array, at: u32) {
        let units = id_list(&units);
        let at = EntityId(at);
        self.order(player, Command::Supply { units, at });
    }

    /// `kind` ist ein Index in [`Self::unit_types`].
    #[func]
    fn order_produce(&mut self, player: u8, structure: u32, kind: u32) {
        let structure = EntityId(structure);
        let kind = kind as usize;
        self.order(player, Command::Produce { structure, kind });
    }

    #[func]
    fn order_cancel(&mut self, player: u8, structure: u32, index: u32) {
        let structure = EntityId(structure);
        let index = index as usize;
        self.order(player, Command::Cancel { structure, index });
    }

    #[func]
    fn order_rally(&mut self, player: u8, structure: u32, to: Vector2) {
        if let Some(to) = to_vec2(to) {
            let structure = EntityId(structure);
            self.order(player, Command::Rally { structure, to });
        }
    }

    #[func]
    fn order_sell(&mut self, player: u8, structure: u32) {
        let structure = EntityId(structure);
        self.order(player, Command::Sell { structure });
    }

    #[func]
    fn tick(&self) -> i64 {
        self.game.as_ref().map_or(0, |g| g.world.tick().into())
    }

    /// Nummer des Siegers oder -1, solange gekämpft wird.
    #[func]
    fn winner(&self) -> i32 {
        let winner = self.game.as_ref().and_then(|g| g.world.winner());
        winner.map_or(-1, |player| player.0.into())
    }

    /// Prüfsumme des Spielzustands, zum Vergleich zwischen Rechnern.
    #[func]
    fn state_hash(&self) -> GString {
        let hash = self.game.as_ref().map_or(0, |g| g.world.state_hash());
        GString::from(&format!("{hash:016x}"))
    }
}

impl RtsSimulation {
    fn try_start(
        &mut self,
        scenario: &str,
        map: &str,
        factions: &PackedInt32Array,
        difficulty: i32,
    ) -> Result<(), DataError> {
        let rules = self
            .rules
            .clone()
            .ok_or_else(|| DataError("Die Spielregeln sind noch nicht geladen".into()))?;
        let mut scenario = Scenario::from_ron(scenario)?;
        if !factions.is_empty() {
            scenario.players = factions
                .as_slice()
                .iter()
                .map(|i| {
                    let faction = usize::try_from(*i).ok().and_then(|i| Faction::ALL.get(i));
                    faction
                        .copied()
                        .ok_or_else(|| DataError(format!("Fraktion {i} gibt es nicht")))
                })
                .collect::<Result<_, _>>()?;
        }
        let difficulty = match difficulty {
            -1 => None,
            index => {
                let known = usize::try_from(index)
                    .ok()
                    .and_then(|i| Difficulty::ALL.get(i));
                let error = || DataError(format!("Schwierigkeitsgrad {index} gibt es nicht"));
                Some(*known.ok_or_else(error)?)
            }
        };
        let world = World::new(rules, Map::from_text(map)?, &scenario)?;
        let opponents = (1..scenario.players.len()).map(|p| PlayerId(p as u8));
        self.game = Some(Game {
            previous: poses(&world),
            computers: difficulty.map_or(Vec::new(), |difficulty| {
                opponents.map(|p| Computer::new(p, difficulty)).collect()
            }),
            world,
            commands: Vec::new(),
            events: Array::new(),
            clock: 0.0,
        });
        Ok(())
    }

    fn order(&mut self, player: u8, command: Command) {
        if let Some(game) = &mut self.game {
            let player = PlayerId(player);
            game.commands.push(PlayerCommand { player, command });
        }
    }
}

fn structure_to_dict(world: &World, structure: &Structure) -> VarDictionary {
    let rules = world.rules();
    let kind = &rules.structures[structure.kind];
    let share = |part: u32, whole: u32| part as f32 / whole as f32;
    let current = structure.queue.front().map(|unit| &rules.units[*unit]);
    let kinds = |list: &mut dyn Iterator<Item = usize>| -> PackedInt32Array {
        list.map(|kind| kind as i32).collect()
    };
    vdict! {
        "id" => structure.id.0,
        "player" => i32::from(structure.owner.0),
        "kind" => structure.kind as i64,
        "position" => point(structure.area.centre()),
        "size" => point(structure.area.size()),
        "health" => structure.hit_points as f32 / kind.hit_points as f32,
        "built" => share(structure.built, kind.build_ticks),
        "progress" => current.map_or(0.0, |unit| share(structure.production, unit.build_ticks)),
        "queue" => &kinds(&mut structure.queue.iter().copied()),
        "products" => &kinds(&mut world.products(structure)),
        "has_rally" => structure.rally.is_some(),
        "rally" => point(structure.rally.unwrap_or(structure.area.centre())),
    }
}

fn message(error: &DataError) -> GString {
    GString::from(&error.to_string())
}

fn id_list(ids: &PackedInt32Array) -> Vec<EntityId> {
    ids.as_slice()
        .iter()
        .map(|id| EntityId(*id as u32))
        .collect()
}

/// Index für GDScript, -1 steht für „keiner“.
fn index(index: Option<usize>) -> i64 {
    index.map_or(-1, |i| i as i64)
}

fn point(pos: Vec2) -> Vector2 {
    Vector2::new(pos.x.to_num(), pos.y.to_num())
}

/// Zu große oder ungültige Werte würden beim Umwandeln einen Abbruch auslösen.
fn to_vec2(at: Vector2) -> Option<Vec2> {
    (at.is_finite() && at.length() < 100_000.0)
        .then(|| Vec2::new(Fx::from_num(at.x), Fx::from_num(at.y)))
}

fn poses(world: &World) -> Vec<Pose> {
    let units = world.units().iter();
    units
        .map(|u| Pose {
            id: u.id,
            pos: u.pos,
            heading: u.heading,
            turret: u.turret,
        })
        .collect()
}

fn blend(from: Fx, to: Fx, progress: f64) -> f32 {
    let (from, to) = (from.to_num::<f64>(), to.to_num::<f64>());
    (from + (to - from) * progress) as f32
}

/// Godot dreht um die Hochachse andersherum als die Simulation.
fn rotation(angle: Angle) -> f32 {
    (-f64::from(angle.0) / 2_f64.powi(32) * TAU) as f32
}

fn blend_rotation(from: Angle, to: Angle, progress: f64) -> f32 {
    let step = f64::from(to.0.wrapping_sub(from.0) as i32) * progress;
    rotation(Angle(from.0.wrapping_add(step as i64 as u32)))
}

fn event_to_dict(event: &Event) -> VarDictionary {
    match event {
        Event::Fired {
            unit,
            weapon,
            direction,
        } => vdict! {
            "type" => "fired",
            "unit" => unit.0,
            "weapon" => *weapon as i64,
            "rotation" => rotation(*direction),
        },
        Event::Impact { pos, weapon, hit } => vdict! {
            "type" => "impact",
            "position" => point(*pos),
            "weapon" => *weapon as i64,
            // Kennungen beginnen bei 1.
            "hit" => hit.map_or(0, |id| id.0),
        },
        Event::Destroyed { id, pos } => vdict! {
            "type" => "destroyed",
            "id" => id.0,
            "position" => point(*pos),
        },
        Event::Completed { structure } => vdict! {
            "type" => "completed",
            "structure" => structure.0,
        },
        Event::Delivered { unit, supplies } => vdict! {
            "type" => "delivered",
            "unit" => unit.0,
            "supplies" => *supplies,
        },
    }
}
