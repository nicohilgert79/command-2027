# SPDX-License-Identifier: GPL-3.0-or-later
class_name UkrainianBuildings
extends RefCounted
## Gebäude der Ukraine: verteilt, eingegraben und getarnt. Alte Bauten sind geflickt, Erdwälle,
## Sandsäcke und Netze schützen, was wichtig ist. Jede Funktion heißt wie das Gebäude in den
## Spieldaten.

const Parts := preload("res://scripts/building_parts.gd")


## Bunker unter Erde und Tarnnetz, auf dem Dach flache Antennen und zwei Teleskopmasten.
static func headquarters(site: BuildingSite) -> void:
	var kit := site.kit
	var hall := Vector3(13.6, 4.7, 11.8)
	var at := Vector3(0.0, 0.0, 0.4)
	var front := at.z + hall.z / 2.0
	Parts.hall(kit, at, hall, &"concrete")
	# Erdwälle bis fast unters Dach
	for side: float in [-1.0, 1.0]:
		Parts.mound(kit, Vector3(side * 7.6, 0.0, at.z - 0.3), Vector3(4.4, 3.9, 13.4))
		Parts.sandbags(kit, Vector3(side * 2.95, 0.1, front + 0.5), Vector3(side * 6.6, 0.1, front + 0.5), 6)
		for i in 3:
			kit.tube(&"wood", 0.2, 4.4, Vector3(side * (3.1 + i * 1.7), 2.2, front + 0.18), Vector3.UP, -1.0, 9)
	Parts.mound(kit, Vector3(0.0, 0.0, -7.6), Vector3(17.6, 3.6, 4.6))
	# Balkendecke mit Erde und Sandsäcken
	for i in 12:
		kit.tube(&"wood", 0.2, 1.0, Vector3((i - 5.5) * 1.12, hall.y + 0.12, front + 0.1), Vector3.BACK, -1.0, 9)
	kit.box(&"earth", Vector3(hall.x + 0.2, 0.7, hall.z - 0.2), Vector3(0.0, hall.y + 0.4, at.z - 0.1), Vector3.ZERO, 0.25)
	Parts.sandbags(kit, Vector3(-6.8, hall.y + 0.65, front - 0.3), Vector3(6.8, hall.y + 0.65, front - 0.3), 2)
	for side: float in [-1.0, 1.0]:
		Parts.sandbags(kit, Vector3(side * 6.7, hall.y + 0.65, front - 0.6), Vector3(side * 6.7, hall.y + 0.65, at.z - 5.0), 2)
	for i in 9:
		# Gras auf dem Bunker und den Wällen
		var spot := Vector3(4.6 - fmod(i * 2.9, 9.0), hall.y + 0.72, front - 1.6 - fmod(i * 1.7, 4.0))
		kit.ball(&"turf", Vector3(0.9 + (i % 3) * 0.35, 0.16, 0.7 + (i % 2) * 0.4), spot, 9)
		kit.ball(&"turf", Vector3(0.7, 0.3, 1.1), Vector3((7.4 + (i % 3) * 0.3) * (1.0 if i % 2 else -1.0), 3.75, at.z - 5.0 + i * 1.1), 9)
	# Führungscontainer, halb eingegraben, und das Netz darüber
	kit.box(&"paint", Vector3(5.8, 2.3, 2.6), Vector3(-2.6, hall.y + 1.8, -2.6), Vector3.ZERO, 0.05)
	for i in 7:
		kit.box(&"paint", Vector3(0.18, 2.0, 0.1), Vector3(-5.2 + i * 0.87, hall.y + 1.8, -1.28), Vector3.ZERO, 0.02)
	kit.box(&"glass", Vector3(1.6, 0.6, 0.05), Vector3(-3.4, hall.y + 2.2, -1.22), Vector3.ZERO, 0.01)
	Parts.camo_net(kit, Vector3(-2.4, hall.y + 0.6, -1.4), Vector2(4.6, 3.9), 2.1, 3.6)
	# Flache Satellitenantennen
	for i in 3:
		var plate := Vector3(3.4 + (i % 2) * 1.5, hall.y + 1.3, 3.6 - i * 1.9)
		kit.tube(&"metal", 0.05, 0.8, plate - Vector3.UP * 0.35, Vector3.UP, -1.0, 6)
		kit.box(&"white", Vector3(0.95, 0.06, 0.6), plate + Vector3.UP * 0.1, Vector3(0.45, 0.3 * i, 0.0), 0.02)
	for i in 2:
		_telescope_mast(kit, Vector3(5.4, hall.y + 0.6, -1.6 - i * 2.8), 7.6 - i * 1.6)
	kit.box(&"metal", Vector3(0.9, 0.5, 0.9), Vector3(3.2, hall.y + 1.0, -3.4), Vector3.ZERO, 0.04)
	kit.tube(&"metal", 0.16, 1.7, Vector3(3.2, hall.y + 2.0, -3.4), Vector3.UP, 0.12, 10)
	site.spin(Parts.radar_panel(Vector2(2.2, 1.3), &"canvas"), Vector3(3.2, hall.y + 2.9, -3.4), 4.5)
	site.flag(Vector3(-7.4, 0.0, 8.6), 8.8, Vector2(2.7, 1.8))
	_crates(kit, Vector3(7.4, 0.1, 8.5))
	kit.box(&"team", Vector3(5.0, 0.3, 0.06), Vector3(0.0, 4.4, front + 0.72), Vector3.ZERO, 0.01)


