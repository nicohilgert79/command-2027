# SPDX-License-Identifier: GPL-3.0-or-later
class_name ReconFactory
extends RefCounted
## Baut Spähwagen, Artillerieradare, Störsender und die Drohnen der Drohnentrupps.
##
## Ihr Gerät ist ein eigenes Teil, das die Einheit erst im Stand ausfährt: `rig` mit `mesh`, dem
## Drehpunkt `at`, dem Hub `lift` in Metern, `fold` als Winkel, um den es im Fahren nach vorn oder
## hinten geklappt ist, und `sweep` als Winkel, um den es im Betrieb hin- und herschwenkt. Mit `on_turret` sitzt es auf dem Turm.

const IDS: Array[String] = [
	"m1127", "fennek", "csk_131", "brm_1km", "brdm_2l1",
	"an_tpq_53", "cobra", "slc_2", "zoopark_1m", "an_tpq_36",
	"tews_i", "hummel", "ctl_181a_ew", "borisoglebsk_2", "bukovel_ad",
]

## Gepanzerte Wagen. `body` ist die Seitenansicht des breiten Aufbaus, `belly` die der schmalen
## Wanne zwischen den Rädern, `glass` die Frontscheibe von unten nach oben.
const CARS: Dictionary[String, Dictionary] = {
	"fennek": {
		width = 2.5, axles = [1.72, -1.62], wheel = 0.58, roof = 1.78,
		body = [Vector2(-2.75, 1.08), Vector2(2.55, 0.98), Vector2(2.72, 1.1), Vector2(1.52, 1.36), Vector2(0.95, 1.78), Vector2(-1.5, 1.78), Vector2(-2.7, 1.42)],
		glass = [Vector2(1.5, 1.38), Vector2(1.0, 1.74)], panes = 3, side_panes = [0.72, 0.5],
	},
	"csk_131": {
		width = 2.25, axles = [1.6, -1.5], wheel = 0.52, roof = 2.12,
		body = [Vector2(-2.45, 1.0), Vector2(2.35, 0.95), Vector2(2.4, 1.32), Vector2(1.15, 1.45), Vector2(0.78, 2.12), Vector2(-1.85, 2.12), Vector2(-2.45, 1.6)],
		glass = [Vector2(1.13, 1.5), Vector2(0.82, 2.05)], panes = 2, side_panes = [0.35, -0.65],
	},
	"brdm_2l1": {
		width = 2.35, axles = [1.6, -1.5], wheel = 0.58, roof = 1.72,
		body = [Vector2(-2.75, 1.0), Vector2(2.3, 0.9), Vector2(2.85, 1.12), Vector2(2.45, 1.4), Vector2(1.55, 1.72), Vector2(-2.6, 1.72), Vector2(-2.85, 1.4)],
		glass = [Vector2(2.36, 1.44), Vector2(1.9, 1.6)], panes = 2, side_panes = [],
	},
	"hummel": {
		width = 2.9, axles = [2.25, 0.35, -1.9], wheel = 0.62, roof = 2.25,
		body = [Vector2(-3.4, 1.05), Vector2(2.9, 0.95), Vector2(3.4, 1.3), Vector2(3.0, 1.5), Vector2(2.05, 2.25), Vector2(-3.3, 2.25), Vector2(-3.45, 1.5)],
		glass = [Vector2(2.92, 1.58), Vector2(2.2, 2.14)], panes = 2, side_panes = [1.9],
	},
	"ctl_181a_ew": {
		width = 2.45, axles = [1.95, -1.65], wheel = 0.56, roof = 2.2,
		body = [Vector2(-2.8, 1.02), Vector2(2.75, 0.98), Vector2(2.8, 1.38), Vector2(1.6, 1.52), Vector2(1.15, 2.2), Vector2(-0.35, 2.2), Vector2(-0.4, 1.45), Vector2(-2.8, 1.45)],
		glass = [Vector2(1.58, 1.57), Vector2(1.2, 2.12)], panes = 2, side_panes = [0.78, -0.05],
	},
	"an_tpq_36": {
		width = 2.1, axles = [1.6, -1.35], wheel = 0.48, roof = 1.78,
		body = [Vector2(-2.2, 0.92), Vector2(2.2, 0.88), Vector2(2.25, 1.14), Vector2(0.95, 1.22), Vector2(0.6, 1.78), Vector2(-1.3, 1.78), Vector2(-2.2, 1.5)],
		glass = [Vector2(0.93, 1.26), Vector2(0.64, 1.72)], panes = 2, side_panes = [0.2, -0.65],
	},
	"bukovel_ad": {
		width = 1.86, axles = [1.68, -1.5], wheel = 0.42, roof = 1.78,
		body = [Vector2(-2.6, 0.72), Vector2(2.35, 0.66), Vector2(2.45, 1.02), Vector2(1.15, 1.14), Vector2(0.45, 1.78), Vector2(-0.75, 1.78), Vector2(-0.95, 1.12), Vector2(-2.6, 1.12)],
		glass = [Vector2(1.12, 1.17), Vector2(0.5, 1.72)], panes = 1, side_panes = [0.3, -0.42], civil = true,
	},
}

## Lastwagen wie in `VehicleFactory.WHEELED`
const TRUCKS: Dictionary[String, Dictionary] = {
	"an_tpq_53": {length = 7.6, width = 2.45, cab = Vector2(1.75, 1.95), slope = 0.12, axles = [0.68, -0.32, -0.68]},
	"cobra": {length = 9.4, width = 2.55, cab = Vector2(1.9, 1.95), slope = 0.12, axles = [0.72, 0.38, -0.42, -0.74]},
	"slc_2": {length = 7.8, width = 2.45, cab = Vector2(1.9, 1.85), slope = 0.3, axles = [0.7, -0.36, -0.7]},
}

