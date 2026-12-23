# SPDX-License-Identifier: GPL-3.0-or-later
class_name Commander
extends Control
## Auswahl und Befehle mit Maus und Tastatur, dazu Auswahlrahmen und Zustandsbalken.

signal move_ordered(to: Vector3, attack: bool)
signal attack_ordered(target: VehicleView)
signal stop_ordered
signal selection_changed

const DRAG_THRESHOLD := 8.0
const PICK_RADIUS := 34.0

var player := 0
var camera: RtsCamera
## Alle lebenden Fahrzeuge nach Kennung, gepflegt vom Hauptskript.
var vehicles: Dictionary[int, VehicleView] = {}
var enabled := false

## Der nächste Linksklick ist ein Angriffsmarsch.
var attack_move := false:
	set(value):
		attack_move = value
		mouse_default_cursor_shape = CURSOR_CROSS if value else CURSOR_ARROW

var _drag_start := Vector2.ZERO
var _dragging := false
var _groups: Dictionary[int, PackedInt32Array] = {}


func reset() -> void:
	_groups.clear()
	_dragging = false
	attack_move = false


func selection() -> Array[VehicleView]:
	var result: Array[VehicleView] = []
	for vehicle: VehicleView in vehicles.values():
		if vehicle.selected:
			result.append(vehicle)
	return result


func _process(_delta: float) -> void:
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button and enabled:
		if button.button_index == MOUSE_BUTTON_LEFT:
			_left_button(button)
			accept_event()
		elif button.button_index == MOUSE_BUTTON_RIGHT and button.pressed:
			if attack_move:
				attack_move = false
			else:
				_order_at(button.position)
			accept_event()


func _unhandled_key_input(event: InputEvent) -> void:
	if not enabled or event.is_echo() or not event.is_pressed():
		return
	if event.is_action("order_attack_move"):
		attack_move = not selection().is_empty()
	elif event.is_action("order_stop"):
		stop_ordered.emit()
	elif event.is_action("select_all"):
		_select(_mine(), false)
	else:
		_group_key(event as InputEventKey)


func _left_button(button: InputEventMouseButton) -> void:
	if button.pressed:
		if attack_move:
			attack_move = false
			move_ordered.emit(camera.ground_point(button.position), true)
			return
		_dragging = true
		_drag_start = button.position
		if button.double_click:
			_dragging = false
			var clicked := _vehicle_at(button.position)
			if clicked and clicked.player == player:
				_select(_mine().filter(func(v: VehicleView) -> bool:
					return v.kind == clicked.kind and _is_on_screen(v)), button.shift_pressed)
	elif _dragging:
		_dragging = false
		var area := Rect2(_drag_start, button.position - _drag_start).abs()
		if area.size.length() > DRAG_THRESHOLD:
			_select(_mine().filter(func(v: VehicleView) -> bool:
				return _is_on_screen(v) and area.has_point(_screen_position(v))), button.shift_pressed)
		else:
			var clicked := _vehicle_at(button.position)
			var picked: Array[VehicleView] = []
			if clicked and clicked.player == player:
				picked.append(clicked)
			_select(picked, button.shift_pressed)


func _order_at(at: Vector2) -> void:
	var target := _vehicle_at(at)
	if target and target.player != player:
		attack_ordered.emit(target)
	else:
		move_ordered.emit(camera.ground_point(at), false)


## Strg+1 bis 9 merkt sich die Auswahl, die Ziffer allein ruft sie ab.
func _group_key(key: InputEventKey) -> void:
	var number := key.physical_keycode - KEY_0
	if number < 1 or number > 9:
		return
	if key.ctrl_pressed:
		var ids := PackedInt32Array()
		for vehicle in selection():
			ids.append(vehicle.id)
		_groups[number] = ids
	elif _groups.has(number):
		var members := _groups[number]
		_select(_mine().filter(func(v: VehicleView) -> bool: return v.id in members), false)


func _select(picked: Array[VehicleView], add: bool) -> void:
	for vehicle in _mine():
		vehicle.selected = vehicle in picked or (add and vehicle.selected)
	selection_changed.emit()


func _mine() -> Array[VehicleView]:
	var result: Array[VehicleView] = []
	for vehicle: VehicleView in vehicles.values():
		if vehicle.player == player:
			result.append(vehicle)
	return result


func _vehicle_at(at: Vector2) -> VehicleView:
	var best: VehicleView = null
	var best_distance := PICK_RADIUS
	for vehicle: VehicleView in vehicles.values():
		var distance := _screen_position(vehicle).distance_to(at)
		if _is_on_screen(vehicle) and distance < best_distance:
			best = vehicle
			best_distance = distance
	return best


func _is_on_screen(vehicle: VehicleView) -> bool:
	return camera.camera.is_position_in_frustum(vehicle.global_position)


func _screen_position(vehicle: VehicleView) -> Vector2:
	return camera.camera.unproject_position(vehicle.global_position + Vector3.UP)


func _draw() -> void:
	if not enabled:
		return
	for vehicle: VehicleView in vehicles.values():
		if (vehicle.selected or vehicle.health < 1.0) and _is_on_screen(vehicle):
			_draw_health(vehicle)
	if _dragging:
		var area := Rect2(_drag_start, get_local_mouse_position() - _drag_start).abs()
		draw_rect(area, Color(0.75, 1.0, 0.7, 0.12))
		draw_rect(area, Color(0.75, 1.0, 0.7, 0.9), false, 1.5)


func _draw_health(vehicle: VehicleView) -> void:
	var top := camera.camera.unproject_position(vehicle.global_position + Vector3.UP * 5.0)
	var bar := Rect2(top - Vector2(22, 0), Vector2(44, 5))
	var color := Color(0.85, 0.2, 0.15).lerp(Color(0.45, 0.85, 0.35), vehicle.health)
	draw_rect(bar.grow(1.0), Color(0, 0, 0, 0.65))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * vehicle.health, bar.size.y)), color)
