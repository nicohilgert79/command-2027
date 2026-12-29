# SPDX-License-Identifier: GPL-3.0-or-later
class_name Backdrop
extends Node3D
## Bauten jenseits des Kartenrands: Windräder, Kühltürme, Schornsteine, Hochhäuser. Niemand kommt dorthin.
## Was zwischen Kamera und Spielfeld geriete, blendet sich aus.

const Parts := preload("res://scripts/building_parts.gd")
## Abstand zum Kartenrand in Metern
const NEAR := 10.0
const FAR := 74.0
## Grundfläche in Metern und Abstand zum nächsten Bau
const KINDS: Dictionary[String, Dictionary] = {
	"wind_turbine": {size = Vector2(8, 8), gap = 85.0},
	"cooling_tower": {size = Vector2(36, 36), gap = 48.0},
	"smokestack": {size = Vector2(26, 20), gap = 40.0},
	"tower_block": {size = Vector2(16, 30), gap = 40.0},
	"water_tower": {size = Vector2(12, 12), gap = 40.0},
}
## Der Wind kommt für alle aus derselben Richtung.
const WIND := 0.5
## Anteil je Sekunde, um den ein Bau verschwindet, der im Weg steht
const FADE := 3.0

## Mündungen von Schornsteinen und Kühltürmen, dazu wie weit die Fahne reicht
var smoke: Array[Dictionary] = []

var _rotors: Array[MeshInstance3D] = []
var _places: Array[Dictionary] = []

static var _models: Dictionary[String, ArrayMesh] = {}


## `is_free` sagt für einen Punkt, ob dort gebaut werden darf, und bekommt dazu, ob es im Wasser geht.
func _init(field: Battlefield, is_free: Callable, chance: int) -> void:
	name = "Kulisse"
	var random := RandomNumberGenerator.new()
	random.seed = chance
	var wanted: Dictionary = field.look.get("backdrop", {})
	for kind: String in wanted:
		for i: int in wanted[kind]:
			for attempt in 30:
				var reach := (KINDS[kind].size as Vector2).length() / 2.0
				var at := _beyond(field.size, reach, random)
				if not is_free.call(at, kind == "wind_turbine", reach) or _places.any(func(other: Dictionary) -> bool:
						return at.distance_to(other.at) < maxf(other.gap, KINDS[kind].gap)):
					continue
				_places.append({at = at, gap = KINDS[kind].gap, reach = reach, view = _build(field, kind, at, random)})
				break


## Punkt in einem Streifen rund um die Karte
static func _beyond(size: Vector2, reach: float, random: RandomNumberGenerator) -> Vector2:
	var off := random.randf_range(NEAR + reach, FAR)
	var along := random.randf() * 2.0 * (size.x + size.y)
	if along < 2.0 * size.x:
		return Vector2(fmod(along, size.x), -off if along < size.x else size.y + off)
	along -= 2.0 * size.x
	return Vector2(-off if along < size.y else size.x + off, fmod(along, size.y))


## Steht dort etwas?
func covers(at: Vector2) -> bool:
	return _places.any(func(place: Dictionary) -> bool: return at.distance_to(place.at) < place.reach + 3.0)


func _build(field: Battlefield, kind: String, at: Vector2, random: RandomNumberGenerator) -> MeshInstance3D:
	var size: Vector2 = KINDS[kind].size
	var form := random.randi() % 3
	var key := "%s %d" % [kind, form if kind in ["tower_block", "smokestack"] else 0]
	if not _models.has(key):
		_models[key] = _model(kind, form)
	var view := MeshInstance3D.new()
	view.mesh = _models[key]
	var in_water := field.is_offshore(at)
	view.position = Vector3(at.x, Battlefield.WATER_LEVEL if in_water else field.terrain.flatten(at, size), at.y)
	view.rotation.y = WIND if kind == "wind_turbine" else random.randi() % 4 * PI / 2.0 + random.randf_range(-0.2, 0.2)
	add_child(view)
	match kind:
		"wind_turbine":
			if not _models.has("rotor"):
				_models["rotor"] = _rotor()
			var rotor := MeshInstance3D.new()
			rotor.mesh = _models["rotor"]
			rotor.position = Vector3(3.0, 42.0, 0.0)
			rotor.rotation.x = random.randf() * TAU
			rotor.set_meta("pace", random.randf_range(0.8, 1.15))
			view.add_child(rotor)
			_rotors.append(rotor)
		"cooling_tower":
			smoke.append({at = view.position + Vector3.UP * 40.0, size = 5.0})
		"smokestack":
			smoke.append({at = view.transform * Vector3(-6.0, _stack(form) + 0.3, 0.0), size = 2.2})
	return view


func _process(delta: float) -> void:
	for rotor in _rotors:
		rotor.rotate_x(delta * 1.1 * (rotor.get_meta("pace") as float))
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var ahead := -camera.global_basis.z
	var flat := Vector2(ahead.x, ahead.z).normalized()
	# So weit vor der Kamera liegt am Boden, worauf sie blickt.
	var focus := camera.global_position.y * Vector2(ahead.x, ahead.z).length() / maxf(-ahead.y, 0.05)
	for place in _places:
		var away := ((place.at as Vector2) - Vector2(camera.global_position.x, camera.global_position.z)).dot(flat)
		var view: MeshInstance3D = place.view
		var hidden := move_toward(view.transparency, float(away < focus * 0.8), delta * FADE)
		if hidden != view.transparency:
			view.transparency = hidden
			view.visible = hidden < 1.0
			for part: GeometryInstance3D in view.get_children():
				part.transparency = hidden


