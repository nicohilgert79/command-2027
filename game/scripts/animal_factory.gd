# SPDX-License-Identifier: GPL-3.0-or-later
class_name AnimalFactory
extends RefCounted
## Baut die Tiere. Alle einer Art sind Kopien eines Modells, den Rest macht `animal.gdshader`.
## Vorne ist +x. Die Kennzahlen der Körperteile stehen im Shader.

const SHADER := preload("res://scripts/animal.gdshader")

const _HOOF := Color(0.07, 0.06, 0.05)

static var _models: Dictionary[String, ArrayMesh] = {}


static func mesh(kind: String) -> ArrayMesh:
	if not _models.has(kind):
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array()
		arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array()
		arrays[Mesh.ARRAY_COLOR] = PackedColorArray()
		arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array()
		var model := ArrayMesh.new()
		var material := ShaderMaterial.new()
		material.shader = SHADER
		var joints: Dictionary[String, Variant]
		match kind:
			"doe":
				joints = _deer(arrays, _DOE, 0)
			"stag":
				joints = _deer(arrays, _DOE, 1)
			"reindeer":
				joints = _deer(arrays, _REINDEER, 2)
			"chamois":
				joints = _deer(arrays, _CHAMOIS, 3)
			"sheep":
				joints = _sheep(arrays)
			"camel":
				joints = _camel(arrays)
			"crow":
				joints = _bird(arrays, {&"body": Color(0.035, 0.035, 0.042), &"wing": Color(0.03, 0.03, 0.036), &"tip": Color(0.02, 0.02, 0.024), &"beak": Color(0.05, 0.05, 0.05)})
			"gull":
				joints = _bird(arrays, {&"body": Color(0.86, 0.87, 0.88), &"wing": Color(0.55, 0.58, 0.62), &"tip": Color(0.08, 0.08, 0.09), &"beak": Color(0.8, 0.55, 0.1)})
		for joint: String in joints:
			material.set_shader_parameter(joint, joints[joint])
		model.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		model.surface_set_material(0, material)
		_models[kind] = model
	return _models[kind]


const _DOE: Dictionary[StringName, Color] = {
	&"coat": Color(0.44, 0.31, 0.2), &"belly": Color(0.6, 0.49, 0.37), &"white": Color(0.86, 0.82, 0.74),
	&"dark": Color(0.13, 0.09, 0.07), &"horn": Color(0.36, 0.29, 0.2), &"hoof": _HOOF,
}
const _REINDEER: Dictionary[StringName, Color] = {
	&"coat": Color(0.33, 0.28, 0.24), &"belly": Color(0.62, 0.59, 0.55), &"white": Color(0.78, 0.76, 0.72),
	&"dark": Color(0.16, 0.13, 0.12), &"horn": Color(0.44, 0.36, 0.27), &"hoof": _HOOF,
}

const _CHAMOIS: Dictionary[StringName, Color] = {
	&"coat": Color(0.3, 0.2, 0.13), &"belly": Color(0.42, 0.31, 0.21), &"white": Color(0.84, 0.76, 0.62),
	&"dark": Color(0.08, 0.06, 0.05), &"horn": Color(0.07, 0.06, 0.05), &"hoof": _HOOF,
}


