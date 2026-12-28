# SPDX-License-Identifier: GPL-3.0-or-later
class_name AmericanBuildings
extends RefCounted
## Gebäude der USA: ein Feldlager aus Fertighallen, Containern und klimatisierten Zelten, ringsum
## gefüllte Drahtkörbe. Jede Funktion heißt wie das Gebäude in den Spieldaten.

const Parts := preload("res://scripts/building_parts.gd")


## Lagezentrum aus Containern auf einer Fertighalle, daneben die große Antennenkuppel.
static func headquarters(site: BuildingSite) -> void:
	var kit := site.kit
	var size := site.size
	var hall := Vector3(15.4, 4.9, 12.4)
	var at := Vector3(0.0, 0.0, 0.2)
	var front := at.z + hall.z / 2.0
	Parts.hall(kit, at, hall)
	kit.box(&"roof", Vector3(hall.x + 0.5, 0.24, hall.z + 0.5), Vector3(0.0, hall.y + 0.08, at.z), Vector3.ZERO, 0.04)
	for side: float in [-1.0, 1.0]:
		Parts.window_row(kit, Vector3(side * 4.1, 2.6, front + 0.03), Vector3(side * 6.7, 2.6, front + 0.03), 2)
		Parts.barrier(kit, Vector3(side * 9.2, 0.0, -9.6), Vector3(side * 9.2, 0.0, 9.6))
		Parts.barrier(kit, Vector3(side * 9.6, 0.0, 9.2), Vector3(side * 5.4, 0.0, 9.2))
	Parts.barrier(kit, Vector3(-8.6, 0.0, -9.2), Vector3(8.6, 0.0, -9.2))
	Parts.barrier(kit, Vector3(-9.6, 1.3, -9.2), Vector3(-5.0, 1.3, -9.2))
	# Drei Gefechtsstände in Containern, dazwischen ein Laufsteg
	for i in 3:
		_shelter(kit, Vector3(-5.6 + i * 3.15, hall.y + 0.2, -1.5), i)
	kit.box(&"metal", Vector3(9.6, 0.1, 1.2), Vector3(-2.45, hall.y + 0.32, 1.7))
	for x: float in [-7.2, -4.0, -0.9, 2.3]:
		kit.tube(&"stripe", 0.03, 1.0, Vector3(x, hall.y + 0.8, 2.25), Vector3.UP, -1.0, 6)
	kit.pipe(&"stripe", 0.03, [Vector3(-7.2, hall.y + 1.3, 2.25), Vector3(2.3, hall.y + 1.3, 2.25)], 5)
	Parts.radome(kit, Vector3(5.3, hall.y + 0.2, -2.2), 2.5)
	for i in 3:
		Parts.dish(kit, Vector3(-6.3 + i * 2.3, hall.y + 0.2, 4.2), Vector3(0.3, 0.9, 0.8), 0.85, &"paint")
	Parts.air_unit(kit, Vector3(4.2, hall.y + 0.15, 3.6))
	Parts.air_unit(kit, Vector3(6.5, hall.y + 0.15, 3.6))
	Parts.lattice_mast(kit, Vector3(-6.6, 0.0, -7.4), 13.5)
	kit.tube(&"metal", 0.28, 1.1, Vector3(-2.45, hall.y + 3.3, -2.6), Vector3.UP, 0.22, 12)
	site.spin(Parts.radar_panel(Vector2(3.3, 1.7)), Vector3(-2.45, hall.y + 4.1, -2.6), 6.0)
	_generator(site, Vector3(3.2, 0.0, -7.6))
	Parts.barrels(kit, Vector3(6.2, 0.0, -8.1))
	site.flag(Vector3(-6.9, 0.0, 8.0), 8.8, Vector2(2.7, 1.7))


