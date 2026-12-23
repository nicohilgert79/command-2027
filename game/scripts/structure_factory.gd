# SPDX-License-Identifier: GPL-3.0-or-later
class_name StructureFactory
extends RefCounted
## Platzhaltermodelle für Gebäude und Lager. Das Tor liegt vorne, also bei +z, denn dort lässt
## die Simulation neue Fahrzeuge herausfahren.

const CELL := Battlefield.CELL
const GATE := Vector2(5.2, 4.2)

static var _crate: ArrayMesh


## Modell eines Gebäudes: `pad` bleibt stehen, `body` wächst beim Bau heraus, `scaffold` ist nur
## währenddessen zu sehen. `size` ist die Fläche in Metern.
static func build(id: String, size: Vector2, faction: int) -> Dictionary:
	var materials := _materials(VehicleFactory.PAINT[faction])
	var kit := MeshKit.new()
	var height := 0.0
	match id:
		"headquarters":
			height = _headquarters(kit, size)
		"supply_centre":
			height = _supply_centre(kit, size)
		"power_plant":
			height = _power_plant(kit, size)
		"vehicle_factory":
			height = _vehicle_factory(kit, size)
	return {
		pad = _pad(size).finish(materials),
		body = kit.finish(materials),
		scaffold = _scaffold(size, height).finish(materials),
		height = height,
		size = size,
	}


static func depot_yard(size: Vector2) -> ArrayMesh:
	var kit := _pad(size)
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			var corner := Vector3(x * (size.x / 2.0 - 0.6), 0.0, z * (size.y / 2.0 - 0.6))
			kit.tube(&"metal", 0.09, 5.5, corner + Vector3.UP * 2.75, Vector3.UP, 0.07, 6)
			kit.box(&"glass", Vector3(0.7, 0.25, 0.35), corner + Vector3(-x * 0.3, 5.5, 0.0))
	return kit.finish(_materials(Color(0.45, 0.43, 0.36)))


static func crate() -> ArrayMesh:
	if not _crate:
		var kit := MeshKit.new()
		kit.box(&"wood", Vector3(1.3, 0.95, 1.3), Vector3(0.0, 0.58, 0.0))
		for z: float in [-0.5, 0.5]:
			kit.box(&"pallet", Vector3(1.35, 0.12, 0.2), Vector3(0.0, 0.06, z))
		for x: float in [-0.35, 0.35]:
			kit.box(&"strap", Vector3(0.09, 0.98, 1.34), Vector3(x, 0.58, 0.0))
		_crate = kit.finish({
			&"wood": _material(Color(0.5, 0.43, 0.27)),
			&"pallet": _material(Color(0.33, 0.25, 0.15)),
			&"strap": _material(Color(0.2, 0.22, 0.18)),
		})
	return _crate


## Rechteckiger Rahmen am Boden, zeigt die Auswahl an.
static func frame(size: Vector2) -> ArrayMesh:
	var kit := MeshKit.new()
	for side: float in [-0.5, 0.5]:
		kit.box(&"line", Vector3(size.x + 0.3, 0.08, 0.3), Vector3(0.0, 0.0, size.y * side))
		kit.box(&"line", Vector3(0.3, 0.08, size.y + 0.3), Vector3(size.x * side, 0.0, 0.0))
	return kit.finish({&"line": _material(Color.WHITE)})


static func _materials(paint: Color) -> Dictionary[StringName, Material]:
	return {
		&"concrete": _material(Color(0.5, 0.49, 0.46)),
		&"wall": _material(paint.lerp(Color(0.62, 0.6, 0.55), 0.55)),
		&"roof": _material(paint.lerp(Color(0.33, 0.34, 0.33), 0.6)),
		&"paint": _material(paint),
		&"dark": _material(Color(0.05, 0.05, 0.05)),
		&"metal": _material(Color(0.3, 0.31, 0.32), 0.5, 0.6),
		&"glass": _material(Color(0.1, 0.17, 0.22), 0.15, 0.4),
		&"stripe": _material(Color(0.85, 0.65, 0.12)),
		&"team": _material(Color.WHITE, 0.6),
	}


