# SPDX-License-Identifier: GPL-3.0-or-later
class_name SquadFactory
extends RefCounted
## Stellt Trupps zusammen: wer mitgeht, wo er steht und was er trägt. Die Modelle der Soldaten baut
## `SoldierFactory`. Hier entsteht auch die Panzerabwehrstellung.

## Kleidung je Fraktion: Tarnmuster, dazu Farbe von Weste und Helm.
const UNIFORMS: Array[Dictionary] = [
	{base = Color(0.5, 0.45, 0.33), second = Color(0.36, 0.36, 0.22), third = Color(0.28, 0.21, 0.13), gear = Color(0.38, 0.33, 0.22)},
	{base = Color(0.3, 0.35, 0.2), second = Color(0.2, 0.24, 0.13), third = Color(0.24, 0.16, 0.09), gear = Color(0.22, 0.24, 0.16)},
	{base = Color(0.38, 0.41, 0.26), second = Color(0.24, 0.3, 0.17), third = Color(0.42, 0.36, 0.24), gear = Color(0.27, 0.29, 0.18)},
	{base = Color(0.29, 0.34, 0.2), second = Color(0.18, 0.23, 0.13), third = Color(0.33, 0.29, 0.2), gear = Color(0.21, 0.23, 0.16)},
	{base = Color(0.42, 0.43, 0.32), second = Color(0.26, 0.3, 0.19), third = Color(0.52, 0.48, 0.37), gear = Color(0.27, 0.3, 0.2)},
]
## Plätze im Trupp, x nach vorne, y nach rechts, in Metern.
const SQUAD: Array[Vector2] = [
	Vector2(1.5, 0.1), Vector2(0.5, -1.5), Vector2(0.4, 1.6), Vector2(-0.7, -2.6), Vector2(-0.6, 0.2), Vector2(-0.9, 2.5), Vector2(-1.9, -0.9),
]
## Auf dem Marsch geht eine Schützengruppe versetzt in zwei Reihen.
const COLUMN: Array[Vector2] = [
	Vector2(2.7, -0.3), Vector2(1.2, -1.2), Vector2(0.5, 1.2), Vector2(-0.6, -1.3), Vector2(-2.4, -1.1), Vector2(-1.3, 1.3), Vector2(-3.1, 1.1),
]
const PAIR: Array[Vector2] = [Vector2(0.4, 0.6), Vector2(-0.5, -0.9)]
const TEAM: Array[Vector2] = [Vector2(0.7, 0.0), Vector2(-0.6, -1.4), Vector2(-0.8, 1.2)]
## Etwas größer als in Wirklichkeit, damit man sie aus der Höhe erkennt.
const SCALE := 1.18
const EMPLACEMENT_SCALE := 1.4

## Wer in einer Schützengruppe auf welchem Platz geht
const RIFLE_SQUAD: Array[String] = ["leader", "rifleman", "gunner", "grenadier", "medic", "breacher", "marksman"]


## Modell eines Trupps: `slots` sind die Plätze, `roles` die Aufgaben darauf, siehe
## `SoldierFactory.ROLES`, und `mesh` das gemeinsame Modell aller Soldaten. `weapon` ist die Kennung
## der Waffe. Der Schütze eines Trupps mit `gunner` schießt allein, sonst schießen alle reihum.
static func build(id: String, role: String, faction: int, weapon := "") -> Dictionary:
	var model := {}
	match role:
		"infantry":
			model = {slots = SQUAD, column = COLUMN, roles = RIFLE_SQUAD}
		"drone_team":
			model = {slots = PAIR, roles = ["pilot", "watch"] as Array[String], gunner = 0, drone = ReconFactory.drone(id, VehicleFactory.paints(faction))}
		"attack_drone_team":
			# Vorne sitzt, wer steuert, dahinter macht der andere die nächste Drohne fertig. Von dort startet sie.
			model = {
				slots = PAIR, roles = ["fpv", "watch"] as Array[String], gunner = 0, launch = Vector3(1.6, 0.4, 0.8),
				spares = MissileFactory.build(weapon).mesh,
			}
		_:
			model = {slots = TEAM, roles = ["launcher", "loader", "watch"] as Array[String], gunner = 0}
	model.mesh = SoldierFactory.build(faction, UNIFORMS[faction], model.roles, id)
	return model


## Material für alle Soldaten einer Fraktion und eines Spielers.
static func material(faction: int, team: Color) -> ShaderMaterial:
	var result := ShaderMaterial.new()
	result.shader = preload("res://scripts/soldier.gdshader")
	for key: String in ["base", "second", "third"]:
		result.set_shader_parameter(key, UNIFORMS[faction][key])
	result.set_shader_parameter("team", team)
	result.set_shader_parameter("noise_map", Battlefield.NOISE)
	return result


## Startgerät auf einer Lafette mit Schutzschild, für die Panzerabwehrstellung. Aufgebaut wie der
## Turm in `VehicleFactory.build`.
static func emplacement(materials: Dictionary[StringName, Material]) -> Dictionary:
	var kit := MeshKit.new()
	kit.mud_height = 0.0
	kit.place(Transform3D(Basis.from_scale(Vector3.ONE * EMPLACEMENT_SCALE), Vector3.ZERO))
	kit.tube(&"metal", 0.32, 0.5, Vector3(0.0, 0.25, 0.0), Vector3.UP, 0.2, 14)
	kit.box(&"paint", Vector3(0.7, 0.4, 0.5), Vector3(0.0, 0.62, 0.0), Vector3.ZERO, 0.05)
	for z: float in [-0.52, 0.52]:
		kit.tube(&"paint", 0.15, 2.0, Vector3(0.15, 1.0, z), Vector3.RIGHT, -1.0, 16)
		for x: float in [-0.95, 0.1, 1.1]:
			kit.tube(&"shade", 0.18, 0.12, Vector3(x, 1.0, z), Vector3.RIGHT, -1.0, 16)
		kit.tube(&"dark", 0.12, 0.03, Vector3(1.17, 1.0, z), Vector3.RIGHT, -1.0, 16)
		kit.box(&"metal", Vector3(0.6, 0.12, 0.3), Vector3(0.0, 0.8, z * 0.7))
		# Schild, in der Mitte offen für die Optik
		kit.box(&"paint", Vector3(0.07, 1.0, 0.62), Vector3(0.5, 0.95, z * 1.62), Vector3(0.0, 0.35 * signf(z), 0.12), 0.02)
	kit.box(&"shade", Vector3(0.6, 0.42, 0.4), Vector3(0.1, 1.2, 0.0), Vector3.ZERO, 0.05)
	kit.tube(&"glass", 0.13, 0.03, Vector3(0.41, 1.24, -0.06), Vector3.RIGHT, -1.0, 16)
	kit.tube(&"glass", 0.06, 0.03, Vector3(0.41, 1.3, 0.12), Vector3.RIGHT, -1.0, 12)
	return {turret = kit.finish(materials), muzzle = Vector3(1.3, 1.0, 0.52) * EMPLACEMENT_SCALE, aim = Vector3.RIGHT}
