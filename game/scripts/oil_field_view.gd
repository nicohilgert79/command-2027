# SPDX-License-Identifier: GPL-3.0-or-later
class_name OilFieldView
extends Node3D
## Ölfeld: ein dunkler Fleck mit Lachen und in der Mitte eine Bohrung, die auf ihren Turm wartet.

const SHADER := preload("res://scripts/oil.gdshader")
const EXTENT := 30.0

static var _marker: ArrayMesh

var _wellhead := MeshInstance3D.new()


func _init(at: Vector2, battlefield: Battlefield) -> void:
	position = battlefield.ground(at.x, at.y)
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * EXTENT
	plane.subdivide_width = int(EXTENT / Terrain.STEP) * 2 - 1
	plane.subdivide_depth = plane.subdivide_width
	var stain := MeshInstance3D.new()
	stain.mesh = plane
	stain.material_override = battlefield.shaded(SHADER)
	stain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	stain.custom_aabb = AABB(Vector3(-EXTENT / 2.0, -4.0, -EXTENT / 2.0), Vector3(EXTENT, 8.0, EXTENT))
	add_child(stain)
	if not _marker:
		_marker = StructureFactory.wellhead()
	_wellhead.mesh = _marker
	add_child(_wellhead)
	battlefield.trample(position, 13.0, true)


## Verschwindet, sobald ein Turm darauf steht.
func show_wellhead(value: bool) -> void:
	_wellhead.visible = value
