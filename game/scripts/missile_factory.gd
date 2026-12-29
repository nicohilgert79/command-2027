# SPDX-License-Identifier: GPL-3.0-or-later
class_name MissileFactory
extends RefCounted
## Baut die Geschosse der Schläge, also Marschflugkörper, Raketen und Drohnen, und was unter den
## Flugzeugen hängt. Vorne ist +x.

## So fliegt ein Geschoss: `CRUISE` niedrig und eben mit Sturz am Ende, `ROCKET` steil von oben,
## `DRONE` dicht über dem Boden, `FALL` wie eine Bombe und `AIR` geradewegs vom Flugzeug zum Ziel.
enum Course { CRUISE, ROCKET, DRONE, FALL, AIR }

## Nach Kennung der Waffe. Maße in Metern: `length`, `radius` des Rumpfs und `span` der Flügel.
## Kleine Geschosse sind mit `scale` vergrößert, sonst sähe man sie nicht.
const SHAPES: Dictionary[String, Dictionary] = {
	"fpv": {course = Course.DRONE, scale = 3.4},
	"archer": {course = Course.DRONE, scale = 3.2, color = Color(0.16, 0.17, 0.15)},
	"vt_40": {course = Course.DRONE, scale = 3.2},
	"vykhor": {course = Course.DRONE, scale = 3.4},
	"hx_2": {course = Course.DRONE, form = "motors", length = 1.15, radius = 0.06, span = 1.05, scale = 1.9, color = Color(0.17, 0.18, 0.18)},
	"ch_901": {course = Course.DRONE, form = "tandem", length = 1.2, radius = 0.075, span = 1.4, scale = 1.9, color = Color(0.42, 0.44, 0.36)},
	"himars": {course = Course.ROCKET, length = 3.95, radius = 0.114, scale = 1.5, color = Color(0.36, 0.38, 0.3)},
	"storm_shadow": {course = Course.CRUISE, length = 5.1, radius = 0.3, span = 3.0, body = "box", scale = 1.35, color = Color(0.44, 0.47, 0.48)},
	"flamingo": {course = Course.CRUISE, length = 12.0, radius = 0.5, span = 6.0, body = "round", engine = "top", scale = 1.0, color = Color(0.4, 0.42, 0.42)},
	"tomahawk": {course = Course.CRUISE, length = 5.6, radius = 0.26, span = 2.7, body = "round", engine = "belly", scale = 1.35, color = Color(0.5, 0.52, 0.53)},
	"cj_10": {course = Course.CRUISE, length = 6.2, radius = 0.3, span = 3.0, body = "round", engine = "belly", scale = 1.3, color = Color(0.32, 0.36, 0.28)},
	"taurus": {course = Course.CRUISE, length = 5.1, radius = 0.42, span = 2.1, body = "box", scale = 1.35, color = Color(0.36, 0.38, 0.37)},
	"mars_ii": {course = Course.ROCKET, length = 3.95, radius = 0.114, scale = 1.5, color = Color(0.3, 0.33, 0.24)},
	"phl_16": {course = Course.ROCKET, length = 7.5, radius = 0.185, scale = 1.0, color = Color(0.34, 0.38, 0.27)},
	"tornado_s": {course = Course.ROCKET, length = 7.6, radius = 0.15, scale = 1.0, color = Color(0.3, 0.33, 0.25)},
	"iskander": {course = Course.ROCKET, length = 7.3, radius = 0.46, scale = 1.0, body = "cone", color = Color(0.28, 0.31, 0.23)},
	"switchblade": {course = Course.DRONE, form = "tandem", length = 1.3, radius = 0.075, span = 1.5, scale = 2.4, color = Color(0.3, 0.32, 0.28)},
	"warmate": {course = Course.DRONE, form = "vee", length = 1.1, radius = 0.07, span = 1.6, scale = 2.4, color = Color(0.45, 0.47, 0.46)},
	"asn_301": {course = Course.DRONE, form = "delta", length = 2.5, radius = 0.16, span = 2.2, scale = 1.5, color = Color(0.4, 0.42, 0.33)},
	"lancet": {course = Course.DRONE, form = "cross", length = 1.65, radius = 0.075, span = 1.0, scale = 2.2, color = Color(0.5, 0.51, 0.5)},
	# Bewaffnung der Flugzeuge im Maßstab ihrer Träger, dünne Raketen etwas dicker
	"gbu_31": {course = Course.FALL, form = "bomb", length = 3.9, radius = 0.25, scale = 0.68, color = Color(0.27, 0.29, 0.27)},
	"gbu_54": {course = Course.FALL, form = "bomb", length = 2.4, radius = 0.18, scale = 0.72, color = Color(0.3, 0.33, 0.27)},
	"fab_500": {course = Course.FALL, form = "bomb", length = 3.0, radius = 0.24, span = 2.2, scale = 0.72, color = Color(0.36, 0.4, 0.38)},
	"kd_88": {course = Course.AIR, form = "missile", length = 4.7, radius = 0.2, scale = 0.68, color = Color(0.72, 0.73, 0.71)},
	"aasm": {course = Course.AIR, form = "missile", length = 3.1, radius = 0.17, scale = 0.72, color = Color(0.5, 0.53, 0.5)},
	"aim_120": {course = Course.AIR, form = "missile", length = 3.66, radius = 0.12, scale = 0.68, color = Color(0.66, 0.67, 0.67)},
	"meteor": {course = Course.AIR, form = "missile", length = 3.65, radius = 0.12, scale = 0.68, ramjet = true, color = Color(0.6, 0.62, 0.62)},
	"pl_15": {course = Course.AIR, form = "missile", length = 4.0, radius = 0.13, scale = 0.68, color = Color(0.72, 0.73, 0.73)},
	"r_77_1": {course = Course.AIR, form = "missile", length = 3.7, radius = 0.12, scale = 0.68, color = Color(0.7, 0.71, 0.7)},
	# Munition der Geschütze, nur für die Bilder in der Entwicklung
	"m829a4": {form = "dart", length = 0.9, radius = 0.016, scale = 4.0, color = Color(0.2, 0.2, 0.21)},
	"dm63": {form = "dart", length = 0.75, radius = 0.017, scale = 4.6, color = Color(0.13, 0.14, 0.15)},
	"excalibur": {form = "shell", length = 1.0, radius = 0.0775, scale = 3.6, color = Color(0.3, 0.33, 0.22)},
	"smart_155": {form = "shell", length = 0.9, radius = 0.0775, scale = 3.8, blunt = true, color = Color(0.27, 0.31, 0.2)},
	"ws_35": {form = "shell", length = 1.0, radius = 0.0775, scale = 3.6, color = Color(0.42, 0.44, 0.33)},
	"krasnopol": {form = "shell", length = 1.3, radius = 0.076, scale = 2.9, color = Color(0.25, 0.28, 0.2)},
}
## Eine Salve besteht aus denselben Geschossen wie der einzelne Schlag.
const SALVO := "_salvo"


