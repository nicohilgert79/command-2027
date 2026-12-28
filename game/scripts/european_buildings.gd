# SPDX-License-Identifier: GPL-3.0-or-later
class_name EuropeanBuildings
extends RefCounted
## Gebäude Europas: heutige Architektur mit Glas, Holz und begrünten Dächern, Strom kommt aus Wind,
## Sonne und Biogas. Jede Funktion heißt wie das Gebäude in den Spieldaten.

const Parts := preload("res://scripts/building_parts.gd")


## Verglastes Lagezentrum, das über die Halle hinausragt.
static func headquarters(site: BuildingSite) -> void:
	var kit := site.kit
	var hall := Vector3(16.6, 4.7, 12.8)
	var at := Vector3(0.0, 0.0, 0.4)
	var front := at.z + hall.z / 2.0
	Parts.hall(kit, at, hall, &"wall", &"roof")
	Parts.flat_roof(kit, Vector3(0.0, hall.y, at.z), Vector2(hall.x, hall.z))
	_glass_front(kit, Vector3(-5.6, 2.35, front), Vector2(5.0, 2.7), 5)
	# Holzlamellen auf der anderen Seite des Tors
	for i in 15:
		kit.box(&"timber", Vector3(0.16, 3.6, 0.2), Vector3(3.3 + i * 0.34, 2.3, front + 0.12), Vector3.ZERO, 0.02)
	# Zwei Geschosse aus Glas, versetzt übereinander
	_storey(kit, Vector3(-1.9, hall.y + 0.2, 1.5), Vector3(11.4, 3.1, 8.4))
	_storey(kit, Vector3(-3.6, hall.y + 3.4, -0.4), Vector3(7.4, 2.8, 6.0))
	kit.box(&"turf", Vector3(6.6, 0.22, 5.2), Vector3(-3.6, hall.y + 6.5, -0.4), Vector3.ZERO, 0.05)
	kit.box(&"turf", Vector3(3.0, 0.22, 7.4), Vector3(2.0, hall.y + 3.6, 1.5), Vector3.ZERO, 0.05)
	Parts.solar_field(kit, Vector3(6.3, hall.y + 0.1, 0.6), 1, 4, 0.55, 0.35)
	Parts.air_unit(kit, Vector3(5.6, hall.y + 0.1, -4.6))
	Parts.dish(kit, Vector3(-7.0, hall.y + 0.2, -4.4), Vector3(-0.2, 0.8, 0.9), 1.15)
	# Schlanker Mast mit Radar
	var mast := Vector3(2.7, hall.y, -4.4)
	kit.firm = true
	kit.tube(&"white", 0.42, 6.2, mast + Vector3.UP * 3.1, Vector3.UP, 0.26, 16)
	kit.firm = false
	for y: float in [3.6, 5.0]:
		kit.tube(&"steel", 0.85, 0.12, mast + Vector3.UP * y, Vector3.UP, -1.0, 16)
		for i in 5:
			var out := Vector3(cos(i * TAU / 5.0), 0.0, sin(i * TAU / 5.0)) * 0.75
			kit.box(&"white", Vector3(0.18, 0.8, 0.18), mast + out + Vector3.UP * (y + 0.4), Vector3.ZERO, 0.02)
	site.spin(_bar_radar(3.2), mast + Vector3.UP * 6.3, 3.2)
	# Vorplatz mit Hecken, Pollern und drei Fahnen
	for i in 4:
		_hedge(kit, Vector3(-8.0 + i * 1.5, 0.0, 9.0), Vector3(1.4, 0.9, 0.8))
	_hedge(kit, Vector3(6.4, 0.0, 9.0), Vector3(4.6, 0.8, 0.8))
	for side: float in [-1.0, 1.0]:
		for i in 3:
			kit.tube(&"steel", 0.12, 0.9, Vector3(side * (3.0 + i * 0.7), 0.55, 9.2), Vector3.UP, -1.0, 10)
	site.flag(Vector3(-8.9, 0.0, 7.9), 9.4, Vector2(2.7, 1.8))
	site.flag(Vector3(-6.3, 0.0, 7.9), 9.4, Vector2(2.1, 1.4), false)


