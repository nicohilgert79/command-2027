# SPDX-License-Identifier: GPL-3.0-or-later
class_name ServiceBuildings
extends RefCounted
## Werkstatt, Forschungszentrum und das Lazarett, das auf der Kaserne entsteht. Gemeinsame Bauteile
## stammen aus `BuildingParts`.

## Auf dieser Höhe steht das Lazarett, also auf dem Dach des Verbindungsbaus.
const ANNEX_FLOOR := 3.75


## Offene Reparaturhalle mit zwei Ständen, davor Portalkran, Grube und Reifenstapel.
static func workshop(site: BuildingSite) -> void:
	var kit := site.kit
	var size := site.size
	const WALL := 5.4
	var hall := Vector3(size.x * 0.88, WALL, 9.6)
	var back := -size.y / 2.0 + 0.7
	var middle := back + hall.z / 2.0
	var front := back + hall.z
	kit.box(&"tar", Vector3(size.x - 0.8, 0.08, size.y - 0.8), Vector3(0.0, 0.17, 0.0), Vector3.ZERO, 0.02)
	# Rück- und Seitenwände, dazwischen zwei offene Stände
	kit.box(&"wall", Vector3(hall.x, WALL, 0.35), Vector3(0.0, WALL / 2.0, back), Vector3.ZERO, 0.04)
	for side: float in [-1.0, 0.0, 1.0]:
		var x := side * (hall.x / 2.0 - 0.2)
		var deep := hall.z if side != 0.0 else hall.z * 0.55
		kit.box(&"wall", Vector3(0.4, WALL, deep), Vector3(x, WALL / 2.0, back + deep / 2.0), Vector3.ZERO, 0.04)
		kit.box(&"concrete", Vector3(0.56, 0.9, deep + 0.1), Vector3(x, 0.5, back + deep / 2.0), Vector3.ZERO, 0.04)
		kit.box(&"metal", Vector3(0.5, WALL, 0.5), Vector3(x, WALL / 2.0, front - 0.1), Vector3.ZERO, 0.03)
		for i in 6:
			kit.box(&"stripe" if i % 2 == 0 else &"dark", Vector3(0.56, 0.36, 0.56), Vector3(x, 0.4 + i * 0.36, front - 0.1), Vector3.ZERO, 0.02)
	# Flaches Pultdach mit Lichtbändern und Vordach
	kit.box(&"roof", Vector3(hall.x + 0.9, 0.3, hall.z + 1.6), Vector3(0.0, WALL + 0.35, middle + 0.3), Vector3(0.05, 0.0, 0.0), 0.04)
	for i in 4:
		var x := (i - 1.5) * hall.x * 0.24
		kit.box(&"glass", Vector3(1.3, 0.1, hall.z * 0.62), Vector3(x, WALL + 0.52, middle), Vector3(0.05, 0.0, 0.0), 0.01)
		kit.box(&"metal", Vector3(1.5, 0.07, hall.z * 0.65), Vector3(x, WALL + 0.5, middle), Vector3(0.05, 0.0, 0.0), 0.01)
	kit.box(&"team", Vector3(hall.x + 0.8, 0.42, 0.08), Vector3(0.0, WALL + 0.05, front + 1.02), Vector3.ZERO, 0.01)
	BuildingParts.air_unit(kit, Vector3(-hall.x * 0.36, WALL + 0.6, middle - 3.0))
	kit.tube(&"steel", 0.4, 1.6, Vector3(hall.x * 0.37, WALL + 1.2, middle - 2.6), Vector3.UP, 0.34, 16)
	kit.tube(&"metal", 0.62, 0.1, Vector3(hall.x * 0.37, WALL + 2.15, middle - 2.6), Vector3.UP, 0.2, 16)
	# Schild mit Schraubenschlüssel über dem Vordach
	var sign_at := Vector3(0.0, WALL + 1.75, front + 0.4)
	kit.box(&"metal", Vector3(4.6, 2.1, 0.12), sign_at, Vector3.ZERO, 0.02)
	kit.box(&"stripe", Vector3(4.3, 1.8, 0.05), sign_at + Vector3.BACK * 0.08, Vector3.ZERO, 0.01)
	_wrench(kit, sign_at + Vector3.BACK * 0.13, 3.2)
	for x: float in [-1.8, 1.8]:
		kit.pipe(&"metal", 0.07, [sign_at + Vector3(x, -0.9, -0.05), sign_at + Vector3(x, -1.5, -1.2)], 6)
	# In den Ständen: Werkbänke, Schränke, Licht, eine Hebebühne
	for side: float in [-1.0, 1.0]:
		var x := side * hall.x * 0.235
		kit.box(&"wood", Vector3(5.2, 0.14, 0.9), Vector3(x, 1.15, back + 0.8), Vector3.ZERO, 0.02)
		for i in 4:
			kit.box(&"red" if i % 2 == 0 else &"steel", Vector3(1.0, 0.95, 0.7), Vector3(x + (i - 1.5) * 1.25, 0.65, back + 0.8), Vector3.ZERO, 0.03)
		kit.box(&"steel", Vector3(4.6, 1.3, 0.06), Vector3(x, 2.5, back + 0.22), Vector3.ZERO, 0.01)
		for i in 9:
			kit.box(&"metal", Vector3(0.09, 0.4 + (i * 7 % 5) * 0.12, 0.05), Vector3(x + (i - 4) * 0.48, 2.5, back + 0.28), Vector3(0.0, 0.0, 0.1 * (i % 3 - 1)), 0.01)
		for z: float in [-1.6, 1.6]:
			kit.box(&"lamp", Vector3(3.4, 0.08, 0.2), Vector3(x, WALL - 0.25, middle + z), Vector3.ZERO, 0.01)
		for way: float in [-1.0, 1.0]:
			kit.box(&"stripe", Vector3(0.7, 0.16, 6.0), Vector3(x + way * 1.25, 0.28 if side < 0.0 else 0.95, middle + 1.2), Vector3.ZERO, 0.03)
			if side > 0.0:
				kit.box(&"metal", Vector3(0.24, 0.8, 0.24), Vector3(x + way * 1.25, 0.5, middle - 0.8))
				kit.box(&"metal", Vector3(0.24, 0.8, 0.24), Vector3(x + way * 1.25, 0.5, middle + 3.2))
	# Portalkran über dem Vorplatz mit einem Motor am Haken
	var crane := Vector3(-size.x * 0.24, 0.0, size.y * 0.27)
	for side: float in [-1.0, 1.0]:
		for z: float in [-1.3, 1.3]:
			kit.pipe(&"stripe", 0.13, [crane + Vector3(side * 3.6, 0.2, z), crane + Vector3(side * 3.6, 5.6, z * 0.16)], 8)
			kit.tube(&"rubber", 0.3, 0.2, crane + Vector3(side * 3.6, 0.42, z), Vector3.BACK, -1.0, 14)
		kit.box(&"stripe", Vector3(0.18, 0.18, 2.1), crane + Vector3(side * 3.6, 1.8, 0.0))
	kit.box(&"stripe", Vector3(7.8, 0.5, 0.34), crane + Vector3.UP * 5.8, Vector3.ZERO, 0.03)
	kit.box(&"metal", Vector3(0.9, 0.5, 0.7), crane + Vector3(0.7, 5.35, 0.0), Vector3.ZERO, 0.04)
	kit.pipe(&"metal", 0.035, [crane + Vector3(0.7, 5.1, 0.0), crane + Vector3(0.7, 3.2, 0.0)], 5)
	_engine(kit, crane + Vector3(0.7, 2.6, 0.0))
	# Montagegrube mit Gitter
	var pit := Vector3(size.x * 0.25, 0.0, size.y * 0.28)
	kit.box(&"dark", Vector3(2.2, 0.03, 6.4), pit + Vector3.UP * 0.225, Vector3.ZERO, 0.004)
	for i in 11:
		kit.box(&"metal", Vector3(2.2, 0.05, 0.1), pit + Vector3(0.0, 0.25, (i - 5) * 0.6), Vector3.ZERO, 0.01)
	for side: float in [-1.0, 1.0]:
		kit.box(&"stripe", Vector3(0.34, 0.05, 7.0), pit + Vector3(side * 1.35, 0.24, 0.0), Vector3.ZERO, 0.01)
	# Reifen, Kettenglieder und Fässer am Rand
	for i in 9:
		var column := i % 3
		kit.tube(&"rubber", 0.62, 0.34, Vector3(size.x * 0.44, 0.4 + floorf(i / 3.0) * 0.36, size.y * 0.12 + column * 1.35), Vector3.UP, -1.0, 18)
		kit.tube(&"steel", 0.27, 0.36, Vector3(size.x * 0.44, 0.4 + floorf(i / 3.0) * 0.36, size.y * 0.12 + column * 1.35), Vector3.UP, -1.0, 12)
	for i in 5:
		kit.tube(&"steel", 0.42, 0.24, Vector3(-size.x * 0.45, 0.6, size.y * 0.42 - i * 0.34), Vector3(0.25, 0.0, 1.0), -1.0, 16)
	BuildingParts.barrels(kit, Vector3(-size.x * 0.46, 0.0, size.y * 0.02))
	BuildingParts.floodlight(kit, Vector3(size.x * 0.46, 0.0, size.y * 0.46), -1.0)
	BuildingParts.wall_run(site, Vector3(-size.x * 0.49, 0.0, size.y * 0.47), Vector3(-size.x * 0.24, 0.0, size.y * 0.47))


