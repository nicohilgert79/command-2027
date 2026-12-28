# SPDX-License-Identifier: GPL-3.0-or-later
class_name RtsCamera
extends Node3D
## Kamera, die einem Punkt am Boden folgt: verschieben, drehen, zoomen.

const EDGE := 6.0

@export var min_distance := 28.0
@export var max_distance := 130.0
@export var near_pitch := 38.0
@export var far_pitch := 58.0
## Verschiebt die Kamera, wenn die Maus am Bildschirmrand steht.
@export var edge_scroll := true

## Bereich, in dem der Blickpunkt bleiben muss.
var bounds := Rect2(0, 0, 100, 100)
var enabled := false
## Höhe des Bodens unter dem Blickpunkt und unter der Maus.
var terrain: Terrain

var _distance := 75.0
var _wanted_distance := 75.0
var _turning := false
## Erschütterung durch Explosionen, klingt schnell ab.
var _shake := 0.0

@onready var camera: Camera3D = $Camera


func look_at_point(point: Vector3, facing: float) -> void:
	position = point
	rotation.y = facing
	_place()


## Versetzt den Blick, ohne Drehung und Zoom zu ändern.
func jump_to(at: Vector2) -> void:
	position = Vector3(at.x, position.y, at.y)


## Lässt das Bild wackeln, je nach Stärke und Entfernung der Explosion.
func shake(at: Vector3, strength: float) -> void:
	var distance := position.distance_to(at) + _distance * 0.5
	_shake = minf(maxf(_shake, strength * clampf(1.0 - distance / 130.0, 0.0, 1.0)), 1.6)


func _process(delta: float) -> void:
	if enabled:
		var move := Input.get_vector("camera_left", "camera_right", "camera_up", "camera_down")
		if move == Vector2.ZERO and edge_scroll and not _turning and get_window().has_focus():
			move = _edge_direction()
		var step := move * _distance * 0.95 * delta
		position += Basis(Vector3.UP, rotation.y) * Vector3(step.x, 0.0, step.y)
		position.x = clampf(position.x, bounds.position.x, bounds.end.x)
		position.z = clampf(position.z, bounds.position.y, bounds.end.y)
		rotation.y += Input.get_axis("camera_turn_right", "camera_turn_left") * 1.8 * delta
	_distance = lerpf(_distance, _wanted_distance, 1.0 - exp(-12.0 * delta))
	if terrain:
		position.y = lerpf(position.y, terrain.at(position.x, position.z), 1.0 - exp(-6.0 * delta))
	_place()
	if _shake > 0.01:
		var wobble := Vector2(sin(Time.get_ticks_msec() * 0.061), sin(Time.get_ticks_msec() * 0.083)) * _shake
		camera.position += camera.basis * Vector3(wobble.x, wobble.y, 0.0) * _distance * 0.004
		_shake *= exp(-6.0 * delta)


func _unhandled_input(event: InputEvent) -> void:
	if not enabled:
		return
	var button := event as InputEventMouseButton
	if button:
		match button.button_index:
			MOUSE_BUTTON_WHEEL_UP when button.pressed:
				_wanted_distance = maxf(_wanted_distance * 0.88, min_distance)
			MOUSE_BUTTON_WHEEL_DOWN when button.pressed:
				_wanted_distance = minf(_wanted_distance / 0.88, max_distance)
			MOUSE_BUTTON_MIDDLE:
				_turning = button.pressed
	var motion := event as InputEventMouseMotion
	if motion and _turning:
		rotation.y -= motion.relative.x * 0.006


## Punkt am Boden unter einer Bildschirmposition.
func ground_point(screen: Vector2) -> Vector3:
	var origin := camera.project_ray_origin(screen)
	var direction := camera.project_ray_normal(screen)
	var hit: Variant = Plane.PLANE_XZ.intersects_ray(origin, direction)
	if hit == null:
		return position
	var point: Vector3 = hit
	# Der Boden ist nicht eben: ein paar Mal mit der Höhe an der gefundenen Stelle nachbessern
	for i in 4:
		point = origin + direction * ((terrain.at(point.x, point.z) - origin.y) / direction.y)
	return point


func _edge_direction() -> Vector2:
	var view := get_viewport().get_visible_rect()
	var mouse := get_viewport().get_mouse_position()
	if not view.has_point(mouse):
		return Vector2.ZERO
	return Vector2(
		float(mouse.x > view.end.x - EDGE) - float(mouse.x < EDGE),
		float(mouse.y > view.end.y - EDGE) - float(mouse.y < EDGE)
	)


func _place() -> void:
	var zoom := inverse_lerp(min_distance, max_distance, _distance)
	var pitch := deg_to_rad(lerpf(near_pitch, far_pitch, zoom))
	camera.position = Vector3(0.0, sin(pitch), cos(pitch)) * _distance
	camera.rotation = Vector3(-pitch, 0.0, 0.0)
