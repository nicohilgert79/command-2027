# SPDX-License-Identifier: GPL-3.0-or-later
class_name AnnexFactory
extends RefCounted
## Die Ausbauten, von denen jedes größere Gebäude einen bekommen kann. Sie wachsen aus dem Dach oder auf
## einem freien Streifen davor. Jede Funktion heißt wie der Ausbau in den Spieldaten.

const Parts := preload("res://scripts/building_parts.gd")
## Dach des Verbindungsbaus einer Kaserne
const BARRACKS_ROOF := 3.75
## Freier Platz auf dem Dach der Kommandozentrale, je Nation
const HEADQUARTERS_ROOF: Array[Vector3] = [
	Vector3(1.6, 5.0, 5.0), Vector3(6.4, 5.0, 5.3), Vector3(6.6, 7.9, 0.4), Vector3(7.0, 6.0, -0.9), Vector3(4.4, 5.6, 4.6),
]
## Freier Streifen am Kraftwerk, je Nation
const POWER_YARD: Array[Vector3] = [
	Vector3(0.0, 0.15, 8.8), Vector3(0.0, 0.15, 8.8), Vector3(0.0, 0.15, 8.9), Vector3(0.0, 0.15, 8.8), Vector3(0.0, 0.9, 1.2),
]

static var _built: Dictionary[String, Dictionary] = {}


## Modell eines Ausbaus: `mesh`, Höhe `floor`, aus der er wächst, dazu `smoke` und `movers` aus
## `BuildingSite`. `size` ist die Fläche des Gebäudes, `yard` der Platz des Ausbaus.
static func build(id: String, size: Vector2, faction: int) -> Dictionary:
	var key := "%s %d" % [id, faction]
	if not _built.has(key):
		var paints := StructureFactory.coats(faction)
		var site := BuildingSite.new(size, faction, paints)
		site.kit.mud_height = 0.0
		var ground := 0.0
		match id:
			"hospital":
				_hospital(site)
				ground = BARRACKS_ROOF
			"training_ground":
				_training_ground(site)
				ground = BARRACKS_ROOF
			"radar":
				ground = HEADQUARTERS_ROOF[faction].y
				_radar(site, HEADQUARTERS_ROOF[faction])
			"command_post":
				ground = HEADQUARTERS_ROOF[faction].y
				_command_post(site, HEADQUARTERS_ROOF[faction])
			"second_unit":
				_second_unit(site, POWER_YARD[faction])
			"backup":
				_backup(site, POWER_YARD[faction])
			"loading_dock":
				_loading_dock(site)
			"hardened_store":
				_hardened_store(site)
			"assembly_line":
				ground = 5.5
				_assembly_line(site)
			"armour_shop":
				ground = 5.5
				_armour_shop(site)
		_built[key] = {mesh = site.kit.finish(paints), floor = ground, smoke = site.smoke, movers = site.movers}
	return _built[key]


## Tafel, schräg zum Betrachter. Liefert ihre Lage, darauf malt man mit z ab 0,09.
static func _board(kit: MeshKit, at: Vector3, wide: float, paint: StringName) -> Transform3D:
	var tilt := Vector3(-0.55, 0.0, 0.0)
	var frame := Transform3D(Basis.from_euler(tilt), at)
	kit.box(&"steel", Vector3(wide + 0.2, wide + 0.2, 0.12), at, tilt, 0.02)
	kit.box(paint, Vector3(wide, wide, 0.12), frame * Vector3(0.0, 0.0, 0.03), tilt, 0.02)
	for side: float in [-1.0, 1.0]:
		var top := frame * Vector3(side * wide * 0.35, wide * 0.2, -0.05)
		kit.pipe(&"metal", 0.05, [top, Vector3(top.x, at.y - wide * 0.45, top.z - 0.5)], 5)
	return frame


