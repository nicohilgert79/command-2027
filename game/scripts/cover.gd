# SPDX-License-Identifier: GPL-3.0-or-later
class_name Cover
extends RefCounted
## Sucht Soldaten im Gefecht einen Platz hinter Bäumen, Felsen, Kleinkram und Hausecken. Das sieht man
## nur: Für die Regeln steht der ganze Trupp an einem Ort.

## So weit läuft ein Soldat dafür höchstens von seinem Platz.
const REACH := 5.0
## Abstand zu dem, was ihn deckt
const GAP := 0.45
## Kleinkram, der zu klein, zu flach oder zu gefährlich dafür ist
const USELESS: Array[String] = ["pole", "lantern", "signal", "gnome", "melon", "melons", "scarecrow", "pool", "barrel"]

var _field: Battlefield


func _init(field: Battlefield) -> void:
	_field = field


## Bester Platz in der Nähe von `at`, wenn der Gegner in Richtung `threat` steht: Ort auf der Karte und
## Höhe der Deckung. Höhe 0 heißt, dass es keinen gibt. Plätze neben `taken` bleiben frei.
func find(at: Vector2, threat: Vector2, taken: PackedVector2Array) -> Vector3:
	var best := Vector3.ZERO
	var nearest := REACH
	for place in _places(at, threat):
		var spot := Vector2(place.x, place.y)
		# Hohe Deckung ist einen Umweg wert.
		var way := at.distance_to(spot) - minf(place.z, 1.6) * 0.5
		if way >= nearest or Array(taken).any(func(other: Vector2) -> bool: return other.distance_to(spot) < 1.0):
			continue
		if _field.town.outside(spot) != spot or _field.is_wet(Vector3(spot.x, 0.0, spot.y)):
			continue
		nearest = way
		best = place
	return best


func _places(at: Vector2, threat: Vector2) -> Array[Vector3]:
	var found: Array[Vector3] = []
	var here := Vector3(at.x, 0.0, at.y)
	for thing in _field.solid_near(here, REACH):
		_add(found, Vector2(thing.x, thing.z), thing.w, thing.y, threat)
	for prop in _field.props.near(here, REACH):
		var tall := prop.height()
		if prop.motion == Prop.Motion.REST and not prop.is_flat and tall > 0.6 and prop.kind not in USELESS:
			_add(found, Vector2(prop.centre().x, prop.centre().z), prop.reach(), tall, threat)
	for house in _field.town.near(here, REACH):
		_add_corners(found, house, threat)
	return found


func _add(found: Array[Vector3], centre: Vector2, radius: float, tall: float, threat: Vector2) -> void:
	var spot := centre - threat * (radius + GAP)
	found.append(Vector3(spot.x, spot.y, tall))


## An einer Ecke steht er an der abgewandten Wand und kann um sie herum sehen.
func _add_corners(found: Array[Vector3], house: House, threat: Vector2) -> void:
	if house.is_fallen:
		return
	var half: Vector2 = house.model.size / 2.0
	var ahead := Vector2(house.global_basis.x.x, house.global_basis.x.z)
	var side := Vector2(house.global_basis.z.x, house.global_basis.z.z)
	var centre := Vector2(house.global_position.x, house.global_position.z)
	for corner: Vector2 in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
		for wall: Array in [[ahead * corner.x, side * corner.y, half.x, half.y], [side * corner.y, ahead * corner.x, half.y, half.x]]:
			var out: Vector2 = wall[0]
			var along: Vector2 = wall[1]
			if out.dot(threat) < -0.35:
				var spot: Vector2 = centre + out * (wall[2] + 0.75) + along * (wall[3] - 0.3)
				found.append(Vector3(spot.x, spot.y, 2.5))
