# SPDX-License-Identifier: GPL-3.0-or-later
class_name Minimap
extends PanelContainer
## Übersichtskarte: Gelände im Nebel, alles Bekannte als Punkt, der Bildausschnitt und Warnungen.
## Linksklick springt dorthin, Rechtsklick gibt der Auswahl einen Befehl.

signal order_requested(to: Vector2)
## Alt und Klick zeigt den anderen diese Stelle.
signal mark_requested(at: Vector2)

const SHADER := preload("res://scripts/minimap.gdshader")
## Größte Breite und Höhe in Pixeln.
const EXTENT := Vector2(300, 220)
const DEPOT_COLOR := Color(0.95, 0.85, 0.45)
const OIL_COLOR := Color(0.09, 0.08, 0.07)
const ALARM_SECONDS := 4.0

var camera: RtsCamera
var world: WorldView

var _size := Vector2.ONE
## Je Warnung `at` in Metern und die vergangene Zeit `age`.
var _alarms: Array[Dictionary] = []

@onready var _ground: TextureRect = $Ground
@onready var _marks: Control = $Ground/Marks


func _ready() -> void:
	var material := ShaderMaterial.new()
	material.shader = SHADER
	_ground.material = material
	_marks.draw.connect(_draw_marks)
	_ground.gui_input.connect(_on_input)


## Die Landschaft hat sich geändert, etwa durch Rodung.
func redraw(overview: Image) -> void:
	(_ground.texture as ImageTexture).update(overview)


## `overview` hat einen Bildpunkt je Zelle, `size` ist die Karte in Metern.
func reset(overview: Image, size: Vector2, light: Texture2D) -> void:
	_size = size
	_alarms.clear()
	_ground.texture = ImageTexture.create_from_image(overview)
	_ground.custom_minimum_size = size * minf(EXTENT.x / size.x, EXTENT.y / size.y)
	(_ground.material as ShaderMaterial).set_shader_parameter("light", light)


## Lässt die Stelle eine Weile aufblinken.
func alarm(at: Vector2) -> void:
	_alarms.append({at = at, age = 0.0, color = Color(1.0, 0.25, 0.15)})


## Eine Stelle, die jemand zeigt, blinkt in seiner Farbe.
func point_out(at: Vector2, color: Color) -> void:
	_alarms.append({at = at, age = 0.0, color = color})


## Der letzte Ort, an dem es eine Warnung gab, oder `null`.
func last_alarm() -> Variant:
	return _alarms.back().at if _alarms else null


func _process(delta: float) -> void:
	for alarm in _alarms:
		alarm.age += delta
	# Die letzte Warnung bleibt bekannt, auch wenn sie nicht mehr blinkt.
	while _alarms.size() > 1 and _alarms[0].age > ALARM_SECONDS:
		_alarms.pop_front()
	_marks.queue_redraw()


func _on_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	var motion := event as InputEventMouseMotion
	if not camera.enabled or not (button or motion):
		return
	var mouse := event as InputEventMouse
	var at := (mouse.position / _ground.size).clamp(Vector2.ZERO, Vector2.ONE) * _size
	if button and button.pressed and button.button_index == MOUSE_BUTTON_RIGHT:
		order_requested.emit(at)
	elif button and button.pressed and button.button_index == MOUSE_BUTTON_LEFT and button.alt_pressed:
		mark_requested.emit(at)
	elif (button and button.pressed and button.button_index == MOUSE_BUTTON_LEFT
			or motion and motion.button_mask & MOUSE_BUTTON_MASK_LEFT and not motion.alt_pressed):
		camera.jump_to(at)
	_ground.accept_event()


func _draw_marks() -> void:
	if not world:
		return
	for depot: DepotView in world.depots.values():
		_square(depot.position, 5.0, DEPOT_COLOR)
	for landmark: LandmarkView in world.landmarks.values():
		var color := Sides.color(landmark.player) if landmark.player >= 0 else LandmarkView.NEUTRAL
		if landmark.is_ruin():
			color = LandmarkView.LOST.darkened(0.3)
		_diamond(landmark.position, 5.5, color)
	for field: Vector2 in world.oil_fields:
		_marks.draw_circle(_point(field), 5.0, DEPOT_COLOR, true, -1.0, true)
		_marks.draw_circle(_point(field), 3.6, OIL_COLOR, true, -1.0, true)
	for pipe: PipeView in world.pipes.values():
		var color := Sides.color(pipe.player)
		_marks.draw_line(_point(pipe.state.from), _point(pipe.state.to), color if pipe.is_complete() else Color(color, 0.4), 1.5, true)
	for work: WorkView in world.works.values():
		var color := Sides.color(work.player)
		if work.is_minefield():
			_marks.draw_arc(_point(work.from), 3.0, 0.0, TAU, 10, color, 1.0, true)
		else:
			_marks.draw_line(_point(work.from), _point(work.to), color if work.is_complete() else Color(color, 0.4), 1.5 if work.is_trench() else 3.0, true)
	for structure: StructureView in world.structures.values():
		_square(structure.position, 9.0, Sides.color(structure.player))
	for vehicle: VehicleView in world.vehicles.values():
		if vehicle.aboard:
			continue
		var color := Sides.color(vehicle.player)
		_square(vehicle.position, 5.0 if vehicle.selected else 4.0,
			Color.WHITE if vehicle.selected else color)
		var reach: float = maxf(vehicle.type.radar, vehicle.type.jamming)
		if vehicle.selected and reach > 0.0:
			var tone := Commander.RADAR_COLOR if vehicle.type.radar > 0.0 else Commander.JAMMING_COLOR
			_marks.draw_arc(_point(Vector2(vehicle.position.x, vehicle.position.z)), reach / _size.x * _marks.size.x, 0.0, TAU, 48,
				Color(tone, 0.9 if vehicle.set_up else 0.35), 1.5, true)
	for alarm in _alarms:
		if alarm.age < ALARM_SECONDS:
			var pulse := fmod(alarm.age * 1.6, 1.0)
			_marks.draw_arc(_point(alarm.at), 4.0 + 18.0 * pulse, 0.0, TAU, 24,
				Color(alarm.color, 1.0 - pulse), 2.0, true)
	_marks.draw_polyline(_view_outline(), Color(1, 1, 1, 0.85), 1.5, true)


## Umriss dessen, was die Kamera gerade zeigt.
func _view_outline() -> PackedVector2Array:
	var view := camera.get_viewport().get_visible_rect().size
	var outline := PackedVector2Array()
	for corner: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), Vector2(0, 0)]:
		var ground := camera.ground_point(corner * view)
		outline.append(_point(Vector2(ground.x, ground.z)))
	return outline


func _diamond(at: Vector3, reach: float, color: Color) -> void:
	var middle := _point(Vector2(at.x, at.z))
	for ring: Array in [[reach + 1.4, Color(0, 0, 0, 0.6)], [reach, color]]:
		var corners := PackedVector2Array()
		for way: Vector2 in [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]:
			corners.append(middle + way * (ring[0] as float))
		_marks.draw_colored_polygon(corners, ring[1])


func _square(at: Vector3, width: float, color: Color) -> void:
	var middle := _point(Vector2(at.x, at.z))
	var square := Rect2(middle - Vector2.ONE * width / 2.0, Vector2.ONE * width)
	_marks.draw_rect(square.grow(1.0), Color(0, 0, 0, 0.6))
	_marks.draw_rect(square, color)


## Kartenpunkt in Metern als Pixel auf der Übersicht.
func _point(at: Vector2) -> Vector2:
	return at / _size * _marks.size
