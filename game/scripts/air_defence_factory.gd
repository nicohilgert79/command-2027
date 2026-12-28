# SPDX-License-Identifier: GPL-3.0-or-later
class_name AirDefenceFactory
extends RefCounted
## Baut Flugabwehrpanzer und Startfahrzeuge: Radfahrgestelle und alle Türme, die auch auf der
## Flugabwehrstellung stehen.

const TURRETS: Array[String] = ["sgt_stout", "iris_t_slm", "pgz_09", "pantsir_s1", "osa_akm"]
## Lastwagen wie in `VehicleFactory.WHEELED`. Der Radpanzer hat eine eigene Wanne.
const WHEELED: Dictionary[String, Dictionary] = {
	"sgt_stout": {},
	"osa_akm": {},
	"iris_t_slm": {length = 9.4, width = 2.55, cab = Vector2(2.0, 2.0), slope = 0.18, axles = [0.72, 0.38, -0.42, -0.74]},
	"pantsir_s1": {length = 9.8, width = 2.65, cab = Vector2(2.1, 1.95), slope = 0.3, axles = [0.72, 0.38, -0.38, -0.7]},
}


static func build(id: String, materials: Dictionary[StringName, Material]) -> Dictionary:
	var kit := MeshKit.new()
	var model := {tracked = false}
	if id == "sgt_stout":
		wheeled_armour(kit)
		model.merge({exhaust = [Vector3(1.2, 1.75, 1.42)], gauge = 2.45, track = 0.35, mount = Vector3(-0.5, 2.02, 0.0)})
	elif id == "osa_akm":
		_boat(kit)
		model.merge({exhaust = [Vector3(-2.6, 1.95, -1.3)], gauge = 2.45, track = 0.42, mount = Vector3(-0.55, 1.95, 0.0)})
	else:
		var shape := WHEELED[id]
		var rear := VehicleFactory.truck_chassis(kit, shape)
		var width: float = shape.width
		var front: float = shape.length / 2.0
		var bed := rear - 0.3 + front
		var middle := (rear - 0.3 - front) / 2.0
		kit.box(&"paint", Vector3(bed, 0.32, width), Vector3(middle, 1.42, 0.0), Vector3.ZERO, 0.03)
		for flank: float in [-1.0, 1.0]:
			# Staukästen und Stützen, mit denen sich das Fahrzeug aufbockt
			for i in 3:
				kit.box(&"shade", Vector3(bed * 0.2, 0.42, 0.4), Vector3(middle + (i - 1) * bed * 0.13, 1.1, (width / 2.0 - 0.22) * flank))
			for x: float in [rear - 0.75, -front + 0.4]:
				kit.box(&"metal", Vector3(0.24, 0.7, 0.24), Vector3(x, 1.0, (width / 2.0 + 0.02) * flank))
				kit.tube(&"metal", 0.2, 0.06, Vector3(x, 0.62, (width / 2.0 + 0.02) * flank), Vector3.UP, -1.0, 12)
			kit.box(&"red", Vector3(0.03, 0.09, 0.2), Vector3(-front - 0.02, 1.4, width * 0.4 * flank), Vector3.ZERO, 0.01)
		if id == "iris_t_slm":
			# Aggregat zwischen Fahrerhaus und Startbehältern
			kit.box(&"shade", Vector3(1.0, 1.1, width * 0.86), Vector3(rear - 0.95, 2.1, 0.0), Vector3.ZERO, 0.04)
			for i in 6:
				kit.box(&"dark", Vector3(0.66, 0.05, 0.03), Vector3(rear - 0.95, 1.8 + i * 0.12, width * 0.43 + 0.01), Vector3.ZERO, 0.005)
		model.merge({
			exhaust = [Vector3(rear - 0.14, 2.68, -width * 0.4)], exhaust_up = true, gauge = width - 0.42, track = 0.4,
			mount = Vector3(-2.2 if id == "pantsir_s1" else -2.3, 1.58, 0.0),
		})
	model.hull = kit.finish(materials)
	model.merge(turret(id, materials))
	return model


