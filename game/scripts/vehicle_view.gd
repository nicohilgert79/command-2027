# SPDX-License-Identifier: GPL-3.0-or-later
class_name VehicleView
extends EntityView
## Darstellung eines Fahrzeugs. Die Lage gibt allein die Simulation vor.

## Ladung von 0 bis 1, sichtbar an den Kisten auf der Pritsche.
var cargo := 0.0:
	set(value):
		if value != cargo:
			cargo = value
			for i in _crates.size():
				_crates[i].visible = i < roundi(value * _crates.size())

## Pioniere und Transporter haben keinen Turm.
var _turret: Node3D
var _gun_mesh: MeshInstance3D
var _muzzle: Vector3
var _crates: Array[MeshInstance3D] = []
## Rückstoß, klingt von 1 auf 0 ab.
var _recoil := 0.0


## `model` stammt aus `VehicleFactory.build`, `player` und `type` müssen gesetzt sein.
func setup(model: Dictionary) -> void:
	add_child(_part(model.hull))
	if model.has("turret"):
		_turret = Node3D.new()
		_turret.position = model.mount
		add_child(_turret)
		_gun_mesh = _part(model.turret)
		_turret.add_child(_gun_mesh)
		_muzzle = model.muzzle
	for at: Vector3 in model.get("crates", []):
		var crate := MeshInstance3D.new()
		crate.mesh = StructureFactory.crate()
		crate.position = at
		crate.visible = false
		add_child(crate)
		_crates.append(crate)

	var ring := TorusMesh.new()
	ring.inner_radius = type.radius + 0.75
	ring.outer_radius = type.radius + 1.0
	ring.rings = 48
	ring.ring_segments = 4
	_add_marker(ring)
	_marker.scale.y = 0.3


func _ready() -> void:
	set_process(_turret != null)


func _process(delta: float) -> void:
	_recoil = move_toward(_recoil, 0.0, delta * 3.0)
	_gun_mesh.position.x = -0.3 * _recoil * _recoil


## Übernimmt die Werte aus `RtsSimulation.unit_poses`. Der Turm dreht sich in der Simulation
## unabhängig von der Wanne, hier hängt er an ihr.
func apply_pose(at: Vector3, hull_rotation: float, turret_rotation: float) -> void:
	position = at
	rotation.y = hull_rotation
	if _turret:
		_turret.rotation.y = turret_rotation - hull_rotation


func recoil() -> void:
	_recoil = 1.0


func muzzle_position() -> Vector3:
	return _turret.global_transform * _muzzle


## Ausgebranntes Fahrzeug, das nach der Zerstörung liegen bleibt.
func make_wreck() -> void:
	_marker.free()
	set_process(false)
	_burn(self)
	if _turret:
		_turret.rotation += Vector3(randf_range(-0.25, 0.25), randf_range(-0.6, 0.6), randf_range(-0.2, 0.2))
		_turret.position += Vector3(randf_range(-0.6, 0.6), 0.1, randf_range(-0.6, 0.6))