## Gabelschlüssel mit zwei offenen Enden.
static func _wrench(kit: MeshKit, at: Vector3, length: float) -> void:
	var tilt := 0.32
	var way := Vector3(cos(tilt), sin(tilt), 0.0)
	var jaw := length * 0.13
	kit.box(&"dark", Vector3(length * 0.6, length * 0.1, 0.05), at, Vector3(0.0, 0.0, tilt), 0.01)
	for side: float in [-1.0, 1.0]:
		var head := at + way * side * length * 0.4
		var arc := PackedVector3Array()
		for i in 13:
			# Offen ist das Maul nach außen, etwas zur Seite gedreht.
			var turn := tilt + (0.0 if side > 0.0 else PI) + 0.35 + lerpf(0.75, TAU - 0.75, i / 12.0)
			arc.append(head + Vector3(cos(turn), sin(turn), 0.0) * jaw)
		kit.pipe(&"dark", length * 0.045, arc, 6)


static func _engine(kit: MeshKit, at: Vector3) -> void:
	kit.box(&"metal", Vector3(1.5, 0.8, 0.9), at, Vector3.ZERO, 0.08)
	kit.box(&"steel", Vector3(1.2, 0.35, 0.6), at + Vector3.UP * 0.5, Vector3.ZERO, 0.05)
	for i in 4:
		for side: float in [-1.0, 1.0]:
			kit.pipe(&"red", 0.06, [at + Vector3(-0.55 + i * 0.36, 0.2, side * 0.45), at + Vector3(-0.55 + i * 0.36, 0.05, side * 0.7), at + Vector3(-0.55 + i * 0.36, -0.3, side * 0.68)], 6)
	kit.tube(&"metal", 0.36, 0.14, at + Vector3(0.82, 0.0, 0.0), Vector3.RIGHT, -1.0, 14)


