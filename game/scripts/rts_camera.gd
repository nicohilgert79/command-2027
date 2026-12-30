# SPDX-License-Identifier: GPL-3.0-or-later
class_name RtsCamera
extends Node3D
## Kamera, die einem Punkt am Boden folgt: verschieben, drehen, zoomen. Jede Bewegung läuft weich
## an und wieder aus.

## Breite des Streifens am Bildschirmrand, der die Kamera schiebt, je weiter außen, desto schneller.
const EDGE := 14.0
## Anteil des vollen Tempos am inneren Rand dieses Streifens.
const EDGE_START := 0.25
## Wie schnell die Kamera Fahrt aufnimmt und ausrollt, jeweils je Sekunde.
const SPEED_UP := 10.0
const SLOW_DOWN := 13.0
const TURN_SPEED := 1.8
## Mit jeder Raste des Mausrads ist die Kamera um diesen Faktor näher.
const ZOOM_STEP := 0.88
## Bis hierhin stellt sich die Kamera beim Herauszoomen steil, danach nur noch wenig.
const MIDDLE_DISTANCE := 130.0
## So weit bleibt der Blickpunkt ganz herausgezoomt vom Kartenrand weg. Sonst sähe man das Ende der
## Landschaft.
const INSET := 70.0
## So viele Meter über den Bedienfeldern am unteren Bildrand liegt der Kartenrand mindestens frei.
const CLEAR := 12.0
## So hoch über dem Boden bleibt die Kamera, wenn die Regie sie führt.
const CLEARANCE := 2.6

@export var min_distance := 28.0
@export var max_distance := 260.0
@export var near_pitch := 38.0
@export var middle_pitch := 58.0
@export var far_pitch := 64.0
## Verschiebt die Kamera, wenn die Maus am Bildschirmrand steht.
@export var edge_scroll := true

## Tempo beim Verschieben, 1 ist normal.
var scroll_speed := 1.0
## Wie viel eine Raste des Mausrads bewirkt, 1 ist normal.
var zoom_speed := 1.0
## Bereich, in dem der Blickpunkt bleiben muss.
var bounds := Rect2(0, 0, 100, 100)
var enabled := false:
	set(value):
		enabled = value
		_velocity = Vector2.ZERO
		_turn = 0.0
		_dragging = false
## Höhe der Bedienfelder am unteren Bildrand in Pixeln. Darüber muss die ganze Karte zu sehen sein.
var covered := 0.0
## Höhe des Bodens unter dem Blickpunkt und unter der Maus.
var terrain: Terrain
## Ihre Schatten reichen mindestens so weit, herausgezoomt bis zum fernen Bildrand.
var sun: DirectionalLight3D
var shadow_range := 260.0

var _distance := 75.0
var _wanted_distance := 75.0
## Tempo in m/s, nach rechts und nach unten im Bild.
var _velocity := Vector2.ZERO
var _turn := 0.0
## Die mittlere Maustaste hält den Boden fest. `_dragged` ist der Weg seit dem letzten Bild.
var _dragging := false
var _dragged := Vector2.ZERO
## Erschütterung durch Explosionen, klingt schnell ab.
var _shake := 0.0
## Die Regie führt die Kamera, siehe `film`. Neigung dabei im Bogenmaß, negativ von unten
var _is_filming := false
var _film_pitch := 0.0

@onready var camera: Camera3D = $Camera


func look_at_point(point: Vector3, facing: float) -> void:
	position = point
	rotation.y = facing
	_velocity = Vector2.ZERO
	_place()


## Einstellung der Regie: Blickpunkt, Drehung, Abstand und Neigung in Grad, so flach sie will. `shift` rückt das
## Motiv so viele Meter nach rechts, damit links Platz für das Menü bleibt.
func film(point: Vector3, facing: float, away: float, pitch: float, shift := 0.0) -> void:
	_is_filming = true
	_film_pitch = deg_to_rad(pitch)
	_distance = away
	_wanted_distance = away
	camera.h_offset = -shift
	look_at_point(point, facing)


## Danach gehört die Kamera wieder dem Spieler.
func stop_filming() -> void:
	if not _is_filming:
		return
	_is_filming = false
	_distance = 75.0
	_wanted_distance = 75.0
	camera.h_offset = 0.0
	_place()


