# SPDX-License-Identifier: GPL-3.0-or-later
class_name RussianBuildings
extends RefCounted
## Gebäude Russlands: schwerer Sichtbeton, rote Ziegel und grün gestrichene Blechdächer, umgeben von
## Betonzäunen. Jede Funktion heißt wie das Gebäude in den Spieldaten.

const Parts := preload("res://scripts/building_parts.gd")


## Betonklotz mit senkrechten Rippen, auf dem Dach Richtfunkspiegel und das Rundsuchradar.
static func headquarters(site: BuildingSite) -> void:
	var kit := site.kit
	var hall := Vector3(17.0, 5.6, 13.2)
	var at := Vector3(0.0, 0.0, 0.2)
	var front := at.z + hall.z / 2.0
	Parts.hall(kit, at, hall)
	Parts.flat_roof(kit, Vector3(0.0, hall.y, at.z), Vector2(hall.x, hall.z))
	kit.box(&"concrete", Vector3(hall.x + 0.8, 0.9, hall.z + 0.8), Vector3(0.0, hall.y - 0.3, at.z), Vector3.ZERO, 0.08)
	for side: float in [-1.0, 1.0]:
		for i in 5:
			var x := side * (3.7 + i * 1.12)
			kit.box(&"concrete", Vector3(0.36, hall.y - 0.6, 0.7), Vector3(x, (hall.y - 0.6) / 2.0, front + 0.3), Vector3.ZERO, 0.05)
			if i < 4:
				kit.box(&"glass", Vector3(0.62, 2.9, 0.05), Vector3(x + side * 0.56, 2.9, front + 0.04), Vector3.ZERO, 0.01)
				kit.box(&"metal", Vector3(0.66, 0.1, 0.08), Vector3(x + side * 0.56, 2.9, front + 0.05), Vector3.ZERO, 0.01)
		for i in 9:
			kit.box(&"concrete", Vector3(0.6, hall.y - 0.6, 0.36), Vector3(side * (hall.x / 2.0 + 0.2), (hall.y - 0.6) / 2.0, at.z - 6.0 + i * 1.5), Vector3.ZERO, 0.05)
		Parts.panel_fence(kit, Vector3(side * 9.7, 0.0, -9.7), Vector3(side * 9.7, 0.0, 9.4))
		Parts.panel_fence(kit, Vector3(side * 9.7, 0.0, 9.5), Vector3(side * 5.4, 0.0, 9.5))
	Parts.panel_fence(kit, Vector3(-9.7, 0.0, -9.7), Vector3(9.7, 0.0, -9.7))
	# Aufbau, der nach oben breiter wird
	var block := Vector3(-1.6, hall.y + 0.1, 0.4)
	kit.box(&"wall", Vector3(9.6, 1.5, 6.0), block + Vector3.UP * 0.75, Vector3.ZERO, 0.05)
	kit.box(&"concrete", Vector3(11.4, 2.3, 7.4), block + Vector3.UP * 2.6, Vector3.ZERO, 0.09)
	for i in 9:
		kit.box(&"glass", Vector3(0.84, 1.0, 0.05), block + Vector3((i - 4) * 1.2, 2.6, 3.72), Vector3.ZERO, 0.01)
		kit.box(&"concrete", Vector3(0.2, 1.5, 0.3), block + Vector3((i - 4.5) * 1.2, 2.6, 3.75), Vector3.ZERO, 0.03)
	kit.box(&"team", Vector3(11.2, 0.36, 0.06), block + Vector3(0.0, 3.5, 3.73), Vector3.ZERO, 0.01)
	Parts.flat_roof(kit, block + Vector3.UP * 3.8, Vector2(11.4, 7.4))
	# Zwei große Spiegel für Richtfunk über den Horizont
	for i in 2:
		_billboard(kit, Vector3(-4.6 + i * 4.4, hall.y + 3.9, -1.0))
	kit.tube(&"metal", 0.3, 0.9, Vector3(2.2, hall.y + 4.3, 2.2), Vector3.UP, 0.24, 12)
	site.spin(Parts.radar_rods(5.0), Vector3(2.2, hall.y + 4.7, 2.2), 8.0)
	Parts.lattice_mast(kit, Vector3(6.6, hall.y, -3.6), 9.0, &"red")
	Parts.air_unit(kit, Vector3(6.2, hall.y + 0.1, 4.0))
	Parts.air_unit(kit, Vector3(-7.2, hall.y + 0.1, -4.6))
	Parts.barrels(kit, Vector3(6.4, 0.0, -8.9))
	site.flag(Vector3(-7.4, 0.0, 8.2), 9.2, Vector2(2.8, 1.85))


