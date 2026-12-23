# SPDX-License-Identifier: GPL-3.0-or-later
class_name MissileFactory
extends RefCounted
## Baut die Geschosse der Schläge: Marschflugkörper, Raketen und Drohnen. Vorne ist +x.

## So fliegt ein Geschoss: `CRUISE` niedrig und eben mit Sturz am Ende, `ROCKET` steil von oben,
## `DRONE` dicht über dem Boden.
enum Course { CRUISE, ROCKET, DRONE }

## Nach Kennung der Waffe. Maße in Metern: `length`, `radius` des Rumpfs und `span` der Flügel.
## Kleine Geschosse sind mit `scale` vergrößert, sonst sähe man sie nicht.
const SHAPES: Dictionary[String, Dictionary] = {
	"fpv": {course = Course.DRONE, scale = 3.4},
	"himars": {course = Course.ROCKET, length = 3.95, radius = 0.114, scale = 1.5, color = Color(0.36, 0.38, 0.3)},
	"storm_shadow": {course = Course.CRUISE, length = 5.1, radius = 0.3, span = 3.0, body = "box", scale = 1.35, color = Color(0.44, 0.47, 0.48)},
	"flamingo": {course = Course.CRUISE, length = 12.0, radius = 0.5, span = 6.0, body = "round", engine = "top", scale = 1.0, color = Color(0.4, 0.42, 0.42)},
}


static func has(id: String) -> bool:
	return SHAPES.has(id)


## Modell einer Waffe: `mesh`, `course` und `tail`, die Stelle des Triebwerks.
static func build(id: String) -> Dictionary:
	var shape := SHAPES[id]
	var kit := MeshKit.new()
	kit.mud_height = 0.0
	kit.place(Transform3D(Basis.from_scale(Vector3.ONE * float(shape.scale)), Vector3.ZERO))
	match shape.course:
		Course.DRONE:
			_quadcopter(kit)
		Course.ROCKET:
			_rocket(kit, shape)
		_:
			_cruise(kit, shape)
	return {
		mesh = kit.finish(_materials(shape.get("color", Color(0.12, 0.12, 0.125)))),
		course = shape.course,
		tail = float(shape.get("length", 0.3)) / 2.0 * float(shape.scale),
	}


static func _materials(color: Color) -> Dictionary[StringName, Material]:
	var result: Dictionary[StringName, Material] = {}
	var tones := {&"body": color, &"shade": color * 0.7, &"dark": Color(0.03, 0.03, 0.032), &"metal": Color(0.3, 0.3, 0.29), &"mark": Color(0.75, 0.6, 0.12), &"olive": Color(0.24, 0.27, 0.16)}
	for key: StringName in tones:
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(tones[key], 1.0)
		material.roughness = 0.45 if key == &"metal" else 0.65
		material.metallic = 0.6 if key == &"metal" else 0.0
		result[key] = material
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Color(1.0, 0.6, 0.25) * 4.0
	result[&"glow"] = glow
	var blur := StandardMaterial3D.new()
	blur.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	blur.albedo_color = Color(0.1, 0.1, 0.1, 0.28)
	blur.cull_mode = BaseMaterial3D.CULL_DISABLED
	result[&"blur"] = blur
	return result