## Geschoss mit Glasfront ringsum, dünnen Decken und Sonnenschutz.
static func _storey(kit: MeshKit, at: Vector3, size: Vector3) -> void:
	kit.box(&"glass", Vector3(size.x - 0.5, size.y - 0.4, size.z - 0.5), at + Vector3.UP * size.y / 2.0, Vector3.ZERO, 0.02)
	for y: float in [0.12, size.y - 0.1]:
		kit.box(&"white", Vector3(size.x, 0.26, size.z), at + Vector3.UP * y, Vector3.ZERO, 0.05)
	var bays := int(size.x / 1.3)
	for i in bays + 1:
		var x := (i / float(bays) - 0.5) * (size.x - 0.6)
		for side: float in [-1.0, 1.0]:
			kit.box(&"white", Vector3(0.08, size.y - 0.3, 0.34), at + Vector3(x, size.y / 2.0, side * (size.z / 2.0 - 0.14)), Vector3.ZERO, 0.01)
	var deep := int(size.z / 1.6)
	for i in deep + 1:
		var z := (i / float(deep) - 0.5) * (size.z - 0.6)
		for side: float in [-1.0, 1.0]:
			kit.box(&"white", Vector3(0.34, size.y - 0.3, 0.08), at + Vector3(side * (size.x / 2.0 - 0.14), size.y / 2.0, z), Vector3.ZERO, 0.01)
	kit.box(&"team", Vector3(size.x * 0.99, 0.16, 0.05), at + Vector3(0.0, size.y - 0.1, size.z / 2.0 + 0.02), Vector3.ZERO, 0.01)


static func _glass_front(kit: MeshKit, at: Vector3, size: Vector2, bays: int) -> void:
	kit.box(&"glass", Vector3(size.x, size.y, 0.06), at + Vector3.BACK * 0.02, Vector3.ZERO, 0.01)
	for i in bays + 1:
		kit.box(&"steel", Vector3(0.08, size.y + 0.1, 0.14), at + Vector3(size.x * (i / float(bays) - 0.5), 0.0, 0.05), Vector3.ZERO, 0.01)
	for y: float in [-0.5, 0.0, 0.5]:
		kit.box(&"steel", Vector3(size.x + 0.1, 0.08, 0.14), at + Vector3(0.0, size.y * y, 0.05), Vector3.ZERO, 0.01)


static func _hedge(kit: MeshKit, at: Vector3, size: Vector3) -> void:
	kit.box(&"concrete", Vector3(size.x + 0.2, 0.35, size.z + 0.2), at + Vector3.UP * 0.3, Vector3.ZERO, 0.04)
	kit.box(&"turf", size, at + Vector3.UP * (0.35 + size.y / 2.0), Vector3.ZERO, 0.24)


## Schmaler weißer Radarbalken.
static func _bar_radar(span: float) -> MeshKit:
	var piece := BuildingSite.part()
	piece.tube(&"steel", 0.26, 0.4, Vector3.UP * 0.1, Vector3.UP, 0.2, 14)
	piece.box(&"white", Vector3(span, 0.42, 0.5), Vector3.UP * 0.5, Vector3.ZERO, 0.12)
	piece.box(&"crimson", Vector3(span * 0.98, 0.08, 0.02), Vector3(0.0, 0.5, 0.26), Vector3.ZERO, 0.005)
	return piece


