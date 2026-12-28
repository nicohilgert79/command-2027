# SPDX-License-Identifier: GPL-3.0-or-later
class_name TrenchNet
extends RefCounted
## Alle Gräben, die der Spieler kennt. Trupps darin gehen hintereinander, statt im Pulk über die
## Brustwehr zu laufen.

## Bis zu diesem Abstand von der Mitte gehört ein Ort noch zum Graben.
const REACH := 2.4
## Abstand der Soldaten in Metern
const SPACING := 1.0
## So weit weg sucht ein Soldat seinen Platz.
const SNAP := 5.0
const FIELD := 8.0

## Je Stück die beiden Enden
var legs: Array[PackedVector2Array] = []:
	set(value):
		legs = value
		_near.clear()
		for leg in legs:
			var area := Rect2(leg[0], Vector2.ZERO).expand(leg[1]).grow(SNAP)
			for y in range(floori(area.position.y / FIELD), floori(area.end.y / FIELD) + 1):
				for x in range(floori(area.position.x / FIELD), floori(area.end.x / FIELD) + 1):
					_near.get_or_add(Vector2i(x, y), []).append(leg)

## Stücke in der Nähe eines Feldes von `FIELD` Metern
var _near: Dictionary[Vector2i, Array] = {}


## Das Stück, in dem dieser Ort liegt, oder ein leeres.
func leg_at(at: Vector2) -> PackedVector2Array:
	var best := PackedVector2Array()
	var nearest := REACH
	for leg: PackedVector2Array in _around(at):
		var distance := at.distance_to(Geometry2D.get_closest_point_to_segment(at, leg[0], leg[1]))
		if distance < nearest:
			nearest = distance
			best = leg
	return best


## Platz des Soldaten `index` von `count` in einem Trupp, dessen Mitte im Stück `leg` steht. Wer über
## das Ende des Grabens hinausstünde, rückt auf der anderen Seite der Mitte auf.
func place(middle: Vector2, leg: PackedVector2Array, index: int, count: int) -> Vector2:
	var way := leg[0].direction_to(leg[1])
	var ahead := (index - (count - 1) / 2.0) * SPACING
	var side := 0.32 if index % 2 == 0 else -0.32
	var spot := middle + way * ahead
	var at := _snap(spot)
	if at.distance_to(spot) > 1.5:
		var mirrored := _snap(middle - way * ahead)
		if mirrored.distance_to(middle - way * ahead) <= 1.5:
			at = mirrored
	return at + way.orthogonal() * side


## Nächster Ort in einem Graben, höchstens `SNAP` entfernt, sonst `at` selbst.
func _snap(at: Vector2) -> Vector2:
	var best := at
	var nearest := SNAP
	for leg: PackedVector2Array in _around(at):
		var point := Geometry2D.get_closest_point_to_segment(at, leg[0], leg[1])
		if point.distance_to(at) < nearest:
			nearest = point.distance_to(at)
			best = point
	return best


func _around(at: Vector2) -> Array:
	return _near.get(Vector2i((at / FIELD).floor()), [])