## Gewölbte Antennenwand auf einem Gerüst.
static func _billboard(kit: MeshKit, at: Vector3) -> void:
	const WIDE := 3.8
	const TALL := 3.6
	var rows: Array[PackedVector3Array] = []
	for r in 7:
		var row := PackedVector3Array()
		for c in 7:
			var share := Vector2(c, r) / 6.0 * 2.0 - Vector2.ONE
			row.append(at + Vector3(share.x * WIDE / 2.0, 0.2 + (share.y + 1.0) * TALL / 2.0, share.length_squared() * 0.42 - share.y * 0.35))
		rows.append(row)
	kit.sheet(&"white", rows)
	for c: int in [0, 2, 4, 6]:
		var rib := PackedVector3Array()
		for row in rows:
			rib.append(row[c] + Vector3(0.0, 0.0, -0.08))
		kit.pipe(&"metal", 0.05, rib, 5)
	for row: PackedVector3Array in [rows[0], rows[3], rows[6]]:
		kit.pipe(&"metal", 0.05, row, 5)
	for x: float in [-1.2, 1.2]:
		kit.pipe(&"metal", 0.07, [at + Vector3(x, 0.0, -1.7), at + Vector3(x, TALL * 0.75, -0.2)], 6)
	kit.pipe(&"metal", 0.06, [at + Vector3(0.0, 0.1, 0.4), at + Vector3(0.0, 1.5, 2.1)], 6)
	kit.box(&"red", Vector3(0.36, 0.36, 0.3), at + Vector3(0.0, 1.6, 2.1), Vector3(-0.2, 0.0, 0.0), 0.04)


