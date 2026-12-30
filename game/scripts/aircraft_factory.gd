# SPDX-License-Identifier: GPL-3.0-or-later
class_name AircraftFactory
extends RefCounted
## Baut Kampfhubschrauber und Aufklärungsdrohnen. Der Nullpunkt liegt im Schwerpunkt, vorne ist +x.

## Anstrich je Fraktion wie in `VehicleFactory.PAINT`.
const PAINT: Array[Dictionary] = [
	{base = Color(0.2, 0.205, 0.17), second = Color(0.2, 0.205, 0.17), third = Color(0.2, 0.205, 0.17), pattern = 0},
	{base = Color(0.24, 0.29, 0.2), second = Color(0.16, 0.19, 0.14), third = Color(0.1, 0.105, 0.1), pattern = 1},
	{base = Color(0.23, 0.26, 0.2), second = Color(0.23, 0.26, 0.2), third = Color(0.23, 0.26, 0.2), pattern = 0},
	{base = Color(0.27, 0.29, 0.27), second = Color(0.19, 0.21, 0.19), third = Color(0.13, 0.14, 0.14), pattern = 1},
	{base = Color(0.33, 0.35, 0.28), second = Color(0.2, 0.24, 0.17), third = Color(0.42, 0.4, 0.31), pattern = 1},
]
## Große Drohnen sind überall grau.
const DRONE_PAINT := {base = Color(0.5, 0.52, 0.53), second = Color(0.5, 0.52, 0.53), third = Color(0.5, 0.52, 0.53), pattern = 0}
const COMBAT_DRONES: Array[String] = ["ua_tb2", "eu_tb2", "mq_1c", "gj_2", "orion"]
## Kampfdrohnen mit schlankem Rumpf und V-Leitwerk, etwas kleiner als in Wirklichkeit. `tail` ist
## 1 für ein V nach oben, -1 nach unten, `nose` die Höhe der Beule für die Satellitenantenne.
const SLENDER: Dictionary[String, Dictionary] = {
	"mq_1c": {length = 7.2, span = 6.9, tail = -1.0, nose = 0.44, wing = -0.06, tone = Color(0.47, 0.49, 0.51)},
	"gj_2": {length = 7.8, span = 7.2, tail = 1.0, nose = 0.4, wing = -0.12, tone = Color(0.55, 0.57, 0.58)},
	"orion": {length = 6.8, span = 6.7, tail = 1.0, nose = 0.26, wing = 0.22, tone = Color(0.42, 0.45, 0.48)},
}
## Kleine Drohnen sind in Wirklichkeit nur drei bis vier Meter breit. So vergrößert sieht man sie noch.
const DRONE_SCALE := 1.7

const HELICOPTERS: Array[String] = ["ah_64e", "tiger", "z_10", "ka_52m", "mi_24"]


static func has(id: String) -> bool:
	return id in HELICOPTERS or id in COMBAT_DRONES or id in ["rq_20b", "luna", "ch_802", "orlan_10", "leleka_100"]


## Modell eines Typs: `hull`, dazu `rotors` mit `mesh`, Lage `at`, Drehachse `axis` und
## Umdrehungen je Sekunde `rate`, sowie bei Bewaffneten `muzzles`, die abwechselnd feuern.
static func build(id: String, faction: int) -> Dictionary:
	var paint := PAINT[faction]
	if SLENDER.has(id):
		var tone: Color = SLENDER[id].tone
		paint = {base = tone, second = tone, third = tone, pattern = 0}
	elif id in COMBAT_DRONES:
		paint = DRONE_PAINT
	var materials := VehicleFactory.paints(faction, paint)
	var kit := MeshKit.new()
	kit.mud_height = 0.0
	var model := {rotors = []}
	match id:
		"ah_64e":
			_apache(kit, model, materials)
		"tiger":
			_tiger(kit, model, materials)
		"z_10":
			_z10(kit, model, materials)
		"ka_52m":
			_ka52(kit, model, materials)
		"mi_24":
			_mi24(kit, model, materials)
		"ua_tb2", "eu_tb2":
			_tb2(kit, model, materials)
		"mq_1c", "gj_2", "orion":
			_slender(kit, model, materials, SLENDER[id])
		_:
			_drone(kit, model, materials, id)
	model.hull = kit.finish(materials)
	return model


static func _apache(kit: MeshKit, model: Dictionary, materials: Dictionary[StringName, Material]) -> void:
	kit.spine(&"paint", [
		[5.6, -0.55, 0.32, 0.3, 3.0], [4.9, -0.45, 0.5, 0.5, 3.5], [3.6, -0.35, 0.6, 0.68, 3.5], [1.6, -0.1, 0.68, 0.95, 3.5],
		[-0.6, 0.0, 0.7, 1.0, 3.5], [-2.0, 0.12, 0.52, 0.78, 3.0], [-4.0, 0.3, 0.32, 0.42, 2.6], [-7.6, 0.55, 0.18, 0.26, 2.4],
	])
	_tandem_canopy(kit, 4.35, 0.12, 0.98, 2.9, 0.62)
	# Rumpfkästen für Munition und Elektronik, Triebwerke mit Abgaskühlern
	for flank: float in [-1.0, 1.0]:
		kit.box(&"paint", Vector3(3.6, 0.5, 0.42), Vector3(1.9, -0.75, 0.72 * flank), Vector3.ZERO, 0.1)
		kit.spine(&"paint", [[1.3, 0.78, 0.2, 0.22], [0.9, 0.8, 0.4, 0.42], [-0.9, 0.8, 0.42, 0.42], [-1.5, 0.8, 0.34, 0.36]], 1.12 * flank)
		kit.tube(&"dark", 0.2, 0.05, Vector3(1.3, 0.78, 1.12 * flank), Vector3.RIGHT, -1.0, 16)
		kit.box(&"shade", Vector3(1.1, 0.42, 0.34), Vector3(-1.95, 0.88, 1.2 * flank), Vector3(0.0, -0.3 * flank, 0.0), 0.05)
		kit.box(&"dark", Vector3(0.05, 0.32, 0.26), Vector3(-2.5, 0.88, 1.38 * flank), Vector3(0.0, -0.3 * flank, 0.0), 0.01)
	_stub_wings(kit, model, 0.25, 0.02, 2.55, true)
	kit.box(&"shade", Vector3(2.6, 0.7, 0.8), Vector3(-0.1, 1.15, 0.0), Vector3.ZERO, 0.12)
	# Radar über dem Rotor
	kit.tube(&"metal", 0.16, 1.1, Vector3(0.0, 2.1, 0.0), Vector3.UP, 0.13, 12)
	kit.spine(&"paint", [[0.62, 2.95, 0.3, 0.12], [0.4, 2.95, 0.6, 0.27], [-0.4, 2.95, 0.6, 0.27], [-0.62, 2.95, 0.3, 0.12]])
	# Sensorkugeln an der Nase
	kit.tube(&"shade", 0.3, 0.42, Vector3(5.75, -0.55, 0.0), Vector3.UP, 0.3, 16)
	kit.box(&"glass", Vector3(0.05, 0.24, 0.3), Vector3(6.03, -0.52, 0.0), Vector3.ZERO, 0.01)
	kit.tube(&"shade", 0.17, 0.3, Vector3(5.7, -0.12, 0.0), Vector3.UP, 0.16, 14)
	_chin_gun(kit, Vector3(3.5, -1.25, 0.0), 1.7)
	_wheel_gear(kit, 2.3, 1.05, -7.0)
	_tail(kit, -7.6, 0.6, 1.9, -0.35)
	kit.box(&"paint", Vector3(0.75, 0.07, 3.2), Vector3(-7.7, 0.12, 0.0), Vector3.ZERO, 0.02)
	_rotor(model, materials, Vector3(0.0, 1.95, 0.0), 7.3, 4, 0.53)
	_tail_rotor(model, materials, Vector3(-7.95, 1.75, -0.35), 1.4, 4)
	_stripe(kit, -5.2, 0.78, 0.3)


