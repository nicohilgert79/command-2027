# SPDX-License-Identifier: GPL-3.0-or-later
class_name HouseForms
extends RefCounted
## Weitere Hausformen für `HouseFactory`: Küste, Gebirge, Industrie und Vorstadt. Jede Funktion baut in
## `kit` und trägt `size` und `height` in `model` ein. Die Straßenseite liegt bei +z.

const Parts := preload("res://scripts/building_parts.gd")


static func build(form: String, kit: MeshKit, model: Dictionary) -> void:
	match form:
		"granary": _granary(kit, model)
		"boathouse": _boathouse(kit, model)
		"chalet": _chalet(kit, model, 1)
		"lodge": _chalet(kit, model, 3)
		"barn": _barn(kit, model)
		"works_hall": _works_hall(kit, model)
		"sawtooth": _sawtooth(kit, model)
		"office": _office(kit, model)
		"silos": _silos(kit, model)
		"factory": _factory(kit, model)
		"bungalow": _bungalow(kit, model)
		"modern": _modern(kit, model)
		"duplex": _duplex(kit, model)
		"apartments": _apartments(kit, model)


## Sonnenkollektoren auf der Seite `side` eines Satteldachs mit First entlang x
static func _collectors(kit: MeshKit, size: Vector2, at: Vector3, rise: float, side: float, count: int) -> void:
	var lean := atan2(rise, size.y / 2.0)
	for i in count:
		for row in 2:
			var share := 0.36 + row * 0.32
			var spot := at + Vector3((i - (count - 1) / 2.0) * 1.12, rise * (1.0 - share) + 0.26, side * size.y / 2.0 * share)
			kit.box(&"solar", Vector3(1.04, 0.06, 1.5), spot, Vector3(side * lean, 0.0, 0.0), 0.01)


# Küste

## Speicher am Hafen: fünf Böden, in der Mitte die Ladeluken, darüber der Kranbalken
static func _granary(kit: MeshKit, model: Dictionary) -> void:
	var size := Vector3(9.8, 13.6, 9.6)
	HouseFactory._walls(kit, size)
	HouseFactory._roof(kit, Vector2(size.x, size.z), Vector3.UP * size.y, 5.4, true, 0.2)
	for story in 5:
		var y := 1.7 + story * 2.65
		for side: float in [-1.0, 1.0]:
			for x: float in [-3.4, 3.4]:
				HouseFactory._window(kit, Vector3(x, y, side * (size.z / 2.0 + 0.02)), 0.0 if side > 0.0 else PI, Vector2(1.0, 1.2), false)
			for z: float in [-2.9, 0.0, 2.9]:
				HouseFactory._window(kit, Vector3(side * (size.x / 2.0 + 0.02), y, z), side * PI / 2.0, Vector2(0.9, 1.1), false)
			if story:
				kit.box(&"concrete", Vector3(size.x + 0.1, 0.16, 0.12), Vector3(0.0, y - 1.25, side * size.z / 2.0), Vector3.ZERO, 0.01)
		# Luken mit zwei Flügeln, einer steht offen
		var front := size.z / 2.0
		kit.box(&"dark", Vector3(1.9, 2.0, 0.08), Vector3(0.0, y, front + 0.02), Vector3.ZERO, 0.01)
		kit.box(&"shutter", Vector3(0.94, 2.0, 0.08), Vector3(-0.48, y, front + 0.07), Vector3.ZERO, 0.01)
		kit.box(&"shutter", Vector3(0.08, 2.0, 0.94), Vector3(0.98, y, front + 0.5), Vector3(0.0, 0.25, 0.0), 0.01)
	HouseFactory._window(kit, Vector3(0.0, size.y + 1.5, size.z / 2.0 + 0.02), 0.0, Vector2(1.3, 1.5), false)
	# Kranbalken mit Seil und Sack
	kit.box(&"wood", Vector3(0.26, 0.3, 2.4), Vector3(0.0, size.y + 3.2, size.z / 2.0 + 0.7), Vector3.ZERO, 0.02)
	kit.pipe(&"metal", 0.03, [Vector3(0.0, size.y + 3.1, size.z / 2.0 + 1.6), Vector3(0.0, 6.4, size.z / 2.0 + 1.6)], 4)
	kit.box(&"cloth", Vector3(0.9, 0.7, 0.7), Vector3(0.0, 6.0, size.z / 2.0 + 1.6), Vector3.ZERO, 0.16)
	model.size = Vector2(10.4, 10.4)
	model.height = size.y + 5.4


