# SPDX-License-Identifier: GPL-3.0-or-later
class_name Forest
extends Node
## Alles, was auf der Karte wächst: Wälder, einzelne Bäume, Büsche, Schilf und Felder. Fahrzeuge walzen
## es nieder, Explosionen knicken es um, und über Einheiten wird das Laub durchsichtig.

const FALL_SECONDS := 1.3
## So lange liegt ein gefällter Baum noch da, gemessen in Falldauern, bis ihn die Pioniere wegräumen.
const CLEARED := 3.2

## Je Zelle der Karte 1, wo Wald ist.
var _wooded := PackedByteArray()
var _width := 0
## Bäume nach Zelle, je Baum `mesh`, `index`, `place` und, sobald er fällt, `axis` und `age`.
var _trees: Dictionary[Vector2i, Array] = {}
var _falling: Array[Dictionary] = []
## Deckkraft der Einheiten unter den Bäumen, nach Zelle.
var _shown: Dictionary[Vector2i, float] = {}
## Baumstümpfe in Schneisen, nach Zelle: Nummer in `_stumps` und Ort
var _stumps: MultiMesh
var _stump_places: Dictionary[Vector2i, Array] = {}
var _presence: Image
var _presence_texture: ImageTexture


func _init(cells: Vector2i, wooded: Array[Vector2i]) -> void:
	name = "Bäume"
	_width = cells.x
	_wooded.resize(cells.x * cells.y)
	for cell in wooded:
		_wooded[cell.y * _width + cell.x] = 1
	_presence = Image.create(cells.x, cells.y, false, Image.FORMAT_R8)
	_presence_texture = ImageTexture.create_from_image(_presence)
	_stumps = MultiMesh.new()
	_stumps.transform_format = MultiMesh.TRANSFORM_3D
	_stumps.instance_count = wooded.size()
	_stumps.visible_instance_count = 0
	var shown := MultiMeshInstance3D.new()
	shown.name = "Stümpfe"
	shown.multimesh = _stumps
	shown.custom_aabb = AABB(Vector3(0.0, -50.0, 0.0), Vector3(cells.x * Battlefield.CELL, 200.0, cells.y * Battlefield.CELL))
	add_child(shown)


func add(mesh: MultiMesh, index: int, place: Transform3D) -> void:
	var cell := _cell(place.origin)
	if not _trees.has(cell):
		_trees[cell] = []
	_trees[cell].append({mesh = mesh, index = index, place = place})


## Die Blätter müssen wissen, wo Einheiten stehen.
func dress(meshes: Array[Mesh], size: Vector2) -> void:
	for mesh in meshes:
		for i in mesh.get_surface_count():
			var material := mesh.surface_get_material(i) as ShaderMaterial
			if not material or material.shader != Flora.FOLIAGE:
				continue
			material.set_shader_parameter("map_size", size)
			material.set_shader_parameter("presence", _presence_texture)


func is_wooded(at: Vector3) -> bool:
	return _is_wooded(_cell(at))


## Steht in dieser Zelle irgendetwas?
func grows(at: Vector3) -> bool:
	return _trees.has(_cell(at))


## Stehende Stämme im Umkreis, je Stamm Ort, Höhe als y und Radius als w. Büsche zählen nicht.
func trunks_near(at: Vector3, radius: float) -> Array[Vector4]:
	var found: Array[Vector4] = []
	var reach := ceili(radius / Battlefield.CELL)
	var middle := _cell(at)
	for y in range(-reach, reach + 1):
		for x in range(-reach, reach + 1):
			for tree: Dictionary in _trees.get(middle + Vector2i(x, y), []):
				var place: Transform3D = tree.place
				var growth := place.basis.y.length()
				var tall := (tree.mesh as MultiMesh).mesh.get_aabb().size.y * growth
				var off := place.origin - at
				if tall > 3.5 and not tree.has("age") and Vector2(off.x, off.z).length() < radius:
					found.append(Vector4(place.origin.x, tall, place.origin.z, 0.3 * growth))
	return found


## Pioniere haben den Wald in dieser Zelle gefällt. Die Bäume fallen, bleiben kurz liegen und lassen Stümpfe
## zurück. Bei `at_once` ist das schon länger her. Liefert die Zahl der Bäume.
func fell(cell: Vector2i, at_once := false) -> int:
	if not _is_wooded(cell):
		return 0
	_wooded[cell.y * _width + cell.x] = 0
	var way := Vector3.RIGHT.rotated(Vector3.UP, randf() * TAU)
	var trees: Array = _trees.get(cell, [])
	_trees.erase(cell)
	for tree: Dictionary in trees:
		var place: Transform3D = tree.place
		if (tree.mesh as MultiMesh).mesh.get_aabb().size.y * place.basis.y.length() > 3.5:
			_add_stump(cell, place)
		if at_once:
			_hide(tree)
			continue
		tree.cut = true
		if not tree.has("age"):
			tree.axis = Vector3.UP.cross(way.rotated(Vector3.UP, randf_range(-0.4, 0.4)))
			tree.age = 0.0
			_falling.append(tree)
		elif tree not in _falling:
			_falling.append(tree)
	return trees.size()


func _add_stump(cell: Vector2i, place: Transform3D) -> void:
	var index := _stumps.visible_instance_count
	if index >= _stumps.instance_count:
		return
	if not _stumps.mesh:
		_stumps.mesh = Flora.tree("stump", 1)
	_stumps.visible_instance_count = index + 1
	_stumps.set_instance_transform(index, place)
	if not _stump_places.has(cell):
		_stump_places[cell] = []
	_stump_places[cell].append([index, place.origin])


