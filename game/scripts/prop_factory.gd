# SPDX-License-Identifier: GPL-3.0-or-later
class_name PropFactory
extends RefCounted
## Baut Autos, Strommasten, Heuballen und anderen Kleinkram. Jedes Modell besteht aus einer einzigen
## Fläche, was es ist, steckt in den Ecken, siehe `prop.gdshader`. Vorne ist +x. Marken und Schilder
## echter Hersteller gibt es nicht.

const SHADER := preload("res://scripts/prop.gdshader")
## Deckkraft der Eckenfarbe je Art von Teil
const PAINT := 0.75
const GLASS := 0.5
const LAMP := 0.25

const COLORS: Dictionary[StringName, Color] = {
	&"paint": Color(1.0, 1.0, 1.0, PAINT), &"glass": Color(0.09, 0.12, 0.14, GLASS), &"lamp": Color(0.85, 0.4, 0.05, LAMP),
	&"black": Color(0.05, 0.05, 0.055), &"grey": Color(0.42, 0.43, 0.44), &"white": Color(0.86, 0.85, 0.82), &"red": Color(0.68, 0.07, 0.05),
	&"blue": Color(0.08, 0.27, 0.52), &"green": Color(0.13, 0.32, 0.1), &"yellow": Color(0.9, 0.66, 0.08), &"orange": Color(0.88, 0.36, 0.04),
	&"rust": Color(0.36, 0.17, 0.09), &"wood": Color(0.36, 0.26, 0.17), &"dark_wood": Color(0.2, 0.145, 0.1), &"straw": Color(0.72, 0.57, 0.26), &"dark_straw": Color(0.52, 0.39, 0.16),
	&"steel": Color(0.5, 0.52, 0.54), &"water": Color(0.12, 0.5, 0.62), &"wicker": Color(0.78, 0.7, 0.52),
	&"snow": Color(0.9, 0.93, 0.97), &"cloth": Color(0.62, 0.52, 0.38), &"flesh": Color(0.72, 0.1, 0.1), &"skin": Color(0.78, 0.5, 0.38),
}
## Lacke der Autos
const PAINTS: Array[Color] = [
	Color(0.62, 0.07, 0.05), Color(0.08, 0.19, 0.42), Color(0.82, 0.82, 0.8), Color(0.11, 0.11, 0.12), Color(0.5, 0.52, 0.54),
	Color(0.78, 0.58, 0.1), Color(0.14, 0.34, 0.2), Color(0.45, 0.68, 0.76), Color(0.82, 0.38, 0.08),
]
const CARS: Array[String] = ["saloon", "hatchback", "van", "pickup"]
## Anstriche der Container
const CRATES: Array[Color] = [
	Color(0.5, 0.13, 0.08), Color(0.08, 0.2, 0.38), Color(0.62, 0.3, 0.07), Color(0.13, 0.32, 0.26), Color(0.55, 0.56, 0.55), Color(0.36, 0.13, 0.1), Color(0.66, 0.52, 0.14),
]
## Höhe der Leiterseile und ihr Abstand zur Mitte
const WIRES: Array[Vector3] = [Vector3(0, 8.5, -1.1), Vector3(0, 9.0, 0.0), Vector3(0, 8.5, 1.1)]

static var _meshes: Dictionary[String, ArrayMesh] = {}
static var _material: ShaderMaterial


static func mesh(kind: String) -> ArrayMesh:
	if not _meshes.has(kind):
		var kit := MeshKit.new()
		match kind:
			"saloon": _saloon(kit)
			"hatchback": _hatchback(kit)
			"van": _van(kit)
			"pickup": _pickup(kit)
			"toilet": _toilet(kit)
			"hydrant": _hydrant(kit)
			"bale": _bale(kit)
			"pole": _pole(kit)
			"snowman":
				_snow_body(kit)
				kit.place(Transform3D(Basis.IDENTITY, Vector3.UP * 1.55))
				_snow_head(kit)
			"snow_body": _snow_body(kit)
			"snow_head": _snow_head(kit)
			"melon_stand": _melon_stand(kit, true)
			"melon_table": _melon_stand(kit, false)
			"melon": kit.ball(&"green", Vector3(0.24, 0.21, 0.21), Vector3.UP * 0.21, 10)
			"scarecrow": _scarecrow(kit)
			"barrel": _barrel(kit)
			"lantern": _lantern(kit)
			"signal": _signal(kit)
			"gnome": _gnome(kit)
			"trolley": _trolley(kit)
			"wagon": _wagon(kit)
			"tanker": _tanker(kit)
			"locomotive": _locomotive(kit)
			"flat_car": _flat_car(kit, true)
			"empty_car": _flat_car(kit, false)
			"container": _container(kit)
			"lorry": _lorry(kit)
			"cable_drum": _cable_drum(kit)
			"bench": _bench(kit)
			"signpost": _signpost(kit)
			"log_pile": _log_pile(kit)
			"trunk": _trunk(kit, Vector3.ZERO)
			"bin": _bin(kit)
			"playground": _playground(kit)
			"trampoline": _trampoline(kit)
			"pool": _pool(kit)
			"barbecue": _barbecue(kit)
			"beach_chair": _beach_chair(kit)
		_meshes[kind] = _finish(kit)
	return _meshes[kind]


static func _finish(kit: MeshKit) -> ArrayMesh:
	if not _material:
		_material = ShaderMaterial.new()
		_material.shader = SHADER
		_material.set_shader_parameter("noise_map", Battlefield.NOISE)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array()
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array()
	arrays[Mesh.ARRAY_COLOR] = PackedColorArray()
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array()
	kit.append_to(arrays, COLORS, Vector2.ZERO)
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	result.surface_set_material(0, _material)
	return result


## Räder, Stoßstangen und Lichter. `length` und `width` sind die Maße der Karosserie.
static func _running_gear(kit: MeshKit, length: float, width: float, front: float, back: float, radius := 0.33) -> void:
	for side: float in [-1.0, 1.0]:
		for x: float in [front, -back]:
			kit.tube(&"black", radius, 0.22, Vector3(x, radius, side * (width / 2.0 - 0.09)), Vector3.BACK, -1.0, 12)
			kit.tube(&"grey", radius * 0.58, 0.24, Vector3(x, radius, side * (width / 2.0 - 0.09)), Vector3.BACK, -1.0, 8)
		kit.box(&"white", Vector3(0.05, 0.13, 0.34), Vector3(length / 2.0, 0.66, side * (width / 2.0 - 0.3)), Vector3.ZERO, 0.01)
		kit.box(&"red", Vector3(0.05, 0.14, 0.26), Vector3(-length / 2.0, 0.72, side * (width / 2.0 - 0.2)), Vector3.ZERO, 0.01)
		for x: float in [-1.0, 1.0]:
			kit.box(&"lamp", Vector3(0.09, 0.1, 0.12), Vector3(x * (length / 2.0 - 0.02), 0.65, side * (width / 2.0 - 0.06)), Vector3.ZERO, 0.01)
		# Außenspiegel
		kit.box(&"paint", Vector3(0.1, 0.14, 0.2), Vector3(front - 0.62, 1.0, side * (width / 2.0 + 0.07)), Vector3.ZERO, 0.02)
	for x: float in [-1.0, 1.0]:
		kit.box(&"black", Vector3(0.12, 0.18, width - 0.1), Vector3(x * length / 2.0, 0.42, 0.0), Vector3.ZERO, 0.03)
		kit.box(&"white", Vector3(0.03, 0.11, 0.46), Vector3(x * (length / 2.0 + 0.06), 0.45, 0.0), Vector3.ZERO, 0.005)


