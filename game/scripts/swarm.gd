# SPDX-License-Identifier: GPL-3.0-or-later
class_name Swarm
extends MultiMeshInstance3D
## Viele kurzlebige Teilchen in einem Zeichenaufruf. Bewegung und Verblassen rechnet der Shader aus
## dem Startzustand, deshalb kostet ein Teilchen nur, solange es entsteht. Ist der Platz voll,
## verschwindet das älteste.
##
## Die zwölf Zahlen der Lage sind dabei keine Drehung, sondern frei belegte Werte. Was sie
## bedeuten, steht am Anfang des jeweiligen Shaders.

var _next := 0


func _init(mesh: Mesh, material: ShaderMaterial, capacity: int) -> void:
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = mesh
	multimesh.instance_count = capacity
	material_override = material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Wo die Teilchen wirklich sind, weiß nur der Shader.
	custom_aabb = AABB(Vector3.ONE * -2000.0, Vector3.ONE * 4000.0)
	clear()


func add(x: Vector3, y: Vector3, z: Vector3, at: Vector3, color: Color) -> void:
	multimesh.set_instance_transform(_next, Transform3D(x, y, z, at))
	multimesh.set_instance_color(_next, color)
	_next = (_next + 1) % multimesh.instance_count


## Löscht alles. Der Shader erkennt leere Plätze an der Lebensdauer 0.
func clear() -> void:
	for i in multimesh.instance_count:
		multimesh.set_instance_transform(i, Transform3D(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), Vector3.ZERO))


func show_time(now: float) -> void:
	(material_override as ShaderMaterial).set_shader_parameter("now", now)