## Ausgezogener Mast mit Abspannseilen und kleinen Antennen.
static func _telescope_mast(kit: MeshKit, foot: Vector3, tall: float, spread := 1.6) -> void:
	kit.firm = true
	for i in 4:
		kit.tube(&"steel", 0.13 - i * 0.027, tall / 4.0 + 0.2, foot + Vector3.UP * tall * (i + 0.5) / 4.0, Vector3.UP, -1.0, 8)
	for i in 3:
		var out := Vector3(cos(i * TAU / 3.0 + 0.4), 0.0, sin(i * TAU / 3.0 + 0.4)) * spread
		kit.pipe(&"dark", 0.012, [foot + Vector3.UP * tall * 0.75, foot + out], 3)
	kit.box(&"white", Vector3(0.5, 0.5, 0.14), foot + Vector3(0.0, tall - 0.4, 0.14), Vector3.ZERO, 0.03)
	kit.tube(&"dark", 0.025, 1.1, foot + Vector3.UP * (tall + 0.5), Vector3.UP, -1.0, 5)
	kit.ball(&"beacon", Vector3.ONE * 0.09, foot + Vector3.UP * (tall + 1.05), 6)
	kit.firm = false


static func _crates(kit: MeshKit, at: Vector3) -> void:
	for i in 6:
		kit.box(&"wood", Vector3(1.0, 0.45, 0.6), at + Vector3((i % 2) * 1.08, 0.24 + floorf(i / 4.0) * 0.46, floorf((i % 4) / 2.0) * 0.7), Vector3(0.0, 0.05 * (i % 3 - 1), 0.0), 0.02)


