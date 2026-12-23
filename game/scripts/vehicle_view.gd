# SPDX-License-Identifier: GPL-3.0-or-later
class_name VehicleView
extends EntityView
## Darstellung eines Fahrzeugs. Die Lage gibt allein die Simulation vor.

## Flächen, deren Shader selbst Ruß zeigt.
const SOOTY: Array[StringName] = [&"paint", &"shade", &"light", &"track"]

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
var _hull: MeshInstance3D
## Zurückgelegter Weg, damit sich die Ketten drehen.
var _travel := 0.0
var _soot := 0.0
## Rückstoß, klingt von 1 auf 0 ab.
var _recoil := 0.0


## `model` stammt aus `VehicleFactory.build`, `player` und `type` müssen gesetzt sein.
func setup(model: Dictionary) -> void:
	_hull = _part(model.hull)
	add_child(_hull)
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
func apply_pose(terrain: Terrain, x: float, z: float, hull_rotation: float, turret_rotation: float) -> void:
	var way := Vector2(x - position.x, z - position.z)
	if way.length_squared() > 0.0001 and way.length_squared() < 100.0:
		_travel += way.dot(Vector2(cos(hull_rotation), -sin(hull_rotation)))
		_hull.set_instance_shader_parameter("travel", fposmod(_travel, 1000.0))
	# Die Lage auf dem Boden ergibt sich aus vier Punkten unter den Ecken der Wanne.
	var ahead: Vector3 = Vector3(cos(hull_rotation), 0.0, -sin(hull_rotation)) * type.radius * 0.8
	var aside: Vector3 = Vector3(-ahead.z, 0.0, ahead.x) * 0.45
	var front := terrain.at(x + ahead.x, z + ahead.z)
	var back := terrain.at(x - ahead.x, z - ahead.z)
	var right := terrain.at(x + aside.x, z + aside.z)
	var left := terrain.at(x - aside.x, z - aside.z)
	var forward: Vector3 = (ahead * 2.0 + Vector3.UP * (front - back)).normalized()
	var side: Vector3 = (aside * 2.0 + Vector3.UP * (right - left)).normalized()
	var up := side.cross(forward).normalized()
	transform = Transform3D(Basis(forward, up, forward.cross(up)), Vector3(x, (front + back + left + right) / 4.0, z))
	if _turret:
		_turret.rotation.y = turret_rotation - hull_rotation


## Beschädigte Fahrzeuge verrußen.
func show_damage() -> void:
	var soot := snappedf(clampf(1.0 - health * 1.15, 0.0, 1.0) * 0.6, 0.05)
	if soot != _soot:
		_soot = soot
		_set_soot(soot)


func _set_soot(soot: float) -> void:
	for part in [_hull, _gun_mesh]:
		if part:
			part.set_instance_shader_parameter("soot", soot)


func recoil() -> void:
	_recoil = 1.0


func muzzle_position() -> Vector3:
	return _turret.global_transform * _muzzle


## Ausgebranntes Fahrzeug, das nach der Zerstörung liegen bleibt.
func make_wreck() -> void:
	_marker.free()
	set_process(false)
	_burn(self, SOOTY)
	_set_soot(1.0)
	if _turret:
		_turret.rotation += Vector3(randf_range(-0.25, 0.25), randf_range(-0.6, 0.6), randf_range(-0.2, 0.2))
		_turret.position += Vector3(randf_range(-0.6, 0.6), 0.1, randf_range(-0.6, 0.6))