## Container mit Technik: Rippen, Tür, Klimagerät und kurze Antennen.
static func _shelter(kit: MeshKit, at: Vector3, index: int) -> void:
	kit.box(&"paint", Vector3(2.7, 2.5, 5.0), at + Vector3.UP * 1.3, Vector3.ZERO, 0.05)
	for x: float in [-1.35, 1.35]:
		for z: float in [-2.5, 2.5]:
			kit.box(&"metal", Vector3(0.18, 2.56, 0.18), at + Vector3(x, 1.3, z), Vector3.ZERO, 0.02)
		for i in 6:
			kit.box(&"paint", Vector3(0.1, 2.2, 0.16), at + Vector3(x, 1.3, -2.0 + i * 0.8), Vector3.ZERO, 0.02)
	kit.box(&"metal", Vector3(0.95, 2.0, 0.06), at + Vector3(-0.6, 1.1, 2.52), Vector3.ZERO, 0.02)
	kit.box(&"glass", Vector3(0.8, 0.5, 0.05), at + Vector3(0.65, 1.7, 2.52), Vector3.ZERO, 0.01)
	kit.box(&"steel", Vector3(1.0, 0.7, 0.55), at + Vector3(0.65, 0.75, 2.75), Vector3.ZERO, 0.04)
	kit.box(&"dark", Vector3(0.8, 0.5, 0.03), at + Vector3(0.65, 0.75, 3.03), Vector3.ZERO, 0.01)
	for i in 2 + index % 2:
		kit.tube(&"dark", 0.03, 2.2, at + Vector3(-0.9 + i * 0.8, 3.6, -2.0), Vector3(0.0, 1.0, -0.06 * i), 0.012, 5)


## Stromaggregat auf Kufen mit Auspuff.
static func _generator(site: BuildingSite, at: Vector3) -> void:
	var kit := site.kit
	kit.box(&"paint", Vector3(3.2, 1.7, 1.4), at + Vector3.UP * 1.15, Vector3.ZERO, 0.06)
	kit.box(&"metal", Vector3(3.4, 0.25, 1.5), at + Vector3.UP * 0.25, Vector3.ZERO, 0.03)
	for i in 5:
		kit.box(&"dark", Vector3(0.9, 0.07, 0.04), at + Vector3(0.9, 0.7 + i * 0.2, 0.71), Vector3.ZERO, 0.005)
	kit.tube(&"metal", 0.12, 1.2, at + Vector3(-1.1, 2.5, 0.0), Vector3.UP, -1.0, 10)
	site.smoke.append(at + Vector3(-1.1, 3.2, 0.0))


## Je Flügel drei klimatisierte Zelte, der Verbindungsbau ist ein Fertigbau.
static func barracks(site: BuildingSite) -> void:
	var kit := site.kit
	var size := site.size
	Parts.barracks_yard(site)
	for side: float in [-1.0, 1.0]:
		for i in 3:
			_tent(kit, Vector3(side * 6.1, 0.12, -6.2 + i * 5.0), side, i)
		Parts.t_walls(kit, Vector3(side * 9.55, 0.0, -9.2), Vector3(side * 9.55, 0.0, 7.4), 2.6)
		Parts.barrier(kit, Vector3(side * 2.9, 0.0, size.y * 0.45), Vector3(side * 9.4, 0.0, size.y * 0.45))
		Parts.barrier(kit, Vector3(side * 5.2, 1.3, size.y * 0.45), Vector3(side * 9.4, 1.3, size.y * 0.45))
		kit.box(&"stripe", Vector3(0.3, 1.1, 0.3), Vector3(side * 2.4, 0.7, size.y * 0.45))
	Parts.t_walls(kit, Vector3(-9.2, 0.0, -9.55), Vector3(9.2, 0.0, -9.55), 2.6)
	# Wasserturm für die Duschen
	var tank := Vector3(-8.2, 0.0, 7.6)
	for x: float in [-0.7, 0.7]:
		for z: float in [-0.7, 0.7]:
			kit.pipe(&"metal", 0.08, [tank + Vector3(x, 0.1, z), tank + Vector3(x * 0.8, 4.6, z * 0.8)], 6)
	kit.tube(&"canvas", 1.0, 1.7, tank + Vector3.UP * 5.4, Vector3.UP, -1.0, 18)
	kit.tube(&"metal", 1.04, 0.1, tank + Vector3.UP * 6.25, Vector3.UP, -1.0, 18)


