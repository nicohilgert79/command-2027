# SPDX-License-Identifier: GPL-3.0-or-later
class_name BuildGhost
extends Node3D
## Durchsichtige Vorschau eines Gebäudes an der Mausposition, grün oder rot. Ein Pfeil zeigt, wo die
## Fahrzeuge herausfahren.

var _pad := MeshInstance3D.new()
var _body := MeshInstance3D.new()
var _arrow := MeshInstance3D.new()
var _material := StandardMaterial3D.new()
var _arrow_material: StandardMaterial3D


func _ready() -> void:
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	# Kein Hügel darf den Pfeil verdecken.
	_arrow_material = _material.duplicate()
	_arrow_material.no_depth_test = true
	_arrow.mesh = _arrow_mesh()
	for part: MeshInstance3D in [_pad, _body, _arrow]:
		part.material_override = _material
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(part)
	_arrow.material_override = _arrow_material
	hide()


## `depth` ist die Tiefe des Gebäudes in Metern.
func show_model(model: Dictionary, depth: float, has_gate: bool) -> void:
	_pad.mesh = model.pad
	_body.mesh = model.body
	_arrow.position = Vector3(0.0, 0.4, depth / 2.0)
	_arrow.visible = has_gate
	show()


func place(at: Vector3, turned: float, allowed: bool) -> void:
	position = at + Vector3.UP * 0.05
	rotation.y = turned
	var color := Color(0.4, 1.0, 0.45) if allowed else Color(1.0, 0.25, 0.2)
	_material.albedo_color = Color(color, 0.4)
	_arrow_material.albedo_color = Color(color, 0.9)


## Flacher Pfeil, der vom Ursprung aus nach +z zeigt.
func _arrow_mesh() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for corner: Vector2 in [
		Vector2(-1.1, 1.0), Vector2(1.1, 1.0), Vector2(1.1, 6.0),
		Vector2(-1.1, 1.0), Vector2(1.1, 6.0), Vector2(-1.1, 6.0),
		Vector2(-2.8, 6.0), Vector2(2.8, 6.0), Vector2(0.0, 10.0),
	]:
		tool.add_vertex(Vector3(corner.x, 0.0, corner.y))
	return tool.commit()