static func has(id: String) -> bool:
	return SHAPES.has(id.trim_suffix(SALVO))


## Modell einer Waffe: `mesh`, `course` und `tail`, die Stelle des Triebwerks.
static func build(id: String) -> Dictionary:
	var shape := SHAPES[id.trim_suffix(SALVO)]
	var kit := MeshKit.new()
	kit.mud_height = 0.0
	kit.place(Transform3D(Basis.from_scale(Vector3.ONE * float(shape.scale)), Vector3.ZERO))
	match shape.get("form", ""):
		"dart":
			_dart(kit, shape)
		"shell":
			_shell(kit, shape)
		"tandem", "vee", "delta", "cross", "motors":
			_loiterer(kit, shape)
		"bomb":
			_bomb(kit, shape)
		"missile":
			_air_missile(kit, shape)
		_:
			match shape.course:
				Course.DRONE:
					_quadcopter(kit)
				Course.ROCKET:
					_rocket(kit, shape)
				_:
					_cruise(kit, shape)
	return {
		mesh = kit.finish(_materials(shape.get("color", Color(0.12, 0.12, 0.125)))),
		course = shape.get("course", Course.DRONE),
		tail = float(shape.get("length", 0.3)) / 2.0 * float(shape.scale),
	}


static func _materials(color: Color) -> Dictionary[StringName, Material]:
	var result: Dictionary[StringName, Material] = {}
	var tones := {&"body": color, &"shade": color * 0.7, &"dark": Color(0.03, 0.03, 0.032), &"metal": Color(0.3, 0.3, 0.29), &"mark": Color(0.75, 0.6, 0.12), &"olive": Color(0.24, 0.27, 0.16), &"glass": Color(0.05, 0.07, 0.08)}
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
	if shape.get("body", "") == "cone":
		# Ballistische Rakete: schlanker Kegel auf kurzem Zylinder, vier kleine Ruder
		kit.tube(&"body", radius, half * 1.1, Vector3(-half * 0.45, 0.0, 0.0), Vector3.RIGHT, -1.0, 24)
		kit.tube(&"body", radius, half * 0.8, Vector3(half * 0.5, 0.0, 0.0), Vector3.RIGHT, radius * 0.4, 24)
		kit.tube(&"shade", radius * 0.4, half * 0.1, Vector3(half * 0.95, 0.0, 0.0), Vector3.RIGHT, 0.03, 20)
		for x: float in [half * 0.1, -half * 0.35]:
			kit.tube(&"shade", radius * 1.006, 0.06, Vector3(x, 0.0, 0.0), Vector3.RIGHT, -1.0, 24)
		for i in 4:
			var turn := i * TAU / 4.0 + TAU / 8.0
			var out := Vector3(0.0, cos(turn), sin(turn))
			kit.wing(&"shade", [out * radius + Vector3(-half + 0.7, 0, 0), out * radius * 1.75 + Vector3(-half + 0.2, 0, 0),
				out * radius * 1.75 + Vector3(-half, 0, 0), out * radius + Vector3(-half, 0, 0)], 0.04)
		kit.tube(&"dark", radius * 0.75, 0.05, Vector3(-half - 0.02, 0.0, 0.0), Vector3.LEFT, -1.0, 20)
		kit.tube(&"glow", radius * 0.6, 1.8, Vector3(-half - 0.9, 0.0, 0.0), Vector3.LEFT, 0.03, 14)
		return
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
	elif shape.get("engine", "") == "belly":
		# Lufteinlauf unter dem Heck
		kit.box(&"shade", Vector3(half * 0.24, radius * 0.7, radius * 0.9), Vector3(-half * 0.42, -radius * 1.15, 0.0), Vector3.ZERO, 0.03)
		kit.box(&"dark", Vector3(0.02, radius * 0.5, radius * 0.7), Vector3(-half * 0.3 + 0.01, -radius * 1.18, 0.0), Vector3.ZERO, 0.005)
	kit.tube(&"dark", radius * 0.42, 0.04, nozzle, Vector3.LEFT, -1.0, 14)
	kit.tube(&"glow", radius * 0.3, 0.3, nozzle - Vector3(0.12, 0.0, 0.0), Vector3.LEFT, 0.02, 10)