## Links ein altes Haus mit geflicktem Dach, rechts Unterstände unter Erde.
static func barracks(site: BuildingSite) -> void:
	var kit := site.kit
	const WALL := 3.9
	Parts.barracks_yard(site, &"brick")
	# Altes Haus
	var x := -6.3
	var middle := -1.2
	var deep := 15.6
	var front := middle + deep / 2.0
	kit.box(&"wall", Vector3(6.2, WALL, deep), Vector3(x, WALL / 2.0, middle), Vector3.ZERO, 0.05)
	kit.box(&"brick", Vector3(6.4, 0.9, deep + 0.2), Vector3(x, 0.5, middle), Vector3.ZERO, 0.04)
	for patch: Array in [[Vector3(-7.6, 2.6, 0.0), Vector2(1.6, 1.0)], [Vector3(-4.6, 1.6, 0.0), Vector2(1.1, 0.8)]]:
		# Hier ist der Putz ab.
		var size: Vector2 = patch[1]
		kit.box(&"brick", Vector3(size.x, size.y, 0.04), Vector3(patch[0].x, patch[0].y, front + 0.01), Vector3.ZERO, 0.01)
	Parts.gable(kit, Vector3(x, WALL, middle), Vector2(6.2, deep), 2.6, &"roof", &"timber")
	var pitch := atan2(2.6, 3.1)
	for i in 5:
		# Bleche in fremden Farben decken die Löcher.
		var side := 1.0 if i % 2 else -1.0
		var spot := Vector3(x + side * (1.0 + (i % 3) * 0.5), 0.0, middle - 5.6 + i * 2.7)
		spot.y = WALL + 2.6 * (1.0 - absf(spot.x - x) / 3.1) + 0.12
		kit.box([&"steel", &"canvas", &"red", &"steel", &"paint"][i], Vector3(1.7, 0.05, 1.3 + (i % 2) * 0.5), spot, Vector3(0.0, 0.0, -side * pitch), 0.01)
	var stack := Vector3(x + 1.0, WALL + 1.6, middle - 4.6)
	kit.box(&"brick", Vector3(0.8, 2.6, 0.8), stack, Vector3.ZERO, 0.04)
	site.smoke.append(stack + Vector3.UP * 1.6)
	Parts.window_row(kit, Vector3(x - 1.7, 2.2, front + 0.03), Vector3(x + 1.7, 2.2, front + 0.03), 3, 0.0, Vector2(0.9, 1.2), &"mark")
	Parts.window_row(kit, Vector3(x + 3.13, 2.2, middle - 0.6), Vector3(x + 3.13, 2.2, middle + 6.4), 4, PI / 2.0, Vector2(0.9, 1.2), &"mark")
	Parts.window_row(kit, Vector3(x - 3.13, 2.2, middle - 6.4), Vector3(x - 3.13, 2.2, middle + 6.4), 6, -PI / 2.0, Vector2(0.9, 1.2), &"mark")
	Parts.sandbags(kit, Vector3(x - 2.9, 0.1, front + 0.5), Vector3(x + 2.9, 0.1, front + 0.5), 4)
	kit.box(&"team", Vector3(5.8, 0.3, 0.06), Vector3(x, WALL - 0.25, front + 0.05), Vector3.ZERO, 0.01)
	# Drei Unterstände, Eingang zum Platz
	for i in 3:
		var at := Vector3(6.7, 0.0, -6.0 + i * 5.1)
		Parts.mound(kit, at, Vector3(6.4, 2.9, 4.8))
		for j in 5:
			kit.tube(&"wood", 0.17, 3.0, Vector3(3.5, 0.35 + j * 0.44, at.z), Vector3.BACK, -1.0, 8)
		for z: float in [-1.5, 1.5]:
			kit.tube(&"wood", 0.2, 2.8, Vector3(3.35, 1.4, at.z + z), Vector3.UP, -1.0, 9)
		kit.box(&"dark", Vector3(0.1, 1.9, 1.0), Vector3(3.3, 1.0, at.z), Vector3.ZERO, 0.01)
		for z: float in [-0.6, 0.6]:
			kit.box(&"wood", Vector3(0.16, 2.0, 0.16), Vector3(3.26, 1.05, at.z + z), Vector3.ZERO, 0.02)
		kit.box(&"team", Vector3(0.06, 0.24, 2.6), Vector3(3.2, 2.35, at.z), Vector3.ZERO, 0.01)
		Parts.sandbags(kit, Vector3(3.9, 2.5, at.z - 1.8), Vector3(3.9, 2.5, at.z + 1.8), 2)
		var pipe := at + Vector3(0.9, 2.6, 0.9)
		kit.tube(&"metal", 0.11, 1.5, pipe + Vector3.UP * 0.7, Vector3.UP, -1.0, 8)
		kit.tube(&"metal", 0.2, 0.16, pipe + Vector3.UP * 1.5, Vector3.UP, 0.04, 8)
		if i == 1:
			site.smoke.append(pipe + Vector3.UP * 1.7)
		for j in 4:
			kit.ball(&"turf", Vector3(0.8, 0.3, 0.6), at + Vector3(-1.2 + j * 0.9, 2.2 + (j % 2) * 0.5, sin(j * 2.1) * 1.2), 8)
	Parts.camo_net(kit, Vector3(6.6, 0.0, -0.9), Vector2(3.0, 2.8), 3.6, 4.9)
	for side: float in [-1.0, 1.0]:
		Parts.sandbags(kit, Vector3(side * 2.8, 0.1, 9.4), Vector3(side * 9.4, 0.1, 9.4), 4)
		kit.tube(&"wood", 0.14, 1.7, Vector3(side * 2.5, 0.9, 9.4), Vector3.UP, -1.0, 8)


