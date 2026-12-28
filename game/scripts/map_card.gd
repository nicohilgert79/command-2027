# SPDX-License-Identifier: GPL-3.0-or-later
class_name MapCard
extends Button
## Karte zur Wahl des Schlachtfelds: Übersicht mit Lagern, Ölfeldern und Startplätzen, dazu der Name.

const SIZE := Vector2(182, 148)
const DEPOT := Color(0.98, 0.86, 0.35)

var _picture: Texture2D
var _depots: Array[Vector2] = []
var _oil_fields: Array[Vector2] = []
## Zivile Gebäude: Ort und Buchstabe
var _landmarks: Array[Vector2] = []
var _starts: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]


## `map` ist der Inhalt der Kartendatei.
func _init(map: String, group: ButtonGroup) -> void:
	custom_minimum_size = SIZE
	toggle_mode = true
	button_group = group
	clip_contents = true
	focus_mode = Control.FOCUS_NONE
	_picture = ImageTexture.create_from_image(Landscapes.overview(map))
	var rows := Landscapes.rows(map)
	var extent := Vector2(rows[0].length(), rows.size())
	for y in rows.size():
		for x in rows[y].length():
			if rows[y][x] == "$":
				_depots.append((Vector2(x, y) + Vector2.ONE / 2.0) / extent)
			elif rows[y][x] == "o":
				_oil_fields.append((Vector2(x, y) + Vector2.ONE / 2.0) / extent)
			elif rows[y][x] in Landscapes.LANDMARKS:
				_landmarks.append((Vector2(x, y) + Vector2.ONE / 2.0) / extent)
			elif rows[y][x] in "12":
				_starts[int(rows[y][x]) - 1] = (Vector2(x, y) + Vector2.ONE / 2.0) / extent
	var notes := Landscapes.about(map)
	tooltip_text = notes.text
	var caption := Label.new()
	caption.text = notes.name
	caption.add_theme_font_override("font", FactionCard.BOLD)
	caption.add_theme_font_size_override("font_size", 17)
	caption.position = Vector2(10, 121)
	add_child(caption)


func _draw() -> void:
	var area := Rect2(2, 2, size.x - 4, 117)
	var tone := Color.WHITE if button_pressed else (Color(0.85, 0.85, 0.85) if is_hovered() else Color(0.55, 0.57, 0.57))
	var extent := _picture.get_size()
	extent *= minf(area.size.x / extent.x, area.size.y / extent.y)
	var place := Rect2(area.get_center() - extent / 2.0, extent)
	draw_rect(area, Color(0, 0, 0, 0.35))
	draw_texture_rect(_picture, place, false, tone)
	for depot in _depots:
		draw_rect(Rect2(place.position + depot * extent - Vector2.ONE * 2.0, Vector2.ONE * 4.0), DEPOT * tone)
	for field in _oil_fields:
		draw_circle(place.position + field * extent, 3.2, DEPOT * tone)
		draw_circle(place.position + field * extent, 2.2, Minimap.OIL_COLOR)
	for at in _landmarks:
		draw_rect(Rect2(place.position + at * extent - Vector2.ONE * 3.0, Vector2.ONE * 6.0), Color(0, 0, 0, 0.6))
		draw_rect(Rect2(place.position + at * extent - Vector2.ONE * 2.2, Vector2.ONE * 4.4), LandmarkView.NEUTRAL * tone)
	for i in _starts.size():
		draw_circle(place.position + _starts[i] * extent, 5.0, Color(0, 0, 0, 0.6))
		draw_circle(place.position + _starts[i] * extent, 4.0, EntityView.TEAM_COLORS[i] * tone)
	if button_pressed:
		draw_rect(Rect2(Vector2.ZERO, size).grow(-1.0), Color(0.75, 1.0, 0.7), false, 2.0)