## Lauernde Munition mit Propeller am Heck. `form` ist die Anordnung der Flügel.
static func _loiterer(kit: MeshKit, shape: Dictionary) -> void:
	var half: float = shape.length / 2.0
	var radius: float = shape.radius
	var span: float = shape.span / 2.0
	kit.tube(&"body", radius, half * 1.6, Vector3(-half * 0.1, 0.0, 0.0), Vector3.RIGHT, -1.0, 16)
	kit.tube(&"body", radius, half * 0.2, Vector3(-half * 0.95, 0.0, 0.0), Vector3.LEFT, radius * 0.5, 16)
	kit.ball(&"glass" if shape.form == "delta" else &"dark", Vector3(half * 0.3, radius * 0.96, radius * 0.96), Vector3(half * 0.7, 0.0, 0.0), 14)
	kit.tube(&"mark", radius * 1.02, 0.03, Vector3(half * 0.35, 0.0, 0.0), Vector3.RIGHT, -1.0, 16)
	match shape.form:
		"tandem":
			# Zwei Paar gerade Klappflügel, dazwischen glattes Rohr
			for set: Array in [[half * 0.35, radius, 1.0], [-half * 0.55, radius * 0.6, 0.82]]:
				for flank: float in [-1.0, 1.0]:
					kit.wing(&"shade", [Vector3(set[0] + 0.05, set[1], 0.0), Vector3(set[0] + 0.03, set[1], span * set[2] * flank),
						Vector3(set[0] - 0.05, set[1], span * set[2] * flank), Vector3(set[0] - 0.05, set[1], 0.0)], 0.01)
			for flank: float in [-1.0, 1.0]:
				kit.box(&"shade", Vector3(0.12, 0.2, 0.01), Vector3(-half * 0.8, 0.1, radius * 1.1 * flank), Vector3(0.25 * flank, 0.0, 0.0), 0.002)
		"vee":
			for flank: float in [-1.0, 1.0]:
				kit.wing(&"shade", [Vector3(0.16, radius, 0.0), Vector3(0.1, radius + 0.03, span * flank), Vector3(0.0, radius + 0.03, span * flank), Vector3(-0.04, radius, 0.0)], 0.014)
				kit.wing(&"shade", [Vector3(-half * 0.62, 0.02, 0.0), Vector3(-half * 0.82, 0.26, 0.24 * flank), Vector3(-half * 1.0, 0.26, 0.24 * flank), Vector3(-half * 0.92, 0.02, 0.0)], 0.01)
		"delta":
			# Dreieckiger Flügel mit senkrechten Endscheiben
			for flank: float in [-1.0, 1.0]:
				kit.wing(&"shade", [Vector3(half * 0.45, 0.0, 0.0), Vector3(-half * 0.55, 0.0, span * flank), Vector3(-half * 0.92, 0.0, span * flank), Vector3(-half * 0.92, 0.0, 0.0)], 0.05)
				kit.wing(&"body", [Vector3(-half * 0.5, -0.12, span * flank), Vector3(-half * 0.7, 0.28, span * flank), Vector3(-half * 0.98, 0.28, span * flank), Vector3(-half * 0.95, -0.12, span * flank)], 0.02)
		"cross":
			# Zwei Flügelkreuze in X-Stellung, das vordere größer
			for set: Array in [[half * 0.28, 1.0], [-half * 0.62, 0.62]]:
				for i in 4:
					var turn := TAU / 8.0 + i * TAU / 4.0
					var out := Vector3(0.0, sin(turn), cos(turn))
					var x: float = set[0]
					kit.wing(&"shade", [out * radius + Vector3(x + 0.12, 0, 0), out * span * float(set[1]) + Vector3(x + 0.02, 0, 0),
						out * span * float(set[1]) + Vector3(x - 0.08, 0, 0), out * radius + Vector3(x - 0.1, 0, 0)], 0.012)
		"motors":
			# Ein Flügelkreuz am Heck, an jedem Ende ein Motor mit Druckpropeller
			for i in 4:
				var turn := TAU / 8.0 + i * TAU / 4.0
				var out := Vector3(0.0, sin(turn), cos(turn))
				var end := out * span * 0.62 + Vector3(-half * 0.62, 0, 0)
				kit.wing(&"shade", [out * radius + Vector3(-half * 0.2, 0, 0), end + Vector3(0.05, 0, 0), end + Vector3(-0.05, 0, 0), out * radius + Vector3(-half * 0.75, 0, 0)], 0.012)
				kit.tube(&"dark", 0.02, 0.12, end, Vector3.RIGHT, -1.0, 10)
				kit.tube(&"blur", 0.12, 0.004, end + Vector3(-0.07, 0, 0), Vector3.RIGHT, -1.0, 18)
			return
	kit.tube(&"blur", minf(span * 0.32, 0.3), 0.004, Vector3(-half * 1.08, 0.0, 0.0), Vector3.RIGHT, -1.0, 20)
	kit.box(&"dark", Vector3(0.012, minf(span * 0.6, 0.55), 0.03), Vector3(-half * 1.08, 0.0, 0.0), Vector3(0.6, 0.0, 0.0), 0.002)


