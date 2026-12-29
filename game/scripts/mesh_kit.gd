# SPDX-License-Identifier: GPL-3.0-or-later
class_name MeshKit
extends RefCounted
## Baut Modelle aus einfachen Körpern und fasst sie je Material zu einer Fläche zusammen.
## Vorne ist +x, oben +y, rechts +z.
##
## Eckenfarbe für die Shader: Rot sind Kanten, an denen der Lack abreibt, Grün die Nähe zum
## Boden, also Schmutz, Blau heißt `firm`.

## Breite der Fasen an Kanten in Metern.
const BEVEL := 0.025

## Bis zu dieser Höhe reicht der Schmutz. 0 bei Teilen, die nicht am Boden sind.
var mud_height := 1.3
## Was danach gebaut wird, bekommt in Gebäuden keine Löcher: Masten, Kamine und schlanke Türme.
var firm := false

var _surfaces: Dictionary[StringName, Dictionary] = {}
## Verschiebt und dreht alles, was danach gebaut wird.
var _frame := Transform3D.IDENTITY


## Baut die folgenden Körper im System von `frame`, bis ein anderes gesetzt wird.
func place(frame := Transform3D.IDENTITY) -> void:
	_frame = frame


## Quader mit gefasten Kanten.
func box(material: StringName, size: Vector3, at: Vector3, turned := Vector3.ZERO, bevel := BEVEL) -> void:
	var half := size / 2.0
	var cut := minf(bevel, minf(half.x, minf(half.y, half.z)) * 0.4)
	var way := Transform3D(Basis.from_euler(turned), at)
	var inner := half - Vector3.ONE * cut
	for axis in 3:
		var u := (axis + 1) % 3
		var v := (axis + 2) % 3
		for side: float in [-1.0, 1.0]:
			var normal := Vector3.ZERO
			normal[axis] = side
			var corners := PackedVector3Array()
			for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				var point := Vector3.ZERO
				point[axis] = half[axis] * side
				point[u] = inner[u] * corner.x
				point[v] = inner[v] * corner.y
				corners.append(point)
			_polygon(material, way, corners, normal, 0.0)
			# Fasen zwischen dieser Achse und der nächsten
			for other: float in [-1.0, 1.0]:
				var strip := PackedVector3Array()
				for end: float in [-1.0, 1.0]:
					var first := Vector3.ZERO
					first[axis] = half[axis] * side
					first[u] = inner[u] * other
					first[v] = inner[v] * end
					var second := first
					second[axis] = inner[axis] * side
					second[u] = half[u] * other
					if end < 0.0:
						strip.append_array([first, second])
					else:
						strip.append_array([second, first])
				var slant := Vector3.ZERO
				slant[axis] = side
				slant[u] = other
				_polygon(material, way, strip, slant.normalized(), 1.0)
	for corner in 8:
		var sign_of := Vector3(1 if corner & 1 else -1, 1 if corner & 2 else -1, 1 if corner & 4 else -1)
		var tip := PackedVector3Array([
			Vector3(half.x, inner.y, inner.z) * sign_of, Vector3(inner.x, half.y, inner.z) * sign_of,
			Vector3(inner.x, inner.y, half.z) * sign_of,
		])
		_polygon(material, way, tip, sign_of.normalized(), 1.0)


## Zylinder oder Kegelstumpf entlang `axis`, `at` ist die Mitte.
func tube(
	material: StringName, radius: float, length: float, at: Vector3, axis: Vector3,
	end_radius := -1.0, sides := 12
) -> void:
	var top := radius if end_radius < 0.0 else end_radius
	var way := Transform3D(Basis(Quaternion(Vector3.UP, axis.normalized())), at)
	var slope := (radius - top) / maxf(length, 0.001)
	var lower := PackedVector3Array()
	var upper := PackedVector3Array()
	var around := PackedVector3Array()
	for i in sides:
		var out := Vector3(cos(i * TAU / sides), 0.0, sin(i * TAU / sides))
		lower.append(out * radius + Vector3.DOWN * length / 2.0)
		upper.append(out * top + Vector3.UP * length / 2.0)
		around.append((out + Vector3.UP * slope).normalized())
	for i in sides:
		var next := (i + 1) % sides
		_corners(material, way,
			[lower[i], lower[next], upper[next], upper[i]], [around[i], around[next], around[next], around[i]], 0.0)
	_polygon(material, way, lower, Vector3.DOWN, 0.25)
	if top > 0.001:
		_polygon(material, way, upper, Vector3.UP, 0.25)