## Zweigeschossige Unterkünfte, unten Putz und oben Holz, auf dem Dach Gras und Solarmodule.
static func barracks(site: BuildingSite) -> void:
	var kit := site.kit
	var size := site.size
	Parts.barracks_yard(site, &"wall")
	for side: float in [-1.0, 1.0]:
		var x := side * 6.3
		var middle := -0.8
		var front := middle + 8.2
		kit.box(&"plaster", Vector3(5.8, 2.7, 16.0), Vector3(x, 1.4, middle), Vector3.ZERO, 0.04)
		kit.box(&"roof", Vector3(5.9, 0.5, 16.1), Vector3(x, 0.35, middle), Vector3.ZERO, 0.03)
		kit.box(&"timber", Vector3(6.4, 2.7, 16.4), Vector3(x, 4.1, middle), Vector3.ZERO, 0.04)
		kit.box(&"roof", Vector3(6.6, 0.24, 16.6), Vector3(x, 5.5, middle), Vector3.ZERO, 0.04)
		kit.box(&"turf", Vector3(6.0, 0.2, 16.0), Vector3(x, 5.62, middle), Vector3.ZERO, 0.05)
		Parts.solar_field(kit, Vector3(x, 5.6, middle - 2.6), 2, 3, 0.5, 0.4)
		kit.box(&"team", Vector3(6.2, 0.22, 0.05), Vector3(x, 5.3, front + 0.03), Vector3.ZERO, 0.01)
		# Hohe Fenster nach vorne und zum Platz
		Parts.window_row(kit, Vector3(x - 1.8, 1.6, front - 0.17), Vector3(x + 1.8, 1.6, front - 0.17), 3, 0.0, Vector2(1.0, 1.4), &"roof")
		Parts.window_row(kit, Vector3(x - 1.9, 4.1, front + 0.03), Vector3(x + 1.9, 4.1, front + 0.03), 3, 0.0, Vector2(0.9, 1.6), &"roof")
		var turn := -side * PI / 2.0
		for y: float in [1.6, 4.1]:
			var wall := x - side * (2.93 if y < 3.0 else 3.23)
			Parts.window_row(kit, Vector3(wall, y, middle - 1.4), Vector3(wall, y, middle + 6.6), 5, turn, Vector2(0.9, 1.4), &"roof")
			Parts.window_row(kit, Vector3(x + side * (2.93 if y < 3.0 else 3.23), y, middle - 6.6), Vector3(x + side * (2.93 if y < 3.0 else 3.23), y, middle + 6.6), 6, -turn, Vector2(0.9, 1.4), &"roof")
		# Lichtkuppeln und Lüftung
		for i in 2:
			kit.box(&"glass", Vector3(1.3, 0.3, 1.3), Vector3(x + (i - 0.5) * 2.6, 5.85, middle + 3.6), Vector3.ZERO, 0.08)
		Parts.air_unit(kit, Vector3(x, 5.65, middle + 6.0), Vector3(1.6, 0.8, 1.1))
		# Fahrräder unter einem Glasdach
		_hedge(kit, Vector3(side * 6.4, 0.0, 9.1), Vector3(5.4, 0.7, 0.7))
	kit.box(&"stripe", Vector3(0.25, 1.0, 0.25), Vector3(-2.6, 0.65, size.y * 0.45))
	kit.box(&"stripe", Vector3(0.25, 1.0, 0.25), Vector3(2.6, 0.65, size.y * 0.45))