## Bombe mit Lenksatz am Heck. Mit `span` hat sie ausgeklappte Gleitflügel auf dem Rücken.
static func _bomb(kit: MeshKit, shape: Dictionary) -> void:
	var half: float = shape.length / 2.0
	var radius: float = shape.radius
	kit.spine(&"body", [
		[half, 0.0, radius * 0.14, radius * 0.14], [half * 0.86, 0.0, radius * 0.5, radius * 0.5], [half * 0.6, 0.0, radius * 0.86, radius * 0.86],
		[half * 0.3, 0.0, radius, radius], [-half * 0.2, 0.0, radius, radius], [-half * 0.5, 0.0, radius * 0.82, radius * 0.82],
	], 0.0, 18)
	kit.tube(&"shade", radius * 0.8, half * 0.5, Vector3(-half * 0.75, 0.0, 0.0), Vector3.LEFT, radius * 0.6, 14)
	kit.tube(&"mark", radius * 0.72, 0.05, Vector3(half * 0.72, 0.0, 0.0), Vector3.RIGHT, -1.0, 18)
	for i in 4:
		var turn := i * TAU / 4.0 + TAU / 8.0
		var out := Vector3(0.0, cos(turn), sin(turn))
		kit.wing(&"shade", [out * radius * 0.6 + Vector3(-half * 0.62, 0, 0), out * radius * 1.9 + Vector3(-half * 0.8, 0, 0),
			out * radius * 1.9 + Vector3(-half, 0, 0), out * radius * 0.6 + Vector3(-half, 0, 0)], 0.03)
		# Leisten am Rumpf für den Auftrieb
		kit.box(&"shade", Vector3(half * 0.7, 0.05, 0.03), out * radius * 1.08 + Vector3(half * 0.02, 0, 0), Vector3(turn, 0.0, 0.0), 0.005)
	if shape.has("span"):
		kit.box(&"metal", Vector3(half * 0.9, radius * 0.5, radius * 0.7), Vector3(-half * 0.05, radius * 1.15, 0.0), Vector3.ZERO, 0.02)
		for flank: float in [-1.0, 1.0]:
			kit.wing(&"metal", [Vector3(half * 0.3, radius * 1.3, 0.0), Vector3(-half * 0.1, radius * 1.3, shape.span / 2.0 * flank),
				Vector3(-half * 0.3, radius * 1.3, shape.span / 2.0 * flank), Vector3(half * 0.02, radius * 1.3, 0.0)], 0.04)