## Tunnelzelt mit Gestänge, quer zum Platz. `side` zeigt nach außen.
static func _tent(kit: MeshKit, at: Vector3, side: float, index: int) -> void:
	const LONG := 5.8
	const WIDE := 4.5
	const RISE := 3.2
	var rows: Array[PackedVector3Array] = []
	const FIELDS := 5
	for i in FIELDS * 2 + 1:
		# Zwischen den Bögen hängt die Plane etwas durch.
		var slack := 1.0 - 0.035 * (i % 2)
		var row := PackedVector3Array()
		for point in Parts.arc(Vector2.ZERO, WIDE / 2.0 * slack, RISE * slack, 10):
			row.append(at + Vector3((i / (FIELDS * 2.0) - 0.5) * LONG, point.y, point.x))
		rows.append(row)
	kit.sheet(&"canvas", rows)
	for i in FIELDS + 1:
		var bow := PackedVector3Array()
		for point in Parts.arc(Vector2.ZERO, WIDE / 2.0 + 0.03, RISE + 0.03, 10):
			bow.append(at + Vector3((i / float(FIELDS) - 0.5) * LONG, point.y, point.x))
		kit.pipe(&"cloth" if i not in [0, FIELDS] else &"team", 0.055, bow, 5)
	kit.place(Transform3D(Basis(Vector3.UP, PI / 2.0), at))
	for end: float in [-1.0, 1.0]:
		kit.side_profile(&"canvas", Parts.arc(Vector2.ZERO, WIDE / 2.0 - 0.05, RISE - 0.05, 10), 0.08, end * (LONG / 2.0 - 0.1), 0.01)
	kit.place()
	# Eingang mit Vorraum zum Platz, Klimagerät mit Schlauch auf der anderen Seite
	var door := at - Vector3(side * (LONG / 2.0 + 0.3), 0.0, 0.0)
	kit.box(&"canvas", Vector3(1.0, 2.3, 1.6), door + Vector3.UP * 1.15, Vector3.ZERO, 0.08)
	kit.box(&"dark", Vector3(0.04, 1.9, 1.0), door + Vector3(-side * 0.51, 1.0, 0.0), Vector3.ZERO, 0.005)
	var cooler := at + Vector3(side * (LONG / 2.0 + 0.05), 0.0, 1.2 if index % 2 else -1.2)
	kit.box(&"paint", Vector3(0.9, 1.1, 1.3), cooler + Vector3.UP * 0.6, Vector3.ZERO, 0.05)
	kit.tube(&"dark", 0.4, 0.04, cooler + Vector3.UP * 1.17, Vector3.UP, -1.0, 14)
	for y: float in [1.2, 1.9]:
		for z: float in [-1.0, 1.0]:
			var bend := sqrt(maxf(1.0 - pow(y / RISE, 2.0), 0.0)) * WIDE / 2.0
			kit.box(&"dark", Vector3(0.8, 0.42, 0.05), at + Vector3(side * 1.1 * (1.0 if y < 1.5 else -1.0), y, z * bend), Vector3(-z * 0.35, 0.0, 0.0), 0.01)