## Alte Ziegelhalle, zur Hälfte neu verkleidet, die Freifläche liegt unter einem Netz.
static func vehicle_factory(site: BuildingSite) -> void:
	var kit := site.kit
	var hall := Vector3(24.0, 6.0, 14.2)
	var at := Vector3(0.0, 0.0, -0.2)
	var front := at.z + hall.z / 2.0
	Parts.hall(kit, at, hall, &"brick")
	# Links das alte Sheddach, rechts ein neues Satteldach aus gemischten Blechen
	RussianBuildings.shed_roof(kit, Vector3(-6.4, hall.y, at.z), Vector2(11.2, hall.z), 2)
	Parts.gable(kit, Vector3(5.7, hall.y, at.z), Vector2(12.2, hall.z), 2.4)
	var pitch := atan2(2.4, 6.1)
	for i in 9:
		var side := 1.0 if i % 2 else -1.0
		var spot := Vector3(5.7 + side * (1.2 + (i * 5 % 7) * 0.62), 0.0, at.z - 5.8 + i * 1.45)
		spot.y = hall.y + 2.4 * (1.0 - absf(spot.x - 5.7) / 6.1) + 0.12
		kit.box([&"steel", &"canvas", &"steel", &"red", &"paint"][i % 5], Vector3(2.2, 0.05, 1.4), spot, Vector3(0.0, 0.0, -side * pitch), 0.01)
	kit.box(&"canvas", Vector3(8.6, hall.y - 0.9, 0.1), Vector3(7.3, hall.y / 2.0 + 0.4, front + 0.06), Vector3.ZERO, 0.02)
	for i in 12:
		kit.box(&"canvas", Vector3(0.12, hall.y - 0.9, 0.08), Vector3(3.3 + i * 0.73, hall.y / 2.0 + 0.4, front + 0.13), Vector3.ZERO, 0.02)
	Parts.window_row(kit, Vector3(-10.4, 3.6, front + 0.03), Vector3(-4.2, 3.6, front + 0.03), 4, 0.0, Vector2(1.1, 1.6))
	for i in 2:
		# Vernagelte Fenster
		kit.box(&"wood", Vector3(1.3, 0.24, 0.06), Vector3(-10.4 + i * 4.1, 3.3 + i * 0.4, front + 0.1), Vector3(0.0, 0.0, 0.15 - i * 0.3), 0.01)
		kit.box(&"wood", Vector3(1.3, 0.24, 0.06), Vector3(-10.4 + i * 4.1, 3.8 + i * 0.3, front + 0.1), Vector3(0.0, 0.0, -0.1), 0.01)
	Parts.t_walls(kit, Vector3(-11.8, 0.0, front + 1.3), Vector3(-3.7, 0.0, front + 1.3), 2.4)
	# Ein Ziegelkamin, ein Rohr vom Aggregat
	site.smoke.append(Parts.chimney(kit, Vector3(-9.2, 0.0, at.z - hall.z / 2.0 - 1.0), 12.2, 0.8, &"brick"))
	kit.box(&"paint", Vector3(5.4, 2.4, 2.2), Vector3(-3.6, 1.35, -8.7), Vector3.ZERO, 0.05)
	kit.tube(&"metal", 0.16, 2.4, Vector3(-5.4, 3.6, -8.7), Vector3.UP, -1.0, 8)
	site.smoke.append(Vector3(-5.4, 5.0, -8.7))
	Parts.roof_fan(site, Vector3(-2.6, 2.55, -8.7), 0.7)
	Parts.sandbags(kit, Vector3(-0.6, 0.1, -9.3), Vector3(8.4, 0.1, -9.3), 5)
	Parts.barrels(kit, Vector3(9.6, 0.0, -9.0))
	# Arbeitsplatz unter dem Tarnnetz
	var yard := Vector3(8.6, 0.0, 8.3)
	Parts.camo_net(kit, yard, Vector2(4.4, 1.6), 3.2, 4.1)
	kit.box(&"metal", Vector3(3.6, 0.6, 1.3), yard + Vector3(0.2, 0.9, 0.2), Vector3.ZERO, 0.14)
	kit.box(&"paint", Vector3(1.6, 0.6, 1.1), yard + Vector3(-0.2, 1.5, 0.2), Vector3.ZERO, 0.12)
	for x: float in [-1.2, 1.4]:
		kit.box(&"wood", Vector3(0.4, 0.6, 1.3), yard + Vector3(x, 0.35, 0.2), Vector3.ZERO, 0.03)
	# Drohne, die über der Werkstatt schwebt, solange gearbeitet wird
	var drone := BuildingSite.part()
	drone.box(&"dark", Vector3(0.34, 0.12, 0.34), Vector3.ZERO, Vector3.ZERO, 0.03)
	for i in 4:
		var out := Vector3(cos(i * PI / 2.0 + PI / 4.0), 0.0, sin(i * PI / 2.0 + PI / 4.0)) * 0.42
		drone.pipe(&"dark", 0.03, [Vector3.ZERO, out], 4)
		drone.tube(&"metal", 0.26, 0.015, out + Vector3.UP * 0.08, Vector3.UP, -1.0, 12)
	drone.ball(&"beacon", Vector3.ONE * 0.05, Vector3(0.0, 0.1, 0.0), 6)
	site.shift(drone, Vector3(4.0, 9.9, 6.0), Vector3(4.5, 0.5, 1.2), 9.0, &"busy")
	site.sparks.append_array([yard + Vector3(-1.2, 1.4, 0.8), yard + Vector3(1.6, 1.2, 0.8), Vector3(1.6, 1.1, front - 1.1)])
	kit.box(&"team", Vector3(hall.x * 0.42, 0.3, 0.06), Vector3(7.0, hall.y - 0.25, front + 0.2), Vector3.ZERO, 0.01)
	_crates(kit, Vector3(-13.4, 0.1, 6.0))


