# SPDX-License-Identifier: GPL-3.0-or-later
class_name PipeView
extends EntityView
## Stück einer Pipeline: zwei Rohre, die dem Gelände folgen. Bis es fertig ist, stecken nur Pflöcke
## mit Absperrband die Trasse ab.

const RADIUS := 0.24
const GAP := 0.42
## Abstand der Stützpunkte in Metern.
const STEP := 2.0

static var _materials: Dictionary[StringName, Material] = {}

## Letzter Stand aus `RtsSimulation.pipes`.
var state := {}
var _from: Vector3
var _to: Vector3
var _pipe: MeshInstance3D
var _stakes: MeshInstance3D


## `player` und `type` müssen gesetzt sein.
func setup(value: Dictionary, terrain: Terrain) -> void:
	if _materials.is_empty():
		_materials = StructureFactory.pipe_materials()
	var way: Vector2 = value.to - value.from
	var middle: Vector2 = (value.from + value.to) / 2.0
	position = Vector3(middle.x, terrain.at(middle.x, middle.y), middle.y)
	var line := PackedVector3Array()
	var count := maxi(ceili(way.length() / STEP), 1)
	for i in count + 1:
		var at: Vector2 = value.from + way * i / count
		line.append(Vector3(at.x, terrain.at(at.x, at.y), at.y) - position)
	_from = position + line[0]
	_to = position + line[-1]
	_pipe = _part(StructureFactory.pipe_run(line, RADIUS, GAP).finish(_materials))
	add_child(_pipe)
	_stakes = _part(StructureFactory.pipe_stakes(line).finish(_materials))
	add_child(_stakes)


func apply(value: Dictionary) -> void:
	state = value
	health = state.health
	_pipe.visible = is_complete()
	_stakes.visible = not is_complete()


func is_complete() -> bool:
	return state.built >= 1.0


## Trifft der Strahl den Streifen am Boden, unter dem die Rohre liegen?
func is_hit_by(origin: Vector3, direction: Vector3) -> bool:
	var points := Geometry3D.get_closest_points_between_segments(origin, origin + direction * 600.0, _from, _to)
	return points[0].distance_to(points[1]) < 1.6
