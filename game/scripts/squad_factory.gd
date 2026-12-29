# SPDX-License-Identifier: GPL-3.0-or-later
class_name SquadFactory
extends RefCounted
## Baut Soldaten. Ein Soldat ist eine einzige Fläche, damit ein ganzer Trupp mit wenigen
## Zeichenaufrufen auskommt. Er blickt nach +x, der Nullpunkt liegt zwischen den Füßen.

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
const PAIR: Array[Vector2] = [Vector2(0.4, 0.6), Vector2(-0.5, -0.9)]
const TEAM: Array[Vector2] = [Vector2(0.7, 0.0), Vector2(-0.6, -1.4), Vector2(-0.8, 1.2)]
## Etwas größer als in Wirklichkeit, damit man sie aus der Höhe erkennt.
const SCALE := 1.18
const EMPLACEMENT_SCALE := 1.4

const _BLACK := Color(0.03, 0.03, 0.032, 1.0)


## Modell eines Trupps: `slots` sind die Plätze, `meshes` die Modelle und `kinds` das Modell jedes
## Platzes. `weapon` ist die Kennung der Waffe. `muzzles` ist die Mündung der Waffe je Modell im System des Soldaten.
static func build(id: String, role: String, faction: int, weapon := "") -> Dictionary:
	if role == "infantry":
		return {
			slots = SQUAD, kinds = [0, 0, 1, 0, 0, 0, 0], meshes = [_soldier(faction, "rifle"), _soldier(faction, "machine_gun")],
			muzzles = [Vector3(1.02, 1.33, 0.06), Vector3(1.2, 1.33, 0.06)],
		}
	if role == "drone_team":
		return {
			slots = PAIR, kinds = [1, 0], meshes = [_soldier(faction, "rifle"), _soldier(faction, "drone")],
			muzzles = [Vector3(1.02, 1.33, 0.06), Vector3(0.5, 1.3, 0.0)], kneels = true,
			drone = ReconFactory.drone(id, VehicleFactory.paints(faction)),
		}
	if role == "attack_drone_team":
		# Vorne sitzt, wer steuert, dahinter macht der andere die nächste Drohne fertig.
		return {
			slots = PAIR, kinds = [1, 0], meshes = [_soldier(faction, "rifle"), _soldier(faction, "drone")],
			muzzles = [Vector3(1.02, 1.33, 0.06), Vector3(1.6, 0.4, 0.8)], kneels = true, spares = MissileFactory.build(weapon).mesh,
		}
	return {
		slots = TEAM, kinds = [1, 0, 0], meshes = [_soldier(faction, "rifle"), _soldier(faction, id)],
		muzzles = [Vector3(1.02, 1.33, 0.06), Vector3(0.95, 1.56, 0.2)], kneels = true,
	}


## Material für alle Soldaten einer Fraktion und eines Spielers.
static func material(faction: int, team: Color) -> ShaderMaterial:
	var result := ShaderMaterial.new()
	result.shader = preload("res://scripts/soldier.gdshader")
	for key: String in ["base", "second", "third"]:
		result.set_shader_parameter(key, UNIFORMS[faction][key])
	result.set_shader_parameter("team", team)
	result.set_shader_parameter("noise_map", Battlefield.NOISE)
	return result