static func _rocket(kit: MeshKit, shape: Dictionary) -> void:
	var half: float = shape.length / 2.0
	var radius: float = shape.radius
	var nose := radius * 5.0
	kit.tube(&"body", radius, half * 2.0 - nose, Vector3(-nose / 2.0, 0.0, 0.0), Vector3.RIGHT, -1.0, 16)
	kit.tube(&"shade", radius, nose, Vector3(half - nose / 2.0, 0.0, 0.0), Vector3.RIGHT, 0.012, 16)
	kit.tube(&"mark", radius * 1.02, 0.05, Vector3(half - nose - 0.1, 0.0, 0.0), Vector3.RIGHT, -1.0, 16)
	for i in 4:
		var turn := i * TAU / 4.0
		var out := Vector3(0.0, cos(turn), sin(turn))
		kit.wing(&"shade", [out * radius + Vector3(half - nose - 0.05, 0, 0), out * radius * 2.3 + Vector3(half - nose - 0.22, 0, 0),
			out * radius * 2.3 + Vector3(half - nose - 0.3, 0, 0), out * radius + Vector3(half - nose - 0.3, 0, 0)], 0.012)
		kit.wing(&"shade", [out * radius + Vector3(-half + 0.42, 0, 0), out * radius * 3.4 + Vector3(-half + 0.14, 0, 0),
			out * radius * 3.4 + Vector3(-half, 0, 0), out * radius + Vector3(-half, 0, 0)], 0.014)
	kit.tube(&"dark", radius * 0.8, 0.04, Vector3(-half - 0.02, 0.0, 0.0), Vector3.LEFT, -1.0, 14)
	kit.tube(&"glow", radius * 0.7, 0.7, Vector3(-half - 0.36, 0.0, 0.0), Vector3.LEFT, 0.01, 10)


static func _cruise(kit: MeshKit, shape: Dictionary) -> void:
	var half: float = shape.length / 2.0
	var radius: float = shape.radius
	var span: float = shape.span / 2.0
	if shape.body == "box":
		# Kantiger Rumpf mit spitzer Nase, damit das Radar ihn schlecht sieht
		kit.spine(&"body", [
			[half, 0.0, 0.02, 0.02, 2.0], [half - 0.5, 0.0, radius * 0.6, radius * 0.55, 3.0], [half - 1.2, 0.0, radius, radius * 0.95, 5.0],
			[-half + 0.7, 0.0, radius, radius * 0.95, 5.0], [-half, 0.05, radius * 0.7, radius * 0.6, 4.0],
		], 0.0, 20)
		kit.box(&"dark", Vector3(0.5, 0.1, radius * 1.1), Vector3(-half * 0.35, -radius - 0.02, 0.0), Vector3.ZERO, 0.02)
	else:
		var tip := radius * 2.6
		kit.tube(&"body", radius, half * 2.0 - tip - radius, Vector3((radius - tip) / 2.0, 0.0, 0.0), Vector3.RIGHT, -1.0, 24)
		kit.spine(&"shade", [[half, 0.0, 0.03, 0.03], [half - tip * 0.3, 0.0, radius * 0.6, radius * 0.6], [half - tip * 0.65, 0.0, radius * 0.88, radius * 0.88], [half - tip, 0.0, radius, radius]], 0.0, 24)
		kit.tube(&"shade", radius, radius, Vector3(-half + radius / 2.0, 0.0, 0.0), Vector3.LEFT, radius * 0.55, 24)
		for x: float in [half * 0.42, -half * 0.45]:
			kit.tube(&"mark", radius * 1.006, 0.05, Vector3(x, 0.0, 0.0), Vector3.RIGHT, -1.0, 24)
	var chord := float(shape.length) * (0.1 if shape.body == "round" else 0.13)
	var root := 0.0 if shape.body == "round" else 0.25
	for flank: float in [-1.0, 1.0]:
		kit.wing(&"body", [Vector3(root + chord * 0.6, 0.0, radius * 0.7 * flank), Vector3(root - chord * 0.1, 0.02, span * flank),
			Vector3(root - chord * 0.65, 0.02, span * flank), Vector3(root - chord * 0.6, 0.0, radius * 0.7 * flank)], 0.05)
		# Leitwerk
		kit.wing(&"shade", [Vector3(-half + chord * 0.95, 0.0, radius * 0.6 * flank), Vector3(-half + chord * 0.4, 0.05, span * 0.42 * flank),
			Vector3(-half + 0.05, 0.05, span * 0.42 * flank), Vector3(-half + 0.05, 0.0, radius * 0.6 * flank)], 0.04)
		if shape.body == "box":
			kit.wing(&"shade", [Vector3(-half + chord * 0.9, radius * 0.6, radius * 0.7 * flank), Vector3(-half + chord * 0.35, radius * 2.0, radius * 1.1 * flank),
				Vector3(-half + 0.08, radius * 2.0, radius * 1.1 * flank), Vector3(-half + 0.08, radius * 0.6, radius * 0.7 * flank)], 0.04)
	if shape.body == "round":
		kit.wing(&"shade", [Vector3(-half + chord, radius * 0.6, 0.0), Vector3(-half + chord * 0.4, radius * 3.0, 0.0),
			Vector3(-half + 0.05, radius * 3.0, 0.0), Vector3(-half + 0.05, radius * 0.6, 0.0)], 0.05)
	var nozzle := Vector3(-half, 0.0, 0.0)
	if shape.get("engine", "") == "top":
		# Das Triebwerk sitzt in einer Gondel auf dem Heck.
		var at := Vector3(-half * 0.55, radius * 2.05, 0.0)
		kit.tube(&"shade", radius * 0.72, half * 0.42, at, Vector3.RIGHT, -1.0, 20)
		kit.tube(&"dark", radius * 0.6, 0.03, at + Vector3(half * 0.21 + 0.01, 0.0, 0.0), Vector3.RIGHT, -1.0, 20)
		kit.tube(&"metal", radius * 0.72, half * 0.12, at - Vector3(half * 0.27, 0.0, 0.0), Vector3.LEFT, radius * 0.45, 20)
		kit.box(&"shade", Vector3(half * 0.3, radius * 0.7, 0.14), at - Vector3(0.0, radius * 0.9, 0.0))
		nozzle = at - Vector3(half * 0.33, 0.0, 0.0)
	kit.tube(&"dark", radius * 0.42, 0.04, nozzle, Vector3.LEFT, -1.0, 14)
	kit.tube(&"glow", radius * 0.3, 0.3, nozzle - Vector3(0.12, 0.0, 0.0), Vector3.LEFT, 0.02, 10)