## Labor mit Glasfront, Rechenzentrum mit Kühltürmen, Antennenkuppel und Solarfeld.
static func research_centre(site: BuildingSite) -> void:
	var kit := site.kit
	var size := site.size
	var back := -size.y / 2.0 + 0.8
	# Sockelgeschoss
	var base := Vector3(size.x * 0.88, 3.8, 9.4)
	var base_z := back + base.z / 2.0
	kit.box(&"wall", base, Vector3(0.0, base.y / 2.0, base_z), Vector3.ZERO, 0.06)
	kit.box(&"concrete", Vector3(base.x + 0.2, 0.7, base.z + 0.2), Vector3(0.0, 0.42, base_z), Vector3.ZERO, 0.04)
	BuildingParts.flat_roof(kit, Vector3(0.0, base.y, base_z), Vector2(base.x, base.z))
	var front := base_z + base.z / 2.0
	kit.box(&"glass", Vector3(base.x * 0.94, 1.9, 0.06), Vector3(0.0, 2.1, front + 0.01), Vector3.ZERO, 0.01)
	for i in 15:
		kit.box(&"steel", Vector3(0.08, 2.0, 0.14), Vector3(base.x * 0.94 * (i / 14.0 - 0.5), 2.1, front + 0.04), Vector3.ZERO, 0.01)
	kit.box(&"team", Vector3(base.x * 0.98, 0.3, 0.06), Vector3(0.0, base.y - 0.3, front + 0.04), Vector3.ZERO, 0.01)
	# Obergeschoss, rundum verglast, mit Sonnenschutz
	var upper := Vector3(size.x * 0.48, 3.0, 6.2)
	var at := Vector3(-size.x * 0.16, base.y + 0.15 + upper.y / 2.0, base_z - 0.6)
	kit.box(&"glass", Vector3(upper.x, upper.y - 0.5, upper.z), at, Vector3.ZERO, 0.03)
	for y: float in [-upper.y / 2.0 + 0.15, 0.0, upper.y / 2.0 - 0.1]:
		kit.box(&"white", Vector3(upper.x + 0.5, 0.26, upper.z + 0.5), at + Vector3.UP * y, Vector3.ZERO, 0.04)
	for i in 7:
		for side: float in [-1.0, 1.0]:
			kit.box(&"steel", Vector3(0.1, upper.y - 0.3, 0.1), at + Vector3(upper.x * (i / 6.0 - 0.5), 0.0, side * (upper.z / 2.0 + 0.06)), Vector3.ZERO, 0.01)
	_research_roof(site, at + Vector3.UP * (upper.y / 2.0 + 0.05), Vector2(upper.x, upper.z))
	# Antennenkuppel aus dreieckigen Feldern
	var dome := Vector3(size.x * 0.28, base.y + 0.2, base_z - 0.8)
	kit.tube(&"shell", 2.3, 1.2, dome + Vector3.UP * 0.6, Vector3.UP, 2.2, 24)
	kit.ball(&"shell", Vector3.ONE * 2.6, dome + Vector3.UP * 2.7, 20)
	for i in 6:
		var turn := i * TAU / 6.0
		var rib := PackedVector3Array()
		for j in 9:
			var rise := lerpf(-0.55, PI / 2.0, j / 8.0)
			rib.append(dome + Vector3(cos(turn) * cos(rise) * 2.62, 2.7 + sin(rise) * 2.62, sin(turn) * cos(rise) * 2.62))
		kit.pipe(&"steel", 0.035, rib, 5)
	# Eingang mit Vordach
	var door := Vector3(-size.x * 0.05, 0.0, front)
	kit.box(&"glass", Vector3(2.6, 2.5, 1.7), door + Vector3(0.0, 1.35, 0.8), Vector3.ZERO, 0.03)
	for x: float in [-1.3, 0.0, 1.3]:
		kit.box(&"steel", Vector3(0.1, 2.6, 0.1), door + Vector3(x, 1.35, 1.66))
	kit.box(&"roof", Vector3(4.2, 0.2, 2.8), door + Vector3(0.0, 2.75, 1.2), Vector3.ZERO, 0.04)
	for x: float in [-1.0, 1.0]:
		BuildingParts.wall_run(site, Vector3(size.x * (0.25 * x - 0.2), 0.0, size.y * 0.47), Vector3(size.x * (0.25 * x + 0.2), 0.0, size.y * 0.47))
	kit.box(&"concrete", Vector3(3.2, 0.1, 7.2), Vector3(door.x, 0.21, front + 5.2), Vector3.ZERO, 0.02)
	# Solarfeld
	for row in 2:
		for column in 3:
			var panel := Vector3(size.x * 0.2 + column * 2.35, 1.0, size.y * 0.2 + row * 2.7)
			kit.box(&"solar", Vector3(2.15, 0.06, 1.7), panel, Vector3(0.5, 0.0, 0.0), 0.01)
			kit.box(&"steel", Vector3(2.25, 0.05, 1.8), panel - Vector3(0.0, 0.04, 0.02), Vector3(0.5, 0.0, 0.0), 0.01)
			for x: float in [-0.8, 0.8]:
				kit.tube(&"metal", 0.045, 1.0, panel + Vector3(x, -0.5, -0.1), Vector3.UP, -1.0, 6)
	# Kühltürme des Rechenzentrums
	for i in 2:
		var tower := Vector3(-size.x * 0.4 + i * 2.7, 0.15, size.y * 0.34)
		kit.box(&"steel", Vector3(2.2, 2.2, 2.2), tower + Vector3.UP * 1.1, Vector3.ZERO, 0.05)
		for j in 5:
			kit.box(&"dark", Vector3(1.9, 0.1, 0.03), tower + Vector3(0.0, 0.5 + j * 0.32, 1.11), Vector3.ZERO, 0.005)
		BuildingParts.roof_fan(site, tower + Vector3.UP * 2.2, 0.85)
		kit.pipe(&"green", 0.12, [tower + Vector3(0.0, 0.5, -1.1), tower + Vector3(0.0, 0.5, -2.4), Vector3(tower.x, 0.6, front)], 8)
	# Windmast mit Messgeräten
	var mast := Vector3(-size.x * 0.44, 0.0, size.y * 0.1)
	kit.tube(&"metal", 0.06, 7.4, mast + Vector3.UP * 3.7, Vector3.UP, 0.03, 8)
	var cups := BuildingSite.part()
	for i in 3:
		var arm := Vector3.RIGHT.rotated(Vector3.UP, i * TAU / 3.0) * 0.6
		cups.pipe(&"metal", 0.03, [Vector3.ZERO, arm], 4)
		cups.ball(&"white", Vector3.ONE * 0.15, arm, 8)
	site.spin(cups, mast + Vector3.UP * 7.2, 1.7, Vector3.UP, &"built")
	kit.ball(&"beacon", Vector3.ONE * 0.1, mast + Vector3.UP * 7.6, 8)


