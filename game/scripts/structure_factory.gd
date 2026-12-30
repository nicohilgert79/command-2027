# SPDX-License-Identifier: GPL-3.0-or-later
class_name StructureFactory
extends RefCounted
## Baut Gebäude und Lager. Das Tor liegt vorne, also bei +z, denn dort lässt die Simulation neue
## Fahrzeuge herausfahren.

const CELL := Battlefield.CELL
## Drehpunkt des Schwengels der Ölpumpe.
const BEAM_PIVOT := Vector3(3.6, 5.0, 4.6)
const SURFACE := preload("res://scripts/building.gdshader")
const FITTING := preload("res://scripts/fitting.gdshader")
## Die großen Gebäude baut jede Nation auf ihre Weise, in der Reihenfolge von `Faction`. Jede Funktion
## heißt wie das Gebäude in den Spieldaten.
const NATIONS: Array[GDScript] = [
	preload("res://scripts/american_buildings.gd"), preload("res://scripts/european_buildings.gd"),
	preload("res://scripts/chinese_buildings.gd"), preload("res://scripts/russian_buildings.gd"),
	preload("res://scripts/ukrainian_buildings.gd"),
]
const FLAGS: Array[Texture2D] = [
	preload("res://assets/icons/flag_usa.svg"), preload("res://assets/icons/flag_europe.svg"),
	preload("res://assets/icons/flag_china.svg"), preload("res://assets/icons/flag_russia.svg"),
	preload("res://assets/icons/flag_ukraine.svg"),
]

static var _crate: ArrayMesh
## Trümmerhaufen nach Fläche des Gebäudes. Nur die Materialien unterscheiden sich je Fraktion.
static var _rubble: Dictionary[Vector2, MeshKit] = {}
static var _coats: Dictionary[int, Dictionary] = {}


## Modell eines Gebäudes: `pad` bleibt stehen, `body` wächst beim Bau heraus, `scaffold` ist nur
## währenddessen zu sehen, `rubble` erst nach der Zerstörung. `size` ist die Fläche in Metern, dazu
## `smoke`, `sparks` und `movers` aus `BuildingSite`. Auf bewaffneten Gebäuden steht der Turm der
## Einheit `carrier`, mit denselben Angaben wie in `VehicleFactory.build`.
static func build(id: String, size: Vector2, faction: int, carrier := "") -> Dictionary:
	var is_field_work := id in ["trench", "barrier", "minefield", "clearing"]
	var paints := FieldWorks.materials(Landscapes.LOOKS.temperate, faction) if is_field_work else coats(faction)
	var site := BuildingSite.new(size, faction, paints)
	match id:
		"headquarters", "power_plant", "vehicle_factory", "barracks", "airfield", "airbase":
			NATIONS[faction].call(id, site)
		"supply_centre":
			_supply_centre(site)
		"workshop":
			ServiceBuildings.workshop(site)
		"research_centre":
			ServiceBuildings.research_centre(site)
		"anti_tank_post", "air_defence_post":
			_post(site)
		"oil_derrick":
			_oil_derrick(site)
		"drop_zone":
			_drop_zone(site)
		"bunker":
			FieldWorks.bunker(site)
		"trench":
			site.kit = _trench_sample(faction)
		"barrier":
			site.kit = FieldWorks.barrier(faction, 3)
		"minefield":
			site.kit = FieldWorks.minefield(size, 6, func(at: Vector2) -> Vector3: return Vector3(at.x, 0.05, at.y))
		"clearing":
			site.kit = FieldWorks.clearing()
		"pipeline":
			site.kit = pipe_run([Vector3(-6.0, 0.15, 1.6), Vector3(0.0, 0.15, 0.0), Vector3(6.0, 0.15, -1.6)], 0.34, 0.62)
	var height := site.height()
	var model := {
		pad = ArrayMesh.new() if is_field_work else _pad(size).finish(paints),
		body = site.kit.finish(paints),
		scaffold = _scaffold(size, height).finish(paints),
		rubble = _debris(size).finish(paints),
		height = height,
		size = size,
		smoke = site.smoke,
		sparks = site.sparks,
		lamps = site.lamps,
		movers = site.movers,
	}
	if carrier:
		var lacquer := VehicleFactory.paints(faction)
		var is_turret := carrier in AirDefenceFactory.TURRETS
		model.merge(AirDefenceFactory.turret(carrier, lacquer) if is_turret else SquadFactory.emplacement(lacquer))
		model.mount = Vector3(0.0, 1.45, 0.0)
	return model