static func _saloon(kit: MeshKit) -> void:
	kit.side_profile(&"paint", [Vector2(-2.2, 0.32), Vector2(-2.22, 0.86), Vector2(-1.55, 0.95), Vector2(1.0, 0.93), Vector2(2.0, 0.78), Vector2(2.2, 0.6), Vector2(2.2, 0.32)], 1.76, 0.0, 0.07)
	kit.side_profile(&"glass", [Vector2(-1.72, 0.92), Vector2(-1.02, 1.4), Vector2(0.28, 1.4), Vector2(1.08, 0.92)], 1.5, 0.0, 0.14)
	kit.box(&"paint", Vector3(1.4, 0.06, 1.36), Vector3(-0.38, 1.42, 0.0), Vector3.ZERO, 0.03)
	for side: float in [-1.0, 1.0]:
		kit.box(&"paint", Vector3(0.09, 0.5, 0.05), Vector3(-0.35, 1.17, side * 0.74), Vector3(side * -0.1, 0.0, 0.0), 0.01)
	_running_gear(kit, 4.42, 1.76, 1.36, 1.32)


static func _hatchback(kit: MeshKit) -> void:
	kit.side_profile(&"paint", [Vector2(-1.75, 0.32), Vector2(-1.82, 0.9), Vector2(-1.7, 0.98), Vector2(0.85, 0.96), Vector2(1.62, 0.8), Vector2(1.8, 0.6), Vector2(1.8, 0.32)], 1.66, 0.0, 0.08)
	kit.side_profile(&"glass", [Vector2(-1.72, 0.95), Vector2(-1.42, 1.5), Vector2(0.2, 1.52), Vector2(0.92, 0.95)], 1.46, 0.0, 0.14)
	kit.box(&"paint", Vector3(1.62, 0.06, 1.34), Vector3(-0.6, 1.53, 0.0), Vector3.ZERO, 0.03)
	for side: float in [-1.0, 1.0]:
		for x: float in [-0.35, -1.3]:
			kit.box(&"paint", Vector3(0.12, 0.56, 0.05), Vector3(x, 1.22, side * 0.72), Vector3(side * -0.1, 0.0, 0.0), 0.01)
	_running_gear(kit, 3.62, 1.66, 1.14, 1.12, 0.31)


static func _van(kit: MeshKit) -> void:
	kit.side_profile(&"paint", [Vector2(-2.4, 0.34), Vector2(-2.42, 2.0), Vector2(-2.3, 2.1), Vector2(1.1, 2.1), Vector2(1.72, 1.24), Vector2(2.36, 1.05), Vector2(2.45, 0.8), Vector2(2.45, 0.34)], 1.94, 0.0, 0.08)
	kit.box(&"glass", Vector3(0.98, 0.05, 1.6), Vector3(1.42, 1.7, 0.0), Vector3(0.0, 0.0, -0.943), 0.01)
	for side: float in [-1.0, 1.0]:
		kit.box(&"glass", Vector3(0.72, 0.5, 0.04), Vector3(0.75, 1.62, side * 0.965), Vector3.ZERO, 0.01)
		kit.box(&"white", Vector3(2.2, 0.34, 0.03), Vector3(-1.05, 1.3, side * 0.97), Vector3.ZERO, 0.005)
	kit.box(&"glass", Vector3(0.04, 0.5, 1.3), Vector3(-2.42, 1.62, 0.0), Vector3.ZERO, 0.01)
	# Leiter auf dem Dach
	for side: float in [-0.25, 0.25]:
		kit.box(&"grey", Vector3(2.6, 0.06, 0.05), Vector3(-0.7, 2.2, side), Vector3.ZERO, 0.01)
	for i in 6:
		kit.box(&"grey", Vector3(0.05, 0.04, 0.5), Vector3(-1.8 + i * 0.44, 2.2, 0.0), Vector3.ZERO, 0.01)
	_running_gear(kit, 4.88, 1.94, 1.62, 1.5, 0.36)


static func _pickup(kit: MeshKit) -> void:
	kit.side_profile(&"paint", [Vector2(-0.35, 0.45), Vector2(-0.35, 1.08), Vector2(1.25, 1.06), Vector2(2.35, 0.98), Vector2(2.45, 0.8), Vector2(2.45, 0.45)], 1.86, 0.0, 0.07)
	kit.side_profile(&"glass", [Vector2(-0.33, 1.05), Vector2(-0.25, 1.68), Vector2(0.7, 1.68), Vector2(1.3, 1.05)], 1.6, 0.0, 0.12)
	kit.box(&"paint", Vector3(1.02, 0.07, 1.5), Vector3(0.22, 1.7, 0.0), Vector3.ZERO, 0.03)
	# Ladefläche mit Kisten
	kit.box(&"black", Vector3(2.1, 0.12, 1.7), Vector3(-1.4, 0.62, 0.0))
	for side: float in [-1.0, 1.0]:
		kit.box(&"paint", Vector3(2.12, 0.5, 0.08), Vector3(-1.4, 0.82, side * 0.88), Vector3.ZERO, 0.02)
	kit.box(&"paint", Vector3(0.08, 0.5, 1.8), Vector3(-2.44, 0.82, 0.0), Vector3.ZERO, 0.02)
	kit.box(&"wood", Vector3(0.7, 0.55, 0.7), Vector3(-1.0, 0.95, -0.35))
	kit.box(&"wood", Vector3(0.6, 0.45, 0.6), Vector3(-1.75, 0.9, 0.3), Vector3(0.0, 0.4, 0.0))
	_running_gear(kit, 4.9, 1.86, 1.6, 1.55, 0.4)


