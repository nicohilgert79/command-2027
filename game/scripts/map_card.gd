# SPDX-License-Identifier: GPL-3.0-or-later
class_name MapCard
extends Button
## Karte zur Wahl des Schlachtfelds: Übersicht, Name und Zahl der Spieler.

const SIZE := Vector2(182, 148)

## Name aus `Landscapes.all` und Inhalt der Kartendatei
var map: String
var cells: String
var notes: Dictionary[String, String]
## So viele Startplätze hat sie.
var places := 0

var _sketch: MapSketch


func _init(file: String, group: ButtonGroup) -> void:
	map = file
	cells = Landscapes.read(file)
	notes = Landscapes.about(cells)
	places = Landscapes.starts(cells).size()
	custom_minimum_size = SIZE
	toggle_mode = true
	button_group = group
	clip_contents = true
	focus_mode = Control.FOCUS_NONE
	tooltip_text = notes.text
	var caption := Label.new()
	caption.text = notes.name
	caption.clip_text = true
	caption.add_theme_font_override("font", ActionButton.BOLD)
	caption.add_theme_font_size_override("font_size", 17)
	caption.position = Vector2(10, 121)
	caption.size.x = 128
	add_child(caption)
	var count := Label.new()
	count.text = str(places)
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	count.add_theme_color_override("font_color", Menu.MUTED)
	count.add_theme_font_size_override("font_size", 16)
	count.position = Vector2(140, 122)
	count.size.x = 32
	add_child(count)


## Zeichnet die Übersicht erst, wenn sie gebraucht wird, das dauert bei großen Karten.
func sketch() -> MapSketch:
	if not _sketch:
		_sketch = MapSketch.new(cells)
		queue_redraw()
	return _sketch


func has_sketch() -> bool:
	return _sketch != null


func _draw() -> void:
	var area := Rect2(2, 2, size.x - 4, 117)
	var tone := Color.WHITE if button_pressed else (Color(0.85, 0.85, 0.85) if is_hovered() else Color(0.6, 0.62, 0.62))
	draw_rect(area, Color(0, 0, 0, 0.35))
	if _sketch:
		_sketch.draw(self, area, tone)
	if button_pressed:
		draw_rect(Rect2(Vector2.ZERO, size).grow(-1.0), Color(0.75, 1.0, 0.7), false, 2.0)
