# SPDX-License-Identifier: GPL-3.0-or-later
class_name Prop
extends MeshInstance3D
## Ein Stück Kleinkram auf der Karte. Es fliegt, rollt, kippt oder wird platt, wenn `Props` es will.

signal landed(speed: float)

enum Motion { REST, FLY, SETTLE, ROLL, TOPPLE }

const GRAVITY := 15.0
const TOPPLE_SECONDS := 1.25
const PRESS_SECONDS := 0.22
## Rollen auf Rädern und bleiben dabei stehen, Waggons nur vor und zurück.
const WHEELED: Array[String] = ["trolley", "wagon", "tanker"]

var kind := ""
var motion := Motion.REST
var velocity := Vector3.ZERO
## Achse, ihre Länge ist die Drehung in rad/s.
var spin := Vector3.ZERO
## Schon einmal getroffen oder überfahren
var spent := false
var is_flat := false
## Ausgelaufen, bei Autos: ohne Scheiben
var is_empty := false
## In dieser Zelle führt es `Props`.
var cell := Vector2i(-1000, -1000)
## Vorher reagiert es nicht noch einmal, sonst zählte ein Treffer doppelt.
var quiet_until := 0.0
## Nachbarn in der Reihe, bei Strommasten
var line: Array[Prop] = []

var _middle := Vector3.ZERO
var _half := Vector3.ONE
var _pressed := 0.0
var _axis := Vector3.RIGHT
var _age := 0.0
var _upright := Basis.IDENTITY


func setup(what: String, paint := Color.WHITE) -> void:
	kind = what
	become(what)
	var tone := paint.srgb_to_linear()
	set_instance_shader_parameter("paint", Vector3(tone.r, tone.g, tone.b))


## Wechselt das Modell, etwa wenn der Kopf ab ist.
func become(model: String) -> void:
	mesh = PropFactory.mesh(model)
	var box := mesh.get_aabb()
	_middle = box.get_center()
	_half = box.size / 2.0


func height() -> float:
	return _half.y * 2.0


## So weit reicht es zur Seite.
func reach() -> float:
	return maxf(_half.x, _half.z) * 0.85 if motion != Motion.TOPPLE else 0.5


func centre() -> Vector3:
	return transform * _middle


func launch(push: Vector3, turning: Vector3) -> void:
	velocity = push
	spin = turning
	motion = Motion.FLY


func roll(push: Vector3) -> void:
	velocity = push * Vector3(1, 0, 1)
	motion = Motion.ROLL


## Kippt um den Fuß in Richtung `way`.
func topple(way: Vector3) -> void:
	if motion == Motion.TOPPLE:
		return
	var flat := (way * Vector3(1, 0, 1)).normalized()
	_axis = Vector3.UP.cross(flat if flat else Vector3.RIGHT)
	_upright = basis
	_age = 0.0
	motion = Motion.TOPPLE


func press() -> void:
	is_flat = true
	motion = Motion.REST
	# Platt wird es immer auf den Rädern.
	var ahead := (basis.x * Vector3(1, 0, 1)).normalized()
	if ahead:
		basis = Basis(ahead, Vector3.UP, ahead.cross(Vector3.UP))


## Liefert, ob es sich noch bewegt.
func advance(delta: float, field: Battlefield) -> bool:
	if is_flat and _pressed < 1.0:
		_pressed = minf(_pressed + delta / PRESS_SECONDS, 1.0)
		set_instance_shader_parameter("pressed", _pressed)
		position.y = lerpf(position.y, field.terrain.at(position.x, position.z), 0.5)
	match motion:
		Motion.FLY:
			_fly(delta, field)
		Motion.SETTLE:
			_settle(delta, field)
		Motion.ROLL:
			_roll(delta, field)
		Motion.TOPPLE:
			_topple(delta)
	return motion != Motion.REST or (is_flat and _pressed < 1.0)


func _turn(axis: Vector3, angle: float) -> void:
	basis = (Basis(axis, angle) * basis).orthonormalized()


func _move(to: Vector3) -> void:
	position = to - basis * _middle


