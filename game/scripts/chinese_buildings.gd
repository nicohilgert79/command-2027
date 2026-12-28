# SPDX-License-Identifier: GPL-3.0-or-later
class_name ChineseBuildings
extends RefCounted
## Gebäude Chinas: symmetrische Bauten mit weißem Putz und rotem Schmuck, geschwungene Ziegeldächer
## auf den Amtsbauten und blaues Trapezblech auf allem anderen. Jede Funktion heißt wie das Gebäude
## in den Spieldaten.

const Parts := preload("res://scripts/building_parts.gd")


## Amtsbau mit Säulen, darüber zwei Geschosse unter geschwungenen Dächern.
static func headquarters(site: BuildingSite) -> void:
	var kit := site.kit
	var hall := Vector3(17.4, 5.0, 13.0)
	var at := Vector3(0.0, 0.0, -0.4)
	var front := at.z + hall.z / 2.0
	Parts.hall(kit, at, hall, &"wall", &"stone")
	kit.box(&"stone", Vector3(hall.x + 0.9, 0.4, hall.z + 0.9), Vector3(0.0, hall.y + 0.1, at.z), Vector3.ZERO, 0.08)
	kit.box(&"tar", Vector3(hall.x - 0.4, 0.1, hall.z - 0.4), Vector3(0.0, hall.y + 0.32, at.z))
	# Säulenreihe mit Gebälk zu beiden Seiten des Tors
	for side: float in [-1.0, 1.0]:
		for i in 4:
			var foot := Vector3(side * (3.35 + i * 1.75), 0.0, front + 1.2)
			kit.box(&"stone", Vector3(0.95, 0.5, 0.95), foot + Vector3.UP * 0.35, Vector3.ZERO, 0.05)
			kit.tube(&"crimson", 0.32, 3.8, foot + Vector3.UP * 2.4, Vector3.UP, 0.29, 16)
			kit.box(&"stone", Vector3(0.85, 0.3, 0.85), foot + Vector3.UP * 4.35, Vector3.ZERO, 0.05)
		kit.box(&"wall", Vector3(6.6, 0.6, 1.9), Vector3(side * 5.95, 4.75, front + 0.75), Vector3.ZERO, 0.05)
		kit.box(&"glaze", Vector3(6.9, 0.2, 2.3), Vector3(side * 5.95, 5.15, front + 0.8), Vector3(0.12, 0.0, 0.0), 0.05)
		Parts.window_row(kit, Vector3(side * 4.2, 2.6, front + 0.03), Vector3(side * 7.7, 2.6, front + 0.03), 3, 0.0, Vector2(0.8, 1.7), &"crimson")
		# Steinerne Brüstung am Rand des Dachs
		for i in 7:
			kit.box(&"stone", Vector3(0.22, 0.8, 0.22), Vector3(side * (hall.x / 2.0 + 0.1), hall.y + 0.7, at.z - 6.0 + i * 2.0), Vector3.ZERO, 0.03)
		kit.box(&"stone", Vector3(0.16, 0.16, 12.6), Vector3(side * (hall.x / 2.0 + 0.1), hall.y + 1.0, at.z), Vector3.ZERO, 0.03)
	# Banner über dem Tor
	kit.box(&"crimson", Vector3(6.0, 0.8, 0.08), Vector3(0.0, hall.y - 0.05, front + 0.52), Vector3.ZERO, 0.01)
	for y: float in [-0.3, 0.3]:
		kit.box(&"gold", Vector3(5.8, 0.06, 0.04), Vector3(0.0, hall.y - 0.05 + y, front + 0.57), Vector3.ZERO, 0.005)
	# Obergeschosse
	_pavilion(kit, Vector3(0.0, hall.y + 0.3, at.z - 0.6), Vector3(11.8, 2.4, 7.4), 1.9)
	_pavilion(kit, Vector3(0.0, hall.y + 4.1, at.z - 0.6), Vector3(6.4, 1.5, 3.6), 1.5)
	# Technik auf den Ecken des Dachs
	Parts.dish(kit, Vector3(-7.0, hall.y + 0.3, at.z + 4.4), Vector3(-0.2, 0.9, 0.8), 1.1)
	kit.tube(&"metal", 0.3, 1.6, Vector3(7.0, hall.y + 1.1, at.z - 4.4), Vector3.UP, 0.24, 14)
	site.spin(Parts.radar_scoop(Vector2(3.4, 1.8)), Vector3(7.0, hall.y + 1.9, at.z - 4.4), 5.5)
	Parts.lattice_mast(kit, Vector3(-7.2, hall.y + 0.2, at.z - 4.8), 7.6)
	Parts.air_unit(kit, Vector3(7.0, hall.y + 0.3, at.z + 4.4))
	# Fahne auf einem Sockel, gegenüber eine Kiefer im Kübel
	var base := Vector3(-8.6, 0.0, 8.6)
	kit.box(&"stone", Vector3(1.9, 0.7, 1.9), base + Vector3.UP * 0.45, Vector3.ZERO, 0.06)
	site.flag(base + Vector3.UP * 0.6, 9.6, Vector2(2.8, 1.85))
	for x: float in [5.6, 8.6]:
		kit.tube(&"stone", 0.6, 0.8, Vector3(x, 0.5, 8.7), Vector3.UP, 0.75, 14)
		for i in 3:
			kit.ball(&"turf", Vector3(0.75 - i * 0.15, 0.36, 0.75 - i * 0.15), Vector3(x + (i % 2) * 0.12, 1.2 + i * 0.5, 8.7), 10)
	Parts.wall_run(site, Vector3(-9.4, 0.0, -9.2), Vector3(9.4, 0.0, -9.2))