## Zwei Ziegelbauten mit Blechdach und rauchenden Schornsteinen, vorne ein Wachturm.
static func barracks(site: BuildingSite) -> void:
	var kit := site.kit
	var size := site.size
	const WALL := 5.2
	Parts.barracks_yard(site, &"plaster")
	for side: float in [-1.0, 1.0]:
		var x := side * 6.3
		var middle := -1.4
		var deep := 15.6
		var front := middle + deep / 2.0
		kit.box(&"brick", Vector3(6.4, WALL, deep), Vector3(x, WALL / 2.0, middle), Vector3.ZERO, 0.05)
		kit.box(&"concrete", Vector3(6.6, 0.8, deep + 0.2), Vector3(x, 0.45, middle), Vector3.ZERO, 0.04)
		kit.box(&"plaster", Vector3(6.56, 0.24, deep + 0.16), Vector3(x, 2.75, middle), Vector3.ZERO, 0.03)
		for z: float in [-0.5, 0.5]:
			for y in 7:
				# Helle Eckquader
				var wide := 0.5 if y % 2 == 0 else 0.85
				for flank: float in [-0.5, 0.5]:
					kit.box(&"plaster", Vector3(wide, 0.36, 1.3 - wide), Vector3(x + flank * (6.52 - wide), 1.1 + y * 0.62, middle + z * (deep + 0.12 - 1.3 + wide)), Vector3.ZERO, 0.02)
		Parts.gable(kit, Vector3(x, WALL, middle), Vector2(6.4, deep), 2.1, &"roof", &"brick")
		for i in 2:
			var stack := Vector3(x + side * 1.3, WALL + 0.9, middle - 3.6 + i * 6.4)
			kit.box(&"brick", Vector3(0.8, 2.6, 0.8), stack + Vector3.UP * 0.5, Vector3.ZERO, 0.04)
			kit.box(&"concrete", Vector3(1.0, 0.2, 1.0), stack + Vector3.UP * 1.85, Vector3.ZERO, 0.04)
			if i == 0:
				site.smoke.append(stack + Vector3.UP * 2.1)
		# Gauben mit halbrundem Fenster
		var pitch := x - side * 1.7
		kit.box(&"roof", Vector3(1.4, 1.0, 1.6), Vector3(pitch, WALL + 1.0, middle + 3.4), Vector3.ZERO, 0.04)
		kit.box(&"glass", Vector3(0.05, 0.6, 1.0), Vector3(pitch - side * 0.71, WALL + 1.05, middle + 3.4), Vector3.ZERO, 0.01)
		var turn := -side * PI / 2.0
		for y: float in [1.75, 4.0]:
			Parts.window_row(kit, Vector3(x - 1.9, y, front + 0.03), Vector3(x + 1.9, y, front + 0.03), 3, 0.0, Vector2(0.86, 1.1), &"mark")
			Parts.window_row(kit, Vector3(x - side * 3.23, y, middle - 0.8), Vector3(x - side * 3.23, y, middle + 6.4), 5, turn, Vector2(0.86, 1.1), &"mark")
			Parts.window_row(kit, Vector3(x + side * 3.23, y, middle - 6.4), Vector3(x + side * 3.23, y, middle + 6.4), 7, -turn, Vector2(0.86, 1.1), &"mark")
		kit.box(&"team", Vector3(6.1, 0.3, 0.06), Vector3(x, WALL - 0.12, front + 0.05), Vector3.ZERO, 0.01)
		Parts.panel_fence(kit, Vector3(side * 2.9, 0.0, 9.5), Vector3(side * 9.7, 0.0, 9.5), 1.9)
	# Weiß gekalkte Bordsteine am Platz
	for i in 10:
		for side: float in [-1.0, 1.0]:
			kit.box(&"mark", Vector3(0.22, 0.24, 0.7), Vector3(side * 2.95, 0.22, -3.2 + i * 1.2), Vector3.ZERO, 0.03)
	# Wachturm mit Holzkanzel
	var tower := Vector3(8.0, 0.0, 7.9)
	const DECK := 4.8
	for x: float in [-0.9, 0.9]:
		for z: float in [-0.7, 0.7]:
			kit.pipe(&"wood", 0.12, [tower + Vector3(x * 1.2, 0.1, z * 1.2), tower + Vector3(x, DECK, z)], 7)
	for i in 2:
		for side: float in [-1.0, 1.0]:
			kit.pipe(&"wood", 0.07, [tower + Vector3(-1.05, 0.4 + i * 2.1, side * 0.82), tower + Vector3(1.05, 2.4 + i * 2.1, side * 0.8)], 5)
	kit.box(&"wood", Vector3(2.5, 0.16, 2.1), tower + Vector3.UP * DECK, Vector3.ZERO, 0.03)
	kit.box(&"timber", Vector3(2.2, 1.0, 1.8), tower + Vector3.UP * (DECK + 0.55), Vector3.ZERO, 0.03)
	for x: float in [-1.0, 1.0]:
		for z: float in [-0.8, 0.8]:
			kit.box(&"wood", Vector3(0.14, 2.0, 0.14), tower + Vector3(x, DECK + 1.1, z), Vector3.ZERO, 0.02)
	Parts.hip_roof(kit, &"roof", tower + Vector3.UP * (DECK + 2.05), Vector2(2.9, 2.6), 0.9)
	var lamp := BuildingSite.part()
	lamp.tube(&"metal", 0.05, 0.4, Vector3.UP * 0.2, Vector3.UP, -1.0, 6)
	lamp.tube(&"metal", 0.2, 0.4, Vector3(0.0, 0.5, 0.1), Vector3(0.0, -0.35, 1.0), 0.26, 12)
	lamp.tube(&"lamp", 0.24, 0.03, Vector3(0.0, 0.42, 0.32), Vector3(0.0, -0.35, 1.0), -1.0, 12)
	site.sway(lamp, tower + Vector3(0.0, DECK + 1.05, 0.95), 1.1, 13.0)
	kit.box(&"stripe", Vector3(0.25, 1.1, 0.25), Vector3(-2.5, 0.65, size.y * 0.46))
	kit.box(&"stripe", Vector3(0.25, 1.1, 0.25), Vector3(2.5, 0.65, size.y * 0.46))