## Kettenfahrzeuge wie in `VehicleFactory.TRACKED`
const TRACKED: Dictionary[String, Dictionary] = {
	"brm_1km": {
		size = Vector3(6.75, 1.3, 2.95), wheels = 6, wheel = 0.29, skirt = "none", turret_x = -0.15,
		turret = [
			[[Vector2(1.05, 0.0), Vector2(0.9, 0.6), Vector2(0.3, 1.02), Vector2(-0.65, 1.0), Vector2(-1.15, 0.0)], 0.02],
			[[Vector2(1.05, 0.0), Vector2(0.9, 0.6), Vector2(0.3, 1.02), Vector2(-0.65, 1.0), Vector2(-1.15, 0.0)], 0.12],
			[[Vector2(0.5, 0.0), Vector2(0.45, 0.36), Vector2(0.1, 0.62), Vector2(-0.5, 0.6), Vector2(-0.75, 0.0)], 0.58],
		],
		gun = 2.9, calibre = 0.045, smoke = [-0.3, 3], sight = [0.0, 0.35], grille = "side", ramp = true,
	},
	"zoopark_1m": {size = Vector3(7.5, 1.55, 3.3), wheels = 6, wheel = 0.33, skirt = "none", grille = "side"},
	"borisoglebsk_2": {size = Vector3(7.2, 1.3, 2.85), wheels = 7, wheel = 0.29, skirt = "none", grille = "side"},
}


static func has(id: String) -> bool:
	return id in IDS


