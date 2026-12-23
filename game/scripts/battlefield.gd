# SPDX-License-Identifier: GPL-3.0-or-later
class_name Battlefield
extends Node3D
## Baut die Landschaft aus der Textkarte, die auch die Simulation liest.

## Kantenlänge einer Zelle in Metern, wie `CELL_SIZE` im Simulationskern.
const CELL := 4.0
## So weit reicht die Landschaft über die Karte hinaus.
const MARGIN := 120.0

const GROUND_SHADER := preload("res://scripts/ground.gdshader")
const WATER_SHADER := preload("res://scripts/water.gdshader")

var size := Vector2.ZERO
## Farbe jeder Zelle für die Übersichtskarte.
var overview: Image

var _random := RandomNumberGenerator.new()


func build(map: String) -> void:
	for child in get_children():
		child.queue_free()
	_random.seed = hash(map)

	var rows := map.strip_edges().split("\n")
	var cells := Vector2i(rows[0].length(), rows.size())
	size = Vector2(cells) * CELL
	# Rot: Wasser, Grün: Fels. Weich gefiltert entstehen daraus Ufer und Geröllränder.
	var mask := Image.create(cells.x, cells.y, false, Image.FORMAT_RG8)
	var rocks: Array[Vector2i] = []
	overview = Image.create(cells.x, cells.y, false, Image.FORMAT_RGB8)
	overview.fill(Color(0.36, 0.38, 0.22))
	for y in cells.y:
		for x in cells.x:
			match rows[y][x]:
				"~":
					mask.set_pixel(x, y, Color(1, 0, 0))
					overview.set_pixel(x, y, Color(0.13, 0.27, 0.33))
				"#":
					mask.set_pixel(x, y, Color(0, 1, 0))
					overview.set_pixel(x, y, Color(0.5, 0.48, 0.45))
					rocks.append(Vector2i(x, y))
	var texture := ImageTexture.create_from_image(mask)

	_add_plane("Boden", size + Vector2.ONE * MARGIN * 2.0, 0.0, 1.0, GROUND_SHADER, texture)
	_add_plane("Wasser", size + Vector2(0.0, MARGIN * 2.0), -0.55, 8.0, WATER_SHADER, texture)
	_add_rocks(rocks)
	_add_trees()


func _add_plane(
	title: String, extent: Vector2, height: float, step: float, shader: Shader, mask: Texture2D
) -> void:
	var plane := PlaneMesh.new()
	plane.size = extent
	plane.subdivide_width = int(extent.x / step)
	plane.subdivide_depth = int(extent.y / step)
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("map_size", size)
	material.set_shader_parameter("mask", mask)
	var instance := MeshInstance3D.new()
	instance.name = title
	instance.mesh = plane
	instance.material_override = material
	instance.position = Vector3(size.x / 2.0, height, size.y / 2.0)
	add_child(instance)


func _add_rocks(cells: Array[Vector2i]) -> void:
	var places: Array[Transform3D] = []
	for cell in cells:
		for i in 3:
			var at := (Vector2(cell) + Vector2(_random.randf(), _random.randf())) * CELL
			var scale_xz := _random.randf_range(1.5, 3.0) if i == 0 else _random.randf_range(0.5, 1.3)
			var stretch := Vector3(scale_xz, scale_xz * _random.randf_range(0.7, 1.35), scale_xz)
			var turned := Basis(Vector3.UP, _random.randf() * TAU).scaled(stretch)
			places.append(Transform3D(turned, Vector3(at.x, scale_xz * 0.2, at.y)))
	_scatter("Felsen", _boulder(), places)


func _add_trees() -> void:
	var places: Array[Transform3D] = []
	var area := Rect2(Vector2.ZERO, size).grow(5.0)
	var forest := FastNoiseLite.new()
	forest.seed = _random.randi()
	forest.frequency = 0.02
	while places.size() < 1400:
		var at := Vector2(
			_random.randf_range(-MARGIN, size.x + MARGIN), _random.randf_range(-MARGIN, size.y + MARGIN)
		)
		if area.has_point(at) or forest.get_noise_2dv(at) < _random.randf_range(-0.25, 0.25):
			continue
		var growth := _random.randf_range(0.7, 1.4)
		var turned := Basis(Vector3.UP, _random.randf() * TAU).scaled(Vector3.ONE * growth)
		places.append(Transform3D(turned, Vector3(at.x, 0.0, at.y)))
	_scatter("Wald", _conifer(), places)


func _scatter(title: String, mesh: Mesh, places: Array[Transform3D]) -> void:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh
	multimesh.instance_count = places.size()
	for i in places.size():
		multimesh.set_instance_transform(i, places[i])
	var instance := MultiMeshInstance3D.new()
	instance.name = title
	instance.multimesh = multimesh
	add_child(instance)


## Kantiger Findling: eine grobe Kugel mit verschobenen Ecken.
func _boulder() -> ArrayMesh:
	var sphere := SphereMesh.new()
	sphere.radial_segments = 9
	sphere.rings = 5
	sphere.radius = 1.0
	sphere.height = 2.0
	var arrays := sphere.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var noise := FastNoiseLite.new()
	noise.frequency = 0.9
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_smooth_group(-1)
	for index: int in arrays[Mesh.ARRAY_INDEX]:
		var vertex := vertices[index]
		tool.add_vertex(vertex * (1.0 + noise.get_noise_3dv(vertex * 1.7) * 0.55))
	tool.generate_normals()
	var mesh := tool.commit()
	mesh.surface_set_material(0, _plain(Color(0.42, 0.4, 0.37)))
	return mesh


func _conifer() -> ArrayMesh:
	var kit := MeshKit.new()
	kit.tube(&"trunk", 0.28, 1.6, Vector3(0, 0.8, 0), Vector3.UP, 0.2, 6)
	kit.tube(&"needles", 2.1, 3.2, Vector3(0, 2.8, 0), Vector3.UP, 0.7, 7)
	kit.tube(&"needles", 1.6, 2.8, Vector3(0, 4.7, 0), Vector3.UP, 0.4, 7)
	kit.tube(&"needles", 1.05, 2.6, Vector3(0, 6.5, 0), Vector3.UP, 0.0, 7)
	return kit.finish({
		&"trunk": _plain(Color(0.24, 0.17, 0.11)), &"needles": _plain(Color(0.2, 0.32, 0.16))
	})


func _plain(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.95
	return material