## Lazarett auf dem Verbindungsbau der Kaserne: weiße Container und ein großes Zeichen auf dem Dach,
## der Äskulapstab.
static func _hospital(site: BuildingSite) -> void:
	var kit := site.kit
	var size := site.size
	var width := size.x - 13.8
	var back := -size.y / 2.0 + 3.7
	var at := Vector3(0.0, BARRACKS_ROOF, back)
	kit.box(&"white", Vector3(width, 2.8, 4.4), at + Vector3.UP * 1.45, Vector3.ZERO, 0.05)
	for side: float in [-1.0, 1.0]:
		for y: float in [0.12, 2.8]:
			kit.box(&"steel", Vector3(width + 0.1, 0.16, 0.16), at + Vector3(0.0, y, side * 2.2), Vector3.ZERO, 0.02)
		kit.box(&"steel", Vector3(0.16, 2.8, 0.16), at + Vector3(side * width / 2.0, 1.45, 2.2), Vector3.ZERO, 0.02)
		kit.box(&"steel", Vector3(0.16, 2.8, 0.16), at + Vector3(side * width / 2.0, 1.45, -2.2), Vector3.ZERO, 0.02)
	kit.box(&"green", Vector3(width * 0.99, 0.5, 0.05), at + Vector3(0.0, 2.35, 2.23), Vector3.ZERO, 0.01)
	for x: float in [-1.7, 1.7]:
		kit.box(&"glass", Vector3(1.3, 0.8, 0.05), at + Vector3(x, 1.4, 2.23), Vector3.ZERO, 0.01)
	kit.box(&"metal", Vector3(1.1, 1.9, 0.06), at + Vector3(0.0, 1.05, 2.23), Vector3.ZERO, 0.02)
	# Außentreppe in den Hof
	for i in 9:
		kit.box(&"metal", Vector3(1.3, 0.07, 0.36), Vector3(0.0, BARRACKS_ROOF - 0.1 - i * 0.4, back + 2.5 + i * 0.36), Vector3.ZERO, 0.01)
	for side: float in [-1.0, 1.0]:
		kit.pipe(&"steel", 0.04, [Vector3(side * 0.7, BARRACKS_ROOF + 0.9, back + 2.4), Vector3(side * 0.7, 0.9, back + 5.7)], 5)
	# Tafel auf dem Dach, schräg zum Betrachter
	var board := at + Vector3(0.0, 3.3, 0.2)
	var tilt := Vector3(-0.55, 0.0, 0.0)
	kit.box(&"steel", Vector3(3.7, 3.7, 0.12), board + Vector3.UP * 0.7, tilt, 0.02)
	kit.box(&"green", Vector3(3.5, 3.5, 0.12), board + Vector3(0.0, 0.72, 0.03), tilt, 0.02)
	var frame := Transform3D(Basis.from_euler(tilt), board + Vector3(0.0, 0.76, 0.09))
	kit.pipe(&"mark", 0.12, [frame * Vector3(0.0, -1.5, 0.0), frame * Vector3(0.0, 1.5, 0.0)], 6)
	kit.ball(&"mark", Vector3.ONE * 0.2, frame * Vector3(0.0, 1.5, 0.0), 8)
	var snake := PackedVector3Array()
	for i in 25:
		var share := i / 24.0
		snake.append(frame * Vector3(sin(share * TAU * 1.75) * lerpf(0.32, 0.75, share), lerpf(-1.25, 1.05, share), 0.06))
	kit.pipe(&"mark", 0.1, snake, 6)
	kit.ball(&"mark", Vector3(0.24, 0.17, 0.12), snake[-1] + Vector3(-0.1, 0.05, 0.0), 8)
	Parts.air_unit(kit, at + Vector3(-width * 0.3, 2.85, -1.3), Vector3(1.2, 0.7, 0.9))


