# SPDX-License-Identifier: GPL-3.0-or-later
class_name MeshKit
extends RefCounted
## Baut Modelle aus einfachen Körpern und fasst sie je Material zu einer Fläche zusammen.
## Vorne ist +x, oben +y, rechts +z.

var _surfaces: Dictionary[StringName, SurfaceTool] = {}


func box(material: StringName, size: Vector3, at: Vector3, turned := Vector3.ZERO) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	_append(material, mesh, Transform3D(Basis.from_euler(turned), at))


## Zylinder oder Kegelstumpf entlang `axis`, `at` ist die Mitte.
func tube(
	material: StringName, radius: float, length: float, at: Vector3, axis: Vector3,
	end_radius := -1.0, sides := 12
) -> void:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = radius
	mesh.top_radius = radius if end_radius < 0.0 else end_radius
	mesh.height = length
	mesh.radial_segments = sides
	mesh.rings = 1
	_append(material, mesh, Transform3D(Basis(Quaternion(Vector3.UP, axis.normalized())), at))


## Seitenansicht (x nach vorne, y nach oben), quer auf `width` ausgezogen.
func side_profile(
	material: StringName, outline: PackedVector2Array, width: float, z := 0.0
) -> void:
	var left := PackedVector3Array()
	var right := PackedVector3Array()
	for point in outline:
		left.append(Vector3(point.x, point.y, z - width / 2.0))
		right.append(Vector3(point.x, point.y, z + width / 2.0))
	_solid(material, outline, left, right)


## Draufsicht der rechten Hälfte (x nach vorne, y zur Seite), gespiegelt und von `bottom` bis
## `top` hochgezogen. Mit `taper` unter 1 wird der Körper nach oben schmaler.
func plan(
	material: StringName, half: PackedVector2Array, bottom: float, top: float, taper := 1.0
) -> void:
	var outline := half.duplicate()
	for i in range(half.size() - 1, -1, -1):
		if half[i].y > 0.001:
			outline.append(Vector2(half[i].x, -half[i].y))
	var lower := PackedVector3Array()
	var upper := PackedVector3Array()
	for point in outline:
		lower.append(Vector3(point.x, bottom, point.y))
		upper.append(Vector3(point.x * taper, top, point.y * taper))
	_solid(material, outline, lower, upper)


## Fertiges Modell. Der Name jeder Fläche ist der Name ihres Materials.
func finish(materials: Dictionary[StringName, Material]) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for key: StringName in _surfaces:
		_surfaces[key].commit(mesh)
		var index := mesh.get_surface_count() - 1
		mesh.surface_set_name(index, key)
		mesh.surface_set_material(index, materials[key])
	return mesh


func _tool(material: StringName) -> SurfaceTool:
	if not _surfaces.has(material):
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		_surfaces[material] = tool
	return _surfaces[material]


func _append(material: StringName, mesh: PrimitiveMesh, at: Transform3D) -> void:
	# Ohne Index und nur mit Normalen, damit alle Körper dasselbe Format haben.
	var arrays := mesh.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var tool := _tool(material)
	for index: int in arrays[Mesh.ARRAY_INDEX]:
		tool.set_normal(at.basis * normals[index])
		tool.add_vertex(at * vertices[index])


func _solid(
	material: StringName, outline: PackedVector2Array,
	a: PackedVector3Array, b: PackedVector3Array
) -> void:
	var centre := Vector3.ZERO
	for i in a.size():
		centre += (a[i] + b[i]) / (2.0 * a.size())
	var caps := Geometry2D.triangulate_polygon(outline)
	for i in range(0, caps.size(), 3):
		_triangle(material, centre, a[caps[i]], a[caps[i + 1]], a[caps[i + 2]])
		_triangle(material, centre, b[caps[i]], b[caps[i + 1]], b[caps[i + 2]])
	for i in a.size():
		var next := (i + 1) % a.size()
		_triangle(material, centre, a[i], a[next], b[next])
		_triangle(material, centre, a[i], b[next], b[i])


func _triangle(material: StringName, centre: Vector3, a: Vector3, b: Vector3, c: Vector3) -> void:
	# Godot zeigt Dreiecke im Uhrzeigersinn. Die Körper sind nahezu konvex, deshalb zeigt
	# „außen“ immer von der Mitte weg.
	var normal := (c - a).cross(b - a).normalized()
	if normal.dot((a + b + c) / 3.0 - centre) < 0.0:
		normal = -normal
		var swap := b
		b = c
		c = swap
	var tool := _tool(material)
	for vertex: Vector3 in [a, b, c]:
		tool.set_normal(normal)
		tool.add_vertex(vertex)
