# SPDX-License-Identifier: GPL-3.0-or-later
class_name Mechanics
extends MultiMeshInstance3D
## Zwei Monteure einer Werkstatt oder eines Flugplatzes. Sie laufen aus der Halle zu einer beschädigten Maschine, arbeiten kniend daran
## und gehen danach zurück. Nur Zierde: Die Reparatur selbst rechnet die Simulation.

const COUNT := 2
const SPEED := 5.2
## Steht etwas im Weg, weicht jeder so weit zur Seite aus.
const DETOURS: Array[float] = [0.4, 0.8, 1.2, 1.6, 2.0, 2.4, 2.8]

enum Task { LEAVE, WORK, RETURN, ENTER, DONE }


class Mechanic:
	var task := Task.LEAVE
	var place := Vector2.ZERO
	var facing := 0.0
	var phase := randf() * TAU
	var stride := 0.0
	var posture := 0.0
	var hands := 0.0
	## Seite, auf der er gerade um etwas herumgeht, 0 auf geradem Weg
	var side := 0.0
	var size := Vector3.ONE * randf_range(0.95, 1.05) * SquadFactory.SCALE


static var _models: Dictionary[int, ArrayMesh] = {}
static var _materials: Dictionary[Vector2i, ShaderMaterial] = {}

var station: StructureView
## Fahrzeug, um das sie sich kümmern, danach `null`
var vehicle: VehicleView
var _men: Array[Mechanic] = []
var _terrain: Terrain
var _skyline: Skyline
var _time := randf() * 9.0


func _init(from: StructureView, to: VehicleView, terrain: Terrain, skyline: Skyline) -> void:
	station = from
	vehicle = to
	_terrain = terrain
	_skyline = skyline
	var key := Vector2i(from.faction, Sides.hue(from.player))
	var roles: Array[String] = ["mechanic", "welder"]
	if not _models.has(key.x):
		_models[key.x] = SoldierFactory.build(key.x, SquadFactory.UNIFORMS[key.x], roles)
	if not _materials.has(key):
		_materials[key] = SquadFactory.material(key.x, Sides.color(from.player))
	material_override = _materials[key]
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = _models[key.x]
	multimesh.instance_count = COUNT
	multimesh.custom_aabb = AABB(Vector3(-70.0, -12.0, -70.0), Vector3(140.0, 30.0, 140.0))
	set_instance_shader_parameter("holds", SoldierFactory.holds(roles))
	set_instance_shader_parameter("seed", randf())
	position = from.position
	for i in COUNT:
		var man := Mechanic.new()
		man.place = _door(i)
		man.facing = from.rotation.y - PI / 2.0
		_men.append(man)
		_write(i, man)


## Arbeitet gerade jemand am Fahrzeug?
func are_working() -> bool:
	return _men.any(func(man: Mechanic) -> bool: return man.task == Task.WORK and man.posture > 0.5)


func is_done() -> bool:
	return _men.all(func(man: Mechanic) -> bool: return man.task == Task.DONE)


func advance(delta: float) -> void:
	_time += delta
	if vehicle and (not is_instance_valid(vehicle) or vehicle.is_queued_for_deletion() or vehicle.health <= 0.0 or vehicle.mending <= 0.0):
		vehicle = null
	if not is_instance_valid(station) or station.is_queued_for_deletion():
		station = null
	for i in COUNT:
		var man := _men[i]
		if man.task == Task.DONE:
			continue
		if not vehicle and man.task in [Task.LEAVE, Task.WORK]:
			man.task = Task.RETURN if man.task == Task.WORK else Task.ENTER
		_act(i, man, delta)
		_write(i, man)


