# SPDX-License-Identifier: GPL-3.0-or-later
class_name StructureView
extends EntityView
## Darstellung eines Gebäudes. Während des Baus wächst es hinter einem Gerüst aus dem Boden.

## Letzter Stand aus `RtsSimulation.structures`.
var state := {}

var _body: MeshInstance3D
var _scaffold: MeshInstance3D
var _height: float
## Drehbare Waffe auf bewaffneten Gebäuden.
var _gun: Node3D
var _muzzle: Vector3
var _aim: Vector3
var _fixed := false


## `model` stammt aus `StructureFactory.build`, `player` und `type` müssen gesetzt sein.
func setup(model: Dictionary) -> void:
	_height = model.height
	add_child(_part(model.pad))
	_body = _part(model.body)
	add_child(_body)
	if model.has("turret"):
		_gun = _part(model.turret)
		_gun.position = model.mount
		_muzzle = model.muzzle
		_aim = model.aim
		_fixed = model.get("fixed", false)
		_body.add_child(_gun)
	_scaffold = _part(model.scaffold)
	add_child(_scaffold)
	_add_marker(StructureFactory.frame(model.size))


func apply(value: Dictionary) -> void:
	state = value
	health = state.health
	_body.position.y = (state.built - 1.0) * _height
	# Kamine rauchen erst, wenn das Gebäude steht.
	_body.set_meta("working", is_complete())
	_scaffold.visible = state.built < 1.0
	if _gun and not _fixed:
		_gun.rotation.y = lerp_angle(_gun.rotation.y, state.gun - rotation.y, 0.4)


func muzzle_direction() -> Vector3:
	return _gun.global_basis * _aim if _gun else Vector3.UP


func muzzle_position() -> Vector3:
	return _gun.global_transform * _muzzle if _gun else position


## Der sichtbare Teil, der beim Bau aus dem Boden wächst.
func body() -> Node3D:
	return _body


func is_complete() -> bool:
	return state.built >= 1.0


func is_hit_by(origin: Vector3, direction: Vector3) -> bool:
	var size := Vector3(state.size.x, _height, state.size.y)
	var box := AABB(position - Vector3(size.x, 0.0, size.z) / 2.0, size)
	return box.intersects_ray(origin, direction) != null


## Lässt das Gebäude einstürzen oder nach einem Verkauf abbauen und entfernt es dann.
func collapse(destroyed: bool) -> void:
	_marker.free()
	_scaffold.visible = false
	if destroyed:
		_burn(self)
	var tween := create_tween()
	tween.tween_property(_body, "position:y", -_height, 2.2).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tween.tween_callback(queue_free)
