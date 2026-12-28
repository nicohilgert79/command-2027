# SPDX-License-Identifier: GPL-3.0-or-later
class_name Fog
extends MeshInstance3D
## Nebel des Krieges über dem fertigen Bild.

const SHADER := preload("res://scripts/fog.gdshader")

## Helligkeit jeder Zelle, auch für die Übersichtskarte.
var light_map := ImageTexture.new()

var _cells := Vector2i.ZERO
var _material := ShaderMaterial.new()


func _ready() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	mesh = quad
	_material.shader = SHADER
	# Nach allem anderen, auch nach Wasser und Rauch
	_material.render_priority = Material.RENDER_PRIORITY_MAX
	material_override = _material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Der Shader füllt den Bildschirm, wo das Rechteck wirklich steht, spielt keine Rolle.
	extra_cull_margin = 16384.0


## `size` ist die Karte in Metern, `light` stammt aus `RtsSimulation.fog`.
func reset(size: Vector2, light: PackedByteArray) -> void:
	_cells = Vector2i(size / Battlefield.CELL)
	light_map = ImageTexture.create_from_image(_image(light))
	_material.set_shader_parameter("map_size", size)
	_material.set_shader_parameter("margin", Battlefield.MARGIN)
	_material.set_shader_parameter("light", light_map)


func show_light(light: PackedByteArray) -> void:
	light_map.update(_image(light))


func _image(light: PackedByteArray) -> Image:
	return Image.create_from_data(_cells.x, _cells.y, false, Image.FORMAT_R8, light)