## Toilettenhäuschen von der Baustelle, in der Tür ein Herz
static func _toilet(kit: MeshKit) -> void:
	kit.box(&"grey", Vector3(1.3, 0.14, 1.3), Vector3.UP * 0.07)
	kit.box(&"blue", Vector3(1.16, 2.1, 1.16), Vector3.UP * 1.18, Vector3.ZERO, 0.05)
	kit.loft(&"white", [[PackedVector2Array([Vector2(-0.64, 0.64), Vector2(0.64, 0.64)]), 2.2], [PackedVector2Array([Vector2(-0.6, 0.6), Vector2(0.6, 0.6)]), 2.34], [PackedVector2Array([Vector2(-0.35, 0.35), Vector2(0.35, 0.35)]), 2.52]])
	kit.box(&"white", Vector3(0.03, 1.86, 0.86), Vector3(0.59, 1.14, 0.0), Vector3.ZERO, 0.01)
	kit.box(&"blue", Vector3(0.05, 1.78, 0.78), Vector3(0.59, 1.14, 0.0), Vector3.ZERO, 0.01)
	kit.box(&"black", Vector3(0.06, 0.12, 0.05), Vector3(0.62, 1.1, 0.3), Vector3.ZERO, 0.01)
	for side: float in [-1.0, 1.0]:
		kit.box(&"white", Vector3(0.05, 0.2, 0.11), Vector3(0.6, 1.62, side * 0.05), Vector3(side * 0.7, 0.0, 0.0), 0.02)
		for i in 3:
			kit.box(&"grey", Vector3(0.7, 0.05, 0.03), Vector3(0.0, 1.8 + i * 0.1, side * 0.59), Vector3.ZERO, 0.005)
	kit.tube(&"grey", 0.06, 0.5, Vector3(-0.42, 2.6, 0.42), Vector3.UP, -1.0, 8)


static func _hydrant(kit: MeshKit) -> void:
	kit.tube(&"red", 0.24, 0.1, Vector3.UP * 0.05, Vector3.UP, -1.0, 12)
	kit.tube(&"red", 0.17, 0.85, Vector3.UP * 0.5, Vector3.UP, -1.0, 12)
	kit.ball(&"red", Vector3(0.21, 0.19, 0.21), Vector3.UP * 0.95, 12)
	kit.tube(&"white", 0.05, 0.14, Vector3.UP * 1.17, Vector3.UP, -1.0, 6)
	for side: float in [-1.0, 1.0]:
		kit.tube(&"white", 0.1, 0.2, Vector3(0.0, 0.68, side * 0.24), Vector3.BACK, -1.0, 8)
	kit.tube(&"white", 0.13, 0.18, Vector3(0.23, 0.6, 0.0), Vector3.RIGHT, -1.0, 8)


## Rundballen, rollt entlang x
static func _bale(kit: MeshKit) -> void:
	kit.tube(&"straw", 0.78, 1.3, Vector3.UP * 0.78, Vector3.BACK, -1.0, 18)
	for z: float in [-0.4, 0.0, 0.4]:
		kit.tube(&"dark_straw", 0.79, 0.03, Vector3(0.0, 0.78, z), Vector3.BACK, -1.0, 18)
	for side: float in [-1.0, 1.0]:
		kit.tube(&"dark_straw", 0.62, 0.02, Vector3(0.0, 0.78, side * 0.65), Vector3.BACK, -1.0, 16)
		kit.tube(&"straw", 0.44, 0.04, Vector3(0.0, 0.78, side * 0.65), Vector3.BACK, -1.0, 14)
		kit.tube(&"dark_straw", 0.24, 0.06, Vector3(0.0, 0.78, side * 0.65), Vector3.BACK, -1.0, 12)


static func _pole(kit: MeshKit) -> void:
	kit.tube(&"dark_wood", 0.17, 9.4, Vector3.UP * 4.2, Vector3.UP, 0.12, 9)
	kit.box(&"wood", Vector3(0.16, 0.2, 2.6), Vector3(0.0, 8.2, 0.0))
	for side: float in [-1.0, 1.0]:
		kit.pipe(&"wood", 0.04, [Vector3(0.0, 7.4, 0.0), Vector3(0.0, 8.15, side * 0.9)], 5)
	for wire in WIRES:
		kit.tube(&"white", 0.075, 0.2, wire + Vector3.DOWN * 0.1, Vector3.UP, 0.05, 7)
	kit.tube(&"grey", 0.24, 0.62, Vector3(0.32, 6.9, 0.0), Vector3.UP, -1.0, 10)
	kit.box(&"yellow", Vector3(0.03, 0.26, 0.24), Vector3(0.17, 1.9, 0.0), Vector3.ZERO, 0.005)


static func _snow_body(kit: MeshKit) -> void:
	kit.ball(&"snow", Vector3(0.68, 0.58, 0.68), Vector3.UP * 0.48, 14)
	kit.ball(&"snow", Vector3(0.48, 0.44, 0.48), Vector3.UP * 1.22, 14)
	for i in 3:
		kit.ball(&"black", Vector3.ONE * 0.05, Vector3(0.455 - absf(i - 1) * 0.03, 1.06 + i * 0.16, 0.0), 6)
	for side: float in [-1.0, 1.0]:
		var hand := Vector3(0.12, 1.72, side * 1.02)
		kit.pipe(&"dark_wood", 0.025, [Vector3(0.0, 1.3, side * 0.42), Vector3(0.05, 1.45, side * 0.75), hand], 5)
		for finger: float in [-0.14, 0.14]:
			kit.pipe(&"dark_wood", 0.016, [Vector3(0.07, 1.55, side * 0.87), hand + Vector3(finger, 0.02, side * 0.04)], 4)


## Mit Hut, Möhre und Schal
static func _snow_head(kit: MeshKit) -> void:
	kit.ball(&"snow", Vector3.ONE * 0.33, Vector3.UP * 0.28, 14)
	kit.tube(&"orange", 0.055, 0.42, Vector3(0.5, 0.28, 0.0), Vector3.RIGHT, 0.008, 7)
	for side: float in [-1.0, 1.0]:
		kit.ball(&"black", Vector3.ONE * 0.045, Vector3(0.29, 0.38, side * 0.12), 6)
	for i in 5:
		var turn := (i - 2) * 0.32
		kit.ball(&"black", Vector3.ONE * 0.025, Vector3(cos(turn) * 0.31, 0.15 + absf(i - 2) * 0.025, sin(turn) * 0.31), 5)
	kit.tube(&"black", 0.4, 0.05, Vector3(-0.03, 0.55, 0.0), Vector3(-0.12, 1.0, 0.05), -1.0, 14)
	kit.tube(&"black", 0.24, 0.42, Vector3(-0.055, 0.76, 0.01), Vector3(-0.12, 1.0, 0.05), 0.26, 14)
	kit.tube(&"red", 0.248, 0.08, Vector3(-0.04, 0.62, 0.0), Vector3(-0.12, 1.0, 0.05), -1.0, 14)
	kit.tube(&"red", 0.3, 0.13, Vector3.UP * 0.0, Vector3.UP, -1.0, 12)
	kit.box(&"red", Vector3(0.07, 0.5, 0.15), Vector3(0.33, -0.24, 0.16), Vector3(0.0, -0.4, 0.12), 0.02)


