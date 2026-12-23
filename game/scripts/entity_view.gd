# SPDX-License-Identifier: GPL-3.0-or-later
class_name EntityView
extends Node3D
## Gemeinsamkeiten von Fahrzeugen, Gebäuden und Nachschublagern.

const TEAM_COLORS: Array[Color] = [Color(0.2, 0.55, 1.0), Color(0.95, 0.25, 0.15)]

## Ein Material für alles Ausgebrannte.
static var _burnt := _burnt_material()

## Kennung in der Simulation.
var id: int
## -1: gehört niemandem.
var player := -1
## Index in den Typen der Simulation und die Eigenschaften dieses Typs.
var kind := -1
var type := {}
## Zustand von 0 bis 1.
var health := 1.0

var selected := false:
	set(value):
		selected = value
		_marker.visible = value

## Zeigt die Auswahl an. Legt die abgeleitete Klasse an.
var _marker: MeshInstance3D


static func _burnt_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.06, 0.055, 0.05)
	material.roughness = 1.0
	return material


func _add_marker(mesh: Mesh) -> void:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(0.75, 1.0, 0.7)
	_marker = MeshInstance3D.new()
	_marker.mesh = mesh
	_marker.material_override = material
	_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_marker.position.y = 0.12
	_marker.visible = false
	add_child(_marker)


## Mesh, dessen Fläche `team` die Farbe des Spielers trägt.
func _part(mesh: ArrayMesh) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	for i in mesh.get_surface_count():
		if mesh.surface_get_name(i) == "team":
			instance.set_surface_override_material(i, _team_material())
	return instance


func _team_material() -> StandardMaterial3D:
	var color := TEAM_COLORS[player] if player >= 0 else Color(0.8, 0.75, 0.6)
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 0.25
	return material


func _burn(root: Node3D) -> void:
	for mesh: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		# Die Teamfarbe muss weg: Unter `material_override` bemerkt Godot nicht, wenn sie
		# freigegeben wird, und meldet beim Entfernen „material is null“.
		for i in mesh.get_surface_override_material_count():
			mesh.set_surface_override_material(i, null)
		mesh.material_override = _burnt