## Lange Fertighalle mit flachem Satteldach und Firstlüftung, davor ein Schwenkkran.
static func vehicle_factory(site: BuildingSite) -> void:
	var kit := site.kit
	var hall := Vector3(24.6, 6.0, 14.4)
	var at := Vector3(0.0, 0.0, 0.4)
	var front := at.z + hall.z / 2.0
	Parts.hall(kit, at, hall)
	# First entlang der Halle, also quer zur Bauhilfe
	const RISE := 2.0
	kit.place(Transform3D(Basis(Vector3.UP, PI / 2.0), at))
	Parts.gable(kit, Vector3.UP * hall.y, Vector2(hall.z, hall.x), RISE)
	kit.place()
	var pitch := atan2(RISE, hall.z / 2.0)
	for i in 6:
		var x := (i - 2.5) * 3.9
		for side: float in [-1.0, 1.0]:
			kit.box(&"glass", Vector3(1.3, 0.08, 4.6), Vector3(x, hall.y + RISE * 0.5 + 0.08, at.z + side * hall.z * 0.25), Vector3(side * pitch, 0.0, 0.0), 0.01)
			kit.box(&"metal", Vector3(1.5, 0.05, 4.8), Vector3(x, hall.y + RISE * 0.5 + 0.06, at.z + side * hall.z * 0.25), Vector3(side * pitch, 0.0, 0.0), 0.01)
	kit.box(&"roof", Vector3(hall.x * 0.8, 0.9, 1.7), Vector3(0.0, hall.y + RISE + 0.45, at.z), Vector3.ZERO, 0.05)
	kit.box(&"metal", Vector3(hall.x * 0.82, 0.12, 2.1), Vector3(0.0, hall.y + RISE + 0.95, at.z), Vector3.ZERO, 0.03)
	for side: float in [-1.0, 1.0]:
		for i in 14:
			kit.box(&"dark", Vector3(1.0, 0.4, 0.04), Vector3((i - 6.5) * 1.38, hall.y + RISE + 0.5, at.z + side * 0.86), Vector3.ZERO, 0.005)
	for i in 3:
		Parts.roof_fan(site, Vector3(-8.4 + i * 8.4, hall.y + RISE + 0.95, at.z), 0.7)
	# Zwei geschlossene Rolltore neben der Einfahrt
	for side: float in [-1.0, 1.0]:
		var door := Vector3(side * 7.6, 0.0, front)
		kit.box(&"steel", Vector3(5.0, 4.0, 0.1), door + Vector3(0.0, 2.1, 0.06), Vector3.ZERO, 0.02)
		for i in 9:
			kit.box(&"metal", Vector3(4.9, 0.06, 0.06), door + Vector3(0.0, 0.5 + i * 0.42, 0.13), Vector3.ZERO, 0.01)
		for x: float in [-2.6, 2.6]:
			for i in 7:
				kit.box(&"stripe" if i % 2 == 0 else &"dark", Vector3(0.26, 0.6, 0.1), door + Vector3(x, 0.4 + i * 0.6, 0.08), Vector3.ZERO, 0.01)
		Parts.window_row(kit, Vector3(side * 11.0, 2.6, front + 0.03), Vector3(side * 11.0, 2.6, front + 0.03), 1)
		Parts.barrier(kit, Vector3(side * 13.3, 0.0, -9.4), Vector3(side * 13.3, 0.0, 6.0))
	for i in 2:
		site.smoke.append(Parts.chimney(kit, Vector3(-9.0 + i * 1.9, 0.0, at.z - hall.z / 2.0 - 0.9), 11.0, 0.42, &"steel"))
	_generator(site, Vector3(-3.4, 0.0, -8.4))
	kit.place(Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(4.6, 0.1, -8.4)))
	Parts.container(kit, &"paint", Vector3.ZERO)
	kit.place()
	Parts.barrels(kit, Vector3(9.4, 0.0, -8.8))
	# Schwenkkran über der Freifläche, er fährt nur während der Fertigung.
	var post := Vector3(12.6, 0.0, 8.7)
	kit.tube(&"stripe", 0.24, 5.2, post + Vector3.UP * 2.6, Vector3.UP, 0.2, 14)
	kit.box(&"concrete", Vector3(1.2, 0.5, 1.2), post + Vector3.UP * 0.3)
	var boom := BuildingSite.part()
	boom.box(&"stripe", Vector3(5.4, 0.36, 0.22), Vector3(-2.3, 0.0, 0.0), Vector3.ZERO, 0.03)
	boom.pipe(&"metal", 0.05, [Vector3(0.0, 1.0, 0.0), Vector3(-4.2, 0.15, 0.0)], 5)
	boom.tube(&"stripe", 0.16, 1.2, Vector3(0.0, 0.5, 0.0), Vector3.UP, -1.0, 10)
	boom.pipe(&"metal", 0.03, [Vector3(-3.9, -0.1, 0.0), Vector3(-3.9, -2.4, 0.0)], 5)
	boom.box(&"paint", Vector3(1.6, 0.7, 1.1), Vector3(-3.9, -2.7, 0.0), Vector3.ZERO, 0.06)
	site.sway(boom, post + Vector3.UP * 5.2, 0.35, 14.0, Vector3.UP, &"busy")
	_frame(kit, Vector3(9.0, 0.0, 8.9))
	site.sparks.append_array([Vector3(-1.7, 1.1, front - 0.9), Vector3(1.6, 1.3, front - 1.2), Vector3(9.4, 1.2, 9.1)])


## Rohbau einer Wanne auf Böcken.
static func _frame(kit: MeshKit, at: Vector3) -> void:
	kit.box(&"metal", Vector3(3.2, 0.55, 1.3), at + Vector3.UP * 0.95, Vector3.ZERO, 0.12)
	kit.box(&"steel", Vector3(1.4, 0.5, 1.1), at + Vector3(-0.3, 1.4, 0.0), Vector3.ZERO, 0.1)
	for x: float in [-1.1, 1.1]:
		kit.box(&"stripe", Vector3(0.2, 0.7, 1.2), at + Vector3(x, 0.45, 0.0), Vector3.ZERO, 0.03)


