# SPDX-License-Identifier: GPL-3.0-or-later
class_name SquadView
extends VehicleView
## Darstellung eines Trupps zu Fuß. Die Simulation kennt nur seine Mitte. Hier läuft jeder Soldat
## für sich an seinen Platz, und je nach Zustand stehen noch entsprechend viele.

const RUN_SPEED := 9.0
const FALL_SECONDS := 0.5
## So lange bleibt jemand nach dem letzten Schuss auf dem Knie.
const ALERT_SECONDS := 4.0

static var _materials: Dictionary[Vector2i, ShaderMaterial] = {}

var _model := {}
var _crowds: Array[MultiMeshInstance3D] = []
var _terrain: Terrain
## Je Soldat Ort auf der Karte, Blickrichtung, Phase und Weite der Schritte, Knien und seit wann
## er liegt (0: steht).
var _places := PackedVector2Array()
var _facing := PackedFloat32Array()
var _phase := PackedFloat32Array()
var _stride := PackedFloat32Array()
var _kneel := PackedFloat32Array()
var _fallen := PackedFloat32Array()
var _jitter := PackedVector2Array()
## Index jedes Soldaten in seinem MultiMesh.
var _index := PackedInt32Array()
var _alert := 0.0
var _shooter := 0
## Ortschaften, deren Häusern die Soldaten ausweichen. Für die Regeln stehen sie einfach darin.
var town: Town
## Gräben, in denen sie hintereinander gehen
var trenches: TrenchNet
## Von hier laufen genesene Soldaten herbei. Ohne Lazarett stehen sie auf, wo sie liegen.
var refuge := Vector2.INF
## Wer noch auf dem Weg vom Lazarett zu seinem Trupp ist (1) und wer nicht (0).
var _returning := PackedByteArray()
## Drohne, die über einem stehenden Drohnentrupp schwebt
var _drone: TeamDrone


func setup(model: Dictionary) -> void:
	_model = model
	var key := Vector2i(type.faction, player)
	if not _materials.has(key):
		_materials[key] = SquadFactory.material(type.faction, TEAM_COLORS[player])
	var used := PackedInt32Array()
	for mesh: ArrayMesh in model.meshes:
		var crowd := MultiMeshInstance3D.new()
		crowd.multimesh = MultiMesh.new()
		crowd.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		crowd.multimesh.use_custom_data = true
		crowd.multimesh.mesh = mesh
		crowd.multimesh.instance_count = model.kinds.count(used.size())
		crowd.multimesh.custom_aabb = AABB(Vector3(-9, -4, -9), Vector3(18, 9, 18))
		crowd.material_override = _materials[key]
		add_child(crowd)
		_crowds.append(crowd)
		used.append(0)
	for kind: int in model.kinds:
		_index.append(used[kind])
		used[kind] += 1
		_places.append(Vector2.INF)
		_facing.append(0.0)
		_phase.append(randf() * TAU)
		_stride.append(0.0)
		_kneel.append(0.0)
		_fallen.append(0.0)
		_returning.append(0)
		_jitter.append(Vector2(randf_range(-0.35, 0.35), randf_range(-0.35, 0.35)))
	if model.has("drone"):
		_drone = TeamDrone.new()
		_drone.setup(model.drone, _part)
		add_child(_drone)
	_add_ring()


func _ready() -> void:
	pass


## Auf Bildern schwebt die Drohne dicht über dem Trupp.
func raise_rig() -> void:
	set_up = true
	if _drone:
		_drone.pose(2.9)


func _process(_delta: float) -> void:
	set_process(false)


func apply_pose(
	terrain: Terrain, x: float, z: float, hull_rotation: float, turret_rotation: float, delta := 0.0
) -> void:
	_terrain = terrain
	position = Vector3(x, terrain.at(x, z), z)
	if _drone:
		_drone.is_up = set_up and not aboard and not jammed
	if aboard:
		# Beim Aussteigen kommen alle aus derselben Tür.
		for i in _places.size():
			_places[i] = Vector2(x, z) + _jitter[i]
		return
	_alert = maxf(_alert - delta, 0.0)
	var gun_facing := turret_rotation if _alert > 0.0 else hull_rotation
	var standing := maxi(ceili(health * _places.size()), 1)
	var trench := trenches.leg_at(Vector2(x, z)) if trenches else PackedVector2Array()
	for i in _places.size():
		var slot: Vector2 = _model.slots[i] + _jitter[i]
		var goal := Vector2(x, z) + slot.rotated(-hull_rotation)
		if trench:
			goal = trenches.place(Vector2(x, z), trench, i, _places.size())
		elif town:
			goal = town.outside(goal)
		if _places[i] == Vector2.INF:
			_places[i] = goal
			_facing[i] = hull_rotation
		if i >= standing:
			_fallen[i] += delta
			_returning[i] = 0
		elif _fallen[i] > 0.0:
			_fallen[i] = 0.0
			if refuge != Vector2.INF:
				_places[i] = refuge + _jitter[i] * 6.0
				_returning[i] = 1
				_set_reach(refuge.distance_to(goal) + 12.0)
		else:
			_walk(i, goal, gun_facing, delta)
		_show_soldier(i)


