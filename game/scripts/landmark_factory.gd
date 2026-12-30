# SPDX-License-Identifier: GPL-3.0-or-later
class_name LandmarkFactory
extends RefCounted
## Modelle der zivilen Gebäude: Krankenhaus, Funkturm, Raffinerie und Bahnhof. Die Straßenseite liegt
## bei +z. An jedem steht ein Fahnenmast, der zeigt, wer es hält.

const Parts := preload("res://scripts/building_parts.gd")
const BLUE := Color(0.03, 0.13, 0.36)

static var _models: Dictionary[String, Dictionary] = {}


## Modell mit `body`, `pad`, `rubble` und `scaffold`, `height`, `smoke` und `movers` wie bei `StructureFactory`, dazu `pole`,
## der Fuß des Fahnenmasts, `sign` mit dem Schriftzug und `flare`, die Mündung einer Fackel. `size` ist
## die Grundfläche in Metern, `style` eine Bauweise aus `HouseFactory`.
static func build(id: String, size: Vector2, style: String) -> Dictionary:
	var key := "%s %s" % [id, style]
	if _models.has(key):
		return _models[key]
	var materials := HouseFactory._materials(style)
	materials[&"blue"] = StructureFactory.fitting(BLUE, 0.6)
	var site := BuildingSite.new(size, 0, materials)
	var model := {size = size, pole = Vector3(-size.x / 2.0 + 1.6, 0.0, size.y / 2.0 - 1.4)}
	match id:
		"hospital": _hospital(site, model)
		"radio_tower": _radio_tower(site, model)
		"refinery": _refinery(site, model)
		"station": _station(site, model)
	_flagpole(site.kit, model.pole)
	var pad := MeshKit.new()
	pad.box(&"tar" if id == "hospital" else &"slab", Vector3(size.x - 0.4, 1.5, size.y - 0.4), Vector3.UP * -0.6, Vector3.ZERO, 0.06)
	model.pad = pad.finish(materials)
	model.height = site.height()
	model.body = site.kit.finish(materials)
	model.rubble = StructureFactory._debris(size).finish(materials)
	model.scaffold = StructureFactory._scaffold(size, model.height).finish(materials)
	model.smoke = site.smoke
	model.movers = site.movers
	_models[key] = model
	return model


## Höhe der Fahne, wenn sie ganz oben ist
const FLAG_TOP := 9.0
const FLAG := Vector2(3.4, 2.1)


static func flag() -> ArrayMesh:
	return BuildingSite._cloth(FLAG)


static func _flagpole(kit: MeshKit, foot: Vector3) -> void:
	kit.firm = true
	kit.tube(&"steel", 0.1, FLAG_TOP + 0.3, foot + Vector3.UP * (FLAG_TOP + 0.3) / 2.0, Vector3.UP, 0.06, 10)
	kit.ball(&"gold", Vector3.ONE * 0.16, foot + Vector3.UP * (FLAG_TOP + 0.4), 10)
	kit.tube(&"concrete", 0.7, 0.4, foot + Vector3.UP * 0.32, Vector3.UP, 0.6, 14)
	kit.firm = false


## Fensterband mit Pfosten an einer Wand, die nach `turn` zeigt. `at` ist die Mitte auf der Wand.
static func _band(kit: MeshKit, at: Vector3, width: float, tall: float, turn := 0.0) -> void:
	kit.place(Transform3D(Basis(Vector3.UP, turn), at))
	kit.box(&"glass", Vector3(width, tall, 0.08), Vector3.ZERO, Vector3.ZERO, 0.01)
	for y: float in [-0.5, 0.5]:
		kit.box(&"panel", Vector3(width + 0.2, 0.12, 0.18), Vector3(0.0, y * (tall + 0.1), 0.02), Vector3.ZERO, 0.01)
	var count := maxi(int(width / 1.7), 1)
	for i in count + 1:
		kit.box(&"panel", Vector3(0.1, tall, 0.14), Vector3((i / float(count) - 0.5) * width, 0.0, 0.02), Vector3.ZERO, 0.01)
	kit.place()