## Zwei Stücke Graben über Eck, auf einem Sockel aus Erde. Nur für Bilder.
static func _trench_sample(faction: int) -> MeshKit:
	var level := func(_x: float, _z: float) -> float: return 0.0
	var corner := Vector2(0.5, 0.0)
	var ends: Array[Vector2] = [Vector2(-6.0, 1.5), Vector2(5.5, -4.0)]
	var kit := MeshKit.new()
	FieldWorks.trench(kit, Vector3(0.0, -1.3, 0.0), ends[0], corner, [PackedVector2Array([corner, ends[1]])], level, faction, 1.3)
	FieldWorks.trench(kit, Vector3(0.0, -1.3, 0.0), corner, ends[1], [PackedVector2Array([ends[0], corner])], level, faction, 1.3)
	return kit


static func depot_yard(size: Vector2) -> ArrayMesh:
	var kit := _pad(size)
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			BuildingParts.floodlight(kit, Vector3(x * (size.x / 2.0 - 0.6), 0.0, z * (size.y / 2.0 - 0.6)), -x)
	return kit.finish(materials(Color(0.45, 0.43, 0.36)))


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
	return materials(Color(0.45, 0.43, 0.36))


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
static func pipe_stakes(line: PackedVector3Array, reach := 0.9) -> MeshKit:
	var kit := MeshKit.new()
	var side := (line[-1] - line[0]).cross(Vector3.UP).normalized() * reach
	for flank: float in [-1.0, 1.0]:
		var tape := PackedVector3Array()
		for point in line:
			tape.append(point + side * flank + Vector3.UP * 0.8)
			kit.tube(&"stripe", 0.05, 1.0, point + side * flank + Vector3.UP * 0.4, Vector3.UP, -1.0, 6)
		kit.pipe(&"red", 0.03, tape, 4)
	return kit


## Absperrung rund um einen Bauplatz im Wald
static func site_stakes(size: Vector2) -> MeshKit:
	var kit := MeshKit.new()
	var half := size / 2.0
	var corners: Array[Vector3] = [Vector3(-half.x, 0.0, -half.y), Vector3(half.x, 0.0, -half.y), Vector3(half.x, 0.0, half.y), Vector3(-half.x, 0.0, half.y)]
	for i in 4:
		var next := corners[(i + 1) % 4]
		var steps := ceili(corners[i].distance_to(next) / 4.0)
		for step in steps:
			kit.tube(&"stripe", 0.06, 1.1, corners[i].lerp(next, float(step) / steps) + Vector3.UP * 0.45, Vector3.UP, -1.0, 6)
		kit.pipe(&"red", 0.04, [corners[i] + Vector3.UP * 0.9, next + Vector3.UP * 0.9], 4)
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


## Oberflächen der Gebäude einer Nation: Wände, Dächer, Stoffe und Fahne.
static func coats(faction: int) -> Dictionary[StringName, Material]:
	if not _coats.has(faction):
		var paint: Color = VehicleFactory.PAINT[faction].base
		var result := materials(paint)
		result.merge(_national(faction), true)
		result[&"flag"] = fitting(Color.WHITE, 0.85)
		result[&"flag"].set_shader_parameter("picture", FLAGS[faction])
		result[&"net"] = surface("bark", paint * 1.1, 1.6, 0.8, 0.0)
		result[&"net"].set_shader_parameter("gaps", 0.46)
		result[&"net"].set_shader_parameter("second", VehicleFactory.PAINT[faction].second * 0.55)
		_coats[faction] = result
	return _coats[faction]