## Rohr entlang einer Reihe von Punkten, etwa Leitungen, Bügel und Seile.
func pipe(material: StringName, radius: float, points: PackedVector3Array, sides := 6) -> void:
	for i in points.size() - 1:
		var way := points[i + 1] - points[i]
		tube(material, radius, way.length() + radius * 0.6, (points[i] + points[i + 1]) / 2.0, way, radius, sides)


## Kugel oder Ellipsoid.
func ball(material: StringName, radius: Vector3, at: Vector3, sides := 12) -> void:
	var way := Transform3D(Basis.IDENTITY, at)
	@warning_ignore("integer_division")
	var rings := sides / 2
	for ring in rings:
		for i in sides:
			var points: Array[Vector3] = []
			var normals: Array[Vector3] = []
			for corner: Vector2i in [Vector2i(i, ring), Vector2i(i + 1, ring), Vector2i(i + 1, ring + 1), Vector2i(i, ring + 1)]:
				var turn := corner.x * TAU / sides
				var rise := corner.y * PI / rings - PI / 2.0
				var out := Vector3(cos(turn) * cos(rise), sin(rise), sin(turn) * cos(rise))
				points.append(out * radius)
				normals.append((out / radius).normalized())
			_corners(material, way, points, normals, 0.0)


## Seitenansicht (x nach vorne, y nach oben), quer auf `width` ausgezogen.
func side_profile(
	material: StringName, outline: PackedVector2Array, width: float, z := 0.0, bevel := BEVEL
) -> void:
	var cut := minf(bevel, width * 0.2)
	var inset := _inset(outline, cut)
	var rings: Array[PackedVector3Array] = []
	for ring: Array in [[inset, -width / 2.0], [outline, cut - width / 2.0], [outline, width / 2.0 - cut], [inset, width / 2.0]]:
		var points := PackedVector3Array()
		for point: Vector2 in ring[0]:
			points.append(Vector3(point.x, point.y, z + ring[1]))
		rings.append(points)
	_stack(material, rings, Vector3.BACK, [1.0, 0.0, 1.0])


## Draufsicht der rechten Hälfte (x nach vorne, y zur Seite), gespiegelt und von `bottom` bis
## `top` hochgezogen. Mit `taper` unter 1 wird der Körper nach oben schmaler.
func plan(
	material: StringName, half: PackedVector2Array, bottom: float, top: float, taper := 1.0
) -> void:
	var upper := PackedVector2Array()
	for point in half:
		upper.append(point * taper)
	loft(material, [[half, bottom], [upper, top]])


## Körper aus mehreren Lagen übereinander. Jede Lage ist die rechte Hälfte einer Draufsicht mit
## ihrer Höhe, alle haben gleich viele Punkte.
func loft(material: StringName, layers: Array) -> void:
	var rings: Array[PackedVector3Array] = []
	var wear: Array[float] = []
	for i in layers.size():
		var outline := _mirrored(layers[i][0])
		var height: float = layers[i][1]
		if i == layers.size() - 1:
			# Fase an der Oberkante
			rings.append(_ring(outline, height - BEVEL))
			wear.append(1.0)
			rings.append(_ring(_inset(outline, BEVEL), height))
		else:
			rings.append(_ring(outline, height))
			wear.append(0.0)
	_stack(material, rings, Vector3.UP, wear)


