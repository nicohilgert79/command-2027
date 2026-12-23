# SPDX-License-Identifier: GPL-3.0-or-later
class_name VehicleFactory
extends RefCounted
## Platzhaltermodelle aus einfachen Körpern. Maße und Umrisse sind an den Vorbildern
## orientiert, damit man die Typen schon jetzt an der Silhouette erkennt. Später ersetzen
## glTF-Modelle aus Blender diese Klasse.

## Tarnfarbe je Fraktion, in der Reihenfolge von `Faction` im Simulationskern.
const PAINT: Array[Color] = [
	Color(0.55, 0.47, 0.33), Color(0.29, 0.34, 0.23), Color(0.42, 0.43, 0.27), Color(0.31, 0.36, 0.27)
]

## Länge, Höhe der Wanne und Breite in Metern, dazu Laufrollen und Turm. `turret` ist die
## rechte Hälfte der Draufsicht, von vorne nach hinten.
const SHAPES: Dictionary[String, Dictionary] = {
	"m1a2_sepv3": {
		size = Vector3(7.9, 1.45, 3.66), wheels = 7, turret_x = 0.2, turret_height = 0.85,
		turret = [
			Vector2(2.3, 0.0), Vector2(2.25, 0.75), Vector2(1.7, 1.7), Vector2(-1.2, 1.75),
			Vector2(-3.0, 1.45), Vector2(-3.0, 0.0),
		],
		taper = 0.86, gun = 5.0, calibre = 0.12,
	},
	"leopard_2a7v": {
		size = Vector3(7.7, 1.5, 3.75), wheels = 7, turret_x = 0.1, turret_height = 0.95,
		turret = [
			Vector2(3.1, 0.0), Vector2(2.9, 0.35), Vector2(1.5, 1.55), Vector2(-1.4, 1.6),
			Vector2(-3.2, 1.35), Vector2(-3.2, 0.0),
		],
		taper = 0.9, gun = 5.9, calibre = 0.12,
	},
	"type_99a": {
		size = Vector3(7.6, 1.35, 3.5), wheels = 6, turret_x = 0.2, turret_height = 0.85,
		turret = [
			Vector2(2.7, 0.0), Vector2(2.5, 0.5), Vector2(1.2, 1.65), Vector2(-1.0, 1.6),
			Vector2(-2.5, 1.15), Vector2(-2.5, 0.0),
		],
		taper = 0.84, gun = 5.4, calibre = 0.125,
	},
	"t_90m": {
		size = Vector3(6.9, 1.25, 3.78), wheels = 6, turret_x = 0.3, turret_height = 0.75,
		turret = [
			Vector2(1.9, 0.0), Vector2(1.7, 0.7), Vector2(0.7, 1.6), Vector2(-0.8, 1.55),
			Vector2(-1.7, 1.2), Vector2(-2.5, 1.1), Vector2(-2.5, 0.0),
		],
		taper = 0.76, gun = 5.4, calibre = 0.125,
	},
	"m2a4": {
		size = Vector3(6.55, 1.95, 3.6), wheels = 6, turret_x = 0.1, turret_height = 0.75,
		turret = [
			Vector2(1.2, 0.0), Vector2(1.1, 0.6), Vector2(0.3, 1.1), Vector2(-1.2, 1.05),
			Vector2(-1.3, 0.0),
		],
		taper = 0.85, gun = 2.4, calibre = 0.06, launcher = -1.25,
	},
	"puma": {
		size = Vector3(7.6, 2.05, 3.9), wheels = 5, turret_x = 0.3, turret_height = 0.7,
		turret = [
			Vector2(1.0, 0.0), Vector2(0.9, 0.5), Vector2(0.1, 0.85), Vector2(-1.4, 0.8),
			Vector2(-1.5, 0.0),
		],
		taper = 0.8, gun = 3.0, calibre = 0.07, launcher = -1.0,
	},
	"zbd_04a": {
		size = Vector3(7.2, 1.7, 3.2), wheels = 6, turret_x = -0.1, turret_height = 0.65,
		turret = [
			Vector2(1.4, 0.0), Vector2(1.2, 0.6), Vector2(0.3, 1.15), Vector2(-1.1, 1.05),
			Vector2(-1.5, 0.0),
		],
		taper = 0.75, gun = 3.0, calibre = 0.1, twin = true,
	},
	"bmp_3": {
		size = Vector3(7.1, 1.6, 3.2), wheels = 6, turret_x = 0.6, turret_height = 0.6,
		turret = [
			Vector2(1.2, 0.0), Vector2(1.0, 0.65), Vector2(0.3, 1.15), Vector2(-0.7, 1.1),
			Vector2(-1.2, 0.0),
		],
		taper = 0.68, gun = 3.2, calibre = 0.1, twin = true,
	},
}