## Geschoss mit Fensterband, roten Pfosten und geschwungenem Dach.
static func _pavilion(kit: MeshKit, at: Vector3, size: Vector3, rise: float) -> void:
	kit.box(&"wall", Vector3(size.x, size.y, size.z), at + Vector3.UP * size.y / 2.0, Vector3.ZERO, 0.04)
	var bays := int(size.x / 1.3)
	for side: float in [-1.0, 1.0]:
		kit.box(&"glass", Vector3(size.x * 0.95, size.y * 0.55, 0.05), at + Vector3(0.0, size.y * 0.52, side * (size.z / 2.0 + 0.01)), Vector3.ZERO, 0.01)
		kit.box(&"glass", Vector3(0.05, size.y * 0.55, size.z * 0.9), at + Vector3(side * (size.x / 2.0 + 0.01), size.y * 0.52, 0.0), Vector3.ZERO, 0.01)
		for i in bays + 1:
			kit.box(&"crimson", Vector3(0.14, size.y, 0.14), at + Vector3(size.x * 0.96 * (i / float(bays) - 0.5), size.y / 2.0, side * (size.z / 2.0 + 0.04)), Vector3.ZERO, 0.01)
	kit.box(&"gold", Vector3(size.x + 0.3, 0.12, size.z + 0.3), at + Vector3.UP * (size.y - 0.1), Vector3.ZERO, 0.02)
	kit.box(&"team", Vector3(size.x * 0.98, 0.26, 0.06), at + Vector3(0.0, 0.2, size.z / 2.0 + 0.1), Vector3.ZERO, 0.01)
	Parts.hip_roof(kit, &"glaze", at + Vector3.UP * size.y, Vector2(size.x + 2.6, size.z + 2.6), rise, 0.16)