## Stromlinienförmiger Rumpf entlang der x-Achse. Jede Station ist [x, Mitte y, halbe Breite,
## halbe Höhe] und optional die Kantigkeit: 2 ist rund, größer wird es kastenförmig.
func spine(material: StringName, stations: Array, z := 0.0, sides := 16) -> void:
	var rings: Array[PackedVector3Array] = []
	for station: Array in stations:
		var power: float = 2.0 / (station[4] if station.size() > 4 else 2.0)
		var points := PackedVector3Array()
		for i in sides:
			var turn := i * TAU / sides
			var side := signf(cos(turn)) * pow(absf(cos(turn)), power)
			var rise := signf(sin(turn)) * pow(absf(sin(turn)), power)
			points.append(Vector3(station[0], station[1] + rise * station[3], z + side * station[2]))
		rings.append(points)
	var normals: Array[PackedVector3Array] = []
	for ring in rings.size():
		var line := PackedVector3Array()
		var before := rings[maxi(ring - 1, 0)]
		var after := rings[mini(ring + 1, rings.size() - 1)]
		var middle := Vector3(stations[ring][0], stations[ring][1], z)
		for i in sides:
			var around := rings[ring][(i + 1) % sides] - rings[ring][(i - 1 + sides) % sides]
			var normal := around.cross(after[i] - before[i]).normalized()
			line.append(normal if normal.dot(rings[ring][i] - middle) >= 0.0 else -normal)
		normals.append(line)
	for ring in rings.size() - 1:
		for i in sides:
			var next := (i + 1) % sides
			_corners(material, Transform3D.IDENTITY,
				[rings[ring][i], rings[ring][next], rings[ring + 1][next], rings[ring + 1][i]],
				[normals[ring][i], normals[ring][next], normals[ring + 1][next], normals[ring + 1][i]], 0.0)
	_polygon(material, Transform3D.IDENTITY, rings[0], Vector3(signf(rings[0][0].x - rings[-1][0].x), 0, 0), 0.0)
	_polygon(material, Transform3D.IDENTITY, rings[-1], Vector3(signf(rings[-1][0].x - rings[0][0].x), 0, 0), 0.0)


## Tragfläche, Leitwerk oder Rotorblatt: vier Ecken der Draufsicht und eine Dicke.
func wing(material: StringName, corners: PackedVector3Array, thickness: float) -> void:
	var normal := (corners[1] - corners[0]).cross(corners[2] - corners[0]).normalized()
	var lower := PackedVector3Array()
	var upper := PackedVector3Array()
	for corner in corners:
		lower.append(corner - normal * thickness / 2.0)
		upper.append(corner + normal * thickness / 2.0)
	_stack(material, [lower, upper], normal, [0.4])


## Fläche über einem Gitter aus Punkten, etwa Planen, Netze und Erdwälle. Alle Reihen sind gleich
## lang, die Oberseite ist oben.
func sheet(material: StringName, rows: Array[PackedVector3Array]) -> void:
	var last := Vector2i(rows[0].size() - 1, rows.size() - 1)
	var normals: Array[PackedVector3Array] = []
	var up := 0.0
	for r in rows.size():
		var line := PackedVector3Array()
		for c in rows[r].size():
			var along := rows[r][mini(c + 1, last.x)] - rows[r][maxi(c - 1, 0)]
			var across := rows[mini(r + 1, last.y)][c] - rows[maxi(r - 1, 0)][c]
			var normal := along.cross(across).normalized()
			up += normal.y
			line.append(normal)
		normals.append(line)
	var turn := signf(up)
	for r in last.y:
		for c in last.x:
			var points: Array[Vector3] = [rows[r][c], rows[r][c + 1], rows[r + 1][c + 1], rows[r + 1][c]]
			var facing: Array[Vector3] = [normals[r][c] * turn, normals[r][c + 1] * turn, normals[r + 1][c + 1] * turn, normals[r + 1][c] * turn]
			_corners(material, Transform3D.IDENTITY, points, facing, 0.0)


## Viereck mit einer Normalen je Ecke. Zu sehen ist die Seite, auf die sie zeigen.
func face(material: StringName, points: Array[Vector3], normals: Array[Vector3]) -> void:
	_corners(material, Transform3D.IDENTITY, points, normals, 0.0)