static func _soldier(faction: int, weapon: String) -> ArrayMesh:
	var gear: Color = UNIFORMS[faction].gear
	var colors: Dictionary[StringName, Color] = {
		&"cloth": Color(1.0, 1.0, 1.0, 0.5), &"helmet": Color(0.9, 0.9, 0.9, 0.5), &"gear": Color(gear, 1.0), &"pouch": Color(gear * 0.72, 1.0),
		&"skin": Color(0.42, 0.27, 0.19), &"boot": Color(0.09, 0.07, 0.05), &"black": _BLACK, &"tube": Color(0.17, 0.19, 0.12),
		&"glass": Color(0.05, 0.07, 0.09), &"team": Color(1.0, 1.0, 1.0, 0.0),
	}
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array()
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array()
	arrays[Mesh.ARRAY_COLOR] = PackedColorArray()
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array()
	var body := MeshKit.new()
	_torso(body, weapon)
	# Arme und Waffe sind eigene Teile, damit sie bei Gefallenen anders liegen.
	var arms: Array[MeshKit] = [MeshKit.new(), MeshKit.new()]
	var gun := MeshKit.new()
	match weapon:
		"rifle", "machine_gun":
			_rifle(arms, gun, weapon == "machine_gun")
		"drone":
			_controller(body, arms, gun)
		_:
			_launcher(arms, gun, weapon)
	body.append_to(arrays, colors, Vector2.ZERO)
	arms[0].append_to(arrays, colors, Vector2(3.0, 0.0))
	arms[1].append_to(arrays, colors, Vector2(4.0, 0.0))
	gun.append_to(arrays, colors, Vector2(5.0, 0.0))
	for side: float in [-1.0, 1.0]:
		var limb := 1.0 if side < 0.0 else 2.0
		var z := 0.1 * side
		var thigh := MeshKit.new()
		thigh.tube(&"cloth", 0.068, 0.46, Vector3(0.01, 0.7, z), Vector3.UP, 0.098, 8)
		thigh.box(&"pouch", Vector3(0.13, 0.16, 0.05), Vector3(0.0, 0.72, z + 0.085 * side), Vector3.ZERO, 0.015)
		thigh.append_to(arrays, colors, Vector2(limb, 0.0))
		var shin := MeshKit.new()
		shin.tube(&"cloth", 0.05, 0.4, Vector3(0.0, 0.3, z), Vector3.UP, 0.07, 8)
		shin.box(&"gear", Vector3(0.05, 0.13, 0.11), Vector3(0.062, 0.49, z), Vector3.ZERO, 0.02)
		shin.box(&"boot", Vector3(0.27, 0.1, 0.105), Vector3(0.045, 0.05, z), Vector3.ZERO, 0.03)
		shin.tube(&"boot", 0.058, 0.16, Vector3(-0.01, 0.15, z), Vector3.UP, 0.056, 8)
		shin.append_to(arrays, colors, Vector2(limb, 1.0))
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _torso(kit: MeshKit, weapon: String) -> void:
	kit.box(&"cloth", Vector3(0.2, 0.2, 0.33), Vector3(0.0, 0.98, 0.0), Vector3.ZERO, 0.06)
	kit.box(&"cloth", Vector3(0.22, 0.46, 0.38), Vector3(0.0, 1.24, 0.0), Vector3.ZERO, 0.07)
	# Weste mit Taschen, Rucksack
	kit.box(&"gear", Vector3(0.29, 0.38, 0.36), Vector3(0.0, 1.26, 0.0), Vector3.ZERO, 0.05)
	for z: float in [-0.12, 0.0, 0.12]:
		kit.box(&"pouch", Vector3(0.07, 0.15, 0.09), Vector3(0.16, 1.14, z), Vector3.ZERO, 0.015)
	kit.box(&"pouch", Vector3(0.18, 0.4, 0.3), Vector3(-0.23, 1.26, 0.0), Vector3.ZERO, 0.05)
	kit.box(&"team", Vector3(0.02, 0.14, 0.2), Vector3(-0.325, 1.36, 0.0), Vector3.ZERO, 0.004)
	if weapon != "rifle":
		kit.tube(&"gear", 0.09, 0.38, Vector3(-0.24, 1.52, 0.0), Vector3.BACK, -1.0, 10)
	# Kopf mit Helm, Brille und Gehörschutz
	kit.tube(&"skin", 0.06, 0.12, Vector3(0.0, 1.5, 0.0), Vector3.UP, 0.055, 8)
	kit.ball(&"skin", Vector3(0.1, 0.12, 0.085), Vector3(0.02, 1.6, 0.0), 10)
	kit.ball(&"helmet", Vector3(0.145, 0.115, 0.128), Vector3(-0.005, 1.67, 0.0), 12)
	kit.box(&"black", Vector3(0.05, 0.045, 0.15), Vector3(0.1, 1.61, 0.0), Vector3.ZERO, 0.012)
	kit.box(&"black", Vector3(0.05, 0.05, 0.05), Vector3(0.14, 1.71, 0.0), Vector3.ZERO, 0.01)
	for side: float in [-1.0, 1.0]:
		kit.box(&"black", Vector3(0.07, 0.09, 0.04), Vector3(-0.01, 1.6, 0.11 * side), Vector3.ZERO, 0.012)
		kit.box(&"team", Vector3(0.09, 0.07, 0.012), Vector3(0.0, 1.38, 0.262 * side), Vector3.ZERO, 0.003)