## Splitterschutz aus Erde mit niedriger Halle, der Turm ist aus Containern gestapelt.
static func airfield(site: BuildingSite) -> void:
	var kit := site.kit
	Parts.apron(site, &"slab")
	var x := -5.6
	const WIDE := 10.4
	const RISE := 4.6
	var back := -11.2
	var front := -3.0
	kit.side_profile(&"roof", Parts.vault(Vector2(x, 0.1), WIDE / 2.0, RISE, 0.2), front - back - 0.6, (front + back) / 2.0, 0.03)
	kit.side_profile(&"dark", Parts.arc(Vector2(x, 0.1), WIDE / 2.0 - 0.2, RISE - 0.2, 14), 0.1, back + 1.0, 0.01)
	for i in 3:
		kit.box(&"wood", Vector3(1.4, 0.9, 0.9), Vector3(x - 2.6 + i * 2.6, 0.7, back + 1.8), Vector3(0.0, 0.1 * i, 0.0), 0.03)
		kit.box(&"lamp", Vector3(1.5, 0.08, 0.2), Vector3(x - 2.4 + i * 2.4, RISE - 1.1, front - 1.4), Vector3.ZERO, 0.01)
	for i in 5:
		var bow := PackedVector3Array()
		for point in Parts.arc(Vector2(x, 0.1), WIDE / 2.0 + 0.06, RISE + 0.06, 14):
			bow.append(Vector3(point.x, point.y, lerpf(back + 0.6, front - 0.3, i / 4.0)))
		kit.pipe(&"team" if i == 4 else &"metal", 0.09, bow, 6)
	for side: float in [-1.0, 1.0]:
		Parts.mound(kit, Vector3(x + side * 6.6, 0.0, (front + back) / 2.0 + 0.4), Vector3(3.4, 3.3, 10.2))
	Parts.mound(kit, Vector3(x, 0.0, -10.6), Vector3(15.0, 2.8, 2.6))
	for i in 9:
		kit.ball(&"turf", Vector3(0.7, 0.28, 0.6), Vector3(x + (6.6 if i % 2 else -6.6) + sin(i * 2.4) * 0.5, 3.2, -10.6 + i * 0.9), 8)
	Parts.camo_net(kit, Vector3(x, 0.0, -5.4), Vector2(6.8, 3.2), 4.7, 6.2)
	# Turm: zwei Container, obenauf eine Kanzel aus Holz
	var tower := Vector3(9.2, 0.0, -7.6)
	kit.box(&"paint", Vector3(5.8, 2.5, 2.6), tower + Vector3.UP * 1.4, Vector3.ZERO, 0.05)
	kit.box(&"canvas", Vector3(2.6, 2.5, 5.0), tower + Vector3(0.8, 3.95, 0.0), Vector3.ZERO, 0.05)
	for i in 8:
		kit.box(&"paint", Vector3(0.18, 2.2, 0.1), tower + Vector3(-2.6 + i * 0.75, 1.4, 1.32), Vector3.ZERO, 0.02)
	for i in 4:
		kit.box(&"canvas", Vector3(0.18, 2.2, 0.1), tower + Vector3(-0.15 + i * 0.63, 3.95, 2.52), Vector3.ZERO, 0.02)
	var cab := tower + Vector3(0.8, 5.3, 0.6)
	kit.box(&"wood", Vector3(3.6, 0.16, 3.8), cab, Vector3.ZERO, 0.03)
	Parts.sandbags(kit, cab + Vector3(-1.7, 0.1, 1.7), cab + Vector3(1.7, 0.1, 1.7), 3)
	for side: float in [-1.0, 1.0]:
		Parts.sandbags(kit, cab + Vector3(side * 1.65, 0.1, 1.4), cab + Vector3(side * 1.65, 0.1, -1.6), 3)
	kit.box(&"timber", Vector3(2.6, 0.9, 2.6), cab + Vector3.UP * 0.55, Vector3.ZERO, 0.03)
	kit.box(&"glass", Vector3(2.5, 1.1, 2.5), cab + Vector3.UP * 1.5, Vector3.ZERO, 0.02)
	for px: float in [-1.25, 1.25]:
		for pz: float in [-1.25, 0.0, 1.25]:
			kit.box(&"wood", Vector3(0.13, 1.2, 0.13), cab + Vector3(px, 1.5, pz), Vector3.ZERO, 0.02)
	kit.box(&"roof", Vector3(3.4, 0.14, 3.4), cab + Vector3.UP * 2.2, Vector3(0.08, 0.0, 0.0), 0.02)
	kit.box(&"team", Vector3(2.5, 0.24, 0.05), cab + Vector3(0.0, 0.85, 1.33), Vector3.ZERO, 0.01)
	for i in 12:
		kit.box(&"wood", Vector3(0.7, 0.06, 0.1), tower + Vector3(-0.95, 0.5 + i * 0.42, 1.5 + (11 - i) * 0.05), Vector3.ZERO, 0.01)
	_telescope_mast(kit, tower + Vector3(-1.8, 2.6, -0.6), 7.4)
	kit.tube(&"dark", 0.03, 2.4, cab + Vector3(1.0, 3.4, -1.0), Vector3.UP, 0.012, 5)
	# Radar auf einem Anhänger unter der Hand eines kleinen Walls
	var trailer := Vector3(4.4, 0.0, -9.9)
	kit.box(&"paint", Vector3(2.2, 0.5, 3.4), trailer + Vector3.UP * 0.9, Vector3.ZERO, 0.05)
	for side: float in [-1.0, 1.0]:
		for z: float in [-0.9, 0.9]:
			kit.tube(&"rubber", 0.45, 0.34, trailer + Vector3(side * 1.0, 0.5, z), Vector3.RIGHT, -1.0, 14)
	kit.box(&"paint", Vector3(1.6, 1.3, 1.4), trailer + Vector3(0.0, 1.7, -0.8), Vector3.ZERO, 0.06)
	kit.pipe(&"metal", 0.16, [trailer + Vector3(0.0, 1.1, 0.6), trailer + Vector3(0.0, 4.4, 0.6)], 10)
	site.spin(Parts.radar_panel(Vector2(2.6, 1.8), &"canvas"), trailer + Vector3(0.0, 4.6, 0.6), 4.0)
	Parts.sandbags(kit, Vector3(2.8, 0.1, -7.6), Vector3(6.0, 0.1, -7.6), 3)


