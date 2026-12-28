# SPDX-License-Identifier: GPL-3.0-or-later
class_name StructureFactory
extends RefCounted
## Baut Gebäude und Lager. Das Tor liegt vorne, also bei +z, denn dort lässt die Simulation neue
## Fahrzeuge herausfahren.

const CELL := Battlefield.CELL
const GATE := Vector2(5.2, 4.2)
## Drehpunkt des Schwengels der Ölpumpe.
const BEAM_PIVOT := Vector3(3.6, 5.0, 4.6)
const SURFACE := preload("res://scripts/building.gdshader")
const FITTING := preload("res://scripts/fitting.gdshader")

static var _crate: ArrayMesh
## Trümmerhaufen nach Fläche des Gebäudes. Nur die Materialien unterscheiden sich je Fraktion.
static var _rubble: Dictionary[Vector2, MeshKit] = {}


## Modell eines Gebäudes: `pad` bleibt stehen, `body` wächst beim Bau heraus, `scaffold` ist nur
## währenddessen zu sehen, `rubble` erst nach der Zerstörung. `size` ist die Fläche in Metern. `smoke`
## sind die Kamine. Auf
## bewaffneten Gebäuden steht der Turm der Einheit `carrier`, mit denselben Angaben wie in
## `VehicleFactory.build`.
static func build(id: String, size: Vector2, faction: int, carrier := "") -> Dictionary:
	var materials := _materials(VehicleFactory.PAINT[faction].base)
	var kit := MeshKit.new()
	var height := 0.0
	var smoke: Array[Vector3] = []
	match id:
		"headquarters":
			height = _headquarters(kit, size)
		"supply_centre":
			height = _supply_centre(kit, size)
		"power_plant":
			height = _power_plant(kit, size, smoke)
		"vehicle_factory":
			height = _vehicle_factory(kit, size, smoke)
		"barracks":
			height = _barracks(kit, size)
		"workshop":
			height = ServiceBuildings.workshop(kit, size)
		"research_centre":
			height = ServiceBuildings.research_centre(kit, size)
		"airfield":
			height = _airfield(kit, size)
		"anti_tank_post", "air_defence_post":
			height = _post(kit, size)
		"oil_derrick":
			height = _oil_derrick(kit, size)
		"drop_zone":
			height = _drop_zone(kit, size)
		"pipeline":
			height = 1.0
			kit = pipe_run([Vector3(-6.0, 0.15, 1.6), Vector3(0.0, 0.15, 0.0), Vector3(6.0, 0.15, -1.6)], 0.34, 0.62)
	var model := {
		pad = _pad(size).finish(materials),
		body = kit.finish(materials),
		scaffold = _scaffold(size, height).finish(materials),
		rubble = _debris(size).finish(materials),
		height = height,
		size = size,
		smoke = smoke,
	}
	if id == "barracks":
		model.annex_floor = ServiceBuildings.ANNEX_FLOOR
		model.annex = ServiceBuildings.hospital(size).finish(materials)
	if id == "oil_derrick":
		model.beam = _walking_beam().finish(materials)
		model.pivot = BEAM_PIVOT
	if carrier:
		var paints := VehicleFactory.paints(faction)
		var is_turret := carrier in AirDefenceFactory.TURRETS
		model.merge(AirDefenceFactory.turret(carrier, paints) if is_turret else SquadFactory.emplacement(paints))
		model.mount = Vector3(0.0, 1.45, 0.0)
	return model


static func depot_yard(size: Vector2) -> ArrayMesh:
	var kit := _pad(size)
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			_floodlight(kit, Vector3(x * (size.x / 2.0 - 0.6), 0.0, z * (size.y / 2.0 - 0.6)), -x)
	return kit.finish(_materials(Color(0.45, 0.43, 0.36)))


static func crate() -> ArrayMesh:
	if not _crate:
		var kit := MeshKit.new()
		kit.box(&"wood", Vector3(1.3, 0.95, 1.3), Vector3(0.0, 0.58, 0.0))
		for z: float in [-0.5, 0.5]:
			kit.box(&"pallet", Vector3(1.35, 0.12, 0.2), Vector3(0.0, 0.06, z))
		# Bretter und Eckleisten
		for side: float in [-1.0, 1.0]:
			for y: float in [0.2, 0.96]:
				kit.box(&"pallet", Vector3(1.34, 0.1, 0.04), Vector3(0.0, y, side * 0.66), Vector3.ZERO, 0.01)
				kit.box(&"pallet", Vector3(0.04, 0.1, 1.34), Vector3(side * 0.66, y, 0.0), Vector3.ZERO, 0.01)
			for x: float in [-0.6, 0.6]:
				kit.box(&"pallet", Vector3(0.1, 0.9, 0.04), Vector3(x, 0.58, side * 0.66), Vector3.ZERO, 0.01)
		for x: float in [-0.35, 0.35]:
			kit.box(&"strap", Vector3(0.07, 0.98, 1.4), Vector3(x, 0.58, 0.0), Vector3.ZERO, 0.01)
		_crate = kit.finish({
			&"wood": Landscapes.surface("bark", Color(1.05, 0.95, 0.68), 2.4),
			&"pallet": Landscapes.surface("bark", Color(0.8, 0.66, 0.46), 1.7),
			&"strap": _plain(Color(0.12, 0.13, 0.11)),
		})
	return _crate


static func pipe_materials() -> Dictionary[StringName, Material]:
	return _materials(Color(0.45, 0.43, 0.36))


## Zwei Rohre nebeneinander entlang einer Linie am Boden, mit Flanschen, Schwellen und einer
## Farbmarke in der Mitte.
static func pipe_run(line: PackedVector3Array, radius: float, gap: float) -> MeshKit:
	var kit := MeshKit.new()
	var side := (line[-1] - line[0]).cross(Vector3.UP).normalized() * gap
	var lift := Vector3.UP * (radius + 0.1)
	for flank: float in [-1.0, 1.0]:
		var run := PackedVector3Array()
		for point in line:
			run.append(point + side * flank + lift)
		kit.pipe(&"steel", radius, run, 10)
		for i in [0, run.size() - 1]:
			var way := run[-1] - run[0]
			kit.tube(&"metal", radius * 1.35, 0.16, run[i], way, -1.0, 12)
	for i in line.size() - 1:
		var way := line[i + 1] - line[i]
		var turn := Vector3(0.0, -atan2(way.z, way.x), 0.0)
		kit.box(&"wood", Vector3(0.28, 0.22, gap * 2.0 + radius * 3.4), (line[i] + line[i + 1]) / 2.0 + Vector3.UP * 0.06, turn, 0.03)
		if i == (line.size() - 1) / 2:
			for flank: float in [-1.0, 1.0]:
				kit.tube(&"team", radius * 1.08, 0.55, (line[i] + line[i + 1]) / 2.0 + side * flank + lift, way, -1.0, 12)
	return kit


## Pflöcke und Absperrband, solange die Rohre noch fehlen.
static func pipe_stakes(line: PackedVector3Array) -> MeshKit:
	var kit := MeshKit.new()
	var side := (line[-1] - line[0]).cross(Vector3.UP).normalized() * 0.9
	for flank: float in [-1.0, 1.0]:
		var tape := PackedVector3Array()
		for point in line:
			tape.append(point + side * flank + Vector3.UP * 0.8)
			kit.tube(&"stripe", 0.05, 1.0, point + side * flank + Vector3.UP * 0.4, Vector3.UP, -1.0, 6)
		kit.pipe(&"red", 0.03, tape, 4)
	return kit


## Verschlossene Bohrung auf einem freien Ölfeld, dazu vier Pflöcke mit Fähnchen.
static func wellhead() -> ArrayMesh:
	var kit := MeshKit.new()
	kit.tube(&"concrete", 1.3, 0.5, Vector3(0.0, 0.1, 0.0), Vector3.UP, 1.2, 16)
	kit.tube(&"metal", 0.32, 2.0, Vector3(0.0, 1.2, 0.0), Vector3.UP, 0.26, 12)
	for y: float in [0.6, 1.3, 2.1]:
		kit.tube(&"steel", 0.5, 0.14, Vector3(0.0, y, 0.0), Vector3.UP, -1.0, 14)
	kit.tube(&"metal", 0.18, 1.7, Vector3(0.0, 1.65, 0.0), Vector3.RIGHT, -1.0, 10)
	for x: float in [-0.95, 0.95]:
		kit.tube(&"red", 0.42, 0.07, Vector3(x, 1.65, 0.0), Vector3.RIGHT, -1.0, 14)
	kit.tube(&"red", 0.42, 0.07, Vector3(0.0, 2.45, 0.0), Vector3.UP, -1.0, 14)
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			var at := Vector3(x, 0.0, z) * 7.5
			kit.tube(&"stripe", 0.06, 2.4, at + Vector3.UP * 0.9, Vector3.UP, -1.0, 6)
			kit.box(&"red", Vector3(0.8, 0.45, 0.03), at + Vector3(0.42, 1.85, 0.0), Vector3(0.0, 0.3 * x * z, 0.0), 0.004)
	return kit.finish(pipe_materials())