## Lenkwaffe eines Flugzeugs mit Flügelkreuz in der Mitte und Rudern am Heck
static func _air_missile(kit: MeshKit, shape: Dictionary) -> void:
	var half: float = shape.length / 2.0
	var radius: float = shape.radius
	kit.tube(&"body", radius, half * 1.76, Vector3(-half * 0.12, 0.0, 0.0), Vector3.RIGHT, -1.0, 14)
	kit.spine(&"shade", [[half, 0.0, 0.01, 0.01], [half * 0.92, 0.0, radius * 0.55, radius * 0.55], [half * 0.76, 0.0, radius, radius]], 0.0, 14)
	kit.tube(&"mark", radius * 1.03, 0.06, Vector3(half * 0.5, 0.0, 0.0), Vector3.RIGHT, -1.0, 14)
	for i in 4:
		var turn := i * TAU / 4.0 + TAU / 8.0
		var out := Vector3(0.0, cos(turn), sin(turn))
		kit.wing(&"shade", [out * radius + Vector3(half * 0.12, 0, 0), out * radius * 2.6 + Vector3(-half * 0.08, 0, 0),
			out * radius * 2.6 + Vector3(-half * 0.16, 0, 0), out * radius + Vector3(-half * 0.16, 0, 0)], 0.02)
		kit.wing(&"shade", [out * radius + Vector3(-half * 0.76, 0, 0), out * radius * 2.9 + Vector3(-half * 0.92, 0, 0),
			out * radius * 2.9 + Vector3(-half, 0, 0), out * radius + Vector3(-half, 0, 0)], 0.02)
	if shape.get("ramjet", false):
		for flank: float in [-1.0, 1.0]:
			kit.box(&"shade", Vector3(half * 0.9, radius * 0.9, radius * 0.8), Vector3(-half * 0.35, -radius * 0.8, radius * 0.9 * flank), Vector3.ZERO, 0.01)
	kit.tube(&"dark", radius * 0.7, 0.05, Vector3(-half - 0.02, 0.0, 0.0), Vector3.LEFT, -1.0, 12)


