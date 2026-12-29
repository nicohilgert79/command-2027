# SPDX-License-Identifier: GPL-3.0-or-later
class_name BuildingSite
extends RefCounted
## Werkstück von `StructureFactory`: der feste Körper eines Gebäudes und alles, was daran hängt oder
## sich daran bewegt. Das Tor liegt vorne, also bei +z.

## Bildfläche einer Fahne in Streifen
const FLAG_STRIPS := 10

var kit := MeshKit.new()
## Fläche in Metern
var size: Vector2
var faction: int
## Kamine
var smoke: Array[Vector3] = []
## Hier wird geschweißt, solange das Gebäude fertigt.
var sparks: Array[Vector3] = []
## Arbeitslicht, das nur brennt, solange das Gebäude arbeitet
var lamps: Array[Vector3] = []
## Bewegliche Teile: `mesh`, Drehpunkt `at`, Achse `axis` und Dauer `period` in Sekunden. Mit `reach`
## pendelt das Teil um diesen Winkel, sonst dreht es sich. `way` verschiebt es hin und her. `when`
## ist `built` (sobald fertig), `powered` (nur mit Strom) oder `busy` (nur während der Fertigung).
var movers: Array[Dictionary] = []

var _coats: Dictionary[StringName, Material]


func _init(area: Vector2, nation: int, coats: Dictionary[StringName, Material]) -> void:
	size = area
	faction = nation
	_coats = coats


## Leeres Netz für ein bewegliches Teil, sein Nullpunkt ist der Drehpunkt.
static func part() -> MeshKit:
	var piece := MeshKit.new()
	piece.mud_height = 0.0
	return piece


func spin(piece: MeshKit, at: Vector3, period: float, axis := Vector3.UP, when := &"powered") -> void:
	movers.append({mesh = piece.finish(_coats), at = at, axis = axis, period = period, reach = 0.0, way = Vector3.ZERO, when = when})


func sway(piece: MeshKit, at: Vector3, reach: float, period: float, axis := Vector3.UP, when := &"powered") -> void:
	movers.append({mesh = piece.finish(_coats), at = at, axis = axis, period = period, reach = reach, way = Vector3.ZERO, when = when})


func shift(piece: MeshKit, at: Vector3, way: Vector3, period: float, when := &"powered") -> void:
	movers.append({mesh = piece.finish(_coats), at = at, axis = Vector3.UP, period = period, reach = 0.0, way = way, when = when})


## Höchster Punkt, auch der beweglichen Teile.
func height() -> float:
	var top := kit.top()
	for mover in movers:
		var box: AABB = mover.mesh.get_aabb()
		var rise := box.end.y if mover.axis == Vector3.UP else maxf(box.size.y, box.size.x) / 2.0
		top = maxf(top, mover.at.y + rise)
	return top


## Fahnenmast bei `foot`. Ohne `national` trägt die Fahne die Farbe des Spielers.
func flag(foot: Vector3, tall: float, cloth := Vector2(2.4, 1.5), national := true) -> void:
	kit.firm = true
	kit.tube(&"steel", 0.075, tall, foot + Vector3.UP * tall / 2.0, Vector3.UP, 0.045, 8)
	kit.ball(&"stripe", Vector3.ONE * 0.12, foot + Vector3.UP * (tall + 0.05), 8)
	kit.tube(&"concrete", 0.45, 0.4, foot + Vector3.UP * 0.3, Vector3.UP, 0.38, 10)
	kit.firm = false
	var mesh := _cloth(cloth)
	mesh.surface_set_name(0, "flag" if national else "team")
	mesh.surface_set_material(0, _coats[&"flag" if national else &"team"])
	movers.append({
		mesh = mesh, at = foot + Vector3(0.06, tall - 0.12, 0.0), axis = Vector3.UP, period = 17.0, reach = 0.3,
		way = Vector3.ZERO, when = &"built",
	})


static func _cloth(cloth: Vector2) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var picture := PackedVector2Array()
	var loose := PackedVector2Array()
	var order := PackedInt32Array()
	for i in FLAG_STRIPS + 1:
		var share := i / float(FLAG_STRIPS)
		for low in 2:
			points.append(Vector3(share * cloth.x, -low * cloth.y, 0.0))
			normals.append(Vector3.BACK)
			picture.append(Vector2(share, low))
			loose.append(Vector2(share, 0.0))
		if i < FLAG_STRIPS:
			var first := i * 2
			order.append_array([first, first + 2, first + 1, first + 1, first + 2, first + 3])
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = picture
	arrays[Mesh.ARRAY_TEX_UV2] = loose
	arrays[Mesh.ARRAY_INDEX] = order
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
