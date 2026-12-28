# SPDX-License-Identifier: GPL-3.0-or-later
class_name TransportFactory
extends RefCounted
## Baut die Transportflugzeuge der Versorgungsflüge, etwa halb so groß wie in Wirklichkeit. Der
## Nullpunkt liegt im Schwerpunkt, vorne ist +x.

## Maße in Metern: Länge, Spannweite und Radius des Rumpfs, Pfeilung und Durchhang der Flügel.
## `engines` sind die Plätze der Triebwerke als Anteil der halben Spannweite, `blades` die Blätter
## der Propeller, 0 bei Strahltriebwerken. Bei `t_tail` sitzt das Höhenleitwerk oben.
const SHAPES: Dictionary[String, Dictionary] = {
	"c_17": {length = 26.5, span = 25.8, radius = 1.72, sweep = 0.45, sag = 0.7, root = 5.2, engines = [0.34, 0.6], engine = 0.72, blades = 0, t_tail = true, fin = 4.6, winglets = true, tone = Color(0.44, 0.47, 0.5)},
	"a400m": {length = 22.6, span = 21.2, radius = 1.42, sweep = 0.24, sag = 0.35, root = 3.6, engines = [0.32, 0.62], engine = 0.4, blades = 8, t_tail = true, fin = 4.0, winglets = false, tone = Color(0.36, 0.39, 0.41)},
	"y_20": {length = 23.5, span = 23.4, radius = 1.6, sweep = 0.43, sag = 0.65, root = 4.9, engines = [0.33, 0.58], engine = 0.6, blades = 0, t_tail = true, fin = 4.3, winglets = false, tone = Color(0.5, 0.53, 0.56)},
	"il_76md_90a": {length = 23.3, span = 25.2, radius = 1.22, sweep = 0.42, sag = 0.7, root = 4.4, engines = [0.27, 0.47], engine = 0.58, blades = 0, t_tail = true, fin = 4.0, winglets = false, tone = Color(0.55, 0.57, 0.57)},
	"an_26": {length = 15.2, span = 18.4, radius = 0.95, sweep = 0.06, sag = 0.12, root = 2.2, engines = [0.29], engine = 0.36, blades = 4, t_tail = false, fin = 3.1, winglets = false, tone = Color(0.43, 0.47, 0.5)},
}


## Modell eines Typs wie in `AircraftFactory.build`.
static func build(id: String, faction: int) -> Dictionary:
	var shape := SHAPES[id]
	var tone: Color = shape.tone
	var materials := VehicleFactory.paints(faction, {base = tone, second = tone, third = tone, pattern = 0})
	var kit := MeshKit.new()
	kit.mud_height = 0.0
	var model := {rotors = []}
	_fuselage(kit, shape)
	_wings(kit, shape, model, materials)
	_tail(kit, shape)
	if id == "il_76md_90a":
		# Verglaste Kanzel des Navigators unter dem Cockpit
		kit.ball(&"glass", Vector3(0.75, 0.42, 0.62), Vector3(shape.length * 0.46 - 0.85, -0.55, 0.0), 14)
	model.hull = kit.finish(materials)
	return model