static func _material(color: Color, roughness := 0.9, metallic := 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	material.metallic = metallic
	return material


static func _pad(size: Vector2) -> MeshKit:
	var kit := MeshKit.new()
	kit.box(&"concrete", Vector3(size.x, 0.3, size.y), Vector3.ZERO)
	return kit


## Halle, die vorne ein offenes Tor hat und innen hohl ist, damit Fahrzeuge herausfahren können.
static func _hall(kit: MeshKit, at: Vector3, size: Vector3) -> void:
	var wing := (size.x - GATE.x) / 2.0
	var front := at.z + size.z / 2.0
	for side: float in [-1.0, 1.0]:
		var x := at.x + side * (GATE.x + wing) / 2.0
		kit.box(&"wall", Vector3(wing, size.y, size.z), Vector3(x, size.y / 2.0, at.z))
		# Warnstreifen links und rechts vom Tor
		kit.box(&"stripe", Vector3(0.35, GATE.y, 0.1),
			Vector3(at.x + side * (GATE.x / 2.0 + 0.2), GATE.y / 2.0, front + 0.03))
	kit.box(&"wall", Vector3(GATE.x, size.y - GATE.y, size.z),
		Vector3(at.x, (size.y + GATE.y) / 2.0, at.z))
	kit.box(&"wall", Vector3(GATE.x, GATE.y, 0.5), Vector3(at.x, GATE.y / 2.0, at.z - size.z / 2.0 + 0.25))
	kit.box(&"dark", Vector3(GATE.x, 0.05, size.z - 0.5), Vector3(at.x, 0.18, at.z + 0.2))
	kit.box(&"metal", Vector3(GATE.x + 0.6, 0.5, 0.4), Vector3(at.x, GATE.y + 0.25, front + 0.1))
	kit.box(&"team", Vector3(size.x * 0.98, 0.45, 0.12), Vector3(at.x, size.y - 0.55, front + 0.04))


static func _windows(kit: MeshKit, from: Vector3, to: Vector3, count: int) -> void:
	for i in count:
		var at := from.lerp(to, i / maxf(count - 1.0, 1.0))
		kit.box(&"glass", Vector3(0.95, 0.75, 0.08), at)


static func _headquarters(kit: MeshKit, size: Vector2) -> float:
	var hall := Vector3(size.x * 0.84, 5.4, size.y * 0.72)
	_hall(kit, Vector3(0.0, 0.0, 0.4), hall)
	var front := 0.4 + hall.z / 2.0
	for side: float in [-1.0, 1.0]:
		_windows(kit, Vector3(side * 3.8, 2.6, front + 0.03), Vector3(side * 7.4, 2.6, front + 0.03), 3)
	# Obergeschoss mit Lagezentrum
	var upper := Vector3(size.x * 0.5, 3.2, size.y * 0.42)
	var at := Vector3(-size.x * 0.1, hall.y + upper.y / 2.0, -1.4)
	kit.box(&"wall", upper, at)
	kit.box(&"roof", Vector3(upper.x + 0.5, 0.3, upper.z + 0.5), at + Vector3.UP * (upper.y / 2.0 + 0.1))
	kit.box(&"glass", Vector3(upper.x * 0.92, 0.9, 0.1), at + Vector3(0.0, 0.3, upper.z / 2.0 + 0.02))
	kit.box(&"roof", Vector3(hall.x + 0.4, 0.3, hall.z + 0.4), Vector3(0.0, hall.y + 0.1, 0.4))
	# Satellitenschüssel und Funkmast
	var dish := Vector3(size.x * 0.3, hall.y + 0.2, -2.0)
	kit.tube(&"metal", 0.22, 1.6, dish + Vector3.UP * 0.8, Vector3.UP)
	kit.tube(&"concrete", 0.25, 0.8, dish + Vector3(0.0, 2.0, 0.3), Vector3(0.3, 0.6, 1.0), 1.7, 16)
	var mast := Vector3(-size.x * 0.36, hall.y, -size.y * 0.24)
	kit.tube(&"metal", 0.16, 8.0, mast + Vector3.UP * 4.0, Vector3.UP, 0.05, 6)
	for i in 3:
		kit.box(&"metal", Vector3(1.6 - i * 0.4, 0.07, 0.07), mast + Vector3.UP * (4.4 + i * 1.3))
	for x: float in [2.5, 4.6]:
		kit.box(&"metal", Vector3(1.4, 0.8, 1.4), Vector3(x, hall.y + 0.6, 4.2))
	return hall.y + 8.2


static func _supply_centre(kit: MeshKit, size: Vector2) -> float:
	var hall := Vector3(size.x * 0.62, 5.6, size.y * 0.7)
	var at := Vector3(0.0, 0.0, 0.6)
	_hall(kit, at, hall)
	# Flaches Tonnendach aus drei Schrägen
	kit.side_profile(&"roof", [
		Vector2(-hall.x / 2.0 - 0.3, hall.y), Vector2(hall.x / 2.0 + 0.3, hall.y),
		Vector2(hall.x * 0.3, hall.y + 1.5), Vector2(-hall.x * 0.3, hall.y + 1.5),
	], hall.z + 0.6, at.z)
	# Container auf beiden Seiten
	for side: float in [-1.0, 1.0]:
		var x := side * size.x * 0.41
		for i in 3:
			var paint: StringName = [&"paint", &"team", &"roof"][(i + int(side > 0.0)) % 3]
			var stacked := 1 if i == 1 else 0
			for level in stacked + 1:
				kit.box(paint if level == 0 else &"metal", Vector3(2.5, 2.4, 4.4),
					Vector3(x, 1.35 + level * 2.45, -5.4 + i * 5.0))
	# Portalkran
	for x: float in [-hall.x * 0.42, hall.x * 0.42]:
		kit.tube(&"stripe", 0.16, 4.6, Vector3(x, hall.y + 2.2, -3.0), Vector3.UP, 0.16, 6)
	kit.box(&"stripe", Vector3(hall.x * 1.3, 0.4, 0.5), Vector3(0.0, hall.y + 4.5, -3.0))
	kit.box(&"metal", Vector3(1.0, 0.7, 0.9), Vector3(2.2, hall.y + 4.1, -3.0))
	return hall.y + 5.0


## Gasturbinenkraftwerk: zwei Turbinen mit Kaminen, davor die Umspannanlage.
static func _power_plant(kit: MeshKit, size: Vector2) -> float:
	for side: float in [-1.0, 1.0]:
		var x := side * size.x * 0.22
		kit.box(&"wall", Vector3(5.4, 3.6, 10.0), Vector3(x, 1.95, -2.6))
		kit.box(&"roof", Vector3(5.7, 0.25, 10.3), Vector3(x, 3.85, -2.6))
		kit.box(&"team", Vector3(5.45, 0.4, 0.1), Vector3(x, 3.3, 2.44))
		kit.box(&"dark", Vector3(4.2, 2.0, 0.12), Vector3(x, 1.7, 2.43))
		# Ansaugung mit Lamellen und Abgaskamin
		kit.box(&"metal", Vector3(3.6, 2.2, 3.0), Vector3(x, 5.0, 0.4))
		for i in 5:
			kit.box(&"dark", Vector3(3.2, 0.16, 0.08), Vector3(x, 4.3 + i * 0.36, 1.93))
		kit.tube(&"metal", 1.25, 8.5, Vector3(x, 7.0, -5.6), Vector3.UP, 1.05, 18)
		kit.tube(&"stripe", 1.12, 0.5, Vector3(x, 10.4, -5.6), Vector3.UP, 1.08, 18)
		kit.tube(&"dark", 0.9, 0.12, Vector3(x, 11.26, -5.6), Vector3.UP, 0.9, 18)
	for i in 3:
		var at := Vector3((i - 1) * 4.6, 0.0, 6.0)
		kit.box(&"metal", Vector3(2.4, 2.0, 1.9), at + Vector3.UP * 1.15)
		for j in 3:
			kit.tube(&"concrete", 0.14, 1.1, at + Vector3((j - 1) * 0.7, 2.7, 0.0), Vector3.UP, 0.1, 8)
		for fin in 6:
			kit.box(&"dark", Vector3(0.06, 1.5, 0.35), at + Vector3(-1.0 + fin * 0.4, 1.15, 1.05))
	for x: float in [-7.6, 7.6]:
		kit.tube(&"metal", 0.16, 7.0, Vector3(x, 3.5, 7.4), Vector3.UP, 0.1, 6)
	kit.box(&"metal", Vector3(15.4, 0.16, 0.16), Vector3(0.0, 6.6, 7.4))
	return 11.4


static func _vehicle_factory(kit: MeshKit, size: Vector2) -> float:
	var hall := Vector3(size.x * 0.88, 6.2, size.y * 0.74)
	var at := Vector3(0.0, 0.0, 0.6)
	_hall(kit, at, hall)
	# Sheddach mit Oberlichtern
	var bays := 5
	var width := hall.x / bays
	for i in bays:
		var left := -hall.x / 2.0 + i * width
		kit.side_profile(&"roof", [
			Vector2(left, hall.y), Vector2(left + width, hall.y), Vector2(left + width, hall.y + 0.5),
			Vector2(left + 0.3, hall.y + 2.2), Vector2(left, hall.y + 2.2),
		], hall.z, at.z)
		kit.box(&"glass", Vector3(0.08, 1.2, hall.z * 0.9), Vector3(left - 0.03, hall.y + 1.35, at.z))
	for x: float in [-hall.x * 0.32, hall.x * 0.32]:
		_windows(kit, Vector3(x - 2.4, 3.4, at.z + hall.z / 2.0 + 0.03),
			Vector3(x + 2.4, 3.4, at.z + hall.z / 2.0 + 0.03), 4)
	for i in 2:
		var chimney := Vector3(-hall.x * 0.38 + i * 2.3, 0.0, -hall.z / 2.0 - 0.5)
		kit.tube(&"concrete", 0.75, 12.0, chimney + Vector3.UP * 6.0, Vector3.UP, 0.55)
		kit.tube(&"team", 0.63, 0.7, chimney + Vector3.UP * 10.6, Vector3.UP, 0.61)
	return 12.2


## Stangen und Laufstege rund um die Baustelle.
static func _scaffold(size: Vector2, height: float) -> MeshKit:
	var kit := MeshKit.new()
	var top := minf(height, 8.0)
	var half := size * 0.47
	var poles := 5
	for i in poles:
		var share := i / (poles - 1.0) * 2.0 - 1.0
		for side: float in [-1.0, 1.0]:
			for at: Vector2 in [Vector2(share * half.x, side * half.y), Vector2(side * half.x, share * half.y)]:
				kit.tube(&"metal", 0.09, top, Vector3(at.x, top / 2.0, at.y), Vector3.UP, 0.09, 5)
	for level in [0.45, 0.95]:
		for side: float in [-1.0, 1.0]:
			kit.box(&"stripe", Vector3(half.x * 2.0, 0.14, 0.5), Vector3(0.0, top * level, side * half.y))
			kit.box(&"stripe", Vector3(0.5, 0.14, half.y * 2.0), Vector3(side * half.x, top * level, 0.0))
	return kit