static func _tiger(kit: MeshKit, model: Dictionary, materials: Dictionary[StringName, Material]) -> void:
	kit.spine(&"paint", [
		[5.7, -0.6, 0.16, 0.16, 2.4], [5.2, -0.5, 0.38, 0.38, 2.8], [3.9, -0.3, 0.5, 0.66, 3.0], [1.6, -0.05, 0.56, 0.95, 3.0],
		[-0.8, 0.05, 0.58, 1.0, 3.0], [-2.2, 0.2, 0.45, 0.7, 2.8], [-4.2, 0.45, 0.27, 0.36, 2.4], [-7.4, 0.75, 0.16, 0.22, 2.2],
	])
	_tandem_canopy(kit, 4.4, 0.08, 0.86, 2.9, 0.5)
	for flank: float in [-1.0, 1.0]:
		kit.spine(&"paint", [[1.2, 0.95, 0.18, 0.2], [0.8, 0.95, 0.34, 0.36], [-1.1, 0.95, 0.36, 0.36], [-1.7, 1.02, 0.26, 0.28]], 0.62 * flank)
		kit.tube(&"dark", 0.17, 0.05, Vector3(1.2, 0.95, 0.62 * flank), Vector3.RIGHT, -1.0, 14)
		kit.tube(&"dark", 0.23, 0.05, Vector3(-1.72, 1.05, 0.66 * flank), Vector3(-1.0, 0.5, 0.0), -1.0, 14)
	_stub_wings(kit, model, 0.1, 0.0, 2.25, false)
	# Mastvisier über dem Rotor, daran erkennt man ihn
	kit.tube(&"metal", 0.15, 1.0, Vector3(0.0, 1.95, 0.0), Vector3.UP, 0.12, 12)
	kit.ball(&"shade", Vector3(0.32, 0.36, 0.32), Vector3(0.0, 2.72, 0.0), 16)
	kit.box(&"glass", Vector3(0.05, 0.24, 0.3), Vector3(0.3, 2.74, 0.0), Vector3.ZERO, 0.01)
	kit.tube(&"shade", 0.2, 0.3, Vector3(5.0, -0.95, 0.0), Vector3.UP, 0.18, 14)
	_wheel_gear(kit, 1.9, 0.95, -6.6)
	_tail(kit, -7.4, 0.8, 1.75, -0.5)
	# Höhenleitwerk mit senkrechten Endscheiben
	kit.box(&"paint", Vector3(0.62, 0.06, 3.3), Vector3(-6.2, 0.7, 0.0), Vector3.ZERO, 0.02)
	for flank: float in [-1.0, 1.0]:
		kit.box(&"paint", Vector3(0.75, 0.95, 0.06), Vector3(-6.3, 0.75, 1.65 * flank), Vector3.ZERO, 0.02)
	_rotor(model, materials, Vector3(0.0, 1.75, 0.0), 6.5, 4, 0.5)
	_tail_rotor(model, materials, Vector3(-7.85, 1.75, 0.35), 1.35, 3)
	_stripe(kit, -4.9, 0.9, 0.26)


static func _z10(kit: MeshKit, model: Dictionary, materials: Dictionary[StringName, Material]) -> void:
	kit.spine(&"paint", [
		[5.5, -0.65, 0.2, 0.18, 3.0], [4.9, -0.5, 0.42, 0.42, 4.0], [3.6, -0.3, 0.52, 0.68, 4.0], [1.5, -0.08, 0.6, 0.95, 4.0],
		[-0.7, 0.02, 0.62, 0.98, 4.0], [-2.1, 0.18, 0.46, 0.7, 3.5], [-4.1, 0.42, 0.28, 0.36, 3.0], [-7.2, 0.66, 0.17, 0.23, 2.6],
	])
	_tandem_canopy(kit, 4.2, 0.1, 0.92, 2.8, 0.54)
	for flank: float in [-1.0, 1.0]:
		kit.box(&"paint", Vector3(2.6, 0.62, 0.6), Vector3(-0.2, 0.95, 0.6 * flank), Vector3.ZERO, 0.14)
		kit.box(&"dark", Vector3(0.04, 0.34, 0.36), Vector3(1.12, 0.95, 0.62 * flank), Vector3.ZERO, 0.02)
		kit.tube(&"shade", 0.2, 0.7, Vector3(-1.7, 1.1, 0.66 * flank), Vector3(-1.0, 0.35, 0.0), 0.22, 14)
		kit.tube(&"dark", 0.17, 0.04, Vector3(-2.03, 1.22, 0.66 * flank), Vector3(-1.0, 0.35, 0.0), -1.0, 14)
	_stub_wings(kit, model, 0.2, 0.05, 2.3, false)
	kit.tube(&"metal", 0.15, 0.8, Vector3(0.0, 1.65, 0.0), Vector3.UP, 0.13, 12)
	kit.ball(&"shade", Vector3(0.28, 0.3, 0.28), Vector3(5.35, -0.55, 0.0), 14)
	kit.box(&"glass", Vector3(0.05, 0.2, 0.24), Vector3(5.62, -0.53, 0.0), Vector3.ZERO, 0.01)
	_chin_gun(kit, Vector3(4.1, -1.05, 0.0), 1.5)
	_wheel_gear(kit, 1.9, 1.0, -6.4)
	_tail(kit, -7.2, 0.72, 1.7, -0.45)
	kit.box(&"paint", Vector3(0.7, 0.07, 2.6), Vector3(-6.3, 0.72, 0.0), Vector3.ZERO, 0.02)
	_rotor(model, materials, Vector3(0.0, 1.8, 0.0), 6.5, 5, 0.46)
	_tail_rotor(model, materials, Vector3(-7.7, 1.7, 0.34), 1.3, 4)
	_stripe(kit, -4.8, 0.86, 0.26)


