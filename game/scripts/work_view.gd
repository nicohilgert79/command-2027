# SPDX-License-Identifier: GPL-3.0-or-later
class_name WorkView
extends EntityView
## Stück einer Feldbefestigung: Graben, Panzersperre oder Minenfeld. Bis es fertig ist, stecken nur
## Pflöcke mit Absperrband den Platz ab.

## Letzter Stand aus `RtsSimulation.works`.
var state := {}
var from: Vector2
var to: Vector2

var _body := MeshInstance3D.new()
var _stakes: MeshInstance3D
var _materials: Dictionary[StringName, Material]
var _battlefield: Battlefield
var _faction: int


## `player` und `type` müssen gesetzt sein.
func setup(value: Dictionary, battlefield: Battlefield, faction: int) -> void:
	_battlefield = battlefield
	_faction = faction
	_materials = FieldWorks.materials(battlefield.look, faction)
	from = value.from
	to = value.to
	position = battlefield.ground((from.x + to.x) / 2.0, (from.y + to.y) / 2.0)
	add_child(_body)
	_stakes = _part(StructureFactory.pipe_stakes(_outline()).finish(StructureFactory.pipe_materials()))
	add_child(_stakes)
	battlefield.clear_strip(from, to, type.size.x if is_minefield() else 5.0)


func is_trench() -> bool:
	return type.form == "trench"


func is_minefield() -> bool:
	return type.form == "minefield"


## Liefert, ob sich das Bild geändert hat und das Stück neu gebaut werden muss.
func apply(value: Dictionary) -> bool:
	var had_mines: int = state.get("mines", -1)
	var was_complete: bool = state.get("built", 0.0) >= 1.0
	state = value
	health = state.health
	_body.visible = is_complete()
	_stakes.visible = not is_complete()
	return is_complete() and (not was_complete or had_mines != state.mines)


func is_complete() -> bool:
	return state.built >= 1.0


## Baut das Modell. Für einen Graben sind `others` die Enden der Stücke in seiner Nähe.
func rebuild(others: Array[PackedVector2Array]) -> void:
	var terrain := _battlefield.terrain
	var kit: MeshKit
	if is_trench():
		_battlefield.clear_strip(from, to, 5.0, true)
		kit = FieldWorks.trench(position, from, to, others, terrain.natural, _faction)
	elif is_minefield():
		kit = FieldWorks.minefield(type.size, state.mines, func(at: Vector2) -> Vector3:
			return Vector3(at.x, terrain.at(position.x + at.x, position.z + at.y) - position.y, at.y))
	else:
		kit = FieldWorks.barrier(_faction, id)
	_body.mesh = kit.finish(_materials)


## Umriss für die Pflöcke
func _outline() -> PackedVector3Array:
	var line := PackedVector3Array()
	var ends := [from, to]
	if is_minefield():
		ends = [from - Vector2(type.size.x / 2.0, 0.0), from + Vector2(type.size.x / 2.0, 0.0)]
	var steps := maxi(ceili((ends[0] as Vector2).distance_to(ends[1]) / 3.0), 1)
	for i in steps + 1:
		var at: Vector2 = ends[0].lerp(ends[1], float(i) / steps)
		line.append(_battlefield.ground(at.x, at.y) - position)
	return line


func is_hit_by(origin: Vector3, direction: Vector3) -> bool:
	if is_minefield():
		var hit: Variant = Plane(Vector3.UP, position.y).intersects_ray(origin, direction)
		return hit != null and absf(hit.x - position.x) < type.size.x / 2.0 and absf(hit.z - position.z) < type.size.y / 2.0
	var ends := [_battlefield.ground(from.x, from.y), _battlefield.ground(to.x, to.y)]
	var points := Geometry3D.get_closest_points_between_segments(origin, origin + direction * 600.0, ends[0], ends[1])
	return points[0].distance_to(points[1]) < 1.8