## Bettenhaus mit Landeplatz auf dem Dach, davor die Notaufnahme mit Vordach.
static func _hospital(site: BuildingSite, model: Dictionary) -> void:
	var kit := site.kit
	var beds := Vector3(23.0, 14.4, 8.6)
	var at := Vector3(-4.6, 0.0, -4.7)
	HouseFactory._walls(kit, beds, at)
	for story in 4:
		var y := 1.95 + story * 3.5
		_band(kit, at + Vector3(0.0, y, beds.z / 2.0 + 0.03), beds.x - 3.4, 1.7)
		_band(kit, at + Vector3(0.0, y, -beds.z / 2.0 - 0.03), beds.x - 3.4, 1.7, PI)
		_band(kit, at + Vector3(-beds.x / 2.0 - 0.03, y, 0.0), beds.z - 3.6, 1.7, -PI / 2.0)
		kit.box(&"concrete", Vector3(beds.x + 0.14, 0.2, beds.z + 0.14), at + Vector3.UP * (y + 1.6), Vector3.ZERO, 0.02)
	Parts.flat_roof(kit, at + Vector3.UP * beds.y, Vector2(beds.x, beds.z))
	# Treppenhaus mit Leuchtschild
	kit.box(&"blue", Vector3(3.4, beds.y + 2.6, 1.0), at + Vector3(-beds.x / 2.0 + 2.6, (beds.y + 2.6) / 2.0, beds.z / 2.0 + 0.2), Vector3.ZERO, 0.04)
	_letter(kit, at + Vector3(-beds.x / 2.0 + 2.6, beds.y + 0.6, beds.z / 2.0 + 0.74), 1.9)
	# Landeplatz
	var deck := at + Vector3(4.6, beds.y + 0.2, 0.0)
	kit.tube(&"concrete", 4.7, 0.5, deck + Vector3.UP * 0.4, Vector3.UP, -1.0, 28)
	kit.tube(&"tar", 4.5, 0.06, deck + Vector3.UP * 0.68, Vector3.UP, -1.0, 28)
	for i in 24:
		var turn := i * TAU / 24.0
		kit.box(&"mark", Vector3(0.24, 0.02, 0.98), deck + Vector3(cos(turn) * 3.75, 0.73, sin(turn) * 3.75), Vector3(0.0, -turn, 0.0), 0.002)
		if i % 4 == 0:
			kit.ball(&"lamp", Vector3.ONE * 0.13, deck + Vector3(cos(turn) * 4.6, 0.75, sin(turn) * 4.6), 8)
	for x: float in [-1.0, 1.0]:
		kit.box(&"mark", Vector3(0.55, 0.02, 3.4), deck + Vector3(x, 0.73, 0.0), Vector3.ZERO, 0.002)
	kit.box(&"mark", Vector3(1.6, 0.02, 0.55), deck + Vector3.UP * 0.73, Vector3.ZERO, 0.002)
	Parts.air_unit(kit, at + Vector3(-4.6, beds.y + 0.1, -1.4), Vector3(2.6, 1.4, 1.8))
	Parts.air_unit(kit, at + Vector3(-7.8, beds.y + 0.1, -1.4), Vector3(1.8, 1.1, 1.5))
	# Flacher Flügel mit den Behandlungsräumen
	var wing := Vector3(9.4, 7.4, 12.0)
	var side := Vector3(11.8, 0.0, -3.0)
	HouseFactory._walls(kit, wing, side)
	for story in 2:
		var y := 2.0 + story * 3.5
		_band(kit, side + Vector3(0.0, y, wing.z / 2.0 + 0.03), wing.x - 2.0, 1.7)
		_band(kit, side + Vector3(wing.x / 2.0 + 0.03, y, 0.0), wing.z - 2.4, 1.7, PI / 2.0)
		_band(kit, side + Vector3(0.0, y, -wing.z / 2.0 - 0.03), wing.x - 2.0, 1.7, PI)
	Parts.flat_roof(kit, side + Vector3.UP * wing.y, Vector2(wing.x, wing.z))
	Parts.air_unit(kit, side + Vector3(1.6, wing.y + 0.1, -3.0), Vector3(2.0, 1.2, 1.6))
	site.smoke.append(Parts.chimney(kit, side + Vector3(-3.2, wing.y, -4.6), 4.2, 0.5, &"steel"))
	# Notaufnahme: verglaste Halle, Vordach und Vorfahrt
	var hall := Vector3(-1.6, 0.0, 1.6)
	kit.box(&"glass", Vector3(11.0, 3.4, 4.2), hall + Vector3.UP * 1.85, Vector3.ZERO, 0.02)
	for i in 7:
		kit.box(&"panel", Vector3(0.14, 3.5, 4.3), hall + Vector3((i / 6.0 - 0.5) * 11.0, 1.8, 0.02), Vector3.ZERO, 0.01)
	kit.box(&"concrete", Vector3(11.6, 0.34, 9.0), hall + Vector3(0.0, 3.75, 2.2), Vector3.ZERO, 0.05)
	kit.box(&"blue", Vector3(11.7, 0.7, 0.14), hall + Vector3(0.0, 3.85, 6.72), Vector3.ZERO, 0.02)
	for x: float in [-5.0, 0.0, 5.0]:
		kit.tube(&"steel", 0.16, 3.6, hall + Vector3(x, 1.9, 6.2), Vector3.UP, -1.0, 12)
	model.sign = {text = "KRANKENHAUS", at = hall + Vector3(0.0, 3.85, 6.81), width = 0.0098}
	# Zwei Krankenwagen, einer steht unter dem Vordach
	_van(kit, Vector3(1.4, 0.2, 6.3), 0.06)
	_van(kit, Vector3(12.0, 0.2, 6.6), PI / 2.0 + 0.05)
	for i in 6:
		kit.box(&"mark", Vector3(0.14, 0.02, 4.6), Vector3(9.0 + i * 1.6, 0.17, 6.7), Vector3.ZERO, 0.002)
	for x: float in [-13.0, -10.6, -8.2]:
		kit.ball(&"turf", Vector3(0.95, 0.8, 0.95), Vector3(x, 0.55, 2.2), 10)
	Parts.floodlight(kit, Vector3(16.8, 0.0, 8.9), -1.0)