## Zwei Häuser mit offenen Laubengängen zum Platz und blauen Blechdächern.
static func barracks(site: BuildingSite) -> void:
	var kit := site.kit
	var size := site.size
	const WALL := 5.0
	Parts.barracks_yard(site)
	for side: float in [-1.0, 1.0]:
		var x := side * 6.9
		var middle := -0.8
		var deep := 16.4
		var front := middle + deep / 2.0
		kit.box(&"wall", Vector3(5.0, WALL, deep), Vector3(x, WALL / 2.0, middle), Vector3.ZERO, 0.05)
		kit.box(&"stone", Vector3(5.2, 0.7, deep + 0.2), Vector3(x, 0.4, middle), Vector3.ZERO, 0.04)
		var inner := x - side * 2.5
		# Laubengang mit Brüstung und Pfeilern
		for y: float in [2.55, WALL - 0.05]:
			kit.box(&"stone", Vector3(1.4, 0.18, deep), Vector3(inner - side * 0.7, y, middle), Vector3.ZERO, 0.03)
		kit.box(&"wall", Vector3(0.12, 0.85, deep), Vector3(inner - side * 1.35, 3.05, middle), Vector3.ZERO, 0.02)
		kit.box(&"team", Vector3(0.05, 0.22, deep * 0.98), Vector3(inner - side * 1.43, 3.2, middle), Vector3.ZERO, 0.005)
		for i in 6:
			kit.box(&"wall", Vector3(0.3, WALL, 0.3), Vector3(inner - side * 1.25, WALL / 2.0, middle + (i / 5.0 - 0.5) * (deep - 0.4)), Vector3.ZERO, 0.03)
		var turn := -side * PI / 2.0
		for y: float in [1.6, 4.0]:
			Parts.window_row(kit, Vector3(inner - side * 0.03, y, middle - 1.4), Vector3(inner - side * 0.03, y, middle + 6.8), 5, turn)
			Parts.window_row(kit, Vector3(x + side * 2.53, y, middle - 6.8), Vector3(x + side * 2.53, y, middle + 6.8), 7, -turn)
			Parts.window_row(kit, Vector3(x - 1.3, y, front + 0.03), Vector3(x + 1.3, y, front + 0.03), 2)
		# Klimageräte unter den Fenstern
		for i in 4:
			kit.box(&"white", Vector3(0.4, 0.55, 0.8), Vector3(x + side * 2.75, 3.0, middle - 5.2 + i * 3.6), Vector3.ZERO, 0.03)
		Parts.gable(kit, Vector3(x - side * 0.65, WALL + 0.05, middle), Vector2(6.5, deep), 1.9)
		# Rotes Schriftband an der Stirnseite, Solarboiler auf dem Dach
		kit.box(&"crimson", Vector3(4.6, 0.75, 0.07), Vector3(x, 5.35, front + 0.1), Vector3.ZERO, 0.01)
		for i in 7:
			kit.box(&"gold", Vector3(0.36, 0.36, 0.03), Vector3(x + (i - 3) * 0.6, 5.35, front + 0.15), Vector3(0.0, 0.0, 0.3 * (i % 2)), 0.005)
		var pitch := atan2(1.9, 3.25)
		for i in 3:
			var boiler := Vector3(x + side * 0.9, WALL + 1.2, middle - 5.0 + i * 4.2)
			kit.box(&"solar", Vector3(1.7, 0.08, 1.8), boiler, Vector3(0.0, 0.0, -side * pitch), 0.01)
			kit.tube(&"white", 0.24, 1.9, boiler + Vector3(-side * 0.95, 0.75, 0.0), Vector3.BACK, -1.0, 12)
		Parts.wall_run(site, Vector3(side * 3.0, 0.0, size.y * 0.46), Vector3(side * 9.6, 0.0, size.y * 0.46))
		kit.box(&"stone", Vector3(0.8, 2.3, 0.8), Vector3(side * 2.95, 1.2, size.y * 0.46), Vector3.ZERO, 0.05)
		kit.box(&"glaze", Vector3(1.1, 0.22, 1.1), Vector3(side * 2.95, 2.45, size.y * 0.46), Vector3.ZERO, 0.08)