## Nur der drehbare Teil: `turret`, `muzzle`, `aim` und `fixed` wie in `VehicleFactory.build`.
static func turret(id: String, materials: Dictionary[StringName, Material]) -> Dictionary:
	var kit := MeshKit.new()
	kit.mud_height = 0.0
	var model := {}
	match id:
		"sgt_stout":
			model = _stout(kit)
		"iris_t_slm":
			model = _vertical_launcher(kit)
		"pgz_09":
			model = _twin_guns(kit)
		"pantsir_s1":
			model = _pantsir(kit)
		"osa_akm":
			model = _osa(kit)
	model.turret = kit.finish(materials)
	return model


## Achträdriger Radpanzer, auf Wunsch mit den Radarpaneelen der Flugabwehr.
static func wheeled_armour(kit: MeshKit, has_radar := true) -> void:
	const LENGTH := 6.95
	const WIDTH := 2.72
	const TOP := 2.02
	var front := LENGTH / 2.0
	kit.side_profile(&"paint", [
		Vector2(-front, 0.95), Vector2(-front + 0.25, 0.6), Vector2(front - 1.1, 0.6), Vector2(front, 1.12),
		Vector2(front - 0.25, 1.32), Vector2(front - 1.9, TOP), Vector2(-front, TOP),
	], WIDTH - 0.75, 0.0, 0.04)
	for flank: float in [-1.0, 1.0]:
		# Schräge obere Seitenwand über den Rädern
		kit.side_profile(&"paint", [
			Vector2(-front, 1.22), Vector2(front - 0.35, 1.22), Vector2(front - 1.9, TOP - 0.12), Vector2(-front, TOP - 0.12),
		], 0.4, (WIDTH / 2.0 - 0.2) * flank, 0.05)
		for i in 4:
			VehicleFactory.wheel(kit, Vector3(front - 0.95 - i * 1.52 - (0.12 if i > 1 else 0.0), 0.56, (WIDTH / 2.0 - 0.2) * flank), 0.56, 0.38, flank)
		for i in 5:
			kit.box(&"shade", Vector3(0.92, 0.5, 0.06), Vector3(front - 1.75 - i * 1.0, 1.58, (WIDTH / 2.0 + 0.02) * flank), Vector3.ZERO, 0.015)
		var lamp := Vector3(front - 0.35, 1.28, 0.85 * flank)
		kit.box(&"shade", Vector3(0.22, 0.2, 0.28), lamp)
		kit.box(&"lamp", Vector3(0.03, 0.12, 0.2), lamp + Vector3(0.12, 0.0, 0.0), Vector3.ZERO, 0.01)
		kit.box(&"red", Vector3(0.03, 0.1, 0.16), Vector3(-front - 0.01, 1.75, 1.1 * flank), Vector3.ZERO, 0.01)
		# Radarpaneele an den vier Ecken
		for end: float in [front - 2.15, -front + 0.3] if has_radar else []:
			kit.box(&"shade", Vector3(0.12, 0.62, 0.55), Vector3(end, TOP + 0.36, 1.0 * flank), Vector3(0.0, -0.75 * flank * signf(end), 0.0), 0.03)
			kit.tube(&"metal", 0.05, 0.3, Vector3(end, TOP + 0.05, 1.0 * flank), Vector3.UP, -1.0, 8)
	kit.box(&"shade", Vector3(0.08, 1.0, 1.5), Vector3(-front - 0.02, 1.35, 0.0))
	kit.tube(&"paint", 0.32, 0.08, Vector3(front - 2.3, TOP + 0.03, -0.55), Vector3.UP, 0.3, 16)
	for i in 3:
		kit.box(&"glass", Vector3(0.05, 0.08, 0.16), Vector3(front - 1.98, TOP + 0.05, -0.75 + i * 0.2), Vector3.ZERO, 0.01)
	for i in 6:
		kit.box(&"dark", Vector3(0.06, 0.03, 0.8), Vector3(front - 2.75 + i * 0.12, TOP + 0.02, 0.6), Vector3.ZERO, 0.005)
	kit.box(&"metal", Vector3(0.6, 0.18, 0.1), Vector3(1.2, 1.75, WIDTH / 2.0 + 0.02))
	kit.box(&"team", Vector3(0.22, 0.02, 1.4), Vector3(-front + 0.6, TOP + 0.012, 0.0), Vector3.ZERO, 0.005)