## Marktstand mit Sonnendach, voll mit Melonen oder leer
static func _melon_stand(kit: MeshKit, full: bool) -> void:
	kit.box(&"wood", Vector3(1.3, 0.1, 3.2), Vector3(0.0, 0.85, 0.0), Vector3(0.0, 0.0, -0.16))
	for x: float in [-0.6, 0.6]:
		for z: float in [-1.5, 1.5]:
			var top := 2.55 - x * 0.3
			kit.box(&"dark_wood", Vector3(0.08, top, 0.08), Vector3(x, top / 2.0, z), Vector3.ZERO, 0.01)
	for i in 8:
		kit.box(&"green" if i % 2 == 0 else &"white", Vector3(1.9, 0.04, 0.43), Vector3(0.1, 2.5, -1.5 + i * 0.43), Vector3(0.0, 0.0, -0.3), 0.01)
	if full:
		for i in 24:
			var layer := 0 if i < 18 else 1
			var column := i % 6 if layer == 0 else i - 18
			@warning_ignore("integer_division")
			var row := i / 6 if layer == 0 else 0
			kit.ball(&"green", Vector3(0.22, 0.2, 0.24), Vector3(0.38 - row * 0.4 - layer * 0.18, 1.04 + row * 0.07 + layer * 0.28, -1.25 + column * 0.5 - layer * 0.05), 8)
		# Eine ist schon angeschnitten.
		kit.tube(&"flesh", 0.21, 0.02, Vector3(0.7, 0.98, 1.32), Vector3(1.0, 0.7, 0.0), -1.0, 12)


static func _scarecrow(kit: MeshKit) -> void:
	kit.tube(&"wood", 0.05, 2.1, Vector3.UP * 1.0, Vector3.UP, -1.0, 6)
	kit.tube(&"wood", 0.04, 1.7, Vector3.UP * 1.5, Vector3.BACK, -1.0, 6)
	kit.box(&"paint", Vector3(0.3, 0.72, 0.5), Vector3.UP * 1.28, Vector3.ZERO, 0.08)
	kit.box(&"blue", Vector3(0.26, 0.55, 0.44), Vector3.UP * 0.72, Vector3.ZERO, 0.08)
	for side: float in [-1.0, 1.0]:
		kit.box(&"paint", Vector3(0.18, 0.2, 0.52), Vector3(0.0, 1.5, side * 0.46), Vector3(side * 0.06, 0.0, 0.0), 0.05)
		kit.tube(&"straw", 0.03, 0.22, Vector3(0.0, 1.5, side * 0.8), Vector3.BACK * side, 0.11, 6)
		kit.ball(&"black", Vector3.ONE * 0.03, Vector3(0.2, 1.98, side * 0.08), 5)
	kit.tube(&"straw", 0.05, 0.24, Vector3.UP * 0.38, Vector3.DOWN, 0.2, 7)
	kit.ball(&"cloth", Vector3(0.2, 0.23, 0.2), Vector3.UP * 1.94, 10)
	kit.tube(&"straw", 0.42, 0.03, Vector3.UP * 2.1, Vector3(0.1, 1.0, 0.1), 0.38, 14)
	kit.tube(&"straw", 0.21, 0.2, Vector3(0.01, 2.2, 0.01), Vector3(0.1, 1.0, 0.1), 0.14, 10)


static func _barrel(kit: MeshKit) -> void:
	kit.tube(&"paint", 0.32, 0.94, Vector3.UP * 0.47, Vector3.UP, -1.0, 16)
	for y: float in [0.03, 0.32, 0.62, 0.91]:
		kit.tube(&"paint", 0.335, 0.05, Vector3.UP * y, Vector3.UP, -1.0, 16)
	kit.tube(&"black", 0.28, 0.02, Vector3.UP * 0.945, Vector3.UP, -1.0, 14)
	kit.tube(&"grey", 0.05, 0.04, Vector3(0.18, 0.95, 0.0), Vector3.UP, -1.0, 6)


# In der Stadt

static func _lantern(kit: MeshKit) -> void:
	kit.tube(&"grey", 0.16, 0.5, Vector3.UP * 0.25, Vector3.UP, 0.12, 8)
	kit.tube(&"grey", 0.085, 6.2, Vector3.UP * 3.3, Vector3.UP, 0.055, 8)
	kit.pipe(&"grey", 0.045, [Vector3(0.0, 6.2, 0.0), Vector3(0.3, 6.75, 0.0), Vector3(1.3, 6.9, 0.0)], 6)
	kit.box(&"grey", Vector3(0.8, 0.12, 0.3), Vector3(1.5, 6.93, 0.0), Vector3.ZERO, 0.03)
	kit.box(&"white", Vector3(0.6, 0.05, 0.22), Vector3(1.5, 6.85, 0.0), Vector3.ZERO, 0.01)


## Ampel, nachts und bei Störung blinkt sie gelb.
static func _signal(kit: MeshKit) -> void:
	kit.tube(&"grey", 0.075, 3.4, Vector3.UP * 1.7, Vector3.UP, -1.0, 8)
	kit.box(&"black", Vector3(0.24, 1.05, 0.36), Vector3(0.0, 3.4, 0.0), Vector3.ZERO, 0.03)
	kit.box(&"white", Vector3(0.04, 1.2, 0.52), Vector3(-0.12, 3.4, 0.0), Vector3.ZERO, 0.02)
	for i in 3:
		kit.tube([&"green", &"lamp", &"red"][i], 0.115, 0.06, Vector3(0.13, 3.08 + i * 0.32, 0.0), Vector3.RIGHT, -1.0, 12)
		kit.box(&"black", Vector3(0.2, 0.03, 0.27), Vector3(0.22, 3.21 + i * 0.32, 0.0), Vector3(0.0, 0.0, -0.15), 0.005)


## Gartenzwerg, etwas größer als im Laden, damit man ihn von oben sieht.
static func _gnome(kit: MeshKit) -> void:
	for side: float in [-1.0, 1.0]:
		kit.ball(&"black", Vector3(0.17, 0.09, 0.1), Vector3(0.07, 0.09, side * 0.12), 8)
		kit.tube(&"blue", 0.1, 0.3, Vector3(0.0, 0.26, side * 0.1), Vector3.UP, -1.0, 8)
		kit.pipe(&"green", 0.075, [Vector3(0.0, 0.78, side * 0.2), Vector3(0.1, 0.58, side * 0.34), Vector3(0.26, 0.6, side * 0.2)], 6)
	kit.ball(&"green", Vector3(0.24, 0.28, 0.26), Vector3(0.0, 0.6, 0.0), 12)
	kit.tube(&"black", 0.262, 0.06, Vector3(0.0, 0.5, 0.0), Vector3.UP, -1.0, 12)
	kit.ball(&"skin", Vector3(0.17, 0.18, 0.17), Vector3(0.02, 0.98, 0.0), 12)
	kit.ball(&"skin", Vector3(0.05, 0.045, 0.045), Vector3(0.2, 0.98, 0.0), 8)
	kit.ball(&"white", Vector3(0.13, 0.24, 0.17), Vector3(0.1, 0.8, 0.0), 10)
	kit.tube(&"red", 0.21, 0.55, Vector3(-0.03, 1.33, 0.0), Vector3(-0.12, 1.0, 0.0), 0.01, 12)
	# Schaufel
	kit.tube(&"wood", 0.025, 0.95, Vector3(0.3, 0.55, 0.24), Vector3.UP, -1.0, 6)
	kit.box(&"grey", Vector3(0.03, 0.22, 0.18), Vector3(0.3, 0.13, 0.24), Vector3.ZERO, 0.01)