## Drei Hallenschiffe unter blauen Dächern mit drehenden Lüftern.
static func vehicle_factory(site: BuildingSite) -> void:
	var kit := site.kit
	var hall := Vector3(24.6, 6.0, 14.6)
	var at := Vector3(0.0, 0.0, 0.2)
	var front := at.z + hall.z / 2.0
	Parts.hall(kit, at, hall, &"wall", &"stone")
	var width := hall.x / 3.0
	for i in 3:
		var x := (i - 1) * width
		Parts.gable(kit, Vector3(x, hall.y, at.z), Vector2(width - 0.7, hall.z), 1.7)
		var pitch := atan2(1.7, (width - 0.7) / 2.0)
		for side: float in [-1.0, 1.0]:
			for j in 3:
				# Lichtplatten im Dach
				kit.box(&"mark", Vector3(2.6, 0.06, 0.9), Vector3(x + side * 1.85, hall.y + 0.98, at.z - 4.4 + j * 4.4), Vector3(0.0, 0.0, -side * pitch), 0.01)
		for j in 2:
			_vent(site, Vector3(x, hall.y + 1.75, at.z - 3.6 + j * 5.4))
	kit.box(&"roof", Vector3(hall.x + 0.1, 0.9, 0.12), Vector3(0.0, hall.y - 1.2, front + 0.04), Vector3.ZERO, 0.02)
	for side: float in [-1.0, 1.0]:
		Parts.window_row(kit, Vector3(side * 4.6, 2.7, front + 0.03), Vector3(side * 11.0, 2.7, front + 0.03), 4, 0.0, Vector2(1.3, 1.5))
		# Langes Banner mit goldenen Zeichenfeldern
		kit.box(&"crimson", Vector3(7.4, 0.8, 0.07), Vector3(side * 7.9, hall.y - 1.2, front + 0.13), Vector3.ZERO, 0.01)
		for i in 8:
			kit.box(&"gold", Vector3(0.42, 0.42, 0.03), Vector3(side * 7.9 + (i - 3.5) * 0.85, hall.y - 1.2, front + 0.18), Vector3(0.0, 0.0, 0.25 * (i % 3 - 1)), 0.005)
	for i in 2:
		site.smoke.append(Parts.chimney(kit, Vector3(-10.4 + i * 2.2, 0.0, at.z - hall.z / 2.0 - 1.0), 12.4, 0.6, &"white", true))
	# Gasflaschen, Rohrbündel, dazu ein Portalkran, der eine Platte bewegt
	for i in 8:
		kit.tube(&"roof" if i % 3 else &"red", 0.17, 1.6, Vector3(-4.6 + i * 0.42, 1.0, -8.2), Vector3.UP, -1.0, 10)
	for i in 6:
		kit.tube(&"steel", 0.24, 6.0, Vector3(3.6, 0.45 + floorf(i / 3.0) * 0.44, -8.9 + (i % 3) * 0.52 + floorf(i / 3.0) * 0.26), Vector3.RIGHT, -1.0, 12)
	var crane := Vector3(9.3, 0.0, 8.8)
	for side: float in [-1.0, 1.0]:
		for z: float in [-0.7, 0.7]:
			kit.pipe(&"roof", 0.12, [crane + Vector3(side * 3.6, 0.1, z), crane + Vector3(side * 3.6, 4.4, z * 0.2)], 8)
		kit.box(&"roof", Vector3(0.16, 0.16, 1.2), crane + Vector3(side * 3.6, 1.4, 0.0))
	kit.box(&"roof", Vector3(7.8, 0.5, 0.36), crane + Vector3.UP * 4.6, Vector3.ZERO, 0.03)
	var hook := BuildingSite.part()
	hook.box(&"stripe", Vector3(0.9, 0.5, 0.7), Vector3.ZERO, Vector3.ZERO, 0.04)
	for x: float in [-0.7, 0.7]:
		hook.pipe(&"metal", 0.025, [Vector3(x * 0.3, -0.2, 0.0), Vector3(x, -2.0, 0.0)], 5)
	hook.box(&"steel", Vector3(2.0, 0.1, 1.2), Vector3(0.0, -2.05, 0.0), Vector3.ZERO, 0.01)
	site.shift(hook, crane + Vector3.UP * 4.2, Vector3(2.3, 0.0, 0.0), 11.0, &"busy")
	kit.box(&"steel", Vector3(3.0, 0.7, 1.2), crane + Vector3(0.0, 0.5, 0.0), Vector3.ZERO, 0.04)
	site.sparks.append_array([Vector3(-1.7, 1.2, front - 1.0), Vector3(1.6, 1.0, front - 1.3), crane + Vector3(-1.0, 1.0, 0.3)])