## Kletterturm aus Holz mit Seilen in den Hof, Netz und Zielscheiben.
static func _training_ground(site: BuildingSite) -> void:
	var kit := site.kit
	var back := -site.size.y / 2.0 + 3.5
	const TALL := 6.2
	const WIDE := 5.0
	const DEEP := 3.4
	var foot := Vector3(0.0, BARRACKS_ROOF, back)
	kit.box(&"wood", Vector3(WIDE + 0.8, 0.16, DEEP + 0.8), foot + Vector3.UP * 0.1, Vector3.ZERO, 0.03)
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			kit.box(&"timber", Vector3(0.28, TALL, 0.28), foot + Vector3(x * WIDE / 2.0, TALL / 2.0, z * DEEP / 2.0), Vector3.ZERO, 0.03)
		for y: float in [0.6, 3.4]:
			var low := foot + Vector3(x * WIDE / 2.0, y, -DEEP / 2.0)
			kit.pipe(&"wood", 0.08, [low, low + Vector3(0.0, 2.2, DEEP)], 6)
			kit.pipe(&"wood", 0.08, [low + Vector3.UP * 2.2, low + Vector3(0.0, 0.0, DEEP)], 6)
	for y: float in [3.0, 5.6]:
		kit.box(&"wood", Vector3(WIDE + 0.5, 0.14, DEEP + 0.5), foot + Vector3.UP * y, Vector3.ZERO, 0.02)
	for x: float in [-1.0, 1.0]:
		kit.box(&"timber", Vector3(0.12, 0.1, DEEP + 0.4), foot + Vector3(x * (WIDE / 2.0 + 0.15), 6.5, 0.0))
	for z: float in [-1.0, 1.0]:
		kit.box(&"timber", Vector3(WIDE + 0.4, 0.1, 0.12), foot + Vector3(0.0, 6.5, z * (DEEP / 2.0 + 0.15)))
	# Kletterwand mit bunten Griffen
	var wall := foot + Vector3(-WIDE * 0.22, 3.0, DEEP / 2.0 + 0.2)
	kit.box(&"white", Vector3(WIDE * 0.54, 5.6, 0.14), wall, Vector3.ZERO, 0.02)
	for i in 26:
		var paint: StringName = [&"red", &"stripe", &"green", &"team"][i % 4]
		var at := Vector3(((i * 37) % 11 / 10.0 - 0.5) * WIDE * 0.46, ((i * 23) % 26 / 25.0 - 0.5) * 5.1, 0.1)
		kit.ball(paint, Vector3(0.12, 0.09, 0.09), wall + at, 6)
	# Kletternetz auf der anderen Hälfte
	var net := foot + Vector3(WIDE * 0.3, 0.0, DEEP / 2.0 + 0.2)
	for i in 6:
		var x := (i - 2.5) * 0.34
		kit.pipe(&"cloth", 0.03, [net + Vector3(x, 5.6, 0.0), net + Vector3(x, 0.3, 0.7)], 4)
	for i in 13:
		var y := 0.5 + i * 0.4
		var z := lerpf(0.7, 0.0, y / 5.6)
		kit.pipe(&"cloth", 0.03, [net + Vector3(-0.85, y, z), net + Vector3(0.85, y, z)], 4)
	# Seile zum Abseilen in den Hof
	for side: float in [-1.0, 1.0]:
		var beam := foot + Vector3(side * 2.9, 6.4, DEEP / 2.0)
		kit.box(&"timber", Vector3(0.16, 0.16, 2.4), beam + Vector3(0.0, 0.0, 0.6), Vector3.ZERO, 0.02)
		kit.pipe(&"cloth", 0.04, [beam + Vector3(0.0, 0.0, 1.7), beam + Vector3(0.0, -9.8, 2.2)], 5)
	# Fahne oben, Zielscheiben auf dem Dach
	kit.pipe(&"metal", 0.05, [foot + Vector3(WIDE / 2.0, TALL, -DEEP / 2.0), foot + Vector3(WIDE / 2.0, TALL + 2.4, -DEEP / 2.0)], 6)
	kit.box(&"team", Vector3(1.3, 0.75, 0.05), foot + Vector3(WIDE / 2.0 - 0.7, TALL + 1.9, -DEEP / 2.0), Vector3.ZERO, 0.01)
	for i in 3:
		var at := foot + Vector3((i - 1) * 1.5, 5.66, -0.7)
		kit.box(&"wood", Vector3(0.9, 1.3, 0.1), at + Vector3.UP * 0.75, Vector3(-0.2, 0.0, 0.0), 0.02)
		kit.box(&"dark", Vector3(0.42, 0.8, 0.06), at + Vector3(0.0, 0.7, 0.1), Vector3(-0.2, 0.0, 0.0), 0.08)
		kit.ball(&"dark", Vector3(0.16, 0.18, 0.05), at + Vector3(0.0, 1.22, 0.0), 8)