static func _trolley(kit: MeshKit) -> void:
	for side: float in [-1.0, 1.0]:
		for i in 4:
			kit.pipe(&"grey", 0.014, [Vector3(-0.42, 0.55 + i * 0.13, side * 0.26), Vector3(0.45 + i * 0.03, 0.55 + i * 0.13, side * 0.22)], 4)
		for i in 7:
			kit.box(&"grey", Vector3(0.014, 0.42, 0.014), Vector3(-0.42 + i * 0.145, 0.75, side * 0.24))
		for x: float in [-0.36, 0.4]:
			kit.tube(&"black", 0.07, 0.05, Vector3(x, 0.07, side * 0.2), Vector3.BACK, -1.0, 8)
			kit.pipe(&"grey", 0.018, [Vector3(x, 0.1, side * 0.2), Vector3(x * 0.8, 0.53, side * 0.22)], 4)
	for x: float in [-0.42, 0.5]:
		for i in 4:
			kit.box(&"grey", Vector3(0.014, 0.014, 0.5), Vector3(x, 0.55 + i * 0.13, 0.0))
	kit.box(&"grey", Vector3(0.9, 0.015, 0.46), Vector3(0.02, 0.54, 0.0))
	kit.tube(&"red", 0.028, 0.56, Vector3(-0.52, 1.02, 0.0), Vector3.BACK, -1.0, 8)
	# Einkauf
	kit.box(&"yellow", Vector3(0.22, 0.32, 0.12), Vector3(0.2, 0.72, 0.06), Vector3(0.1, 0.4, 0.0), 0.01)
	kit.box(&"blue", Vector3(0.26, 0.2, 0.2), Vector3(-0.15, 0.66, -0.06), Vector3(0.0, 0.2, 0.0), 0.01)
	kit.tube(&"white", 0.06, 0.4, Vector3(-0.05, 0.86, 0.1), Vector3(1.0, 0.2, 0.1), -1.0, 8)


## Höhe der Schienen über dem Boden
const RAIL := 0.42


## Drehgestelle, Rahmen und Puffer. `spread` ist der Abstand der Drehgestelle von der Mitte, `length` die
## Länge des Rahmens.
static func _bogies(kit: MeshKit, spread := 3.4, length := 10.4) -> void:
	for x: float in [-spread, spread]:
		for axle: float in [-0.9, 0.9]:
			for side: float in [-0.76, 0.76]:
				kit.tube(&"black", 0.44, 0.12, Vector3(x + axle, RAIL + 0.44, side), Vector3.BACK, -1.0, 14)
				kit.tube(&"rust", 0.2, 0.16, Vector3(x + axle, RAIL + 0.44, side), Vector3.BACK, -1.0, 8)
		for side: float in [-0.95, 0.95]:
			kit.box(&"black", Vector3(2.6, 0.26, 0.12), Vector3(x, RAIL + 0.52, side), Vector3.ZERO, 0.02)
	kit.box(&"black", Vector3(length, 0.28, 2.3), Vector3(0.0, RAIL + 1.05, 0.0), Vector3.ZERO, 0.03)
	for end: float in [-1.0, 1.0]:
		for side: float in [-0.85, 0.85]:
			kit.tube(&"black", 0.1, 0.4, Vector3(end * (length / 2.0 + 0.15), RAIL + 1.05, side), Vector3.RIGHT, -1.0, 8)
			kit.tube(&"grey", 0.22, 0.06, Vector3(end * (length / 2.0 + 0.36), RAIL + 1.05, side), Vector3.RIGHT, -1.0, 12)


## Gedeckter Güterwagen
static func _wagon(kit: MeshKit) -> void:
	_bogies(kit)
	kit.box(&"paint", Vector3(10.2, 2.5, 2.7), Vector3(0.0, RAIL + 2.4, 0.0), Vector3.ZERO, 0.04)
	kit.box(&"grey", Vector3(10.4, 0.1, 2.8), Vector3(0.0, RAIL + 3.67, 0.0), Vector3.ZERO, 0.03)
	kit.box(&"grey", Vector3(10.3, 0.2, 1.7), Vector3(0.0, RAIL + 3.78, 0.0), Vector3.ZERO, 0.08)
	for side: float in [-1.0, 1.0]:
		for i in 13:
			if absi(i - 6) > 1:
				kit.box(&"paint", Vector3(0.1, 2.4, 0.08), Vector3((i - 6) * 0.83, RAIL + 2.4, side * 1.38), Vector3.ZERO, 0.01)
		kit.box(&"paint", Vector3(2.5, 2.3, 0.1), Vector3(0.0, RAIL + 2.35, side * 1.41), Vector3.ZERO, 0.02)
		kit.box(&"black", Vector3(5.0, 0.07, 0.1), Vector3(1.2, RAIL + 3.55, side * 1.42), Vector3.ZERO, 0.01)
		kit.box(&"white", Vector3(1.3, 0.5, 0.02), Vector3(-3.3, RAIL + 1.8, side * 1.44), Vector3.ZERO, 0.004)


static func _tanker(kit: MeshKit) -> void:
	_bogies(kit)
	kit.tube(&"paint", 1.3, 9.2, Vector3(0.0, RAIL + 2.55, 0.0), Vector3.RIGHT, -1.0, 20)
	for end: float in [-1.0, 1.0]:
		kit.ball(&"paint", Vector3(0.5, 1.28, 1.28), Vector3(end * 4.6, RAIL + 2.55, 0.0), 16)
	for x: float in [-3.2, 0.0, 3.2]:
		kit.tube(&"black", 1.32, 0.12, Vector3(x, RAIL + 2.55, 0.0), Vector3.RIGHT, -1.0, 20)
	kit.tube(&"orange", 1.31, 0.4, Vector3(1.6, RAIL + 2.55, 0.0), Vector3.RIGHT, -1.0, 20)
	kit.tube(&"grey", 0.4, 0.4, Vector3(0.0, RAIL + 3.95, 0.0), Vector3.UP, -1.0, 12)
	kit.box(&"grey", Vector3(5.6, 0.06, 0.6), Vector3(0.0, RAIL + 3.88, 0.0), Vector3.ZERO, 0.01)
	for side: float in [-0.2, 0.2]:
		kit.pipe(&"grey", 0.03, [Vector3(0.5 + side, RAIL + 3.9, 0.5), Vector3(0.5 + side, RAIL + 3.0, 1.4), Vector3(0.5 + side, RAIL + 1.0, 1.4)], 5)
	for i in 7:
		kit.box(&"grey", Vector3(0.4, 0.04, 0.04), Vector3(0.5, RAIL + 1.2 + i * 0.3, 1.42), Vector3.ZERO, 0.005)