## Weißes „H“ für Krankenhaus
static func _letter(kit: MeshKit, at: Vector3, tall: float) -> void:
	for x: float in [-1.0, 1.0]:
		kit.box(&"porcelain", Vector3(tall * 0.2, tall, 0.1), at + Vector3(x * tall * 0.28, 0.0, 0.0), Vector3.ZERO, 0.01)
	kit.box(&"porcelain", Vector3(tall * 0.4, tall * 0.2, 0.1), at, Vector3.ZERO, 0.01)


static func _van(kit: MeshKit, at: Vector3, turn: float) -> void:
	kit.place(Transform3D(Basis(Vector3.UP, turn), at))
	kit.side_profile(&"porcelain", [
		Vector2(-2.7, 0.35), Vector2(2.6, 0.35), Vector2(2.75, 0.95), Vector2(1.9, 1.25), Vector2(1.3, 2.05), Vector2(0.9, 2.5), Vector2(-2.7, 2.5),
	], 2.0, 0.0, 0.08)
	kit.side_profile(&"glass", [Vector2(1.9, 1.28), Vector2(1.96, 1.28), Vector2(1.36, 2.1), Vector2(1.3, 2.1)], 1.7, 0.0, 0.01)
	for z: float in [-1.0, 1.0]:
		kit.box(&"stripe", Vector3(5.1, 0.34, 0.03), Vector3(-0.1, 1.05, z * 1.01), Vector3.ZERO, 0.005)
		kit.box(&"glass", Vector3(0.8, 0.6, 0.03), Vector3(1.0, 1.75, z * 1.0), Vector3.ZERO, 0.005)
		for x: float in [-1.7, 1.7]:
			kit.tube(&"rubber", 0.42, 0.26, Vector3(x, 0.42, z * 0.88), Vector3.BACK, -1.0, 16)
			kit.tube(&"steel", 0.22, 0.28, Vector3(x, 0.42, z * 0.88), Vector3.BACK, -1.0, 12)
	kit.box(&"blue", Vector3(0.3, 0.2, 1.5), Vector3(0.6, 2.6, 0.0), Vector3.ZERO, 0.04)
	kit.place()


