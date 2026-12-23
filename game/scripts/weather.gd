# SPDX-License-Identifier: GPL-3.0-or-later
class_name Weather
extends MultiMeshInstance3D
## Schneefall oder Sandschleier rund um den Blickpunkt. Nur zur Zierde.

const LOOKS: Dictionary[String, Dictionary] = {
	"snow": {count = 2600, box = Vector3(120, 46, 100), drift = Vector3(2.6, -4.2, 1.2), extent = Vector2(0.085, 0.085),
		tint = Color(0.95, 0.97, 1.0, 0.85), picture = ""},
	"sand": {count = 90, box = Vector3(190, 9, 150), drift = Vector3(7.5, -0.1, 2.6), extent = Vector2(11.0, 3.2),
		tint = Color(0.86, 0.73, 0.52, 0.16), picture = "puff"},
}


func _init(kind: String) -> void:
	name = "Wetter"
	var look := LOOKS[kind]
	var material := ShaderMaterial.new()
	material.shader = preload("res://scripts/weather.gdshader")
	for key: String in ["box", "drift", "extent", "tint"]:
		material.set_shader_parameter(key, look[key])
	if look.picture:
		material.set_shader_parameter("picture", load("res://assets/textures/%s.webp" % look.picture))
		material.set_shader_parameter("has_picture", true)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 2.0
	quad.material = material
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = quad
	multimesh.instance_count = look.count
	for i in multimesh.instance_count:
		multimesh.set_instance_transform(i, Transform3D.IDENTITY)
		multimesh.set_instance_custom_data(i, Color(randf(), randf(), randf(), randf()))
	custom_aabb = AABB(Vector3.ONE * -5000.0, Vector3.ONE * 10000.0)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _process(_delta: float) -> void:
	var view := get_viewport().get_camera_3d()
	if view:
		var look := -view.global_basis.z
		# Dorthin, wo der Blick den Boden trifft
		var far := view.global_position.y / maxf(-look.y, 0.2)
		var focus := view.global_position + look * far
		var box: Vector3 = multimesh.mesh.surface_get_material(0).get_shader_parameter("box")
		multimesh.mesh.surface_get_material(0).set_shader_parameter("focus", focus + Vector3.UP * (box.y / 2.0 - 1.0))