## Flache Halle mit Lichtkuppeln, Solardach und gläsernem Treppenturm. Vor dem Tor schweißt ein
## Roboter.
static func vehicle_factory(site: BuildingSite) -> void:
	var kit := site.kit
	var hall := Vector3(24.6, 6.4, 14.6)
	var at := Vector3(0.0, 0.0, 0.2)
	var front := at.z + hall.z / 2.0
	Parts.hall(kit, at, hall, &"roof", &"concrete")
	Parts.flat_roof(kit, Vector3(0.0, hall.y, at.z), Vector2(hall.x, hall.z))
	# Weißes Band rings um die Halle
	kit.box(&"white", Vector3(hall.x + 0.24, 1.5, 0.12), Vector3(0.0, hall.y - 1.2, front + 0.06), Vector3.ZERO, 0.02)
	for side: float in [-1.0, 1.0]:
		kit.box(&"white", Vector3(0.12, 1.5, hall.z + 0.1), Vector3(side * (hall.x / 2.0 + 0.06), hall.y - 1.2, at.z), Vector3.ZERO, 0.02)
	kit.box(&"team", Vector3(hall.x * 0.98, 0.34, 0.05), Vector3(0.0, hall.y - 0.75, front + 0.14), Vector3.ZERO, 0.01)
	_glass_front(kit, Vector3(-7.4, 2.4, front), Vector2(7.6, 2.4), 7)
	_glass_front(kit, Vector3(5.2, 2.4, front), Vector2(3.4, 2.4), 3)
	# Lichtkuppeln aus Glas quer über das Dach
	for i in 4:
		var x := -9.4 + i * 3.7
		kit.side_profile(&"glass", Parts.arc(Vector2(x, hall.y + 0.3), 0.95, 1.0, 8), 11.6, at.z, 0.02)
		for j in 6:
			var bow := PackedVector3Array()
			for point in Parts.arc(Vector2(x, hall.y + 0.3), 0.99, 1.04, 8):
				bow.append(Vector3(point.x, point.y, at.z - 5.8 + j * 2.32))
			kit.pipe(&"white", 0.05, bow, 5)
	Parts.solar_field(kit, Vector3(6.2, hall.y + 0.1, at.z - 1.2), 2, 4, 0.55, 0.35)
	for i in 2:
		Parts.roof_fan(site, Vector3(10.4, hall.y + 0.1, at.z - 4.6 + i * 2.6), 0.85)
	# Treppenturm
	var stairs := Vector3(10.0, 0.0, front - 1.6)
	kit.box(&"glass", Vector3(3.8, 8.6, 3.8), stairs + Vector3.UP * 4.4, Vector3.ZERO, 0.02)
	for x: float in [-1.0, 0.0, 1.0]:
		for z: float in [-1.0, 0.0, 1.0]:
			if x != 0.0 or z != 0.0:
				kit.box(&"white", Vector3(0.16, 8.7, 0.16), stairs + Vector3(x * 1.9, 4.4, z * 1.9), Vector3.ZERO, 0.02)
	for i in 5:
		kit.box(&"white", Vector3(4.0, 0.16, 4.0), stairs + Vector3.UP * (0.6 + i * 2.05), Vector3.ZERO, 0.03)
	kit.box(&"white", Vector3(4.3, 0.24, 4.3), stairs + Vector3.UP * 8.8, Vector3.ZERO, 0.04)
	# Edelstahlkamine und Druckluftbehälter
	for i in 2:
		site.smoke.append(Parts.chimney(kit, Vector3(-9.6 + i * 1.7, 0.0, at.z - hall.z / 2.0 - 0.9), 10.6, 0.4, &"steel"))
	for i in 3:
		var tank := Vector3(-4.4 + i * 2.2, 0.0, -8.6)
		kit.tube(&"white", 0.85, 3.4, tank + Vector3.UP * 2.0, Vector3.UP, -1.0, 20)
		kit.ball(&"white", Vector3(0.85, 0.4, 0.85), tank + Vector3.UP * 3.7, 16)
		kit.pipe(&"steel", 0.07, [tank + Vector3(0.0, 0.8, 0.85), tank + Vector3(0.0, 0.8, 1.7)], 6)
	Parts.wall_run(site, Vector3(4.0, 0.0, -9.2), Vector3(13.4, 0.0, -9.2))
	# Roboter hinter einem Schutzgitter
	var cell := Vector3(-9.4, 0.0, 8.9)
	kit.box(&"concrete", Vector3(1.1, 0.5, 1.1), cell + Vector3.UP * 0.3, Vector3.ZERO, 0.04)
	kit.box(&"steel", Vector3(3.0, 0.16, 1.2), cell + Vector3(2.7, 0.85, 0.0), Vector3.ZERO, 0.02)
	kit.box(&"metal", Vector3(2.4, 0.6, 1.0), cell + Vector3(2.7, 1.2, 0.0), Vector3.ZERO, 0.14)
	for x: float in [1.5, 3.9]:
		kit.box(&"metal", Vector3(0.16, 0.8, 1.0), cell + Vector3(x, 0.45, 0.0))
	for x: float in [-1.4, 0.6, 2.6, 4.6]:
		kit.tube(&"stripe", 0.05, 1.3, cell + Vector3(x, 0.75, 0.95), Vector3.UP, -1.0, 6)
	for y: float in [0.7, 1.35]:
		kit.pipe(&"stripe", 0.03, [cell + Vector3(-1.4, y, 0.95), cell + Vector3(4.6, y, 0.95)], 5)
	site.sway(_robot(), cell + Vector3.UP * 0.55, 0.4, 3.4, Vector3.UP, &"busy")
	site.sparks.append_array([cell + Vector3(2.2, 1.6, 0.1), cell + Vector3(2.8, 1.6, -0.2), Vector3(1.6, 1.2, front - 1.0)])