## Großes Zelt für Hubschrauber und ein verlegbarer Turm auf Stützen.
static func airfield(site: BuildingSite) -> void:
	var kit := site.kit
	Parts.apron(site)
	const WIDE := 13.6
	const RISE := 6.3
	const FIELDS := 6
	var x := -5.6
	var back := -9.6
	var long := 6.8
	var rows: Array[PackedVector3Array] = []
	# Hinten schließt das Zelt rund ab.
	for i in 6:
		var turn := (i / 6.0) * PI / 2.0
		rows.append(_bow(x, back + 1.0 - cos(turn) * 2.2, WIDE * sin(turn + 0.06), RISE * sin(turn + 0.06)))
	for i in FIELDS * 2 + 1:
		var slack := 1.0 - 0.03 * (i % 2)
		rows.append(_bow(x, back + 1.0 + i / (FIELDS * 2.0) * long, WIDE * slack, RISE * slack))
	kit.sheet(&"canvas", rows)
	for i in FIELDS + 1:
		kit.pipe(&"team" if i == FIELDS else &"cloth", 0.13 if i == FIELDS else 0.09, _bow(x, back + 1.0 + i / float(FIELDS) * long, WIDE + 0.06, RISE + 0.05), 6)
	# Aufgeklappte Muschel über der Einfahrt
	var shell: Array[PackedVector3Array] = []
	for i in 4:
		var lean := i * 0.16
		var row := PackedVector3Array()
		for point in Parts.arc(Vector2.ZERO, WIDE / 2.0, RISE, 14).slice(3, 12):
			row.append(Vector3(x + point.x * (1.0 - i * 0.03), point.y + sin(lean) * 0.4, back + 1.0 + long + point.y * sin(lean) * 0.42))
		shell.append(row)
	kit.sheet(&"canvas", shell)
	kit.pipe(&"cloth", 0.09, shell[-1], 6)
	kit.box(&"dark", Vector3(WIDE - 1.6, 3.6, 0.05), Vector3(x, 1.9, back + 1.4), Vector3.ZERO, 0.005)
	for i in 4:
		kit.box(&"steel", Vector3(0.9, 1.0, 0.6), Vector3(x + (i - 1.5) * 2.6, 0.7, back + 2.0), Vector3.ZERO, 0.03)
		kit.box(&"lamp", Vector3(1.8, 0.08, 0.2), Vector3(x + (i - 1.5) * 2.6, 4.4, back + long - 0.4), Vector3.ZERO, 0.01)
	for side: float in [-1.0, 1.0]:
		kit.box(&"stripe", Vector3(0.4, 1.2, 0.4), Vector3(x + side * (WIDE / 2.0 + 0.3), 0.75, back + long + 1.2))
	# Turm: Kanzel auf vier verstrebten Stützen
	var tower := Vector3(9.6, 0.0, -7.6)
	const DECK := 6.6
	kit.firm = true
	for i in 4:
		var turn := i * PI / 2.0 + PI / 4.0
		var next := turn + PI / 2.0
		var foot := tower + Vector3(cos(turn), 0.0, sin(turn)) * 2.5
		var head := tower + Vector3(cos(turn), 0.0, sin(turn)) * 1.7 + Vector3.UP * DECK
		var foot_next := tower + Vector3(cos(next), 0.0, sin(next)) * 2.5
		var head_next := tower + Vector3(cos(next), 0.0, sin(next)) * 1.7 + Vector3.UP * DECK
		kit.pipe(&"metal", 0.11, [foot, head], 8)
		kit.box(&"concrete", Vector3(0.8, 0.4, 0.8), foot + Vector3.UP * 0.25)
		for level in 3:
			var low := level / 3.0
			var high := (level + 1) / 3.0
			kit.pipe(&"steel", 0.045, [foot.lerp(head, low), foot_next.lerp(head_next, high)], 5)
			kit.pipe(&"steel", 0.045, [foot.lerp(head, high), foot_next.lerp(head_next, high)], 5)
	kit.firm = false
	_cab(kit, tower + Vector3.UP * DECK)
	for i in 11:
		kit.box(&"metal", Vector3(0.9, 0.06, 0.3), tower + Vector3(-1.9 - i * 0.24, DECK - 0.2 - i * 0.58, 1.6), Vector3.ZERO, 0.01)
	# Rundsuchradar auf eigenem Gestell
	var mast := Vector3(4.6, 0.0, -10.2)
	Parts.lattice_mast(kit, mast, 6.0)
	kit.box(&"metal", Vector3(1.4, 0.2, 1.4), mast + Vector3.UP * 6.1)
	site.spin(Parts.radar_scoop(Vector2(3.6, 1.5)), mast + Vector3.UP * 6.2, 5.0)
	Parts.barrier(kit, Vector3(-13.4, 0.0, -11.4), Vector3(2.4, 0.0, -11.4))
	Parts.barrier(kit, Vector3(-13.4, 0.0, -10.8), Vector3(-13.4, 0.0, -1.0))