func _walk(i: int, goal: Vector2, gun_facing: float, delta: float) -> void:
	var way := goal - _places[i]
	var step := way.limit_length(RUN_SPEED * delta)
	# Kleine Abweichungen gleicht niemand aus, sonst trippeln alle auf der Stelle.
	var walking := way.length() > (0.15 if _stride[i] > 0.1 else 0.5)
	if _returning[i] == 1:
		if way.length() < 1.5:
			_returning[i] = 0
			if not _returning.has(1):
				_set_reach(9.0)
	elif way.length() > 12.0:
		step = way
	elif not walking:
		step = Vector2.ZERO
	_places[i] += step
	if town and step:
		_places[i] = town.outside(_places[i])
	var pace := step.length() / maxf(delta, 0.001)
	_phase[i] = fposmod(_phase[i] + step.length() * 2.3, TAU)
	_stride[i] = move_toward(_stride[i], clampf(pace / 5.0, 0.0, 1.0), delta * 5.0)
	var wanted := gun_facing if _stride[i] < 0.15 else -step.angle()
	_facing[i] = rotate_toward(_facing[i], wanted, delta * 9.0)
	var kneels: bool = (_alert > 0.0 or (_drone and set_up)) and not walking and (i % 2 == 0 or _model.get("kneels", false))
	_kneel[i] = move_toward(_kneel[i], 1.0 if kneels else 0.0, delta * 4.0)


## So weit um die Mitte des Trupps herum sind Soldaten zu zeichnen.
func _set_reach(reach: float) -> void:
	for crowd in _crowds:
		crowd.multimesh.custom_aabb = AABB(Vector3(-reach, -4.0 - reach * 0.2, -reach), Vector3(reach * 2.0, 9.0 + reach * 0.4, reach * 2.0))


func _show_soldier(i: int) -> void:
	var at := _places[i]
	var turn := Basis(Vector3.UP, _facing[i])
	var ground := Vector3(at.x, _terrain.at(at.x, at.y), at.y) - position
	if _fallen[i] > 0.0:
		# Fällt nach hinten und bleibt eine Weile liegen.
		var share := minf(_fallen[i] / FALL_SECONDS, 1.0)
		turn = turn * Basis(Vector3.BACK, share * share * 1.5)
		ground.y += 0.16 * share - maxf(_fallen[i] - 14.0, 0.0) * 0.2
	var multimesh := _crowds[_model.kinds[i]].multimesh
	multimesh.set_instance_transform(_index[i], Transform3D(turn.scaled(Vector3.ONE * SquadFactory.SCALE), ground))
	var tone := 0.88 + 0.24 * fposmod(i * 0.37, 1.0)
	multimesh.set_instance_custom_data(_index[i], Color(_phase[i], _stride[i], _kneel[i], tone))


func recoil() -> void:
	_alert = ALERT_SECONDS
	var standing := maxi(ceili(health * _places.size()), 1)
	# Im Trupp schießt jeder einmal, beim Panzerabwehrtrupp nur der mit dem Startrohr.
	_shooter = 0 if _model.get("kneels", false) else (_shooter + 1) % standing


func muzzle_direction() -> Vector3:
	return Vector3(cos(_facing[_shooter]), 0.0, -sin(_facing[_shooter]))


func muzzle_position() -> Vector3:
	var at := _places[_shooter]
	var from: Vector3 = _model.muzzles[_model.kinds[_shooter]] * SquadFactory.SCALE
	from.y -= 0.43 * _kneel[_shooter]
	return Vector3(at.x, _terrain.at(at.x, at.y), at.y) + from.rotated(Vector3.UP, _facing[_shooter])


## Zu Fuß entstehen weder Abgase noch Spuren.
func leave_traces(_effects: Effects, _delta: float) -> void:
	pass


func show_damage() -> void:
	pass


func perish(_effects: Effects) -> void:
	_marker.free()
	health = 0.0
	if _drone:
		_drone.crash()
	var fall := func(time: float) -> void:
		for i in _places.size():
			_fallen[i] = maxf(_fallen[i], time - i * 0.08)
			_show_soldier(i)
	var tween := create_tween()
	tween.tween_method(fall, 0.01, 1.5, 1.5)
	tween.tween_interval(12.0)
	tween.tween_property(self, "position:y", position.y - 0.8, 3.0)
	tween.tween_callback(queue_free)