## Schwimmfähiges Fahrgestell der Osa mit drei Achsen und bootsförmiger Wanne.
static func _boat(kit: MeshKit) -> void:
	const LENGTH := 9.1
	const WIDTH := 2.75
	const TOP := 1.95
	var front := LENGTH / 2.0
	kit.side_profile(&"paint", [
		Vector2(-front, 1.05), Vector2(-front + 0.5, 0.62), Vector2(front - 1.5, 0.62), Vector2(front - 0.05, 1.25),
		Vector2(front, 1.45), Vector2(front - 0.55, TOP), Vector2(-front, TOP),
	], WIDTH - 0.8, 0.0, 0.06)
	for flank: float in [-1.0, 1.0]:
		kit.side_profile(&"paint", [
			Vector2(-front, 1.32), Vector2(front - 0.25, 1.32), Vector2(front - 0.6, TOP - 0.04), Vector2(-front, TOP - 0.04),
		], 0.42, (WIDTH / 2.0 - 0.21) * flank, 0.05)
		for x: float in [2.75, -0.35, -2.75]:
			VehicleFactory.wheel(kit, Vector3(x, 0.66, (WIDTH / 2.0 - 0.22) * flank), 0.66, 0.44, flank)
			kit.box(&"shade", Vector3(1.55, 0.05, 0.46), Vector3(x, 1.36, (WIDTH / 2.0 - 0.22) * flank), Vector3.ZERO, 0.01)
		for i in 4:
			kit.box(&"shade", Vector3(0.75, 0.36, 0.05), Vector3(1.55 - i * 1.35, 1.66, (WIDTH / 2.0 + 0.01) * flank), Vector3.ZERO, 0.012)
		# Scheiben vorne, Scheinwerfer
		kit.box(&"glass", Vector3(0.03, 0.3, 0.72), Vector3(front - 0.24, 1.7, 0.5 * flank), Vector3(0.0, 0.0, 0.83), 0.01)
		kit.box(&"glass", Vector3(0.6, 0.24, 0.03), Vector3(front - 1.1, 1.72, (WIDTH / 2.0 + 0.012) * flank), Vector3.ZERO, 0.01)
		var lamp := Vector3(front - 0.08, 1.32, 1.0 * flank)
		kit.tube(&"shade", 0.13, 0.16, lamp, Vector3.RIGHT, 0.14, 14)
		kit.tube(&"lamp", 0.115, 0.02, lamp + Vector3(0.09, 0.0, 0.0), Vector3.RIGHT, -1.0, 14)
		kit.box(&"red", Vector3(0.03, 0.1, 0.16), Vector3(-front - 0.01, 1.6, 1.05 * flank), Vector3.ZERO, 0.01)
		kit.tube(&"paint", 0.3, 0.07, Vector3(front - 1.2, TOP + 0.02, 0.55 * flank), Vector3.UP, 0.28, 16)
	for i in 9:
		kit.box(&"dark", Vector3(0.07, 0.03, 1.5), Vector3(-front + 0.5 + i * 0.14, TOP + 0.01, 0.0), Vector3.ZERO, 0.005)
	kit.box(&"metal", Vector3(0.7, 0.2, 0.12), Vector3(-2.6, 1.85, -WIDTH / 2.0 - 0.02))
	kit.box(&"team", Vector3(0.22, 0.02, 1.3), Vector3(front - 1.75, TOP + 0.012, 0.0), Vector3.ZERO, 0.005)