## `antlers`: 0 ohne Geweih, 1 kleines Gehörn, 2 große Stangen, 3 Krucken einer Gämse
static func _deer(arrays: Array, colors: Dictionary[StringName, Color], antlers: int) -> Dictionary[String, Variant]:
	var stout := 1.25 if antlers == 2 else 1.0
	var body := MeshKit.new()
	body.spine(&"coat", [
		[-0.62, 1.0, 0.05, 0.08], [-0.54, 1.02, 0.15 * stout, 0.18], [-0.3, 1.0, 0.18 * stout, 0.22], [0.05, 0.96, 0.185 * stout, 0.23],
		[0.34, 0.98, 0.165 * stout, 0.23], [0.48, 1.02, 0.11 * stout, 0.16], [0.54, 1.04, 0.04, 0.07],
	], 0.0, 10)
	body.ball(&"belly", Vector3(0.38, 0.12, 0.145 * stout), Vector3(-0.06, 0.82, 0.0), 8)
	body.ball(&"white", Vector3(0.05, 0.13, 0.11), Vector3(-0.59, 1.02, 0.0), 8)
	body.append_to(arrays, colors, Vector2.ZERO)
	for i in 4:
		var front := i < 2
		var side := -1.0 if i % 2 == 0 else 1.0
		var x := 0.36 if front else -0.42
		var z := 0.1 * side * stout
		var thigh := MeshKit.new()
		thigh.tube(&"coat", 0.04, 0.5, Vector3(x, 0.68, z), Vector3.UP, 0.075 if front else 0.105, 7)
		thigh.append_to(arrays, colors, Vector2(i + 1, 0.0))
		var shin := MeshKit.new()
		shin.tube(&"coat" if antlers < 2 else &"dark", 0.026, 0.4, Vector3(x, 0.26, z), Vector3.UP, 0.036, 6)
		shin.box(&"hoof", Vector3(0.09, 0.08, 0.07), Vector3(x + 0.015, 0.04, z), Vector3.ZERO, 0.02)
		shin.append_to(arrays, colors, Vector2(i + 1, 1.0))
	var throat := MeshKit.new()
	throat.tube(&"coat" if antlers < 2 else &"white", 0.135 * stout, 0.66, Vector3(0.61, 1.29, 0.0), Vector3(0.6, 0.78, 0.0), 0.072, 8)
	throat.append_to(arrays, colors, Vector2(5, 0))
	var head := MeshKit.new()
	head.spine(&"coat", [[0.72, 1.58, 0.05, 0.06], [0.8, 1.58, 0.085, 0.1], [0.9, 1.56, 0.075, 0.085], [1.03, 1.5, 0.045, 0.05], [1.1, 1.48, 0.03, 0.03]], 0.0, 8)
	head.ball(&"dark", Vector3(0.03, 0.03, 0.035), Vector3(1.1, 1.49, 0.0), 6)
	for side: float in [-1.0, 1.0]:
		head.box(&"coat", Vector3(0.05, 0.19, 0.075), Vector3(0.74, 1.68, 0.11 * side), Vector3(0.75 * side, 0.0, 0.25), 0.02)
		head.ball(&"dark", Vector3(0.016, 0.02, 0.012), Vector3(0.88, 1.6, 0.07 * side), 6)
		if antlers == 1:
			head.pipe(&"horn", 0.014, [Vector3(0.78, 1.66, 0.045 * side), Vector3(0.74, 1.84, 0.08 * side), Vector3(0.78, 1.96, 0.09 * side)], 5)
			head.pipe(&"horn", 0.011, [Vector3(0.74, 1.83, 0.08 * side), Vector3(0.85, 1.91, 0.09 * side)], 5)
		elif antlers == 3:
			head.pipe(&"horn", 0.017, [Vector3(0.8, 1.66, 0.04 * side), Vector3(0.8, 1.86, 0.06 * side), Vector3(0.74, 1.93, 0.07 * side), Vector3(0.66, 1.88, 0.07 * side)], 5)
			head.box(&"white", Vector3(0.24, 0.05, 0.02), Vector3(0.96, 1.52, 0.065 * side), Vector3(0.0, -0.15 * side, -0.25), 0.01)
		elif antlers == 2:
			head.pipe(&"horn", 0.021, [Vector3(0.78, 1.66, 0.05 * side), Vector3(0.6, 1.88, 0.2 * side), Vector3(0.5, 2.15, 0.33 * side), Vector3(0.64, 2.4, 0.36 * side), Vector3(0.84, 2.5, 0.3 * side)], 5)
			for tine: Array in [[Vector3(0.5, 2.15, 0.33 * side), Vector3(0.36, 2.3, 0.36 * side)], [Vector3(0.64, 2.4, 0.36 * side), Vector3(0.56, 2.56, 0.36 * side)], [Vector3(0.74, 1.7, 0.08 * side), Vector3(0.98, 1.82, 0.1 * side)]]:
				head.pipe(&"horn", 0.016, tine, 5)
	head.append_to(arrays, colors, Vector2(6, 0))
	return {"fore": Vector2(0.36, 0.86), "hind": Vector2(-0.42, 0.88), "knee": 0.44, "neck": Vector2(0.42, 1.04), "nape": Vector2(0.78, 1.56), "bend": Vector2(2.35, 1.25), "bounce": 0.16}


