# SPDX-License-Identifier: GPL-3.0-or-later
class_name BuildGhost
extends Node3D
## Durchsichtige Vorschau eines Gebäudes an der Mausposition, grün oder rot.

var _pad := MeshInstance3D.new()
var _body := MeshInstance3D.new()
var _material := StandardMaterial3D.new()


func _ready() -> void:
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for part: MeshInstance3D in [_pad, _body]:
		part.material_override = _material
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(part)
	hide()


func show_model(model: Dictionary) -> void:
	_pad.mesh = model.pad
	_body.mesh = model.body
	show()


func place(at: Vector2, allowed: bool) -> void:
	position = Vector3(at.x, 0.05, at.y)
	_material.albedo_color = Color(0.4, 1.0, 0.45, 0.4) if allowed else Color(1.0, 0.25, 0.2, 0.4)