static func build(id: String, materials: Dictionary[StringName, Material]) -> Dictionary:
	var kit := MeshKit.new()
	var model := {}
	if TRACKED.has(id):
		model = _tracked(kit, TRACKED[id], materials)
	elif TRUCKS.has(id):
		model = _truck(kit, TRUCKS[id])
	elif CARS.has(id):
		model = _car(kit, CARS[id])
	elif id == "m1127":
		AirDefenceFactory.wheeled_armour(kit, false)
		model = {exhaust = [Vector3(1.2, 1.75, 1.42)], gauge = 2.45, track = 0.35, tracked = false}
	else:
		model = _buggy(kit)
	var rig := MeshKit.new()
	rig.mud_height = 0.0
	match id:
		"m1127":
			_gun_station(model, materials, Vector3(0.75, 2.02, 0.45), 0.5)
			# Beobachtungsgerät mit der großen Optik neben der hinteren Luke
			rig.tube(&"metal", 0.05, 0.9, Vector3(0.0, -0.35, 0.0), Vector3.UP, -1.0, 10)
			_sensor_head(rig, Vector3(0.0, 0.3, 0.0), Vector3(0.75, 0.5, 0.62))
			model.rig = {at = Vector3(-0.75, 2.35, -0.5), lift = 0.55, sweep = 1.3}
			_packs(kit, -2.2, 2.02, 1.0)
		"fennek":
			_gun_station(model, materials, Vector3(0.25, 1.78, 0.5), 0.42)
			_mast(rig, 1.55)
			_sensor_head(rig, Vector3(0.0, 0.22, 0.0), Vector3(0.52, 0.44, 0.5))
			model.rig = {at = Vector3(-0.9, 1.85, -0.35), lift = 1.5, sweep = 1.3}
		"csk_131":
			_gun_station(model, materials, Vector3(0.15, 2.12, 0.0), 0.46)
			_mast(rig, 1.7)
			_sensor_head(rig, Vector3(0.0, 0.2, 0.0), Vector3(0.44, 0.4, 0.44))
			rig.box(&"shade", Vector3(0.12, 0.34, 0.56), Vector3(0.0, 0.62, 0.0), Vector3.ZERO, 0.03)
			model.rig = {at = Vector3(-1.45, 2.2, 0.0), lift = 1.6, sweep = 1.3}
			_packs(kit, -2.0, 1.75, 0.8)
		"brm_1km":
			# Gefechtsfeldradar am Heck des Turms
			rig.tube(&"metal", 0.05, 0.5, Vector3(0.0, -0.1, 0.0), Vector3.UP, -1.0, 8)
			rig.box(&"shade", Vector3(0.16, 0.42, 0.85), Vector3(0.0, 0.36, 0.0), Vector3.ZERO, 0.05)
			rig.box(&"dark", Vector3(0.02, 0.34, 0.76), Vector3(0.09, 0.36, 0.0), Vector3.ZERO, 0.004)
			model.rig = {at = Vector3(-0.62, 0.6, 0.0), lift = 0.45, on_turret = true, sweep = 0.8}
		"brdm_2l1":
			_cone_turret(model, materials)
			_mast(rig, 1.0)
			_sensor_head(rig, Vector3(0.0, 0.18, 0.0), Vector3(0.4, 0.34, 0.42))
			model.rig = {at = Vector3(-1.5, 1.8, 0.45), lift = 1.05, sweep = 1.3}
			# Klappen vor den Scheiben und Luken auf dem Dach
			for z: float in [-0.5, 0.5]:
				kit.tube(&"paint", 0.3, 0.07, Vector3(1.15, 1.74, z), Vector3.UP, 0.27, 16)
		"an_tpq_53":
			_shelter(kit, Vector3(1.35, 1.35, 2.3), Vector3(0.9, 2.25, 0.0))
			_antenna(rig, Vector2(2.35, 2.5), 8, 0.34)
			model.rig = {at = Vector3(-1.3, 1.75, 0.0), fold = 1.42, lift = 0.0, sweep = 0.5}
		"cobra":
			_shelter(kit, Vector3(2.4, 1.55, 2.45), Vector3(1.05, 2.35, 0.0))
			# Achteckige Antenne, daran erkennt man das Gerät.
			_antenna(rig, Vector2(2.9, 2.75), 10, 0.42, 0.55)
			model.rig = {at = Vector3(-1.9, 1.8, 0.0), fold = 1.45, lift = 0.0, sweep = 0.4}
		"slc_2":
			_shelter(kit, Vector3(1.2, 1.3, 2.25), Vector3(0.85, 2.2, 0.0))
			_antenna(rig, Vector2(2.1, 2.9), 7, 0.3)
			model.rig = {at = Vector3(-1.0, 1.75, 0.0), fold = 1.42, lift = 0.0, sweep = 0.5}
		"zoopark_1m":
			_shelter(kit, Vector3(2.8, 0.75, 2.5), Vector3(1.0, 1.9, 0.0), false)
			_antenna(rig, Vector2(2.75, 2.6), 9, 0.4)
			model.rig = {at = Vector3(-1.1, 1.8, 0.0), fold = 1.45, lift = 0.0, sweep = 0.45}
		"an_tpq_36":
			_trailer(kit)
			_antenna(rig, Vector2(1.7, 1.75), 6, 0.26)
			model.rig = {at = Vector3(-3.9, 1.15, 0.0), fold = 1.4, lift = 0.0, sweep = 0.5}
		"tews_i":
			_mast(rig, 2.2)
			_whips(rig, 0.1, 0.75, 6)
			model.rig = {at = Vector3(-1.35, 1.5, 0.0), lift = 2.0}
		"hummel":
			kit.box(&"shade", Vector3(2.6, 0.3, 2.2), Vector3(-1.7, 2.38, 0.0), Vector3.ZERO, 0.04)
			for i in 6:
				kit.box(&"dark", Vector3(0.26, 0.02, 1.7), Vector3(-0.75 - i * 0.38, 2.54, 0.0), Vector3.ZERO, 0.004)
			_mast(rig, 2.5, 0.09)
			_fishbone(rig, Vector3(0.0, 0.25, 0.0), 2.3, 1.7)
			model.rig = {at = Vector3(0.35, 2.4, 0.0), lift = 2.4}
		"ctl_181a_ew":
			_shelter(kit, Vector3(2.2, 1.1, 2.3), Vector3(-1.6, 2.02, 0.0))
			_mast(rig, 2.2)
			_fishbone(rig, Vector3(0.0, 0.85, 0.0), 1.5, 1.2)
			rig.tube(&"light", 0.34, 0.36, Vector3(0.0, 0.25, 0.0), Vector3.UP, 0.3, 18)
			model.rig = {at = Vector3(-1.2, 2.55, 0.0), lift = 1.9}
		"borisoglebsk_2":
			_shelter(kit, Vector3(3.3, 0.62, 2.3), Vector3(-1.1, 1.6, 0.0), false)
			_mast(rig, 2.8, 0.1)
			rig.box(&"metal", Vector3(0.1, 0.1, 3.0), Vector3(0.0, 0.1, 0.0), Vector3.ZERO, 0.02)
			for z: float in [-1.4, -0.7, 0.0, 0.7, 1.4]:
				rig.tube(&"light", 0.045, 1.3, Vector3(0.0, 0.75, z), Vector3.UP, 0.03, 8)
				rig.tube(&"light", 0.045, 0.9, Vector3(0.0, -0.4, z), Vector3.UP, 0.03, 8)
			model.rig = {at = Vector3(-0.6, 1.95, 0.0), lift = 2.7}
		"bukovel_ad":
			# Aggregat und Kiste auf der Ladefläche
			kit.box(&"shade", Vector3(0.75, 0.5, 1.3), Vector3(-2.05, 1.3, 0.0), Vector3.ZERO, 0.03)
			kit.box(&"dark", Vector3(0.4, 0.34, 0.02), Vector3(-2.05, 1.3, 0.66), Vector3.ZERO, 0.004)
			_mast(rig, 2.0)
			for i in 4:
				# Vier flache Antennen, die in alle Richtungen zeigen
				var turn := Basis(Vector3.UP, i * PI / 2.0)
				rig.box(&"light", Vector3(0.08, 0.7, 0.42), turn * Vector3(0.3, 0.35, 0.0), Vector3(0.0, i * PI / 2.0, 0.0), 0.02)
				rig.tube(&"metal", 0.02, 0.6, turn * Vector3(0.3, 0.95, 0.0), Vector3.UP, 0.01, 6)
			model.rig = {at = Vector3(-1.35, 1.5, 0.0), lift = 1.8}
	model.hull = kit.finish(materials)
	model.rig.mesh = rig.finish(materials)
	return model


# --- Fahrgestelle ---

static func _tracked(kit: MeshKit, shape: Dictionary, materials: Dictionary[StringName, Material]) -> Dictionary:
	var size: Vector3 = shape.size
	VehicleFactory.hull(kit, shape)
	var model := {exhaust = VehicleFactory.exhaust(kit, shape), gauge = size.z * 0.83, track = size.z * 0.15}
	if shape.has("turret"):
		model.merge(VehicleFactory.turret(shape, materials))
	return model