## Bootsschuppen, daneben liegt ein Boot kieloben auf Böcken
static func _boathouse(kit: MeshKit, model: Dictionary) -> void:
	var size := Vector3(6.0, 3.3, 9.0)
	var at := Vector3(-2.0, 0.0, 0.0)
	HouseFactory._walls(kit, size, at)
	HouseFactory._roof(kit, Vector2(size.x, size.z), at + Vector3.UP * size.y, 2.8, true, 0.4)
	for side: float in [-1.0, 1.0]:
		kit.box(&"trim", Vector3(1.75, 2.7, 0.08), at + Vector3(side * 0.9, 1.4, size.z / 2.0 + 0.02), Vector3.ZERO, 0.01)
		kit.box(&"shutter", Vector3(1.6, 2.55, 0.1), at + Vector3(side * 0.9, 1.35, size.z / 2.0 + 0.05), Vector3.ZERO, 0.01)
		kit.box(&"trim", Vector3(1.8, 0.12, 0.04), at + Vector3(side * 0.9, 1.35, size.z / 2.0 + 0.11), Vector3(0.0, 0.0, side * 0.95), 0.005)
	HouseFactory._row(kit, size, -PI / 2.0, 3, 1.9, false, -1, at)
	kit.tube(&"red", 0.42, 0.14, at + Vector3(0.0, 3.9, size.z / 2.0 + 0.1), Vector3.BACK, -1.0, 16)
	kit.tube(&"porcelain", 0.22, 0.16, at + Vector3(0.0, 3.9, size.z / 2.0 + 0.1), Vector3.BACK, -1.0, 12)
	for z: float in [-2.4, 1.6]:
		kit.box(&"wood", Vector3(2.0, 0.12, 0.14), Vector3(3.4, 0.7, z), Vector3.ZERO, 0.01)
		for x: float in [-0.8, 0.8]:
			kit.box(&"wood", Vector3(0.12, 0.7, 0.5), Vector3(3.4 + x, 0.35, z), Vector3.ZERO, 0.01)
	kit.place(Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(3.4, 0.8, -0.4)))
	kit.spine(&"blue", [[-3.0, 0.15, 0.55, 0.12], [-2.4, 0.3, 0.85, 0.34], [0.0, 0.36, 0.98, 0.44], [1.8, 0.3, 0.72, 0.36], [2.9, 0.16, 0.12, 0.14]], 0.0, 12)
	kit.box(&"wood", Vector3(5.2, 0.1, 0.1), Vector3(-0.1, 0.82, 0.0), Vector3.ZERO, 0.01)
	kit.place()
	model.size = Vector2(10.0, 9.4)
	model.height = size.y + 3.2


# Gebirge