## Deichschaf: viel Wolle auf dünnen Beinen
static func _sheep(arrays: Array) -> Dictionary[String, Variant]:
	var colors: Dictionary[StringName, Color] = {
		&"wool": Color(0.8, 0.77, 0.69), &"shade": Color(0.68, 0.64, 0.56), &"dark": Color(0.11, 0.1, 0.095), &"hoof": _HOOF,
	}
	var body := MeshKit.new()
	body.spine(&"wool", [
		[-0.56, 0.68, 0.08, 0.1], [-0.48, 0.7, 0.24, 0.24], [-0.24, 0.7, 0.3, 0.29], [0.1, 0.69, 0.3, 0.29], [0.34, 0.71, 0.24, 0.25], [0.46, 0.74, 0.1, 0.13],
	], 0.0, 12)
	for i in 14:
		var turn := i * 2.4
		body.ball(&"wool" if i % 3 else &"shade", Vector3(0.14, 0.11, 0.13), Vector3(-0.44 + i * 0.062, 0.8 + 0.13 * cos(turn), 0.22 * sin(turn)), 7)
	body.append_to(arrays, colors, Vector2.ZERO)
	for i in 4:
		var front := i < 2
		var side := -1.0 if i % 2 == 0 else 1.0
		var x := 0.28 if front else -0.34
		var z := 0.13 * side
		var thigh := MeshKit.new()
		thigh.tube(&"wool", 0.05, 0.26, Vector3(x, 0.48, z), Vector3.UP, 0.09, 7)
		thigh.append_to(arrays, colors, Vector2(i + 1, 0.0))
		var shin := MeshKit.new()
		shin.tube(&"dark", 0.026, 0.34, Vector3(x, 0.2, z), Vector3.UP, 0.034, 6)
		shin.box(&"hoof", Vector3(0.08, 0.06, 0.06), Vector3(x + 0.01, 0.03, z), Vector3.ZERO, 0.02)
		shin.append_to(arrays, colors, Vector2(i + 1, 1.0))
	var throat := MeshKit.new()
	throat.tube(&"wool", 0.16, 0.34, Vector3(0.5, 0.86, 0.0), Vector3(0.6, 0.6, 0.0), 0.11, 9)
	throat.append_to(arrays, colors, Vector2(5, 0))
	var head := MeshKit.new()
	head.spine(&"dark", [[0.54, 1.02, 0.05, 0.06], [0.62, 1.03, 0.085, 0.1], [0.74, 0.98, 0.07, 0.08], [0.86, 0.92, 0.045, 0.05], [0.9, 0.91, 0.02, 0.03]], 0.0, 8)
	head.ball(&"wool", Vector3(0.1, 0.07, 0.1), Vector3(0.57, 1.1, 0.0), 8)
	for side: float in [-1.0, 1.0]:
		head.box(&"dark", Vector3(0.05, 0.04, 0.14), Vector3(0.6, 1.05, 0.13 * side), Vector3(0.35 * side, 0.0, 0.0), 0.015)
	head.append_to(arrays, colors, Vector2(6, 0))
	return {"fore": Vector2(0.28, 0.6), "hind": Vector2(-0.34, 0.6), "knee": 0.34, "neck": Vector2(0.38, 0.74), "nape": Vector2(0.58, 1.0), "bend": Vector2(1.9, 1.0), "bounce": 0.1}


