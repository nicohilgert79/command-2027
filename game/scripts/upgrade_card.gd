# SPDX-License-Identifier: GPL-3.0-or-later
class_name UpgradeCard
extends Button
## Eine Stufe eines Entwicklungswegs: Bild, Name, Wirkung und Preis in Punkten.

const SIZE := Vector2(276, 104)
const STAR := preload("res://assets/icons/star.svg")
const DONE := preload("res://assets/icons/done.svg")
const LOCK := preload("res://assets/icons/lock.svg")
const GOLD := Color(1.0, 0.84, 0.42)
const PICTURE_WIDTH := 118.0

var _picture: Texture2D
var _cost := 0
## Wie in `RtsSimulation.upgrade_states`.
var _state := ""
var _title := Label.new()
var _text := Label.new()


func _init(upgrade: Dictionary, picture: Texture2D) -> void:
	custom_minimum_size = SIZE
	focus_mode = Control.FOCUS_NONE
	clip_contents = true
	_picture = picture
	_picture.changed.connect(queue_redraw)
	_cost = upgrade.cost
	var left := PICTURE_WIDTH + 12.0
	_title.text = upgrade.name
	_title.add_theme_font_override("font", ActionButton.BOLD)
	_title.add_theme_font_size_override("font_size", 16)
	_title.position = Vector2(left, 5)
	add_child(_title)
	_text.text = upgrade.text
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.add_theme_font_size_override("font_size", 12)
	_text.add_theme_constant_override("line_spacing", -1)
	_text.position = Vector2(left, 27)
	_text.size = Vector2(SIZE.x - left - 6.0, 74)
	add_child(_text)


func show_state(state: String, hint: String) -> void:
	if tooltip_text != hint:
		tooltip_text = hint
	if state == _state:
		return
	_state = state
	disabled = state != "available"
	var tone := Color.WHITE if state in ["available", "owned"] else Color(0.62, 0.65, 0.62)
	_title.add_theme_color_override("font_color", tone)
	_text.add_theme_color_override("font_color", tone * Color(0.8, 0.84, 0.78))
	queue_redraw()


func _make_custom_tooltip(for_text: String) -> Object:
	return ActionButton.make_tooltip(for_text)


func _draw() -> void:
	var tone := Color.WHITE
	if _state in ["closed", "banned"]:
		tone = Color(0.28, 0.29, 0.29)
	elif disabled and _state != "owned":
		tone = Color(0.55, 0.57, 0.57)
	draw_texture_rect(_picture, Rect2(2, 2, PICTURE_WIDTH, PICTURE_WIDTH * 0.75), false, tone)
	var chip := Rect2(2, 2 + PICTURE_WIDTH * 0.75 - 20.0, PICTURE_WIDTH, 20.0)
	draw_rect(chip, Color(0.03, 0.04, 0.04, 0.75))
	match _state:
		"owned":
			_write_chip(chip, DONE, "erworben", Hud.GOOD)
		"closed":
			_write_chip(chip, LOCK, "verschlossen", Hud.BAD)
		"banned":
			_write_chip(chip, LOCK, "nicht erlaubt", Hud.BAD)
		"centre":
			_write_chip(chip, LOCK, "Zentrum fehlt", Color(0.75, 0.68, 0.5))
		_:
			_write_chip(chip, STAR, str(_cost), GOLD if _state == "available" else Color(0.75, 0.68, 0.5))
	var frame := Rect2(Vector2.ZERO, size).grow(-1.0)
	if _state == "owned":
		draw_rect(frame, Color(0.45, 0.68, 0.42), false, 2.0)
	elif _state == "available":
		draw_rect(frame, Color(1.0, 0.95, 0.75) if is_hovered() else GOLD, false, 2.0)


func _write_chip(area: Rect2, symbol: Texture2D, text: String, color: Color) -> void:
	draw_texture_rect(symbol, Rect2(area.position + Vector2(6, 3), Vector2(14, 14)), false, color)
	draw_string(ActionButton.BOLD, area.position + Vector2(25, 15), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, color)