## Ziegelhalle mit Sheddach und zwei hohen Schornsteinen.
static func vehicle_factory(site: BuildingSite) -> void:
	var kit := site.kit
	var size := site.size
	var hall := Vector3(24.6, 6.2, 14.6)
	var at := Vector3(0.0, 0.0, 0.4)
	var front := at.z + hall.z / 2.0
	Parts.hall(kit, at, hall, &"brick")
	shed_roof(kit, Vector3(0.0, hall.y, at.z), Vector2(hall.x, hall.z), 5)
	# Pfeiler und hohe Fenster mit Betonstürzen
	for side: float in [-1.0, 1.0]:
		for i in 4:
			var x := side * (3.7 + i * 2.75)
			kit.box(&"brick", Vector3(0.6, hall.y, 0.4), Vector3(x, hall.y / 2.0, front + 0.14), Vector3.ZERO, 0.03)
			kit.box(&"concrete", Vector3(0.8, 0.3, 0.55), Vector3(x, hall.y - 0.05, front + 0.16), Vector3.ZERO, 0.03)
			if i < 3:
				var middle := x + side * 1.375
				Parts.window_row(kit, Vector3(middle, 2.9, front + 0.03), Vector3(middle, 2.9, front + 0.03), 1, 0.0, Vector2(1.5, 2.5))
				for y: float in [-0.6, 0.2]:
					kit.box(&"metal", Vector3(1.5, 0.05, 0.06), Vector3(middle, 2.9 + y, front + 0.06), Vector3.ZERO, 0.005)
				kit.box(&"concrete", Vector3(1.9, 0.34, 0.24), Vector3(middle, 4.45, front + 0.08), Vector3.ZERO, 0.03)
	for i in 2:
		var foot := Vector3(-9.4 + i * 2.6, 0.0, at.z - hall.z / 2.0 - 1.0)
		kit.box(&"brick", Vector3(2.0, 2.2, 2.0), foot + Vector3.UP * 1.1, Vector3.ZERO, 0.05)
		site.smoke.append(Parts.chimney(kit, foot, 13.4, 0.85, &"brick"))
	# Tank mit Leitungen, Stahlträger, Fässer
	var tank := Vector3(7.0, 1.6, at.z - hall.z / 2.0 - 1.2)
	kit.tube(&"steel", 1.1, 5.0, tank, Vector3.RIGHT, -1.0, 22)
	for x: float in [-1.6, 1.6]:
		kit.box(&"concrete", Vector3(0.5, 0.9, 1.8), tank + Vector3(x, -1.1, 0.0))
	kit.pipe(&"metal", 0.1, [tank + Vector3(0.0, 1.0, 0.0), tank + Vector3(0.0, 1.7, 0.0), tank + Vector3(0.0, 1.7, 1.5)], 8)
	for i in 6:
		kit.box(&"metal", Vector3(0.22, 0.2, 3.4), Vector3(hall.x * 0.5 + 0.55 + (i % 3) * 0.28, 0.27 + floorf(i / 3.0) * 0.22, 3.6), Vector3(0.0, (i - 3) * 0.02, 0.0), 0.01)
	Parts.barrels(kit, Vector3(-size.x * 0.48, 0.0, size.y * 0.42))
	Parts.panel_fence(kit, Vector3(-3.6, 0.0, -9.6), Vector3(3.6, 0.0, -9.6))
	# Turmdrehkran, er schwenkt nur während der Fertigung.
	var post := Vector3(11.6, 0.0, 8.9)
	Parts.lattice_mast(kit, post, 7.4, &"stripe")
	kit.box(&"concrete", Vector3(1.4, 0.5, 1.4), post + Vector3.UP * 0.3)
	var boom := BuildingSite.part()
	boom.box(&"stripe", Vector3(0.7, 0.8, 0.8), Vector3(0.0, 0.4, 0.0), Vector3.ZERO, 0.05)
	for z: float in [-0.25, 0.25]:
		boom.pipe(&"stripe", 0.05, [Vector3(1.8, 0.7, z), Vector3(-5.6, 0.7, z)], 5)
	boom.pipe(&"stripe", 0.05, [Vector3(1.4, 1.3, 0.0), Vector3(-5.6, 1.1, 0.0)], 5)
	for i in 9:
		boom.pipe(&"stripe", 0.025, [Vector3(1.4 - i * 0.8, 0.7, -0.25), Vector3(1.0 - i * 0.8, 1.27, 0.0), Vector3(0.6 - i * 0.8, 0.7, 0.25)], 4)
	boom.box(&"concrete", Vector3(0.8, 0.8, 0.8), Vector3(1.7, 0.4, 0.0), Vector3.ZERO, 0.04)
	boom.pipe(&"metal", 0.025, [Vector3(-4.6, 0.6, 0.0), Vector3(-4.6, -3.6, 0.0)], 5)
	boom.box(&"metal", Vector3(1.8, 0.2, 1.0), Vector3(-4.6, -3.8, 0.0), Vector3(0.0, 0.2, 0.0), 0.02)
	site.sway(boom, post + Vector3.UP * 7.5, 0.4, 16.0, Vector3.UP, &"busy")
	site.sparks.append_array([Vector3(-1.7, 1.2, front - 1.0), Vector3(1.6, 1.0, front - 1.3), Vector3(7.4, 0.9, 9.0)])
	kit.box(&"metal", Vector3(2.8, 0.5, 1.2), Vector3(7.2, 0.45, 8.9), Vector3(0.0, 0.05, 0.0), 0.08)