## Rundsuchradar auf einem Stahlgerüst
static func _radar(site: BuildingSite, at: Vector3) -> void:
	var kit := site.kit
	const TALL := 4.4
	kit.box(&"concrete", Vector3(3.2, 0.3, 3.0), at + Vector3.UP * 0.15, Vector3.ZERO, 0.03)
	for i in 4:
		var turn := i * PI / 2.0 + PI / 4.0
		var next := turn + PI / 2.0
		var low := at + Vector3(cos(turn) * 1.7, 0.2, sin(turn) * 1.7)
		var high := at + Vector3(cos(turn) * 1.1, TALL, sin(turn) * 1.1)
		var low_next := at + Vector3(cos(next) * 1.7, 0.2, sin(next) * 1.7)
		var high_next := at + Vector3(cos(next) * 1.1, TALL, sin(next) * 1.1)
		kit.pipe(&"metal", 0.11, [low, high], 8)
		for half in 2:
			kit.pipe(&"steel", 0.05, [low.lerp(high, half * 0.5), low_next.lerp(high_next, half * 0.5 + 0.5)], 5)
			kit.pipe(&"steel", 0.05, [low.lerp(high, half * 0.5 + 0.5), low_next.lerp(high_next, half * 0.5 + 0.5)], 5)
	kit.box(&"metal", Vector3(2.5, 0.2, 2.5), at + Vector3.UP * TALL, Vector3.ZERO, 0.03)
	for side: float in [-1.0, 1.0]:
		kit.pipe(&"stripe", 0.04, [at + Vector3(-1.2, TALL + 0.9, side * 1.2), at + Vector3(1.2, TALL + 0.9, side * 1.2)], 5)
		kit.pipe(&"stripe", 0.04, [at + Vector3(side * 1.2, TALL + 0.9, -1.2), at + Vector3(side * 1.2, TALL + 0.9, 1.2)], 5)
		for z: float in [-1.2, 1.2]:
			kit.pipe(&"stripe", 0.04, [at + Vector3(side * 1.2, TALL, z), at + Vector3(side * 1.2, TALL + 0.9, z)], 5)
	kit.box(&"team", Vector3(2.5, 0.4, 0.06), at + Vector3(0.0, TALL - 0.05, 1.3), Vector3.ZERO, 0.01)
	kit.box(&"paint", Vector3(1.5, 1.3, 1.1), at + Vector3(0.0, 0.95, 0.2), Vector3.ZERO, 0.05)
	kit.tube(&"metal", 0.34, 0.7, at + Vector3.UP * (TALL + 0.4), Vector3.UP, 0.3, 14)
	site.spin(Parts.radar_scoop(Vector2(6.4, 2.3)), at + Vector3.UP * (TALL + 0.7), 5.5)


## Gefechtsstand: Container unter Tarnnetz mit hohen Antennen
static func _command_post(site: BuildingSite, at: Vector3) -> void:
	var kit := site.kit
	kit.box(&"paint", Vector3(4.2, 2.4, 2.5), at + Vector3(0.0, 1.35, -0.2), Vector3.ZERO, 0.05)
	for x: float in [-2.1, 2.1]:
		for z: float in [-1.45, 1.05]:
			kit.box(&"metal", Vector3(0.18, 2.5, 0.18), at + Vector3(x, 1.35, z), Vector3.ZERO, 0.02)
	kit.box(&"metal", Vector3(0.9, 1.9, 0.06), at + Vector3(-1.2, 1.15, 1.08), Vector3.ZERO, 0.02)
	kit.box(&"lamp", Vector3(1.7, 0.6, 0.06), at + Vector3(0.7, 1.7, 1.08), Vector3.ZERO, 0.01)
	kit.box(&"team", Vector3(4.2, 0.3, 0.06), at + Vector3(0.0, 2.4, 1.08), Vector3.ZERO, 0.01)
	Parts.air_unit(kit, at + Vector3(1.2, 2.55, -0.7), Vector3(1.2, 0.7, 0.9))
	Parts.dish(kit, at + Vector3(-1.1, 2.55, -0.2), Vector3(0.25, 0.8, 0.7), 1.25)
	Parts.camo_net(kit, at + Vector3(0.0, 0.0, 1.7), Vector2(2.5, 1.0), 2.1, 2.9)
	for i in 4:
		var foot := at + Vector3(-1.9 + i * 1.25, 2.5, -1.2)
		kit.tube(&"metal", 0.09, 0.5, foot + Vector3.UP * 0.2, Vector3.UP, 0.07, 8)
		kit.pipe(&"dark", 0.045, [foot, foot + Vector3(0.05 * i, 4.6 - (i % 2) * 1.1, -0.1 * i)], 5)
	# Hoher Mast mit Querstäben
	var mast := at + Vector3(2.0, 0.2, -1.3)
	kit.pipe(&"steel", 0.08, [mast, mast + Vector3.UP * 8.0], 8)
	for i in 4:
		var turn := i * PI / 4.0
		var arm := Vector3(cos(turn), 0.0, sin(turn)) * 0.95
		kit.pipe(&"steel", 0.03, [mast + Vector3.UP * 7.4 - arm, mast + Vector3.UP * 7.4 + arm], 4)
		kit.pipe(&"steel", 0.025, [mast + Vector3.UP * 7.4 + arm, mast + Vector3.UP * 6.4], 4)
	kit.ball(&"beacon", Vector3.ONE * 0.14, mast + Vector3.UP * 8.1, 8)