static func _bow(x: float, z: float, wide: float, rise: float) -> PackedVector3Array:
	var row := PackedVector3Array()
	for point in Parts.arc(Vector2.ZERO, wide / 2.0, rise, 14):
		row.append(Vector3(x + point.x, point.y, z))
	return row


## Fliegerhorst: schmaler Gitterturm mit breiter Kanzel, am Rand flache Reihen von Sandsäcken.
static func airbase(site: BuildingSite) -> void:
	var kit := site.kit
	Parts.flight_line(site, &"slab")
	const DECK := 6.4
	var tower := Parts.TOWER
	kit.box(&"concrete", Vector3(2.0, 0.3, 2.0), tower + Vector3.UP * 0.25, Vector3.ZERO, 0.04)
	kit.firm = true
	for x: float in [-0.8, 0.8]:
		for z: float in [-0.8, 0.8]:
			kit.pipe(&"metal", 0.1, [tower + Vector3(x, 0.3, z), tower + Vector3(x, DECK, z)], 8)
	for level in 5:
		var low := 0.4 + level * 1.2
		for side: float in [-0.8, 0.8]:
			kit.pipe(&"steel", 0.045, [tower + Vector3(-0.8, low, side), tower + Vector3(0.8, low + 1.2, side)], 5)
			kit.pipe(&"steel", 0.045, [tower + Vector3(side, low, 0.8), tower + Vector3(side, low + 1.2, -0.8)], 5)
			kit.pipe(&"steel", 0.045, [tower + Vector3(-0.8, low, side), tower + Vector3(0.8, low, side)], 5)
	kit.firm = false
	for i in 15:
		kit.box(&"metal", Vector3(0.6, 0.04, 0.08), tower + Vector3(0.0, 0.6 + i * 0.4, 0.92), Vector3.ZERO, 0.005)
	_cab(kit, tower + Vector3.UP * DECK)
	site.spin(Parts.radar_scoop(Vector2(2.6, 1.1)), tower + Vector3(0.9, DECK + 3.0, 0.0), 4.0)
	for side: float in [-1.0, 1.0]:
		Parts.sandbags(kit, Vector3(side * 13.6, 0.0, -11.2), Vector3(side * 13.6, 0.0, -8.6), 2)
		Parts.sandbags(kit, Vector3(side * 13.6, 0.0, 6.4), Vector3(side * 13.6, 0.0, 11.0), 2)