static func _truck(kit: MeshKit, shape: Dictionary) -> Dictionary:
	var rear := VehicleFactory.truck_chassis(kit, shape)
	var width: float = shape.width
	var front: float = shape.length / 2.0
	var bed := rear - 0.25 + front
	var middle := (rear - 0.25 - front) / 2.0
	kit.box(&"shade", Vector3(bed, 0.22, width), Vector3(middle, 1.44, 0.0), Vector3.ZERO, 0.03)
	for flank: float in [-1.0, 1.0]:
		# Stützen zum Aufbocken
		for x: float in [rear - 0.5, -front + 0.35]:
			kit.box(&"metal", Vector3(0.18, 0.6, 0.18), Vector3(x, 1.02, (width / 2.0 + 0.02) * flank))
			kit.tube(&"metal", 0.17, 0.05, Vector3(x, 0.7, (width / 2.0 + 0.02) * flank), Vector3.UP, -1.0, 12)
		kit.box(&"red", Vector3(0.03, 0.09, 0.2), Vector3(-front - 0.02, 1.4, width * 0.4 * flank), Vector3.ZERO, 0.01)
	return {
		exhaust = [Vector3(rear - 0.14, 2.68, -width * 0.4)], exhaust_up = true, gauge = width - 0.42, track = 0.4, tracked = false,
	}


static func _car(kit: MeshKit, shape: Dictionary) -> Dictionary:
	var width: float = shape.width
	var radius: float = shape.wheel
	var tyre := radius * 0.66
	var body := PackedVector2Array(shape.body)
	var nose := body[1].x
	var tail := body[0].x
	kit.side_profile(&"paint", body, width, 0.0, 0.05)
	# Wanne zwischen den Rädern
	var belly := width - tyre * 2.0 - 0.12
	kit.side_profile(&"shade", [
		Vector2(tail + 0.15, 1.05), Vector2(tail + 0.4, radius * 0.75), Vector2(nose - 0.7, radius * 0.75), Vector2(nose - 0.05, 0.98),
	], belly, 0.0, 0.03)
	for flank: float in [-1.0, 1.0]:
		for x: float in shape.axles:
			var at := Vector3(x, radius, flank * (width / 2.0 - tyre / 2.0 + 0.02))
			VehicleFactory.wheel(kit, at, radius, tyre, flank)
			# Radkasten und Kotflügel
			kit.tube(&"dark", radius + 0.12, 0.06, Vector3(x, radius + 0.04, flank * (width / 2.0 - tyre - 0.02)), Vector3.BACK, -1.0, 20)
			kit.box(&"shade", Vector3(radius * 2.3, 0.05, tyre + 0.06), Vector3(x, radius * 2.0 + 0.1, flank * (width / 2.0 - tyre / 2.0 + 0.05)), Vector3.ZERO, 0.015)
		_lights(kit, Vector3(nose + 0.05, body[1].y + 0.12, width * 0.38 * flank))
		kit.box(&"red", Vector3(0.03, 0.09, 0.16), Vector3(tail - 0.01, 1.24 if not shape.has("civil") else 0.98, width * 0.4 * flank), Vector3.ZERO, 0.01)
		# Türen und Seitenscheiben
		var side := (width / 2.0 + 0.004) * flank
		var roof: float = shape.roof
		for x: float in shape.side_panes:
			var tall := (roof - 1.3) * 0.6
			kit.box(&"glass", Vector3(0.62, tall, 0.03), Vector3(x, roof - 0.12 - tall / 2.0, side), Vector3.ZERO, 0.01)
			kit.box(&"dark", Vector3(0.015, roof - 1.15, 0.01), Vector3(x - 0.42, 0.62 + roof / 2.0, side), Vector3.ZERO, 0.002)
			kit.box(&"metal", Vector3(0.14, 0.03, 0.03), Vector3(x - 0.28, roof - 0.24 - tall, side + 0.015 * flank), Vector3.ZERO, 0.006)
		if not shape.has("civil"):
			# Staukästen und Kanister am Heck
			kit.box(&"shade", Vector3(0.5, 0.34, 0.12), Vector3(tail + 0.6, 1.28, side + 0.05 * flank), Vector3.ZERO, 0.02)
			kit.box(&"metal", Vector3(0.12, 0.26, 0.05), Vector3(shape.glass[0].x - 0.1, shape.glass[0].y + 0.2, side + 0.14 * flank), Vector3.ZERO, 0.01)
	# Frontscheibe
	var low: Vector2 = shape.glass[0]
	var high: Vector2 = shape.glass[1]
	var lean := atan2(low.x - high.x, high.y - low.y)
	var pane: float = width * 0.86 / shape.panes
	for i: int in shape.panes:
		var z: float = (i - (shape.panes - 1) / 2.0) * pane
		var out := Vector3(cos(lean), sin(lean), 0.0) * 0.012
		kit.box(&"glass", Vector3(0.03, low.distance_to(high), pane - 0.07), Vector3((low.x + high.x) / 2.0, (low.y + high.y) / 2.0, z) + out, Vector3(0.0, 0.0, lean), 0.01)
	# Kühlergrill und Stoßfänger
	kit.box(&"metal" if not shape.has("civil") else &"dark", Vector3(0.16, 0.22, width * 0.9), Vector3(nose + 0.08, body[1].y - 0.14, 0.0), Vector3.ZERO, 0.03)
	for i in 4:
		kit.box(&"dark", Vector3(0.02, 0.03, width * 0.4), Vector3(nose + 0.05, body[1].y + 0.05 + i * 0.05, 0.0), Vector3.ZERO, 0.004)
	kit.box(&"team", Vector3(0.2, 0.02, width * 0.6), Vector3((high.x + body[-2].x) / 2.0 - 0.1 if shape.has("civil") else high.x - 0.35, shape.roof + 0.012, 0.0), Vector3.ZERO, 0.005)
	return {
		exhaust = [Vector3(tail - 0.05, 0.62, -width * 0.34)], gauge = width - tyre, track = tyre, tracked = false,
	}