## Modell eines Typs: `hull` und `turret` als Mesh, `mount` als Drehpunkt des Turms und
## `muzzle` als Mündung im System des Turms.
static func build(id: String, faction: int) -> Dictionary:
	var shape: Dictionary = SHAPES[id]
	var size: Vector3 = shape.size
	var materials := _materials(PAINT[faction])
	var mount := Vector3(shape.turret_x, size.y, 0.0)
	return {
		hull = _hull(size, shape.wheels).finish(materials),
		turret = _turret(shape).finish(materials),
		mount = mount,
		muzzle = Vector3(shape.gun, shape.turret_height * 0.5, 0.0),
	}


static func _materials(paint: Color) -> Dictionary[StringName, Material]:
	return {
		&"paint": _material(paint, 0.85),
		&"shade": _material(paint.darkened(0.28), 0.9),
		&"light": _material(paint.lightened(0.12), 0.8),
		&"track": _material(Color(0.09, 0.09, 0.09), 0.95),
		&"metal": _material(Color(0.16, 0.17, 0.17), 0.5, 0.6),
		&"glass": _material(Color(0.05, 0.09, 0.12), 0.1, 0.3),
		&"team": _material(Color.WHITE, 0.6),
	}


static func _material(color: Color, roughness: float, metallic := 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	material.metallic = metallic
	return material


static func _hull(size: Vector3, wheels: int) -> MeshKit:
	var kit := MeshKit.new()
	var front := size.x / 2.0
	var track := size.z * 0.17
	var side := (size.z - track) / 2.0
	var track_height := minf(1.0, size.y * 0.66)
	# Wanne zwischen den Ketten mit schräger Front
	kit.side_profile(&"paint", [
		Vector2(-front, 0.55), Vector2(-front * 0.94, 0.4), Vector2(front * 0.8, 0.4),
		Vector2(front, 0.85), Vector2(front * 0.52, size.y), Vector2(-front, size.y),
	], size.z - track * 2.0)
	for z: float in [-side, side]:
		var outer := z + signf(z) * track * 0.5
		kit.side_profile(&"track", [
			Vector2(-front * 0.8, 0.0), Vector2(front * 0.74, 0.0), Vector2(front * 0.97, 0.45),
			Vector2(front * 0.95, track_height * 0.9), Vector2(-front * 0.97, track_height * 0.9),
			Vector2(-front * 0.97, 0.5),
		], track * 0.92, z)
		# Kettenabdeckung und Schürze
		kit.side_profile(&"paint", [
			Vector2(-front, track_height), Vector2(front * 0.97, track_height),
			Vector2(front * 0.55, size.y * 0.985), Vector2(-front, size.y * 0.985),
		], track, z)
		kit.box(&"shade", Vector3(size.x * 0.86, track_height * 0.5, 0.06),
			Vector3(-size.x * 0.02, track_height * 0.86, outer))
		for i in wheels:
			var x := lerpf(-front * 0.7, front * 0.66, i / (wheels - 1.0))
			kit.tube(&"shade", 0.33, 0.12, Vector3(x, 0.36, outer - signf(z) * 0.02), Vector3.BACK)
		kit.box(&"glass", Vector3(0.08, 0.14, 0.3), Vector3(front * 0.88, track_height * 1.02, z))
	# Motorabdeckung, Luken und Abschleppseile lockern die Flächen auf
	kit.box(&"shade", Vector3(size.x * 0.2, 0.06, size.z * 0.5), Vector3(-front * 0.74, size.y + 0.02, 0.0))
	for i in 4:
		kit.box(&"track", Vector3(0.09, 0.05, size.z * 0.44),
			Vector3(-front * 0.88 + i * 0.32, size.y + 0.05, 0.0))
	kit.tube(&"shade", 0.32, 0.08, Vector3(front * 0.42, size.y + 0.03, size.z * 0.17), Vector3.UP)
	# Erkennungsstreifen des Spielers
	kit.box(&"team", Vector3(0.32, 0.05, size.z * 0.62), Vector3(-front * 0.45, size.y + 0.04, 0.0))
	return kit


static func _turret(shape: Dictionary) -> MeshKit:
	var kit := MeshKit.new()
	var half := PackedVector2Array(shape.turret)
	var height: float = shape.turret_height
	var taper: float = shape.taper
	var gun: float = shape.gun
	var calibre: float = shape.calibre
	var nose := half[0].x
	var back := half[-1].x
	var width := 0.0
	for point in half:
		width = maxf(width, point.y)

	kit.plan(&"shade", half, 0.0, height * 0.18, 0.98)
	kit.plan(&"paint", half, height * 0.14, height, taper)
	# Kanone mit Blende und Rauchabsauger
	var line := height * 0.5
	var start := nose * 0.7
	kit.box(&"shade", Vector3(0.7, height * 0.5, width * 0.5), Vector3(nose * 0.88, line, 0.0))
	kit.tube(&"paint", calibre * 1.15, gun - start, Vector3((gun + start) / 2.0, line, 0.0),
		Vector3.RIGHT, calibre * 0.95)
	kit.tube(&"metal", calibre * 1.2, calibre * 2.0, Vector3(gun, line, 0.0), Vector3.RIGHT)
	if calibre > 0.11:
		kit.tube(&"shade", calibre * 1.7, 0.75, Vector3(lerpf(nose, gun, 0.45), line, 0.0), Vector3.RIGHT)
	if shape.get("twin", false):
		kit.tube(&"metal", 0.05, gun - start, Vector3((gun + start) / 2.0, line, 0.26), Vector3.RIGHT)
	if shape.has("launcher"):
		var z: float = shape.launcher
		kit.box(&"light", Vector3(1.3, 0.42, 0.36), Vector3(-0.1, height * 0.75, z))
		for offset: float in [-0.09, 0.09]:
			kit.tube(&"track", 0.07, 0.04, Vector3(0.56, height * 0.75, z + offset), Vector3.RIGHT)
	# Optik, Luken, Staukörbe und Antennen
	kit.box(&"light", Vector3(0.45, 0.4, 0.4), Vector3(0.35, height + 0.18, width * 0.42))
	kit.box(&"glass", Vector3(0.04, 0.22, 0.28), Vector3(0.58, height + 0.2, width * 0.42))
	kit.tube(&"shade", 0.36, 0.16, Vector3(-0.35, height + 0.07, width * 0.38), Vector3.UP)
	kit.tube(&"shade", 0.32, 0.1, Vector3(-0.35, height + 0.04, -width * 0.4), Vector3.UP)
	kit.box(&"metal", Vector3(1.0, 0.07, 0.07), Vector3(0.15, height + 0.3, -width * 0.4))
	kit.box(&"shade", Vector3(0.5, height * 0.55, width * 1.3), Vector3(back + 0.05, height * 0.5, 0.0))
	for z: float in [-width * 0.6, width * 0.6]:
		kit.tube(&"metal", 0.02, 2.0, Vector3(back * 0.8, height + 1.0, z), Vector3(-0.12, 1.0, 0.0), 0.008, 5)
	kit.box(&"team", Vector3(0.3, 0.05, width * 1.1), Vector3(back * 0.55, height + 0.025, 0.0))
	return kit