## Drei Gasmotoren in Containern mit Kaminen und Kühlern
static func _second_unit(site: BuildingSite, at: Vector3) -> void:
	var kit := site.kit
	for i in 3:
		var spot := at + Vector3((i - 1) * 5.9, 0.0, 0.0)
		kit.box(&"concrete", Vector3(5.6, 0.2, 2.2), spot + Vector3.UP * 0.1, Vector3.ZERO, 0.02)
		kit.box(&"wall", Vector3(5.3, 2.5, 2.0), spot + Vector3.UP * 1.45, Vector3.ZERO, 0.05)
		kit.box(&"team", Vector3(5.32, 0.32, 2.02), spot + Vector3.UP * 2.35, Vector3.ZERO, 0.01)
		for x: float in [-2.65, 2.65]:
			for z: float in [-1.0, 1.0]:
				kit.box(&"metal", Vector3(0.16, 2.55, 0.16), spot + Vector3(x, 1.45, z), Vector3.ZERO, 0.02)
		for j in 6:
			kit.box(&"dark", Vector3(1.7, 0.08, 0.04), spot + Vector3(-1.4, 0.75 + j * 0.22, 1.02), Vector3.ZERO, 0.005)
		kit.box(&"metal", Vector3(0.9, 1.9, 0.05), spot + Vector3(1.5, 1.25, 1.02), Vector3.ZERO, 0.02)
		kit.box(&"steel", Vector3(2.4, 0.7, 1.7), spot + Vector3(1.2, 3.05, 0.0), Vector3.ZERO, 0.04)
		Parts.roof_fan(site, spot + Vector3(1.2, 3.4, 0.0), 0.7)
		site.smoke.append(Parts.chimney(kit, spot + Vector3(-1.5, 2.7, -0.3), 4.6, 0.36, &"steel"))
		kit.tube(&"steel", 0.42, 1.8, spot + Vector3(-0.6, 3.1, -0.3), Vector3.RIGHT, -1.0, 14)
		if i < 2:
			kit.pipe(&"stripe", 0.12, [spot + Vector3(2.6, 0.6, -0.5), spot + Vector3(3.3, 0.6, -0.5)], 8)


## Dieselaggregate und Batterieschränke hinter Sandsäcken, dazu ein Tank und das Blitzzeichen
static func _backup(site: BuildingSite, at: Vector3) -> void:
	var kit := site.kit
	kit.box(&"concrete", Vector3(16.0, 0.2, 2.2), at + Vector3.UP * 0.1, Vector3.ZERO, 0.02)
	for i in 2:
		var spot := at + Vector3(-6.0 + i * 4.3, 0.2, 0.0)
		kit.box(&"stripe", Vector3(3.8, 1.7, 1.6), spot + Vector3.UP * 0.95, Vector3.ZERO, 0.06)
		for j in 5:
			kit.box(&"dark", Vector3(1.3, 0.09, 0.04), spot + Vector3(-0.9, 0.5 + j * 0.24, 0.82), Vector3.ZERO, 0.005)
		kit.tube(&"metal", 0.14, 1.5, spot + Vector3(1.2, 2.4, 0.0), Vector3.UP, -1.0, 10)
		kit.tube(&"metal", 0.24, 0.9, spot + Vector3(0.4, 1.95, 0.0), Vector3.RIGHT, -1.0, 12)
	for i in 5:
		var spot := at + Vector3(1.4 + i * 1.02, 0.2, -0.2)
		kit.box(&"white", Vector3(0.96, 2.2, 1.2), spot + Vector3.UP * 1.1, Vector3.ZERO, 0.03)
		kit.box(&"green", Vector3(0.7, 0.16, 0.04), spot + Vector3(0.0, 1.85, 0.62), Vector3.ZERO, 0.005)
		kit.box(&"dark", Vector3(0.7, 0.7, 0.03), spot + Vector3(0.0, 0.8, 0.61), Vector3.ZERO, 0.005)
	kit.tube(&"steel", 0.75, 1.7, at + Vector3(7.2, 1.15, -0.1), Vector3.RIGHT, -1.0, 18)
	kit.tube(&"red", 0.77, 0.2, at + Vector3(7.2, 1.15, -0.1), Vector3.RIGHT, -1.0, 18)
	Parts.sandbags(kit, at + Vector3(-8.0, 0.1, 1.0), at + Vector3(0.6, 0.1, 1.0), 3)
	var frame := _board(kit, at + Vector3(3.4, 3.6, -0.3), 2.5, &"stripe")
	var bolt: Array[Vector3] = [Vector3(0.35, 1.0, 0.1), Vector3(-0.35, 0.05, 0.1), Vector3(0.3, 0.1, 0.1), Vector3(-0.3, -1.0, 0.1)]
	for i in 3:
		kit.pipe(&"dark", 0.12, [frame * bolt[i], frame * bolt[i + 1]], 6)