## Pfeilgeschoss: langer Stab mit Leitwerk, in der Mitte der Treibspiegel, der sich im Flug löst.
static func _dart(kit: MeshKit, shape: Dictionary) -> void:
	var half: float = shape.length / 2.0
	var radius: float = shape.radius
	kit.tube(&"body", radius, half * 1.75, Vector3(-half * 0.08, 0.0, 0.0), Vector3.RIGHT, -1.0, 14)
	kit.tube(&"metal", radius, half * 0.2, Vector3(half * 0.9, 0.0, 0.0), Vector3.RIGHT, 0.001, 14)
	for i in 5:
		var turn := i * TAU / 5.0
		var out := Vector3(0.0, cos(turn), sin(turn))
		kit.wing(&"metal", [Vector3(-half * 0.68, 0, 0), out * radius * 3.4 + Vector3(-half * 0.92, 0, 0), out * radius * 3.4 + Vector3(-half, 0, 0), Vector3(-half, 0, 0)], 0.003)
	for i in 3:
		var turn := i * TAU / 3.0 + 0.5
		var out := Vector3(0.0, cos(turn), sin(turn))
		kit.place(Transform3D(Basis.from_scale(Vector3.ONE * float(shape.scale)) * Basis(Vector3.RIGHT, turn), out * radius * 1.2 * float(shape.scale)))
		kit.spine(&"shade", [[half * 0.42, 0.016, 0.014, 0.012], [half * 0.3, 0.036, 0.04, 0.026, 3.0], [half * 0.18, 0.024, 0.026, 0.018, 3.0], [-half * 0.12, 0.024, 0.026, 0.018, 3.0], [-half * 0.22, 0.036, 0.042, 0.028, 3.0], [-half * 0.42, 0.012, 0.012, 0.01]], 0.0, 12)
	kit.place(Transform3D(Basis.from_scale(Vector3.ONE * float(shape.scale)), Vector3.ZERO))


## Granate mit Führungsband, gelenkte mit Rudern vorne und Leitwerk hinten.
static func _shell(kit: MeshKit, shape: Dictionary) -> void:
	var half: float = shape.length / 2.0
	var radius: float = shape.radius
	var blunt: bool = shape.get("blunt", false)
	kit.tube(&"body", radius, half * 1.1, Vector3(-half * 0.4, 0.0, 0.0), Vector3.RIGHT, -1.0, 24)
	kit.spine(&"body", [[half * 0.15, 0.0, radius, radius], [half * 0.45, 0.0, radius * 0.86, radius * 0.86], [half * 0.72, 0.0, radius * 0.6, radius * 0.6], [half * 0.92, 0.0, radius * 0.34, radius * 0.34]], 0.0, 24)
	kit.tube(&"metal", radius * 0.36, half * 0.12, Vector3(half * 0.95, 0.0, 0.0), Vector3.RIGHT, radius * 0.12, 16)
	kit.tube(&"mark", radius * 1.02, 0.02, Vector3(half * 0.02, 0.0, 0.0), Vector3.RIGHT, -1.0, 24)
	kit.tube(&"metal", radius * 1.03, 0.03, Vector3(-half * 0.72, 0.0, 0.0), Vector3.RIGHT, -1.0, 24)
	if blunt:
		for x: float in [-half * 0.5, -half * 0.2]:
			kit.tube(&"shade", radius * 1.012, 0.012, Vector3(x, 0.0, 0.0), Vector3.RIGHT, -1.0, 24)
		return
	for i in 4:
		var turn := i * TAU / 4.0 + 0.4
		var out := Vector3(0.0, cos(turn), sin(turn))
		kit.wing(&"metal", [out * radius * 0.5 + Vector3(half * 0.72, 0, 0), out * radius * 1.75 + Vector3(half * 0.62, 0, 0), out * radius * 1.75 + Vector3(half * 0.54, 0, 0), out * radius * 0.7 + Vector3(half * 0.54, 0, 0)], 0.006)
		kit.wing(&"metal", [out * radius * 0.9 + Vector3(-half * 0.74, 0, 0), out * radius * 2.4 + Vector3(-half * 0.98, 0, 0), out * radius * 2.4 + Vector3(-half * 1.12, 0, 0), out * radius * 0.9 + Vector3(-half * 0.95, 0, 0)], 0.006)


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