## Ausweichflugplatz auf einer Straße: Beobachtungsstand auf einem Container, Tarnnetz und Sandsäcke.
static func airbase(site: BuildingSite) -> void:
	var kit := site.kit
	Parts.flight_line(site)
	var tower := Parts.TOWER
	kit.box(&"paint", Vector3(2.0, 2.3, 3.6), tower + Vector3(0.0, 1.35, -0.2), Vector3.ZERO, 0.05)
	for i in 5:
		for side: float in [-1.0, 1.0]:
			kit.box(&"paint", Vector3(0.08, 2.0, 0.2), tower + Vector3(side * 1.02, 1.35, -1.6 + i * 0.7), Vector3.ZERO, 0.02)
	kit.firm = true
	for x: float in [-0.85, 0.85]:
		for z: float in [-1.2, 0.8]:
			kit.box(&"wood", Vector3(0.2, 3.4, 0.2), tower + Vector3(x, 4.1, z), Vector3.ZERO, 0.02)
	kit.firm = false
	for side: float in [-1.0, 1.0]:
		kit.pipe(&"wood", 0.07, [tower + Vector3(side * 0.85, 2.6, -1.2), tower + Vector3(side * 0.85, 5.6, 0.8)], 6)
	kit.box(&"timber", Vector3(3.2, 0.2, 3.2), tower + Vector3(0.0, 5.7, -0.2), Vector3.ZERO, 0.03)
	kit.box(&"timber", Vector3(2.9, 1.0, 2.9), tower + Vector3(0.0, 6.3, -0.2), Vector3.ZERO, 0.03)
	kit.box(&"glass", Vector3(2.8, 0.9, 2.8), tower + Vector3(0.0, 7.2, -0.2), Vector3.ZERO, 0.02)
	for x: float in [-1.4, 1.4]:
		for z: float in [-1.4, 1.4]:
			kit.box(&"wood", Vector3(0.16, 1.2, 0.16), tower + Vector3(x, 7.2, z - 0.2), Vector3.ZERO, 0.02)
	kit.box(&"roof", Vector3(3.6, 0.16, 3.6), tower + Vector3(0.0, 7.8, -0.2), Vector3(0.0, 0.0, 0.06), 0.03)
	kit.box(&"team", Vector3(2.92, 0.24, 0.05), tower + Vector3(0.0, 6.6, 1.27), Vector3.ZERO, 0.01)
	# Tarnnetz über dem Dach
	var net: Array[PackedVector3Array] = []
	for i in 7:
		var row := PackedVector3Array()
		for j in 7:
			var share := Vector2(i - 3, j - 3) / 3.0
			row.append(tower + Vector3(share.x * 2.5, 8.35 - share.length_squared() * 0.55 + 0.12 * ((i + j) % 2), share.y * 1.75 - 0.1))
		net.append(row)
	kit.sheet(&"net", net)
	_telescope_mast(kit, tower + Vector3(0.0, 2.5, -1.6), 6.6, 0.9)
	for side: float in [-1.0, 1.0]:
		Parts.sandbags(kit, Vector3(side * 13.6, 0.0, -11.0), Vector3(side * 13.6, 0.0, -5.0), 2)
		Parts.sandbags(kit, Vector3(side * 13.6, 0.0, 5.6), Vector3(side * 13.6, 0.0, 11.0), 2)
		for i in 3:
			kit.tube(&"rubber", 0.42, 0.24, Vector3(side * 8.0, 0.33 + i * 0.24, 4.6 + (i % 2) * 0.05), Vector3.UP, -1.0, 14)