## Unten Stein, darüber Holz mit Balkonen, das flache Dach steht weit über und ist mit Steinen beschwert.
## `stories` zählt die Geschosse aus Holz.
static func _chalet(kit: MeshKit, model: Dictionary, stories: int) -> void:
	var base := Vector3(9.4, 2.9, 8.4)
	var size := Vector3(10.0, 2.7 * stories, 9.0)
	kit.box(&"porcelain", base, Vector3.UP * base.y / 2.0, Vector3.ZERO, 0.03)
	kit.box(&"stone", Vector3(base.x + 0.16, 1.9, base.z + 0.16), Vector3.UP * -0.1, Vector3.ZERO, 0.04)
	kit.box(&"wall", size, Vector3.UP * (base.y + size.y / 2.0), Vector3.ZERO, 0.03)
	var top := base.y + size.y
	const RISE := 2.5
	HouseFactory._roof(kit, Vector2(size.x, size.z), Vector3.UP * top, RISE, true, 1.15)
	HouseFactory._row(kit, base, 0.0, 3, 1.7, true, 1)
	HouseFactory._row(kit, base, PI, 3, 1.7, false)
	for side: float in [-1.0, 1.0]:
		HouseFactory._row(kit, base, side * PI / 2.0, 2, 1.7, true)
	HouseFactory._door(kit, Vector3(0.0, 0.0, base.z / 2.0), false)
	for story in stories:
		var y := base.y + 1.45 + story * 2.7
		for turn: float in [0.0, PI, PI / 2.0, -PI / 2.0]:
			HouseFactory._row(kit, size, turn, 4 if absf(sin(turn)) < 0.5 else 2, y, true)
		# Balkon über die ganze Breite mit Blumenkästen
		var deck := Vector3(0.0, base.y + 0.06 + story * 2.7, size.z / 2.0 + 0.55)
		kit.box(&"wood", Vector3(size.x, 0.14, 1.1), deck, Vector3.ZERO, 0.02)
		kit.box(&"wood", Vector3(size.x, 0.1, 0.12), deck + Vector3(0.0, 0.98, 0.5), Vector3.ZERO, 0.01)
		for i in 25:
			kit.box(&"wood", Vector3(0.16, 0.86, 0.05), deck + Vector3((i - 12) * size.x / 25.0, 0.5, 0.5), Vector3.ZERO, 0.005)
		for x: float in [-3.4, -1.1, 1.1, 3.4]:
			kit.box(&"wood", Vector3(1.5, 0.2, 0.24), deck + Vector3(x, 1.0, 0.68), Vector3.ZERO, 0.01)
			for i in 5:
				kit.ball(&"crimson" if (i + int(x)) % 2 else &"turf", Vector3(0.18, 0.15, 0.17), deck + Vector3(x - 0.56 + i * 0.28, 1.16, 0.7), 6)
		for x: float in [-1.0, 1.0]:
			kit.box(&"wood", Vector3(0.16, 2.7, 0.16), deck + Vector3(x * (size.x / 2.0 - 0.1), 1.35, 0.48), Vector3.ZERO, 0.01)
	HouseFactory._window(kit, Vector3(0.0, top + 0.95, size.z / 2.0 + 0.02), 0.0, Vector2(1.3, 1.0), false)
	# Steine auf dem Dach
	var lean := atan2(RISE, size.x / 2.0)
	for side: float in [-1.0, 1.0]:
		for row in 2:
			for i in 6:
				var share := 0.35 + row * 0.42
				kit.ball(&"stone", Vector3(0.24, 0.17, 0.2), Vector3(side * size.x / 2.0 * share, top + RISE * (1.0 - share) + 0.34, (i - 2.5) * 1.75), 7)
			kit.box(&"wood", Vector3(0.12, 0.1, size.z + 0.7), Vector3(side * size.x / 2.0 * (0.39 + row * 0.42), top + RISE * (0.61 - row * 0.42) + 0.27, 0.0), Vector3(0.0, 0.0, -side * lean), 0.01)
	HouseFactory._chimney(kit, Vector3(2.0, top + RISE * 0.45, -1.6), 2.2)
	# Brennholz unter dem Dachüberstand
	for i in 21:
		kit.tube(&"wood", 0.15, 0.8, Vector3(-base.x / 2.0 - 0.5, 0.17 + (i % 3) * 0.29, -2.4 + floorf(i / 3.0) * 0.31), Vector3.RIGHT, -1.0, 6)
	model.size = Vector2(10.8, 10.4)
	model.height = top + RISE + 0.5


## Heustadel: Bohlen auf Steinen, oben das Heutor
static func _barn(kit: MeshKit, model: Dictionary) -> void:
	var size := Vector3(7.8, 4.4, 8.6)
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 0.0, 1.0]:
			kit.tube(&"stone", 0.5, 1.4, Vector3(x * 3.3, -0.1, z * 3.6), Vector3.UP, 0.4, 8)
	kit.box(&"wall", size, Vector3.UP * (size.y / 2.0 + 0.5), Vector3.ZERO, 0.03)
	for y: float in [0.62, 1.5, 2.4, 3.3, 4.2]:
		for side: float in [-1.0, 1.0]:
			kit.box(&"wood", Vector3(size.x + 0.5, 0.22, 0.2), Vector3(0.0, y, side * (size.z / 2.0 + 0.04)), Vector3.ZERO, 0.03)
			kit.box(&"wood", Vector3(0.2, 0.22, size.z + 0.5), Vector3(side * (size.x / 2.0 + 0.04), y + 0.2, 0.0), Vector3.ZERO, 0.03)
	HouseFactory._roof(kit, Vector2(size.x, size.z), Vector3.UP * (size.y + 0.5), 2.6, true, 0.9)
	kit.box(&"dark", Vector3(2.6, 2.7, 0.1), Vector3(0.0, 2.0, size.z / 2.0 + 0.1), Vector3.ZERO, 0.01)
	kit.box(&"door", Vector3(1.35, 2.7, 0.12), Vector3(-0.68, 2.0, size.z / 2.0 + 0.16), Vector3.ZERO, 0.02)
	kit.box(&"dark", Vector3(1.5, 1.2, 0.1), Vector3(0.0, size.y + 1.3, size.z / 2.0 + 0.04), Vector3.ZERO, 0.01)
	kit.ball(&"cloth", Vector3(0.75, 0.45, 0.4), Vector3(0.0, size.y + 1.0, size.z / 2.0 + 0.1), 9)
	kit.box(&"wood", Vector3(2.8, 0.14, 2.2), Vector3(0.0, 0.32, size.z / 2.0 + 1.1), Vector3(0.24, 0.0, 0.0), 0.02)
	model.size = Vector2(8.6, 10.0)
	model.height = size.y + 3.3