## Dieselelektrische Lokomotive: langer Vorbau mit dem Motor, Führerhaus hinten
static func _locomotive(kit: MeshKit) -> void:
	_bogies(kit, 4.4, 13.8)
	var deck := RAIL + 1.2
	kit.box(&"black", Vector3(14.0, 0.12, 2.9), Vector3(0.0, deck + 0.02, 0.0), Vector3.ZERO, 0.02)
	kit.box(&"paint", Vector3(8.6, 2.1, 1.9), Vector3(2.0, deck + 1.1, 0.0), Vector3.ZERO, 0.12)
	kit.box(&"paint", Vector3(2.4, 1.7, 1.9), Vector3(-5.5, deck + 0.9, 0.0), Vector3.ZERO, 0.12)
	kit.box(&"white", Vector3(8.64, 0.28, 1.94), Vector3(2.0, deck + 0.95, 0.0), Vector3.ZERO, 0.02)
	kit.box(&"white", Vector3(2.44, 0.28, 1.94), Vector3(-5.5, deck + 0.95, 0.0), Vector3.ZERO, 0.02)
	# Führerhaus mit Fenstern ringsum
	kit.box(&"paint", Vector3(2.1, 2.9, 2.8), Vector3(-3.3, deck + 1.5, 0.0), Vector3.ZERO, 0.06)
	kit.box(&"grey", Vector3(2.4, 0.14, 3.0), Vector3(-3.3, deck + 3.0, 0.0), Vector3.ZERO, 0.05)
	for side: float in [-1.0, 1.0]:
		kit.box(&"glass", Vector3(1.5, 0.75, 0.04), Vector3(-3.3, deck + 2.3, side * 1.41), Vector3.ZERO, 0.01)
		for z: float in [-0.85, 0.85]:
			kit.box(&"glass", Vector3(0.04, 0.65, 0.75), Vector3(-3.3 + side * 1.06, deck + 2.42, z), Vector3.ZERO, 0.01)
		# Lüftergitter und Klappen am Motorraum
		for i in 6:
			kit.box(&"black" if i < 2 else &"grey", Vector3(0.95, 1.1 if i < 2 else 0.9, 0.03), Vector3(5.6 - i * 1.25, deck + 1.55 if i < 2 else deck + 1.6, side * 0.965), Vector3.ZERO, 0.005)
		kit.box(&"black", Vector3(3.6, 0.7, 0.5), Vector3(0.0, RAIL + 0.62, side * 0.95), Vector3.ZERO, 0.06)
		# Umlauf mit Geländer
		for x: float in [6.8, 4.6, 2.4, 0.2, -2.0]:
			kit.tube(&"yellow", 0.025, 1.0, Vector3(x, deck + 0.55, side * 1.36), Vector3.UP, -1.0, 5)
		kit.pipe(&"yellow", 0.028, [Vector3(6.8, deck + 1.05, side * 1.36), Vector3(-2.2, deck + 1.05, side * 1.36)], 5)
		kit.pipe(&"yellow", 0.028, [Vector3(-4.5, deck + 1.05, side * 1.36), Vector3(-6.8, deck + 1.05, side * 1.36)], 5)
		for end: float in [-1.0, 1.0]:
			kit.tube(&"white", 0.16, 0.06, Vector3(6.32 if end > 0.0 else -6.72, deck + 1.35, side * 0.55), Vector3.RIGHT, -1.0, 10)
			kit.tube(&"red", 0.08, 0.06, Vector3(6.32 if end > 0.0 else -6.72, deck + 0.55, side * 0.75), Vector3.RIGHT, -1.0, 8)
	for x: float in [4.9, 3.5]:
		kit.tube(&"black", 0.62, 0.08, Vector3(x, deck + 2.18, 0.0), Vector3.UP, -1.0, 16)
	kit.tube(&"black", 0.18, 0.6, Vector3(1.6, deck + 2.4, 0.0), Vector3.UP, 0.2, 10)
	kit.tube(&"grey", 0.06, 0.5, Vector3(-3.0, deck + 3.2, 0.5), Vector3.RIGHT, 0.12, 8)


## Flachwagen, beladen mit einem Container und Kisten auf Paletten
static func _flat_car(kit: MeshKit, is_full: bool) -> void:
	_bogies(kit)
	var deck := RAIL + 1.25
	kit.box(&"dark_wood", Vector3(10.4, 0.12, 2.7), Vector3(0.0, deck, 0.0), Vector3.ZERO, 0.01)
	for side: float in [-1.0, 1.0]:
		kit.box(&"rust", Vector3(10.4, 0.26, 0.08), Vector3(0.0, deck - 0.1, side * 1.36), Vector3.ZERO, 0.01)
		for i in 6:
			kit.box(&"rust", Vector3(0.1, 0.7, 0.1), Vector3((i - 2.5) * 1.95, deck + 0.3, side * 1.36), Vector3.ZERO, 0.01)
	if not is_full:
		return
	kit.box(&"green", Vector3(6.06, 2.5, 2.44), Vector3(-2.0, deck + 1.33, 0.0), Vector3.ZERO, 0.03)
	for side: float in [-1.0, 1.0]:
		for i in 18:
			kit.box(&"green", Vector3(0.14, 2.2, 0.06), Vector3(-4.8 + i * 0.33, deck + 1.33, side * 1.23), Vector3.ZERO, 0.01)
	for i in 4:
		@warning_ignore("integer_division")
		var at := Vector3(2.1 + (i % 2) * 1.35, deck + 0.75, -0.65 + (i / 2) * 1.3)
		kit.box(&"wood", Vector3(1.15, 1.15, 1.1), at, Vector3(0.0, 0.04 * i, 0.0), 0.02)
		kit.box(&"dark_wood", Vector3(1.2, 0.1, 1.14), at, Vector3(0.0, 0.04 * i, 0.0), 0.01)


# Hafen und Industrie

## Container von zwanzig Fuß
static func _container(kit: MeshKit) -> void:
	kit.box(&"paint", Vector3(5.98, 2.46, 2.34), Vector3.UP * 1.31, Vector3.ZERO, 0.02)
	for i in 17:
		kit.box(&"paint", Vector3(0.18, 2.24, 2.42), Vector3((i - 8) * 0.345, 1.31, 0.0), Vector3.ZERO, 0.03)
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			kit.box(&"paint", Vector3(0.18, 2.59, 0.18), Vector3(x * 2.95, 1.3, z * 1.14), Vector3.ZERO, 0.01)
		kit.box(&"paint", Vector3(0.18, 0.18, 2.4), Vector3(x * 2.95, 2.5, 0.0), Vector3.ZERO, 0.01)
	for z: float in [-0.8, -0.3, 0.3, 0.8]:
		kit.tube(&"steel", 0.025, 2.3, Vector3(3.02, 1.3, z), Vector3.UP, -1.0, 5)
	kit.box(&"white", Vector3(0.02, 0.24, 0.5), Vector3(3.02, 2.1, 0.55), Vector3.ZERO, 0.002)