## Versetzt den Blick, ohne Drehung und Zoom zu ändern.
func jump_to(at: Vector2) -> void:
	position = Vector3(at.x, _ground_height(at.x, at.y), at.y)
	_velocity = Vector2.ZERO


## Lässt das Bild wackeln, je nach Stärke und Entfernung der Explosion.
func shake(at: Vector3, strength: float) -> void:
	var distance := position.distance_to(at) + _distance * 0.5
	_shake = minf(maxf(_shake, strength * clampf(1.0 - distance / 130.0, 0.0, 1.0)), 1.6)


## Abstand der Kamera vom Blickpunkt in Metern.
func distance() -> float:
	return _distance


func _process(delta: float) -> void:
	_distance = lerpf(_distance, _wanted_distance, 1.0 - exp(-12.0 * delta))
	if enabled:
		_scroll(delta)
		var turn := Input.get_axis("camera_turn_right", "camera_turn_left") * TURN_SPEED
		_turn = lerpf(_turn, turn, 1.0 - exp(-SPEED_UP * delta))
		rotation.y += _turn * delta
	if terrain and not _is_filming:
		position.y = lerpf(position.y, _ground_height(position.x, position.z), 1.0 - exp(-4.0 * delta))
	_place()
	if _shake > 0.01:
		var wobble := Vector2(sin(Time.get_ticks_msec() * 0.061), sin(Time.get_ticks_msec() * 0.083)) * _shake
		camera.position += camera.basis * Vector3(wobble.x, wobble.y, 0.0) * _distance * 0.004
		_shake *= exp(-6.0 * delta)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_dragging = false


func _unhandled_input(event: InputEvent) -> void:
	if not enabled:
		return
	var button := event as InputEventMouseButton
	if button:
		match button.button_index:
			MOUSE_BUTTON_WHEEL_UP when button.pressed:
				_wanted_distance = maxf(_wanted_distance * pow(ZOOM_STEP, zoom_speed), min_distance)
			MOUSE_BUTTON_WHEEL_DOWN when button.pressed:
				_wanted_distance = minf(_wanted_distance / pow(ZOOM_STEP, zoom_speed), max_distance)
			MOUSE_BUTTON_MIDDLE:
				_dragging = button.pressed
	var motion := event as InputEventMouseMotion
	if motion and _dragging:
		# Der Boden unter der Maus wandert mit ihr mit.
		var way := _level_point(motion.position - motion.relative) - _level_point(motion.position)
		_dragged += Vector2(way.x, way.z)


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


## Wie `ground_point`, aber auf einer Ebene in Höhe des Blickpunkts. Beim Ziehen ruckelt es sonst
## über jede Bodenwelle.
func _level_point(screen: Vector2) -> Vector3:
	var hit: Variant = Plane(Vector3.UP, position.y).intersects_ray(
		camera.project_ray_origin(screen), camera.project_ray_normal(screen))
	return position if hit == null else hit


func _scroll(delta: float) -> void:
	var before := _velocity
	if _dragging:
		# Das Tempo merkt sich die Kamera, damit sie nach dem Loslassen ausrollt.
		var way := _dragged.rotated(rotation.y)
		_velocity = _velocity.lerp(way / maxf(delta, 0.001), 0.4)
		position += Vector3(_dragged.x, 0.0, _dragged.y)
		_dragged = Vector2.ZERO
	else:
		var wanted := Input.get_vector("camera_left", "camera_right", "camera_up", "camera_down")
		if wanted == Vector2.ZERO and edge_scroll and get_window().has_focus():
			wanted = _edge_direction()
		wanted *= _speed()
		var rate := SLOW_DOWN if wanted == Vector2.ZERO else SPEED_UP
		_velocity = _velocity.lerp(wanted, 1.0 - exp(-rate * delta))
		if wanted == Vector2.ZERO and _velocity.length() < 0.3:
			_velocity = Vector2.ZERO
		var way := (before + _velocity) / 2.0 * delta
		position += Basis(Vector3.UP, rotation.y) * Vector3(way.x, 0.0, way.y)
	var room := _room()
	position.x = clampf(position.x, room.position.x, room.end.x)
	position.z = clampf(position.z, room.position.y, room.end.y)