## Offener leichter Geländewagen mit Überrollbügel und Sitzreihen
static func _buggy(kit: MeshKit) -> Dictionary:
	const WIDTH := 2.05
	var half := WIDTH / 2.0
	kit.box(&"shade", Vector3(4.6, 0.16, 1.2), Vector3(-0.1, 0.72, 0.0), Vector3.ZERO, 0.03)
	kit.side_profile(&"paint", [Vector2(1.05, 0.72), Vector2(2.35, 0.7), Vector2(2.4, 1.05), Vector2(2.2, 1.16), Vector2(1.05, 1.24)], WIDTH * 0.8, 0.0, 0.06)
	kit.box(&"paint", Vector3(3.3, 0.1, WIDTH * 0.92), Vector3(-0.75, 0.84, 0.0), Vector3.ZERO, 0.02)
	kit.box(&"metal", Vector3(0.12, 0.2, WIDTH * 0.8), Vector3(2.45, 0.78, 0.0), Vector3.ZERO, 0.03)
	for flank: float in [-1.0, 1.0]:
		for x: float in [1.62, -1.62]:
			VehicleFactory.wheel(kit, Vector3(x, 0.44, (half - 0.1) * flank), 0.44, 0.3, flank)
			kit.box(&"paint", Vector3(1.05, 0.05, 0.36), Vector3(x, 0.98, (half - 0.12) * flank), Vector3.ZERO, 0.015)
		_lights(kit, Vector3(2.42, 1.0, 0.62 * flank))
		var z := half * 0.86 * flank
		kit.pipe(&"metal", 0.035, [Vector3(1.05, 1.2, z), Vector3(0.55, 1.95, z), Vector3(-0.9, 1.98, z), Vector3(-2.25, 1.7, z), Vector3(-2.3, 0.9, z)], 7)
		kit.pipe(&"metal", 0.03, [Vector3(-0.3, 0.85, z), Vector3(-0.3, 1.97, z)], 7)
		kit.pipe(&"metal", 0.025, [Vector3(-2.28, 1.25, z), Vector3(-0.3, 1.25, z), Vector3(0.9, 1.2, z)], 6)
		for x: float in [0.35, -0.65]:
			kit.box(&"cloth", Vector3(0.5, 0.14, 0.55), Vector3(x, 1.0, 0.5 * flank), Vector3.ZERO, 0.04)
			kit.box(&"cloth", Vector3(0.14, 0.62, 0.55), Vector3(x - 0.27, 1.32, 0.5 * flank), Vector3(0.0, 0.0, 0.12), 0.04)
		kit.box(&"red", Vector3(0.03, 0.09, 0.14), Vector3(-2.42, 0.86, 0.8 * flank), Vector3.ZERO, 0.01)
	for x: float in [0.55, -0.3, -0.9, -2.25]:
		var y := 1.95 if x > -1.0 else 1.7
		kit.pipe(&"metal", 0.03, [Vector3(x, y, -half * 0.86), Vector3(x, y, half * 0.86)], 6)
	# Lenkrad, Geräteschränke für die Elektronik, Gepäck
	kit.tube(&"dark", 0.2, 0.03, Vector3(0.78, 1.26, -0.5), Vector3(-0.8, 0.6, 0.0), -1.0, 16)
	kit.box(&"shade", Vector3(0.7, 0.62, 1.5), Vector3(-1.95, 1.18, 0.0), Vector3.ZERO, 0.04)
	for i in 3:
		kit.box(&"dark", Vector3(0.02, 0.12, 0.36), Vector3(-1.59, 1.18, (i - 1) * 0.46), Vector3.ZERO, 0.006)
	kit.box(&"cloth", Vector3(0.8, 0.22, 1.3), Vector3(-0.1, 2.08, 0.0), Vector3(0.0, 0.05, 0.0), 0.07)
	kit.box(&"team", Vector3(0.24, 0.02, 1.0), Vector3(1.55, 1.215, 0.0), Vector3(0.0, 0.0, -0.05), 0.005)
	return {exhaust = [Vector3(-2.4, 0.6, -0.5)], gauge = WIDTH - 0.3, track = 0.3, tracked = false}


## Einachsiger Anhänger hinter dem Geländewagen, auf dem die Antenne steht
static func _trailer(kit: MeshKit) -> void:
	kit.pipe(&"metal", 0.05, [Vector3(-2.2, 0.62, 0.0), Vector3(-3.0, 0.72, 0.4), Vector3(-3.0, 0.72, -0.4), Vector3(-2.2, 0.62, 0.0)], 7)
	kit.box(&"shade", Vector3(2.1, 0.24, 1.7), Vector3(-4.05, 0.86, 0.0), Vector3.ZERO, 0.03)
	kit.box(&"paint", Vector3(0.7, 0.75, 1.5), Vector3(-3.35, 1.32, 0.0), Vector3.ZERO, 0.04)
	for i in 5:
		kit.box(&"dark", Vector3(0.44, 0.04, 0.02), Vector3(-3.35, 1.12 + i * 0.1, 0.76), Vector3.ZERO, 0.004)
	for flank: float in [-1.0, 1.0]:
		VehicleFactory.wheel(kit, Vector3(-4.2, 0.46, 0.98 * flank), 0.46, 0.28, flank)
		kit.box(&"paint", Vector3(1.15, 0.05, 0.34), Vector3(-4.2, 1.0, 0.98 * flank), Vector3.ZERO, 0.012)
		kit.box(&"red", Vector3(0.03, 0.09, 0.14), Vector3(-5.12, 0.86, 0.7 * flank), Vector3.ZERO, 0.01)


static func _lights(kit: MeshKit, at: Vector3) -> void:
	kit.box(&"shade", Vector3(0.1, 0.2, 0.26), at, Vector3.ZERO, 0.02)
	kit.box(&"lamp", Vector3(0.03, 0.13, 0.17), at + Vector3(0.05, 0.0, 0.0), Vector3.ZERO, 0.01)


# --- Bewaffnung ---

