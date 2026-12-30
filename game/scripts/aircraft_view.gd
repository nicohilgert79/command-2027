# SPDX-License-Identifier: GPL-3.0-or-later
class_name AircraftView
extends VehicleView
## Darstellung von Hubschraubern und Drohnen. Die Simulation sagt nur, wo sie sind und welcher Anteil der
## Flughöhe erreicht ist. Fluglage, Rotoren und Kreise der Drohnen gibt es nur hier.

const ALTITUDE := 14.0
const DRONE_ALTITUDE := 24.0
## Drohnen können nicht stehen bleiben. Über ihrem Platz fliegen sie Kreise.
const LOITER_RADIUS := 11.0
const LOITER_SPEED := 13.0
## So viel Luft bleibt mindestens unter dem Rumpf, wenn sie ein Dach überfliegen.
const ROOF_GAP := 3.0
## So schnell steigen und sinken sie höchstens, als Anteil der Flughöhe je Sekunde, und so schnell ändert sich
## das.
const CLIMB := 0.62
const SINK := 0.62
const HEAVE := 1.1
## Rotoren laufen so viele Sekunden nach dem Aufsetzen noch weiter und danach so schnell aus.
const COOLING := 2.5
const SPIN_DOWN := 0.28
const SPIN_UP := 1.3

## Klein, langsam und ohne Besatzung
var is_drone := false
## Hubschrauber neigen sich nach vorne, wenn sie fliegen.
var hovers := true
## Dächer, über die sie steigen, auf Bildern und in der Werkbank `null`
var skyline: Skyline
## Steht auf seinem Platz am Boden.
var parked := false
## Anteil der Flughöhe von 0 bis 1, siehe `climb`
var lift := 1.0
## Höhe der Fläche darunter, solange sie auf ihrem Flugplatz ist, sonst NAN
var apron := NAN
## Nummer des Landeplatzes. Nachbarn stellen ihre Rotorblätter versetzt ab, damit sie sich nicht berühren.
var bay := 0
## Wie schnell sich `lift` gerade ändert. Vor dem ersten Bild NAN
var _rate := NAN
## Höhe des Rumpfs über dem Boden, wenn die Maschine steht
var _rest := 0.0
var _turning := 1.0
var _cooling := COOLING
var _angles := PackedFloat32Array()
var _level := NAN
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
	_rest = -(model.hull as Mesh).get_aabb().position.y
	_spins.assign(model.rotors)
	for rotor in _spins:
		var node := _part(rotor.mesh)
		node.position = rotor.at
		add_child(node)
		_rotors.append(node)
		_angles.append(randf() * TAU)
	_turn_rotors(0.0)
	_add_ring()


func _ready() -> void:
	set_process(true)


func _process(delta: float) -> void:
	_cooling = COOLING if lift > 0.01 or not parked else _cooling - delta
	_turning = move_toward(_turning, 1.0 if _cooling > 0.0 else 0.0, delta * (SPIN_UP if _cooling > 0.0 else SPIN_DOWN))
	_turn_rotors(delta)


## Drehen sich die Rotoren?
func is_turning() -> bool:
	return _turning > 0.05


## Zum Schluss dreht ein Hauptrotor langsam weiter, bis seine Blätter richtig stehen.
func _turn_rotors(delta: float) -> void:
	for i in _rotors.size():
		var spin := _spins[i]
		if is_turning() or not spin.has("blades"):
			_angles[i] = fposmod(_angles[i] + spin.rate * TAU * delta * _turning, TAU)
		else:
			var step: float = TAU / spin.blades
			var offset := (PI / 4.0 if spin.blades == 4 else 0.0) + (step / 2.0 if bay % 2 else 0.0)
			_angles[i] = move_toward(_angles[i], ceilf((_angles[i] - offset) / step - 0.001) * step + offset, delta * 0.7)
		_rotors[i].basis = Basis(spin.axis, _angles[i])


## Nähert sich der Höhe, die die Simulation nennt. Die ändert sich in Stufen und kann springen, zum Beispiel wenn
## ein Flugzeug seinen Horst verlässt, durchstartet oder ihn verliert. Das Fluggerät fliegt dagegen einen Bogen.
func climb(wanted: float, delta: float) -> void:
	if is_nan(_rate) or delta <= 0.0:
		_rate = 0.0
		lift = wanted
		return
	var limits := _climbing()
	_rate = move_toward(_rate, clampf((wanted - lift) * 4.0, -limits.y, limits.x), limits.z * delta)
	lift = clampf(lift + _rate * delta, 0.0, 1.0)