## Bereich für den Blickpunkt. Zum unteren Bildrand hin darf er weiter hinaus, sonst bliebe der Rand
## der Karte unter den Bedienfeldern liegen.
func _room() -> Rect2:
	var inset := minf(INSET * _far(), minf(bounds.size.x, bounds.size.y) / 3.0)
	var view := get_viewport().get_visible_rect().size
	var edge := camera.fov / 2.0
	var below := atan(tan(deg_to_rad(edge)) * (1.0 - 2.0 * clampf(covered / view.y, 0.0, 0.45)))
	var pitch := -camera.rotation.x
	# So weit reicht der Blick unter dem Blickpunkt bis zur Oberkante der Bedienfelder.
	var sight := _distance * (cos(pitch) - sin(pitch) / tan(pitch + below))
	var least := minf(inset, sight - CLEAR)
	var down := Vector2(sin(rotation.y), cos(rotation.y))
	var side := func(out: Vector2) -> float: return lerpf(inset, least, smoothstep(0.0, 0.75, down.dot(out)))
	return bounds.grow_individual(-side.call(Vector2.LEFT), -side.call(Vector2.UP), -side.call(Vector2.RIGHT), -side.call(Vector2.DOWN))


## Volles Tempo in m/s. Weiter weg geht es schneller voran, aber nicht im selben Maß: Sonst wäre man
## ganz herausgezoomt in zwei Sekunden am anderen Ende der Karte.
func _speed() -> float:
	return 72.0 * pow(_distance / 75.0, 0.7) * scroll_speed


func _edge_direction() -> Vector2:
	var view := get_viewport().get_visible_rect()
	var mouse := get_viewport().get_mouse_position()
	if not view.has_point(mouse):
		return Vector2.ZERO
	return Vector2(
		_edge_push(view.end.x - mouse.x) - _edge_push(mouse.x),
		_edge_push(view.end.y - mouse.y) - _edge_push(mouse.y)
	).limit_length()


## Schub am Bildschirmrand, der `gap` Pixel entfernt ist.
func _edge_push(gap: float) -> float:
	# Der letzte Bildpunkt vor dem Rand zählt schon als ganz außen.
	return remap(maxf(gap - 1.0, 0.0), 0.0, EDGE, 1.0, EDGE_START) if gap < EDGE else 0.0


## Mittlere Höhe rund um einen Ort. Sie ändert sich langsamer als der Boden selbst, sonst wippte das
## Bild beim Verschieben.
func _ground_height(x: float, z: float) -> float:
	if not terrain:
		return 0.0
	var reach := 6.0 + _distance * 0.08
	var sum := terrain.at(x, z)
	for side: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		sum += terrain.at(x + side.x * reach, z + side.y * reach)
	return sum / 5.0


## 0 bis zur mittleren Entfernung, 1 ganz herausgezoomt.
func _far() -> float:
	return clampf(inverse_lerp(MIDDLE_DISTANCE, max_distance, _distance), 0.0, 1.0)


func _place() -> void:
	var near := clampf(inverse_lerp(min_distance, MIDDLE_DISTANCE, _distance), 0.0, 1.0)
	var pitch := deg_to_rad(lerpf(lerpf(near_pitch, middle_pitch, near), far_pitch, _far()))
	if _is_filming:
		pitch = _film_pitch
	camera.position = Vector3(0.0, sin(pitch), cos(pitch)) * _distance
	camera.rotation = Vector3(-pitch, 0.0, 0.0)
	if _is_filming:
		# Flach über dem Boden darf kein Hügel im Weg sein.
		if terrain:
			var at := to_global(camera.position)
			camera.position.y += maxf(terrain.at(at.x, at.z) + CLEARANCE - at.y, 0.0)
		if sun:
			sun.directional_shadow_max_distance = shadow_range
		return
	if sun:
		var sight := _distance * sin(pitch) / sin(pitch - deg_to_rad(camera.fov / 2.0))
		# Das letzte Fünftel blendet Godot aus. In Stufen, denn mit der Reichweite ändert sich auch
		# das Raster der Schatten, und sie flimmern.
		sun.directional_shadow_max_distance = maxf(shadow_range, snappedf(sight / 0.8, 20.0))