## Arme an der Waffe im Anschlag und die Waffe selbst.
static func _rifle(arms: Array[MeshKit], kit: MeshKit, long: bool) -> void:
	_arm(arms[0], Vector3(0.0, 1.42, 0.21), Vector3(0.1, 1.17, 0.27), Vector3(0.32, 1.27, 0.07))
	_arm(arms[1], Vector3(0.0, 1.42, -0.21), Vector3(0.26, 1.2, -0.21), Vector3(0.58, 1.3, 0.02))
	var line := Vector3(0.0, 1.35, 0.06)
	kit.box(&"black", Vector3(0.46, 0.075, 0.045), line + Vector3(0.4, 0.0, 0.0), Vector3.ZERO, 0.01)
	kit.box(&"gear", Vector3(0.24, 0.09, 0.04), line + Vector3(0.11, -0.015, 0.0), Vector3.ZERO, 0.012)
	kit.box(&"black", Vector3(0.05, 0.12, 0.035), line + Vector3(0.28, -0.09, 0.0), Vector3(0.0, 0.0, -0.25), 0.008)
	kit.box(&"black", Vector3(0.11, 0.06, 0.05), line + Vector3(0.36, 0.07, 0.0), Vector3.ZERO, 0.012)
	var barrel := 0.55 if long else 0.36
	kit.tube(&"black", 0.017, barrel, line + Vector3(0.62 + barrel / 2.0, 0.0, 0.0), Vector3.RIGHT, 0.014, 6)
	kit.tube(&"black", 0.024, 0.1, line + Vector3(0.62 + barrel, 0.0, 0.0), Vector3.RIGHT, -1.0, 6)
	if long:
		kit.box(&"gear", Vector3(0.14, 0.14, 0.1), line + Vector3(0.42, -0.11, 0.02), Vector3.ZERO, 0.02)
		for side: float in [-1.0, 1.0]:
			kit.tube(&"black", 0.01, 0.26, line + Vector3(0.9, -0.05, 0.03 * side), Vector3(1.0, -0.25, 0.1 * side), -1.0, 5)
	else:
		kit.box(&"black", Vector3(0.06, 0.17, 0.035), line + Vector3(0.43, -0.11, 0.0), Vector3(0.0, 0.0, 0.2), 0.008)


## Steuergerät mit Bildschirm vor der Brust, das Gewehr hängt auf dem Rücken.
static func _controller(body: MeshKit, arms: Array[MeshKit], kit: MeshKit) -> void:
	_arm(arms[0], Vector3(0.0, 1.42, 0.21), Vector3(0.12, 1.16, 0.27), Vector3(0.36, 1.2, 0.15))
	_arm(arms[1], Vector3(0.0, 1.42, -0.21), Vector3(0.12, 1.16, -0.27), Vector3(0.36, 1.2, -0.15))
	kit.box(&"black", Vector3(0.2, 0.05, 0.34), Vector3(0.4, 1.22, 0.0), Vector3(0.0, 0.0, 0.5), 0.015)
	kit.box(&"glass", Vector3(0.14, 0.02, 0.22), Vector3(0.39, 1.25, 0.0), Vector3(0.0, 0.0, 0.5), 0.004)
	for side: float in [-1.0, 1.0]:
		kit.tube(&"black", 0.008, 0.16, Vector3(0.5, 1.33, 0.13 * side), Vector3(0.3, 1.0, 0.0), -1.0, 5)
	body.box(&"black", Vector3(0.05, 0.75, 0.05), Vector3(-0.34, 1.28, 0.02), Vector3(0.5, 0.0, 0.0), 0.012)
	body.tube(&"black", 0.015, 0.36, Vector3(-0.34, 1.75, -0.24), Vector3(0.0, 1.0, -0.55), -1.0, 6)