## Sheddach: Sägezähne mit Oberlichtern nach links. `at` ist die Mitte der Traufe.
static func shed_roof(kit: MeshKit, at: Vector3, size: Vector2, bays: int) -> void:
	var width := size.x / bays
	for i in bays:
		var left := at.x - size.x / 2.0 + i * width
		kit.side_profile(&"roof", [
			Vector2(left, at.y), Vector2(left + width, at.y), Vector2(left + width, at.y + 0.5),
			Vector2(left + 0.3, at.y + 2.2), Vector2(left, at.y + 2.2),
		], size.y, at.z, 0.04)
		kit.box(&"glass", Vector3(0.05, 1.2, size.y * 0.92), Vector3(left - 0.02, at.y + 1.35, at.z), Vector3.ZERO, 0.005)
		for j in 9:
			kit.box(&"metal", Vector3(0.09, 1.3, 0.08), Vector3(left - 0.03, at.y + 1.35, at.z + size.y * 0.92 * (j / 8.0 - 0.5)), Vector3.ZERO, 0.01)
		kit.tube(&"steel", 0.3, 0.6, Vector3(left + width * 0.6, at.y + 1.5, at.z - size.y * 0.25), Vector3.UP, 0.34, 14)


## Schutzbau unter Erde für die Maschinen, ein gedrungener Turm und ein Radarhaus im Schachbrett.
static func airfield(site: BuildingSite) -> void:
	var kit := site.kit
	var size := site.size
	Parts.apron(site, &"slab")
	const WIDE := 13.4
	const RISE := 5.6
	var x := -5.6
	var back := -size.y / 2.0 + 0.6
	var front := back + 8.6
	# Betonschale, darüber Erde
	var rows: Array[PackedVector3Array] = []
	for i in 9:
		var share := i / 8.0
		var grow := 1.0 - pow(1.0 - minf(share * 2.4, 1.0), 2.0) * 0.55
		var row := PackedVector3Array()
		for point in Parts.arc(Vector2.ZERO, WIDE / 2.0 * (0.8 + 0.2 * grow) + 0.4, (RISE + 0.4) * grow, 14):
			row.append(Vector3(x + point.x, point.y + sin(point.x * 1.7 + share * 9.0) * 0.12, lerpf(back - 0.2, front - 0.7, share)))
		rows.append(row)
	kit.sheet(&"earth", rows)
	for i in 14:
		# Grasbüschel auf der Erde
		var turn := lerpf(0.5, PI - 0.5, fmod(i * 0.37, 1.0))
		kit.ball(&"turf", Vector3(0.9, 0.35, 0.7), Vector3(x + cos(turn) * (WIDE / 2.0 + 0.2), sin(turn) * (RISE + 0.25), lerpf(back + 2.6, front - 1.6, fmod(i * 0.61, 1.0))), 8)
	kit.side_profile(&"concrete", Parts.vault(Vector2(x, 0.0), WIDE / 2.0 + 0.5, RISE + 0.5, 1.2), 1.3, front - 0.1, 0.05)
	kit.side_profile(&"team", Parts.vault(Vector2(x, 0.0), WIDE / 2.0 + 0.3, RISE + 0.3, 0.35), 0.08, front + 0.57, 0.01)
	kit.side_profile(&"dark", Parts.arc(Vector2(x, 0.0), WIDE / 2.0 - 0.6, RISE - 0.6, 16), 0.1, back + 2.0, 0.01)
	# Stahltore, zur Seite gefahren
	for side: float in [-1.0, 1.0]:
		var gate := Vector3(x + side * 6.1, 0.0, front + 1.1)
		kit.box(&"roof", Vector3(3.0, 3.9, 0.4), gate + Vector3.UP * 2.1, Vector3.ZERO, 0.04)
		for i in 3:
			kit.box(&"metal", Vector3(2.9, 0.16, 0.12), gate + Vector3(0.0, 0.9 + i * 1.2, 0.24), Vector3.ZERO, 0.02)
	kit.box(&"steel", Vector3(15.0, 0.1, 0.2), Vector3(x, 0.24, front + 1.1))
	for i in 3:
		kit.box(&"lamp", Vector3(1.8, 0.08, 0.2), Vector3(x + (i - 1) * 2.8, RISE - 1.6, front - 1.2), Vector3.ZERO, 0.01)
	# Turm
	var tower := Vector3(9.4, 0.0, -7.2)
	kit.box(&"brick", Vector3(5.2, 3.4, 5.2), tower + Vector3.UP * 1.75, Vector3.ZERO, 0.05)
	Parts.flat_roof(kit, tower + Vector3.UP * 3.5, Vector2(5.2, 5.2))
	Parts.window_row(kit, tower + Vector3(-1.5, 1.9, 2.63), tower + Vector3(1.5, 1.9, 2.63), 3, 0.0, Vector2(0.86, 1.1), &"mark")
	kit.firm = true
	kit.box(&"wall", Vector3(3.0, 4.4, 3.0), tower + Vector3.UP * 5.6, Vector3.ZERO, 0.06)
	for side: float in [-1.0, 1.0]:
		kit.box(&"concrete", Vector3(0.4, 4.4, 3.3), tower + Vector3(side * 1.4, 5.6, 0.0), Vector3.ZERO, 0.05)
	kit.box(&"concrete", Vector3(4.6, 0.4, 4.6), tower + Vector3.UP * 7.9, Vector3.ZERO, 0.07)
	kit.firm = false
	kit.tube(&"glass", 1.95, 1.5, tower + Vector3.UP * 8.8, Vector3.UP, 2.05, 8)
	for i in 8:
		var out := Vector3(cos(i * TAU / 8.0), 0.0, sin(i * TAU / 8.0))
		kit.pipe(&"concrete", 0.11, [tower + out * 1.98 + Vector3.UP * 8.0, tower + out * 2.08 + Vector3.UP * 9.6], 6)
	kit.box(&"concrete", Vector3(4.8, 0.4, 4.8), tower + Vector3.UP * 9.75, Vector3.ZERO, 0.07)
	for i in 3:
		kit.tube(&"metal", 0.04, 2.6 - i * 0.5, tower + Vector3(-1.4 + i * 1.4, 11.2 - i * 0.25, -1.0), Vector3.UP, 0.02, 6)
	kit.ball(&"beacon", Vector3.ONE * 0.13, tower + Vector3(-1.4, 12.5, -1.0), 8)
	# Radarhaus in Rot und Weiß
	var hut := Vector3(4.7, 0.0, -10.0)
	for column in 3:
		for row in 3:
			kit.box(&"red" if (column + row) % 2 == 0 else &"white", Vector3(0.84, 0.9, 2.4), hut + Vector3((column - 1) * 0.84, 0.6 + row * 0.9, 0.0), Vector3.ZERO, 0.02)
	kit.tube(&"metal", 0.36, 0.7, hut + Vector3.UP * 3.2, Vector3.UP, 0.28, 14)
	var antenna := Parts.radar_scoop(Vector2(4.2, 1.3), &"red")
	antenna.place(Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 1.3, -0.3)))
	antenna.box(&"red", Vector3(3.6, 0.12, 0.12), Vector3(0.0, 0.7, 0.5), Vector3.ZERO, 0.02)
	antenna.place()
	site.spin(antenna, hut + Vector3.UP * 3.6, 6.5)