## Kugelförmiger Lüfter, den der Wind dreht.
static func _vent(site: BuildingSite, at: Vector3) -> void:
	site.kit.tube(&"steel", 0.4, 0.6, at + Vector3.UP * 0.2, Vector3.UP, 0.36, 14)
	var piece := BuildingSite.part()
	piece.ball(&"steel", Vector3(0.5, 0.42, 0.5), Vector3.ZERO, 14)
	for i in 10:
		var turn := i * TAU / 10.0
		piece.pipe(&"metal", 0.035, [
			Vector3(cos(turn) * 0.32, -0.36, sin(turn) * 0.32), Vector3(cos(turn + 0.25) * 0.53, 0.0, sin(turn + 0.25) * 0.53),
			Vector3(cos(turn + 0.5) * 0.3, 0.36, sin(turn + 0.5) * 0.3),
		], 4)
	site.spin(piece, at + Vector3.UP * 0.8, 1.9, Vector3.UP, &"built")


## Halle mit blauem Tonnendach, der Turm trägt rote Ringe und eine Kuppel.
static func airfield(site: BuildingSite) -> void:
	var kit := site.kit
	var size := site.size
	Parts.apron(site)
	var hall := Vector3(14.0, 4.8, 8.6)
	var x := -5.6
	var z := -size.y / 2.0 + hall.z / 2.0 + 0.7
	var front := z + hall.z / 2.0
	for side: float in [-1.0, 1.0]:
		kit.box(&"wall", Vector3(0.5, hall.y, hall.z), Vector3(x + side * hall.x / 2.0, hall.y / 2.0, z), Vector3.ZERO, 0.04)
		kit.box(&"stone", Vector3(0.9, hall.y + 0.7, 0.9), Vector3(x + side * hall.x / 2.0, hall.y / 2.0 + 0.3, front), Vector3.ZERO, 0.06)
	kit.box(&"wall", Vector3(hall.x, hall.y, 0.4), Vector3(x, hall.y / 2.0, z - hall.z / 2.0), Vector3.ZERO, 0.04)
	kit.box(&"dark", Vector3(hall.x - 0.8, hall.y - 0.4, 0.05), Vector3(x, hall.y / 2.0, z - hall.z / 2.0 + 0.3))
	kit.side_profile(&"roof", Parts.arc(Vector2(x, hall.y), hall.x / 2.0 + 0.4, 2.9, 14), hall.z + 0.4, z, 0.05)
	# Stirnbogen mit rotem Band
	kit.side_profile(&"wall", Parts.arc(Vector2(x, hall.y - 0.1), hall.x / 2.0 + 0.5, 3.1, 14), 0.4, front + 0.1, 0.04)
	kit.box(&"crimson", Vector3(8.4, 0.9, 0.06), Vector3(x, hall.y + 1.1, front + 0.33), Vector3.ZERO, 0.01)
	for i in 6:
		kit.box(&"gold", Vector3(0.5, 0.5, 0.03), Vector3(x + (i - 2.5) * 1.2, hall.y + 1.1, front + 0.37), Vector3(0.0, 0.0, 0.25 * (i % 3 - 1)), 0.005)
	kit.box(&"team", Vector3(hall.x, 0.34, 0.08), Vector3(x, hall.y - 0.1, front + 0.33), Vector3.ZERO, 0.01)
	for i in 4:
		kit.box(&"steel", Vector3(0.9, 1.0, 0.6), Vector3(x + (i - 1.5) * 2.6, 0.7, z - hall.z / 2.0 + 0.9), Vector3.ZERO, 0.03)
		kit.box(&"lamp", Vector3(1.8, 0.08, 0.2), Vector3(x + (i - 1.5) * 2.8, hall.y - 0.3, front - 1.4), Vector3.ZERO, 0.01)
	# Achteckiger Turm
	var tower := Vector3(9.4, 0.0, -7.4)
	kit.box(&"wall", Vector3(5.2, 3.0, 5.2), tower + Vector3.UP * 1.55, Vector3.ZERO, 0.05)
	kit.box(&"stone", Vector3(5.6, 0.35, 5.6), tower + Vector3.UP * 3.15, Vector3.ZERO, 0.06)
	Parts.window_row(kit, tower + Vector3(-1.5, 1.7, 2.63), tower + Vector3(1.5, 1.7, 2.63), 3)
	kit.firm = true
	kit.tube(&"wall", 1.35, 5.6, tower + Vector3.UP * 6.0, Vector3.UP, 1.2, 8)
	for y: float in [4.4, 5.8, 7.2]:
		kit.tube(&"crimson", 1.42 - (y - 3.0) * 0.024, 0.34, tower + Vector3.UP * y, Vector3.UP, -1.0, 8)
	kit.tube(&"stone", 1.3, 0.7, tower + Vector3.UP * 8.9, Vector3.UP, 2.4, 8)
	kit.firm = false
	kit.tube(&"glass", 1.95, 1.4, tower + Vector3.UP * 9.9, Vector3.UP, 2.2, 8)
	for i in 8:
		var out := Vector3(cos(i * TAU / 8.0), 0.0, sin(i * TAU / 8.0))
		kit.pipe(&"crimson", 0.07, [tower + out * 1.98 + Vector3.UP * 9.2, tower + out * 2.23 + Vector3.UP * 10.6], 6)
	kit.tube(&"glaze", 2.9, 0.75, tower + Vector3.UP * 10.95, Vector3.UP, 1.1, 8)
	kit.ball(&"shell", Vector3.ONE * 1.0, tower + Vector3.UP * 11.8, 18)
	kit.tube(&"metal", 0.05, 1.6, tower + Vector3.UP * 13.4, Vector3.UP, 0.02, 6)
	kit.ball(&"beacon", Vector3.ONE * 0.12, tower + Vector3.UP * 14.2, 8)
	# Radar auf eigenem Sockel
	var base := Vector3(4.6, 0.0, -10.0)
	kit.box(&"wall", Vector3(2.4, 2.8, 2.4), base + Vector3.UP * 1.45, Vector3.ZERO, 0.04)
	kit.box(&"stone", Vector3(2.8, 0.24, 2.8), base + Vector3.UP * 2.95, Vector3.ZERO, 0.04)
	kit.tube(&"metal", 0.35, 0.8, base + Vector3.UP * 3.4, Vector3.UP, 0.28, 14)
	site.spin(Parts.radar_panel(Vector2(3.4, 2.3), &"green"), base + Vector3.UP * 4.0, 7.0)