# Industrie

## Blechhalle mit Rolltor
static func _works_hall(kit: MeshKit, model: Dictionary) -> void:
	var size := Vector3(11.0, 5.6, 11.0)
	HouseFactory._walls(kit, size)
	Parts.gable(kit, Vector3.UP * size.y, Vector2(size.x, size.z), 1.5)
	var front := size.z / 2.0
	kit.box(&"metal", Vector3(4.6, 4.4, 0.12), Vector3(-1.8, 2.2, front + 0.02), Vector3.ZERO, 0.02)
	for i in 9:
		kit.box(&"steel", Vector3(4.2, 0.4, 0.1), Vector3(-1.8, 0.35 + i * 0.45, front + 0.08), Vector3.ZERO, 0.03)
	for x: float in [-4.35, 0.75]:
		kit.box(&"stripe", Vector3(0.3, 1.4, 0.3), Vector3(x, 0.7, front + 0.3), Vector3.ZERO, 0.03)
	kit.box(&"door", Vector3(1.1, 2.2, 0.1), Vector3(3.2, 1.2, front + 0.03), Vector3.ZERO, 0.01)
	kit.box(&"lamp", Vector3(0.6, 0.2, 0.3), Vector3(-1.8, 4.85, front + 0.2), Vector3.ZERO, 0.03)
	for side: float in [-1.0, 1.0]:
		LandmarkFactory._band(kit, Vector3(side * (size.x / 2.0 + 0.03), 4.3, 0.0), size.z - 2.0, 1.0, side * PI / 2.0)
		for z: float in [-4.0, 0.0, 4.0]:
			kit.tube(&"metal", 0.08, size.y, Vector3(side * (size.x / 2.0 + 0.1), size.y / 2.0, z), Vector3.UP, -1.0, 6)
	LandmarkFactory._band(kit, Vector3(0.0, 4.3, -front - 0.03), size.x - 2.0, 1.0, PI)
	for z: float in [-3.0, 1.0]:
		kit.tube(&"steel", 0.5, 0.8, Vector3(0.0, size.y + 1.8, z), Vector3.UP, 0.42, 14)
		kit.tube(&"dark", 0.6, 0.12, Vector3(0.0, size.y + 2.3, z), Vector3.UP, 0.3, 14)
	model.size = Vector2(11.4, 11.4)
	model.height = size.y + 2.0


## Backsteinhalle mit Sheddach, die Fenster zeigen nach Norden
static func _sawtooth(kit: MeshKit, model: Dictionary) -> void:
	var size := Vector3(11.2, 5.0, 11.2)
	kit.box(&"bricks", size, Vector3.UP * size.y / 2.0, Vector3.ZERO, 0.03)
	kit.box(&"concrete", Vector3(size.x + 0.12, 1.5, size.z + 0.12), Vector3.UP * -0.3, Vector3.ZERO, 0.03)
	const TEETH := 3
	var deep := size.x / TEETH
	for i in TEETH:
		var x := -size.x / 2.0 + i * deep
		kit.side_profile(&"roof", [Vector2(x, size.y - 0.05), Vector2(x + deep, size.y - 0.05), Vector2(x, size.y + 2.3)], size.z, 0.0, 0.03)
		kit.box(&"glass", Vector3(0.08, 1.6, size.z - 0.8), Vector3(x - 0.03, size.y + 1.1, 0.0), Vector3.ZERO, 0.01)
		for k in 7:
			kit.box(&"panel", Vector3(0.12, 1.7, 0.1), Vector3(x - 0.05, size.y + 1.1, (k - 3) * (size.z - 0.9) / 6.0), Vector3.ZERO, 0.01)
	var front := size.z / 2.0
	for side: float in [-1.0, 1.0]:
		for i in 4:
			if side > 0.0 and i == 1:
				continue
			var at := Vector3((i - 1.5) * 2.65, 2.7, side * (front + 0.03))
			kit.box(&"concrete", Vector3(1.9, 0.18, 0.2), at + Vector3.DOWN * 1.35, Vector3.ZERO, 0.02)
			LandmarkFactory._band(kit, at, 1.6, 2.4, 0.0 if side > 0.0 else PI)
	for z: float in [-3.6, 0.0, 3.6]:
		LandmarkFactory._band(kit, Vector3(size.x / 2.0 + 0.03, 2.7, z), 1.8, 2.4, PI / 2.0)
		LandmarkFactory._band(kit, Vector3(-size.x / 2.0 - 0.03, 2.7, z), 1.8, 2.4, -PI / 2.0)
	kit.box(&"shutter", Vector3(2.2, 3.4, 0.12), Vector3(-1.32, 1.7, front + 0.05), Vector3.ZERO, 0.02)
	Parts.chimney(kit, Vector3(3.9, size.y, -3.9), 7.0, 0.5, &"bricks")
	model.size = Vector2(11.5, 11.5)
	model.height = size.y + 2.4