## Zwei weitere Tore mit Rampe und Vordach neben der Einfahrt
static func _loading_dock(site: BuildingSite) -> void:
	var kit := site.kit
	const FRONT := 7.6
	for side: float in [-1.0, 1.0]:
		var at := Vector3(side * 5.6, 0.15, FRONT)
		kit.box(&"concrete", Vector3(4.0, 1.1, 1.9), at + Vector3(0.0, 0.55, 0.95), Vector3.ZERO, 0.04)
		for i in 8:
			kit.box(&"stripe" if i % 2 == 0 else &"dark", Vector3(0.5, 0.22, 0.06), at + Vector3((i - 3.5) * 0.5, 0.98, 1.92), Vector3.ZERO, 0.01)
		for x: float in [-1.5, -0.4, 0.4, 1.5]:
			kit.box(&"rubber", Vector3(0.3, 0.55, 0.2), at + Vector3(x, 0.5, 1.98), Vector3.ZERO, 0.03)
		kit.box(&"dark", Vector3(2.4, 2.5, 0.12), at + Vector3(-side * 0.6, 2.4, 0.08), Vector3.ZERO, 0.01)
		kit.box(&"metal", Vector3(2.8, 0.28, 0.24), at + Vector3(-side * 0.6, 3.75, 0.12), Vector3.ZERO, 0.02)
		for x: float in [-1.3, 1.3]:
			kit.box(&"stripe", Vector3(0.2, 2.6, 0.2), at + Vector3(-side * 0.6 + x, 2.4, 0.12), Vector3.ZERO, 0.02)
		kit.box(&"roof", Vector3(4.6, 0.18, 2.6), at + Vector3(0.0, 4.5, 1.1), Vector3(0.12, 0.0, 0.0), 0.03)
		kit.box(&"team", Vector3(4.6, 0.36, 0.06), at + Vector3(0.0, 4.34, 2.4), Vector3.ZERO, 0.01)
		for x: float in [-2.1, 2.1]:
			kit.pipe(&"metal", 0.09, [at + Vector3(x, 0.0, 2.2), at + Vector3(x, 4.4, 2.2)], 8)
		kit.box(&"lamp", Vector3(1.8, 0.08, 0.2), at + Vector3(0.0, 4.3, 1.2), Vector3.ZERO, 0.01)
		# Paletten auf der Rampe
		for i in 2:
			var pallet := at + Vector3(side * (0.95 + i * 0.1), 1.1, 0.55 + i * 0.85)
			kit.box(&"wood", Vector3(0.95, 0.14, 0.75), pallet + Vector3.UP * 0.07, Vector3.ZERO, 0.01)
			kit.box(&"paint" if i == 0 else &"cloth", Vector3(0.85, 0.75, 0.65), pallet + Vector3.UP * 0.52, Vector3.ZERO, 0.04)
	# Förderband vom Dach zum Kran, damit es drinnen weitergeht
	kit.box(&"steel", Vector3(0.9, 0.2, 7.0), Vector3(3.2, 7.5, 3.4), Vector3(0.0, 0.0, -0.32), 0.02)
	for i in 5:
		kit.box(&"wood", Vector3(0.7, 0.55, 0.7), Vector3(3.2, 7.9, 0.6 + i * 1.4), Vector3(0.0, 0.0, -0.32), 0.02)