static func _fuselage(kit: MeshKit, shape: Dictionary) -> void:
	var r: float = shape.radius
	var long: float = shape.length
	var front := long * 0.46
	var rear := -long * 0.54
	kit.spine(&"paint", [
		[front, -0.32 * r, 0.1 * r, 0.1 * r], [front - 0.3 * r, -0.28 * r, 0.46 * r, 0.42 * r], [front - 1.0 * r, -0.14 * r, 0.8 * r, 0.78 * r],
		[front - 2.1 * r, 0.0, 0.98 * r, r, 2.2], [rear + long * 0.34, 0.0, r, r, 2.2], [rear + long * 0.17, 0.3 * r, 0.74 * r, 0.7 * r],
		[rear + long * 0.05, 0.6 * r, 0.36 * r, 0.36 * r], [rear, 0.74 * r, 0.1 * r, 0.14 * r],
	], 0.0, 22)
	# Cockpitscheiben
	for i in 5:
		var turn := (i - 2) * 0.46
		kit.place(Transform3D(Basis(Vector3.RIGHT, turn), Vector3(front - (1.28 + absf(turn) * 0.16) * r, -0.09 * r, 0.0)))
		kit.box(&"glass", Vector3(0.5 * r, 0.1 * r, 0.36 * r), Vector3(0.0, 0.85 * r, 0.0), Vector3(0.0, 0.0, -0.33), 0.02)
	kit.place()
	# Wülste für das Fahrwerk und die Ladeluke
	for flank: float in [-1.0, 1.0]:
		kit.spine(&"paint", [
			[long * 0.12, -0.72 * r, 0.06 * r, 0.08 * r], [long * 0.08, -0.72 * r, 0.3 * r, 0.3 * r],
			[-long * 0.12, -0.72 * r, 0.32 * r, 0.3 * r], [-long * 0.18, -0.68 * r, 0.06 * r, 0.08 * r],
		], 0.86 * r * flank)
		kit.box(&"dark", Vector3(long * 0.17, 0.03, 0.05), Vector3(rear + long * 0.255, -0.6 * r, 0.56 * r * flank), Vector3(0.0, 0.06 * flank, -0.2), 0.01)
		for i in 6:
			kit.box(&"glass", Vector3(0.14, 0.16, 0.03), Vector3(front - 3.4 * r - i * long * 0.05, 0.36 * r, 0.93 * r * flank), Vector3.ZERO, 0.02)
	kit.box(&"dark", Vector3(0.05, 0.03, 1.2 * r), Vector3(rear + long * 0.35, -0.98 * r, 0.0), Vector3.ZERO, 0.01)
	for x: float in [rear + long * 0.37, front - 3.0 * r]:
		kit.spine(&"team", [[x + 0.27, 0.0, r * 0.98, r * 0.98, 2.2], [x + 0.25, 0.0, r * 1.02, r * 1.02, 2.2], [x - 0.25, 0.0, r * 1.02, r * 1.02, 2.2], [x - 0.27, 0.0, r * 0.98, r * 0.98, 2.2]], 0.0, 22)


static func _wings(kit: MeshKit, shape: Dictionary, model: Dictionary, materials: Dictionary[StringName, Material]) -> void:
	var r: float = shape.radius
	var half: float = shape.span / 2.0
	var root: float = shape.root
	var tip := root * 0.36
	var lead := root * 0.62
	var height := r * 1.02
	# Verkleidung, unter der die Flügel zusammenlaufen
	kit.spine(&"paint", [
		[lead + r * 0.8, r * 0.82, 0.12 * r, 0.1 * r], [lead + r * 0.2, r * 0.86, 0.62 * r, 0.3 * r],
		[lead - root, r * 0.86, 0.62 * r, 0.3 * r], [lead - root - r * 0.8, r * 0.82, 0.12 * r, 0.1 * r],
	])
	for flank: float in [-1.0, 1.0]:
		var at := func(share: float) -> Vector3:
			return Vector3(lead - shape.sweep * half * share, height - shape.sag * share, half * share * flank)
		var inner: Vector3 = at.call(0.0)
		var outer: Vector3 = at.call(1.0)
		kit.wing(&"paint", [inner, outer, outer - Vector3(tip, 0.0, 0.0), inner - Vector3(root, 0.0, 0.0)], 0.13 * r + 0.06)
		# Landeklappen als dunkle Fuge
		var from := inner - Vector3(root * 0.76, -0.12 * r, -0.9 * r * flank)
		var to: Vector3 = at.call(0.7) - Vector3(lerpf(root, tip, 0.7) * 0.76, -0.12 * r, 0.0)
		kit.pipe(&"dark", 0.025, [from, to], 4)
		if shape.winglets:
			kit.wing(&"paint", [outer, outer + Vector3(-tip * 0.8, 1.1, 0.25 * flank), outer + Vector3(-tip * 1.2, 1.1, 0.25 * flank), outer - Vector3(tip, 0.0, 0.0)], 0.07)
		var mark: Vector3 = at.call(0.84)
		kit.box(&"team", Vector3(tip * 0.7, 0.03, 1.5), mark + Vector3(-tip * 0.62, 0.1 * r + 0.05, 0.0), Vector3(atan(shape.sag / half) * flank, shape.sweep * 0.7 * flank, 0.0), 0.005)
		for share: float in shape.engines:
			_engine(kit, shape, at.call(share), model, materials)


