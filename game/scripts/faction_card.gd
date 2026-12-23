# SPDX-License-Identifier: GPL-3.0-or-later
class_name FactionCard
extends Button
## Karte zur Wahl einer Fraktion: Flagge, Kampfpanzer, Name und Eigenart.

const SIZE := Vector2(182, 214)
const BOLD := preload("res://assets/fonts/BarlowSemiCondensed-Bold.ttf")

var _picture: Texture2D
var _flag: Texture2D


func _init(title: String, notes: Dictionary, picture: Texture2D, group: ButtonGroup) -> void:
	custom_minimum_size = SIZE
	toggle_mode = true
	button_group = group
	clip_contents = true
	focus_mode = Control.FOCUS_NONE
	_picture = picture
	_flag = notes.flag
	_picture.changed.connect(queue_redraw)
	var caption := Label.new()
	caption.text = title
	caption.add_theme_font_override("font", BOLD)
	caption.add_theme_font_size_override("font_size", 20)
	caption.position = Vector2(10, 138)
	add_child(caption)
	var text := Label.new()
	text.text = notes.text
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.add_theme_font_size_override("font_size", 14)
	text.add_theme_color_override("font_color", Color(0.72, 0.77, 0.71))
	text.position = Vector2(10, 164)
	text.size = Vector2(SIZE.x - 18, 46)
	add_child(text)


func _draw() -> void:
	var area := Rect2(2, 2, size.x - 4, (size.x - 4) * 0.75)
	var tone := Color.WHITE if button_pressed else (Color(0.85, 0.85, 0.85) if is_hovered() else Color(0.55, 0.57, 0.57))
	draw_texture_rect(_picture, area, false, tone)
	draw_texture_rect(_flag, Rect2(10, 10, 45, 30), false, tone)
	draw_rect(Rect2(10, 10, 45, 30), Color(0, 0, 0, 0.5), false, 1.0)
	if button_pressed:
		draw_rect(Rect2(Vector2.ZERO, size).grow(-1.0), Color(0.75, 1.0, 0.7), false, 2.0)
