# SPDX-License-Identifier: GPL-3.0-or-later
class_name JetView
extends AircraftView
## Darstellung eines Kampfflugzeugs. Die Simulation sagt nur, wo es ist und welcher Anteil der
## Flughöhe erreicht ist. Kurvenlage, Fahrwerk, Nachbrenner und Waffen unter den Flügeln gibt es hier.

const CRUISE := 21.0
const FALL_SECONDS := 2.3
## Darunter ist das Fahrwerk ausgefahren.
const GEAR_BELOW := 0.55
## So schnell steigt und sinkt es höchstens, als Anteil der Flughöhe je Sekunde, und so schnell ändert sich das.
const CLIMB := 0.75
const SINK := 1.3
const HEAVE := 2.6

## Anteil der Flughöhe von 0 bis 1, siehe `climb`
var lift := 0.0
## Steht auf seinem Platz im Fliegerhorst.
var parked := true
## Höhe der Fläche darunter, solange es auf seinem Horst ist, sonst NAN
var apron := NAN
var _rest := 0.0
## Wie schnell sich `lift` gerade ändert. Vor dem ersten Bild NAN
var _rate := NAN
var _gear: MeshInstance3D
var _stores: Array[MeshInstance3D] = []
var _flames: Array[MeshInstance3D] = []
var _flame_sizes := PackedFloat32Array()
var _tips: Array[Vector3] = []
var _thrust := 0.0
var _bank := 0.0
var _pitch := 0.0
var _altitude := NAN
var _pace := 0.0


func setup(model: Dictionary) -> void:
	_hull = _part(model.hull)
	add_child(_hull)
	hovers = false
	_gear = _part(model.gear)
	_hull.add_child(_gear)
	_rest = model.rest
	_tips.assign(model.tips)
	_muzzles = model.stores if not model.stores.is_empty() else [Vector3(1.0, -0.6, 0.0)]
	for at: Vector3 in model.stores:
		if model.store:
			var store := _part(model.store)
			store.position = at
			_hull.add_child(store)
			_stores.append(store)
	for nozzle: Dictionary in model.nozzles:
		var flame := MeshInstance3D.new()
		flame.mesh = JetFactory.flame()
		flame.position = nozzle.at + Vector3.LEFT * 0.3
		flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_hull.add_child(flame)
		_flames.append(flame)
		_flame_sizes.append(nozzle.radius)
	_show_thrust()
	_add_ring()


func _process(delta: float) -> void:
	var wanted := 0.0
	if lift > 0.02 or (not parked and _pace > 0.1):
		wanted = 1.0 if lift < 0.98 and pull >= 0.0 and _pace > 0.0 else 0.34
	_thrust = move_toward(_thrust, wanted if not parked else 0.0, delta * 2.2)
	_show_thrust()


func _show_thrust() -> void:
	for i in _flames.size():
		_flames[i].visible = _thrust > 0.03
		var flicker := randf_range(0.9, 1.08)
		_flames[i].scale = Vector3(_thrust * flicker, 0.7 + 0.3 * _thrust, 0.7 + 0.3 * _thrust) * _flame_sizes[i]


## Nähert sich der Höhe, die zu seiner Stelle auf der Bahn gehört. Die springt, sobald es seinen Horst verlässt,
## durchstartet oder ihn verliert, das Flugzeug fliegt dagegen einen Bogen.
func climb(wanted: float, delta: float) -> void:
	if is_nan(_rate) or delta <= 0.0:
		_rate = 0.0
		lift = wanted
		return
	_rate = move_toward(_rate, clampf((wanted - lift) * 4.0, -SINK, CLIMB), HEAVE * delta)
	lift = clampf(lift + _rate * delta, 0.0, 1.0)
	if parked:
		lift = minf(lift, wanted)


## Höhe über dem Boden. Verbände sind leicht gestaffelt.
func altitude() -> float:
	var eased := lift * lift * (3.0 - 2.0 * lift)
	return lerpf(_rest, CRUISE + (id % 4 - 1.5) * 1.3, eased)