## Startrohr auf der rechten Schulter, Form und Farbe je nach Typ.
static func _launcher(arms: Array[MeshKit], kit: MeshKit, id: String) -> void:
	_arm(arms[0], Vector3(0.0, 1.42, 0.21), Vector3(0.2, 1.24, 0.3), Vector3(0.36, 1.45, 0.2))
	_arm(arms[1], Vector3(0.0, 1.42, -0.21), Vector3(0.24, 1.26, -0.16), Vector3(0.42, 1.46, 0.06))
	var axis := Vector3(0.05, 1.56, 0.2)
	match id:
		"javelin_team", "ua_javelin_team":
			kit.tube(&"tube", 0.075, 1.15, axis, Vector3.RIGHT, -1.0, 12)
			for x: float in [-0.56, 0.56]:
				kit.tube(&"black", 0.11, 0.14, axis + Vector3(x, 0.0, 0.0), Vector3.RIGHT, -1.0, 12)
			kit.box(&"gear", Vector3(0.3, 0.26, 0.24), axis + Vector3(0.3, -0.05, -0.17), Vector3.ZERO, 0.03)
			kit.tube(&"glass", 0.07, 0.03, axis + Vector3(0.46, -0.03, -0.17), Vector3.RIGHT, -1.0, 12)
		"hj_12_team":
			kit.tube(&"tube", 0.085, 1.2, axis, Vector3.RIGHT, -1.0, 12)
			kit.tube(&"black", 0.1, 0.1, axis + Vector3(0.6, 0.0, 0.0), Vector3.RIGHT, -1.0, 12)
			kit.tube(&"black", 0.1, 0.1, axis + Vector3(-0.6, 0.0, 0.0), Vector3.RIGHT, 0.12, 12)
			kit.box(&"black", Vector3(0.26, 0.2, 0.16), axis + Vector3(0.18, 0.02, -0.16), Vector3.ZERO, 0.03)
			kit.tube(&"glass", 0.055, 0.03, axis + Vector3(0.32, 0.04, -0.16), Vector3.RIGHT, -1.0, 12)
		"mells_team":
			kit.tube(&"tube", 0.09, 1.25, axis, Vector3.RIGHT, -1.0, 8)
			for x: float in [-0.6, 0.0, 0.6]:
				kit.tube(&"gear", 0.112, 0.09, axis + Vector3(x, 0.0, 0.0), Vector3.RIGHT, -1.0, 8)
			kit.box(&"black", Vector3(0.34, 0.24, 0.22), axis + Vector3(0.24, -0.06, -0.19), Vector3.ZERO, 0.03)
			kit.tube(&"glass", 0.065, 0.03, axis + Vector3(0.42, -0.04, -0.19), Vector3.RIGHT, -1.0, 12)
		"konkurs_team":
			# Kurzes dickes Rohr mit Wülsten an den Enden, daneben das Periskop
			kit.tube(&"tube", 0.085, 1.1, axis, Vector3.RIGHT, -1.0, 14)
			for x: float in [-0.52, 0.52]:
				kit.tube(&"tube", 0.105, 0.1, axis + Vector3(x, 0.0, 0.0), Vector3.RIGHT, -1.0, 14)
			kit.tube(&"black", 0.09, 0.04, axis + Vector3(0.58, 0.0, 0.0), Vector3.RIGHT, -1.0, 14)
			kit.box(&"gear", Vector3(0.18, 0.3, 0.14), axis + Vector3(0.12, 0.06, -0.17), Vector3.ZERO, 0.025)
			kit.tube(&"glass", 0.05, 0.03, axis + Vector3(0.22, 0.15, -0.17), Vector3.RIGHT, -1.0, 12)
		_:
			# Kornet: langes glattes Rohr, darunter das Zielgerät
			kit.tube(&"tube", 0.082, 1.35, axis, Vector3.RIGHT, -1.0, 14)
			kit.tube(&"black", 0.09, 0.05, axis + Vector3(0.68, 0.0, 0.0), Vector3.RIGHT, -1.0, 14)
			kit.tube(&"tube", 0.095, 0.16, axis + Vector3(-0.65, 0.0, 0.0), Vector3.RIGHT, -1.0, 14)
			kit.box(&"gear", Vector3(0.3, 0.2, 0.18), axis + Vector3(0.2, -0.15, -0.12), Vector3.ZERO, 0.025)
			kit.tube(&"glass", 0.055, 0.03, axis + Vector3(0.36, -0.15, -0.12), Vector3.RIGHT, -1.0, 12)


static func _arm(kit: MeshKit, shoulder: Vector3, elbow: Vector3, hand: Vector3) -> void:
	kit.ball(&"cloth", Vector3.ONE * 0.078, shoulder, 8)
	kit.tube(&"cloth", 0.068, shoulder.distance_to(elbow), (shoulder + elbow) / 2.0, elbow - shoulder, 0.053, 8)
	kit.tube(&"cloth", 0.053, elbow.distance_to(hand), (elbow + hand) / 2.0, hand - elbow, 0.042, 8)
	kit.ball(&"black", Vector3.ONE * 0.05, hand, 8)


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