## Fliegerhorst aus Betonplatten: Ziegelturm mit Betonkanzel, daneben ein Radar im Schachbrett.
static func airbase(site: BuildingSite) -> void:
	var kit := site.kit
	Parts.flight_line(site, &"slab")
	var tower := Parts.TOWER
	kit.firm = true
	kit.box(&"concrete", Vector3(2.2, 0.6, 2.2), tower + Vector3.UP * 0.4, Vector3.ZERO, 0.05)
	kit.box(&"brick", Vector3(1.8, 5.4, 1.8), tower + Vector3.UP * 3.3, Vector3.ZERO, 0.04)
	for x: float in [-0.86, 0.86]:
		for z: float in [-0.86, 0.86]:
			kit.box(&"concrete", Vector3(0.32, 5.4, 0.32), tower + Vector3(x, 3.3, z), Vector3.ZERO, 0.03)
	kit.box(&"concrete", Vector3(3.9, 0.4, 3.9), tower + Vector3.UP * 6.2, Vector3.ZERO, 0.07)
	kit.firm = false
	for y: float in [2.4, 4.2]:
		kit.box(&"glass", Vector3(0.7, 0.9, 0.05), tower + Vector3(0.0, y, 0.92), Vector3.ZERO, 0.01)
	kit.tube(&"glass", 1.7, 1.4, tower + Vector3.UP * 7.1, Vector3.UP, 1.8, 8)
	for i in 8:
		var out := Vector3(cos(i * TAU / 8.0), 0.0, sin(i * TAU / 8.0))
		kit.pipe(&"concrete", 0.1, [tower + out * 1.73 + Vector3.UP * 6.4, tower + out * 1.83 + Vector3.UP * 7.8], 6)
	kit.box(&"concrete", Vector3(4.1, 0.4, 4.1), tower + Vector3.UP * 7.95, Vector3.ZERO, 0.07)
	kit.box(&"team", Vector3(3.92, 0.24, 0.05), tower + Vector3(0.0, 6.2, 1.97), Vector3.ZERO, 0.01)
	for i in 3:
		kit.tube(&"metal", 0.04, 2.2 - i * 0.4, tower + Vector3(-1.2 + i * 1.2, 9.2 - i * 0.2, -1.0), Vector3.UP, 0.02, 6)
	kit.ball(&"beacon", Vector3.ONE * 0.13, tower + Vector3(-1.2, 10.3, -1.0), 8)
	for side: float in [-1.0, 1.0]:
		for i in 8:
			kit.box(&"red" if i % 2 == 0 else &"white", Vector3(0.4, 0.44, 1.4), Vector3(side * 13.6, 0.4, -10.4 + i * 3.0), Vector3.ZERO, 0.04)
	site.spin(Parts.radar_panel(Vector2(2.4, 1.3), &"steel"), tower + Vector3(1.0, 8.3, 0.4), 6.0)


