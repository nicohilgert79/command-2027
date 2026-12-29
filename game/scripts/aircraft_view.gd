# SPDX-License-Identifier: GPL-3.0-or-later
class_name AircraftView
extends VehicleView
## Darstellung von Hubschraubern und Drohnen. Die Simulation kennt keine Höhe, Fluglage und
## Kreise der Drohnen gibt es nur hier.

const ALTITUDE := 14.0
const DRONE_ALTITUDE := 24.0
## Drohnen können nicht stehen bleiben. Über ihrem Platz fliegen sie Kreise.
const LOITER_RADIUS := 11.0
const LOITER_SPEED := 13.0
## So viel Luft bleibt mindestens unter dem Rumpf, wenn sie ein Dach überfliegen.
const ROOF_GAP := 3.0

## Klein, langsam und ohne Besatzung
var is_drone := false
## Hubschrauber neigen sich nach vorne, wenn sie fliegen.
var hovers := true
## Dächer, über die sie steigen, auf Bildern und in der Werkbank `null`
var skyline: Skyline
## Zusätzliche Höhe über einem Dach
var _clearance := 0.0
var _rotors: Array[Node3D] = []
var _spins: Array[Dictionary] = []
var _muzzles: Array = []
var _side := 0
var _height := INF
var _before := Vector2.INF
var _velocity := Vector2.ZERO
var _tilt := Vector2.ZERO
var _loiter := 0.0
var _angle := randf() * TAU
var _wash := 0.0
var _sway := randf() * 100.0
var _was_facing := 0.0


func setup(model: Dictionary) -> void:
	_hull = _part(model.hull)
	add_child(_hull)
	is_drone = model.get("drone", false)
	hovers = not is_drone
	_muzzles = model.get("muzzles", [])
	_spins.assign(model.rotors)
	for rotor in _spins:
		var node := _part(rotor.mesh)
		node.position = rotor.at
		node.basis = Basis(rotor.axis, randf() * TAU)
		add_child(node)
		_rotors.append(node)
	_add_ring()


func _ready() -> void:
	set_process(true)


func _process(delta: float) -> void:
	for i in _rotors.size():
		_rotors[i].rotate_object_local(_spins[i].axis, _spins[i].rate * TAU * delta)


## Nebeneinander fliegende Maschinen sind gestaffelt, damit sich die Rotoren nicht berühren.
func altitude() -> float:
	return DRONE_ALTITUDE + id % 3 * 1.5 if is_drone else ALTITUDE + (id % 3 - 1) * 2.6


## Hebt die Höhe `level` in der Welt an, wo Dächer im Weg sind. Sie steigt schon vorher.
func _over_roofs(here: Vector2, level: float, delta: float) -> float:
	if skyline == null:
		return level
	var wanted := 0.0
	for share: float in [0.0, 0.5, 1.0, 1.5]:
		wanted = maxf(wanted, skyline.over(here + _velocity * share, ROOF_GAP + 1.5) - level)
	_clearance = wanted if delta <= 0.0 else lerpf(_clearance, wanted, 1.0 - exp(-2.2 * delta))
	return Skyline.higher(level + _clearance, skyline.over(here, ROOF_GAP))


