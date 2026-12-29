# SPDX-License-Identifier: GPL-3.0-or-later
class_name DepotView
extends EntityView
## Nachschublager. Die Zahl der Kisten zeigt, wie viel noch da ist.

var _crates := MultiMesh.new()
var _size: Vector2


func setup(state: Dictionary) -> void:
	_size = state.size
	var yard := Node3D.new()
	yard.rotation.y = PI / 2.0 if _size.y > _size.x else 0.0
	add_child(yard)
	yard.add_child(_part(StructureFactory.depot_yard(Vector2(maxf(_size.x, _size.y), minf(_size.x, _size.y)))))

	var places := _stacks()
	_crates.transform_format = MultiMesh.TRANSFORM_3D
	_crates.mesh = StructureFactory.crate()
	_crates.instance_count = places.size()
	for i in places.size():
		_crates.set_instance_transform(i, places[i])
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = _crates
	yard.add_child(instance)


func apply(state: Dictionary) -> void:
	_crates.visible_instance_count = ceili(state.filling * _crates.instance_count)


func is_hit_by(origin: Vector3, direction: Vector3) -> bool:
	var size := Vector3(_size.x, 3.0, _size.y)
	var box := AABB(position - Vector3(size.x, 0.0, size.z) / 2.0, size)
	return box.intersects_ray(origin, direction) != null


## Zwei Lagen Kisten in Blöcken, die obere Lage wird zuerst abgetragen.
func _stacks() -> Array[Transform3D]:
	var random := RandomNumberGenerator.new()
	random.seed = id
	var places: Array[Transform3D] = []
	for layer in 2:
		for column in 9:
			for row in 5:
				# Zwei Gassen für die Gabelstapler
				if column % 3 == 2:
					continue
				var at := Vector3((column - 3.5) * 1.75, 0.16 + layer * 1.15, (row - 2) * 1.75)
				var turned := Basis(Vector3.UP, random.randf_range(-0.06, 0.06))
				places.append(Transform3D(turned, at))
	return places