## Turm der Osa: sechs Startbehälter in zwei Gruppen, vorne das Zielradar mit zwei kleinen
## Lenkradaren, oben das Suchradar.
static func _osa(kit: MeshKit) -> Dictionary:
	kit.tube(&"shade", 1.0, 0.14, Vector3(0.0, 0.05, 0.0), Vector3.UP, -1.0, 24)
	kit.box(&"paint", Vector3(1.5, 0.85, 1.25), Vector3(0.05, 0.52, 0.0), Vector3.ZERO, 0.1)
	kit.box(&"paint", Vector3(0.9, 0.5, 0.95), Vector3(-0.1, 1.15, 0.0), Vector3.ZERO, 0.08)
	var pods := Transform3D(Basis(Vector3.BACK, 0.3), Vector3(-0.55, 1.2, 0.0))
	kit.place(pods)
	for flank: float in [-1.0, 1.0]:
		kit.box(&"metal", Vector3(0.5, 0.3, 0.45), Vector3(0.0, -0.1, 0.6 * flank))
		for i in 3:
			var at := Vector3(0.0, 0.0, (0.66 + i * 0.32) * flank)
			kit.box(&"paint", Vector3(3.15, 0.46, 0.3), at, Vector3.ZERO, 0.03)
			kit.box(&"light", Vector3(0.05, 0.4, 0.25), at + Vector3(1.59, 0.0, 0.0), Vector3.ZERO, 0.02)
			kit.box(&"shade", Vector3(0.05, 0.38, 0.24), at - Vector3(1.59, 0.0, 0.0), Vector3.ZERO, 0.02)
			for x: float in [-1.0, 0.0, 1.0]:
				kit.box(&"shade", Vector3(0.09, 0.5, 0.33), at + Vector3(x, 0.0, 0.0), Vector3.ZERO, 0.015)
	kit.place()
	# Zielradar, davor die Schüsseln der Lenkradare
	kit.tube(&"light", 0.58, 0.14, Vector3(0.98, 0.85, 0.0), Vector3(1.0, 0.12, 0.0), 0.5, 26)
	kit.tube(&"shade", 0.1, 0.35, Vector3(1.18, 0.88, 0.0), Vector3(1.0, 0.12, 0.0), 0.05, 12)
	for flank: float in [-1.0, 1.0]:
		kit.tube(&"light", 0.24, 0.1, Vector3(0.9, 0.42, 0.66 * flank), Vector3(1.0, 0.12, 0.0), 0.2, 18)
		kit.tube(&"shade", 0.05, 0.14, Vector3(1.0, 0.43, 0.66 * flank), Vector3(1.0, 0.12, 0.0), 0.03, 10)
	kit.tube(&"metal", 0.13, 0.6, Vector3(-0.15, 1.65, 0.0), Vector3.UP, 0.1, 12)
	_radar(kit, Vector3(-0.1, 2.2, 0.0), Vector2(1.55, 0.6))
	kit.box(&"team", Vector3(0.4, 0.02, 0.6), Vector3(0.4, 0.955, 0.0), Vector3.ZERO, 0.005)
	return {muzzle = pods * Vector3(1.7, 0.0, 0.98), aim = pods.basis.x}