## Schale aus Beton über der Halle, Splitterschutzwände ringsum
static func _hardened_store(site: BuildingSite) -> void:
	var kit := site.kit
	const HALL := Vector3(12.4, 5.6, 14.0)
	const MIDDLE := 0.6
	for part in 5:
		# Fertigteile mit Fugen dazwischen
		var ring := PackedVector2Array()
		for i in 13:
			var turn := lerpf(0.0, PI, i / 12.0)
			ring.append(Vector2(cos(turn) * (HALL.x / 2.0 + 0.7), HALL.y + sin(turn) * 2.35))
		ring.append(Vector2(-HALL.x / 2.0 - 0.7, HALL.y - 1.2))
		ring.append(Vector2(HALL.x / 2.0 + 0.7, HALL.y - 1.2))
		kit.side_profile(&"concrete", ring, HALL.z / 5.0 - 0.12, MIDDLE + (part - 2) * HALL.z / 5.0, 0.08)
	for side: float in [-1.0, 1.0]:
		for i in 5:
			var z := MIDDLE + (i - 2) * HALL.z / 5.0
			kit.box(&"concrete", Vector3(0.5, HALL.y, 0.7), Vector3(side * (HALL.x / 2.0 + 0.45), HALL.y / 2.0, z), Vector3.ZERO, 0.05)
		Parts.t_walls(kit, Vector3(side * 3.6, 0.0, 9.3), Vector3(side * 9.6, 0.0, 9.3), 3.2)
		Parts.sandbags(kit, Vector3(side * 3.4, 0.15, 8.3), Vector3(side * 6.6, 0.15, 8.3), 5)
		kit.box(&"team", Vector3(0.9, 0.9, 0.06), Vector3(side * 4.6, 2.3, 9.5), Vector3.ZERO, 0.01)
	kit.box(&"concrete", Vector3(6.6, 0.7, 1.6), Vector3(0.0, HALL.y - 0.1, 8.2), Vector3.ZERO, 0.06)


## Offene Förderstraße über dem Dach, darauf Fahrzeuge in allen Stufen der Fertigung
static func _assembly_line(site: BuildingSite) -> void:
	var kit := site.kit
	const LENGTH := 23.0
	var at := Vector3(0.0, 9.5, -3.6)
	kit.box(&"metal", Vector3(LENGTH, 0.3, 3.0), at, Vector3.ZERO, 0.03)
	kit.box(&"rubber", Vector3(LENGTH - 0.6, 0.08, 1.9), at + Vector3.UP * 0.2, Vector3.ZERO, 0.01)
	for i in 23:
		kit.box(&"steel", Vector3(0.12, 0.1, 1.9), at + Vector3((i - 11) * 0.98, 0.22, 0.0), Vector3.ZERO, 0.01)
	for side: float in [-1.0, 1.0]:
		for i in 23:
			kit.box(&"stripe" if i % 2 == 0 else &"dark", Vector3(1.0, 0.34, 0.1), at + Vector3((i - 11) * 1.0, 0.1, side * 1.52), Vector3.ZERO, 0.01)
		for i in 7:
			var x := (i - 3) * 3.6
			kit.pipe(&"metal", 0.11, [at + Vector3(x, 0.0, side * 1.3), at + Vector3(x, -4.0, side * 1.7)], 6)
			if i < 6:
				kit.pipe(&"steel", 0.05, [at + Vector3(x, -0.1, side * 1.3), at + Vector3(x + 3.6, -3.2, side * 1.6)], 4)
	for i in 5:
		_half_built(kit, at + Vector3((i - 2) * 4.5, 0.25, 0.0), i)
	# Portale mit Greifern dazwischen, sie arbeiten nur, solange gefertigt wird.
	for i in 4:
		var x := (i - 1.5) * 4.5
		for side: float in [-1.0, 1.0]:
			kit.box(&"stripe", Vector3(0.3, 2.9, 0.3), at + Vector3(x, 1.5, side * 1.7), Vector3.ZERO, 0.03)
		kit.box(&"stripe", Vector3(0.36, 0.36, 3.7), at + Vector3(x, 3.0, 0.0), Vector3.ZERO, 0.03)
		var arm := BuildingSite.part()
		arm.tube(&"metal", 0.26, 0.5, Vector3.ZERO, Vector3.UP, -1.0, 12)
		arm.box(&"stripe", Vector3(1.7, 0.24, 0.24), Vector3(0.75, -0.25, 0.0), Vector3(0.0, 0.0, -0.35), 0.03)
		arm.box(&"metal", Vector3(0.18, 0.8, 0.18), Vector3(1.55, -0.9, 0.0), Vector3.ZERO, 0.02)
		arm.ball(&"lamp", Vector3.ONE * 0.1, Vector3(1.55, -1.35, 0.0), 6)
		site.sway(arm, at + Vector3(x, 2.7, 0.0), 0.8, 3.0 + i * 0.7, Vector3.UP, &"busy")


