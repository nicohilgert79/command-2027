# SPDX-License-Identifier: GPL-3.0-or-later
class_name VehicleView
extends Node3D
## Darstellung eines Fahrzeugs. Die Lage gibt allein die Simulation vor.

## Ein Material für alle Wracks.
static var _burnt := _burnt_material()

var id: int
var player: int
## Index in den Einheitentypen der Simulation.
var kind: int
var health := 1.0

var selected := false:
	set(value):
		selected = value
		_ring.visible = value

var _turret: Node3D
var _gun_mesh: MeshInstance3D
var _muzzle: Vector3
var _ring: MeshInstance3D
## Rückstoß von Turm und Wanne, klingt von 1 auf 0 ab.
var _recoil := 0.0


func setup(model: Dictionary, radius: float, team: Color) -> void:
	var team_material := StandardMaterial3D.new()
	team_material.albedo_color = team
	team_material.emission_enabled = true
	team_material.emission = team
	team_material.emission_energy_multiplier = 0.25

	add_child(_part(model.hull, team_material))
	_turret = Node3D.new()
	_turret.position = model.mount
	add_child(_turret)
	_gun_mesh = _part(model.turret, team_material)
	_turret.add_child(_gun_mesh)
	_muzzle = model.muzzle

	var ring := TorusMesh.new()
	ring.inner_radius = radius + 0.75
	ring.outer_radius = radius + 1.0
	ring.rings = 48
	ring.ring_segments = 4
	var ring_material := StandardMaterial3D.new()
	ring_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_material.albedo_color = Color(0.75, 1.0, 0.7)
	_ring = MeshInstance3D.new()
	_ring.mesh = ring
	_ring.material_override = ring_material
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.position.y = 0.12
	_ring.scale.y = 0.3
	_ring.visible = false
	add_child(_ring)


func _process(delta: float) -> void:
	_recoil = move_toward(_recoil, 0.0, delta * 3.0)
	_gun_mesh.position.x = -0.3 * _recoil * _recoil


## Übernimmt die Werte aus `RtsSimulation.unit_poses`. Der Turm dreht sich in der Simulation
## unabhängig von der Wanne, hier hängt er an ihr.
func apply_pose(at: Vector3, hull_rotation: float, turret_rotation: float) -> void:
	position = at
	rotation.y = hull_rotation
	_turret.rotation.y = turret_rotation - hull_rotation


func recoil() -> void:
	_recoil = 1.0


func muzzle_position() -> Vector3:
	return _turret.global_transform * _muzzle


## Ausgebranntes Fahrzeug, das nach der Zerstörung liegen bleibt.
func make_wreck() -> void:
	_ring.queue_free()
	set_process(false)
	for mesh: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		# Die Teamfarbe muss weg: Unter `material_override` bemerkt Godot nicht, wenn sie
		# freigegeben wird, und meldet beim Entfernen des Wracks „material is null“.
		for i in mesh.get_surface_override_material_count():
			mesh.set_surface_override_material(i, null)
		mesh.material_override = _burnt
	_turret.rotation += Vector3(randf_range(-0.25, 0.25), randf_range(-0.6, 0.6), randf_range(-0.2, 0.2))
	_turret.position += Vector3(randf_range(-0.6, 0.6), 0.1, randf_range(-0.6, 0.6))


func _part(mesh: ArrayMesh, team_material: Material) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	for i in mesh.get_surface_count():
		if mesh.surface_get_name(i) == "team":
			instance.set_surface_override_material(i, team_material)
	return instance


static func _burnt_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.06, 0.055, 0.05)
	material.roughness = 1.0
	return material