func apply_pose(
	terrain: Terrain, x: float, z: float, hull_rotation: float, _turret_rotation: float, delta := 0.0
) -> void:
	var here := Vector2(x, z)
	if _before == Vector2.INF or delta <= 0.0:
		_before = here
		_was_facing = hull_rotation
	var velocity := (here - _before) / delta if delta > 0.0 else Vector2.ZERO
	_before = here
	_velocity = _velocity.lerp(velocity, 1.0 - exp(-6.0 * delta))
	speed = _velocity.length()
	pull = lerpf(pull, (speed - _pace) / maxf(delta, 0.001), 1.0 - exp(-4.0 * delta)) if delta > 0.0 else 0.0
	_pace = speed

	var ahead := here + _velocity * 0.7
	var flying := maxf(terrain.at(x, z), terrain.at(ahead.x, ahead.y))
	var standing := terrain.at(x, z) if is_nan(apron) else apron
	var ground := lerpf(standing, flying, smoothstep(0.0, 0.6, lift))
	if _height == INF or delta <= 0.0:
		_height = ground
	else:
		_height = lerpf(_height, ground, 1.0 - exp(-lerpf(14.0, 1.4, minf(lift * 2.0, 1.0)) * delta))
	var turn := wrapf(hull_rotation - _was_facing, -PI, PI) / maxf(delta, 0.001)
	_was_facing = hull_rotation
	_bank = lerpf(_bank, clampf(turn * 0.95, -1.25, 1.25) * smoothstep(0.2, 0.8, lift), 1.0 - exp(-4.5 * delta))
	var altitude := altitude()
	var climb := (altitude - _altitude) / maxf(delta, 0.001) if not is_nan(_altitude) and delta > 0.0 else 0.0
	_altitude = altitude
	# Beim Aufsetzen bleibt die Nase oben, sonst zeigt sie dorthin, wohin es fliegt.
	var nose := atan2(climb, maxf(speed, 6.0))
	if nose < 0.0 and lift < 0.5:
		nose = 0.14 * smoothstep(0.0, 0.1, lift)
	_pitch = lerpf(_pitch, clampf(nose, -0.3, 0.5), 1.0 - exp(-3.5 * delta))
	var level := _height + altitude
	if lift > 0.7:
		level = lerpf(level, _over_roofs(here, level, delta), smoothstep(0.7, 1.0, lift))
	transform = Transform3D(Basis(Vector3.UP, hull_rotation), Vector3(x, level, z))
	_hull.basis = Basis(Vector3.BACK, _pitch) * Basis(Vector3.RIGHT, -_bank)
	_marker.position.y = 0.12 - _rest if lift < 0.2 else 0.0
	_gear.visible = lift < GEAR_BELOW
	_gear.position.y = smoothstep(0.35, GEAR_BELOW, lift) * _rest * 0.7
	for i in _stores.size():
		_stores[i].visible = i >= roundi((1.0 - cargo) * _stores.size())


func recoil() -> void:
	_side = clampi(roundi((1.0 - cargo) * _muzzles.size()), 0, _muzzles.size() - 1)


func muzzle_direction() -> Vector3:
	return global_basis.x


func muzzle_position() -> Vector3:
	return _hull.global_transform * (_muzzles[_side % _muzzles.size()] as Vector3)


## In engen Kurven reißen an den Flügelspitzen Kondensfäden ab, beschädigte Flugzeuge rauchen.
func leave_traces(effects: Effects, delta: float) -> void:
	if lift > 0.6 and absf(_bank) > 0.75:
		for tip in _tips:
			effects.vapour(_hull.global_transform * tip, _velocity, delta)
	if health < 0.5 and not parked:
		effects.trail_smoke(self, Vector3(-3.0, 0.5, 0.0), delta)


## In der Luft getroffen geht es brennend zu Boden, auf seinem Platz explodiert es mit allem, was
## darunter hängt.
func perish(effects: Effects) -> void:
	_marker.free()
	for store in _stores:
		store.visible = false
	for flame in _flames:
		flame.visible = false
	set_process(false)
	if lift < 0.05:
		effects.explosion(position, "fuel" if cargo < 0.5 else "ammo")
		_scorch(effects)
		_hull.rotation = Vector3(0.24 * (1.0 if randf() < 0.5 else -1.0), 0.0, -0.05)
		_hull.position.y -= _rest * 0.45
		_gear.visible = false
		_sink(create_tween(), position.y - _rest)
		return
	var from := position
	var drift := Vector3(_velocity.x, 0.0, _velocity.y) * 0.8
	var ground := effects.battlefield.ground(from.x + drift.x * FALL_SECONDS, from.z + drift.z * FALL_SECONDS)
	var start := _hull.basis
	var side := 1.0 if randf() < 0.5 else -1.0
	effects.burst(from, 0.8)
	effects.burn(self, Vector3(-2.5, 0.4, 0.0), 1.9, FALL_SECONDS, 0.3)
	var fall := func(share: float) -> void:
		position = from.lerp(ground, share)
		position.y = lerpf(from.y, ground.y + 0.9, share * share)
		_hull.basis = Basis(Vector3.BACK, -0.75 * share) * Basis(Vector3.RIGHT, 7.0 * side * share * share) * start
	var crash := func() -> void:
		effects.explosion(ground, "fuel")
		effects.explosion(ground + Vector3(_velocity.x, 0.0, _velocity.y).normalized() * 5.0, "vehicle")
		_scorch(effects)
	var tween := create_tween()
	tween.tween_method(fall, 0.0, 1.0, FALL_SECONDS)
	tween.tween_callback(crash)
	_sink(tween, ground.y)


func _scorch(effects: Effects) -> void:
	_burn(self, SOOTY)
	_set_soot(1.0)
	effects.burn(self, Vector3(-1.0, 0.6, 0.0), 2.4, WRECK_SECONDS * 0.45, WRECK_SECONDS * 0.5)


func _sink(tween: Tween, ground: float) -> void:
	tween.tween_interval(WRECK_SECONDS)
	tween.tween_property(self, "position:y", ground - 3.5, 4.0)
	tween.tween_callback(queue_free)