static func _national(faction: int) -> Dictionary[StringName, Material]:
	match faction:
		0:
			# Fertighallen und Zelte in Sandfarben
			return {
				&"wall": sheeting(Color(0.62, 0.55, 0.42), 0.5),
				&"roof": sheeting(Color(0.68, 0.64, 0.55), 0.62),
				&"paint": surface("plaster", Color(0.56, 0.49, 0.36), 3.0, 0.93, 0.5),
				&"canvas": surface("plaster", Color(0.6, 0.5, 0.33), 3.0, 0.9, 0.5),
			}
		1:
			# Helle Tafeln, dunkles Blech und Holz
			return {
				&"wall": surface("plaster", Color(0.76, 0.78, 0.77), 4.0, 0.92, 0.45),
				&"roof": sheeting(Color(0.17, 0.185, 0.2), 0.55),
				&"plaster": surface("plaster", Color(0.84, 0.84, 0.81), 4.0, 0.9, 0.55),
				&"canvas": surface("plaster", Color(0.2, 0.3, 0.2), 3.0, 0.9, 0.4),
			}
		2:
			# Weißer Putz und blaues Trapezblech
			return {
				&"wall": surface("plaster", Color(0.83, 0.8, 0.72), 3.4, 0.9, 0.7),
				&"roof": sheeting(Color(0.075, 0.2, 0.44), 0.5),
				&"plaster": surface("plaster", Color(0.85, 0.82, 0.75), 3.4, 0.9, 0.7),
				&"stone": surface("slabs", Color(1.12, 1.08, 1.0), 2.6, 0.0, 0.6),
			}
		3:
			# Sichtbeton, Ziegel und grün gestrichenes Blech
			return {
				&"wall": surface("concrete", Color(1.0, 0.98, 0.93), 4.2, 0.0, 1.0),
				&"roof": sheeting(Color(0.16, 0.27, 0.19), 0.6),
				&"plaster": surface("plaster", Color(0.72, 0.68, 0.58), 3.4, 0.9, 1.0),
			}
	# Alter Putz, Wellasbest und viel Erde
	return {
		&"wall": surface("plaster", Color(0.74, 0.64, 0.44), 3.4, 0.9, 1.0),
		&"roof": sheeting(Color(0.4, 0.4, 0.38), 0.38),
		&"plaster": surface("plaster", Color(0.76, 0.7, 0.56), 3.4, 0.9, 1.0),
		&"canvas": surface("plaster", Color(0.26, 0.29, 0.18), 3.0, 0.9, 0.5),
	}


## Trapezblech mit Rippen im Abstand `ribs`.
static func sheeting(tint: Color, ribs: float) -> ShaderMaterial:
	var material := surface("plaster", tint, 3.6, 0.93, 0.5, 0.25)
	material.set_shader_parameter("ribs", ribs)
	return material


static func materials(paint: Color) -> Dictionary[StringName, Material]:
	return {
		&"slab": surface("slabs", Color(1.15, 1.12, 1.05), 4.0, 0.0, 0.7),
		&"concrete": surface("concrete", Color(1.1, 1.08, 1.02), 5.0, 0.0, 0.8),
		&"wall": surface("cladding", paint.lerp(Color(0.62, 0.6, 0.55), 0.35), 2.2, 0.9, 0.9),
		&"roof": surface("cladding", paint.lerp(Color(0.33, 0.34, 0.33), 0.55), 3.0, 0.9, 0.5),
		&"tar": surface("asphalt", Color(0.85, 0.85, 0.83), 3.0, 0.0, 0.6),
		&"paint": surface("cladding", paint, 1.8, 0.95, 0.9),
		&"dark": fitting(Color(0.03, 0.03, 0.03)),
		&"metal": surface("worn_metal", Color(0.36, 0.37, 0.38), 1.6, 0.9, 0.6, 0.5),
		&"steel": surface("worn_metal", Color(0.55, 0.56, 0.57), 2.0, 0.9, 0.7, 0.4),
		&"glass": fitting(Color(0.05, 0.085, 0.11), 0.07, 0.5, true),
		&"lamp": _lit(fitting(Color(0.85, 0.85, 0.8), 0.2), 0.8),
		&"beacon": _lit(fitting(Color(0.75, 0.06, 0.03), 0.3), 3.0, true),
		&"mark": fitting(Color(0.72, 0.72, 0.68), 0.8),
		&"cloth": surface("bark", Color(0.62, 0.58, 0.44), 1.1, 0.95, 0.5),
		&"stripe": surface("scratched", Color(0.72, 0.5, 0.07), 1.5, 0.95, 0.7),
		&"red": surface("scratched", Color(0.55, 0.09, 0.06), 1.5, 0.95, 0.7),
		&"wood": surface("bark", Color(0.8, 0.66, 0.46), 1.7, 0.0, 0.5),
		&"sand": surface("desert", Color(0.95, 0.92, 0.85), 2.0, 0.0, 0.3),
		&"white": surface("plaster", Color(0.86, 0.87, 0.85), 3.2, 0.92, 0.45),
		&"brick": surface("bricks", Color(0.86, 0.8, 0.76), 2.0, 0.0, 0.8),
		&"plaster": surface("plaster", Color(0.8, 0.78, 0.7), 3.4, 0.9, 0.8),
		&"stone": surface("concrete", Color(1.25, 1.2, 1.1), 3.0, 0.0, 0.6),
		&"timber": surface("siding", Color(0.5, 0.32, 0.18), 2.0, 0.85, 0.5),
		&"glaze": surface("tiles", Color(0.13, 0.26, 0.2), 2.2, 0.88, 0.4),
		&"canvas": surface("plaster", paint, 3.0, 0.9, 0.5),
		&"earth": surface("soil", Color(0.95, 0.92, 0.8), 4.0, 0.0, 0.0),
		&"turf": surface("meadow", Color(0.52, 0.72, 0.42), 4.0, 0.0, 0.0),
		&"coal": surface("gravel", Color(0.13, 0.13, 0.135), 2.4, 0.0, 0.0),
		&"crimson": fitting(Color(0.5, 0.03, 0.025), 0.8),
		&"gold": fitting(Color(0.75, 0.5, 0.1), 0.5),
		&"shell": surface("concrete", Color(0.9, 0.91, 0.9), 6.0, 0.95, 0.45),
		&"green": fitting(Color(0.03, 0.3, 0.16), 0.75),
		&"rubber": fitting(Color(0.035, 0.035, 0.037), 0.95),
		&"solar": fitting(Color(0.02, 0.035, 0.11), 0.16, 0.4, true),
		&"team": team_material(Color.WHITE),
	}