## Ferngesteuerte Waffenstation mit schwerem Maschinengewehr
static func _gun_station(model: Dictionary, materials: Dictionary[StringName, Material], at: Vector3, height: float) -> void:
	var kit := MeshKit.new()
	kit.mud_height = 0.0
	kit.tube(&"shade", 0.3, 0.12, Vector3(0.0, 0.06, 0.0), Vector3.UP, 0.27, 18)
	kit.tube(&"metal", 0.13, height, Vector3(0.0, height / 2.0, 0.0), Vector3.UP, 0.1, 12)
	kit.box(&"paint", Vector3(0.5, 0.3, 0.2), Vector3(0.0, height + 0.02, 0.2), Vector3.ZERO, 0.03)
	kit.box(&"glass", Vector3(0.03, 0.17, 0.13), Vector3(0.255, height + 0.04, 0.2), Vector3.ZERO, 0.005)
	kit.box(&"shade", Vector3(0.4, 0.3, 0.24), Vector3(-0.05, height, -0.24), Vector3.ZERO, 0.03)
	VehicleFactory.heavy_machine_gun(kit, Vector3(0.1, height + 0.05, 0.0))
	model.turret = kit.finish(materials)
	model.mount = at
	model.muzzle = Vector3(1.42, height + 0.06, 0.0)
	model.aim = Vector3.RIGHT


## Kegelförmiger Einmannturm des BRDM-2
static func _cone_turret(model: Dictionary, materials: Dictionary[StringName, Material]) -> void:
	var kit := MeshKit.new()
	kit.mud_height = 0.0
	kit.tube(&"paint", 0.74, 0.5, Vector3(0.0, 0.25, 0.0), Vector3.UP, 0.46, 20)
	kit.tube(&"shade", 0.8, 0.05, Vector3(0.0, 0.02, 0.0), Vector3.UP, -1.0, 20)
	kit.box(&"shade", Vector3(0.4, 0.28, 0.42), Vector3(0.52, 0.27, 0.0), Vector3.ZERO, 0.04)
	kit.tube(&"metal", 0.04, 1.35, Vector3(1.25, 0.3, 0.05), Vector3.RIGHT, 0.028, 10)
	kit.tube(&"metal", 0.05, 0.16, Vector3(1.94, 0.3, 0.05), Vector3.RIGHT, -1.0, 10)
	kit.tube(&"metal", 0.02, 0.6, Vector3(0.95, 0.28, -0.13), Vector3.RIGHT, -1.0, 8)
	kit.box(&"glass", Vector3(0.03, 0.1, 0.12), Vector3(0.6, 0.4, -0.25), Vector3.ZERO, 0.005)
	kit.box(&"paint", Vector3(0.3, 0.22, 0.3), Vector3(-0.1, 0.58, 0.18), Vector3.ZERO, 0.03)
	kit.box(&"team", Vector3(0.16, 0.02, 0.5), Vector3(-0.25, 0.51, -0.05), Vector3.ZERO, 0.005)
	model.turret = kit.finish(materials)
	model.mount = Vector3(0.15, 1.72, 0.0)
	model.muzzle = Vector3(2.05, 0.3, 0.05)
	model.aim = Vector3.RIGHT


# --- Geräte ---

## Teleskopmast. Eingefahren steckt er im Fahrzeug, der Nullpunkt ist seine Spitze.
static func _mast(kit: MeshKit, length: float, radius := 0.06) -> void:
	kit.tube(&"metal", radius * 1.35, length * 0.5, Vector3(0.0, -length * 0.75, 0.0), Vector3.UP, -1.0, 10)
	kit.tube(&"metal", radius, length * 0.55, Vector3(0.0, -length * 0.26, 0.0), Vector3.UP, -1.0, 10)
	kit.tube(&"shade", radius * 1.7, 0.08, Vector3(0.0, -length * 0.5, 0.0), Vector3.UP, -1.0, 10)


## Kopf mit Wärmebild- und Tagsichtkamera und Laserentfernungsmesser
static func _sensor_head(kit: MeshKit, at: Vector3, size: Vector3) -> void:
	kit.box(&"paint", size, at, Vector3.ZERO, 0.05)
	var face := at + Vector3(size.x / 2.0 + 0.012, 0.0, 0.0)
	kit.box(&"glass", Vector3(0.03, size.y * 0.55, size.z * 0.42), face + Vector3(0.0, size.y * 0.06, -size.z * 0.2), Vector3.ZERO, 0.008)
	kit.tube(&"glass", size.y * 0.2, 0.04, face + Vector3(0.0, size.y * 0.14, size.z * 0.24), Vector3.RIGHT, -1.0, 14)
	kit.tube(&"glass", size.y * 0.1, 0.04, face + Vector3(0.0, -size.y * 0.24, size.z * 0.24), Vector3.RIGHT, -1.0, 10)
	kit.box(&"shade", Vector3(size.x * 0.7, 0.04, size.z * 1.06), at + Vector3(0.04, size.y / 2.0 + 0.02, 0.0), Vector3.ZERO, 0.01)