## Zwei gegenläufige Rotoren übereinander, Besatzung nebeneinander, kein Heckrotor.
static func _ka52(kit: MeshKit, model: Dictionary, materials: Dictionary[StringName, Material]) -> void:
	kit.spine(&"paint", [
		[6.0, -0.55, 0.34, 0.3, 2.6], [5.3, -0.42, 0.72, 0.6, 3.0], [4.0, -0.2, 0.95, 0.88, 3.2], [2.2, 0.0, 0.92, 1.0, 3.2],
		[-0.6, 0.1, 0.75, 1.0, 3.2], [-2.6, 0.25, 0.55, 0.72, 3.0], [-5.0, 0.42, 0.34, 0.42, 2.6], [-6.9, 0.5, 0.2, 0.28, 2.4],
	])
	# Breite Kanzel mit flachen Scheiben
	kit.side_profile(&"glass", [Vector2(5.05, 0.08), Vector2(4.35, 0.85), Vector2(3.1, 1.02), Vector2(2.5, 0.7), Vector2(2.5, 0.1)], 1.62, 0.0, 0.25)
	for z: float in [-0.81, 0.0, 0.81]:
		kit.pipe(&"paint", 0.045, [Vector3(5.08, 0.08, z * 0.96), Vector3(4.37, 0.88, z * 0.96), Vector3(3.1, 1.05, z * 0.96), Vector3(2.45, 0.75, z * 0.96)], 6)
	kit.pipe(&"paint", 0.045, [Vector3(4.37, 0.88, -0.8), Vector3(4.37, 0.88, 0.8)], 6)
	for flank: float in [-1.0, 1.0]:
		kit.pipe(&"paint", 0.05, [Vector3(3.7, 0.1, 0.84 * flank), Vector3(3.65, 0.96, 0.8 * flank)], 6)
		kit.spine(&"paint", [[1.5, 0.95, 0.2, 0.22], [1.0, 0.95, 0.38, 0.4], [-1.2, 0.95, 0.4, 0.4], [-1.9, 0.98, 0.3, 0.32]], 0.95 * flank)
		kit.tube(&"dark", 0.2, 0.05, Vector3(1.5, 0.95, 0.95 * flank), Vector3.RIGHT, -1.0, 16)
		kit.tube(&"shade", 0.26, 0.6, Vector3(-2.0, 1.0, 1.12 * flank), Vector3(-1.0, 0.0, 0.75 * flank), 0.24, 14)
		kit.tube(&"dark", 0.21, 0.04, Vector3(-2.22, 1.0, 1.29 * flank), Vector3(-1.0, 0.0, 0.75 * flank), -1.0, 14)
	_stub_wings(kit, model, -0.3, 0.12, 2.9, false)
	kit.box(&"shade", Vector3(2.8, 0.6, 1.0), Vector3(-0.2, 1.25, 0.0), Vector3.ZERO, 0.14)
	kit.tube(&"metal", 0.17, 2.4, Vector3(0.0, 2.4, 0.0), Vector3.UP, 0.13, 12)
	# Kanone rechts am Rumpf, Radarnase und Optik darunter
	kit.box(&"shade", Vector3(1.6, 0.34, 0.34), Vector3(1.4, -0.72, 1.02), Vector3.ZERO, 0.05)
	kit.tube(&"metal", 0.06, 2.0, Vector3(3.0, -0.72, 1.02), Vector3.RIGHT, 0.05, 10)
	kit.tube(&"metal", 0.09, 0.3, Vector3(3.9, -0.72, 1.02), Vector3.RIGHT, -1.0, 10)
	kit.ball(&"shade", Vector3(0.3, 0.32, 0.3), Vector3(5.2, -1.1, 0.0), 14)
	kit.box(&"glass", Vector3(0.05, 0.2, 0.26), Vector3(5.48, -1.1, 0.0), Vector3.ZERO, 0.01)
	_wheel_gear(kit, 0.3, 1.2, 4.6)
	kit.box(&"paint", Vector3(0.95, 0.08, 4.4), Vector3(-6.0, 0.55, 0.0), Vector3.ZERO, 0.02)
	for flank: float in [-1.0, 1.0]:
		kit.wing(&"paint", [Vector3(-5.6, -0.35, 2.2 * flank), Vector3(-5.9, 1.5, 2.2 * flank), Vector3(-6.7, 1.5, 2.2 * flank), Vector3(-6.7, -0.35, 2.2 * flank)], 0.08)
	kit.wing(&"paint", [Vector3(-5.6, 0.6, 0.0), Vector3(-6.8, 2.0, 0.0), Vector3(-7.7, 2.0, 0.0), Vector3(-7.3, 0.5, 0.0)], 0.12)
	_rotor(model, materials, Vector3(0.0, 2.15, 0.0), 7.2, 3, 0.52)
	_rotor(model, materials, Vector3(0.0, 3.35, 0.0), 7.2, 3, 0.52)
	model.rotors[1].rate = -model.rotors[1].rate
	_stripe(kit, -4.2, 0.9, 0.36)