## Abgespannter Gittermast auf vier Beinen, daneben Technikhaus und Erdfunkstelle.
static func _radio_tower(site: BuildingSite, _model: Dictionary) -> void:
	var kit := site.kit
	const TOP := 40.0
	const FIELDS := 10
	var foot := Vector3(1.4, 0.1, -0.6)
	var corner := func(i: int, y: float) -> Vector3:
		var turn := i * PI / 2.0 + PI / 4.0
		var share := y / TOP
		return foot + Vector3(cos(turn), 0.0, sin(turn)) * lerpf(4.6, 0.9, 1.0 - pow(1.0 - share, 1.7)) + Vector3.UP * y
	kit.firm = true
	for i in 4:
		kit.box(&"concrete", Vector3(1.7, 0.9, 1.7), corner.call(i, 0.0) + Vector3.UP * 0.2, Vector3(0.0, PI / 4.0, 0.0), 0.06)
		for level in FIELDS:
			var low := TOP * level / FIELDS
			var high := TOP * (level + 1) / FIELDS
			var paint: StringName = &"red" if level % 2 == 0 else &"porcelain"
			kit.pipe(paint, lerpf(0.2, 0.12, level / 9.0), [corner.call(i, low), corner.call(i, high)], 7)
			kit.pipe(paint, 0.08, [corner.call(i, high), corner.call(i + 1, high)], 5)
			kit.pipe(paint, 0.06, [corner.call(i, low), corner.call(i + 1, high)], 4)
			kit.pipe(paint, 0.06, [corner.call(i + 1, low), corner.call(i, high)], 4)
	# Bühnen mit Geländer und Richtfunkschüsseln
	for deck: Array in [[24.0, 2.6], [32.0, 2.2]]:
		var y: float = deck[0]
		var reach: float = deck[1]
		kit.tube(&"metal", reach, 0.16, foot + Vector3.UP * y, Vector3.UP, -1.0, 16)
		for rail: float in [0.55, 1.05]:
			var ring := PackedVector3Array()
			for i in 17:
				ring.append(foot + Vector3(cos(i * TAU / 16.0) * reach, y + rail, sin(i * TAU / 16.0) * reach))
			kit.pipe(&"steel", 0.035, ring, 4)
		for i in 4:
			var turn := i * TAU / 4.0 + y * 0.35
			var out := Vector3(cos(turn), 0.0, sin(turn))
			var hub := foot + out * (reach - 0.2) + Vector3.UP * (y + 1.2)
			kit.tube(&"porcelain", 0.95, 0.5, hub + out * 0.5, out, 0.8, 18)
			kit.tube(&"steel", 0.12, 0.8, hub, out, -1.0, 8)
	for i in 3:
		var turn := i * TAU / 3.0
		for y: float in [36.0, 38.6]:
			kit.box(&"porcelain", Vector3(0.24, 2.0, 0.4), foot + Vector3(cos(turn) * 1.3, y, sin(turn) * 1.3), Vector3(0.0, -turn, 0.0), 0.04)
	for i in 3:
		kit.tube(&"red" if i % 2 == 0 else &"porcelain", 0.22 - i * 0.04, 2.4, foot + Vector3.UP * (TOP + 1.2 + i * 2.4), Vector3.UP, -1.0, 10)
	kit.ball(&"beacon", Vector3.ONE * 0.36, foot + Vector3.UP * (TOP + 7.5), 10)
	for i: int in [0, 2]:
		kit.ball(&"beacon", Vector3.ONE * 0.26, corner.call(i, 20.0), 8)
	kit.firm = false
	# Technikhaus und Kabelbrücke
	var hut := Vector3(-5.0, 0.0, -6.0)
	kit.box(&"wall", Vector3(7.4, 3.4, 4.6), hut + Vector3.UP * 1.8, Vector3.ZERO, 0.04)
	Parts.flat_roof(kit, hut + Vector3.UP * 3.5, Vector2(7.4, 4.6))
	Parts.air_unit(kit, hut + Vector3(1.6, 3.6, 0.0))
	Parts.air_unit(kit, hut + Vector3(-1.4, 3.6, 0.0))
	kit.box(&"metal", Vector3(1.2, 2.2, 0.08), hut + Vector3(-2.0, 1.3, 2.32), Vector3.ZERO, 0.02)
	Parts.window_row(kit, hut + Vector3(-0.4, 2.0, 2.33), hut + Vector3(2.8, 2.0, 2.33), 3)
	kit.box(&"metal", Vector3(6.0, 0.14, 0.7), hut + Vector3(6.0, 3.3, 2.0), Vector3(0.0, -0.35, 0.0), 0.02)
	# Erdfunkstelle, sie folgt langsam den Satelliten
	var dish := BuildingSite.part()
	Parts.dish(dish, Vector3.ZERO, Vector3(0.0, 0.75, 1.0), 2.3)
	kit.tube(&"concrete", 1.3, 0.6, Vector3(6.4, 0.4, 6.0), Vector3.UP, 1.1, 18)
	site.sway(dish, Vector3(6.4, 0.7, 6.0), 0.5, 60.0, Vector3.UP, &"built")
	# Zaun, vorne offen
	var edge := 9.3
	var line := [Vector3(-3.0, 0.0, edge), Vector3(-edge, 0.0, edge), Vector3(-edge, 0.0, -edge), Vector3(edge, 0.0, -edge), Vector3(edge, 0.0, edge), Vector3(2.0, 0.0, edge)]
	for i in line.size() - 1:
		_fence(kit, line[i], line[i + 1])