## Farbe des Spielers an Gebäuden
static func team_material(color: Color) -> ShaderMaterial:
	var material := fitting(color, 0.6)
	material.set_shader_parameter("glow", 0.25)
	return material


static func _lit(material: ShaderMaterial, lamp: float, blink := false) -> ShaderMaterial:
	material.set_shader_parameter("lamp", lamp)
	material.set_shader_parameter("blink", blink)
	return material


## `repaint` 1 streicht die Vorlage in der Farbe an, 0 tönt sie nur.
static func surface(
	picture: String, tint: Color, size: float, repaint: float, grime: float, metal := 0.0
) -> ShaderMaterial:
	var material := Landscapes.surface(picture, tint, size)
	material.shader = SURFACE
	material.set_shader_parameter("repaint", repaint)
	material.set_shader_parameter("grime", grime)
	material.set_shader_parameter("metal", metal)
	return material


## Einfarbiges Teil eines Gebäudes. Scheiben (`glass`) zerbrechen bei Schäden.
static func fitting(color: Color, roughness := 0.9, metallic := 0.0, glass := false) -> ShaderMaterial:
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


static func _supply_centre(site: BuildingSite) -> void:
	var kit := site.kit
	var size := site.size
	var hall := Vector3(size.x * 0.62, 5.6, size.y * 0.7)
	var at := Vector3(0.0, 0.0, 0.6)
	BuildingParts.hall(kit, at, hall)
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
				BuildingParts.container(kit, paint if level == 0 else &"steel", Vector3(x, 0.15 + level * 2.5, -5.4 + i * 5.0))
	# Portalkran
	for x: float in [-hall.x * 0.42, hall.x * 0.42]:
		for z: float in [-3.7, -2.3]:
			kit.pipe(&"stripe", 0.09, [Vector3(x, hall.y + 0.3, z), Vector3(x, hall.y + 4.4, -3.0 + (z + 3.0) * 0.35)], 8)
	kit.box(&"stripe", Vector3(hall.x * 1.3, 0.45, 0.16), Vector3(0.0, hall.y + 4.5, -3.25))
	kit.box(&"stripe", Vector3(hall.x * 1.3, 0.45, 0.16), Vector3(0.0, hall.y + 4.5, -2.75))
	# Die Laufkatze fährt mit einer Kiste hin und her.
	var trolley := BuildingSite.part()
	trolley.box(&"metal", Vector3(1.0, 0.6, 0.9), Vector3.ZERO)
	for x: float in [-0.3, 0.3]:
		trolley.pipe(&"metal", 0.025, [Vector3(x, -0.25, 0.0), Vector3(x, -1.5, 0.0)], 5)
	trolley.box(&"stripe", Vector3(0.9, 0.2, 0.3), Vector3(0.0, -1.5, 0.0))
	trolley.box(&"wood", Vector3(1.2, 0.8, 1.1), Vector3(0.0, -2.0, 0.0), Vector3.ZERO, 0.03)
	site.shift(trolley, Vector3(0.0, hall.y + 4.95, -3.0), Vector3(hall.x * 0.5, 0.0, 0.0), 24.0)
	BuildingParts.wall_run(site, Vector3(-size.x * 0.3, 0.0, -size.y / 2.0 + 0.6), Vector3(size.x * 0.3, 0.0, -size.y / 2.0 + 0.6))
	BuildingParts.floodlight(kit, Vector3(-size.x * 0.46, 0.0, size.y * 0.45), 1.0)
	BuildingParts.floodlight(kit, Vector3(size.x * 0.46, 0.0, size.y * 0.45), -1.0)