## Umlaufende Kette. `outline` ist die Außenseite in der Seitenansicht. Die Texturkoordinate x
## läuft in Metern um die Kette, damit der Shader die Glieder zeichnen und bewegen kann.
func belt(material: StringName, outline: PackedVector2Array, width: float, z: float, thickness := 0.09) -> void:
	var inner := _inset(outline, thickness)
	var count := outline.size()
	var smooth := PackedVector3Array()
	var middle := Vector2.ZERO
	for point in outline:
		middle += point / count
	for i in count:
		var along := outline[(i + 1) % count] - outline[(i - 1 + count) % count]
		var out := Vector2(along.y, -along.x).normalized()
		if out.dot(outline[i] - middle) < 0.0:
			out = -out
		smooth.append(Vector3(out.x, out.y, 0.0))
	var run := 0.0
	for i in count:
		var next := (i + 1) % count
		var length := outline[i].distance_to(outline[next])
		var a := outline[i]
		var b := outline[next]
		var c := inner[next]
		var d := inner[i]
		var left := z - width / 2.0
		var right := z + width / 2.0
		_corners(material, Transform3D.IDENTITY,
			[Vector3(a.x, a.y, left), Vector3(b.x, b.y, left), Vector3(b.x, b.y, right), Vector3(a.x, a.y, right)],
			[smooth[i], smooth[next], smooth[next], smooth[i]], 0.0,
			[Vector2(run, 0), Vector2(run + length, 0), Vector2(run + length, 1), Vector2(run, 1)])
		_corners(material, Transform3D.IDENTITY,
			[Vector3(d.x, d.y, left), Vector3(c.x, c.y, left), Vector3(c.x, c.y, right), Vector3(d.x, d.y, right)],
			[-smooth[i], -smooth[next], -smooth[next], -smooth[i]], 0.0,
			[Vector2(run, 0), Vector2(run + length, 0), Vector2(run + length, 1), Vector2(run, 1)])
		for side: float in [left, right]:
			var normal := Vector3(0, 0, signf(side - z))
			_corners(material, Transform3D.IDENTITY,
				[Vector3(a.x, a.y, side), Vector3(b.x, b.y, side), Vector3(c.x, c.y, side), Vector3(d.x, d.y, side)],
				[normal, normal, normal, normal], 0.0,
				[Vector2(run, 2), Vector2(run + length, 2), Vector2(run + length, 2.2), Vector2(run, 2.2)])
		run += length


## Übernimmt alles aus einem anderen Modell.
func merge(other: MeshKit) -> void:
	for material: StringName in other._surfaces:
		if not _surfaces.has(material):
			_surfaces[material] = other._surfaces[material]
			continue
		for part: String in _surfaces[material]:
			_surfaces[material][part].append_array(other._surfaces[material][part])


## Höchster Punkt aller Körper.
func top() -> float:
	var highest := 0.0
	for key: StringName in _surfaces:
		for point: Vector3 in _surfaces[key].vertices:
			highest = maxf(highest, point.y)
	return highest


## Fertiges Modell. Der Name jeder Fläche ist der Name ihres Materials.
func finish(materials: Dictionary[StringName, Material]) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for key: StringName in _surfaces:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _surfaces[key].vertices
		arrays[Mesh.ARRAY_NORMAL] = _surfaces[key].normals
		arrays[Mesh.ARRAY_COLOR] = _surfaces[key].colors
		arrays[Mesh.ARRAY_TEX_UV] = _surfaces[key].uvs
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var index := mesh.get_surface_count() - 1
		mesh.surface_set_name(index, key)
		mesh.surface_set_material(index, materials[key])
	return mesh


## Hängt alle Flächen an `arrays` (Mesh.ARRAY_MAX Felder) an, für Modelle aus einer einzigen
## Fläche. Statt der Eckenfarbe der Lackshader steht darin die Farbe aus `colors`, und `mark`
## kennzeichnet in den Texturkoordinaten das Körperteil. `note` landet in den zweiten
## Texturkoordinaten, wenn `arrays` welche hat.
func append_to(arrays: Array, colors: Dictionary[StringName, Color], mark: Vector2, note := Vector2.ZERO) -> void:
	for key: StringName in _surfaces:
		var count: int = _surfaces[key].vertices.size()
		var tints := PackedColorArray()
		tints.resize(count)
		tints.fill(colors[key].srgb_to_linear())
		var marks := PackedVector2Array()
		marks.resize(count)
		marks.fill(mark)
		arrays[Mesh.ARRAY_VERTEX].append_array(_surfaces[key].vertices)
		arrays[Mesh.ARRAY_NORMAL].append_array(_surfaces[key].normals)
		arrays[Mesh.ARRAY_COLOR].append_array(tints)
		arrays[Mesh.ARRAY_TEX_UV].append_array(marks)
		if arrays[Mesh.ARRAY_TEX_UV2] != null:
			marks.fill(note)
			arrays[Mesh.ARRAY_TEX_UV2].append_array(marks)


static func _mirrored(half: PackedVector2Array) -> PackedVector2Array:
	var outline := half.duplicate()
	for i in range(half.size() - 1, -1, -1):
		if half[i].y > 0.001:
			outline.append(Vector2(half[i].x, -half[i].y))
	return outline


static func _ring(outline: PackedVector2Array, height: float) -> PackedVector3Array:
	var points := PackedVector3Array()
	for point in outline:
		points.append(Vector3(point.x, height, point.y))
	return points