## Orange Roboterarm, sein Werkzeug zeigt nach +x.
static func _robot() -> MeshKit:
	var piece := BuildingSite.part()
	piece.tube(&"stripe", 0.42, 0.5, Vector3.UP * 0.25, Vector3.UP, 0.34, 14)
	piece.pipe(&"stripe", 0.2, [Vector3(0.0, 0.5, 0.0), Vector3(-0.3, 1.9, 0.0)], 10)
	piece.ball(&"metal", Vector3.ONE * 0.3, Vector3(-0.3, 1.95, 0.0), 10)
	piece.pipe(&"stripe", 0.15, [Vector3(-0.3, 1.95, 0.0), Vector3(1.5, 2.1, 0.0)], 10)
	piece.ball(&"metal", Vector3.ONE * 0.2, Vector3(1.5, 2.1, 0.0), 10)
	piece.pipe(&"dark", 0.07, [Vector3(1.5, 2.1, 0.0), Vector3(2.1, 1.3, 0.0)], 8)
	piece.pipe(&"rubber", 0.05, [Vector3(-0.6, 0.4, 0.2), Vector3(-0.8, 1.6, 0.25), Vector3(0.2, 2.5, 0.2), Vector3(1.5, 2.3, 0.1)], 5)
	return piece


## Halle mit flachem Linsendach und verglasten Toren, der Turm steht auf einem schlanken Schaft.
static func airfield(site: BuildingSite) -> void:
	var kit := site.kit
	var size := site.size
	Parts.apron(site)
	var hall := Vector3(14.0, 4.8, 8.6)
	var x := -5.6
	var z := -size.y / 2.0 + hall.z / 2.0 + 0.7
	var front := z + hall.z / 2.0
	for side: float in [-1.0, 1.0]:
		kit.box(&"white", Vector3(0.35, hall.y, hall.z), Vector3(x + side * hall.x / 2.0, hall.y / 2.0, z), Vector3.ZERO, 0.04)
	kit.box(&"white", Vector3(hall.x, hall.y, 0.35), Vector3(x, hall.y / 2.0, z - hall.z / 2.0), Vector3.ZERO, 0.04)
	kit.box(&"dark", Vector3(hall.x - 0.6, hall.y - 0.4, 0.05), Vector3(x, hall.y / 2.0, z - hall.z / 2.0 + 0.3))
	kit.side_profile(&"roof", Parts.arc(Vector2(x, hall.y), hall.x / 2.0 + 0.7, 1.7, 16), hall.z + 1.6, z + 0.3, 0.06)
	kit.box(&"team", Vector3(hall.x + 1.2, 0.3, 0.08), Vector3(x, hall.y + 0.02, front + 1.12), Vector3.ZERO, 0.01)
	# Schiebetore, in der Mitte offen
	for side: float in [-1.0, 1.0]:
		_glass_front(kit, Vector3(x + side * 5.1, 2.4, front - 0.1), Vector2(3.6, 4.2), 3)
	for i in 3:
		kit.box(&"glass", Vector3(2.4, 0.08, 5.2), Vector3(x + (i - 1) * 3.6, hall.y + 1.62 - absf(i - 1.0) * 0.45, z), Vector3(0.0, 0.0, -(i - 1) * 0.24), 0.01)
	for i in 3:
		kit.box(&"lamp", Vector3(2.0, 0.08, 0.2), Vector3(x + (i - 1) * 3.0, hall.y - 0.25, front - 1.6), Vector3.ZERO, 0.01)
		kit.box(&"steel", Vector3(0.9, 1.0, 0.6), Vector3(x + (i - 1) * 2.6, 0.7, z - hall.z / 2.0 + 0.9), Vector3.ZERO, 0.03)
	# Turm
	var tower := Vector3(9.4, 0.0, -7.4)
	kit.box(&"wall", Vector3(5.0, 2.9, 5.0), tower + Vector3.UP * 1.5, Vector3.ZERO, 0.05)
	kit.box(&"turf", Vector3(4.8, 0.24, 4.8), tower + Vector3.UP * 3.0, Vector3.ZERO, 0.05)
	_glass_front(kit, tower + Vector3(0.0, 1.5, 2.5), Vector2(3.8, 1.7), 4)
	kit.firm = true
	kit.tube(&"white", 1.15, 6.2, tower + Vector3.UP * 5.9, Vector3.UP, 0.85, 24)
	kit.tube(&"white", 0.85, 1.0, tower + Vector3.UP * 9.4, Vector3.UP, 2.0, 24)
	kit.firm = false
	kit.tube(&"steel", 2.5, 0.14, tower + Vector3.UP * 9.95, Vector3.UP, -1.0, 24)
	kit.tube(&"glass", 1.8, 1.5, tower + Vector3.UP * 10.75, Vector3.UP, 2.15, 12)
	for i in 12:
		var out := Vector3(cos(i * TAU / 12.0), 0.0, sin(i * TAU / 12.0))
		kit.pipe(&"white", 0.05, [tower + out * 1.83 + Vector3.UP * 10.0, tower + out * 2.18 + Vector3.UP * 11.5], 5)
		kit.tube(&"steel", 0.025, 0.7, tower + out * 2.42 + Vector3.UP * 10.35, Vector3.UP, -1.0, 5)
	kit.tube(&"white", 2.5, 0.28, tower + Vector3.UP * 11.6, Vector3.UP, 2.2, 24)
	for i in 4:
		kit.box(&"glass", Vector3(0.05, 0.5, 0.5), tower + Vector3(1.0 - i * 0.03, 4.4 + i * 1.3, 0.0), Vector3.ZERO, 0.005)
	kit.tube(&"metal", 0.05, 2.2, tower + Vector3(0.8, 12.8, 0.0), Vector3.UP, 0.02, 6)
	kit.ball(&"beacon", Vector3.ONE * 0.12, tower + Vector3(0.8, 13.9, 0.0), 8)
	kit.tube(&"steel", 0.16, 0.6, tower + Vector3(-0.4, 12.0, 0.0), Vector3.UP, -1.0, 10)
	site.spin(_bar_radar(2.8), tower + Vector3(-0.4, 12.3, 0.0), 2.6)
	# Wetterstation und Hecke
	_hedge(kit, Vector3(4.4, 0.0, -11.2), Vector3(4.0, 0.8, 0.8))