## Flache Gruppenantenne aus vielen Feldern. Sie steht aufrecht und blickt nach vorn. `cut` schrägt
## die Ecken ab.
static func _antenna(kit: MeshKit, size: Vector2, rows: int, depth: float, cut := 0.12) -> void:
	var half := size.x / 2.0
	var outline := PackedVector2Array([
		Vector2(0.0, 0.05), Vector2(half - cut, 0.05), Vector2(half, 0.05 + cut), Vector2(half, size.y - cut), Vector2(half - cut, size.y), Vector2(0.0, size.y),
	])
	# Der Umriss liegt in der Ebene quer zur Fahrtrichtung.
	var rings: Array[Vector3] = []
	for point in outline:
		rings.append(Vector3(0.0, point.y, point.x))
	for i in range(outline.size() - 1, -1, -1):
		rings.append(Vector3(0.0, outline[i].y, -outline[i].x))
	_slab(kit, &"paint", rings, depth)
	var cell := (size.y - 0.3) / rows
	for row in rows:
		var y := 0.2 + (row + 0.5) * cell
		var inset := maxf(cut - minf(y - 0.05, size.y - y), 0.0) + 0.09
		kit.box(&"shade", Vector3(0.05, cell * 0.72, (half - inset) * 2.0), Vector3(depth / 2.0 + 0.02, y, 0.0), Vector3.ZERO, 0.01)
	# Kühlrippen und Streben auf der Rückseite, Gelenke am Fuß
	for z: float in [-0.5, 0.0, 0.5]:
		kit.box(&"shade", Vector3(0.12, size.y * 0.8, 0.12), Vector3(-depth / 2.0 - 0.05, size.y / 2.0, z * half * 1.2), Vector3.ZERO, 0.02)
	for flank: float in [-1.0, 1.0]:
		kit.tube(&"metal", 0.12, 0.3, Vector3(0.0, 0.0, half * 0.7 * flank), Vector3.BACK, -1.0, 12)


## Ebene Platte mit einem Umriss, der im Kreis läuft, `depth` dick
static func _slab(kit: MeshKit, material: StringName, outline: Array[Vector3], depth: float) -> void:
	var count := outline.size()
	var ahead := Vector3.RIGHT * depth / 2.0
	var middle := Vector3.ZERO
	for point in outline:
		middle += point / count
	for i in count:
		var from := outline[i]
		var to := outline[(i + 1) % count]
		if from.distance_to(to) < 0.001:
			continue
		var out := (from + to) / 2.0 - middle
		var edge := (to - from).normalized().cross(Vector3.RIGHT)
		edge *= signf(edge.dot(out))
		kit.face(material, [from - ahead, to - ahead, to + ahead, from + ahead], [edge, edge, edge, edge])
		for side: float in [-1.0, 1.0]:
			var normal := Vector3.RIGHT * side
			var centre := middle + ahead * side
			kit.face(material, [centre, from + ahead * side, to + ahead * side, centre], [normal, normal, normal, normal])


## Richtantenne wie eine Fischgräte, zwei Reihen Stäbe schräg nach oben und unten
static func _fishbone(kit: MeshKit, at: Vector3, length: float, width: float) -> void:
	kit.tube(&"metal", 0.05, length, at, Vector3.RIGHT, 0.035, 8)
	for i in 9:
		var share := i / 8.0
		var x := lerpf(-length / 2.0, length / 2.0, share)
		var reach := lerpf(width / 2.0, width * 0.16, share)
		for side: float in [-1.0, 1.0]:
			kit.tube(&"light", 0.018, reach, at + Vector3(x, 0.0, side * reach / 2.0), Vector3.BACK, -1.0, 5)
			kit.tube(&"light", 0.018, reach * 0.7, at + Vector3(x, side * reach * 0.35, 0.0), Vector3.UP, -1.0, 5)


## Kranz aus Stabantennen
static func _whips(kit: MeshKit, radius: float, length: float, count: int) -> void:
	kit.tube(&"light", radius * 1.6, 0.42, Vector3(0.0, 0.1, 0.0), Vector3.UP, -1.0, 14)
	for i in count:
		var turn := i * TAU / count
		var out := Vector3(cos(turn), 0.0, sin(turn))
		kit.pipe(&"metal", 0.022, [out * radius, out * (radius + 0.45) + Vector3.UP * 0.1], 5)
		kit.tube(&"light", 0.028, length, out * (radius + 0.45) + Vector3.UP * 0.1, Vector3.UP, 0.02, 6)


## Kabine für die Bediener mit Tür, Klimagerät und Dachluke
static func _shelter(kit: MeshKit, size: Vector3, at: Vector3, has_door := true) -> void:
	kit.box(&"paint", size, at, Vector3.ZERO, 0.05)
	var side := size.z / 2.0
	for flank: float in [-1.0, 1.0]:
		for i in 3:
			kit.box(&"shade", Vector3(0.05, size.y * 0.86, 0.04), at + Vector3((i - 1) * size.x * 0.42, 0.0, (side + 0.01) * flank), Vector3.ZERO, 0.008)
	if has_door:
		kit.box(&"shade", Vector3(minf(size.x * 0.42, 0.8), size.y * 0.82, 0.05), at + Vector3(0.0, -size.y * 0.02, side + 0.01), Vector3.ZERO, 0.015)
		kit.box(&"dark", Vector3(size.x * 0.34, size.y * 0.3, 0.04), at + Vector3(0.0, size.y * 0.18, -side - 0.01), Vector3.ZERO, 0.01)
	kit.box(&"shade", Vector3(size.x * 0.4, 0.16, size.z * 0.4), at + Vector3(size.x * 0.16, size.y / 2.0 + 0.07, size.z * 0.16), Vector3.ZERO, 0.03)
	kit.box(&"team", Vector3(0.22, 0.02, size.z * 0.7), at + Vector3(-size.x * 0.34, size.y / 2.0 + 0.012, 0.0), Vector3.ZERO, 0.005)
	kit.tube(&"dark", 0.012, 1.4, at + Vector3(-size.x * 0.4, size.y / 2.0 + 0.7, -side * 0.8), Vector3.UP, 0.005, 4)


