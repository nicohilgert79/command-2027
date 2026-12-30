# SPDX-License-Identifier: GPL-3.0-or-later
class_name EntityView
extends Node3D
## Gemeinsamkeiten von Fahrzeugen, Gebäuden und Nachschublagern.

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
## So viele Sekunden lang wird es noch ausgebessert oder behandelt.
var mending := 0.0
## Merkposten für `Effects`: Pausen bis zum nächsten Rauch und zum nächsten Funken
var fume := 0.0
var spark := 0.0

var selected := false:
	set(value):
		selected = value
		_marker.visible = value

## Zeigt die Auswahl an. Legt die abgeleitete Klasse an.
var _marker: MeshInstance3D


## Steht es und ist fertig gebaut?
func is_complete() -> bool:
	return true


## Stellen, aus denen es qualmt, in der Welt
func wounds() -> Array[Vector3]:
	return []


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


func _team_material() -> Material:
	var color := Sides.color(player)
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 0.25
	return material


## Schwärzt alles bis auf die Flächen in `keep`.
func _burn(root: Node3D, keep: Array[StringName] = []) -> void:
	for mesh: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		for i in mesh.get_surface_override_material_count():
			if mesh.mesh.surface_get_name(i) not in keep:
				mesh.set_surface_override_material(i, _burnt)
