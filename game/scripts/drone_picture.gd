# SPDX-License-Identifier: GPL-3.0-or-later
class_name DronePicture
extends PanelContainer
## Kleines Bild aus der Kamera einer Drohne, die ein eigener Trupp gerade ins Ziel steuert. Ein Klick
## darauf springt dorthin.

signal jump_requested(at: Vector2)

const PICTURE := Vector2i(304, 171)
## So lange rauscht es noch, wenn die Verbindung weg ist.
const STATIC_SECONDS := 0.7

var world: WorldView
## Wessen Drohnen zu sehen sind
var player := -1
## Abgeschaltet in den Einstellungen
var enabled := true

var _view := SubViewport.new()
var _camera := Camera3D.new()
var _surface := TextureRect.new()
var _title := Label.new()
var _distance := Label.new()
## Kennung des Trupps, dessen Drohne gerade zu sehen ist, sonst 0
var _pilot := 0
var _static := 0.0


func _init() -> void:
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	custom_minimum_size = Vector2(PICTURE)
	_view.size = PICTURE
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_view.positional_shadow_atlas_size = 0
	_camera.fov = 66.0
	_camera.near = 0.1
	_camera.far = 420.0
	_camera.current = true
	# Daran erkennt `fog.gdshader`, dass der Himmel hell bleiben soll.
	_camera.set_cull_mask_value(20, false)
	_view.add_child(_camera)
	add_child(_view)
	var material_ := ShaderMaterial.new()
	material_.shader = preload("res://scripts/drone_picture.gdshader")
	_surface.material = material_
	_surface.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_surface.custom_minimum_size = Vector2(PICTURE)
	_surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_surface.draw.connect(_draw_cross)
	add_child(_surface)
	for label: Label in [_title, _distance]:
		label.add_theme_font_size_override("font_size", 13)
		label.add_theme_color_override("font_color", Color(0.86, 1.0, 0.86))
		label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.8))
		label.add_theme_constant_override("outline_size", 5)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_surface.add_child(label)
	_title.position = Vector2(8.0, 5.0)
	_distance.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 6)
	hide()


func _ready() -> void:
	_surface.texture = _view.get_texture()
	gui_input.connect(func(event: InputEvent) -> void:
		var click := event as InputEventMouseButton
		if click and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
			jump_requested.emit(Vector2(_camera.global_position.x, _camera.global_position.z)))


func forget() -> void:
	_pilot = 0
	_static = 0.0
	_close()


## Zeigt weiter dieselbe Drohne, solange sie fliegt, danach die eines ausgewählten Trupps oder irgendeine.
func update(delta: float) -> void:
	var feeds := world.effects.feeds
	if not enabled:
		_close()
		return
	if _pilot and not feeds.has(_pilot):
		_pilot = 0
		_static = STATIC_SECONDS
	if not _pilot and _static <= STATIC_SECONDS * 0.4:
		_pilot = _next(feeds)
		_static = 0.0 if _pilot else _static
	if _pilot:
		var feed := feeds[_pilot]
		var place: Transform3D = (feed.node as Node3D).global_transform
		# Die Kamera sitzt vorne am Rumpf und hat das Ziel im Kreuz.
		var way := place.basis.x * Vector3(1.0, 0.0, 1.0)
		var at := place.origin + place.basis.x * 1.4
		var goal := place.origin + way.normalized() * maxf(feed.left, 6.0)
		goal.y = world.battlefield.ground(goal.x, goal.z).y + 1.0
		_camera.global_transform = Transform3D(Basis.looking_at(goal - at), at)
		_title.text = "● " + String(world.weapon_types[feed.weapon].name)
		_distance.text = "%d m" % roundi(feed.left)
		_show_loss(0.0)
		_open()
	elif _static > 0.0:
		_static -= delta
		_distance.text = "KEIN SIGNAL"
		_show_loss(1.0)
	else:
		_close()


func _next(feeds: Dictionary[int, Dictionary]) -> int:
	var own := feeds.keys().filter(func(id: int) -> bool:
		return world.vehicles.has(id) and world.vehicles[id].player == player)
	for id: int in own:
		if world.vehicles[id].selected:
			return id
	return own[-1] if own else 0


func _show_loss(share: float) -> void:
	(_surface.material as ShaderMaterial).set_shader_parameter("loss", share)


func _open() -> void:
	show()
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS


func _close() -> void:
	hide()
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED


func _draw_cross() -> void:
	var middle := _surface.size / 2.0
	var color := Color(0.86, 1.0, 0.86, 0.75)
	for way: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		_surface.draw_line(middle + way * 6.0, middle + way * 17.0, color, 1.5, true)
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var at := middle + corner * Vector2(62.0, 40.0)
		_surface.draw_line(at, at - Vector2(corner.x * 12.0, 0.0), color, 1.5, true)
		_surface.draw_line(at, at - Vector2(0.0, corner.y * 12.0), color, 1.5, true)