## Das Dach des Obergeschosses verrät, wem das Forschungszentrum gehört.
static func _research_roof(site: BuildingSite, at: Vector3, area: Vector2) -> void:
	var kit := site.kit
	if site.faction == 2:
		BuildingParts.hip_roof(kit, &"glaze", at, area + Vector2.ONE * 1.8, 2.0, 0.16)
		return
	if site.faction == 3:
		BuildingParts.hip_roof(kit, &"roof", at, area + Vector2.ONE * 0.9, 1.7)
		BuildingParts.lattice_mast(kit, Vector3(site.size.x * 0.12, 3.95, -site.size.y * 0.4), 6.0, &"mark")
		return
	BuildingParts.flat_roof(kit, at, area)
	BuildingParts.air_unit(kit, at + Vector3(-2.6, 0.1, -1.2))
	BuildingParts.air_unit(kit, at + Vector3(0.2, 0.1, -1.2))
	match site.faction:
		0:
			for i in 3:
				BuildingParts.dish(kit, at + Vector3(-3.0 + i * 2.6, 0.1, 1.5), Vector3(0.3, 0.9, 0.8), 0.9, &"paint")
		1:
			kit.box(&"turf", Vector3(area.x - 0.9, 0.2, 2.6), at + Vector3(0.0, 0.15, 1.3), Vector3.ZERO, 0.05)
		4:
			BuildingParts.camo_net(kit, at, Vector2(area.x * 0.52, area.y * 0.5), 1.3, 2.3)


## Lazarett auf dem Verbindungsbau der Kaserne: weiße Container und ein großes Zeichen auf dem Dach,
## der Äskulapstab.
static func hospital(size: Vector2) -> MeshKit:
	var kit := MeshKit.new()
	kit.mud_height = 0.0
	var width := size.x - 13.8
	var back := -size.y / 2.0 + 3.7
	var at := Vector3(0.0, ANNEX_FLOOR, back)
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
		kit.box(&"metal", Vector3(1.3, 0.07, 0.36), Vector3(0.0, ANNEX_FLOOR - 0.1 - i * 0.4, back + 2.5 + i * 0.36), Vector3.ZERO, 0.01)
	for side: float in [-1.0, 1.0]:
		kit.pipe(&"steel", 0.04, [Vector3(side * 0.7, ANNEX_FLOOR + 0.9, back + 2.4), Vector3(side * 0.7, 0.9, back + 5.7)], 5)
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
	BuildingParts.air_unit(kit, at + Vector3(-width * 0.3, 2.85, -1.3), Vector3(1.2, 0.7, 0.9))
	return kit