## Abstand der Mitte vom Boden, wenn es ihn gerade berührt
func _clearance() -> float:
	return absf(basis.x.y) * _half.x + absf(basis.y.y) * _half.y + absf(basis.z.y) * _half.z


func _fly(delta: float, field: Battlefield) -> void:
	velocity.y -= GRAVITY * delta
	var at := centre() + velocity * delta
	if spin:
		_turn(spin.normalized(), spin.length() * delta)
	var low := field.terrain.at(at.x, at.z) + _clearance()
	if at.y < low:
		at.y = low
		if velocity.y < 0.0:
			landed.emit(-velocity.y)
			velocity = Vector3(velocity.x * 0.6, -velocity.y * 0.34, velocity.z * 0.6)
			spin *= 0.55
			if velocity.length() < 2.2:
				motion = Motion.SETTLE
	_move(at)


## Kippt auf die nächste Seite, auf der es liegen bleibt.
func _settle(delta: float, field: Battlefield) -> void:
	var at := centre()
	var side := 0
	for i in 3:
		if absf(basis[i].y) > absf(basis[side].y):
			side = i
	var up := basis[side] * signf(basis[side].y)
	var angle := up.angle_to(Vector3.UP)
	if angle > 0.015:
		_turn(up.cross(Vector3.UP).normalized(), angle * (1.0 - exp(-11.0 * delta)))
	else:
		motion = Motion.REST
	velocity *= exp(-6.0 * delta)
	at += velocity * Vector3(1, 0, 1) * delta
	at.y = field.terrain.at(at.x, at.z) + _clearance()
	_move(at)


## Rollt aus, bergab von selbst. Fässer und Ballen drehen sich dabei quer zum Weg.
func _roll(delta: float, field: Battlefield) -> void:
	var at := centre()
	var ground := field.terrain
	var slope := Vector3(ground.at(at.x - 1.0, at.z) - ground.at(at.x + 1.0, at.z), 0.0, ground.at(at.x, at.z - 1.0) - ground.at(at.x, at.z + 1.0)) / 2.0
	velocity = (velocity + slope * GRAVITY * 0.6 * delta) * exp(-0.55 * delta)
	velocity = velocity.move_toward(Vector3.ZERO, 0.7 * delta)
	var speed := velocity.length()
	var radius := _half.y if kind != "barrel" else _half.x
	if speed < 0.25:
		motion = Motion.REST
		return
	if kind in WHEELED:
		if kind == "trolley":
			_turn(Vector3.UP, spin.y * delta)
			spin *= exp(-0.8 * delta)
		else:
			velocity = velocity.project(basis.x)
		at += velocity * delta
		at.y = ground.at(at.x, at.z) + _middle.y
		_move(at)
		return
	var axis := Vector3.UP.cross(velocity / speed)
	var own := _rolling_axis()
	if own:
		var lying := (own * Vector3(1, 0, 1)).normalized()
		if absf(own.y) > 0.1:
			# Erst umfallen
			_turn(own.cross(lying if lying else axis).normalized(), minf(8.0 * delta, absf(asin(clampf(own.y, -1.0, 1.0)))))
		else:
			var off := lying.signed_angle_to(axis if lying.dot(axis) >= 0.0 else -axis, Vector3.UP)
			_turn(Vector3.UP, clampf(off, -7.0 * delta, 7.0 * delta))
	_turn(axis, speed / radius * delta)
	at += velocity * delta
	var height := ground.at(at.x, at.z) + (_clearance() if own and absf(own.y) > 0.1 else radius)
	at.y = maxf(height, at.y - 6.0 * delta)
	_move(at)


func _rolling_axis() -> Vector3:
	match kind:
		"bale", "cable_drum": return basis.z
		"barrel": return basis.y
		"trunk": return basis.x
	return Vector3.ZERO


func _topple(delta: float) -> void:
	_age = minf(_age + delta / TOPPLE_SECONDS, 1.0)
	var angle := deg_to_rad(88.0) * _age * _age * _age + sin(_age * PI * 2.0) * 0.04 * _age
	basis = Basis(_axis, angle) * _upright
	if _age >= 1.0:
		motion = Motion.REST
		landed.emit(6.0)