## Verwaltung: drei Geschosse mit Fensterbändern
static func _office(kit: MeshKit, model: Dictionary) -> void:
	var size := Vector3(11.0, 9.9, 8.4)
	HouseFactory._walls(kit, size)
	for story in 3:
		var y := 1.9 + story * 3.2
		LandmarkFactory._band(kit, Vector3(0.0, y, size.z / 2.0 + 0.03), size.x - 1.6 if story else size.x - 5.0, 1.6)
		LandmarkFactory._band(kit, Vector3(0.0, y, -size.z / 2.0 - 0.03), size.x - 1.6, 1.6, PI)
		for side: float in [-1.0, 1.0]:
			LandmarkFactory._band(kit, Vector3(side * (size.x / 2.0 + 0.03), y, 0.0), size.z - 1.8, 1.6, side * PI / 2.0)
	Parts.flat_roof(kit, Vector3.UP * size.y, Vector2(size.x, size.z))
	Parts.air_unit(kit, Vector3(-2.6, size.y + 0.1, -1.0), Vector3(2.2, 1.3, 1.6))
	Parts.air_unit(kit, Vector3(2.4, size.y + 0.1, 0.6))
	kit.box(&"concrete", Vector3(3.6, 0.2, 2.0), Vector3(3.2, 3.0, size.z / 2.0 + 0.9), Vector3.ZERO, 0.03)
	kit.box(&"glass", Vector3(2.4, 2.6, 0.1), Vector3(3.6, 1.4, size.z / 2.0 + 0.04), Vector3.ZERO, 0.01)
	for x: float in [1.7, 4.7]:
		kit.tube(&"steel", 0.09, 2.9, Vector3(x, 1.45, size.z / 2.0 + 1.6), Vector3.UP, -1.0, 8)
	kit.box(&"shutter", Vector3(size.x + 0.08, 0.5, 0.1), Vector3(0.0, size.y - 0.2, size.z / 2.0 + 0.04), Vector3.ZERO, 0.02)
	model.size = Vector2(11.4, 9.6)
	model.height = size.y + 1.6


## Vier Silos mit Förderbrücke und Verladung
static func _silos(kit: MeshKit, model: Dictionary) -> void:
	const TALL := 11.0
	for x: float in [-2.6, 2.6]:
		for z: float in [-3.0, 1.8]:
			var foot := Vector3(x, 0.0, z)
			for i in 4:
				var turn := i * PI / 2.0 + PI / 4.0
				kit.box(&"metal", Vector3(0.3, 3.4, 0.3), foot + Vector3(cos(turn) * 1.9, 1.5, sin(turn) * 1.9), Vector3.ZERO, 0.02)
			kit.tube(&"steel", 0.4, 2.0, foot + Vector3.UP * 2.4, Vector3.UP, 2.2, 20)
			kit.tube(&"steel", 2.25, TALL - 3.4, foot + Vector3.UP * (TALL + 3.4) / 2.0, Vector3.UP, -1.0, 24)
			kit.tube(&"steel", 2.3, 0.9, foot + Vector3.UP * (TALL + 0.45), Vector3.UP, 0.7, 24)
			for y: float in [4.6, 6.6, 8.6, 10.6]:
				kit.tube(&"metal", 2.31, 0.12, foot + Vector3.UP * y, Vector3.UP, -1.0, 24)
	for z: float in [-3.0, 1.8]:
		kit.box(&"wall", Vector3(8.4, 1.1, 1.2), Vector3(0.4, TALL + 1.4, z), Vector3.ZERO, 0.03)
	# Becherwerk
	kit.box(&"metal", Vector3(1.3, TALL + 2.4, 1.6), Vector3(5.0, (TALL + 2.4) / 2.0, -0.6), Vector3.ZERO, 0.03)
	kit.box(&"wall", Vector3(1.8, 1.6, 6.4), Vector3(5.0, TALL + 1.7, -0.6), Vector3.ZERO, 0.03)
	kit.box(&"wall", Vector3(4.0, 3.0, 2.4), Vector3(-3.0, 1.5, 4.9), Vector3.ZERO, 0.03)
	Parts.flat_roof(kit, Vector3(-3.0, 3.0, 4.9), Vector2(4.0, 2.4))
	Parts.window_row(kit, Vector3(-4.4, 1.9, 6.13), Vector3(-1.8, 1.9, 6.13), 3)
	model.size = Vector2(11.4, 11.4)
	model.height = TALL + 2.6