func _act(i: int, man: Mechanic, delta: float) -> void:
	var goal := man.place
	if station or man.task == Task.WORK:
		match man.task:
			Task.LEAVE, Task.RETURN: goal = _gate(i)
			Task.WORK: goal = _post(i)
			Task.ENTER: goal = _door(i)
	var way := goal - man.place
	var far := way.length()
	var works := man.task == Task.WORK and far < (0.4 if man.stride > 0.0 else 1.2)
	if not works and far > 0.05:
		if man.task != Task.LEAVE and man.task != Task.ENTER:
			way = _around(man, way)
		man.place += way.normalized() * minf(SPEED * delta, far)
		man.facing = rotate_toward(man.facing, -way.angle(), delta * 9.0)
		man.phase = fposmod(man.phase + SPEED * delta / 0.62, TAU)
	man.stride = move_toward(man.stride, 0.0 if works else 1.0, delta * 4.0)
	man.posture = move_toward(man.posture, 1.0 if works else 0.0, delta * 2.4)
	man.hands = move_toward(man.hands, 0.72 + 0.28 * sin(_time * (5.0 + i)) if works else 0.0, delta * 4.0)
	if works:
		var at := Vector2(vehicle.position.x, vehicle.position.z)
		man.facing = rotate_toward(man.facing, -(at - man.place).angle(), delta * 6.0)
	elif far <= SPEED * delta + 0.05:
		match man.task:
			Task.LEAVE: man.task = Task.WORK
			Task.RETURN: man.task = Task.ENTER
			Task.ENTER: man.task = Task.DONE


## Richtung zum Ziel, die nicht durch ein Gebäude führt. Bis der Weg wieder frei ist, bleibt er auf einer Seite,
## sonst liefe er vor einer Wand hin und her.
func _around(man: Mechanic, way: Vector2) -> Vector2:
	# Zwischen Halle und Landeplätzen steht nichts, auch wenn die ganze Fläche als Gebäude zählt.
	if _is_free(man.place, way) or station and station.type.pads:
		man.side = 0.0
		return way
	var sides: Array[float] = [1.0, -1.0]
	if man.side:
		sides = [man.side]
	for turn in DETOURS:
		for side in sides:
			var other := way.rotated(turn * side)
			if _is_free(man.place, other):
				man.side = side
				return other
	man.side = 0.0
	return way


func _is_free(from: Vector2, way: Vector2) -> bool:
	for ahead: float in [0.6, 1.3, 2.0]:
		if _skyline.at(from + way.limit_length(ahead), 0.3):
			return false
	return true


## Neben dem Fahrzeug, einer auf jeder Seite
func _post(i: int) -> Vector2:
	var side := -1.0 if i == 0 else 1.0
	var at := vehicle.global_transform * Vector3(0.6 * side, 0.0, side * 2.5)
	return Vector2(at.x, at.z)


func _gate(i: int) -> Vector2:
	if station.type.pads:
		return _in_station(Vector3(BuildingParts.HALL_DOOR.x + i * 1.6, 0.0, BuildingParts.HALL_DOOR.z))
	return _in_station(Vector3(i * 1.6 - 0.8, 0.0, station.type.size.y / 2.0 + 0.8))


func _door(i: int) -> Vector2:
	if not station:
		return _men[i].place
	if station.type.pads:
		return _in_station(Vector3(BuildingParts.HALL_DOOR.x + i * 1.6, 0.0, BuildingParts.HALL_DOOR.z - 4.5))
	return _in_station(Vector3(i * 1.6 - 0.8, 0.0, -station.type.size.y * 0.16))


func _in_station(spot: Vector3) -> Vector2:
	var at := station.global_transform * spot if station.is_inside_tree() else station.transform * spot
	return Vector2(at.x, at.z)


func _write(i: int, man: Mechanic) -> void:
	var at := Vector3(man.place.x, _terrain.at(man.place.x, man.place.y), man.place.y)
	if station and station.type.pads:
		at.y = maxf(at.y, station.position.y + 0.21)
	var size := man.size if man.task != Task.DONE else Vector3.ZERO
	multimesh.set_instance_transform(i, Transform3D(Basis(Vector3.UP, man.facing) * Basis.from_scale(size), at - position))
	multimesh.set_instance_custom_data(i, Color(man.phase, man.stride, man.posture, man.hands))