static func _stack(form: int) -> float:
	return 36.0 + form * 4.0


static func _model(kind: String, form: int) -> ArrayMesh:
	var kit := MeshKit.new()
	match kind:
		"wind_turbine":
			kit.tube(&"concrete", 3.0, 1.2, Vector3.UP * 0.2, Vector3.UP, -1.0, 20)
			kit.tube(&"porcelain", 1.5, 42.0, Vector3.UP * 21.0, Vector3.UP, 0.85, 22)
			kit.box(&"porcelain", Vector3(5.4, 1.9, 1.8), Vector3(-0.2, 42.2, 0.0), Vector3.ZERO, 0.4)
			kit.ball(&"beacon", Vector3.ONE * 0.25, Vector3(-2.2, 43.4, 0.0), 8)
			kit.box(&"metal", Vector3(0.1, 2.1, 1.0), Vector3(1.52, 1.6, 0.0), Vector3.ZERO, 0.01)
		"cooling_tower":
			Parts.cooling_tower(kit, Vector3.ZERO, 17.0, 40.0)
		"smokestack":
			Parts.chimney(kit, Vector3(-6.0, 0.0, 0.0), _stack(form), 2.0 + form * 0.2, &"concrete" if form == 2 else &"brick", form != 1)
			kit.box(&"brick" if form else &"wall", Vector3(14.0, 11.0, 18.0), Vector3(5.0, 5.5, 0.0), Vector3.ZERO, 0.05)
			for side: float in [-1.0, 1.0]:
				LandmarkFactory._band(kit, Vector3(5.0, 6.5, side * 9.03), 11.0, 4.5, 0.0 if side > 0.0 else PI)
			LandmarkFactory._band(kit, Vector3(12.03, 6.5, 0.0), 15.0, 4.5, PI / 2.0)
			Parts.flat_roof(kit, Vector3(5.0, 11.0, 0.0), Vector2(14.0, 18.0))
			kit.pipe(&"steel", 0.8, [Vector3(2.0, 11.0, 4.0), Vector3(2.0, 14.0, 4.0), Vector3(-6.0, 14.0, 0.0)], 10)
		"tower_block":
			var stories := 8 + form * 3
			var size := Vector3(13.0, stories * 2.9 + 1.0, 27.0)
			kit.box(&"white", size, Vector3.UP * size.y / 2.0, Vector3.ZERO, 0.05)
			for story in stories:
				var y := 2.2 + story * 2.9
				for side: float in [-1.0, 1.0]:
					LandmarkFactory._band(kit, Vector3(side * (size.x / 2.0 + 0.03), y, 0.0), size.z - 2.4, 1.5, side * PI / 2.0)
				for z: float in [-8.4, 0.0, 8.4]:
					kit.box(&"concrete", Vector3(1.5, 1.1, 4.6), Vector3(size.x / 2.0 + 0.75, y - 0.85, z), Vector3.ZERO, 0.03)
			for z: float in [-12.6, -4.2, 4.2, 12.6]:
				kit.box([&"blue", &"stripe", &"green"][form], Vector3(size.x + 0.3, size.y, 1.1), Vector3(0.0, size.y / 2.0, z), Vector3.ZERO, 0.03)
			Parts.flat_roof(kit, Vector3.UP * size.y, Vector2(size.x, size.z))
			kit.box(&"concrete", Vector3(5.0, 3.0, 6.0), Vector3(0.0, size.y + 1.5, 3.0), Vector3.ZERO, 0.03)
			Parts.air_unit(kit, Vector3(1.0, size.y + 0.1, -7.0), Vector3(2.6, 1.5, 2.0))
		"water_tower":
			kit.tube(&"concrete", 3.2, 24.0, Vector3.UP * 12.0, Vector3.UP, 2.3, 24)
			kit.tube(&"concrete", 2.3, 4.0, Vector3.UP * 25.0, Vector3.UP, 7.4, 28)
			kit.tube(&"porcelain", 7.4, 4.2, Vector3.UP * 29.0, Vector3.UP, -1.0, 28)
			kit.tube(&"concrete", 7.7, 1.4, Vector3.UP * 31.7, Vector3.UP, 1.0, 28)
			kit.ball(&"beacon", Vector3.ONE * 0.3, Vector3.UP * 32.8, 8)
			for i in 6:
				kit.box(&"glass", Vector3(0.1, 1.0, 0.6), Vector3(3.15 - i * 0.12, 3.0 + i * 3.4, 0.0), Vector3.ZERO, 0.01)
	var materials := HouseFactory._materials("plaster")
	materials[&"blue"] = StructureFactory.fitting(Color(0.12, 0.26, 0.42), 0.7)
	return kit.finish(materials)


## Drei Blätter, die Achse ist x.
static func _rotor() -> ArrayMesh:
	var kit := MeshKit.new()
	kit.firm = true
	kit.ball(&"porcelain", Vector3(1.4, 1.1, 1.1), Vector3.ZERO, 14)
	for i in 3:
		kit.place(Transform3D(Basis(Vector3.RIGHT, i * TAU / 3.0), Vector3(0.4, 0.0, 0.0)))
		kit.wing(&"porcelain", PackedVector3Array([Vector3(0.0, 0.9, -0.5), Vector3(0.0, 0.9, 0.5), Vector3(0.0, 23.0, 0.22), Vector3(0.0, 23.0, -0.12)]), 0.34)
		kit.box(&"red", Vector3(0.36, 2.2, 0.5), Vector3(0.0, 20.4, 0.04), Vector3.ZERO, 0.05)
	kit.place()
	return kit.finish(HouseFactory._materials("plaster"))