## Fliegerhorst: schlanker weißer Turm mit runder Kanzel und Grün zwischen den Bahnen.
static func airbase(site: BuildingSite) -> void:
	var kit := site.kit
	Parts.flight_line(site)
	for side: float in [-1.0, 1.0]:
		kit.box(&"turf", Vector3(1.0, 0.14, 7.0), Vector3(side * 8.0, 0.18, 1.2), Vector3.ZERO, 0.04)
		kit.box(&"white", Vector3(0.12, 0.2, 7.2), Vector3(side * 8.54, 0.2, 1.2), Vector3.ZERO, 0.01)
		kit.box(&"white", Vector3(0.12, 0.2, 7.2), Vector3(side * 7.46, 0.2, 1.2), Vector3.ZERO, 0.01)
	var tower := Parts.TOWER
	kit.firm = true
	kit.tube(&"concrete", 1.1, 0.5, tower + Vector3.UP * 0.3, Vector3.UP, -1.0, 24)
	kit.tube(&"white", 0.95, 6.2, tower + Vector3.UP * 3.6, Vector3.UP, 0.78, 24)
	kit.tube(&"white", 0.78, 1.0, tower + Vector3.UP * 7.2, Vector3.UP, 1.9, 24)
	kit.firm = false
	for i in 4:
		kit.box(&"glass", Vector3(0.5, 0.6, 0.05), tower + Vector3(0.0, 2.0 + i * 1.3, 0.92 - i * 0.035), Vector3.ZERO, 0.005)
	kit.box(&"dark", Vector3(0.8, 1.7, 0.06), tower + Vector3(0.0, 1.0, 0.95), Vector3.ZERO, 0.01)
	kit.tube(&"team", 0.86, 0.5, tower + Vector3.UP * 6.2, Vector3.UP, -1.0, 24)
	kit.tube(&"steel", 2.3, 0.14, tower + Vector3.UP * 7.75, Vector3.UP, -1.0, 24)
	kit.tube(&"glass", 1.7, 1.4, tower + Vector3.UP * 8.5, Vector3.UP, 2.0, 12)
	for i in 12:
		var out := Vector3(cos(i * TAU / 12.0), 0.0, sin(i * TAU / 12.0))
		kit.pipe(&"white", 0.05, [tower + out * 1.73 + Vector3.UP * 7.8, tower + out * 2.04 + Vector3.UP * 9.2], 5)
	kit.tube(&"white", 2.35, 0.26, tower + Vector3.UP * 9.3, Vector3.UP, 2.05, 24)
	kit.tube(&"metal", 0.05, 2.0, tower + Vector3(0.8, 10.4, 0.0), Vector3.UP, 0.02, 6)
	kit.ball(&"beacon", Vector3.ONE * 0.12, tower + Vector3(0.8, 11.4, 0.0), 8)
	kit.tube(&"steel", 0.16, 0.5, tower + Vector3(-0.4, 9.65, 0.0), Vector3.UP, -1.0, 10)
	site.spin(_bar_radar(2.6), tower + Vector3(-0.4, 9.9, 0.0), 2.6)