static func _camel(arrays: Array) -> Dictionary[String, Variant]:
	var colors: Dictionary[StringName, Color] = {
		&"coat": Color(0.6, 0.43, 0.26), &"wool": Color(0.47, 0.32, 0.19), &"dark": Color(0.12, 0.08, 0.06), &"hoof": Color(0.34, 0.25, 0.17),
	}
	var body := MeshKit.new()
	body.spine(&"coat", [
		[-0.95, 1.5, 0.05, 0.1], [-0.84, 1.52, 0.2, 0.24], [-0.5, 1.52, 0.29, 0.31], [0.0, 1.46, 0.33, 0.36],
		[0.48, 1.44, 0.29, 0.36], [0.74, 1.44, 0.2, 0.26], [0.86, 1.44, 0.08, 0.12],
	], 0.0, 12)
	body.spine(&"wool", [[-0.62, 1.7, 0.08, 0.06], [-0.4, 1.8, 0.2, 0.17], [-0.12, 1.93, 0.19, 0.27], [0.14, 1.83, 0.19, 0.2], [0.4, 1.7, 0.08, 0.06]], 0.0, 10)
	body.pipe(&"wool", 0.025, [Vector3(-0.92, 1.55, 0.0), Vector3(-1.05, 1.3, 0.0), Vector3(-1.05, 1.05, 0.0)], 5)
	body.append_to(arrays, colors, Vector2.ZERO)
	for i in 4:
		var front := i < 2
		var side := -1.0 if i % 2 == 0 else 1.0
		var x := 0.52 if front else -0.62
		var z := 0.17 * side
		var thigh := MeshKit.new()
		thigh.tube(&"coat", 0.062, 0.68, Vector3(x, 0.99, z), Vector3.UP, 0.12 if front else 0.16, 8)
		thigh.append_to(arrays, colors, Vector2(i + 1, 0.0))
		var shin := MeshKit.new()
		shin.ball(&"wool", Vector3(0.07, 0.08, 0.07), Vector3(x, 0.65, z), 7)
		shin.tube(&"coat", 0.042, 0.58, Vector3(x, 0.36, z), Vector3.UP, 0.055, 7)
		shin.ball(&"hoof", Vector3(0.12, 0.06, 0.1), Vector3(x + 0.03, 0.05, z), 8)
		shin.append_to(arrays, colors, Vector2(i + 1, 1.0))
	var throat := MeshKit.new()
	# Der Hals hängt erst durch und steigt dann steil an.
	var line: Array[Vector3] = [Vector3(0.72, 1.45, 0.0), Vector3(0.98, 1.34, 0.0), Vector3(1.22, 1.45, 0.0), Vector3(1.36, 1.74, 0.0), Vector3(1.4, 2.12, 0.0)]
	var girth: Array[float] = [0.19, 0.15, 0.125, 0.105, 0.09]
	for i in 4:
		var way := line[i + 1] - line[i]
		throat.tube(&"coat", girth[i], way.length() * 1.05, (line[i] + line[i + 1]) / 2.0, way, girth[i + 1], 9)
		throat.ball(&"coat" if i else &"wool", Vector3.ONE * girth[i + 1] * 1.02, line[i + 1], 8)
	throat.append_to(arrays, colors, Vector2(5, 0))
	var head := MeshKit.new()
	head.spine(&"coat", [[1.3, 2.16, 0.06, 0.07], [1.4, 2.19, 0.105, 0.115], [1.54, 2.17, 0.095, 0.1], [1.72, 2.1, 0.07, 0.075], [1.84, 2.07, 0.065, 0.065], [1.88, 2.06, 0.03, 0.03]], 0.0, 9)
	head.ball(&"dark", Vector3(0.02, 0.012, 0.045), Vector3(1.87, 2.09, 0.0), 6)
	for side: float in [-1.0, 1.0]:
		head.box(&"wool", Vector3(0.05, 0.09, 0.03), Vector3(1.36, 2.31, 0.075 * side), Vector3(0.3 * side, 0.0, 0.2), 0.012)
		head.ball(&"dark", Vector3(0.02, 0.022, 0.014), Vector3(1.55, 2.22, 0.085 * side), 6)
	head.append_to(arrays, colors, Vector2(6, 0))
	return {"fore": Vector2(0.52, 1.32), "hind": Vector2(-0.62, 1.34), "knee": 0.65, "neck": Vector2(0.72, 1.45), "nape": Vector2(1.4, 2.12), "bend": Vector2(1.95, 1.0), "bounce": 0.14}


## Größer als in Wirklichkeit, sonst sähe man sie von oben nicht.
static func _bird(arrays: Array, colors: Dictionary[StringName, Color]) -> Dictionary[String, Variant]:
	var body := MeshKit.new()
	body.spine(&"body", [[-0.3, 0.24, 0.03, 0.025], [-0.14, 0.25, 0.085, 0.085], [0.06, 0.27, 0.1, 0.1], [0.2, 0.32, 0.065, 0.07], [0.28, 0.36, 0.065, 0.068], [0.36, 0.36, 0.03, 0.03]], 0.0, 8)
	body.tube(&"beak", 0.022, 0.13, Vector3(0.41, 0.35, 0.0), Vector3.RIGHT, 0.004, 5)
	body.wing(&"tip", PackedVector3Array([Vector3(-0.24, 0.25, -0.05), Vector3(-0.24, 0.25, 0.05), Vector3(-0.5, 0.24, 0.1), Vector3(-0.5, 0.24, -0.1)]), 0.018)
	for side: float in [-1.0, 1.0]:
		body.tube(&"beak", 0.012, 0.18, Vector3(0.0, 0.09, 0.045 * side), Vector3.UP, 0.012, 4)
	body.append_to(arrays, colors, Vector2.ZERO)
	for side: float in [-1.0, 1.0]:
		var arm := MeshKit.new()
		arm.wing(&"wing", PackedVector3Array([Vector3(0.16, 0.3, 0.05 * side), Vector3(0.2, 0.3, 0.36 * side), Vector3(-0.08, 0.3, 0.38 * side), Vector3(-0.13, 0.3, 0.05 * side)]), 0.02)
		arm.wing(&"tip", PackedVector3Array([Vector3(0.2, 0.3, 0.36 * side), Vector3(0.04, 0.3, 0.76 * side), Vector3(-0.07, 0.3, 0.72 * side), Vector3(-0.08, 0.3, 0.38 * side)]), 0.015)
		arm.append_to(arrays, colors, Vector2(7 if side < 0.0 else 8, 0.0))
	return {"neck": Vector2(0.0, 0.3), "shoulder": 0.05, "bounce": 0.0}