## Alte Fabrik: vier Geschosse aus Backstein, Schornstein und Wassertank auf dem Dach
static func _factory(kit: MeshKit, model: Dictionary) -> void:
	var size := Vector3(11.4, 14.0, 11.2)
	kit.box(&"bricks", size, Vector3.UP * size.y / 2.0, Vector3.ZERO, 0.03)
	kit.box(&"concrete", Vector3(size.x + 0.14, 1.6, size.z + 0.14), Vector3.UP * -0.2, Vector3.ZERO, 0.03)
	for story in 4:
		var y := 2.1 + story * 3.4
		for side: float in [-1.0, 1.0]:
			for i in 3:
				if story or side < 0.0 or i != 1:
					LandmarkFactory._band(kit, Vector3((i - 1) * 3.6, y, side * (size.z / 2.0 + 0.03)), 2.7, 2.2, 0.0 if side > 0.0 else PI)
				LandmarkFactory._band(kit, Vector3(side * (size.x / 2.0 + 0.03), y, (i - 1) * 3.5), 2.6, 2.2, side * PI / 2.0)
		kit.box(&"concrete", Vector3(size.x + 0.16, 0.2, size.z + 0.16), Vector3.UP * (y + 1.6), Vector3.ZERO, 0.02)
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			kit.box(&"bricks", Vector3(0.7, size.y + 0.8, 0.7), Vector3(x * (size.x / 2.0 - 0.1), size.y / 2.0 + 0.4, z * (size.z / 2.0 - 0.1)), Vector3.ZERO, 0.03)
	Parts.flat_roof(kit, Vector3.UP * size.y, Vector2(size.x, size.z))
	kit.box(&"shutter", Vector3(2.6, 3.4, 0.14), Vector3(0.0, 1.7, size.z / 2.0 + 0.05), Vector3.ZERO, 0.02)
	Parts.chimney(kit, Vector3(-3.6, size.y, -3.4), 9.0, 0.75, &"bricks")
	# Wassertank auf Stelzen
	var tank := Vector3(2.8, size.y, 2.2)
	for i in 4:
		var turn := i * PI / 2.0 + PI / 4.0
		kit.pipe(&"metal", 0.09, [tank + Vector3(cos(turn) * 1.6, 0.1, sin(turn) * 1.6), tank + Vector3(cos(turn) * 1.2, 2.6, sin(turn) * 1.2)], 5)
	kit.tube(&"wood", 1.6, 2.4, tank + Vector3.UP * 3.7, Vector3.UP, -1.0, 18)
	kit.tube(&"metal", 1.75, 0.9, tank + Vector3.UP * 5.3, Vector3.UP, 0.1, 18)
	for y: float in [3.0, 4.2]:
		kit.tube(&"metal", 1.63, 0.08, tank + Vector3.UP * y, Vector3.UP, -1.0, 18)
	model.size = Vector2(11.6, 11.4)
	model.height = size.y + 1.4


# Vorstadt

static func _bungalow(kit: MeshKit, model: Dictionary) -> void:
	var size := Vector3(10.4, 3.0, 8.0)
	HouseFactory._walls(kit, size)
	Parts.hip_roof(kit, &"roof", Vector3.UP * size.y, Vector2(size.x + 1.0, size.z + 1.0), 2.0)
	HouseFactory._row(kit, size, 0.0, 4, 1.75, false, 2)
	for side: float in [-1.0, 1.0]:
		HouseFactory._row(kit, size, side * PI / 2.0, 2, 1.75, false)
	HouseFactory._door(kit, Vector3(size.x / 8.0, 0.0, size.z / 2.0), false)
	# Terrasse mit Glasfront und Sonnenschirm
	kit.box(&"glass", Vector3(5.4, 2.2, 0.08), Vector3(-0.8, 1.3, -size.z / 2.0 - 0.02), Vector3.ZERO, 0.01)
	for i in 4:
		kit.box(&"trim", Vector3(0.1, 2.3, 0.12), Vector3(-3.5 + i * 1.8, 1.3, -size.z / 2.0 - 0.03), Vector3.ZERO, 0.01)
	kit.box(&"concrete", Vector3(7.4, 0.24, 2.4), Vector3(-0.8, 0.06, -size.z / 2.0 - 1.2), Vector3.ZERO, 0.02)
	kit.tube(&"trim", 0.05, 2.5, Vector3(1.6, 1.3, -size.z / 2.0 - 1.4), Vector3.UP, -1.0, 6)
	kit.tube(&"red", 1.4, 0.5, Vector3(1.6, 2.5, -size.z / 2.0 - 1.4), Vector3.UP, 0.05, 10)
	HouseFactory._chimney(kit, Vector3(-1.9, size.y + 1.2, 0.4), 1.5)
	HouseFactory._dish(kit, Vector3(4.2, size.y + 0.5, -2.2))
	model.size = Vector2(11.2, 10.6)
	model.height = size.y + 2.2