## Turm des SGT Stout: 30-mm-Kanone in der Mitte, Startbehälter für vier Stinger an der Seite.
static func _stout(kit: MeshKit) -> Dictionary:
	kit.tube(&"shade", 0.72, 0.16, Vector3(0.0, 0.05, 0.0), Vector3.UP, 0.68, 22)
	kit.box(&"paint", Vector3(1.0, 0.5, 0.8), Vector3(-0.1, 0.38, 0.0), Vector3.ZERO, 0.06)
	kit.box(&"paint", Vector3(0.95, 0.38, 0.5), Vector3(0.1, 0.78, 0.0), Vector3.ZERO, 0.05)
	kit.tube(&"metal", 0.055, 1.9, Vector3(1.35, 0.78, 0.0), Vector3.RIGHT, 0.045, 12)
	kit.tube(&"metal", 0.085, 0.26, Vector3(2.25, 0.78, 0.0), Vector3.RIGHT, -1.0, 12)
	kit.box(&"shade", Vector3(0.6, 0.34, 0.36), Vector3(-0.25, 0.78, -0.45), Vector3.ZERO, 0.03)
	var pod := Transform3D(Basis(Vector3.BACK, 0.22), Vector3(0.0, 0.92, 0.66))
	kit.place(pod)
	kit.box(&"paint", Vector3(1.55, 0.42, 0.42), Vector3.ZERO, Vector3.ZERO, 0.03)
	for y: float in [-0.1, 0.1]:
		for z: float in [-0.1, 0.1]:
			kit.tube(&"dark", 0.075, 0.03, Vector3(0.79, y, z), Vector3.RIGHT, -1.0, 12)
			kit.tube(&"metal", 0.085, 0.05, Vector3(0.76, y, z), Vector3.RIGHT, -1.0, 12)
	kit.place()
	kit.box(&"metal", Vector3(0.2, 0.5, 0.16), Vector3(0.0, 0.62, 0.52))
	# Zieloptik mit Wärmebild
	kit.tube(&"shade", 0.12, 0.3, Vector3(0.05, 1.1, -0.2), Vector3.UP, 0.1, 12)
	kit.box(&"paint", Vector3(0.36, 0.32, 0.4), Vector3(0.05, 1.38, -0.2), Vector3.ZERO, 0.05)
	kit.tube(&"glass", 0.1, 0.03, Vector3(0.24, 1.4, -0.28), Vector3.RIGHT, -1.0, 14)
	kit.tube(&"glass", 0.065, 0.03, Vector3(0.24, 1.38, -0.08), Vector3.RIGHT, -1.0, 12)
	kit.box(&"team", Vector3(0.4, 0.02, 0.4), Vector3(-0.35, 0.985, 0.0), Vector3.ZERO, 0.005)
	kit.tube(&"dark", 0.011, 1.8, Vector3(-0.6, 1.4, 0.3), Vector3(-0.1, 1.0, 0.0), 0.005, 4)
	return {muzzle = pod * Vector3(0.85, 0.0, 0.0), aim = pod.basis.x}


## Acht senkrechte Startbehälter.
static func _vertical_launcher(kit: MeshKit) -> Dictionary:
	const TALL := 3.5
	kit.box(&"shade", Vector3(2.9, 0.3, 1.9), Vector3(0.0, 0.15, 0.0), Vector3.ZERO, 0.04)
	for row in 4:
		for flank: float in [-1.0, 1.0]:
			var at := Vector3((row - 1.5) * 0.68, 0.3 + TALL / 2.0, 0.38 * flank)
			kit.box(&"paint", Vector3(0.6, TALL, 0.66), at, Vector3.ZERO, 0.035)
			kit.box(&"light", Vector3(0.5, 0.06, 0.56), at + Vector3.UP * (TALL / 2.0 + 0.02), Vector3.ZERO, 0.02)
			for y: float in [-0.36, 0.0, 0.36]:
				kit.box(&"shade", Vector3(0.64, 0.09, 0.7), at + Vector3.UP * y * TALL, Vector3.ZERO, 0.015)
	for flank: float in [-1.0, 1.0]:
		kit.box(&"metal", Vector3(0.14, TALL * 0.9, 0.12), Vector3(1.48, TALL * 0.5, 0.5 * flank))
		# Hydraulik, die das Gestell aufrichtet
		kit.tube(&"metal", 0.08, 2.2, Vector3(1.9, 1.1, 0.75 * flank), Vector3(-0.75, 1.5, 0.0), -1.0, 10)
	kit.box(&"team", Vector3(0.05, 0.6, 0.9), Vector3(1.57, TALL * 0.82, 0.0), Vector3.ZERO, 0.005)
	return {muzzle = Vector3(0.0, TALL + 0.6, 0.0), aim = Vector3.UP, fixed = true}