## Heizkraftwerk mit Kühlturm, Maschinenhaus aus Ziegeln und silbernen Fernwärmerohren.
static func power_plant(site: BuildingSite) -> void:
	var kit := site.kit
	site.smoke.append(Parts.cooling_tower(kit, Vector3(-5.0, 0.0, -4.8), 4.5, 11.6))
	site.smoke.append(site.smoke[0] + Vector3(1.2, 0.0, 0.8))
	var house := Vector3(5.0, 0.0, -3.6)
	var size := Vector3(8.4, 6.0, 9.0)
	var front := house.z + size.z / 2.0
	kit.box(&"brick", size, house + Vector3.UP * size.y / 2.0, Vector3.ZERO, 0.05)
	kit.box(&"concrete", Vector3(size.x + 0.2, 0.9, size.z + 0.2), house + Vector3.UP * 0.5, Vector3.ZERO, 0.04)
	Parts.gable(kit, house + Vector3.UP * size.y, Vector2(size.x, size.z), 1.7, &"roof", &"brick")
	for i in 4:
		var x := house.x + (i - 1.5) * 1.95
		Parts.window_row(kit, Vector3(x, 3.1, front + 0.03), Vector3(x, 3.1, front + 0.03), 1, 0.0, Vector2(1.2, 3.0), &"mark")
		kit.box(&"concrete", Vector3(1.6, 0.3, 0.2), Vector3(x, 4.9, front + 0.06), Vector3.ZERO, 0.03)
	for i in 3:
		Parts.window_row(kit, Vector3(house.x + size.x / 2.0 + 0.03, 3.1, house.z + (i - 1) * 2.7), Vector3(house.x + size.x / 2.0 + 0.03, 3.1, house.z + (i - 1) * 2.7), 1, PI / 2.0, Vector2(1.2, 3.0), &"mark")
	kit.box(&"team", Vector3(size.x * 0.97, 0.34, 0.06), Vector3(house.x, size.y - 0.3, front + 0.05), Vector3.ZERO, 0.01)
	kit.box(&"roof", Vector3(1.4, 0.8, 6.4), house + Vector3(0.0, size.y + 1.9, 0.0), Vector3.ZERO, 0.05)
	Parts.roof_fan(site, house + Vector3(0.0, size.y + 2.3, -1.8), 0.6)
	Parts.roof_fan(site, house + Vector3(0.0, size.y + 2.3, 1.8), 0.6)
	site.smoke.append(Parts.chimney(kit, Vector3(1.4, 0.0, -8.6), 14.6, 0.95, &"concrete", true))
	kit.pipe(&"steel", 0.5, [Vector3(1.4, 3.4, -8.0), Vector3(1.4, 3.4, -6.6), house + Vector3(-3.6, 3.4, -3.0)], 14)
	# Fernwärme: zwei Rohre auf Stützen mit einem Bogen
	for i in 2:
		var y := 2.0 + i * 0.75
		kit.pipe(&"steel", 0.28, [Vector3(1.2, y, 0.4), Vector3(-1.6, y, 1.6), Vector3(-1.6, y + 1.9, 1.6), Vector3(-3.8, y + 1.9, 1.6), Vector3(-3.8, y, 1.6), Vector3(-9.8, y, 1.6)], 12)
	for x: float in [-1.6, -3.8, -6.6, -9.2]:
		kit.box(&"concrete", Vector3(0.3, 2.0, 0.9), Vector3(x, 1.0, 1.6), Vector3.ZERO, 0.03)
	Parts.substation(kit)
	Parts.panel_fence(kit, Vector3(-9.7, 0.0, 9.6), Vector3(-2.6, 0.0, 9.6), 1.8)
	Parts.panel_fence(kit, Vector3(2.6, 0.0, 9.6), Vector3(9.7, 0.0, 9.6), 1.8)