## Fliegerhorst: achteckiger Turm mit roten Bändern und Radarkuppel auf dem Dach.
static func airbase(site: BuildingSite) -> void:
	var kit := site.kit
	Parts.flight_line(site, &"slab")
	var tower := Parts.TOWER
	kit.firm = true
	kit.tube(&"stone", 1.1, 0.7, tower + Vector3.UP * 0.4, Vector3.UP, 1.05, 8)
	kit.tube(&"wall", 1.0, 5.9, tower + Vector3.UP * 3.6, Vector3.UP, 0.9, 8)
	for y: float in [2.2, 3.6, 5.0]:
		kit.tube(&"crimson", 1.03 - (y - 2.0) * 0.016, 0.3, tower + Vector3.UP * y, Vector3.UP, -1.0, 8)
	kit.tube(&"stone", 0.95, 0.7, tower + Vector3.UP * 6.8, Vector3.UP, 2.1, 8)
	kit.firm = false
	kit.box(&"dark", Vector3(0.7, 1.5, 0.05), tower + Vector3(0.0, 1.4, 0.98), Vector3.ZERO, 0.01)
	kit.tube(&"glass", 1.75, 1.3, tower + Vector3.UP * 7.8, Vector3.UP, 2.0, 8)
	for i in 8:
		var out := Vector3(cos(i * TAU / 8.0), 0.0, sin(i * TAU / 8.0))
		kit.pipe(&"crimson", 0.07, [tower + out * 1.78 + Vector3.UP * 7.1, tower + out * 2.03 + Vector3.UP * 8.5], 6)
	kit.tube(&"team", 2.12, 0.24, tower + Vector3.UP * 7.08, Vector3.UP, -1.0, 8)
	kit.tube(&"glaze", 2.6, 0.65, tower + Vector3.UP * 8.8, Vector3.UP, 1.0, 8)
	kit.ball(&"shell", Vector3.ONE * 0.95, tower + Vector3.UP * 9.7, 18)
	kit.tube(&"metal", 0.05, 1.4, tower + Vector3.UP * 11.2, Vector3.UP, 0.02, 6)
	kit.ball(&"beacon", Vector3.ONE * 0.12, tower + Vector3.UP * 11.9, 8)
	# Rote Einfassung mit goldenen Pfosten
	for side: float in [-1.0, 1.0]:
		kit.box(&"crimson", Vector3(0.3, 0.3, 22.0), Vector3(side * 13.7, 0.32, 0.0), Vector3.ZERO, 0.03)
		for i in 7:
			kit.box(&"gold", Vector3(0.36, 0.5, 0.36), Vector3(side * 13.7, 0.42, -10.8 + i * 3.6), Vector3.ZERO, 0.03)


