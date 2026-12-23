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
use rts_sim::rules::{DataError, Faction};
use rts_sim::{
    Angle, Command, Event, Fx, Map, PlayerCommand, PlayerId, Rules, Scenario, TICKS_PER_SECOND,
    UnitId, Vec2, World,
};

struct RtsExtension;

#[gdextension]
unsafe impl ExtensionLibrary for RtsExtension {}

/// So viele Ticks werden pro Bild höchstens nachgeholt. Danach läuft das Spiel langsamer,
/// statt sich an einem Rückstand festzufressen.
const MAX_CATCH_UP: f64 = 5.0;

/// Lage einer Einheit am Ende des vorigen Ticks, zum Überblenden zwischen zwei Ticks.
struct Pose {
    id: UnitId,
    pos: Vec2,
    heading: Angle,
    turret: Angle,
}

struct Game {
    world: World,
    previous: Vec<Pose>,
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
    fn load_rules(&mut self, units: String, weapons: String, damage: String) -> GString {
        match Rules::from_ron(&units, &weapons, &damage) {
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
    #[func]
    fn start(&mut self, scenario: String, map: String, factions: PackedInt32Array) -> GString {
        match self.try_start(&scenario, &map, &factions) {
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
            game.world.step(&std::mem::take(&mut game.commands));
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
                let weapon = &rules.weapons[unit.weapon];
                vdict! {
                    "id" => unit.id.as_str(),
                    "name" => unit.name.as_str(),
                    "faction" => unit.faction as i32,
                    "role" => unit.role.name(),
                    "hit_points" => unit.hit_points,
                    "radius" => unit.radius.to_num::<f32>(),
                    "weapon" => weapon.name.as_str(),
                    "weapon_index" => unit.weapon as i64,
                    "range" => weapon.range.to_num::<f32>(),
                    "armament" => unit.reality.armament.as_str(),
                    "source" => unit.reality.source.as_str(),
                }
            })
            .collect()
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

    /// Je Einheit fünf Zahlen in der Reihenfolge von [`Self::unit_ids`]: x, z, Drehung der
    /// Wanne, Drehung des Turms (beide um die Hochachse) und Zustand von 0 bis 1.
    #[func]
    fn unit_poses(&self) -> PackedFloat32Array {
        let (Some(game), Some(rules)) = (&self.game, &self.rules) else {
            return PackedFloat32Array::new();
        };
        let mut values = Vec::with_capacity(game.world.units().len() * 5);
        for unit in game.world.units() {
            let old = game.previous.binary_search_by_key(&unit.id, |p| p.id);
            let (pos, heading, turret) = match old {
                Ok(i) => {
                    let old = &game.previous[i];
                    (old.pos, old.heading, old.turret)
                }
                Err(_) => (unit.pos, unit.heading, unit.turret),
            };
            values.extend([
                blend(pos.x, unit.pos.x, game.clock),
                blend(pos.y, unit.pos.y, game.clock),
                blend_rotation(heading, unit.heading, game.clock),
                blend_rotation(turret, unit.turret, game.clock),
                unit.hit_points as f32 / rules.units[unit.kind].hit_points as f32,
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
        // Zu große oder ungültige Werte würden beim Umwandeln einen Abbruch auslösen.
        if !to.is_finite() || to.length() > 100_000.0 {
            return;
        }
        let units = unit_list(&units);
        let to = Vec2::new(Fx::from_num(to.x), Fx::from_num(to.y));
        self.order(player, Command::Move { units, to, attack });
    }

    #[func]
    fn order_attack(&mut self, player: u8, units: PackedInt32Array, target: u32) {
        let units = unit_list(&units);
        let target = UnitId(target);
        self.order(player, Command::Attack { units, target });
    }

    #[func]
    fn order_stop(&mut self, player: u8, units: PackedInt32Array) {
        let units = unit_list(&units);
        self.order(player, Command::Stop { units });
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
        let world = World::new(rules, Arc::new(Map::from_text(map)?), &scenario)?;
        self.game = Some(Game {
            previous: poses(&world),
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

fn message(error: &DataError) -> GString {
    GString::from(&error.to_string())
}

fn unit_list(ids: &PackedInt32Array) -> Vec<UnitId> {
    ids.as_slice().iter().map(|id| UnitId(*id as u32)).collect()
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
    let point = |pos: &Vec2| Vector2::new(pos.x.to_num(), pos.y.to_num());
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
            "position" => point(pos),
            "weapon" => *weapon as i64,
            "hit" => hit.is_some(),
        },
        Event::Destroyed { unit, pos } => vdict! {
            "type" => "destroyed",
            "unit" => unit.0,
            "position" => point(pos),
        },
    }
}