## Zwei runde Kuppeln hintereinander, breiter Rumpf mit Kabine, stark hängende Flügel.
static func _mi24(kit: MeshKit, model: Dictionary, materials: Dictionary[StringName, Material]) -> void:
	kit.spine(&"paint", [
		[6.6, -0.75, 0.26, 0.24, 2.6], [6.0, -0.62, 0.5, 0.5, 2.8], [4.6, -0.42, 0.66, 0.78, 3.0], [2.8, -0.12, 0.84, 1.08, 3.2],
		[0.4, 0.0, 0.9, 1.15, 3.4], [-2.2, 0.08, 0.82, 1.0, 3.2], [-3.6, 0.35, 0.5, 0.66, 2.8], [-5.4, 0.55, 0.34, 0.42, 2.4], [-9.0, 0.85, 0.2, 0.26, 2.4],
	])
	for bubble: Array in [[5.35, 0.12, 0.72, 0.62, 0.54], [3.75, 0.72, 0.86, 0.72, 0.6]]:
		kit.ball(&"glass", Vector3(bubble[2], bubble[3], bubble[4]), Vector3(bubble[0], bubble[1], 0.0), 18)
		kit.pipe(&"paint", 0.04, [Vector3(bubble[0] - 0.1, bubble[1] - 0.1, bubble[4] * 1.0), Vector3(bubble[0] - 0.1, bubble[1] + bubble[3] * 0.72, bubble[4] * 0.72),
			Vector3(bubble[0] - 0.1, bubble[1] + bubble[3] * 1.0, 0.0), Vector3(bubble[0] - 0.1, bubble[1] + bubble[3] * 0.72, -bubble[4] * 0.72), Vector3(bubble[0] - 0.1, bubble[1] - 0.1, -bubble[4])], 6)
	# Triebwerke nebeneinander über der Kabine, Staubabscheider davor, Abgas zur Seite
	kit.box(&"paint", Vector3(4.6, 0.7, 1.5), Vector3(0.1, 1.35, 0.0), Vector3.ZERO, 0.25)
	for flank: float in [-1.0, 1.0]:
		kit.ball(&"shade", Vector3(0.36, 0.34, 0.34), Vector3(2.6, 1.42, 0.42 * flank), 16)
		kit.tube(&"dark", 0.3, 0.12, Vector3(2.36, 1.42, 0.42 * flank), Vector3.RIGHT, -1.0, 16)
		kit.tube(&"metal", 0.27, 0.45, Vector3(-0.5, 1.38, 0.88 * flank), Vector3(-0.35, 0.1, flank), 0.25, 14)
		kit.tube(&"dark", 0.22, 0.04, Vector3(-0.58, 1.4, 1.1 * flank), Vector3(-0.35, 0.1, flank), -1.0, 14)
		# Kabinentür mit Fenstern
		for i in 3:
			kit.box(&"glass", Vector3(0.42, 0.36, 0.03), Vector3(1.75 - i * 0.7, 0.32, 0.9 * flank), Vector3.ZERO, 0.015)
		kit.box(&"dark", Vector3(0.02, 1.35, 0.02), Vector3(2.15, -0.1, 0.895 * flank), Vector3.ZERO, 0.004)
	# Flügel mit deutlicher V-Stellung nach unten
	model.muzzles = []
	for flank: float in [-1.0, 1.0]:
		kit.wing(&"paint", [Vector3(0.9, 0.35, 0.8 * flank), Vector3(0.35, -0.35, 3.1 * flank), Vector3(-0.65, -0.35, 3.1 * flank), Vector3(-0.85, 0.35, 0.8 * flank)], 0.17)
		kit.box(&"shade", Vector3(1.5, 0.75, 0.07), Vector3(-0.1, -0.68, 3.12 * flank), Vector3.ZERO, 0.02)
		for i in 2:
			kit.tube(&"light", 0.1, 1.85, Vector3(0.0, -0.85 - i * 0.24, 3.12 * flank), Vector3.RIGHT, -1.0, 14)
			kit.tube(&"dark", 0.08, 0.03, Vector3(0.94, -0.85 - i * 0.24, 3.12 * flank), Vector3.RIGHT, -1.0, 12)
		for z: float in [1.55, 2.4]:
			var pod := Vector3(0.0, -0.62 - (z - 1.55) * 0.18, z * flank)
			kit.box(&"shade", Vector3(0.7, 0.4, 0.09), pod + Vector3.UP * 0.38, Vector3.ZERO, 0.02)
			kit.tube(&"shade", 0.26, 1.7, pod, Vector3.RIGHT, -1.0, 18)
			kit.tube(&"shade", 0.26, 0.4, pod - Vector3(1.05, 0.0, 0.0), Vector3.LEFT, 0.1, 18)
			for i in 9:
				var out := Vector3.ZERO if i == 8 else Vector3(0.0, sin(i * TAU / 8.0), cos(i * TAU / 8.0)) * 0.17
				kit.tube(&"dark", 0.042, 0.02, pod + Vector3(0.855, 0.0, 0.0) + out, Vector3.RIGHT, -1.0, 8)
		model.muzzles.append(Vector3(1.0, -0.9, 3.12 * flank))
	kit.box(&"shade", Vector3(2.4, 0.55, 0.9), Vector3(0.0, 1.9, 0.0), Vector3.ZERO, 0.18)
	kit.tube(&"metal", 0.2, 0.7, Vector3(0.0, 2.3, 0.0), Vector3.UP, 0.15, 12)
	# Bugturm mit vierläufigem Maschinengewehr, Optik links und rechts darunter
	kit.ball(&"shade", Vector3(0.3, 0.26, 0.3), Vector3(5.9, -1.15, 0.0), 14)
	for i in 4:
		kit.tube(&"metal", 0.022, 0.95, Vector3(6.55, -1.18 + (0.045 if i < 2 else -0.045), 0.045 if i % 2 else -0.045), Vector3.RIGHT, -1.0, 7)
	kit.box(&"shade", Vector3(0.75, 0.36, 0.34), Vector3(4.6, -1.3, 0.42), Vector3.ZERO, 0.08)
	kit.box(&"glass", Vector3(0.03, 0.22, 0.22), Vector3(4.99, -1.3, 0.42), Vector3.ZERO, 0.01)
	kit.tube(&"shade", 0.13, 0.7, Vector3(4.6, -1.22, -0.45), Vector3.RIGHT, 0.09, 12)
	_tail(kit, -8.8, 0.95, 2.2, -0.75)
	kit.box(&"paint", Vector3(0.85, 0.08, 3.4), Vector3(-7.9, 0.85, 0.0), Vector3.ZERO, 0.02)
	_rotor(model, materials, Vector3(0.0, 2.6, 0.0), 8.1, 5, 0.56)
	_tail_rotor(model, materials, Vector3(-9.5, 2.55, -0.4), 1.75, 3)
	_stripe(kit, -5.9, 1.08, 0.34)