## Zwei Kanonen an den Seiten, vorne das Feuerleitradar, hinten das Suchradar.
static func _twin_guns(kit: MeshKit) -> Dictionary:
	kit.tube(&"shade", 1.15, 0.1, Vector3.ZERO, Vector3.UP, -1.0, 24)
	kit.loft(&"paint", [
		[PackedVector2Array([Vector2(1.3, 0.0), Vector2(1.2, 0.7), Vector2(0.8, 1.05), Vector2(-1.3, 1.05), Vector2(-1.5, 0.0)]), 0.04],
		[PackedVector2Array([Vector2(1.25, 0.0), Vector2(1.15, 0.7), Vector2(0.75, 1.0), Vector2(-1.3, 1.0), Vector2(-1.5, 0.0)]), 0.75],
		[PackedVector2Array([Vector2(0.75, 0.0), Vector2(0.7, 0.6), Vector2(0.45, 0.85), Vector2(-1.2, 0.85), Vector2(-1.4, 0.0)]), 1.15],
	])
	var guns := Transform3D(Basis(Vector3.BACK, 0.3), Vector3(0.05, 0.72, 0.0))
	kit.place(guns)
	for flank: float in [-1.0, 1.0]:
		var z := 1.28 * flank
		kit.box(&"paint", Vector3(1.5, 0.46, 0.4), Vector3(0.0, 0.0, z), Vector3.ZERO, 0.05)
		kit.tube(&"metal", 0.07, 2.9, Vector3(2.1, 0.02, z), Vector3.RIGHT, 0.055, 12)
		kit.tube(&"metal", 0.1, 0.4, Vector3(1.0, 0.02, z), Vector3.RIGHT, 0.085, 12)
		kit.tube(&"metal", 0.095, 0.32, Vector3(3.45, 0.02, z), Vector3.RIGHT, 0.105, 12)
		for i in 4:
			kit.box(&"dark", Vector3(0.05, 0.03, 0.22), Vector3(3.35 + i * 0.06, 0.02, z), Vector3.ZERO, 0.004)
	kit.place()
	kit.box(&"shade", Vector3(0.26, 0.5, 0.5), Vector3(0.95, 1.3, 0.0), Vector3.ZERO, 0.04)
	kit.tube(&"light", 0.36, 0.12, Vector3(1.12, 1.42, 0.0), Vector3.RIGHT, 0.3, 20)
	kit.box(&"paint", Vector3(0.3, 0.3, 0.3), Vector3(0.75, 1.32, 0.52), Vector3.ZERO, 0.04)
	kit.tube(&"glass", 0.1, 0.03, Vector3(0.91, 1.34, 0.52), Vector3.RIGHT, -1.0, 14)
	kit.tube(&"metal", 0.1, 0.7, Vector3(-0.95, 1.5, 0.0), Vector3.UP, 0.08, 10)
	_radar(kit, Vector3(-0.95, 2.05, 0.0), Vector2(1.9, 0.62))
	for z: float in [-0.45, 0.45]:
		kit.tube(&"shade", 0.3, 0.08, Vector3(-0.3, 1.18, z), Vector3.UP, 0.28, 16)
	kit.box(&"team", Vector3(0.2, 0.02, 1.2), Vector3(-0.65, 1.165, 0.0), Vector3.ZERO, 0.005)
	return {muzzle = guns * Vector3(3.7, 0.02, 1.28), aim = guns.basis.x}