## Kohlekraftwerk: Kesselhaus, Schrägförderer von der Halde und ein hoher geringelter Schornstein.
static func power_plant(site: BuildingSite) -> void:
	var kit := site.kit
	# Kesselhaus
	var boiler := Vector3(-5.4, 0.0, -5.6)
	kit.box(&"wall", Vector3(7.0, 9.4, 6.6), boiler + Vector3.UP * 4.8, Vector3.ZERO, 0.06)
	for y: float in [3.4, 6.4]:
		kit.box(&"roof", Vector3(7.1, 0.9, 6.7), boiler + Vector3.UP * y, Vector3.ZERO, 0.03)
	kit.box(&"stone", Vector3(7.2, 0.9, 6.8), boiler + Vector3.UP * 0.5, Vector3.ZERO, 0.05)
	Parts.flat_roof(kit, boiler + Vector3.UP * 9.5, Vector2(7.0, 6.6))
	Parts.window_row(kit, boiler + Vector3(-2.4, 4.9, 3.33), boiler + Vector3(2.4, 4.9, 3.33), 4, 0.0, Vector2(1.0, 1.3))
	Parts.window_row(kit, boiler + Vector3(-2.4, 8.0, 3.33), boiler + Vector3(2.4, 8.0, 3.33), 4, 0.0, Vector2(1.0, 1.1))
	kit.box(&"roof", Vector3(3.6, 1.5, 3.0), boiler + Vector3(-1.0, 10.3, -1.0), Vector3.ZERO, 0.05)
	Parts.roof_fan(site, boiler + Vector3(2.2, 9.6, -1.6), 0.8)
	Parts.roof_fan(site, boiler + Vector3(2.2, 9.6, 0.6), 0.8)
	kit.box(&"team", Vector3(6.8, 0.36, 0.06), boiler + Vector3(0.0, 9.0, 3.35), Vector3.ZERO, 0.01)
	# Maschinenhaus
	var engine := Vector3(5.2, 0.0, -4.6)
	kit.box(&"wall", Vector3(8.2, 4.8, 7.4), engine + Vector3.UP * 2.5, Vector3.ZERO, 0.05)
	kit.box(&"stone", Vector3(8.4, 0.7, 7.6), engine + Vector3.UP * 0.4, Vector3.ZERO, 0.04)
	Parts.gable(kit, engine + Vector3.UP * 4.9, Vector2(8.2, 7.4), 1.6)
	Parts.window_row(kit, engine + Vector3(-2.8, 2.7, 3.73), engine + Vector3(2.8, 2.7, 3.73), 4, 0.0, Vector2(1.1, 2.0))
	kit.box(&"team", Vector3(8.0, 0.3, 0.06), engine + Vector3(0.0, 4.5, 3.73), Vector3.ZERO, 0.01)
	for j in 2:
		_vent(site, engine + Vector3(0.0, 6.55, -1.8 + j * 3.4))
	# Schornstein und Rauchgasreinigung zwischen beiden
	site.smoke.append(Parts.chimney(kit, Vector3(0.0, 0.0, -8.4), 15.0, 1.05, &"concrete", true))
	kit.box(&"steel", Vector3(2.2, 4.4, 3.2), Vector3(-0.3, 3.6, -4.6), Vector3.ZERO, 0.06)
	for x: float in [-1.1, 0.5]:
		for z: float in [-5.8, -3.4]:
			kit.box(&"metal", Vector3(0.2, 1.8, 0.2), Vector3(x, 0.9, z))
	kit.pipe(&"steel", 0.55, [Vector3(-0.3, 5.2, -6.0), Vector3(0.0, 5.2, -7.8)], 14)
	# Halde und Förderbrücke
	var heap := Vector3(-7.6, 0.1, 2.0)
	kit.tube(&"coal", 1.9, 1.6, heap + Vector3.UP * 0.8, Vector3.UP, 0.25, 11)
	kit.tube(&"coal", 1.4, 1.1, heap + Vector3(1.9, 0.5, 0.5), Vector3.UP, 0.2, 9)
	var low := Vector3(-3.0, 1.3, 2.9)
	var high := Vector3(-3.0, 9.0, -3.0)
	var slope := high - low
	var tilt := Vector3(atan2(slope.y, -slope.z), 0.0, 0.0)
	kit.box(&"roof", Vector3(1.5, 1.5, slope.length()), (low + high) / 2.0, tilt, 0.05)
	for i in 6:
		kit.box(&"glass", Vector3(1.54, 0.4, 0.8), low.lerp(high, 0.14 + i * 0.145) + Vector3.UP * 0.15, tilt, 0.01)
	for share: float in [0.2, 0.5]:
		var top := low.lerp(high, share)
		for x: float in [-0.7, 0.7]:
			kit.pipe(&"metal", 0.09, [Vector3(top.x + x * 1.5, 0.1, top.z), top + Vector3(x, -0.6, 0.0)], 6)
	kit.box(&"wall", Vector3(2.4, 2.4, 2.0), low + Vector3(-0.2, 0.0, 0.0), Vector3.ZERO, 0.05)
	kit.box(&"roof", Vector3(2.7, 0.2, 2.3), low + Vector3(-0.2, 1.3, 0.0), Vector3(0.1, 0.0, 0.0), 0.03)
	# Schaufelrad am Fuß der Halde
	var wheel := BuildingSite.part()
	wheel.tube(&"stripe", 0.75, 0.14, Vector3.ZERO, Vector3.RIGHT, -1.0, 18)
	for i in 8:
		var turn := i * TAU / 8.0
		wheel.box(&"metal", Vector3(0.5, 0.3, 0.3), Vector3(0.0, cos(turn) * 0.85, sin(turn) * 0.85), Vector3(turn, 0.0, 0.0), 0.03)
	kit.pipe(&"stripe", 0.13, [low + Vector3(-1.2, 0.2, 0.0), heap + Vector3(1.4, 1.9, 1.3)], 8)
	site.spin(wheel, heap + Vector3(1.3, 1.8, 1.3), 4.0, Vector3.RIGHT, &"built")
	Parts.substation(kit)