## Zwei weiße Quader, der obere kragt über den Eingang aus
static func _modern(kit: MeshKit, model: Dictionary) -> void:
	var low := Vector3(10.4, 3.1, 7.4)
	var high := Vector3(7.6, 2.9, 7.6)
	var up := Vector3(-1.1, low.y, 1.0)
	HouseFactory._walls(kit, low, Vector3(0.0, 0.0, -0.6))
	Parts.flat_roof(kit, Vector3(0.0, low.y, -0.6), Vector2(low.x, low.z))
	kit.box(&"wall", high, up + Vector3.UP * high.y / 2.0, Vector3.ZERO, 0.03)
	Parts.flat_roof(kit, up + Vector3.UP * high.y, Vector2(high.x, high.z))
	kit.box(&"shutter", Vector3(2.4, high.y - 0.3, 0.1), up + Vector3(2.3, high.y / 2.0, high.z / 2.0 + 0.03), Vector3.ZERO, 0.01)
	LandmarkFactory._band(kit, up + Vector3(-1.5, 1.45, high.z / 2.0 + 0.03), 3.6, 1.9)
	LandmarkFactory._band(kit, up + Vector3(0.0, 1.5, -high.z / 2.0 - 0.03), 5.6, 1.6, PI)
	LandmarkFactory._band(kit, up + Vector3(-high.x / 2.0 - 0.03, 1.5, 0.0), 2.4, 1.6, -PI / 2.0)
	var front := low.z / 2.0 - 0.6
	LandmarkFactory._band(kit, Vector3(-3.0, 1.4, front + 0.03), 3.0, 2.1)
	kit.box(&"door", Vector3(1.2, 2.3, 0.1), Vector3(-0.4, 1.2, front + 0.04), Vector3.ZERO, 0.01)
	kit.box(&"shutter", Vector3(3.2, 2.4, 0.1), Vector3(3.2, 1.25, front + 0.04), Vector3.ZERO, 0.02)
	for i in 5:
		kit.box(&"metal", Vector3(3.1, 0.03, 0.03), Vector3(3.2, 0.5 + i * 0.4, front + 0.1), Vector3.ZERO, 0.005)
	LandmarkFactory._band(kit, Vector3(0.0, 1.4, -low.z / 2.0 - 0.63), 7.0, 2.2, PI)
	kit.box(&"concrete", Vector3(8.0, 0.2, 1.8), Vector3(0.0, 0.06, -low.z / 2.0 - 1.4), Vector3.ZERO, 0.02)
	# Dachterrasse mit Glasgeländer und Kollektoren
	kit.box(&"glass", Vector3(0.05, 0.9, 6.6), Vector3(5.0, low.y + 0.75, -0.6), Vector3.ZERO, 0.005)
	for i in 3:
		kit.box(&"solar", Vector3(1.6, 0.06, 2.6), up + Vector3(-2.4 + i * 2.2, high.y + 0.62, 0.3), Vector3(0.3, 0.0, 0.0), 0.01)
	model.size = Vector2(10.8, 10.0)
	model.height = low.y + high.y + 0.8