## Schlanke Kampfdrohne mit zwei Leitwerksträgern, umgekehrtem V und Druckpropeller.
static func _tb2(kit: MeshKit, model: Dictionary, materials: Dictionary[StringName, Material]) -> void:
	kit.spine(&"light", [[3.0, 0.0, 0.06, 0.06], [2.7, 0.02, 0.26, 0.24], [1.8, 0.04, 0.36, 0.36, 2.6], [0.2, 0.08, 0.42, 0.4, 2.8], [-1.2, 0.1, 0.36, 0.34, 2.6], [-1.9, 0.1, 0.22, 0.22]], 0.0, 20)
	for flank: float in [-1.0, 1.0]:
		kit.wing(&"light", [Vector3(0.75, 0.12, 0.3 * flank), Vector3(0.5, 0.18, 1.5 * flank), Vector3(-0.55, 0.18, 1.5 * flank), Vector3(-0.75, 0.12, 0.3 * flank)], 0.14)
		kit.wing(&"light", [Vector3(0.5, 0.18, 1.5 * flank), Vector3(0.28, 0.34, 6.0 * flank), Vector3(-0.22, 0.34, 6.0 * flank), Vector3(-0.55, 0.18, 1.5 * flank)], 0.09)
		# Leitwerksträger, das umgekehrte V verbindet sie oben
		kit.tube(&"light", 0.075, 3.5, Vector3(-2.0, 0.16, 1.2 * flank), Vector3.RIGHT, -1.0, 10)
		kit.wing(&"light", [Vector3(-3.0, 0.16, 1.2 * flank), Vector3(-3.35, 1.25, 0.0), Vector3(-3.95, 1.25, 0.0), Vector3(-3.75, 0.16, 1.2 * flank)], 0.06)
		# Zwei Gleitbomben je Flügel
		for z: float in [1.75, 2.5]:
			kit.box(&"metal", Vector3(0.45, 0.12, 0.06), Vector3(0.05, 0.08, z * flank), Vector3.ZERO, 0.01)
			kit.tube(&"shade", 0.08, 0.75, Vector3(0.05, -0.05, z * flank), Vector3.RIGHT, -1.0, 12)
			kit.ball(&"glass", Vector3(0.1, 0.078, 0.078), Vector3(0.43, -0.05, z * flank), 10)
			for turn: float in [0.785, 2.356]:
				kit.box(&"shade", Vector3(0.16, 0.01, 0.34), Vector3(-0.27, -0.05, z * flank), Vector3(turn, 0.0, 0.0), 0.002)
		kit.pipe(&"metal", 0.03, [Vector3(0.0, -0.2, 0.3 * flank), Vector3(-0.1, -0.75, 0.75 * flank)], 6)
		kit.tube(&"rubber", 0.15, 0.09, Vector3(-0.1, -0.78, 0.8 * flank), Vector3.BACK, -1.0, 14)
	kit.pipe(&"metal", 0.03, [Vector3(2.2, -0.2, 0.0), Vector3(2.15, -0.78, 0.0)], 6)
	kit.tube(&"rubber", 0.12, 0.08, Vector3(2.15, -0.8, 0.0), Vector3.BACK, -1.0, 14)
	# Kamerakugel unter dem Bug
	kit.tube(&"shade", 0.17, 0.12, Vector3(1.35, -0.36, 0.0), Vector3.UP, -1.0, 14)
	kit.ball(&"dark", Vector3.ONE * 0.2, Vector3(1.35, -0.52, 0.0), 14)
	kit.box(&"team", Vector3(0.45, 0.02, 0.9), Vector3(0.0, 0.5, 0.0), Vector3.ZERO, 0.005)
	for flank: float in [-1.0, 1.0]:
		kit.box(&"team", Vector3(0.42, 0.02, 0.5), Vector3(0.02, 0.36, 5.0 * flank), Vector3(0.036 * flank, 0.0, 0.0), 0.004)
	model.muzzles = [Vector3(0.4, -0.1, -1.75), Vector3(0.4, -0.1, 1.75)]
	_propeller(model, materials, Vector3(-2.0, 0.1, 0.0), 0.85)
	model.drone = true


static func _slender(kit: MeshKit, model: Dictionary, materials: Dictionary[StringName, Material], shape: Dictionary) -> void:
	var front: float = shape.length * 0.42
	var rear: float = shape.length * 0.58
	var span: float = shape.span
	var bump: float = shape.nose
	var wing: float = shape.wing
	kit.spine(&"light", [
		[front, 0.02, 0.08, 0.08], [front - 0.3, 0.02 + bump * 0.18, 0.28, 0.2 + bump * 0.3], [front - 1.0, 0.02 + bump * 0.3, 0.4, 0.28 + bump * 0.42, 2.4],
		[front - 1.9, bump * 0.16, 0.38, 0.32 + bump * 0.16, 2.6], [0.0, 0.0, 0.36, 0.33, 2.8], [-rear * 0.6, 0.02, 0.32, 0.31, 2.6], [-rear + 0.35, 0.04, 0.24, 0.24],
	], 0.0, 20)
	kit.box(&"shade", Vector3(0.7, 0.22, 0.3), Vector3(-rear * 0.62, 0.38, 0.0), Vector3.ZERO, 0.08)
	kit.box(&"dark", Vector3(0.03, 0.14, 0.22), Vector3(-rear * 0.62 + 0.36, 0.39, 0.0), Vector3.ZERO, 0.01)
	model.muzzles = []
	for flank: float in [-1.0, 1.0]:
		kit.wing(&"light", [Vector3(0.55, wing, 0.25 * flank), Vector3(0.3, wing + 0.22, span * flank), Vector3(-0.12, wing + 0.22, span * flank), Vector3(-0.5, wing, 0.25 * flank)], 0.11)
		kit.wing(&"light", [Vector3(-rear + 1.2, 0.05, 0.15 * flank), Vector3(-rear + 0.55, 0.05 + 1.05 * shape.tail, 1.25 * flank),
			Vector3(-rear + 0.1, 0.05 + 1.05 * shape.tail, 1.25 * flank), Vector3(-rear + 0.35, 0.05, 0.15 * flank)], 0.06)
		for i in 2:
			var z := (1.45 + i * 1.0) * flank
			var y := wing + 0.22 * absf(z) / span
			kit.box(&"shade", Vector3(0.6, 0.14, 0.08), Vector3(0.05, y - 0.12, z), Vector3.ZERO, 0.02)
			for side: float in [-0.12, 0.12]:
				kit.tube(&"dark", 0.07, 1.15, Vector3(0.12, y - 0.27, z + side), Vector3.RIGHT, -1.0, 12)
				kit.ball(&"glass", Vector3(0.09, 0.068, 0.068), Vector3(0.7, y - 0.27, z + side), 10)
				for turn: float in [0.785, 2.356]:
					kit.box(&"metal", Vector3(0.16, 0.01, 0.26), Vector3(-0.36, y - 0.27, z + side), Vector3(turn, 0.0, 0.0), 0.002)
		model.muzzles.append(Vector3(0.75, wing - 0.1, 1.45 * flank))
		kit.box(&"team", Vector3(0.34, 0.02, 0.6), Vector3(0.05, wing + 0.255, span * 0.82 * flank), Vector3(0.032 * flank, 0.0, 0.0), 0.004)
	if shape.tail > 0.0:
		kit.wing(&"light", [Vector3(-rear + 1.0, -0.2, 0.0), Vector3(-rear + 0.6, -0.72, 0.0), Vector3(-rear + 0.25, -0.72, 0.0), Vector3(-rear + 0.3, -0.18, 0.0)], 0.05)
	kit.tube(&"shade", 0.17, 0.1, Vector3(front - 0.95, -0.3, 0.0), Vector3.UP, -1.0, 14)
	kit.ball(&"dark", Vector3.ONE * 0.21, Vector3(front - 0.95, -0.46, 0.0), 14)
	kit.box(&"team", Vector3(0.5, 0.02, 0.34), Vector3(-0.1, 0.345, 0.0), Vector3.ZERO, 0.005)
	_propeller(model, materials, Vector3(-rear + 0.2, 0.05, 0.0), 0.95)
	model.drone = true


