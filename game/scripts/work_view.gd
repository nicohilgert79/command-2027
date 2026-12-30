# SPDX-License-Identifier: GPL-3.0-or-later
class_name WorkView
extends EntityView
## Stück einer Feldbefestigung: Graben, Panzersperre oder Minenfeld, dazu Schneisen. Bis es fertig ist, stecken nur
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
	_stakes = _part(StructureFactory.pipe_stakes(_outline(), type.size.x / 2.0 if is_clearing() else 0.9).finish(StructureFactory.pipe_materials()))
	add_child(_stakes)
	if value.trees == 0:
		_clear_strip()
	if is_decoy():
		_body.mesh = FieldWorks.folded_decoy(type.size).finish(_materials)


func _clear_strip() -> void:
	if not is_clearing():
		_battlefield.clear_strip(from, to, type.size.x if is_minefield() or is_decoy() else 5.0)


## Nur Rodung, von der nichts stehen bleibt
func is_clearing() -> bool:
	return type.form == "clearing"


func is_wooded() -> bool:
	return state.get("trees", 0) > 0


func is_trench() -> bool:
	return type.form == "trench"


func is_minefield() -> bool:
	return type.form == "minefield"


## Nur die Baustelle. Steht die Attrappe, zeigt sie `WorldView` als Fahrzeug.
func is_decoy() -> bool:
	return type.form == "decoy"


## Liefert, ob sich das Bild geändert hat und das Stück neu gebaut werden muss.
func apply(value: Dictionary) -> bool:
	var had_mines: int = state.get("mines", -1)
	var was_complete: bool = state.get("built", 0.0) >= 1.0
	if is_wooded() and value.trees == 0:
		_clear_strip()
	state = value
	health = state.health
	_body.visible = is_complete() and not is_clearing() or is_decoy() and not is_wooded()
	if is_decoy():
		_body.scale = Vector3(1.0, 0.25 + state.built * 1.6, 1.0)
	_stakes.visible = not is_complete()
	return is_complete() and (not was_complete or had_mines != state.mines)


func is_complete() -> bool:
	return state.built >= 1.0


## Baut das Modell. Für einen Graben sind `others` die Enden der Stücke in seiner Nähe und `bunkers` die
## Grundflächen der Bunker, in die er münden kann.
func rebuild(others: Array[PackedVector2Array], bunkers: Array[Rect2]) -> void:
	var terrain := _battlefield.terrain
	var kit: MeshKit
	if is_trench():
		_battlefield.clear_strip(from, to, 5.0, true)
		kit = MeshKit.new()
		var links := links_to(bunkers)
		FieldWorks.trench(kit, position, from, to, others + links, terrain.natural, _faction)
		for link in links:
			var inward := link[0].direction_to(link[1])
			var beside: Array[PackedVector2Array] = [PackedVector2Array([from, to]), PackedVector2Array([link[1], link[1] + inward * 2.4])]
			FieldWorks.trench(kit, position, link[0], link[1], others + beside, terrain.natural, _faction)
			FieldWorks.passage(kit, Vector3(link[1].x, terrain.natural(link[1].x, link[1].y), link[1].y) - position, inward)
	elif is_minefield():
		kit = FieldWorks.minefield(type.size, state.mines, func(at: Vector2) -> Vector3:
			return Vector3(at.x, terrain.at(position.x + at.x, position.z + at.y) - position.y, at.y))
	else:
		kit = FieldWorks.barrier(_faction, id)
	_body.mesh = kit.finish(_materials)


## Wo der Graben in Bunker mündet: je Stelle ein kurzes Stück von seinem Ende bis zur Anschüttung
func links_to(bunkers: Array[Rect2]) -> Array[PackedVector2Array]:
	var links: Array[PackedVector2Array] = []
	for bunker in bunkers:
		for end: Vector2 in [from, to]:
			var off := (bunker.get_center() - end) / bunker.size
			var inward := Vector2(signf(off.x), 0.0) if absf(off.x) > absf(off.y) else Vector2(0.0, signf(off.y))
			var wall := end.clamp(bunker.position, bunker.end)
			if end.distance_to(wall) < Battlefield.CELL * 0.8 and absf(end.direction_to(wall).dot(inward)) > 0.9:
				links.append(PackedVector2Array([end, wall - inward * 0.45]))
	return links


## Umriss für die Pflöcke
func _outline() -> PackedVector3Array:
	var line := PackedVector3Array()
	var ends := [from, to]
	if is_minefield() or is_decoy() or from == to:
		ends = [from - Vector2(type.size.x / 2.0, 0.0), from + Vector2(type.size.x / 2.0, 0.0)]
	var steps := maxi(ceili((ends[0] as Vector2).distance_to(ends[1]) / 3.0), 1)
	for i in steps + 1:
		var at: Vector2 = ends[0].lerp(ends[1], float(i) / steps)
		line.append(_battlefield.ground(at.x, at.y) - position)
	return line


func is_hit_by(origin: Vector3, direction: Vector3) -> bool:
	if is_minefield() or is_decoy():
		var hit: Variant = Plane(Vector3.UP, position.y).intersects_ray(origin, direction)
		return hit != null and absf(hit.x - position.x) < type.size.x / 2.0 and absf(hit.z - position.z) < type.size.y / 2.0
	var ends := [_battlefield.ground(from.x, from.y), _battlefield.ground(to.x, to.y)]
	var points := Geometry3D.get_closest_points_between_segments(origin, origin + direction * 600.0, ends[0], ends[1])
	return points[0].distance_to(points[1]) < 1.8