static func _fence(kit: MeshKit, from: Vector3, to: Vector3) -> void:
	var count := maxi(int(from.distance_to(to) / 2.6), 1)
	for i in count + 1:
		kit.tube(&"steel", 0.05, 2.0, from.lerp(to, i / float(count)) + Vector3.UP * 1.0, Vector3.UP, -1.0, 6)
	for y: float in [0.3, 0.75, 1.2, 1.65, 1.95]:
		kit.pipe(&"steel", 0.018, [from + Vector3.UP * y, to + Vector3.UP * y], 3)


## Kolonnen, Tanks und Rohrbrücke, am Rand die Fackel.
static func _refinery(site: BuildingSite, model: Dictionary) -> void:
	var kit := site.kit
	# Kolonnen mit Laufringen, Leiter und Kopfleitung zur Rohrbrücke
	for column: Array in [[-10.6, 1.5, 19.0], [-6.2, 1.15, 14.5], [-2.6, 0.9, 11.0]]:
		var foot := Vector3(column[0], 0.15, -7.4)
		var radius: float = column[1]
		var tall: float = column[2]
		kit.tube(&"concrete", radius + 0.6, 0.8, foot + Vector3.UP * 0.4, Vector3.UP, -1.0, 20)
		kit.tube(&"steel", radius, tall, foot + Vector3.UP * (tall / 2.0 + 0.6), Vector3.UP, -1.0, 24)
		kit.ball(&"steel", Vector3(radius, radius * 0.7, radius), foot + Vector3.UP * (tall + 0.6), 20)
		for i in int(tall / 4.6):
			var y := 4.6 + i * 4.4
			kit.tube(&"metal", radius + 0.75, 0.12, foot + Vector3.UP * y, Vector3.UP, -1.0, 20)
			var rail := PackedVector3Array()
			for step in 17:
				rail.append(foot + Vector3(cos(step * TAU / 16.0) * (radius + 0.7), y + 1.0, sin(step * TAU / 16.0) * (radius + 0.7)))
			kit.pipe(&"stripe", 0.04, rail, 4)
		for x: float in [-0.25, 0.25]:
			kit.pipe(&"metal", 0.04, [foot + Vector3(x, 0.6, radius + 0.2), foot + Vector3(x, tall, radius + 0.2)], 4)
		kit.pipe(&"steel", 0.24, [
			foot + Vector3.UP * (tall + 0.9), foot + Vector3.UP * (tall + 2.0), foot + Vector3(radius + 0.9, tall + 2.0, 0.6),
			foot + Vector3(radius + 0.9, 5.2, 0.6), foot + Vector3(radius + 0.9, 5.2, 6.4),
		], 10)
	# Rohrbrücke
	for i in 8:
		var x := -14.0 + i * 4.0
		for z: float in [-2.0, 0.4]:
			kit.box(&"metal", Vector3(0.22, 5.0, 0.22), Vector3(x, 2.6, z), Vector3.ZERO, 0.02)
		for y: float in [3.6, 5.0]:
			kit.box(&"metal", Vector3(0.18, 0.2, 2.6), Vector3(x, y, -0.8), Vector3.ZERO, 0.02)
	for i in 5:
		var paint: StringName = [&"steel", &"stripe", &"porcelain", &"steel", &"red"][i]
		kit.pipe(paint, 0.17 + 0.05 * (i % 2), [Vector3(-14.6, 5.3, -1.75 + i * 0.48), Vector3(14.8, 5.3, -1.75 + i * 0.48)], 9)
		if i < 3:
			kit.pipe(&"steel", 0.15, [Vector3(-14.6, 3.85, -1.6 + i * 0.7), Vector3(14.8, 3.85, -1.6 + i * 0.7)], 8)
	# Große Tanks mit Wendeltreppe in einer Auffangwanne
	kit.box(&"concrete", Vector3(18.6, 0.8, 0.3), Vector3(8.4, 0.5, -3.3), Vector3.ZERO, 0.04)
	for x: float in [-0.9, 17.5]:
		kit.box(&"concrete", Vector3(0.3, 0.8, 10.0), Vector3(x, 0.5, -8.3), Vector3.ZERO, 0.04)
	for i in 2:
		var tank := Vector3(3.8 + i * 9.0, 0.15, -8.4)
		kit.tube(&"porcelain", 4.0, 6.8, tank + Vector3.UP * 3.4, Vector3.UP, -1.0, 36)
		kit.tube(&"porcelain", 4.05, 0.7, tank + Vector3.UP * 7.1, Vector3.UP, 0.6, 36)
		kit.tube(&"blue" if i == 0 else &"red", 4.03, 0.6, tank + Vector3.UP * 5.9, Vector3.UP, -1.0, 36)
		for step in 26:
			var turn := 0.4 + step * 0.075
			kit.box(&"metal", Vector3(0.9, 0.06, 0.34), tank + Vector3(cos(turn) * 4.45, 0.35 + step * 0.26, sin(turn) * 4.45), Vector3(0.0, -turn, 0.0), 0.005)
		kit.pipe(&"steel", 0.2, [tank + Vector3(0.0, 0.7, 4.0), tank + Vector3(0.0, 0.7, 5.6), tank + Vector3(0.0, 3.8, 6.4)], 9)
	# Kugelbehälter für Flüssiggas
	for i in 2:
		var ball := Vector3(7.6 + i * 6.6, 4.0, 7.6)
		kit.ball(&"porcelain", Vector3.ONE * 2.75, ball, 26)
		kit.tube(&"stripe", 2.79, 0.22, ball, Vector3.UP, -1.0, 28)
		for leg in 6:
			var turn := leg * TAU / 6.0
			kit.pipe(&"steel", 0.13, [ball + Vector3(cos(turn) * 2.6, -0.4, sin(turn) * 2.6), Vector3(ball.x + cos(turn) * 2.7, 0.1, ball.z + sin(turn) * 2.7)], 7)
		kit.pipe(&"steel", 0.14, [ball + Vector3.DOWN * 2.7, Vector3(ball.x, 0.7, ball.z), Vector3(ball.x, 0.7, 2.0), Vector3(ball.x, 3.8, 0.0)], 8)
	# Ofen mit Kamin
	var furnace := Vector3(-13.2, 0.0, 4.6)
	kit.box(&"bricks", Vector3(5.0, 5.2, 4.6), furnace + Vector3.UP * 2.7, Vector3.ZERO, 0.05)
	for x: float in [-2.55, -0.85, 0.85, 2.55]:
		kit.box(&"metal", Vector3(0.22, 5.4, 4.8), furnace + Vector3(x, 2.75, 0.0), Vector3.ZERO, 0.02)
	kit.box(&"metal", Vector3(5.4, 0.3, 5.0), furnace + Vector3.UP * 5.4, Vector3.ZERO, 0.03)
	site.smoke.append(Parts.chimney(kit, furnace + Vector3.UP * 5.4, 10.0, 0.75, &"steel", true))
	# Leitwarte
	var hut := Vector3(-3.4, 0.0, 8.6)
	kit.box(&"wall", Vector3(9.0, 3.6, 5.4), hut + Vector3.UP * 1.9, Vector3.ZERO, 0.04)
	Parts.flat_roof(kit, hut + Vector3.UP * 3.7, Vector2(9.0, 5.4))
	_band(kit, hut + Vector3(-0.8, 2.1, 2.73), 6.0, 1.3)
	kit.box(&"metal", Vector3(1.2, 2.3, 0.08), hut + Vector3(3.4, 1.3, 2.72), Vector3.ZERO, 0.02)
	Parts.air_unit(kit, hut + Vector3(-2.0, 3.8, -0.6), Vector3(2.0, 1.2, 1.6))
	Parts.barrels(kit, Vector3(2.6, 0.0, 11.0))
	# Fackel
	var torch := Vector3(16.8, 0.0, 1.0)
	kit.firm = true
	kit.tube(&"steel", 0.3, 24.0, torch + Vector3.UP * 12.0, Vector3.UP, 0.22, 12)
	for i in 3:
		var turn := i * TAU / 3.0 + 0.5
		kit.pipe(&"metal", 0.03, [torch + Vector3.UP * 19.0, torch + Vector3(clampf(cos(turn) * 6.0, -6.0, 0.8), 0.1, sin(turn) * 6.0)], 3)
	kit.tube(&"dark", 0.36, 1.2, torch + Vector3.UP * 24.4, Vector3.UP, -1.0, 12)
	kit.firm = false
	model.flare = torch + Vector3.UP * 25.2
	Parts.floodlight(kit, Vector3(-17.0, 0.0, -12.8), 1.0)
	Parts.floodlight(kit, Vector3(-17.0, 0.0, 0.4), 1.0)