## Lastwagen mit Plane
static func _lorry(kit: MeshKit) -> void:
	for side: float in [-1.0, 1.0]:
		for x: float in [2.9, -1.3, -2.5]:
			kit.tube(&"black", 0.5, 0.34, Vector3(x, 0.5, side * 1.02), Vector3.BACK, -1.0, 14)
			kit.tube(&"grey", 0.27, 0.36, Vector3(x, 0.5, side * 1.02), Vector3.BACK, -1.0, 8)
		kit.box(&"white", Vector3(0.05, 0.2, 0.36), Vector3(4.13, 0.85, side * 0.85), Vector3.ZERO, 0.01)
		kit.box(&"lamp", Vector3(0.09, 0.12, 0.14), Vector3(4.1, 0.86, side * 1.16), Vector3.ZERO, 0.01)
		kit.box(&"lamp", Vector3(0.09, 0.12, 0.14), Vector3(-4.0, 0.9, side * 1.1), Vector3.ZERO, 0.01)
		kit.box(&"black", Vector3(0.12, 0.5, 0.24), Vector3(3.7, 2.1, side * 1.36), Vector3.ZERO, 0.02)
	kit.box(&"black", Vector3(7.8, 0.3, 1.0), Vector3(0.0, 0.75, 0.0), Vector3.ZERO, 0.02)
	kit.side_profile(&"paint", [Vector2(2.1, 0.6), Vector2(4.1, 0.6), Vector2(4.14, 1.5), Vector2(3.9, 2.75), Vector2(2.1, 2.85)], 2.3, 0.0, 0.06)
	kit.side_profile(&"glass", [Vector2(4.13, 1.6), Vector2(4.17, 1.6), Vector2(3.97, 2.5), Vector2(3.93, 2.5)], 2.0, 0.0, 0.01)
	kit.box(&"glass", Vector3(0.9, 0.75, 2.34), Vector3(3.2, 2.05, 0.0), Vector3.ZERO, 0.02)
	kit.box(&"grey", Vector3(5.9, 0.2, 2.4), Vector3(-1.05, 1.05, 0.0), Vector3.ZERO, 0.02)
	kit.box(&"cloth", Vector3(5.8, 2.1, 2.36), Vector3(-1.05, 2.2, 0.0), Vector3.ZERO, 0.12)
	for i in 5:
		kit.box(&"grey", Vector3(0.05, 2.0, 2.42), Vector3(-3.6 + i * 1.28, 2.15, 0.0), Vector3.ZERO, 0.01)


## Kabeltrommel, rollt entlang x
static func _cable_drum(kit: MeshKit) -> void:
	for side: float in [-1.0, 1.0]:
		kit.tube(&"wood", 0.95, 0.08, Vector3(0.0, 0.95, side * 0.52), Vector3.BACK, -1.0, 20)
		kit.tube(&"dark_wood", 0.14, 0.1, Vector3(0.0, 0.95, side * 0.53), Vector3.BACK, -1.0, 8)
		for i in 4:
			kit.box(&"dark_wood", Vector3(0.1, 1.7, 0.03), Vector3(0.0, 0.95, side * 0.575), Vector3(0.0, 0.0, i * PI / 4.0), 0.005)
	for i in 6:
		kit.tube(&"black", 0.66, 0.15, Vector3(0.0, 0.95, (i - 2.5) * 0.165), Vector3.BACK, -1.0, 16)


# Gebirge

static func _bench(kit: MeshKit) -> void:
	for x: float in [-0.75, 0.75]:
		kit.box(&"grey", Vector3(0.08, 0.44, 0.5), Vector3(x, 0.22, 0.0), Vector3.ZERO, 0.01)
		kit.box(&"grey", Vector3(0.07, 0.6, 0.07), Vector3(x, 0.68, -0.26), Vector3(-0.2, 0.0, 0.0), 0.01)
	for i in 3:
		kit.box(&"wood", Vector3(1.9, 0.05, 0.14), Vector3(0.0, 0.46, -0.16 + i * 0.17), Vector3.ZERO, 0.01)
	for i in 2:
		kit.box(&"wood", Vector3(1.9, 0.14, 0.05), Vector3(0.0, 0.7 + i * 0.2, -0.27 - i * 0.04), Vector3(-0.2, 0.0, 0.0), 0.01)


## Wegweiser für Wanderer. Es steht nichts darauf.
static func _signpost(kit: MeshKit) -> void:
	kit.tube(&"grey", 0.05, 2.7, Vector3.UP * 1.35, Vector3.UP, -1.0, 7)
	for i in 4:
		var way := 1.0 if i % 2 else -1.0
		kit.place(Transform3D(Basis(Vector3.UP, i * 0.55 - 0.7), Vector3(0.0, 2.5 - i * 0.24, 0.0)))
		kit.box(&"yellow", Vector3(0.8, 0.19, 0.03), Vector3(way * 0.42, 0.0, 0.05), Vector3.ZERO, 0.005)
		kit.box(&"yellow", Vector3(0.14, 0.14, 0.03), Vector3(way * 0.82, 0.0, 0.05), Vector3(0.0, 0.0, PI / 4.0), 0.005)
		kit.box(&"black", Vector3(0.5, 0.03, 0.01), Vector3(way * 0.38, 0.03, 0.07), Vector3.ZERO, 0.001)
		kit.box(&"red", Vector3(0.09, 0.11, 0.01), Vector3(way * 0.76, 0.0, 0.07), Vector3.ZERO, 0.001)
	kit.place()


const TRUNKS: Array[Vector3] = [
	Vector3(0, 0, -0.62), Vector3(0, 0, 0.0), Vector3(0, 0, 0.62), Vector3(0, 0.52, -0.31), Vector3(0, 0.52, 0.31), Vector3(0, 1.04, 0.0),
]


static func _log_pile(kit: MeshKit) -> void:
	for spot in TRUNKS:
		_trunk(kit, spot)
	for x: float in [-1.5, 1.5]:
		for side: float in [-1.0, 1.0]:
			kit.box(&"wood", Vector3(0.1, 1.0, 0.1), Vector3(x, 0.45, side * 0.99), Vector3(side * 0.12, 0.0, 0.0), 0.01)


static func _trunk(kit: MeshKit, at: Vector3) -> void:
	kit.tube(&"dark_wood", 0.31, 4.4, at + Vector3(at.y * 0.3 - at.z * 0.3, 0.31, 0.0), Vector3.RIGHT, 0.28, 10)
	kit.tube(&"straw", 0.25, 4.44, at + Vector3(at.y * 0.3 - at.z * 0.3, 0.31, 0.0), Vector3.RIGHT, 0.22, 10)


# Vorstadt und Strand

static func _bin(kit: MeshKit) -> void:
	kit.loft(&"black", [[PackedVector2Array([Vector2(-0.26, 0.24), Vector2(0.26, 0.24)]), 0.08], [PackedVector2Array([Vector2(-0.34, 0.3), Vector2(0.32, 0.3)]), 0.98]])
	kit.box(&"paint", Vector3(0.74, 0.09, 0.64), Vector3(0.0, 1.03, 0.0), Vector3(0.0, 0.0, -0.06), 0.03)
	for side: float in [-1.0, 1.0]:
		kit.tube(&"black", 0.12, 0.06, Vector3(-0.28, 0.12, side * 0.27), Vector3.BACK, -1.0, 10)
	kit.tube(&"black", 0.025, 0.5, Vector3(-0.42, 0.98, 0.0), Vector3.BACK, -1.0, 5)


