# SPDX-License-Identifier: GPL-3.0-or-later
class_name MapSketch
extends RefCounted
## Übersicht einer Karte mit Lagern, Ölfeldern, zivilen Gebäuden und Startplätzen.

const DEPOT := Color(0.98, 0.86, 0.35)
const FREE := Color(0.88, 0.9, 0.86)

var starts := PackedVector2Array()

var _picture: Texture2D
var _depots := PackedVector2Array()
var _oil_fields := PackedVector2Array()
var _landmarks := PackedVector2Array()


## `map` ist der Inhalt der Kartendatei. Alle Orte liegen zwischen 0 und 1.
func _init(map: String) -> void:
	_picture = ImageTexture.create_from_image(Landscapes.overview(map))
	var rows := Landscapes.rows(map)
	var extent := Vector2(rows[0].length(), rows.size())
	for place in Landscapes.starts(map):
		starts.append((Vector2(place) + Vector2.ONE / 2.0) / extent)
	for y in rows.size():
		for x in rows[y].length():
			var at := (Vector2(x, y) + Vector2.ONE / 2.0) / extent
			if rows[y][x] in "$%":
				_depots.append(at)
			elif rows[y][x] == "o":
				_oil_fields.append(at)
			elif rows[y][x] in Landscapes.LANDMARKS:
				_landmarks.append(at)


## Fläche, die die Übersicht in `area` einnimmt
func place_in(area: Rect2) -> Rect2:
	var extent := _picture.get_size()
	extent *= minf(area.size.x / extent.x, area.size.y / extent.y)
	return Rect2(area.get_center() - extent / 2.0, extent)


## `colors` ist die Farbe je Startplatz. Mit `radius` stehen auch die Nummern darin.
func draw(on: CanvasItem, area: Rect2, tone := Color.WHITE, colors: Array[Color] = [], radius := 4.0) -> void:
	var place := place_in(area)
	var scale := maxf(radius / 6.0, 1.0)
	on.draw_texture_rect(_picture, place, false, tone)
	for depot in _depots:
		on.draw_rect(Rect2(place.position + depot * place.size - Vector2.ONE * 2.0 * scale, Vector2.ONE * 4.0 * scale), DEPOT * tone)
	for field in _oil_fields:
		on.draw_circle(place.position + field * place.size, 3.2 * scale, DEPOT * tone)
		on.draw_circle(place.position + field * place.size, 2.2 * scale, Minimap.OIL_COLOR)
	for at in _landmarks:
		on.draw_rect(Rect2(place.position + at * place.size - Vector2.ONE * 3.0 * scale, Vector2.ONE * 6.0 * scale), Color(0, 0, 0, 0.6))
		on.draw_rect(Rect2(place.position + at * place.size - Vector2.ONE * 2.2 * scale, Vector2.ONE * 4.4 * scale), LandmarkView.NEUTRAL * tone)
	for i in starts.size():
		var at := place.position + starts[i] * place.size
		on.draw_circle(at, radius + 1.0, Color(0, 0, 0, 0.7), true, -1.0, true)
		on.draw_circle(at, radius, (colors[i] if i < colors.size() else FREE) * tone, true, -1.0, true)
		if radius >= 8.0:
			var font := ActionButton.BOLD
			var side := int(radius * 1.4)
			var width := font.get_string_size(str(i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, side).x
			on.draw_string(font, at + Vector2(-width / 2.0, side * 0.36), str(i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, side, Color(0.03, 0.04, 0.04))