## Bahnhof aus Backstein. Der Bahnsteig liegt hinten.
static func _station(site: BuildingSite, model: Dictionary) -> void:
	var kit := site.kit
	var area := site.size
	var hall := Vector3(13.0, 7.4, 7.6)
	var wing := Vector3((area.x - hall.x) / 2.0 - 1.2, 4.4, 6.2)
	# Der Bahnsteig liegt höher als der Vorplatz.
	kit.box(&"slab", Vector3(area.x - 0.2, 1.4, 5.0), Vector3(0.0, -0.35, -area.y / 2.0 + 2.6), Vector3.ZERO, 0.05)
	kit.box(&"bricks", hall, Vector3(0.0, hall.y / 2.0, 0.6), Vector3.ZERO, 0.04)
	HouseFactory._roof(kit, Vector2(hall.x, hall.z), Vector3(0.0, hall.y, 0.6), 3.4, true, 0.45, &"bricks")
	for side: float in [-1.0, 1.0]:
		var at := Vector3(side * (hall.x + wing.x) / 2.0, 0.0, 0.6)
		kit.box(&"bricks", wing, at + Vector3.UP * wing.y / 2.0, Vector3.ZERO, 0.04)
		HouseFactory._roof(kit, Vector2(wing.x, wing.z), at + Vector3.UP * wing.y, 2.0, false, 0.45, &"bricks")
		HouseFactory._row(kit, wing, 0.0, 6, 2.2, false, -1, at)
		HouseFactory._row(kit, wing, PI, 6, 2.2, false, -1, at)
	var front := 0.6 + hall.z / 2.0
	# Hohes Bogenfenster aus drei Streben, darüber die Uhr
	for x: float in [-1.0, 0.0, 1.0]:
		kit.box(&"concrete", Vector3(2.7, 4.6 if x == 0.0 else 3.8, 0.12), Vector3(x * 3.6, 2.7 if x == 0.0 else 2.3, front), Vector3.ZERO, 0.02)
		kit.box(&"glass", Vector3(2.3, 4.2 if x == 0.0 else 3.4, 0.08), Vector3(x * 3.6, 2.6 if x == 0.0 else 2.2, front + 0.06), Vector3.ZERO, 0.01)
	var clock := Vector3(0.0, hall.y + 0.7, front + 0.08)
	kit.tube(&"concrete", 1.02, 0.14, clock, Vector3.BACK, -1.0, 24)
	kit.tube(&"porcelain", 0.88, 0.18, clock, Vector3.BACK, -1.0, 24)
	for i in 12:
		var turn := i * TAU / 12.0
		kit.box(&"dark", Vector3(0.07, 0.2, 0.03), clock + Vector3(sin(turn) * 0.72, cos(turn) * 0.72, 0.1), Vector3(0.0, 0.0, -turn), 0.004)
	# Bahnsteigdach
	var rear := 0.6 - hall.z / 2.0
	kit.box(&"roof", Vector3(area.x - 1.0, 0.14, 3.4), Vector3(0.0, 3.7, rear - 1.6), Vector3(-0.08, 0.0, 0.0), 0.02)
	for i in 8:
		var x := (i / 7.0 - 0.5) * (area.x - 3.0)
		kit.tube(&"shutter", 0.11, 3.4, Vector3(x, 1.9, rear - 2.5), Vector3.UP, -1.0, 8)
		if i % 2:
			kit.box(&"wood", Vector3(1.8, 0.1, 0.5), Vector3(x, 0.85, rear - 0.9), Vector3.ZERO, 0.02)
			for leg: float in [-0.7, 0.7]:
				kit.box(&"metal", Vector3(0.08, 0.5, 0.4), Vector3(x + leg, 0.6, rear - 0.9), Vector3.ZERO, 0.01)
	kit.box(&"stripe", Vector3(area.x - 0.4, 0.03, 0.22), Vector3(0.0, 0.37, -area.y / 2.0 + 0.6), Vector3.ZERO, 0.005)
	model.clock = clock + Vector3.BACK * 0.13
	model.hand = 0.62