## Viele kleine Gasmotoren in Containern statt eines großen Ziels, dazwischen Betonwände. Die
## Transformatoren stehen in Drahtkörben unter einem Netz.
static func power_plant(site: BuildingSite) -> void:
	var kit := site.kit
	for i in 4:
		var at := Vector3(-7.1 + i * 4.5, 0.0, -4.6)
		kit.box(&"concrete", Vector3(3.0, 0.3, 7.4), at + Vector3.UP * 0.25, Vector3.ZERO, 0.04)
		kit.box([&"canvas", &"steel", &"canvas", &"paint"][i], Vector3(2.5, 2.7, 6.6), at + Vector3.UP * 1.75, Vector3.ZERO, 0.05)
		for j in 8:
			for side: float in [-1.0, 1.0]:
				kit.box(&"metal", Vector3(0.08, 2.3, 0.14), at + Vector3(side * 1.27, 1.75, -2.9 + j * 0.83), Vector3.ZERO, 0.02)
		kit.box(&"dark", Vector3(1.9, 1.6, 0.05), at + Vector3(0.0, 1.8, 3.32), Vector3.ZERO, 0.01)
		for j in 6:
			kit.box(&"steel", Vector3(2.0, 0.05, 0.16), at + Vector3(0.0, 1.15 + j * 0.26, 3.36), Vector3(0.5, 0.0, 0.0), 0.01)
		kit.box(&"team", Vector3(2.3, 0.26, 0.05), at + Vector3(0.0, 2.9, 3.33), Vector3.ZERO, 0.01)
		Parts.roof_fan(site, at + Vector3(0.0, 3.1, 1.6), 0.85)
		kit.tube(&"steel", 0.42, 1.8, at + Vector3(0.0, 3.6, -0.6), Vector3.BACK, -1.0, 14)
		site.smoke.append(Parts.chimney(kit, at + Vector3(0.0, 3.4, -1.8), 3.6 + (i % 2) * 0.8, 0.26, &"metal"))
		if i < 3:
			Parts.t_walls(kit, at + Vector3(2.25, 0.0, -4.4), at + Vector3(2.25, 0.0, 4.0), 3.0)
	Parts.barrier(kit, Vector3(-9.6, 0.0, -9.3), Vector3(9.6, 0.0, -9.3))
	Parts.barrier(kit, Vector3(-9.6, 1.3, -9.3), Vector3(9.6, 1.3, -9.3))
	Parts.solar_field(kit, Vector3(0.0, 0.1, 1.7), 8, 1, 0.8, 0.5)
	Parts.substation(kit)
	# Schutz vor Splittern und Drohnen
	for side: float in [-1.0, 1.0]:
		Parts.barrier(kit, Vector3(side * 9.2, 0.0, 3.6), Vector3(side * 9.2, 0.0, 9.6))
		Parts.barrier(kit, Vector3(side * 9.2, 1.3, 3.6), Vector3(side * 9.2, 1.3, 9.6))
		Parts.barrier(kit, Vector3(side * 8.4, 0.0, 9.3), Vector3(side * 2.4, 0.0, 9.3))
	Parts.camo_net(kit, Vector3(0.0, 0.0, 6.2), Vector2(8.2, 2.6), 4.4, 5.6)