static func _propeller(model: Dictionary, materials: Dictionary[StringName, Material], at: Vector3, reach: float) -> void:
	var kit := MeshKit.new()
	kit.mud_height = 0.0
	for side: float in [-1.0, 1.0]:
		kit.box(&"dark", Vector3(0.03, reach, reach * 0.16), Vector3(0.0, reach * 0.5 * side, 0.0), Vector3(0.0, 0.4 * side, 0.0), 0.006)
	kit.tube(&"dark", reach * 0.12, reach * 0.3, Vector3.ZERO, Vector3.LEFT, reach * 0.03, 12)
	model.rotors.append({mesh = kit.finish(materials), at = at, axis = Vector3.RIGHT, rate = 9.3, reach = reach})


## Zwei Sitze hintereinander unter eckiger Verglasung, der hintere höher.
static func _tandem_canopy(kit: MeshKit, front: float, sill: float, rise: float, length: float, width: float) -> void:
	var middle := front - length * 0.48
	var back := front - length
	kit.side_profile(&"glass", [
		Vector2(front, sill), Vector2(front - 0.55, sill + rise * 0.55), Vector2(middle + 0.1, sill + rise * 0.62),
		Vector2(middle - 0.3, sill + rise), Vector2(back + 0.35, sill + rise * 1.03), Vector2(back, sill + rise * 0.7), Vector2(back, sill),
	], width * 1.75, 0.0, 0.16)
	for flank: float in [-1.0, 1.0]:
		var z := width * 0.88 * flank
		kit.pipe(&"paint", 0.04, [Vector3(front, sill, z), Vector3(front - 0.55, sill + rise * 0.55, z * 0.92), Vector3(middle + 0.1, sill + rise * 0.62, z * 0.92),
			Vector3(middle - 0.3, sill + rise, z * 0.92), Vector3(back + 0.35, sill + rise * 1.03, z * 0.92), Vector3(back, sill + rise * 0.7, z)], 6)
		kit.pipe(&"paint", 0.04, [Vector3(middle + 0.1, sill, z), Vector3(middle + 0.1, sill + rise * 0.62, z * 0.92)], 6)
		kit.pipe(&"paint", 0.05, [Vector3(front + 0.1, sill, z), Vector3(back, sill, z)], 6)
	for x: float in [front - 0.55, middle + 0.1, middle - 0.3]:
		var top := sill + rise * (0.55 if x > middle + 0.2 else (0.62 if x > middle else 1.0))
		kit.pipe(&"paint", 0.04, [Vector3(x, top, -width * 0.8), Vector3(x, top, width * 0.8)], 6)


## Stummelflügel mit Lenkflugkörpern und Raketenbehältern.
static func _stub_wings(kit: MeshKit, model: Dictionary, x: float, y: float, reach: float, rails: bool) -> void:
	model.muzzles = []
	for flank: float in [-1.0, 1.0]:
		kit.wing(&"paint", [Vector3(x + 0.7, y + 0.05, 0.4 * flank), Vector3(x + 0.45, y, reach * flank),
			Vector3(x - 0.55, y, reach * flank), Vector3(x - 0.75, y + 0.05, 0.4 * flank)], 0.16)
		var outer := reach - 0.3
		var inner := reach - 1.05
		kit.box(&"shade", Vector3(0.8, 0.26, 0.1), Vector3(x, y - 0.18, outer * flank), Vector3.ZERO, 0.02)
		kit.box(&"shade", Vector3(0.8, 0.26, 0.1), Vector3(x, y - 0.18, inner * flank), Vector3.ZERO, 0.02)
		for i in 4:
			@warning_ignore("integer_division")
			var at := Vector3(x + 0.1, y - 0.42 - (i / 2) * 0.27, (outer + (i % 2 - 0.5) * 0.32) * flank)
			if rails:
				kit.tube(&"dark", 0.085, 1.55, at, Vector3.RIGHT, -1.0, 12)
				kit.ball(&"glass", Vector3(0.1, 0.082, 0.082), at + Vector3(0.78, 0.0, 0.0), 10)
				kit.box(&"metal", Vector3(1.4, 0.04, 0.05), at + Vector3(0.0, 0.11, 0.0), Vector3.ZERO, 0.008)
				for turn: float in [0.785, 2.356]:
					kit.box(&"metal", Vector3(0.22, 0.012, 0.32), at + Vector3(-0.6, 0.0, 0.0), Vector3(turn, 0.0, 0.0), 0.002)
			else:
				kit.tube(&"light", 0.105, 1.7, at, Vector3.RIGHT, -1.0, 14)
				kit.tube(&"dark", 0.085, 0.03, at + Vector3(0.855, 0.0, 0.0), Vector3.RIGHT, -1.0, 12)
		var pod := Vector3(x + 0.05, y - 0.52, inner * flank)
		kit.tube(&"shade", 0.24, 1.5, pod, Vector3.RIGHT, -1.0, 18)
		kit.tube(&"shade", 0.24, 0.25, pod - Vector3(0.87, 0.0, 0.0), Vector3.LEFT, 0.12, 18)
		for i in 7:
			var out := Vector3.ZERO if i == 6 else Vector3(0.0, sin(i * TAU / 6.0), cos(i * TAU / 6.0)) * 0.15
			kit.tube(&"dark", 0.05, 0.02, pod + Vector3(0.755, 0.0, 0.0) + out, Vector3.RIGHT, -1.0, 8)
		model.muzzles.append(Vector3(x + 0.9, y - 0.5, outer * flank))