## Kleine Drohne mit vier Rotoren, unter dem Rahmen ein Gefechtskopf mit Hohlladung.
static func _quadcopter(kit: MeshKit) -> void:
	kit.box(&"dark", Vector3(0.2, 0.012, 0.07), Vector3.ZERO)
	for turn: float in [0.7, -0.7]:
		kit.box(&"dark", Vector3(0.42, 0.012, 0.03), Vector3.ZERO, Vector3(0.0, turn, 0.0), 0.002)
		for end: float in [-1.0, 1.0]:
			var tip := Vector3(cos(turn), 0.0, -sin(turn)) * 0.2 * end
			kit.tube(&"metal", 0.016, 0.03, tip + Vector3.UP * 0.02, Vector3.UP, -1.0, 10)
			kit.tube(&"blur", 0.115, 0.003, tip + Vector3.UP * 0.042, Vector3.UP, -1.0, 20)
			kit.box(&"dark", Vector3(0.2, 0.004, 0.018), tip + Vector3.UP * 0.04, Vector3(0.0, turn * 3.0 * end, 0.0), 0.001)
	kit.box(&"shade", Vector3(0.12, 0.04, 0.045), Vector3(-0.02, 0.03, 0.0), Vector3.ZERO, 0.006)
	kit.box(&"mark", Vector3(0.02, 0.042, 0.047), Vector3(-0.02, 0.03, 0.0), Vector3.ZERO, 0.004)
	kit.box(&"dark", Vector3(0.03, 0.03, 0.03), Vector3(0.105, 0.02, 0.0), Vector3(0.0, 0.0, 0.4), 0.004)
	kit.tube(&"olive", 0.042, 0.1, Vector3(0.02, -0.045, 0.0), Vector3.RIGHT, -1.0, 14)
	kit.tube(&"olive", 0.042, 0.13, Vector3(0.135, -0.045, 0.0), Vector3.RIGHT, 0.008, 14)
	kit.tube(&"olive", 0.042, 0.09, Vector3(-0.075, -0.045, 0.0), Vector3.LEFT, 0.014, 14)