func apply_pose(
	terrain: Terrain, x: float, z: float, hull_rotation: float, _turret_rotation: float, delta := 0.0
) -> void:
	var here := Vector2(x, z)
	if _before == Vector2.INF or delta <= 0.0:
		_before = here
		_was_facing = hull_rotation
	var ease_in := 1.0 - exp(-4.0 * delta)
	var velocity := (here - _before) / delta if delta > 0.0 else Vector2.ZERO
	_before = here
	var pull := (velocity - _velocity).limit_length(12.0)
	_velocity = _velocity.lerp(velocity, ease_in)
	speed = _velocity.length()

	# Über Hügeln steigt sie rechtzeitig, statt jeder Bodenwelle zu folgen.
	var ahead := here + _velocity * 0.8
	var ground := maxf(terrain.at(x, z), terrain.at(ahead.x, ahead.y))
	_height = ground if _height == INF else lerpf(_height, ground, 1.0 - exp(-1.2 * delta))
	var facing := hull_rotation
	if is_drone:
		var waiting := smoothstep(6.0, 2.0, speed)
		_loiter = move_toward(_loiter, waiting, delta * 0.5)
		_angle = fposmod(_angle + LOITER_SPEED / LOITER_RADIUS * delta, TAU)
		here += Vector2.from_angle(_angle) * LOITER_RADIUS * _loiter
		facing = lerp_angle(hull_rotation, -_angle - PI / 2.0, _loiter)
	var turn := wrapf(facing - _was_facing, -PI, PI) / maxf(delta, 0.001)
	_was_facing = facing
	var forward := Vector2(cos(facing), -sin(facing))
	var lean := Vector2(clampf(speed * 0.008 + pull.dot(forward) * 0.05, -0.2, 0.3), clampf(turn * 0.22, -0.4, 0.4))
	if not hovers:
		lean = Vector2(0.0, lerpf(lean.y, 0.42, _loiter))
	_tilt = _tilt.lerp(lean, 1.0 - exp(-3.0 * delta))
	_sway += delta
	var bob := Vector3(sin(_sway * 0.7), sin(_sway * 1.1) * 0.8, cos(_sway * 0.9)) * (0.22 if hovers else 0.12)
	transform = Transform3D(
		Basis(Vector3.UP, facing) * Basis(Vector3.BACK, -_tilt.x) * Basis(Vector3.RIGHT, -_tilt.y),
		Vector3(here.x, _over_roofs(here, _height + altitude(), delta), here.y) + bob)


func recoil() -> void:
	_side += 1


func muzzle_direction() -> Vector3:
	return global_basis.x


func muzzle_position() -> Vector3:
	return global_transform * (_muzzles[_side % _muzzles.size()] as Vector3)


## Hubschrauber wirbeln am Boden Staub auf, beschädigte rauchen.
func leave_traces(effects: Effects, delta: float) -> void:
	if not is_drone:
		_wash -= delta
		if _wash <= 0.0:
			_wash = randf_range(0.07, 0.13)
			effects.rotor_wash(global_position)
	if health < 0.5:
		effects.trail_smoke(self, Vector3(-1.4, 0.8, 0.0), delta)


## Stürzt trudelnd ab, explodiert am Boden und bleibt ausgebrannt liegen.
func perish(effects: Effects) -> void:
	_marker.free()
	var from := position
	var drift := Vector3(_velocity.x, 0.0, _velocity.y) * 0.6 + Vector3(randf_range(-2.0, 2.0), 0.0, randf_range(-2.0, 2.0))
	var seconds := 1.5 if is_drone else 1.9
	var ground := effects.battlefield.ground(from.x + drift.x * seconds, from.z + drift.z * seconds)
	var start := basis.orthonormalized()
	var spin := randf_range(5.0, 8.0) * (1.0 if randf() < 0.5 else -1.0)
	effects.burst(from, 0.35 if is_drone else 0.7)
	if not is_drone:
		effects.burn(self, Vector3(-1.0, 0.9, 0.0), 1.6, seconds, 0.2)
	var fall := func(share: float) -> void:
		position = from.lerp(ground, share)
		position.y = lerpf(from.y, ground.y + (0.3 if is_drone else 1.0), share * share)
		basis = Basis(Vector3.UP, spin * share * share * seconds * 0.5) * start * Basis(Vector3.BACK, -0.45 * share) * Basis(Vector3.RIGHT, 0.5 * share)
	var crash := func() -> void:
		set_process(false)
		_burn(self, SOOTY)
		_set_soot(1.0)
		for rotor in _rotors:
			rotor.rotation += Vector3(randf_range(-0.25, 0.25), 0.0, randf_range(-0.25, 0.25))
			rotor.visible = randf() < 0.6
		if is_drone:
			effects.burst(position, 0.3)
		else:
			effects.explosion(ground, "fuel")
			effects.burn(self, Vector3(-0.5, 0.6, 0.0), 2.2, WRECK_SECONDS * 0.45, WRECK_SECONDS * 0.5)
	var tween := create_tween()
	tween.tween_method(fall, 0.0, 1.0, seconds)
	tween.tween_callback(crash)
	tween.tween_interval(6.0 if is_drone else WRECK_SECONDS)
	tween.tween_property(self, "position:y", ground.y - 3.5, 4.0)
	tween.tween_callback(queue_free)