## Rückt jede Kante des Umrisses um `depth` nach innen.
static func _inset(outline: PackedVector2Array, depth: float) -> PackedVector2Array:
	var turning := -1.0 if Geometry2D.is_polygon_clockwise(outline) else 1.0
	var result := PackedVector2Array()
	var count := outline.size()
	for i in count:
		var before := (outline[i] - outline[(i - 1 + count) % count]).normalized()
		var after := (outline[(i + 1) % count] - outline[i]).normalized()
		var n1 := Vector2(-before.y, before.x) * turning
		var n2 := Vector2(-after.y, after.x) * turning
		var middle := n1 + n2
		var scale := depth * 2.0 / maxf(middle.length_squared(), 0.5)
		result.append(outline[i] + middle * scale)
	return result


## Verbindet Ringe mit gleich vielen Punkten und schließt sie an beiden Enden.
func _stack(material: StringName, rings: Array[PackedVector3Array], axis: Vector3, wear: Array[float]) -> void:
	var centre := Vector3.ZERO
	for point in rings[0]:
		centre += point / rings[0].size() / 2.0
	for point in rings[-1]:
		centre += point / rings[-1].size() / 2.0
	for ring in rings.size() - 1:
		var a := rings[ring]
		var b := rings[ring + 1]
		for i in a.size():
			var next := (i + 1) % a.size()
			for tri: Array in [[a[i], a[next], b[next]], [a[i], b[next], b[i]]]:
				var normal: Vector3 = (tri[1] - tri[0]).cross(tri[2] - tri[0])
				if normal.length_squared() < 1e-10:
					continue
				normal = normal.normalized()
				if normal.dot((tri[0] + tri[1] + tri[2]) / 3.0 - centre) < 0.0:
					normal = -normal
				_polygon(material, Transform3D.IDENTITY, PackedVector3Array(tri), normal, wear[ring])
	_polygon(material, Transform3D.IDENTITY, rings[0], -axis, 0.0)
	_polygon(material, Transform3D.IDENTITY, rings[-1], axis, 0.0)


## Ebenes Vieleck mit einer gemeinsamen Normalen.
func _polygon(
	material: StringName, way: Transform3D, points: PackedVector3Array, normal: Vector3, wear: float
) -> void:
	var order := PackedInt32Array()
	if points.size() > 4:
		# Auf die Ebene legen, in der das Vieleck am größten erscheint
		var axis := normal.abs().max_axis_index()
		var flat := PackedVector2Array()
		for point in points:
			flat.append(Vector2(point[(axis + 1) % 3], point[(axis + 2) % 3]))
		order = Geometry2D.triangulate_polygon(flat)
	else:
		for i in range(1, points.size() - 1):
			order.append_array([0, i, i + 1])
	for i in range(0, order.size(), 3):
		_triangle(material, way, [points[order[i]], points[order[i + 1]], points[order[i + 2]]],
			[normal, normal, normal], wear, [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])


## Viereck mit einer Normalen je Ecke.
func _corners(
	material: StringName, way: Transform3D, points: Array[Vector3], normals: Array[Vector3], wear: float,
	uvs: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]
) -> void:
	_triangle(material, way, [points[0], points[1], points[2]], [normals[0], normals[1], normals[2]], wear, [uvs[0], uvs[1], uvs[2]])
	_triangle(material, way, [points[0], points[2], points[3]], [normals[0], normals[2], normals[3]], wear, [uvs[0], uvs[2], uvs[3]])


func _triangle(
	material: StringName, way: Transform3D, points: Array[Vector3], normals: Array[Vector3], wear: float,
	uvs: Array[Vector2]
) -> void:
	if not _surfaces.has(material):
		_surfaces[material] = {
			vertices = PackedVector3Array(), normals = PackedVector3Array(), colors = PackedColorArray(),
			uvs = PackedVector2Array(),
		}
	var surface := _surfaces[material]
	# Godot zeigt Dreiecke im Uhrzeigersinn.
	var facing := (points[2] - points[0]).cross(points[1] - points[0])
	var outward := facing.dot(normals[0] + normals[1] + normals[2]) >= 0.0
	var whole := _frame * way
	for i: int in PackedInt32Array([0, 1, 2] if outward else [0, 2, 1]):
		var at := whole * points[i]
		surface.vertices.append(at)
		surface.normals.append((whole.basis * normals[i]).normalized())
		surface.colors.append(Color(wear, clampf(1.0 - at.y / mud_height, 0.0, 1.0) if mud_height > 0.0 else 0.0, 1.0 if firm else 0.0))
		surface.uvs.append(uvs[i])