## Zwölf Raketenrohre in zwei Blöcken, darunter die Zwillingskanonen, dazu zwei Radare.
static func _pantsir(kit: MeshKit) -> Dictionary:
	kit.tube(&"shade", 1.05, 0.14, Vector3(0.0, 0.05, 0.0), Vector3.UP, -1.0, 24)
	kit.box(&"paint", Vector3(1.7, 1.25, 1.35), Vector3(-0.1, 0.72, 0.0), Vector3.ZERO, 0.08)
	kit.box(&"shade", Vector3(0.9, 0.5, 1.0), Vector3(-0.35, 1.55, 0.0), Vector3.ZERO, 0.05)
	var arms := Transform3D(Basis(Vector3.BACK, 0.34), Vector3(0.0, 0.95, 0.0))
	kit.place(arms)
	for flank: float in [-1.0, 1.0]:
		kit.box(&"metal", Vector3(0.5, 0.34, 0.4), Vector3(0.0, 0.0, 0.82 * flank))
		for i in 6:
			@warning_ignore("integer_division")
			var at := Vector3(0.1, 0.34 - (i / 2) * 0.27, (1.02 + (i % 2) * 0.27) * flank)
			kit.tube(&"paint", 0.125, 3.1, at, Vector3.RIGHT, -1.0, 14)
			kit.tube(&"light", 0.128, 0.05, at + Vector3(1.57, 0.0, 0.0), Vector3.RIGHT, 0.11, 14)
			kit.tube(&"shade", 0.09, 0.04, at - Vector3(1.57, 0.0, 0.0), Vector3.RIGHT, -1.0, 12)
		for x: float in [-0.9, 0.9]:
			kit.box(&"shade", Vector3(0.12, 0.9, 0.62), Vector3(x, 0.07, 1.16 * flank), Vector3.ZERO, 0.02)
		# Je zwei 30-mm-Rohre
		kit.box(&"metal", Vector3(1.1, 0.24, 0.3), Vector3(0.2, -0.52, 1.0 * flank), Vector3.ZERO, 0.03)
		for z: float in [-0.08, 0.08]:
			kit.tube(&"metal", 0.04, 2.1, Vector3(1.6, -0.52, 1.0 * flank + z), Vector3.RIGHT, 0.034, 10)
			kit.tube(&"metal", 0.062, 0.22, Vector3(2.6, -0.52, 1.0 * flank + z), Vector3.RIGHT, -1.0, 10)
	kit.place()
	# Feuerleitradar vorne, Suchradar oben, Optik daneben
	kit.tube(&"light", 0.62, 0.16, Vector3(0.88, 1.18, 0.0), Vector3(1.0, 0.18, 0.0), 0.56, 24)
	kit.tube(&"shade", 0.2, 0.05, Vector3(0.98, 1.2, 0.0), Vector3(1.0, 0.18, 0.0), -1.0, 14)
	kit.box(&"paint", Vector3(0.36, 0.34, 0.34), Vector3(0.45, 1.86, 0.42), Vector3.ZERO, 0.05)
	kit.tube(&"glass", 0.11, 0.03, Vector3(0.64, 1.88, 0.42), Vector3.RIGHT, -1.0, 14)
	kit.tube(&"metal", 0.12, 0.6, Vector3(-0.45, 2.05, 0.0), Vector3.UP, 0.1, 12)
	_radar(kit, Vector3(-0.45, 2.55, 0.0), Vector2(1.7, 0.75))
	kit.box(&"team", Vector3(0.24, 0.02, 0.96), Vector3(-0.72, 1.81, 0.0), Vector3.ZERO, 0.005)
	return {muzzle = arms * Vector3(1.8, 0.1, 1.15), aim = arms.basis.x}


## Leicht geneigte Radarantenne mit Rippen auf der Rückseite, `size` ist Breite und Höhe.
static func _radar(kit: MeshKit, at: Vector3, size: Vector2) -> void:
	kit.box(&"light", Vector3(0.14, size.y, size.x), at, Vector3(0.0, 0.0, 0.14), 0.04)
	for i in 5:
		kit.box(&"shade", Vector3(0.12, size.y * 0.9, 0.05), at + Vector3(-0.1, -0.02, (i - 2) * size.x * 0.21), Vector3(0.0, 0.0, 0.14), 0.01)
	kit.box(&"shade", Vector3(0.24, 0.12, size.x * 0.5), at + Vector3(-0.1, -size.y / 2.0, 0.0), Vector3.ZERO, 0.02)