func _hide(tree: Dictionary) -> void:
	(tree.mesh as MultiMesh).set_instance_transform(tree.index, Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), tree.place.origin))


## Nach dem Einebnen stehen die Bäume wieder auf dem Boden.
func settle(centre: Vector2, extent: Vector2, terrain: Terrain) -> void:
	var from := Vector2i(((centre - extent / 2.0) / Battlefield.CELL).floor())
	var to := Vector2i(((centre + extent / 2.0) / Battlefield.CELL).floor())
	for y in range(from.y, to.y + 1):
		for x in range(from.x, to.x + 1):
			for tree: Dictionary in _trees.get(Vector2i(x, y), []):
				var place: Transform3D = tree.place
				place.origin.y = terrain.at(place.origin.x, place.origin.z) - 0.2
				tree.place = place
				if not tree.has("age"):
					(tree.mesh as MultiMesh).set_instance_transform(tree.index, place)


## Räumt eine Fläche, etwa für ein Gebäude. Bei `spares_woods` bleibt der Wald stehen, bis ihn jemand rodet.
func clear(centre: Vector2, extent: Vector2, spares_woods := false) -> void:
	var from := centre - extent / 2.0
	var to := centre + extent / 2.0
	for y in range(floori(from.y / Battlefield.CELL), floori(to.y / Battlefield.CELL) + 1):
		for x in range(floori(from.x / Battlefield.CELL), floori(to.x / Battlefield.CELL) + 1):
			if spares_woods and _is_wooded(Vector2i(x, y)):
				continue
			for stump: Array in _stump_places.get(Vector2i(x, y), []):
				if Rect2(from, extent).has_point(Vector2(stump[1].x, stump[1].z)):
					_stumps.set_instance_transform(stump[0], Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), stump[1]))
			var left: Array = []
			for tree: Dictionary in _trees.get(Vector2i(x, y), []):
				var at: Vector3 = tree.place.origin
				if at.x < from.x or at.x > to.x or at.z < from.y or at.z > to.y:
					left.append(tree)
				else:
					_hide(tree)
					_falling.erase(tree)
			if left:
				_trees[Vector2i(x, y)] = left
			else:
				_trees.erase(Vector2i(x, y))


## Fällt alle Bäume im Umkreis. Sie kippen in Richtung `way`, bei `Vector3.ZERO` nach außen.
## Liefert die Zahl der gefällten Bäume.
func knock(at: Vector3, radius: float, way := Vector3.ZERO) -> int:
	var count := 0
	var reach := ceili(radius / Battlefield.CELL)
	var middle := _cell(at)
	for y in range(-reach, reach + 1):
		for x in range(-reach, reach + 1):
			for tree: Dictionary in _trees.get(middle + Vector2i(x, y), []):
				var off: Vector3 = tree.place.origin - at
				off.y = 0.0
				if tree.has("age") or off.length() > radius:
					continue
				var fall := (way + off * (0.12 if way else 1.0)) * Vector3(1, 0, 1)
				fall = (fall + Vector3(randf_range(-0.2, 0.2), 0.0, randf_range(-0.2, 0.2))).normalized()
				tree.axis = Vector3.UP.cross(fall)
				tree.age = 0.0
				_falling.append(tree)
				count += 1
	return count


## `units` sind die Orte aller sichtbaren Einheiten am Boden.
func reveal(units: Array[Vector3], delta: float) -> void:
	var wanted: Dictionary[Vector2i, bool] = {}
	for at in units:
		var middle := _cell(at)
		if _trees.has(middle) or _trees.has(middle + Vector2i.DOWN):
			for y in range(-1, 3):
				for x in range(-1, 2):
					wanted[middle + Vector2i(x, y)] = true
	for cell in wanted:
		if not _shown.has(cell) and _contains(cell):
			_shown[cell] = 0.0
	var changed := false
	for cell: Vector2i in _shown.keys():
		var goal := 1.0 if wanted.has(cell) else 0.0
		if _shown[cell] != goal:
			_shown[cell] = move_toward(_shown[cell], goal, delta * 3.0)
			_presence.set_pixelv(cell, Color(_shown[cell], 0, 0))
			changed = true
		if _shown[cell] == 0.0 and goal == 0.0:
			_shown.erase(cell)
	if changed:
		_presence_texture.update(_presence)


func _process(delta: float) -> void:
	for tree in _falling:
		tree.age += delta / FALL_SECONDS
		var share := minf(tree.age, 1.0)
		# Erst langsam, dann immer schneller, am Ende federt er kurz nach.
		var angle := deg_to_rad(84.0) * share * share - sin(share * PI * 3.0) * 0.05 * share
		var place: Transform3D = tree.place
		# Gefällte schleifen die Pioniere am Ende weg.
		var sunk := maxf(tree.age - CLEARED + 1.0, 0.0) * 2.5
		(tree.mesh as MultiMesh).set_instance_transform(tree.index,
			Transform3D(Basis(tree.axis as Vector3, angle) * place.basis, place.origin + Vector3.DOWN * sunk))
		if tree.has("cut") and tree.age >= CLEARED:
			_hide(tree)
	_falling = _falling.filter(func(tree: Dictionary) -> bool: return tree.age < (CLEARED if tree.has("cut") else 1.0))


func _cell(at: Vector3) -> Vector2i:
	return Vector2i(floori(at.x / Battlefield.CELL), floori(at.z / Battlefield.CELL))


func _contains(cell: Vector2i) -> bool:
	return Rect2i(0, 0, _presence.get_width(), _presence.get_height()).has_point(cell)


func _is_wooded(cell: Vector2i) -> bool:
	return _contains(cell) and _wooded[cell.y * _width + cell.x] == 1