## Gepäck auf dem Dach
static func _packs(kit: MeshKit, x: float, y: float, width: float) -> void:
	kit.box(&"cloth", Vector3(0.6, 0.26, width * 0.7), Vector3(x, y + 0.12, width * 0.3), Vector3(0.0, 0.08, 0.0), 0.07)
	kit.box(&"shade", Vector3(0.5, 0.24, width * 0.5), Vector3(x + 0.08, y + 0.11, -width * 0.5), Vector3.ZERO, 0.02)
	kit.tube(&"cloth", 0.12, width * 0.9, Vector3(x - 0.36, y + 0.12, 0.0), Vector3.BACK, -1.0, 10)


# --- Drohnen der Trupps ---

## Drohne eines Drohnentrupps: `hull` und `rotors` wie in `AircraftFactory.build`. `scale` vergrößert
## sie, damit man sie aus der Höhe noch erkennt.
static func drone(id: String, materials: Dictionary[StringName, Material]) -> Dictionary:
	var kit := MeshKit.new()
	kit.mud_height = 0.0
	var model := {rotors = [], circles = false, height = 13.0}
	match id:
		"black_hornet_team":
			# Winziger Hubschrauber, stark vergrößert
			kit.spine(&"dark", [[0.5, 0.0, 0.07, 0.09], [0.3, 0.0, 0.16, 0.17], [-0.1, 0.02, 0.14, 0.15], [-0.35, 0.03, 0.05, 0.05], [-1.0, 0.05, 0.03, 0.03]], 0.0, 12)
			kit.tube(&"dark", 0.03, 0.2, Vector3(0.1, 0.24, 0.0), Vector3.UP, -1.0, 8)
			kit.box(&"team", Vector3(0.2, 0.02, 0.2), Vector3(0.05, 0.175, 0.0), Vector3.ZERO, 0.004)
			_blades(model, materials, Vector3(0.1, 0.34, 0.0), 0.75, Vector3.UP)
			_blades(model, materials, Vector3(-1.0, 0.07, 0.06), 0.2, Vector3.BACK)
			model.height = 10.0
		"eleron_3_team":
			# Nurflügler mit gepfeilten Flächen und Druckpropeller
			model.circles = true
			model.height = 22.0
			kit.spine(&"light", [[0.55, 0.0, 0.06, 0.05], [0.3, 0.01, 0.16, 0.12], [-0.3, 0.02, 0.17, 0.12], [-0.6, 0.02, 0.05, 0.05]], 0.0, 14)
			for flank: float in [-1.0, 1.0]:
				kit.wing(&"light", [Vector3(0.32, 0.03, 0.1 * flank), Vector3(-0.42, 0.1, 1.45 * flank), Vector3(-0.72, 0.1, 1.45 * flank), Vector3(-0.42, 0.03, 0.1 * flank)], 0.05)
				kit.wing(&"light", [Vector3(-0.4, 0.1, 1.45 * flank), Vector3(-0.72, 0.42, 1.48 * flank), Vector3(-0.9, 0.42, 1.48 * flank), Vector3(-0.74, 0.1, 1.45 * flank)], 0.03)
			kit.box(&"team", Vector3(0.26, 0.02, 0.3), Vector3(-0.05, 0.145, 0.0), Vector3.ZERO, 0.004)
			_blades(model, materials, Vector3(-0.66, 0.02, 0.0), 0.3, Vector3.RIGHT)
		_:
			# Quadrokopter. Die Bundeswehr fliegt einen kantigen mit Schutzringen.
			var is_ringed := id == "mikado_team"
			var skin := &"light" if is_ringed or id == "mavic_2_team" else &"shade"
			kit.box(skin, Vector3(0.62, 0.17, 0.3), Vector3.ZERO, Vector3.ZERO, 0.06)
			kit.ball(&"dark", Vector3.ONE * 0.09, Vector3(0.32, -0.09, 0.0), 10)
			kit.box(&"team", Vector3(0.26, 0.02, 0.2), Vector3(-0.05, 0.095, 0.0), Vector3.ZERO, 0.004)
			for flank: float in [-1.0, 1.0]:
				for end: float in [-1.0, 1.0]:
					var tip := Vector3(0.46 * end, 0.06, 0.52 * flank)
					kit.pipe(&"dark", 0.035, [Vector3(0.18 * end, 0.0, 0.12 * flank), tip], 6)
					kit.tube(&"dark", 0.055, 0.12, tip, Vector3.UP, -1.0, 10)
					kit.tube(&"dark", 0.02, 0.2, tip + Vector3(0.0, -0.13, 0.0), Vector3.UP, -1.0, 6)
					if is_ringed:
						_ring(kit, tip + Vector3.UP * 0.08, 0.36)
					_blades(model, materials, tip + Vector3.UP * 0.09, 0.32, Vector3.UP)
	model.hull = kit.finish(materials)
	model.scale = 1.5
	return model


static func _ring(kit: MeshKit, at: Vector3, radius: float) -> void:
	var points := PackedVector3Array()
	for i in 17:
		points.append(at + Vector3(cos(i * TAU / 16.0), 0.0, sin(i * TAU / 16.0)) * radius)
	kit.pipe(&"dark", 0.018, points, 5)


static func _blades(model: Dictionary, materials: Dictionary[StringName, Material], at: Vector3, reach: float, axis: Vector3) -> void:
	var kit := MeshKit.new()
	kit.mud_height = 0.0
	var way := Vector3.RIGHT if axis != Vector3.RIGHT else Vector3.BACK
	var across := axis.cross(way)
	for side: float in [-1.0, 1.0]:
		kit.wing(&"dark", [
			way * 0.03 * side - across * 0.03, way * reach * side - across * 0.03, way * reach * side + across * 0.03, way * 0.03 * side + across * 0.03,
		], 0.012)
	model.rotors.append({mesh = kit.finish(materials), at = at, axis = axis, rate = 8.7, reach = reach})