## Panzer in der Fertigung: Wanne, Laufwerk, Drehkranz, Turm, Rohr. `stage` zählt von 0 bis 4.
static func _half_built(kit: MeshKit, at: Vector3, stage: int) -> void:
	var paint: StringName = &"paint" if stage > 2 else &"red"
	kit.box(paint, Vector3(3.2, 0.5, 1.2), at + Vector3.UP * 0.55, Vector3.ZERO, 0.1)
	if stage > 0:
		for side: float in [-1.0, 1.0]:
			kit.box(&"rubber", Vector3(3.3, 0.55, 0.32), at + Vector3(0.0, 0.32, side * 0.75), Vector3.ZERO, 0.14)
	if stage > 1:
		kit.tube(&"steel", 0.55, 0.16, at + Vector3.UP * 0.86, Vector3.UP, -1.0, 16)
	if stage > 2:
		kit.box(paint, Vector3(1.6, 0.42, 1.1), at + Vector3(-0.1, 1.1, 0.0), Vector3.ZERO, 0.12)
	if stage > 3:
		kit.pipe(paint, 0.07, [at + Vector3(0.6, 1.1, 0.0), at + Vector3(2.0, 1.16, 0.0)], 8)


## Anbau auf dem Hallendach mit Stapeln von Panzerplatten und einem Schild auf der Tafel
static func _armour_shop(site: BuildingSite) -> void:
	var kit := site.kit
	const BLOCK := Vector3(9.0, 4.3, 5.0)
	var at := Vector3(6.6, 5.5, -3.4)
	kit.box(&"wall", BLOCK, at + Vector3.UP * BLOCK.y / 2.0, Vector3.ZERO, 0.05)
	Parts.flat_roof(kit, at + Vector3.UP * BLOCK.y, Vector2(BLOCK.x, BLOCK.z))
	kit.box(&"team", Vector3(BLOCK.x + 0.04, 0.36, 0.06), at + Vector3(0.0, BLOCK.y - 0.3, BLOCK.z / 2.0 + 0.02), Vector3.ZERO, 0.01)
	Parts.window_row(kit, at + Vector3(-3.2, 3.2, BLOCK.z / 2.0 + 0.03), at + Vector3(3.2, 3.2, BLOCK.z / 2.0 + 0.03), 4)
	var top := at + Vector3.UP * (BLOCK.y + 0.15)
	# Platten liegen und stehen auf dem Dach.
	for i in 6:
		kit.box(&"steel" if i % 2 == 0 else &"metal", Vector3(2.6, 0.14, 1.7), top + Vector3(-3.0 + (i % 2) * 0.12, 0.1 + i * 0.17, 0.9), Vector3(0.0, 0.05 * (i % 3 - 1), 0.0), 0.02)
	for i in 5:
		kit.box(&"steel", Vector3(0.12, 1.7, 2.0), top + Vector3(-3.9 + i * 0.42, 0.85, -1.2), Vector3(0.0, 0.0, -0.22), 0.02)
	kit.box(&"stripe", Vector3(2.6, 0.16, 0.16), top + Vector3(-3.0, 0.08, -0.1), Vector3.ZERO, 0.02)
	# Schild
	var frame := _board(kit, top + Vector3(1.9, 1.9, 0.3), 3.6, &"dark")
	var rim: Array[Vector2] = [
		Vector2(-1.2, 1.25), Vector2(0.0, 1.5), Vector2(1.2, 1.25), Vector2(1.15, 0.0), Vector2(0.75, -0.85), Vector2(0.0, -1.5),
		Vector2(-0.75, -0.85), Vector2(-1.15, 0.0), Vector2(-1.2, 1.25),
	]
	var edge := PackedVector3Array()
	for point in rim:
		edge.append(frame * Vector3(point.x, point.y, 0.12))
	kit.pipe(&"mark", 0.13, edge, 6)
	for i in 5:
		var y := 0.95 - i * 0.45
		var half := 1.0 if y > 0.0 else lerpf(1.0, 0.25, -y / 1.3)
		kit.box(&"steel", Vector3(half * 2.0 - 0.1, 0.36, 0.06), frame * Vector3(0.0, y, 0.1), Vector3(-0.55, 0.0, 0.0), 0.02)