## Höchstes Tempo beim Steigen und Sinken und wie schnell es sich ändert
func _climbing() -> Vector3:
	return Vector3(CLIMB, SINK, HEAVE)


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
		var waiting := smoothstep(6.0, 2.0, speed) * smoothstep(0.9, 1.0, lift)
		_loiter = move_toward(_loiter, waiting, delta * 0.5)
		_angle = fposmod(_angle + LOITER_SPEED / LOITER_RADIUS * delta, TAU)
		here += Vector2.from_angle(_angle) * LOITER_RADIUS * _loiter
		facing = lerp_angle(hull_rotation, -_angle - PI / 2.0, _loiter)
	var turn := wrapf(facing - _was_facing, -PI, PI) / maxf(delta, 0.001)
	_was_facing = facing
	var forward := Vector2(cos(facing), -sin(facing))
	var lean := Vector2(clampf(speed * 0.008 + pull.dot(forward) * 0.05, -0.2, 0.3), clampf(turn * 0.22, -0.4, 0.4))
	var eased := smoothstep(0.0, 1.0, lift)
	var standing := (terrain.at(x, z) if is_nan(apron) else apron) + _rest
	var level := lerpf(standing, _over_roofs(here, _height + altitude(), delta), eased)
	if not hovers:
		# Drohnen sinken mit der Nase voran und heben sie beim Start.
		var rise := (level - _level) / maxf(delta, 0.001) if not is_nan(_level) and delta > 0.0 else 0.0
		lean = Vector2(-clampf(atan2(rise, maxf(speed, 6.0)), -0.3, 0.3) * 0.7, lerpf(lean.y, 0.42, _loiter))
	_level = level
	_tilt = _tilt.lerp(lean * smoothstep(0.0, 0.25, lift), 1.0 - exp(-3.0 * delta))
	if lift <= 0.0:
		_tilt = _tilt.move_toward(Vector2.ZERO, delta)
	_sway += delta
	var bob := Vector3(sin(_sway * 0.7), sin(_sway * 1.1) * 0.8, cos(_sway * 0.9)) * (0.22 if hovers else 0.12) * eased
	transform = Transform3D(
		Basis(Vector3.UP, facing) * Basis(Vector3.BACK, -_tilt.x) * Basis(Vector3.RIGHT, -_tilt.y),
		Vector3(here.x, level, here.y) + bob)
	_marker.position.y = 0.12 - _rest if lift < 0.2 else 0.0


func recoil() -> void:
	_side += 1


func muzzle_direction() -> Vector3:
	return global_basis.x


func muzzle_position() -> Vector3:
	return global_transform * (_muzzles[_side % _muzzles.size()] as Vector3)


## Hubschrauber wirbeln am Boden Staub auf, beschädigte rauchen.
func leave_traces(effects: Effects, delta: float) -> void:
	if not is_drone and is_turning():
		_wash -= delta
		if _wash <= 0.0:
			_wash = randf_range(0.07, 0.13)
			effects.rotor_wash(global_position)
	if health < 0.5 and not parked:
		effects.trail_smoke(self, Vector3(-1.4, 0.8, 0.0), delta)


## Tempo und Richtung über Grund
func velocity() -> Vector3:
	return Vector3(_velocity.x, 0.0, _velocity.y)


## Stürzt trudelnd ab, explodiert am Boden und bleibt ausgebrannt liegen. Wer am Boden steht, brennt dort aus.
func perish(effects: Effects) -> void:
	_marker.free()
	if lift < 0.05:
		_burn_down(effects)
		return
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


func _burn_down(effects: Effects) -> void:
	set_process(false)
	var ground := position.y - _rest
	effects.explosion(position, "vehicle" if is_drone else "fuel")
	_burn(self, SOOTY)
	_set_soot(1.0)
	basis = basis * Basis(Vector3.RIGHT, 0.14 * (1.0 if randf() < 0.5 else -1.0))
	position.y -= _rest * 0.3
	for rotor in _rotors:
		rotor.rotation += Vector3(randf_range(-0.2, 0.2), 0.0, randf_range(-0.2, 0.2))
		rotor.visible = randf() < 0.7
	effects.burn(self, Vector3(-0.5, 0.6, 0.0), 1.2 if is_drone else 2.2, WRECK_SECONDS * 0.45, WRECK_SECONDS * 0.5)
	var tween := create_tween()
	tween.tween_interval(WRECK_SECONDS)
	tween.tween_property(self, "position:y", ground - 3.5, 4.0)
	tween.tween_callback(queue_free)