static func _chin_gun(kit: MeshKit, at: Vector3, length: float) -> void:
	kit.tube(&"shade", 0.24, 0.24, at + Vector3.UP * 0.12, Vector3.UP, 0.28, 14)
	kit.box(&"metal", Vector3(0.75, 0.2, 0.22), at + Vector3(0.1, -0.08, 0.0), Vector3.ZERO, 0.04)
	kit.tube(&"metal", 0.045, length, at + Vector3(0.4 + length / 2.0, -0.08, 0.0), Vector3.RIGHT, 0.035, 10)
	kit.tube(&"metal", 0.065, 0.18, at + Vector3(0.4 + length, -0.08, 0.0), Vector3.RIGHT, -1.0, 10)


## Fahrwerk: zwei Räder seitlich bei `x`, eines bei `third`.
static func _wheel_gear(kit: MeshKit, x: float, side: float, third: float) -> void:
	for flank: float in [-1.0, 1.0]:
		kit.pipe(&"metal", 0.07, [Vector3(x + 0.5, -0.6, side * 0.55 * flank), Vector3(x, -1.55, side * flank)], 8)
		kit.tube(&"rubber", 0.33, 0.2, Vector3(x, -1.6, (side + 0.12) * flank), Vector3.BACK, -1.0, 18)
		kit.tube(&"shade", 0.16, 0.24, Vector3(x, -1.6, (side + 0.12) * flank), Vector3.BACK, -1.0, 12)
	kit.pipe(&"metal", 0.05, [Vector3(third + 0.35, 0.3 if third < 0.0 else -0.7, 0.0), Vector3(third, -0.75 if third < 0.0 else -1.6, 0.0)], 8)
	kit.tube(&"rubber", 0.2, 0.14, Vector3(third, -0.85 if third < 0.0 else -1.65, 0.0), Vector3.BACK, -1.0, 14)


## Seitenleitwerk am Ende des Auslegers.
static func _tail(kit: MeshKit, x: float, y: float, rise: float, sweep: float) -> void:
	kit.wing(&"paint", [Vector3(x + 0.75, y - 0.1, 0.0), Vector3(x + sweep + 0.35, y + rise, 0.0), Vector3(x + sweep - 0.45, y + rise, 0.0), Vector3(x - 0.35, y - 0.2, 0.0)], 0.17)
	kit.tube(&"shade", 0.17, 0.42, Vector3(x + sweep + 0.02, y + rise * 0.62, 0.0), Vector3.BACK, -1.0, 12)


static func _stripe(kit: MeshKit, x: float, top: float, width: float) -> void:
	kit.tube(&"team", width * 1.12, 0.34, Vector3(x, top - width * 1.3, 0.0), Vector3.RIGHT, width * 1.18, 18)


static func _rotor(model: Dictionary, materials: Dictionary[StringName, Material], at: Vector3, reach: float, blades: int, chord: float) -> void:
	var kit := MeshKit.new()
	kit.mud_height = 0.0
	kit.tube(&"metal", 0.3, 0.26, Vector3.ZERO, Vector3.UP, 0.24, 16)
	for i in blades:
		kit.place(Transform3D(Basis(Vector3.UP, i * TAU / blades), Vector3.ZERO))
		kit.box(&"metal", Vector3(0.95, 0.1, 0.16), Vector3(0.6, 0.03, 0.0), Vector3.ZERO, 0.02)
		# Zur Spitze hin hängt das Blatt leicht durch.
		kit.wing(&"dark", [Vector3(0.95, 0.03, -chord / 2.0), Vector3(reach * 0.92, -0.06, -chord / 2.0), Vector3(reach * 0.92, -0.06, chord / 2.0), Vector3(0.95, 0.03, chord / 2.0)], 0.045)
		kit.wing(&"dark", [Vector3(reach * 0.92, -0.06, -chord / 2.0), Vector3(reach, -0.1, -chord * 0.1), Vector3(reach, -0.1, chord / 2.0), Vector3(reach * 0.92, -0.06, chord / 2.0)], 0.04)
	kit.place()
	model.rotors.append({mesh = kit.finish(materials), at = at, axis = Vector3.UP, rate = 3.7, reach = reach, blades = blades})


static func _tail_rotor(model: Dictionary, materials: Dictionary[StringName, Material], at: Vector3, reach: float, blades: int) -> void:
	var kit := MeshKit.new()
	kit.mud_height = 0.0
	kit.tube(&"metal", 0.13, 0.2, Vector3.ZERO, Vector3.BACK, 0.1, 12)
	for i in blades:
		kit.place(Transform3D(Basis(Vector3.BACK, i * TAU / blades), Vector3.ZERO))
		kit.box(&"dark", Vector3(reach - 0.1, 0.2, 0.03), Vector3(reach / 2.0 + 0.05, 0.0, 0.0), Vector3(0.18, 0.0, 0.0), 0.006)
	kit.place()
	model.rotors.append({mesh = kit.finish(materials), at = at, axis = Vector3.BACK, rate = 7.3, reach = reach})


