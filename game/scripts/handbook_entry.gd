# SPDX-License-Identifier: GPL-3.0-or-later
class_name HandbookEntry
extends Button
## Zeile im Verzeichnis des Feldhandbuchs: Bild, Name und Rolle.

const PICTURE := Vector2(72, 54)

## Diese Seite ist aufgeschlagen.
var chosen := false:
	set(value):
		chosen = value
		queue_redraw()

var _title := ""
var _note := ""
var _picture: Texture2D


func _init(title: String, note: String, picture: Texture2D) -> void:
	_title = title
	_note = note
	_picture = picture
	custom_minimum_size = Vector2(0, PICTURE.y + 4.0 if picture else 38.0)
	focus_mode = Control.FOCUS_NONE
	clip_contents = true
	if picture:
		picture.changed.connect(queue_redraw)


func _draw() -> void:
	if chosen:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.27, 0.47, 0.22, 0.75))
	var left := 12.0
	if _picture:
		draw_texture_rect(_picture, Rect2(Vector2(2.0, 2.0), PICTURE), false)
		left += PICTURE.x
	var width := size.x - left - 4.0
	draw_string(ActionButton.BOLD, Vector2(left, 24.0), _title, HORIZONTAL_ALIGNMENT_LEFT, width, 17)
	if _note:
		draw_string(get_theme_font("font"), Vector2(left, 44.0), _note, HORIZONTAL_ALIGNMENT_LEFT, width, 14, Color(0.68, 0.73, 0.67))