static func _engine(kit: MeshKit, shape: Dictionary, at: Vector3, model: Dictionary, materials: Dictionary[StringName, Material]) -> void:
	var size: float = shape.engine
	if shape.blades == 0:
		# Mantelstromtriebwerk an einem Pylon unter dem Flügel
		var middle := at + Vector3(size * 1.1, -size * 1.35, 0.0)
		kit.box(&"paint", Vector3(size * 2.6, size * 0.8, size * 0.26), at + Vector3(-size * 0.1, -size * 0.45, 0.0), Vector3(0.0, 0.0, 0.2), 0.05)
		kit.spine(&"light", [
			[middle.x + size * 1.55, middle.y, size * 0.86, size * 0.86], [middle.x + size * 1.3, middle.y, size, size],
			[middle.x - size * 0.4, middle.y, size * 0.98, size * 0.98], [middle.x - size * 1.5, middle.y, size * 0.7, size * 0.7],
		], middle.z, 18)
		kit.tube(&"dark", size * 0.8, 0.04, middle + Vector3(size * 1.56, 0.0, 0.0), Vector3.RIGHT, -1.0, 18)
		kit.tube(&"metal", size * 0.26, size * 0.5, middle + Vector3(size * 1.6, 0.0, 0.0), Vector3.RIGHT, 0.02, 12)
		kit.tube(&"metal", size * 0.5, size * 0.9, middle - Vector3(size * 1.8, 0.0, 0.0), Vector3.LEFT, size * 0.3, 14)
		return
	var nose := at + Vector3(size * 4.2, -size * 0.25, 0.0)
	kit.spine(&"paint", [
		[nose.x, nose.y, size * 0.5, size * 0.55], [nose.x - size * 1.4, nose.y - size * 0.1, size * 0.9, size * 1.0],
		[nose.x - size * 4.4, nose.y - size * 0.1, size * 0.9, size * 1.05], [nose.x - size * 7.2, nose.y + size * 0.1, size * 0.35, size * 0.4],
	], at.z, 16)
	kit.box(&"dark", Vector3(0.05, size * 0.36, size * 0.9), Vector3(nose.x - size * 0.25, nose.y - size * 0.75, at.z), Vector3.ZERO, 0.02)
	var propeller := MeshKit.new()
	propeller.mud_height = 0.0
	var reach := size * 3.4
	propeller.tube(&"dark", size * 0.46, size * 1.1, Vector3(size * 0.4, 0.0, 0.0), Vector3.RIGHT, size * 0.08, 14)
	for i in shape.blades:
		propeller.place(Transform3D(Basis(Vector3.RIGHT, i * TAU / shape.blades), Vector3.ZERO))
		propeller.box(&"dark", Vector3(0.05, reach * 0.88, reach * 0.13), Vector3(0.0, reach * 0.54, 0.0), Vector3(0.0, 0.55, 0.0), 0.01)
		propeller.box(&"lamp", Vector3(0.055, reach * 0.06, reach * 0.131), Vector3(0.0, reach * 0.95, 0.0), Vector3(0.0, 0.55, 0.0), 0.01)
	model.rotors.append({mesh = propeller.finish(materials), at = nose, axis = Vector3.RIGHT, rate = 6.7, reach = reach})


static func _tail(kit: MeshKit, shape: Dictionary) -> void:
	var r: float = shape.radius
	var long: float = shape.length
	var rear := -long * 0.54
	var top: float = r + shape.fin
	var span: float = shape.span * 0.19
	kit.wing(&"paint", [
		Vector3(rear + long * 0.2, r * 0.86, 0.0), Vector3(rear + long * 0.05, top, 0.0), Vector3(rear - long * 0.04, top, 0.0), Vector3(rear + long * 0.02, r * 0.72, 0.0),
	], 0.2 * r)
	kit.box(&"team", Vector3(long * 0.1, 0.55, 0.23 * r), Vector3(rear + long * 0.035, top - 0.75, 0.0), Vector3.ZERO, 0.01)
	var foot := Vector3(rear + long * 0.09, top, 0.0) if shape.t_tail else Vector3(rear + long * 0.13, r * 0.62, 0.0)
	var chord := long * 0.11
	for flank: float in [-1.0, 1.0]:
		var end := foot + Vector3(-span * (0.5 if shape.t_tail else 0.12), 0.0 if shape.t_tail else 0.45, span * flank)
		kit.wing(&"paint", [foot, end, end - Vector3(chord * 0.45, 0.0, 0.0), foot - Vector3(chord, 0.0, 0.0)], 0.1 * r + 0.04)
	if shape.t_tail:
		kit.spine(&"paint", [[foot.x + 0.7, top, 0.05, 0.05], [foot.x, top, 0.18, 0.16], [foot.x - chord, top, 0.14, 0.14], [foot.x - chord - 0.5, top, 0.03, 0.03]], 0.0, 10)
	else:
		kit.wing(&"paint", [Vector3(rear + long * 0.14, 0.1, 0.0), Vector3(rear + long * 0.07, -0.55, 0.0), Vector3(rear + long * 0.01, -0.55, 0.0), Vector3(rear + long * 0.02, 0.3, 0.0)], 0.07)