## Rechteckiger Rahmen am Boden, zeigt die Auswahl an.
static func frame(size: Vector2) -> ArrayMesh:
	var kit := MeshKit.new()
	for side: float in [-0.5, 0.5]:
		kit.box(&"line", Vector3(size.x + 0.3, 0.08, 0.3), Vector3(0.0, 0.0, size.y * side))
		kit.box(&"line", Vector3(0.3, 0.08, size.y + 0.3), Vector3(size.x * side, 0.0, 0.0))
	return kit.finish({&"line": _plain(Color.WHITE)})


static func _materials(paint: Color) -> Dictionary[StringName, Material]:
	return {
		&"slab": _surface("slabs", Color(1.15, 1.12, 1.05), 4.0, 0.0, 0.7),
		&"concrete": _surface("concrete", Color(1.1, 1.08, 1.02), 5.0, 0.0, 0.8),
		&"wall": _surface("cladding", paint.lerp(Color(0.62, 0.6, 0.55), 0.35), 2.2, 0.9, 0.9),
		&"roof": _surface("cladding", paint.lerp(Color(0.33, 0.34, 0.33), 0.55), 3.0, 0.9, 0.5),
		&"tar": _surface("asphalt", Color(0.85, 0.85, 0.83), 3.0, 0.0, 0.6),
		&"paint": _surface("cladding", paint, 1.8, 0.95, 0.9),
		&"dark": _fitting(Color(0.03, 0.03, 0.03)),
		&"metal": _surface("worn_metal", Color(0.36, 0.37, 0.38), 1.6, 0.9, 0.6, 0.5),
		&"steel": _surface("worn_metal", Color(0.55, 0.56, 0.57), 2.0, 0.9, 0.7, 0.4),
		&"glass": _fitting(Color(0.05, 0.085, 0.11), 0.07, 0.5, true),
		&"lamp": _fitting(Color(0.85, 0.85, 0.8), 0.2),
		&"mark": _fitting(Color(0.72, 0.72, 0.68), 0.8),
		&"cloth": _surface("bark", Color(0.62, 0.58, 0.44), 1.1, 0.95, 0.5),
		&"stripe": _surface("scratched", Color(0.72, 0.5, 0.07), 1.5, 0.95, 0.7),
		&"red": _surface("scratched", Color(0.55, 0.09, 0.06), 1.5, 0.95, 0.7),
		&"wood": _surface("bark", Color(0.8, 0.66, 0.46), 1.7, 0.0, 0.5),
		&"sand": _surface("desert", Color(0.95, 0.92, 0.85), 2.0, 0.0, 0.3),
		&"white": _surface("cladding", Color(0.86, 0.87, 0.85), 2.4, 0.92, 0.55),
		&"shell": _surface("concrete", Color(0.9, 0.91, 0.9), 6.0, 0.95, 0.45),
		&"green": _fitting(Color(0.03, 0.3, 0.16), 0.75),
		&"rubber": _fitting(Color(0.035, 0.035, 0.037), 0.95),
		&"solar": _fitting(Color(0.02, 0.035, 0.11), 0.16, 0.4, true),
		&"team": team_material(Color.WHITE),
	}


## Farbe des Spielers an Gebäuden
static func team_material(color: Color) -> ShaderMaterial:
	var material := _fitting(color, 0.6)
	material.set_shader_parameter("glow", 0.25)
	return material


## `repaint` 1 streicht die Vorlage in der Farbe an, 0 tönt sie nur.
static func _surface(
	picture: String, tint: Color, size: float, repaint: float, grime: float, metal := 0.0
) -> ShaderMaterial:
	var material := Landscapes.surface(picture, tint, size)
	material.shader = SURFACE
	material.set_shader_parameter("repaint", repaint)
	material.set_shader_parameter("grime", grime)
	material.set_shader_parameter("metal", metal)
	return material


## Einfarbiges Teil eines Gebäudes. Scheiben (`glass`) zerbrechen bei Schäden.
static func _fitting(color: Color, roughness := 0.9, metallic := 0.0, glass := false) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = FITTING
	material.set_shader_parameter("color", color)
	material.set_shader_parameter("roughness", roughness)
	material.set_shader_parameter("metallic", metallic)
	material.set_shader_parameter("glass", glass)
	return material