## Turmkanzel mit schrägen Scheiben.
static func _cab(kit: MeshKit, at: Vector3) -> void:
	kit.box(&"metal", Vector3(4.2, 0.2, 4.2), at)
	kit.box(&"paint", Vector3(3.3, 1.2, 3.3), at + Vector3.UP * 0.7, Vector3.ZERO, 0.05)
	kit.box(&"glass", Vector3(3.2, 1.3, 3.2), at + Vector3.UP * 1.9, Vector3.ZERO, 0.02)
	for x: float in [-1.0, 0.0, 1.0]:
		for z: float in [-1.0, 0.0, 1.0]:
			if x != 0.0 or z != 0.0:
				kit.box(&"metal", Vector3(0.13, 1.4, 0.13), at + Vector3(x * 1.6, 1.9, z * 1.6), Vector3.ZERO, 0.01)
	kit.box(&"roof", Vector3(3.9, 0.25, 3.9), at + Vector3.UP * 2.65, Vector3.ZERO, 0.05)
	kit.box(&"team", Vector3(3.4, 0.25, 0.05), at + Vector3(0.0, 0.9, 1.67), Vector3.ZERO, 0.01)
	for x: float in [-1.2, 0.6]:
		kit.tube(&"metal", 0.035, 1.9, at + Vector3(x, 3.6, -1.0), Vector3.UP, 0.015, 6)
	kit.ball(&"beacon", Vector3.ONE * 0.13, at + Vector3(1.4, 2.9, 1.4), 8)
	for side: float in [-1.0, 1.0]:
		kit.pipe(&"stripe", 0.03, [at + Vector3(-2.05, 1.1, side * 2.05), at + Vector3(2.05, 1.1, side * 2.05)], 5)
		kit.pipe(&"stripe", 0.03, [at + Vector3(side * 2.05, 1.1, -2.05), at + Vector3(side * 2.05, 1.1, 2.05)], 5)


## Drei fahrbare Gasturbinen auf Aufliegern, dahinter Drahtkörbe.
static func power_plant(site: BuildingSite) -> void:
	var kit := site.kit
	for i in 3:
		var at := Vector3((i - 1) * 5.8, 0.0, -3.4)
		# Auflieger
		kit.box(&"metal", Vector3(2.6, 0.35, 10.6), at + Vector3.UP * 1.05, Vector3.ZERO, 0.04)
		for z: float in [-4.6, -3.5, -2.4]:
			for side: float in [-1.0, 1.0]:
				kit.tube(&"rubber", 0.5, 0.42, at + Vector3(side * 1.1, 0.6, z), Vector3.RIGHT, -1.0, 16)
		for side: float in [-1.0, 1.0]:
			kit.box(&"metal", Vector3(0.2, 0.9, 0.2), at + Vector3(side * 0.9, 0.55, 4.4))
		# Schallhaube, Ansaugfilter und Abgasschacht
		kit.box(&"wall", Vector3(3.0, 2.6, 7.4), at + Vector3(0.0, 2.55, -0.2), Vector3.ZERO, 0.06)
		kit.box(&"team", Vector3(0.05, 0.3, 7.2), at + Vector3(1.53, 3.4, -0.2), Vector3.ZERO, 0.01)
		kit.box(&"team", Vector3(2.8, 0.3, 0.05), at + Vector3(0.0, 3.5, 3.52), Vector3.ZERO, 0.01)
		for j in 3:
			kit.box(&"metal", Vector3(0.05, 1.7, 1.0), at + Vector3(1.52, 2.2, -2.6 + j * 2.4), Vector3.ZERO, 0.02)
		kit.box(&"roof", Vector3(3.4, 2.0, 3.0), at + Vector3(0.0, 4.9, 1.9), Vector3.ZERO, 0.06)
		kit.box(&"dark", Vector3(3.0, 1.6, 0.04), at + Vector3(0.0, 4.9, 3.41), Vector3.ZERO, 0.01)
		for j in 7:
			kit.box(&"steel", Vector3(3.1, 0.05, 0.24), at + Vector3(0.0, 4.2 + j * 0.23, 3.46), Vector3(0.6, 0.0, 0.0), 0.01)
		kit.box(&"steel", Vector3(2.2, 1.0, 2.4), at + Vector3(0.0, 4.2, -2.6), Vector3.ZERO, 0.08)
		site.smoke.append(Parts.chimney(kit, at + Vector3(0.0, 4.4, -2.6), 5.0, 1.0, &"steel"))
		Parts.roof_fan(site, at + Vector3(0.0, 3.85, -0.6), 0.62)
		kit.pipe(&"rubber", 0.1, [at + Vector3(0.8, 1.6, 3.6), at + Vector3(0.8, 0.35, 4.6), at + Vector3(0.6, 0.3, 7.8)], 7)
	for side: float in [-1.0, 1.0]:
		Parts.barrier(kit, Vector3(side * 9.3, 0.0, -9.4), Vector3(side * 9.3, 0.0, 9.0))
	Parts.barrier(kit, Vector3(-8.6, 0.0, -9.4), Vector3(8.6, 0.0, -9.4))
	Parts.substation(kit)