## Ringwall mit Sandsäcken um den Sockel einer Waffe.
static func _post(site: BuildingSite) -> void:
	var kit := site.kit
	var reach := site.size.x / 2.0 - 0.9
	for side: float in [-1.0, 1.0]:
		BuildingParts.wall_run(site, Vector3(side * reach, 0.0, -reach), Vector3(side * reach, 0.0, reach))
		BuildingParts.wall_run(site, Vector3(-reach + 1.1, 0.0, -reach * side), Vector3(reach - 1.1 if side > 0.0 else -1.4, 0.0, -reach * side))
	BuildingParts.wall_run(site, Vector3(1.4, 0.0, reach), Vector3(reach - 1.1, 0.0, reach))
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


## Bohrturm aus Stahlgitter, davor eine Tiefpumpe, daneben zwei Tanks.
static func _oil_derrick(site: BuildingSite) -> void:
	var kit := site.kit
	var size := site.size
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
	BuildingParts.barrels(kit, Vector3(-8.6, 0.0, 4.2))
	BuildingParts.floodlight(kit, Vector3(-size.x * 0.46, 0.0, -size.y * 0.45), 1.0)
	# Ein Hub dauert so lange wie der Klang der Pumpe.
	site.sway(_walking_beam(), BEAM_PIVOT, 0.24, 4.0, Vector3.BACK, &"built")


## Schwengel der Pumpe mit Pferdekopf, der Nullpunkt ist sein Lager.
static func _walking_beam() -> MeshKit:
	var kit := BuildingSite.part()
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
static func _drop_zone(site: BuildingSite) -> void:
	var kit := site.kit
	var size := site.size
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
			kit.ball(&"beacon", Vector3.ONE * 0.2, at + Vector3.UP * 1.05, 10)
	# Funkbude mit Mast
	var hut := Vector3(-size.x * 0.33, 0.0, -size.y * 0.39)
	kit.box(&"paint", Vector3(4.6, 2.7, 2.6), hut + Vector3.UP * 1.5, Vector3.ZERO, 0.05)
	BuildingParts.flat_roof(kit, hut + Vector3.UP * 2.85, Vector2(4.6, 2.6))
	BuildingParts.window_row(kit, hut + Vector3(-1.2, 1.7, 1.34), hut + Vector3(0.4, 1.7, 1.34), 2)
	kit.box(&"metal", Vector3(0.9, 2.0, 0.06), hut + Vector3(1.6, 1.2, 1.33), Vector3.ZERO, 0.02)
	kit.tube(&"metal", 0.07, 6.5, hut + Vector3(-1.9, 5.9, -0.8), Vector3.UP, 0.03, 8)
	for i in 3:
		kit.box(&"metal", Vector3(1.5 - i * 0.35, 0.05, 0.05), hut + Vector3(-1.9, 6.4 + i * 0.9, -0.8))
	kit.ball(&"beacon", Vector3.ONE * 0.12, hut + Vector3(-1.9, 9.2, -0.8), 8)
	BuildingParts.air_unit(kit, hut + Vector3(1.0, 2.9, 0.0), Vector3(1.3, 0.7, 1.0))
	# Leere Paletten, verzurrte Lasten und zusammengelegte Schirme
	for i in 4:
		kit.box(&"wood", Vector3(2.4, 0.2, 2.0), Vector3(size.x * 0.36, 0.28 + i * 0.22, -size.y * 0.4), Vector3(0.0, i * 0.05, 0.0), 0.02)
	for i in 3:
		var load := Vector3(size.x * 0.12 + i * 2.1, 0.9, -size.y * 0.41)
		kit.box(&"cloth", Vector3(1.6, 1.4, 1.6), load, Vector3(0.0, i * 0.12, 0.0), 0.14)
		for x: float in [-0.4, 0.4]:
			kit.box(&"dark", Vector3(0.08, 1.44, 1.64), load + Vector3(x, 0.0, 0.0), Vector3(0.0, i * 0.12, 0.0), 0.01)
	BuildingParts.windsock(site, Vector3(size.x * 0.45, 0.0, -size.y * 0.24), 4.4)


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