## Windrad, zwei Gasspeicher und Solarfelder, dazu ein kleines Blockheizkraftwerk.
static func power_plant(site: BuildingSite) -> void:
	var kit := site.kit
	var mill := Vector3(-6.4, 0.0, -6.6)
	const HUB := 12.6
	kit.tube(&"concrete", 1.3, 0.5, mill + Vector3.UP * 0.3, Vector3.UP, -1.0, 20)
	kit.firm = true
	kit.tube(&"white", 0.62, HUB, mill + Vector3.UP * HUB / 2.0, Vector3.UP, 0.36, 20)
	kit.box(&"white", Vector3(0.95, 1.0, 2.3), mill + Vector3(0.0, HUB + 0.2, 0.0), Vector3.ZERO, 0.2)
	kit.ball(&"beacon", Vector3.ONE * 0.13, mill + Vector3(0.0, HUB + 0.8, -0.7), 8)
	kit.firm = false
	site.spin(_rotor(5.2), mill + Vector3(0.0, HUB + 0.2, 1.35), 5.5, Vector3.FORWARD, &"built")
	# Gärbehälter mit Folienhauben
	for i in 2:
		var tank := Vector3(0.6, 0.0, -6.4) if i == 0 else Vector3(-4.0, 0.0, -0.6)
		var wide := 3.1 if i == 0 else 2.5
		kit.tube(&"wall", wide, 2.4, tank + Vector3.UP * 1.3, Vector3.UP, -1.0, 28)
		for j in 14:
			var out := Vector3(cos(j * TAU / 14.0), 0.0, sin(j * TAU / 14.0)) * (wide + 0.04)
			kit.box(&"steel", Vector3(0.12, 2.4, 0.12), tank + out + Vector3.UP * 1.3, Vector3(0.0, -j * TAU / 14.0, 0.0), 0.01)
		kit.ball(&"canvas", Vector3(wide * 0.98, wide * 0.62, wide * 0.98), tank + Vector3.UP * 2.5, 24)
		kit.tube(&"steel", wide + 0.12, 0.16, tank + Vector3.UP * 2.5, Vector3.UP, -1.0, 28)
		kit.tube(&"team", wide + 0.05, 0.26, tank + Vector3.UP * 1.9, Vector3.UP, -1.0, 28)
		kit.pipe(&"stripe", 0.12, [tank + Vector3(wide, 0.9, 0.0), tank + Vector3(wide + 0.8, 0.9, 0.0), Vector3(5.0, 0.9, tank.z)], 8)
	# Blockheizkraftwerk
	var house := Vector3(7.0, 0.0, -5.4)
	kit.box(&"timber", Vector3(4.4, 3.6, 7.0), house + Vector3.UP * 1.9, Vector3.ZERO, 0.05)
	kit.box(&"concrete", Vector3(4.6, 0.6, 7.2), house + Vector3.UP * 0.35, Vector3.ZERO, 0.04)
	Parts.flat_roof(kit, house + Vector3.UP * 3.7, Vector2(4.4, 7.0))
	kit.box(&"dark", Vector3(3.2, 1.8, 0.05), house + Vector3(0.0, 1.6, 3.52), Vector3.ZERO, 0.01)
	for i in 7:
		kit.box(&"steel", Vector3(3.3, 0.06, 0.16), house + Vector3(0.0, 0.85 + i * 0.25, 3.56), Vector3(0.5, 0.0, 0.0), 0.01)
	Parts.roof_fan(site, house + Vector3(-0.8, 3.75, 1.6), 0.85)
	Parts.roof_fan(site, house + Vector3(-0.8, 3.75, -0.6), 0.85)
	site.smoke.append(Parts.chimney(kit, house + Vector3(1.2, 3.6, -2.4), 5.0, 0.42, &"steel"))
	Parts.solar_field(kit, Vector3(3.6, 0.1, 1.9), 4, 1, 1.0, 0.55)
	Parts.substation(kit)
	Parts.wall_run(site, Vector3(-9.6, 0.0, 9.4), Vector3(-3.0, 0.0, 9.4))
	Parts.wall_run(site, Vector3(3.0, 0.0, 9.4), Vector3(9.6, 0.0, 9.4))


## Drei Flügel mit Nabe, dreht sich um z.
static func _rotor(reach: float) -> MeshKit:
	var piece := BuildingSite.part()
	piece.ball(&"white", Vector3(0.45, 0.45, 0.6), Vector3.ZERO, 14)
	for i in 3:
		piece.place(Transform3D(Basis(Vector3.BACK, i * TAU / 3.0), Vector3.ZERO))
		piece.tube(&"white", 0.17, 0.6, Vector3(0.0, 0.5, 0.0), Vector3.UP, 0.14, 10)
		piece.wing(&"white", [Vector3(-0.12, 0.6, 0.0), Vector3(0.42, 1.2, 0.05), Vector3(0.1, reach, 0.0), Vector3(-0.05, reach, 0.0)], 0.07)
		piece.box(&"crimson", Vector3(0.24, 0.5, 0.09), Vector3(0.05, reach * 0.9, 0.0), Vector3.ZERO, 0.02)
	piece.place()
	return piece