## Schaukel und Rutsche
static func _playground(kit: MeshKit) -> void:
	for z: float in [-1.7, 1.7]:
		for lean: float in [-1.0, 1.0]:
			kit.pipe(&"red", 0.06, [Vector3(-1.4 + lean * 0.9, 0.0, z), Vector3(-1.4, 2.4, z)], 6)
	kit.pipe(&"red", 0.06, [Vector3(-1.4, 2.4, -1.8), Vector3(-1.4, 2.4, 1.8)], 6)
	for z: float in [-0.75, 0.75]:
		for side: float in [-0.24, 0.24]:
			kit.pipe(&"grey", 0.015, [Vector3(-1.4, 2.4, z + side), Vector3(-1.25 + z * 0.2, 0.55, z + side)], 4)
		kit.box(&"black", Vector3(0.24, 0.05, 0.56), Vector3(-1.25 + z * 0.2, 0.53, z), Vector3.ZERO, 0.01)
	for side: float in [-1.0, 1.0]:
		for x: float in [0.6, 1.2]:
			kit.tube(&"blue", 0.05, 2.5, Vector3(x, 1.25, side * 0.4), Vector3.UP, -1.0, 6)
		kit.box(&"yellow", Vector3(2.7, 0.18, 0.05), Vector3(2.4, 0.95, side * 0.36), Vector3(0.0, 0.0, -0.62), 0.01)
	kit.box(&"wood", Vector3(0.8, 0.08, 0.9), Vector3(0.9, 1.68, 0.0), Vector3.ZERO, 0.01)
	kit.box(&"yellow", Vector3(2.7, 0.05, 0.7), Vector3(2.4, 0.86, 0.0), Vector3(0.0, 0.0, -0.62), 0.01)
	kit.loft(&"red", [[PackedVector2Array([Vector2(0.4, 0.6), Vector2(1.4, 0.6)]), 2.5], [PackedVector2Array([Vector2(0.86, 0.6), Vector2(0.94, 0.6)]), 3.0]])
	for i in 5:
		kit.box(&"grey", Vector3(0.05, 0.05, 0.8), Vector3(0.45 - (4 - i) * 0.07, 0.3 + i * 0.32, 0.0), Vector3.ZERO, 0.01)


static func _trampoline(kit: MeshKit) -> void:
	kit.tube(&"blue", 1.65, 0.1, Vector3.UP * 0.72, Vector3.UP, -1.0, 22)
	kit.tube(&"black", 1.36, 0.06, Vector3.UP * 0.76, Vector3.UP, -1.0, 22)
	for i in 6:
		var turn := i * TAU / 6.0
		var out := Vector3(cos(turn), 0.0, sin(turn)) * 1.6
		kit.tube(&"grey", 0.04, 0.72, out + Vector3.UP * 0.36, Vector3.UP, -1.0, 5)
		kit.tube(&"blue", 0.045, 1.7, out + Vector3.UP * 1.6, Vector3.UP, -1.0, 5)
		var next := Vector3(cos(turn + TAU / 6.0), 0.0, sin(turn + TAU / 6.0)) * 1.6
		for y: float in [1.5, 2.0, 2.4]:
			kit.pipe(&"black", 0.014, [out + Vector3.UP * y, next + Vector3.UP * y], 3)


static func _pool(kit: MeshKit) -> void:
	kit.tube(&"blue", 1.85, 0.8, Vector3.UP * 0.4, Vector3.UP, -1.0, 24)
	kit.tube(&"white", 1.92, 0.12, Vector3.UP * 0.8, Vector3.UP, -1.0, 24)
	kit.tube(&"water", 1.7, 0.05, Vector3.UP * 0.86, Vector3.UP, -1.0, 24)
	kit.tube(&"yellow", 0.4, 0.14, Vector3(0.5, 0.92, 0.4), Vector3.UP, -1.0, 14)
	kit.tube(&"water", 0.2, 0.16, Vector3(0.5, 0.92, 0.4), Vector3.UP, -1.0, 10)
	for side: float in [-0.2, 0.2]:
		kit.pipe(&"grey", 0.03, [Vector3(-2.2, 0.0, side), Vector3(-1.9, 1.3, side), Vector3(-1.6, 1.3, side), Vector3(-1.5, 0.6, side)], 5)


static func _barbecue(kit: MeshKit) -> void:
	for i in 3:
		var turn := i * TAU / 3.0
		kit.pipe(&"grey", 0.02, [Vector3(cos(turn) * 0.36, 0.0, sin(turn) * 0.36), Vector3(cos(turn) * 0.16, 0.62, sin(turn) * 0.16)], 4)
	kit.ball(&"red", Vector3(0.36, 0.26, 0.36), Vector3.UP * 0.74, 12)
	kit.tube(&"steel", 0.35, 0.02, Vector3.UP * 0.8, Vector3.UP, -1.0, 14)
	for i in 4:
		kit.tube(&"rust", 0.035, 0.22, Vector3(-0.12 + i * 0.09, 0.84, 0.03 * i - 0.05), Vector3.BACK, -1.0, 6)


## Strandkorb
static func _beach_chair(kit: MeshKit) -> void:
	kit.box(&"wicker", Vector3(0.95, 0.5, 1.3), Vector3(0.05, 0.25, 0.0), Vector3.ZERO, 0.04)
	kit.side_profile(&"wicker", [Vector2(-0.45, 0.3), Vector2(-0.2, 0.3), Vector2(-0.3, 1.5), Vector2(0.42, 1.62), Vector2(0.4, 1.74), Vector2(-0.45, 1.66)], 1.3, 0.0, 0.03)
	for side: float in [-1.0, 1.0]:
		kit.side_profile(&"wicker", [Vector2(-0.44, 0.3), Vector2(0.44, 0.3), Vector2(0.4, 0.8), Vector2(0.1, 0.95), Vector2(0.4, 1.7), Vector2(-0.44, 1.64)], 0.06, side * 0.63, 0.01)
	for i in 6:
		var paint: StringName = &"paint" if i % 2 else &"white"
		kit.box(paint, Vector3(0.7, 0.1, 0.19), Vector3(0.1, 0.54, (i - 2.5) * 0.2), Vector3.ZERO, 0.02)
		kit.box(paint, Vector3(0.08, 0.9, 0.19), Vector3(-0.2, 1.0, (i - 2.5) * 0.2), Vector3(0.0, 0.0, 0.1), 0.02)
		kit.box(paint, Vector3(0.42, 0.04, 0.2), Vector3(0.52, 1.6, (i - 2.5) * 0.21), Vector3(0.0, 0.0, -0.5), 0.01)