static func _plain(color: Color, roughness := 0.9, metallic := 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	material.metallic = metallic
	return material


static func _pad(size: Vector2) -> MeshKit:
	var kit := MeshKit.new()
	# Bis tief in den Boden, damit am Hang kein Spalt entsteht
	kit.box(&"slab", Vector3(size.x, 1.5, size.y), Vector3(0.0, -0.6, 0.0), Vector3.ZERO, 0.08)
	return kit


static func _floodlight(kit: MeshKit, at: Vector3, facing: float) -> void:
	kit.tube(&"metal", 0.09, 5.6, at + Vector3.UP * 2.8, Vector3.UP, 0.06, 8)
	kit.box(&"concrete", Vector3(0.5, 0.4, 0.5), at + Vector3.UP * 0.3)
	kit.box(&"metal", Vector3(0.1, 0.1, 1.0), at + Vector3(0.0, 5.5, 0.0))
	for z: float in [-0.3, 0.3]:
		kit.box(&"metal", Vector3(0.22, 0.3, 0.4), at + Vector3(facing * 0.16, 5.5, z), Vector3(0, 0, -0.5 * facing))
		kit.box(&"lamp", Vector3(0.03, 0.22, 0.32), at + Vector3(facing * 0.28, 5.44, z), Vector3(0, 0, -0.5 * facing), 0.005)


## Halle, die vorne ein offenes Tor hat und innen hohl ist, damit Fahrzeuge herausfahren können.
static func _hall(kit: MeshKit, at: Vector3, size: Vector3) -> void:
	var wing := (size.x - GATE.x) / 2.0
	var front := at.z + size.z / 2.0
	for side: float in [-1.0, 1.0]:
		var x := at.x + side * (GATE.x + wing) / 2.0
		kit.box(&"wall", Vector3(wing, size.y, size.z), Vector3(x, size.y / 2.0, at.z), Vector3.ZERO, 0.05)
		# Betonsockel, Eckstützen und Regenrohre
		kit.box(&"concrete", Vector3(wing + 0.16, 0.9, size.z + 0.16), Vector3(x, 0.5, at.z), Vector3.ZERO, 0.04)
		for z: float in [-0.5, 0.5]:
			var corner := Vector3(at.x + side * size.x / 2.0, size.y / 2.0, at.z + z * size.z)
			kit.box(&"metal", Vector3(0.3, size.y, 0.3), corner)
			kit.tube(&"steel", 0.07, size.y, corner + Vector3(side * 0.08, 0.0, -signf(z) * 0.6), Vector3.UP, -1.0, 8)
		var bays := maxi(int(size.z / 3.2), 2)
		for i in range(1, bays):
			kit.box(&"metal", Vector3(0.14, size.y, 0.22), Vector3(at.x + side * (size.x / 2.0 + 0.04), size.y / 2.0, at.z + (i / float(bays) - 0.5) * size.z))
		# Warnstreifen und Rammschutz links und rechts vom Tor
		var post := Vector3(at.x + side * (GATE.x / 2.0 + 0.2), 0.0, front)
		for i in 7:
			kit.box(&"stripe" if i % 2 == 0 else &"dark", Vector3(0.35, GATE.y / 7.0, 0.08), post + Vector3(0, GATE.y * (i + 0.5) / 7.0, 0.04), Vector3.ZERO, 0.01)
		kit.tube(&"stripe", 0.13, 1.1, post + Vector3(side * 0.25, 0.7, 0.8), Vector3.UP, -1.0, 12)
		kit.box(&"lamp", Vector3(0.3, 0.12, 0.2), post + Vector3(0.0, GATE.y + 0.7, 0.18))
	kit.box(&"wall", Vector3(GATE.x, size.y - GATE.y, size.z), Vector3(at.x, (size.y + GATE.y) / 2.0, at.z))
	kit.box(&"wall", Vector3(GATE.x, GATE.y, 0.5), Vector3(at.x, GATE.y / 2.0, at.z - size.z / 2.0 + 0.25))
	kit.box(&"tar", Vector3(GATE.x, 0.05, size.z - 0.5), Vector3(at.x, 0.18, at.z + 0.2))
	# Rolltor, halb aufgewickelt
	kit.tube(&"metal", 0.36, GATE.x + 0.5, Vector3(at.x, GATE.y + 0.3, front + 0.1), Vector3.RIGHT, -1.0, 14)
	for i in 3:
		kit.box(&"steel", Vector3(GATE.x, 0.16, 0.06), Vector3(at.x, GATE.y - 0.08 - i * 0.18, front - 0.05), Vector3.ZERO, 0.02)
	kit.box(&"team", Vector3(size.x * 0.98, 0.34, 0.06), Vector3(at.x, size.y - 0.5, front + 0.03), Vector3.ZERO, 0.01)


static func _windows(kit: MeshKit, from: Vector3, to: Vector3, count: int) -> void:
	for i in count:
		var at := from.lerp(to, i / maxf(count - 1.0, 1.0))
		kit.box(&"metal", Vector3(1.12, 0.92, 0.06), at, Vector3.ZERO, 0.015)
		kit.box(&"glass", Vector3(0.94, 0.74, 0.04), at + Vector3.BACK * 0.02, Vector3.ZERO, 0.005)
		kit.box(&"metal", Vector3(0.05, 0.74, 0.06), at + Vector3.BACK * 0.02, Vector3.ZERO, 0.005)
		kit.box(&"concrete", Vector3(1.2, 0.07, 0.18), at + Vector3(0, -0.5, 0.06), Vector3.ZERO, 0.01)


## Lüftungsgerät auf dem Dach.
static func _air_unit(kit: MeshKit, at: Vector3, size := Vector3(1.6, 1.0, 1.3)) -> void:
	kit.box(&"steel", size, at + Vector3.UP * (size.y / 2.0 + 0.1), Vector3.ZERO, 0.05)
	kit.tube(&"dark", size.z * 0.36, 0.04, at + Vector3.UP * (size.y + 0.12), Vector3.UP, -1.0, 16)
	for i in 4:
		kit.box(&"metal", Vector3(size.z * 0.68, 0.03, 0.06), at + Vector3.UP * (size.y + 0.15), Vector3(0, i * PI / 4.0, 0), 0.005)
	for i in 4:
		kit.box(&"dark", Vector3(size.x * 0.8, 0.06, 0.03), at + Vector3(0.0, 0.3 + i * size.y * 0.2, size.z / 2.0 + 0.005), Vector3.ZERO, 0.005)
	kit.pipe(&"metal", 0.09, [at + Vector3(size.x * 0.5, 0.4, 0), at + Vector3(size.x * 0.5 + 0.5, 0.4, 0), at + Vector3(size.x * 0.5 + 0.5, 0.0, 0)], 8)


## Flachdach mit Brüstung.
static func _flat_roof(kit: MeshKit, at: Vector3, size: Vector2) -> void:
	kit.box(&"tar", Vector3(size.x, 0.16, size.y), at + Vector3.UP * 0.05)
	for side: float in [-0.5, 0.5]:
		kit.box(&"concrete", Vector3(size.x + 0.3, 0.55, 0.22), at + Vector3(0.0, 0.2, size.y * side), Vector3.ZERO, 0.04)
		kit.box(&"concrete", Vector3(0.22, 0.55, size.y + 0.3), at + Vector3(size.x * side, 0.2, 0.0), Vector3.ZERO, 0.04)


## Schutzwall aus gefüllten Drahtkörben.
static func _barrier(kit: MeshKit, from: Vector3, to: Vector3) -> void:
	var count := maxi(int(from.distance_to(to) / 1.15), 1)
	for i in count:
		var at := from.lerp(to, (i + 0.5) / count)
		kit.box(&"sand", Vector3(1.1, 1.3, 1.1), at + Vector3.UP * 0.75, Vector3.ZERO, 0.12)
		for y: float in [0.2, 1.36]:
			kit.box(&"metal", Vector3(1.13, 0.03, 1.13), at + Vector3.UP * y, Vector3.ZERO, 0.005)


static func _barrels(kit: MeshKit, at: Vector3) -> void:
	for i in 5:
		var spot := at + Vector3((i % 3) * 0.68, 0.6, floorf(i / 3.0) * 0.68 + (i % 2) * 0.06)
		var paint: StringName = [&"red", &"metal", &"paint", &"metal", &"red"][i]
		kit.tube(paint, 0.29, 0.88, spot, Vector3.UP, -1.0, 14)
		for y: float in [-0.15, 0.15]:
			kit.tube(paint, 0.305, 0.03, spot + Vector3.UP * y, Vector3.UP, -1.0, 14)


static func _headquarters(kit: MeshKit, size: Vector2) -> float:
	var hall := Vector3(size.x * 0.84, 5.4, size.y * 0.72)
	_hall(kit, Vector3(0.0, 0.0, 0.4), hall)
	var front := 0.4 + hall.z / 2.0
	for side: float in [-1.0, 1.0]:
		_windows(kit, Vector3(side * 3.9, 2.7, front + 0.03), Vector3(side * 7.4, 2.7, front + 0.03), 3)
		_barrier(kit, Vector3(side * size.x * 0.46, 0.0, front - 1.0), Vector3(side * size.x * 0.46, 0.0, front + 2.4))
	_flat_roof(kit, Vector3(0.0, hall.y, 0.4), Vector2(hall.x, hall.z))
	# Obergeschoss mit Lagezentrum
	var upper := Vector3(size.x * 0.5, 3.2, size.y * 0.42)
	var at := Vector3(-size.x * 0.1, hall.y + upper.y / 2.0, -1.4)
	kit.box(&"concrete", upper, at, Vector3.ZERO, 0.06)
	_flat_roof(kit, at + Vector3.UP * upper.y / 2.0, Vector2(upper.x, upper.z))
	kit.box(&"glass", Vector3(upper.x * 0.92, 1.0, 0.06), at + Vector3(0.0, 0.3, upper.z / 2.0 + 0.01), Vector3.ZERO, 0.01)
	for i in 9:
		kit.box(&"metal", Vector3(0.09, 1.1, 0.12), at + Vector3(upper.x * 0.92 * (i / 8.0 - 0.5), 0.3, upper.z / 2.0 + 0.02), Vector3.ZERO, 0.01)
	for y: float in [-0.26, 0.86]:
		kit.box(&"metal", Vector3(upper.x * 0.94, 0.1, 0.16), at + Vector3(0.0, y, upper.z / 2.0 + 0.02), Vector3.ZERO, 0.02)
	# Satellitenschüssel auf Drehgestell und Funkmast mit Abspannung
	var dish := Vector3(size.x * 0.3, hall.y + 0.2, -2.0)
	kit.tube(&"metal", 0.3, 1.3, dish + Vector3.UP * 0.65, Vector3.UP, 0.22, 14)
	var aim := Vector3(0.35, 0.75, 1.0).normalized()
	var hub := dish + Vector3(0.0, 1.8, 0.15)
	for i in 4:
		kit.tube(&"steel", 0.35 + i * 0.42, 0.14, hub + aim * (0.03 + i * i * 0.045), aim, 0.35 + (i + 1) * 0.42, 24)
	for i in 3:
		var turn := i * TAU / 3.0
		var rim := hub + aim.cross(Vector3.UP).normalized().rotated(aim, turn) * 1.7 + aim * 0.6
		kit.pipe(&"metal", 0.025, [rim, hub + aim * 1.7], 5)
	kit.ball(&"metal", Vector3.ONE * 0.16, hub + aim * 1.7, 10)
	var mast := Vector3(-size.x * 0.36, hall.y, -size.y * 0.24)
	for i in 3:
		var foot := Vector3(cos(i * TAU / 3.0), 0.0, sin(i * TAU / 3.0)) * 0.32
		kit.tube(&"metal", 0.045, 8.0, mast + foot * 0.6 + Vector3.UP * 4.0, Vector3(-foot.x * 0.08, 1.0, -foot.z * 0.08), -1.0, 6)
	for i in 14:
		var turn := i * TAU / 3.0
		var a := Vector3(cos(turn), 0.0, sin(turn)) * 0.24
		var b := Vector3(cos(turn + TAU / 3.0), 0.0, sin(turn + TAU / 3.0)) * 0.24
		kit.pipe(&"metal", 0.02, [mast + a + Vector3.UP * i * 0.56, mast + b + Vector3.UP * (i + 1) * 0.56], 4)
	for i in 3:
		kit.box(&"metal", Vector3(1.6 - i * 0.4, 0.06, 0.06), mast + Vector3.UP * (4.4 + i * 1.3))
		kit.box(&"steel", Vector3(0.14, 1.0, 0.24), mast + Vector3(0.35 - i * 0.35, 6.4, 0.3 * (i - 1)), Vector3.ZERO, 0.03)
	kit.ball(&"red", Vector3.ONE * 0.1, mast + Vector3.UP * 8.1, 8)
	_air_unit(kit, Vector3(2.4, hall.y + 0.1, 4.2))
	_air_unit(kit, Vector3(5.2, hall.y + 0.1, 4.2))
	_air_unit(kit, at + Vector3(-1.4, upper.y / 2.0 + 0.1, 0.0), Vector3(2.0, 0.8, 1.5))
	_barrels(kit, Vector3(-size.x * 0.45, 0.0, -size.y * 0.42))
	return hall.y + 8.2


static func _supply_centre(kit: MeshKit, size: Vector2) -> float:
	var hall := Vector3(size.x * 0.62, 5.6, size.y * 0.7)
	var at := Vector3(0.0, 0.0, 0.6)
	_hall(kit, at, hall)
	# Tonnendach
	var arch := PackedVector2Array()
	for i in 9:
		var turn := lerpf(0.0, PI, i / 8.0)
		arch.append(Vector2(cos(turn) * (hall.x / 2.0 + 0.25), hall.y + sin(turn) * 1.7))
	kit.side_profile(&"roof", arch, hall.z + 0.5, at.z, 0.05)
	for i in 3:
		kit.tube(&"steel", 0.32, 0.5, Vector3(0.0, hall.y + 1.8, at.z + (i - 1) * 3.6), Vector3.UP, 0.2, 14)
	# Container auf beiden Seiten
	for side: float in [-1.0, 1.0]:
		var x := side * size.x * 0.41
		for i in 3:
			var paint: StringName = [&"paint", &"red", &"roof"][(i + int(side > 0.0)) % 3]
			for level in 2 if i == 1 else 1:
				_container(kit, paint if level == 0 else &"steel", Vector3(x, 0.15 + level * 2.5, -5.4 + i * 5.0))
	# Portalkran
	for x: float in [-hall.x * 0.42, hall.x * 0.42]:
		for z: float in [-3.7, -2.3]:
			kit.pipe(&"stripe", 0.09, [Vector3(x, hall.y + 0.3, z), Vector3(x, hall.y + 4.4, -3.0 + (z + 3.0) * 0.35)], 8)
	kit.box(&"stripe", Vector3(hall.x * 1.3, 0.45, 0.16), Vector3(0.0, hall.y + 4.5, -3.25))
	kit.box(&"stripe", Vector3(hall.x * 1.3, 0.45, 0.16), Vector3(0.0, hall.y + 4.5, -2.75))
	kit.box(&"metal", Vector3(1.0, 0.6, 0.9), Vector3(2.2, hall.y + 4.75, -3.0))
	kit.pipe(&"metal", 0.025, [Vector3(2.2, hall.y + 4.5, -3.0), Vector3(2.2, hall.y + 2.6, -3.0)], 5)
	kit.box(&"stripe", Vector3(0.3, 0.4, 0.2), Vector3(2.2, hall.y + 2.5, -3.0))
	_floodlight(kit, Vector3(-size.x * 0.46, 0.0, size.y * 0.45), 1.0)
	_floodlight(kit, Vector3(size.x * 0.46, 0.0, size.y * 0.45), -1.0)
	return hall.y + 5.0


static func _container(kit: MeshKit, paint: StringName, at: Vector3) -> void:
	kit.box(paint, Vector3(2.4, 2.4, 4.4), at + Vector3.UP * 1.2, Vector3.ZERO, 0.04)
	for x: float in [-1.2, 1.2]:
		for z: float in [-2.2, 2.2]:
			kit.box(&"metal", Vector3(0.16, 2.44, 0.16), at + Vector3(x, 1.2, z))
	for x: float in [-0.75, -0.3, 0.3, 0.75]:
		kit.tube(&"steel", 0.025, 2.2, at + Vector3(x, 1.2, 2.24), Vector3.UP, -1.0, 6)


## Gasturbinenkraftwerk: zwei Turbinen mit Kaminen, davor die Umspannanlage.
static func _power_plant(kit: MeshKit, size: Vector2, smoke: Array[Vector3]) -> float:
	for side: float in [-1.0, 1.0]:
		var x := side * size.x * 0.22
		kit.box(&"wall", Vector3(5.4, 3.6, 10.0), Vector3(x, 1.95, -2.6), Vector3.ZERO, 0.05)
		kit.box(&"concrete", Vector3(5.6, 0.7, 10.2), Vector3(x, 0.4, -2.6), Vector3.ZERO, 0.04)
		_flat_roof(kit, Vector3(x, 3.75, -2.6), Vector2(5.4, 10.0))
		kit.box(&"team", Vector3(5.3, 0.3, 0.05), Vector3(x, 3.25, 2.43), Vector3.ZERO, 0.01)
		for i in 9:
			kit.box(&"metal", Vector3(4.2, 0.07, 0.14), Vector3(x, 0.95 + i * 0.22, 2.44), Vector3(0.5, 0, 0), 0.01)
		kit.box(&"dark", Vector3(4.2, 2.0, 0.04), Vector3(x, 1.8, 2.41), Vector3.ZERO, 0.01)
		# Ansaugung mit Lamellen
		kit.box(&"steel", Vector3(3.6, 2.2, 3.0), Vector3(x, 5.0, 0.4), Vector3.ZERO, 0.06)
		kit.box(&"dark", Vector3(3.3, 1.9, 0.04), Vector3(x, 5.0, 1.91), Vector3.ZERO, 0.01)
		for i in 8:
			kit.box(&"steel", Vector3(3.3, 0.05, 0.22), Vector3(x, 4.2 + i * 0.23, 1.96), Vector3(0.6, 0, 0), 0.01)
		# Turbine und Abgaskamin mit Flanschen, Laufsteg und Leiter
		kit.tube(&"steel", 1.0, 3.2, Vector3(x, 4.7, -2.5), Vector3.BACK, 0.75, 20)
		for i in 4:
			kit.tube(&"metal", 1.08 - i * 0.07, 0.1, Vector3(x, 4.7, -3.7 + i * 0.85), Vector3.BACK, -1.0, 20)
		kit.tube(&"steel", 1.25, 8.5, Vector3(x, 7.0, -5.6), Vector3.UP, 1.05, 24)
		for y: float in [4.6, 6.6, 8.6]:
			kit.tube(&"metal", 1.28 - (y - 4.6) * 0.022, 0.12, Vector3(x, y, -5.6), Vector3.UP, -1.0, 24)
		kit.tube(&"metal", 1.75, 0.08, Vector3(x, 9.2, -5.6), Vector3.UP, -1.0, 20)
		for i in 10:
			var turn := i * TAU / 10.0
			kit.tube(&"stripe", 0.02, 0.9, Vector3(x + cos(turn) * 1.7, 9.65, -5.6 + sin(turn) * 1.7), Vector3.UP, -1.0, 5)
		for i in 10:
			var a := i * TAU / 10.0
			var b := (i + 1) * TAU / 10.0
			kit.pipe(&"stripe", 0.02, [Vector3(x + cos(a) * 1.7, 10.1, -5.6 + sin(a) * 1.7), Vector3(x + cos(b) * 1.7, 10.1, -5.6 + sin(b) * 1.7)], 4)
		kit.tube(&"red", 1.1, 0.5, Vector3(x, 10.5, -5.6), Vector3.UP, 1.08, 24)
		kit.tube(&"dark", 0.9, 0.06, Vector3(x, 11.24, -5.6), Vector3.UP, -1.0, 24)
		smoke.append(Vector3(x, 11.5, -5.6))
		# Rohrbrücke zwischen den Häusern
		kit.pipe(&"steel", 0.22, [Vector3(x - side * 2.6, 3.0, -4.6), Vector3(x - side * 3.6, 3.0, -4.6), Vector3(x - side * 3.6, 0.5, -4.6)], 12)
	kit.tube(&"steel", 1.0, 4.6, Vector3(0.0, 1.5, -6.0), Vector3.BACK, -1.0, 20)
	for i in 3:
		_transformer(kit, Vector3((i - 1) * 4.6, 0.0, 6.0))
	for x: float in [-7.6, 7.6]:
		for z: float in [7.0, 7.8]:
			kit.pipe(&"metal", 0.07, [Vector3(x, 0.0, z), Vector3(x, 6.8, 7.4)], 6)
	kit.box(&"metal", Vector3(15.8, 0.2, 0.2), Vector3(0.0, 6.7, 7.4))
	for i in 7:
		kit.pipe(&"concrete", 0.07, [Vector3((i - 3) * 2.2, 6.6, 7.4), Vector3((i - 3) * 2.2, 6.0, 7.4)], 8)
		if i < 6:
			kit.pipe(&"dark", 0.02, [Vector3((i - 3) * 2.2, 6.0, 7.4), Vector3((i - 2.5) * 2.2, 5.7, 7.4), Vector3((i - 2) * 2.2, 6.0, 7.4)], 4)
	return 11.4


static func _transformer(kit: MeshKit, at: Vector3) -> void:
	kit.box(&"concrete", Vector3(3.0, 0.3, 2.6), at + Vector3.UP * 0.25)
	kit.box(&"metal", Vector3(2.2, 1.8, 1.5), at + Vector3.UP * 1.3, Vector3.ZERO, 0.06)
	for side: float in [-1.0, 1.0]:
		for fin in 9:
			kit.box(&"metal", Vector3(0.05, 1.5, 0.36), at + Vector3(-0.95 + fin * 0.237, 1.25, side * 0.92), Vector3.ZERO, 0.01)
	kit.tube(&"metal", 0.24, 1.5, at + Vector3(0.0, 2.6, -0.45), Vector3.RIGHT, -1.0, 14)
	for j in 3:
		var foot := at + Vector3((j - 1) * 0.7, 2.2, 0.25)
		for ring in 5:
			kit.tube(&"red", 0.13 - ring * 0.012, 0.09, foot + Vector3.UP * (0.12 + ring * 0.17), Vector3.UP, 0.08, 10)
		kit.tube(&"steel", 0.035, 1.1, foot + Vector3.UP * 0.55, Vector3.UP, -1.0, 6)
		kit.pipe(&"dark", 0.02, [foot + Vector3.UP * 1.1, foot + Vector3(0.0, 2.6, 0.6), Vector3(foot.x, 5.7, 7.4)], 4)


static func _vehicle_factory(kit: MeshKit, size: Vector2, smoke: Array[Vector3]) -> float:
	var hall := Vector3(size.x * 0.88, 6.2, size.y * 0.74)
	var at := Vector3(0.0, 0.0, 0.6)
	_hall(kit, at, hall)
	# Sheddach mit Oberlichtern
	var bays := 5
	var width := hall.x / bays
	for i in bays:
		var left := -hall.x / 2.0 + i * width
		kit.side_profile(&"roof", [
			Vector2(left, hall.y), Vector2(left + width, hall.y), Vector2(left + width, hall.y + 0.5),
			Vector2(left + 0.3, hall.y + 2.2), Vector2(left, hall.y + 2.2),
		], hall.z, at.z, 0.04)
		kit.box(&"glass", Vector3(0.05, 1.2, hall.z * 0.92), Vector3(left - 0.02, hall.y + 1.35, at.z), Vector3.ZERO, 0.005)
		for j in 9:
			kit.box(&"metal", Vector3(0.09, 1.3, 0.08), Vector3(left - 0.03, hall.y + 1.35, at.z + hall.z * 0.92 * (j / 8.0 - 0.5)), Vector3.ZERO, 0.01)
		kit.tube(&"steel", 0.3, 0.6, Vector3(left + width * 0.6, hall.y + 1.5, at.z - hall.z * 0.25), Vector3.UP, 0.34, 14)
	for x: float in [-hall.x * 0.32, hall.x * 0.32]:
		_windows(kit, Vector3(x - 2.4, 3.5, at.z + hall.z / 2.0 + 0.03), Vector3(x + 2.4, 3.5, at.z + hall.z / 2.0 + 0.03), 4)
	for i in 2:
		var chimney := Vector3(-hall.x * 0.38 + i * 2.3, 0.0, -hall.z / 2.0 - 0.5)
		kit.tube(&"concrete", 0.75, 12.0, chimney + Vector3.UP * 6.0, Vector3.UP, 0.55, 18)
		for y: float in [3.0, 6.0, 9.0]:
			kit.tube(&"metal", 0.78 - y * 0.0165, 0.12, chimney + Vector3.UP * y, Vector3.UP, -1.0, 18)
		kit.tube(&"red", 0.61, 0.8, chimney + Vector3.UP * 10.9, Vector3.UP, 0.59, 18)
		kit.tube(&"dark", 0.45, 0.04, chimney + Vector3.UP * 12.01, Vector3.UP, -1.0, 18)
		smoke.append(chimney + Vector3.UP * 12.2)
	# Tank mit Leitungen, Stapel aus Stahl, Fässer
	var tank := Vector3(hall.x * 0.3, 1.6, -hall.z / 2.0 - 0.9)
	kit.tube(&"steel", 1.1, 5.0, tank, Vector3.RIGHT, -1.0, 22)
	for x: float in [-1.6, 1.6]:
		kit.box(&"concrete", Vector3(0.5, 0.9, 1.8), tank + Vector3(x, -1.1, 0.0))
	kit.pipe(&"metal", 0.1, [tank + Vector3(0.0, 1.0, 0.0), tank + Vector3(0.0, 1.7, 0.0), tank + Vector3(0.0, 1.7, 1.4)], 8)
	for i in 6:
		kit.box(&"metal", Vector3(0.22, 0.2, 3.4), Vector3(hall.x * 0.5 + 0.55 + (i % 3) * 0.28, 0.27 + floorf(i / 3.0) * 0.22, 3.6), Vector3(0, (i - 3) * 0.02, 0), 0.01)
	_barrels(kit, Vector3(-size.x * 0.48, 0.0, size.y * 0.4))
	return 12.2


## Zwei Unterkünfte mit Satteldach, dazwischen der Appellplatz, über den die Trupps herauskommen.
static func _barracks(kit: MeshKit, size: Vector2) -> float:
	const WALL := 5.2
	var wing := Vector3(6.4, WALL, size.y * 0.84)
	for side: float in [-1.0, 1.0]:
		var x := side * (size.x / 2.0 - wing.x / 2.0 - 0.5)
		kit.box(&"wall", wing, Vector3(x, WALL / 2.0, -0.6), Vector3.ZERO, 0.05)
		kit.box(&"concrete", Vector3(wing.x + 0.16, 0.8, wing.z + 0.16), Vector3(x, 0.45, -0.6), Vector3.ZERO, 0.04)
		_gable(kit, Vector3(x, WALL, -0.6), Vector2(wing.x, wing.z), 1.9)
		# Stirnseite zum Tor, Fenster in zwei Geschossen auch zum Platz hin
		var front := -0.6 + wing.z / 2.0
		for y: float in [1.75, 3.9]:
			_windows(kit, Vector3(x - 1.8, y, front + 0.03), Vector3(x + 1.8, y, front + 0.03), 3)
			for i in 5:
				var at := Vector3(x - side * (wing.x / 2.0 + 0.03), y, -0.6 + (i - 2) * 3.0)
				kit.box(&"metal", Vector3(0.06, 0.92, 1.12), at, Vector3.ZERO, 0.015)
				kit.box(&"glass", Vector3(0.05, 0.74, 0.94), at - Vector3(side * 0.02, 0.0, 0.0), Vector3.ZERO, 0.005)
		kit.box(&"team", Vector3(wing.x * 0.96, 0.3, 0.06), Vector3(x, WALL - 0.25, front + 0.03), Vector3.ZERO, 0.01)
		_air_unit(kit, Vector3(x + side * 1.6, 0.05, front + 0.9), Vector3(1.2, 0.8, 0.9))
		_barrier(kit, Vector3(side * 2.9, 0.0, size.y * 0.45), Vector3(side * (size.x / 2.0 - 0.6), 0.0, size.y * 0.45))
		kit.box(&"stripe", Vector3(0.3, 1.1, 0.3), Vector3(side * 2.4, 0.7, size.y * 0.45))
	# Verbindungsbau mit Tür, davor der Fahnenmast
	var hall := Vector3(size.x - wing.x * 2.0 - 1.0, 3.6, 4.2)
	var back := -size.y / 2.0 + hall.z / 2.0 + 1.6
	kit.box(&"wall", hall, Vector3(0.0, hall.y / 2.0, back), Vector3.ZERO, 0.05)
	_flat_roof(kit, Vector3(0.0, hall.y, back), Vector2(hall.x, hall.z))
	kit.box(&"metal", Vector3(1.9, 2.4, 0.08), Vector3(0.0, 1.4, back + hall.z / 2.0 + 0.02), Vector3.ZERO, 0.02)
	kit.box(&"glass", Vector3(1.5, 0.7, 0.04), Vector3(0.0, 2.0, back + hall.z / 2.0 + 0.06), Vector3.ZERO, 0.005)
	kit.box(&"concrete", Vector3(2.8, 0.14, 1.4), Vector3(0.0, 2.9, back + hall.z / 2.0 + 0.6), Vector3.ZERO, 0.03)
	kit.box(&"tar", Vector3(hall.x, 0.06, size.y * 0.62), Vector3(0.0, 0.17, 1.6))
	kit.tube(&"steel", 0.07, 8.6, Vector3(-1.9, 4.3, back + 4.4), Vector3.UP, 0.04, 10)
	kit.box(&"team", Vector3(1.9, 1.1, 0.05), Vector3(-0.92, 7.9, back + 4.4), Vector3(0.0, 0.25, 0.0), 0.004)
	# Gepäck und Munitionskisten
	for i in 5:
		kit.box(&"paint", Vector3(0.9, 0.42, 0.55), Vector3(2.0, 0.42 + (i % 2) * 0.44, back + 3.4 + floorf(i / 2.0) * 0.75), Vector3(0.0, i * 0.07, 0.0), 0.02)
	return 9.0


## Satteldach, `at` ist die Mitte der Traufe.
static func _gable(kit: MeshKit, at: Vector3, size: Vector2, rise: float) -> void:
	var half := size.x / 2.0
	kit.side_profile(&"roof", [
		Vector2(at.x - half - 0.35, at.y - 0.1), Vector2(at.x + half + 0.35, at.y - 0.1), Vector2(at.x + half + 0.35, at.y + 0.08),
		Vector2(at.x, at.y + rise), Vector2(at.x - half - 0.35, at.y + 0.08),
	], size.y + 0.7, at.z, 0.04)
	kit.tube(&"metal", 0.12, size.y + 0.7, Vector3(at.x, at.y + rise, at.z), Vector3.BACK, -1.0, 8)
	for z: float in [-0.3, 0.12]:
		kit.box(&"concrete", Vector3(0.6, 1.3, 0.6), Vector3(at.x + half * 0.45, at.y + rise * 0.75, at.z + z * size.y))


## Landeplätze, eine Wartungshalle und ein Kontrollturm.
static func _airfield(kit: MeshKit, size: Vector2) -> float:
	kit.box(&"tar", Vector3(size.x - 0.8, 0.08, size.y - 0.8), Vector3(0.0, 0.17, 0.0), Vector3.ZERO, 0.02)
	for spot: Vector2 in [Vector2(-size.x * 0.22, size.y * 0.2), Vector2(size.x * 0.24, size.y * 0.2)]:
		var at := Vector3(spot.x, 0.23, spot.y)
		for i in 28:
			var turn := i * TAU / 28.0
			kit.box(&"mark", Vector3(0.26, 0.03, 1.08), at + Vector3(cos(turn), 0.0, sin(turn)) * 4.7, Vector3(0.0, -turn, 0.0), 0.002)
		for side: float in [-1.0, 1.0]:
			kit.box(&"mark", Vector3(0.42, 0.03, 3.0), at + Vector3(side * 1.05, 0.0, 0.0), Vector3.ZERO, 0.002)
		kit.box(&"mark", Vector3(1.8, 0.03, 0.42), at, Vector3.ZERO, 0.002)
		for i in 8:
			var turn := (i + 0.5) * TAU / 8.0
			kit.tube(&"stripe", 0.13, 0.12, at + Vector3(cos(turn), 0.05, sin(turn)) * 5.3, Vector3.UP, 0.1, 8)
			kit.ball(&"lamp", Vector3.ONE * 0.09, at + Vector3(cos(turn) * 5.3, 0.13, sin(turn) * 5.3), 6)
	# Wartungshalle mit Tonnendach, vorne offen
	var hall := Vector3(size.x * 0.5, 4.6, size.y * 0.36)
	var x := -size.x * 0.2
	var z := -size.y / 2.0 + hall.z / 2.0 + 0.6
	for side: float in [-1.0, 1.0]:
		kit.box(&"wall", Vector3(0.3, hall.y, hall.z), Vector3(x + side * hall.x / 2.0, hall.y / 2.0, z))
		kit.box(&"stripe", Vector3(0.4, 1.2, 0.4), Vector3(x + side * (hall.x / 2.0 - 0.1), 0.75, z + hall.z / 2.0))
	kit.box(&"wall", Vector3(hall.x, hall.y, 0.3), Vector3(x, hall.y / 2.0, z - hall.z / 2.0))
	var arch := PackedVector2Array()
	for i in 11:
		var turn := lerpf(0.0, PI, i / 10.0)
		arch.append(Vector2(x + cos(turn) * (hall.x / 2.0 + 0.3), hall.y + sin(turn) * 2.4))
	kit.side_profile(&"roof", arch, hall.z + 0.5, z, 0.05)
	kit.box(&"dark", Vector3(hall.x - 0.4, hall.y - 0.3, 0.05), Vector3(x, hall.y / 2.0, z - hall.z / 2.0 + 0.4))
	kit.box(&"team", Vector3(hall.x, 0.36, 0.08), Vector3(x, hall.y - 0.1, z + hall.z / 2.0 + 0.2), Vector3.ZERO, 0.01)
	for i in 4:
		kit.box(&"steel", Vector3(0.9, 1.0, 0.6), Vector3(x + (i - 1.5) * 2.6, 0.7, z - hall.z / 2.0 + 0.9), Vector3.ZERO, 0.03)
	# Kontrollturm
	var tower := Vector3(size.x * 0.34, 0.0, -size.y * 0.3)
	kit.box(&"wall", Vector3(4.4, 3.4, 4.4), tower + Vector3.UP * 1.8, Vector3.ZERO, 0.05)
	_flat_roof(kit, tower + Vector3.UP * 3.5, Vector2(4.4, 4.4))
	_windows(kit, tower + Vector3(-1.1, 1.9, 2.24), tower + Vector3(1.1, 1.9, 2.24), 2)
	kit.box(&"concrete", Vector3(2.4, 5.2, 2.4), tower + Vector3.UP * 6.0, Vector3.ZERO, 0.05)
	kit.tube(&"glass", 1.75, 1.5, tower + Vector3.UP * 9.3, Vector3.UP, 2.1, 8)
	for i in 8:
		var turn := i * TAU / 8.0
		var out := Vector3(cos(turn), 0.0, sin(turn))
		kit.pipe(&"metal", 0.07, [tower + out * 1.78 + Vector3.UP * 8.55, tower + out * 2.13 + Vector3.UP * 10.05], 6)
	kit.tube(&"concrete", 2.0, 0.3, tower + Vector3.UP * 8.5, Vector3.UP, -1.0, 8)
	kit.tube(&"roof", 2.4, 0.3, tower + Vector3.UP * 10.2, Vector3.UP, 2.2, 8)
	kit.tube(&"metal", 0.05, 2.4, tower + Vector3(0.6, 11.4, 0.0), Vector3.UP, 0.02, 6)
	kit.box(&"steel", Vector3(0.16, 0.5, 1.7), tower + Vector3(-0.5, 10.9, 0.0), Vector3(0.0, 0.5, 0.0), 0.03)
	kit.ball(&"red", Vector3.ONE * 0.1, tower + Vector3(0.6, 12.6, 0.0), 8)
	# Windsack und Tankstelle
	var sock := Vector3(size.x * 0.46, 0.0, size.y * 0.44)
	kit.tube(&"metal", 0.05, 3.6, sock + Vector3.UP * 1.8, Vector3.UP, -1.0, 6)
	kit.tube(&"red", 0.24, 1.5, sock + Vector3(-0.75, 3.4, 0.0), Vector3(-1.0, -0.15, 0.0), 0.12, 10)
	kit.tube(&"steel", 0.75, 3.0, Vector3(size.x * 0.08, 1.0, -size.y * 0.4), Vector3.RIGHT, -1.0, 16)
	_barrels(kit, Vector3(size.x * 0.13, 0.0, -size.y * 0.3))
	return 11.0


## Ringwall mit Sandsäcken um den Sockel einer Waffe.
static func _post(kit: MeshKit, size: Vector2) -> float:
	var reach := size.x / 2.0 - 0.9
	for side: float in [-1.0, 1.0]:
		_barrier(kit, Vector3(side * reach, 0.0, -reach), Vector3(side * reach, 0.0, reach))
		_barrier(kit, Vector3(-reach + 1.1, 0.0, -reach * side), Vector3(reach - 1.1 if side > 0.0 else -1.4, 0.0, -reach * side))
	_barrier(kit, Vector3(1.4, 0.0, reach), Vector3(reach - 1.1, 0.0, reach))
	kit.tube(&"concrete", 2.5, 1.0, Vector3(0.0, 0.6, 0.0), Vector3.UP, 2.3, 20)
	kit.tube(&"steel", 1.5, 0.36, Vector3(0.0, 1.26, 0.0), Vector3.UP, 1.4, 20)
	for i in 22:
		var turn := i * TAU / 22.0
		for row in 2:
			var out := Vector3(cos(turn + row * 0.14), 0.0, sin(turn + row * 0.14)) * (2.75 - row * 0.1)
			kit.box(&"cloth", Vector3(0.34, 0.24, 0.72), out + Vector3.UP * (0.27 + row * 0.23), Vector3(0.0, -turn - row * 0.14, 0.0), 0.09)
	for i in 3:
		kit.box(&"paint", Vector3(1.2, 0.42, 0.5), Vector3(-3.2, 0.42 + floorf(i / 2.0) * 0.44, 3.0 - (i % 2) * 0.6), Vector3(0.0, 0.1 * i, 0.0), 0.02)
	kit.box(&"team", Vector3(1.6, 0.5, 0.05), Vector3(reach - 1.6, 1.2, reach + 0.58), Vector3.ZERO, 0.01)
	return 3.6


## Bohrturm aus Stahlgitter, davor eine Tiefpumpe, daneben zwei Tanks. Den Schwengel der Pumpe
## bewegt `StructureView`.
static func _oil_derrick(kit: MeshKit, size: Vector2) -> float:
	var foot := Vector3(-3.6, 0.15, -2.6)
	const TOP := 14.0
	const FLOORS := 6
	var corner := func(i: int, y: float) -> Vector3:
		var turn := i * PI / 2.0 + PI / 4.0
		return foot + Vector3(cos(turn), 0.0, sin(turn)) * lerpf(3.9, 0.9, y / TOP) + Vector3.UP * y
	for i in 4:
		kit.pipe(&"metal", 0.14, [corner.call(i, 0.0), corner.call(i, TOP)], 6)
		kit.box(&"concrete", Vector3(1.2, 0.5, 1.2), corner.call(i, 0.0) + Vector3.UP * 0.2)
		for level in FLOORS:
			var low := TOP * level / FLOORS
			var high := TOP * (level + 1) / FLOORS
			kit.pipe(&"metal", 0.075, [corner.call(i, high), corner.call(i + 1, high)], 5)
			kit.pipe(&"steel", 0.05, [corner.call(i, low), corner.call(i + 1, high)], 4)
			kit.pipe(&"steel", 0.05, [corner.call(i + 1, low), corner.call(i, high)], 4)
	# Arbeitsbühne mit Geländer, Kronenblock, Bohrgestänge
	kit.box(&"metal", Vector3(5.4, 0.18, 5.4), foot + Vector3.UP * 2.5)
	for side: float in [-1.0, 1.0]:
		for y: float in [3.1, 3.6]:
			kit.pipe(&"stripe", 0.035, [foot + Vector3(-2.7, y, 2.7 * side), foot + Vector3(2.7, y, 2.7 * side)], 5)
			kit.pipe(&"stripe", 0.035, [foot + Vector3(2.7 * side, y, -2.7), foot + Vector3(2.7 * side, y, 2.7)], 5)
	kit.box(&"stripe", Vector3(2.0, 0.5, 2.0), foot + Vector3.UP * (TOP + 0.15))
	kit.box(&"team", Vector3(1.9, 1.1, 0.06), foot + Vector3(0.95, TOP + 1.5, 0.0), Vector3.ZERO, 0.004)
	kit.tube(&"metal", 0.05, 2.0, foot + Vector3.UP * (TOP + 1.2), Vector3.UP, -1.0, 6)
	kit.tube(&"steel", 0.12, TOP - 0.5, foot + Vector3.UP * TOP / 2.0, Vector3.UP, -1.0, 8)
	kit.box(&"red", Vector3(0.7, 1.3, 0.7), foot + Vector3.UP * 8.2, Vector3.ZERO, 0.06)
	for i in 9:
		kit.box(&"metal", Vector3(1.2, 0.07, 0.3), foot + Vector3(0.0, 0.25 + i * 0.27, 5.2 - i * 0.28))
	# Bock der Pumpe, Getriebe mit Gegengewichten, Motor
	var base := Vector3(BEAM_PIVOT.x, 0.15, BEAM_PIVOT.z)
	kit.box(&"concrete", Vector3(8.6, 0.4, 2.6), base + Vector3(-0.4, 0.15, 0.0), Vector3.ZERO, 0.04)
	for side: float in [-1.0, 1.0]:
		for x: float in [-1.3, 1.3]:
			kit.pipe(&"stripe", 0.13, [base + Vector3(x, 0.3, 0.9 * side), base + Vector3(0.0, BEAM_PIVOT.y - 0.15, 0.28 * side)], 8)
		kit.box(&"stripe", Vector3(0.55, 2.2, 0.28), base + Vector3(-3.1, 1.6, 0.95 * side), Vector3(0.0, 0.0, 0.5), 0.06)
	kit.box(&"paint", Vector3(1.5, 1.5, 1.2), base + Vector3(-3.1, 1.1, 0.0), Vector3.ZERO, 0.08)
	kit.box(&"metal", Vector3(1.0, 0.8, 0.9), base + Vector3(-4.4, 0.8, 0.0), Vector3.ZERO, 0.06)
	kit.tube(&"metal", 0.2, 1.5, base + Vector3(3.35, 0.9, 0.0), Vector3.UP, 0.16, 10)
	kit.tube(&"red", 0.34, 0.07, base + Vector3(3.35, 1.1, 0.4), Vector3.BACK, -1.0, 12)
	# Tanks mit Laufring und Leiter, Sammelleitung zum Rand
	for i in 2:
		var tank := Vector3(6.6, 0.15, -6.4 + i * 5.2)
		kit.tube(&"steel", 2.2, 4.4, tank + Vector3.UP * 2.2, Vector3.UP, -1.0, 26)
		kit.tube(&"steel", 2.25, 0.5, tank + Vector3.UP * 4.6, Vector3.UP, 0.5, 26)
		kit.tube(&"team", 2.23, 0.35, tank + Vector3.UP * 3.7, Vector3.UP, -1.0, 26)
		for y: float in [0.3, 2.0]:
			kit.tube(&"metal", 2.25, 0.09, tank + Vector3.UP * y, Vector3.UP, -1.0, 26)
		for step in 11:
			kit.box(&"metal", Vector3(0.05, 0.04, 0.5), tank + Vector3(-2.3, 0.4 + step * 0.38, 0.0), Vector3.ZERO, 0.005)
		kit.pipe(&"metal", 0.13, [tank + Vector3(-2.1, 0.6, 1.2), tank + Vector3(-3.3, 0.6, 1.2), Vector3(3.3, 0.75, 1.4), base + Vector3(3.35, 0.6, 0.0)], 8)
	kit.pipe(&"steel", 0.22, [Vector3(-size.x * 0.48, 0.5, 7.6), Vector3(-1.0, 0.5, 7.6), Vector3(base.x + 3.35, 0.5, 7.6), Vector3(base.x + 3.35, 0.5, base.z)], 10)
	_barrels(kit, Vector3(-8.6, 0.0, 4.2))
	_floodlight(kit, Vector3(-size.x * 0.46, 0.0, -size.y * 0.45), 1.0)
	return TOP + 2.0


## Schwengel der Pumpe mit Pferdekopf, der Nullpunkt ist sein Lager.
static func _walking_beam() -> MeshKit:
	var kit := MeshKit.new()
	kit.mud_height = 0.0
	kit.box(&"stripe", Vector3(6.4, 0.5, 0.36), Vector3(-0.1, 0.25, 0.0), Vector3.ZERO, 0.04)
	kit.tube(&"metal", 0.24, 0.9, Vector3.ZERO, Vector3.BACK, -1.0, 12)
	kit.side_profile(&"stripe", [
		Vector2(2.9, 0.75), Vector2(3.35, 0.55), Vector2(3.6, 0.0), Vector2(3.55, -0.7), Vector2(3.2, -1.25), Vector2(2.95, -1.2), Vector2(2.8, 0.0),
	], 0.42)
	kit.box(&"metal", Vector3(0.3, 0.3, 1.5), Vector3(-3.1, 0.1, 0.0))
	kit.pipe(&"steel", 0.04, [Vector3(3.5, -0.9, 0.0), Vector3(3.35, -3.4, 0.0)], 5)
	for side: float in [-1.0, 1.0]:
		kit.pipe(&"metal", 0.07, [Vector3(-3.1, 0.1, 0.7 * side), Vector3(-3.0, -2.9, 0.8 * side)], 6)
	return kit


## Freie Fläche mit einem weithin sichtbaren Zielkreuz, am Rand Funkbude, Lampen und Lastenpaletten.
static func _drop_zone(kit: MeshKit, size: Vector2) -> float:
	kit.box(&"tar", Vector3(size.x - 0.6, 0.08, size.y - 0.6), Vector3(0.0, 0.17, 0.0), Vector3.ZERO, 0.02)
	for i in 36:
		var turn := i * TAU / 36.0
		kit.box(&"mark", Vector3(0.5, 0.03, 1.32), Vector3(cos(turn) * 7.6, 0.23, sin(turn) * 7.6 + 0.6), Vector3(0.0, -turn, 0.0), 0.002)
	for turn: float in [PI / 4.0, -PI / 4.0]:
		kit.box(&"stripe", Vector3(9.6, 0.03, 1.5), Vector3(0.0, 0.225 + turn * 0.004, 0.6), Vector3(0.0, turn, 0.0), 0.002)
	kit.tube(&"team", 1.5, 0.05, Vector3(0.0, 0.24, 0.6), Vector3.UP, -1.0, 24)
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			var at := Vector3(x * size.x * 0.45, 0.0, z * size.y * 0.45)
			kit.tube(&"stripe", 0.16, 0.9, at + Vector3.UP * 0.5, Vector3.UP, 0.1, 10)
			kit.ball(&"red", Vector3.ONE * 0.2, at + Vector3.UP * 1.05, 10)
	# Funkbude mit Mast
	var hut := Vector3(-size.x * 0.33, 0.0, -size.y * 0.39)
	kit.box(&"paint", Vector3(4.6, 2.7, 2.6), hut + Vector3.UP * 1.5, Vector3.ZERO, 0.05)
	_flat_roof(kit, hut + Vector3.UP * 2.85, Vector2(4.6, 2.6))
	_windows(kit, hut + Vector3(-1.2, 1.7, 1.34), hut + Vector3(0.4, 1.7, 1.34), 2)
	kit.box(&"metal", Vector3(0.9, 2.0, 0.06), hut + Vector3(1.6, 1.2, 1.33), Vector3.ZERO, 0.02)
	kit.tube(&"metal", 0.07, 6.5, hut + Vector3(-1.9, 5.9, -0.8), Vector3.UP, 0.03, 8)
	for i in 3:
		kit.box(&"metal", Vector3(1.5 - i * 0.35, 0.05, 0.05), hut + Vector3(-1.9, 6.4 + i * 0.9, -0.8))
	kit.ball(&"red", Vector3.ONE * 0.12, hut + Vector3(-1.9, 9.2, -0.8), 8)
	_air_unit(kit, hut + Vector3(1.0, 2.9, 0.0), Vector3(1.3, 0.7, 1.0))
	# Leere Paletten, verzurrte Lasten und zusammengelegte Schirme
	for i in 4:
		kit.box(&"wood", Vector3(2.4, 0.2, 2.0), Vector3(size.x * 0.36, 0.28 + i * 0.22, -size.y * 0.4), Vector3(0.0, i * 0.05, 0.0), 0.02)
	for i in 3:
		var load := Vector3(size.x * 0.12 + i * 2.1, 0.9, -size.y * 0.41)
		kit.box(&"cloth", Vector3(1.6, 1.4, 1.6), load, Vector3(0.0, i * 0.12, 0.0), 0.14)
		for x: float in [-0.4, 0.4]:
			kit.box(&"dark", Vector3(0.08, 1.44, 1.64), load + Vector3(x, 0.0, 0.0), Vector3(0.0, i * 0.12, 0.0), 0.01)
	# Windsack
	var sock := Vector3(size.x * 0.45, 0.0, -size.y * 0.24)
	kit.tube(&"metal", 0.05, 4.4, sock + Vector3.UP * 2.2, Vector3.UP, -1.0, 6)
	kit.tube(&"red", 0.28, 1.8, sock + Vector3(-0.9, 4.2, 0.0), Vector3(-1.0, -0.15, 0.0), 0.14, 10)
	return 6.0


## Stangen und Laufstege rund um die Baustelle.
static func _scaffold(size: Vector2, height: float) -> MeshKit:
	var kit := MeshKit.new()
	var top := minf(height, 8.0)
	var half := size * 0.47
	var poles := 6
	for i in poles:
		var share := i / (poles - 1.0) * 2.0 - 1.0
		for side: float in [-1.0, 1.0]:
			for at: Vector2 in [Vector2(share * half.x, side * half.y), Vector2(side * half.x, share * half.y)]:
				kit.tube(&"steel", 0.06, top, Vector3(at.x, top / 2.0, at.y), Vector3.UP, -1.0, 6)
	for level: float in [0.3, 0.62, 0.95]:
		for side: float in [-1.0, 1.0]:
			kit.box(&"stripe", Vector3(half.x * 2.0, 0.08, 0.6), Vector3(0.0, top * level, side * half.y))
			kit.box(&"stripe", Vector3(0.6, 0.08, half.y * 2.0), Vector3(side * half.x, top * level, 0.0))
			kit.pipe(&"steel", 0.03, [Vector3(-half.x, top * level + 0.9, side * half.y), Vector3(half.x, top * level + 0.9, side * half.y)], 5)
			kit.pipe(&"steel", 0.03, [Vector3(side * half.x, top * level + 0.9, -half.y), Vector3(side * half.x, top * level + 0.9, half.y)], 5)
	return kit


## Schutt für die Ruine: Brocken, Platten und verbogene Träger, in der Mitte am höchsten.
static func _debris(size: Vector2) -> MeshKit:
	if _rubble.has(size):
		return _rubble[size]
	var kit := MeshKit.new()
	var random := RandomNumberGenerator.new()
	random.seed = hash(size)
	var spin := func(most: float) -> Vector3:
		return Vector3(random.randf_range(-most, most), random.randf() * TAU, random.randf_range(-most, most))
	for i in int(size.x * size.y * 0.3):
		var share := Vector2(random.randf_range(-1.0, 1.0), random.randf_range(-1.0, 1.0))
		var pile := (1.0 - share.length_squared() * 0.45) * 1.15
		var at := Vector3(share.x * size.x * 0.44, 0.15 + maxf(pile, 0.0) * random.randf(), share.y * size.y * 0.42)
		match i % 12:
			0, 1:
				# Bruchstücke von Decken
				kit.box(&"concrete", Vector3(random.randf_range(1.4, 3.4), 0.24, random.randf_range(1.0, 2.6)), at, spin.call(0.5), 0.05)
			2, 3:
				kit.box(&"wall", Vector3(random.randf_range(0.9, 2.8), 0.12, random.randf_range(0.7, 1.8)), at + Vector3.UP * 0.2, spin.call(0.7), 0.02)
			4:
				kit.box(&"roof", Vector3(random.randf_range(1.2, 3.0), 0.08, random.randf_range(0.9, 2.0)), at + Vector3.UP * 0.3, spin.call(0.5), 0.02)
			5:
				kit.box(&"metal", Vector3(random.randf_range(2.6, 5.5), 0.2, 0.22), at + Vector3.UP * 0.4, spin.call(0.45), 0.02)
			6:
				var end := Vector3(random.randf_range(-1.6, 1.6), random.randf_range(0.5, 1.9), random.randf_range(-1.6, 1.6))
				kit.pipe(&"metal", 0.05, [at, at + end * 0.6, at + end + Vector3(0.5, -0.2, 0.3)], 5)
			_:
				var chunk := random.randf_range(0.3, 1.0)
				kit.box([&"concrete", &"slab", &"concrete", &"wall"][i % 4], Vector3(chunk, chunk * 0.7, chunk * 0.85), at, spin.call(0.8), 0.09)
	_rubble[size] = kit
	return kit