## Kleine Starrflügler mit Propeller, Kamera unter dem Rumpf.
static func _drone(kit: MeshKit, model: Dictionary, materials: Dictionary[StringName, Material], id: String) -> void:
	kit.place(Transform3D(Basis.from_scale(Vector3.ONE * DRONE_SCALE), Vector3.ZERO))
	var pusher := false
	var span := 1.5
	var nose := 0.75
	match id:
		"rq_20b":
			# Kantiger Rumpf, gerade Flügel oben, Propeller vorn
			span = 1.4
			nose = 0.62
			kit.side_profile(&"light", [Vector2(0.6, -0.02), Vector2(0.55, -0.16), Vector2(-0.35, -0.18), Vector2(-0.45, 0.04), Vector2(0.45, 0.06)], 0.2, 0.0, 0.03)
			kit.tube(&"dark", 0.022, 0.95, Vector3(-0.8, 0.0, 0.0), Vector3.RIGHT, -1.0, 8)
			_drone_wing(kit, 0.12, 0.1, span, 0.34, 0.22, 0.03)
			kit.box(&"light", Vector3(0.2, 0.02, 0.62), Vector3(-1.2, 0.02, 0.0), Vector3.ZERO, 0.005)
			kit.box(&"light", Vector3(0.2, 0.3, 0.02), Vector3(-1.22, 0.16, 0.0), Vector3.ZERO, 0.005)
		"luna":
			# Schlanker Segler mit V-Leitwerk und Druckpropeller
			span = 2.08
			pusher = true
			nose = -0.55
			kit.spine(&"light", [[1.15, 0.0, 0.03, 0.03], [0.95, 0.0, 0.11, 0.12], [0.2, 0.02, 0.13, 0.15], [-0.45, 0.03, 0.08, 0.09]], 0.0, 14)
			_drone_wing(kit, 0.12, 0.14, span, 0.3, 0.16, 0.05)
			for flank: float in [-1.0, 1.0]:
				kit.tube(&"light", 0.022, 1.3, Vector3(-0.75, 0.13, 0.42 * flank), Vector3.RIGHT, -1.0, 8)
				kit.wing(&"light", [Vector3(-1.2, 0.13, 0.42 * flank), Vector3(-1.28, 0.42, 0.02 * flank), Vector3(-1.46, 0.42, 0.02 * flank), Vector3(-1.44, 0.13, 0.42 * flank)], 0.02)
		"ch_802":
			span = 1.75
			nose = 0.82
			kit.spine(&"light", [[0.8, 0.0, 0.05, 0.05], [0.6, 0.0, 0.11, 0.12], [0.0, 0.0, 0.11, 0.12], [-0.5, 0.02, 0.04, 0.05], [-1.2, 0.05, 0.025, 0.03]], 0.0, 14)
			_drone_wing(kit, 0.15, 0.13, span, 0.3, 0.18, 0.04)
			kit.box(&"light", Vector3(0.2, 0.02, 0.8), Vector3(-1.15, 0.34, 0.0), Vector3.ZERO, 0.005)
			kit.wing(&"light", [Vector3(-0.95, 0.05, 0.0), Vector3(-1.08, 0.34, 0.0), Vector3(-1.26, 0.34, 0.0), Vector3(-1.24, 0.05, 0.0)], 0.02)
		"leleka_100":
			# Dicker Rumpf mit der Kamera im Bug, gepfeilte Flügel, V-Leitwerk mit Druckpropeller
			span = 1.15
			pusher = true
			nose = -0.74
			kit.spine(&"light", [[0.62, -0.01, 0.05, 0.05], [0.5, 0.0, 0.1, 0.1], [0.25, 0.01, 0.12, 0.12], [-0.2, 0.03, 0.1, 0.1], [-0.68, 0.05, 0.035, 0.035]], 0.0, 16)
			kit.ball(&"dark", Vector3(0.07, 0.05, 0.075), Vector3(0.58, -0.03, 0.0), 12)
			_drone_wing(kit, 0.05, 0.08, span, 0.42, 0.17, 0.05)
			for flank: float in [-1.0, 1.0]:
				kit.wing(&"light", [Vector3(-0.42, 0.06, 0.03 * flank), Vector3(-0.62, 0.36, 0.34 * flank), Vector3(-0.76, 0.36, 0.34 * flank), Vector3(-0.64, 0.06, 0.03 * flank)], 0.02)
			kit.tube(&"dark", 0.008, 0.22, Vector3(0.1, 0.2, 0.0), Vector3.UP, -1.0, 6)
		"orlan_10":
			# Tiefer, kantiger Rumpf mit runder Motorhaube
			span = 1.55
			nose = 0.84
			kit.tube(&"shade", 0.15, 0.24, Vector3(0.7, 0.0, 0.0), Vector3.RIGHT, 0.12, 16)
			kit.side_profile(&"light", [Vector2(0.62, 0.14), Vector2(0.62, -0.17), Vector2(-0.25, -0.2), Vector2(-1.1, 0.0), Vector2(-1.1, 0.07), Vector2(-0.2, 0.15)], 0.24, 0.0, 0.04)
			_drone_wing(kit, 0.12, 0.16, span, 0.32, 0.24, 0.02)
			kit.box(&"light", Vector3(0.2, 0.02, 0.78), Vector3(-1.02, 0.07, 0.0), Vector3.ZERO, 0.005)
			kit.wing(&"light", [Vector3(-0.8, 0.05, 0.0), Vector3(-0.96, 0.4, 0.0), Vector3(-1.16, 0.4, 0.0), Vector3(-1.12, 0.03, 0.0)], 0.025)
	# Kamera
	kit.ball(&"dark", Vector3.ONE * 0.07, Vector3(0.3, -0.2, 0.0), 12)
	kit.box(&"team", Vector3(0.16, 0.025, 0.5), Vector3(0.12, 0.17, 0.0), Vector3.ZERO, 0.004)
	kit.place()
	var propeller := MeshKit.new()
	propeller.mud_height = 0.0
	for side: float in [-1.0, 1.0]:
		propeller.box(&"dark", Vector3(0.02, 0.5, 0.09), Vector3(0.0, 0.25 * side, 0.0), Vector3(0.0, 0.4 * side, 0.0), 0.004)
	propeller.tube(&"dark", 0.05, 0.14, Vector3.ZERO, Vector3.RIGHT, 0.01 if not pusher else 0.05, 10)
	model.rotors.append({mesh = propeller.finish(materials), at = Vector3(nose, 0.0, 0.0) * DRONE_SCALE, axis = Vector3.RIGHT, rate = 9.3, reach = 0.5})
	model.drone = true


static func _drone_wing(kit: MeshKit, x: float, y: float, span: float, root: float, tip: float, rise: float) -> void:
	for flank: float in [-1.0, 1.0]:
		kit.wing(&"light", [Vector3(x + root / 2.0, y, 0.0), Vector3(x + tip / 2.0, y + rise, span * flank),
			Vector3(x - tip / 2.0, y + rise, span * flank), Vector3(x - root / 2.0, y, 0.0)], 0.035)