## Zwei Familien unter einem Dach, gespiegelt
static func _duplex(kit: MeshKit, model: Dictionary) -> void:
	var size := Vector3(10.8, 5.5, 8.4)
	HouseFactory._walls(kit, size)
	HouseFactory._roof(kit, Vector2(size.x, size.z), Vector3.UP * size.y, 3.6)
	kit.box(&"concrete", Vector3(0.16, size.y, size.z + 0.1), Vector3.UP * size.y / 2.0, Vector3.ZERO, 0.01)
	for side: float in [-1.0, 1.0]:
		for story in 2:
			var y := 1.75 + story * 2.7
			if story:
				HouseFactory._window(kit, Vector3(side * 1.3, y, size.z / 2.0 + 0.02), 0.0, Vector2(1.0, 1.3), false)
			HouseFactory._window(kit, Vector3(side * 3.8, y, size.z / 2.0 + 0.02), 0.0, Vector2(1.6, 1.4), false)
			HouseFactory._window(kit, Vector3(side * 1.6, y, -size.z / 2.0 - 0.02), PI, Vector2(1.4, 1.4), false)
			HouseFactory._window(kit, Vector3(side * 4.0, y, -size.z / 2.0 - 0.02), PI, Vector2(1.4, 1.4), false)
			HouseFactory._row(kit, size, side * PI / 2.0, 2, y, false)
		HouseFactory._door(kit, Vector3(side * 1.3, 0.0, size.z / 2.0))
		# Gaube
		kit.box(&"wall", Vector3(2.0, 1.4, 2.0), Vector3(side * 2.8, size.y + 1.3, 2.4), Vector3.ZERO, 0.02)
		kit.box(&"shutter", Vector3(2.3, 0.12, 2.4), Vector3(side * 2.8, size.y + 2.06, 2.5), Vector3(0.1, 0.0, 0.0), 0.02)
		HouseFactory._window(kit, Vector3(side * 2.8, size.y + 1.3, 3.42), 0.0, Vector2(1.3, 0.9), false)
	_collectors(kit, Vector2(size.x, size.z), Vector3(-2.6, size.y, 0.0), 3.6, -1.0, 4)
	HouseFactory._chimney(kit, Vector3(0.0, size.y + 2.7, -0.7), 1.8)
	kit.box(&"wood", Vector3(0.1, 1.7, 2.4), Vector3(0.0, 0.85, -size.z / 2.0 - 1.2), Vector3.ZERO, 0.02)
	model.size = Vector2(11.2, 9.6)
	model.height = size.y + 3.8


## Wohnanlage mit Balkonen und zurückgesetztem Dachgeschoss
static func _apartments(kit: MeshKit, model: Dictionary) -> void:
	var size := Vector3(11.0, 11.2, 9.0)
	HouseFactory._walls(kit, size)
	for story in 4:
		var y := 1.7 + story * 2.8
		for side: float in [-1.0, 1.0]:
			LandmarkFactory._band(kit, Vector3(side * 3.5, y, size.z / 2.0 + 0.03), 2.4, 1.8)
			LandmarkFactory._band(kit, Vector3(side * 3.0, y, -size.z / 2.0 - 0.03), 3.0, 1.5, PI)
			HouseFactory._row(kit, size, side * PI / 2.0, 2, y, false)
			if story:
				var deck := Vector3(side * 3.5, y - 1.15, size.z / 2.0 + 0.7)
				kit.box(&"concrete", Vector3(3.0, 0.18, 1.4), deck, Vector3.ZERO, 0.02)
				kit.box(&"glass", Vector3(3.0, 0.85, 0.05), deck + Vector3(0.0, 0.55, 0.66), Vector3.ZERO, 0.005)
				kit.box(&"trim", Vector3(3.06, 0.06, 0.08), deck + Vector3(0.0, 1.0, 0.66), Vector3.ZERO, 0.01)
				kit.box(&"shutter", Vector3(0.08, 2.4, 1.3), deck + Vector3(-side * 1.5, 1.2, 0.0), Vector3.ZERO, 0.01)
	kit.box(&"glass", Vector3(1.5, 9.4, 0.08), Vector3(0.0, 6.4, size.z / 2.0 + 0.02), Vector3.ZERO, 0.01)
	HouseFactory._door(kit, Vector3(0.0, 0.0, size.z / 2.0), false)
	kit.box(&"concrete", Vector3(2.6, 0.16, 1.5), Vector3(0.0, 2.75, size.z / 2.0 + 0.7), Vector3.ZERO, 0.02)
	Parts.flat_roof(kit, Vector3.UP * size.y, Vector2(size.x, size.z))
	var pent := Vector3(8.2, 2.7, 6.0)
	kit.box(&"panel", pent, Vector3(0.0, size.y + pent.y / 2.0, -0.8), Vector3.ZERO, 0.03)
	LandmarkFactory._band(kit, Vector3(0.0, size.y + 1.4, pent.z / 2.0 - 0.77), 6.8, 1.9)
	Parts.flat_roof(kit, Vector3(0.0, size.y + pent.y, -0.8), Vector2(pent.x, pent.z))
	Parts.air_unit(kit, Vector3(2.4, size.y + pent.y + 0.1, -1.4))
	model.size = Vector2(11.4, 10.4)
	model.height = size.y + pent.y + 0.6
