# SPDX-License-Identifier: GPL-3.0-or-later
class_name SoldierFactory
extends RefCounted
## Baut die Soldaten eines Trupps als ein einziges Modell. Jeder Platz im Trupp trägt eine Auswahl
## der Teile, alles andere blendet `soldier.gdshader` aus. So sieht jeder anders aus, und trotzdem
## genügt ein Zeichenaufruf. Vorne ist +x, oben +y, rechts +z.

## Jedes Teil gehört zu einem Knochen und ist in dessen System gebaut: Becken und Brust ab der Hüfte,
## der Kopf ab dem Hals, Glieder ab ihrem oberen Gelenk nach unten, die Waffe ab dem Griff.
enum Bone {
	PELVIS, CHEST, HEAD, LEFT_THIGH, RIGHT_THIGH, LEFT_SHIN, RIGHT_SHIN, LEFT_FOOT, RIGHT_FOOT, RIGHT_ARM, LEFT_ARM,
	RIGHT_HAND, LEFT_HAND, WEAPON, MAGAZINE,
}
## Was ein Soldat in den Händen hält, in der Reihenfolge des Shaders
enum Hold { RIFLE, TUBE, PAD }

## Aufgaben im Trupp mit dem, was man ihnen ansieht. `gun` ist die Bauform der Waffe, `pack` das
## Gepäck auf dem Rücken, `kit` alles Übrige.
const ROLES: Dictionary[String, Dictionary] = {
	leader = {gun = "rifle", pack = "radio", kit = ["headset", "map", "glasses", "pads"]},
	rifleman = {gun = "rifle", pack = "assault", kit = ["goggles", "roll"]},
	gunner = {gun = "machine_gun", pack = "ammo", kit = ["belts", "sleeves", "pads"]},
	grenadier = {gun = "grenadier", pack = "", kit = ["bandolier", "mask", "glasses"]},
	medic = {gun = "rifle", pack = "large", kit = ["scarf", "canteen"]},
	breacher = {gun = "rifle", pack = "tube", kit = ["mask", "pads", "goggles"]},
	marksman = {gun = "marksman", pack = "assault", kit = ["scarf", "sleeves", "glasses"]},
	loader = {gun = "rifle", pack = "spare", kit = ["glasses", "canteen"]},
	watch = {gun = "rifle", pack = "assault", kit = ["headset", "goggles", "pads"]},
	launcher = {gun = "launcher", pack = "", kit = ["glasses", "pads", "map"]},
	pilot = {gun = "pad", pack = "radio", kit = ["headset", "glasses", "slung"]},
	fpv = {gun = "pad", pack = "aerials", kit = ["viewer", "slung", "pads"]},
	mechanic = {gun = "wrench", pack = "", kit = ["glasses", "pads", "sleeves"]},
	welder = {gun = "torch", pack = "", kit = ["mask", "goggles", "pads"]},
}

## Was die Nationen unterscheidet: Farbe von Waffe, Schaft und Magazin, Bauart des Gewehrs, Krümmung
## des Magazins, Helm mit freien Ohren oder heruntergezogen, ob er einen Überzug trägt.
const NATIONS: Array[Dictionary] = [
	{gun = Color(0.3, 0.23, 0.15), stock = Color(0.33, 0.26, 0.17), magazine = Color(0.3, 0.24, 0.16), form = "western", curve = 0.1, silenced = true, sight = "large", high_cut = true, cover = true, boot = Color(0.25, 0.18, 0.11)},
	{gun = Color(0.14, 0.14, 0.11), stock = Color(0.15, 0.15, 0.12), magazine = Color(0.05, 0.05, 0.05), form = "western", curve = 0.25, silenced = false, sight = "tube", high_cut = true, cover = true, boot = Color(0.12, 0.09, 0.06)},
	{gun = Color(0.05, 0.055, 0.055), stock = Color(0.055, 0.06, 0.06), magazine = Color(0.05, 0.05, 0.05), form = "western", curve = 0.4, silenced = false, sight = "tube", high_cut = false, cover = false, boot = Color(0.07, 0.06, 0.05)},
	{gun = Color(0.035, 0.035, 0.037), stock = Color(0.04, 0.04, 0.042), magazine = Color(0.045, 0.045, 0.045), form = "eastern", curve = 0.75, silenced = false, sight = "tube", high_cut = false, cover = true, boot = Color(0.05, 0.045, 0.04)},
	{gun = Color(0.04, 0.04, 0.04), stock = Color(0.12, 0.06, 0.03), magazine = Color(0.16, 0.06, 0.025), form = "eastern", curve = 0.75, silenced = false, sight = "dot", high_cut = true, cover = false, boot = Color(0.16, 0.12, 0.08)},
]

const THIGH := 0.43
const SHIN := 0.41
const UPPER_ARM := 0.29
const FOREARM := 0.27
## Griff der Waffe im Anschlag über den Füßen: stehend, kniend und liegend. Entspricht den Zahlen im
## Shader, dazu die Höhe der Hüfte.
## Als `PackedVector3Array` lesen, in einer Konstanten legt Godot hier nur einfache Arrays an.
const GRIPS: Array[Array] = [
	[Vector3(0.26, 1.344, 0.08), Vector3(0.28, 0.96, 0.08), Vector3(0.4, 0.32, 0.08)],
	[Vector3(0.28, 1.444, 0.16), Vector3(0.28, 1.07, 0.16), Vector3(0.4, 0.35, 0.16)],
	[Vector3(0.36, 1.194, 0.0), Vector3(0.36, 0.82, 0.0), Vector3(0.35, 0.27, 0.0)],
]
## Dreht die Längsachse von `MeshKit.spine` nach oben. Dessen Höhe zeigt dann nach hinten.
const _UPRIGHT := Transform3D(Basis(Vector3.UP, Vector3.LEFT, Vector3.BACK), Vector3.ZERO)
const _EVERYONE := 255

var _nation := {}
var _faction := 0
var _colors: Dictionary[StringName, Color] = {}
var _arrays := []
## Plätze je Merkmal, ein Bit je Platz
var _bits: Dictionary[String, int] = {}


## Modell mit einem Platz je Eintrag in `roles`. `launcher` ist der Typ, dessen Startrohr
## die Aufgabe `launcher` trägt.
static func build(faction: int, uniform: Dictionary, roles: Array[String], launcher := "") -> ArrayMesh:
	return SoldierFactory.new(faction, uniform)._assemble(roles, launcher)


## Haltung der Waffe je Platz für den Shader
static func holds(roles: Array[String]) -> int:
	var packed := 0
	for i in roles.size():
		packed |= hold_of(roles[i]) << (i * 2)
	return packed


static func hold_of(role: String) -> Hold:
	match ROLES[role].gun:
		"launcher": return Hold.TUBE
		"pad", "wrench", "torch": return Hold.PAD
	return Hold.RIFLE


## Mündung vom Griff aus
static func muzzle(role: String) -> Vector3:
	match ROLES[role].gun:
		"launcher": return Vector3(0.67, 0.12, 0.04)
		"machine_gun": return Vector3(0.98, 0.03, 0.0)
		"marksman": return Vector3(0.88, 0.03, 0.0)
	return Vector3(0.76, 0.03, 0.0)


func _init(faction: int, uniform: Dictionary) -> void:
	_faction = faction
	_nation = NATIONS[faction]
	var gear: Color = uniform.gear
	var is_covered: bool = _nation.cover
	_colors = {
		&"cloth": Color(1.0, 1.0, 1.0, 0.5), &"dim": Color(0.78, 0.78, 0.78, 0.5),
		&"helmet": Color(0.92, 0.92, 0.92, 0.5) if is_covered else Color(gear * 0.95, 1.0),
		&"gear": Color(gear, 1.0), &"pouch": Color(gear * 0.74, 1.0), &"strap": Color(gear * 0.55, 1.0),
		&"skin": Color(0.44, 0.28, 0.2, 0.75), &"glove": Color(gear * 0.42, 1.0), &"boot": Color(_nation.boot, 1.0),
		&"sole": Color(0.03, 0.028, 0.026), &"black": Color(0.03, 0.03, 0.032), &"tube": Color(0.17, 0.19, 0.12),
		&"glass": Color(0.04, 0.06, 0.08), &"team": Color(1.0, 1.0, 1.0, 0.0), &"gun": _nation.gun, &"stock": _nation.stock,
		&"magazine": _nation.magazine, &"scarf": Color(uniform.third * 1.25, 1.0), &"brass": Color(0.32, 0.22, 0.08),
	}
	_arrays.resize(Mesh.ARRAY_MAX)
	_arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array()
	_arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array()
	_arrays[Mesh.ARRAY_COLOR] = PackedColorArray()
	_arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array()
	_arrays[Mesh.ARRAY_TEX_UV2] = PackedVector2Array()


func _assemble(roles: Array[String], launcher: String) -> ArrayMesh:
	for i in roles.size():
		var role := ROLES[roles[i]]
		for mark: String in ["gun:" + role.gun, "pack:" + role.pack] + role.kit:
			_bits[mark] = _bits.get(mark, 0) | 1 << i
	_trunk()
	_head()
	_limbs()
	_packs(launcher)
	for gun: String in ["rifle", "grenadier", "marksman", "machine_gun"]:
		if _bits.has("gun:" + gun):
			_rifle(gun)
	if _bits.has("gun:pad"):
		_controller()
	if _bits.has("gun:torch"):
		_tools()
	if _bits.has("gun:launcher"):
		_part(Bone.WEAPON, "gun:launcher", func(kit: MeshKit) -> void: _launcher(kit, launcher))
	return _finish()


## Baut ein Teil für alle, auf die `mark` zutrifft. Ohne `mark` tragen es alle, mit einem Minus davor
## alle anderen.
func _part(bone: Bone, mark: String, make: Callable) -> void:
	var bits := _EVERYONE
	if mark.begins_with("-"):
		bits = _EVERYONE & ~_bits.get(mark.substr(1), 0)
	elif mark:
		bits = _bits.get(mark, 0)
	if bits == 0:
		return
	var kit := MeshKit.new()
	make.call(kit)
	kit.append_to(_arrays, _colors, Vector2(bone, 0.0), Vector2(bits, 0.0))


## Gemeinsame Ecken zusammenfassen und gröbere Fassungen für die Ferne anlegen
func _finish() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.create_from_arrays(_arrays)
	tool.index()
	var source := ImporterMesh.new()
	source.add_surface(Mesh.PRIMITIVE_TRIANGLES, tool.commit_to_arrays())
	source.generate_lods(50.0, 60.0, [])
	return source.get_mesh()


## Senkrechter Körper aus Stationen [Höhe, Versatz nach hinten, halbe Breite, halbe Tiefe, Kantigkeit]
static func _upright(kit: MeshKit, material: StringName, stations: Array, z := 0.0, sides := 10) -> void:
	kit.place(_UPRIGHT)
	kit.spine(material, stations, z, sides)
	kit.place()


func _trunk() -> void:
	_part(Bone.PELVIS, "", func(kit: MeshKit) -> void:
		_upright(kit, &"cloth", [[-0.07, 0.0, 0.1, 0.085], [0.0, 0.005, 0.168, 0.118, 2.4], [0.09, 0.0, 0.166, 0.115, 2.4], [0.18, 0.0, 0.158, 0.11, 2.3]])
		_upright(kit, &"strap", [[0.105, 0.0, 0.174, 0.124, 2.4], [0.15, 0.0, 0.17, 0.122, 2.4]])
		for spot: Vector2 in [Vector2(-0.13, -0.08), Vector2(-0.13, 0.08), Vector2(0.0, -0.18)]:
			kit.box(&"pouch", Vector3(0.07, 0.1, 0.085), Vector3(spot.x, 0.1, spot.y), Vector3.ZERO, 0.015))
	_part(Bone.PELVIS, "canteen", func(kit: MeshKit) -> void:
		_upright(kit, &"gear", [[0.0, 0.1, 0.045, 0.035], [0.13, 0.1, 0.05, 0.04], [0.16, 0.1, 0.02, 0.02]], 0.16, 8))
	_part(Bone.CHEST, "", func(kit: MeshKit) -> void:
		_upright(kit, &"cloth", [
			[0.1, 0.0, 0.158, 0.108, 2.3], [0.26, 0.0, 0.172, 0.118, 2.4], [0.4, 0.0, 0.196, 0.126, 2.4], [0.5, 0.008, 0.2, 0.112, 2.3],
			[0.555, 0.01, 0.12, 0.085], [0.6, 0.008, 0.068, 0.064]])
		# Schutzweste, vorne die Magazintaschen
		_upright(kit, &"gear", [
			[0.17, 0.0, 0.172, 0.135, 3.0], [0.2, 0.0, 0.182, 0.15, 3.0], [0.42, 0.0, 0.188, 0.156, 3.0], [0.5, 0.006, 0.142, 0.142, 3.0],
			[0.535, 0.01, 0.11, 0.11, 3.0]])
		for i in 3:
			var z := (i - 1) * 0.088
			kit.box(&"pouch", Vector3(0.055, 0.15, 0.078), Vector3(0.168, 0.26, z), Vector3(0.0, -z * 1.6, 0.03), 0.016)
			kit.box(&"magazine", Vector3(0.03, 0.03, 0.055), Vector3(0.168, 0.345, z), Vector3(0.0, -z * 1.6, 0.03), 0.006)
		kit.box(&"gear", Vector3(0.022, 0.1, 0.2), Vector3(0.156, 0.42, 0.0), Vector3(0.0, 0.0, 0.08), 0.008)
		for side: float in [-1.0, 1.0]:
			# Träger über den Schultern, darauf die Farbe des Spielers, damit man sie von oben sieht
			kit.box(&"strap", Vector3(0.2, 0.026, 0.062), Vector3(-0.005, 0.545, 0.115 * side), Vector3(0.35 * side, 0.0, 0.0), 0.008)
			kit.box(&"team", Vector3(0.085, 0.012, 0.075), Vector3(-0.01, 0.548, 0.172 * side), Vector3(0.5 * side, 0.0, 0.0), 0.003)
			kit.box(&"pouch", Vector3(0.12, 0.13, 0.04), Vector3(0.0, 0.28, 0.192 * side), Vector3.ZERO, 0.012)
		# Funkgerät an der Weste
		kit.box(&"black", Vector3(0.035, 0.12, 0.05), Vector3(0.14, 0.42, -0.14), Vector3(0.0, 0.4, 0.0), 0.008)
		kit.tube(&"black", 0.005, 0.2, Vector3(0.13, 0.57, -0.15), Vector3(-0.15, 1.0, -0.1), -1.0, 4))
	_part(Bone.CHEST, "map", func(kit: MeshKit) -> void:
		kit.box(&"pouch", Vector3(0.05, 0.13, 0.17), Vector3(0.182, 0.42, 0.02), Vector3(0.0, 0.0, 0.1), 0.012)
		kit.box(&"glass", Vector3(0.012, 0.09, 0.13), Vector3(0.21, 0.425, 0.02), Vector3(0.0, 0.0, 0.1), 0.003))
	_part(Bone.CHEST, "belts", func(kit: MeshKit) -> void:
		# Patronengurt quer über der Brust
		for i in 12:
			var share := i / 11.0
			var z := lerpf(-0.17, 0.17, share)
			kit.box(&"brass", Vector3(0.035, 0.03, 0.05), Vector3(0.2 - z * z * 1.7, lerpf(0.5, 0.2, share), z), Vector3(0.9, -z * 2.2, 0.0), 0.008))
	_part(Bone.CHEST, "bandolier", func(kit: MeshKit) -> void:
		for i in 5:
			var z := (i - 2) * 0.066
			kit.tube(&"brass", 0.021, 0.05, Vector3(0.202 - z * z * 1.6, 0.375, z), Vector3.UP, 0.017, 7)
			kit.tube(&"pouch", 0.024, 0.055, Vector3(0.2 - z * z * 1.6, 0.33, z), Vector3.UP, -1.0, 7))


func _head() -> void:
	_part(Bone.HEAD, "", func(kit: MeshKit) -> void:
		_upright(kit, &"skin", [
			[-0.03, 0.005, 0.055, 0.055], [0.05, 0.0, 0.052, 0.055], [0.065, -0.018, 0.058, 0.082], [0.105, -0.018, 0.071, 0.094], [0.15, -0.008, 0.079, 0.1],
			[0.21, 0.0, 0.076, 0.098], [0.25, 0.0, 0.05, 0.07]], 0.0, 10)
		kit.box(&"skin", Vector3(0.03, 0.045, 0.024), Vector3(0.115, 0.13, 0.0), Vector3(0.0, 0.0, 0.3), 0.008)
		_helmet(kit))
	_part(Bone.HEAD, "headset", func(kit: MeshKit) -> void:
		for side: float in [-1.0, 1.0]:
			kit.tube(&"black", 0.042, 0.035, Vector3(0.0, 0.13, 0.092 * side), Vector3.BACK, 0.036, 8)
		kit.tube(&"black", 0.005, 0.11, Vector3(0.06, 0.09, -0.085), Vector3(1.0, -0.25, 0.35), -1.0, 4))
	_part(Bone.HEAD, "glasses", func(kit: MeshKit) -> void:
		kit.box(&"glass", Vector3(0.03, 0.036, 0.135), Vector3(0.098, 0.158, 0.0), Vector3.ZERO, 0.012))
	_part(Bone.HEAD, "goggles", func(kit: MeshKit) -> void:
		# Auf den Helm geschoben, das Band läuft außen herum.
		kit.box(&"black", Vector3(0.05, 0.062, 0.15), Vector3(0.128, 0.225, 0.0), Vector3(0.0, 0.0, 0.35), 0.018)
		kit.box(&"glass", Vector3(0.012, 0.042, 0.125), Vector3(0.155, 0.234, 0.0), Vector3(0.0, 0.0, 0.35), 0.004)
		_upright(kit, &"strap", [[0.196, 0.004, 0.129, 0.146], [0.222, 0.004, 0.123, 0.139]], 0.0, 12))
	_part(Bone.HEAD, "mask", func(kit: MeshKit) -> void:
		_upright(kit, &"strap", [[-0.02, 0.0, 0.066, 0.068], [0.05, -0.012, 0.062, 0.078], [0.07, -0.018, 0.068, 0.096], [0.128, -0.016, 0.08, 0.107], [0.136, -0.016, 0.074, 0.1]], 0.0, 10))
	_part(Bone.HEAD, "scarf", func(kit: MeshKit) -> void:
		_upright(kit, &"scarf", [[-0.045, -0.005, 0.1, 0.1], [-0.01, -0.012, 0.112, 0.116], [0.035, -0.01, 0.092, 0.1], [0.055, -0.008, 0.07, 0.08]], 0.0, 9)
		kit.box(&"scarf", Vector3(0.03, 0.11, 0.09), Vector3(0.105, -0.06, 0.025), Vector3(0.2, 0.0, 0.1), 0.012))
	_part(Bone.HEAD, "viewer", func(kit: MeshKit) -> void:
		# Videobrille, damit sieht er durch die Kamera der Drohne.
		kit.box(&"black", Vector3(0.09, 0.085, 0.165), Vector3(0.13, 0.155, 0.0), Vector3.ZERO, 0.02)
		kit.box(&"gun", Vector3(0.012, 0.06, 0.13), Vector3(0.178, 0.155, 0.0), Vector3.ZERO, 0.004)
		_upright(kit, &"black", [[0.14, 0.0, 0.1, 0.12], [0.172, 0.0, 0.1, 0.12]], 0.0, 10)
		for side: float in [-1.0, 1.0]:
			kit.tube(&"black", 0.006, 0.08, Vector3(0.14, 0.23, 0.06 * side), Vector3(0.0, 1.0, 0.4 * side), -1.0, 5))


## Hoch geschnitten bleiben die Ohren frei, sonst reicht der Helm über sie.
func _helmet(kit: MeshKit) -> void:
	_upright(kit, &"helmet", [
		[0.168, 0.004, 0.117, 0.133], [0.19, 0.004, 0.12, 0.137], [0.225, 0.004, 0.113, 0.128], [0.26, 0.004, 0.09, 0.103], [0.284, 0.004, 0.055, 0.064],
		[0.293, 0.004, 0.018, 0.022]], 0.0, 12)
	kit.box(&"helmet", Vector3(0.05, 0.016, 0.15), Vector3(0.12, 0.176, 0.0), Vector3(0.0, 0.0, -0.22), 0.006)
	var low := 0.115 if _nation.high_cut else 0.085
	_upright(kit, &"helmet", [[low, 0.062, 0.088, 0.078, 2.4], [0.175, 0.03, 0.113, 0.106, 2.2]], 0.0, 10)
	for side: float in [-1.0, 1.0]:
		if _nation.high_cut:
			kit.box(&"black", Vector3(0.12, 0.02, 0.012), Vector3(-0.005, 0.182, 0.122 * side), Vector3.ZERO, 0.003)
		else:
			kit.box(&"helmet", Vector3(0.1, 0.07, 0.022), Vector3(-0.012, 0.145, 0.108 * side), Vector3(0.1 * side, 0.0, 0.0), 0.009)
		kit.box(&"strap", Vector3(0.014, 0.1, 0.008), Vector3(0.035, 0.1, 0.079 * side), Vector3(-0.15 * side, 0.0, 0.25), 0.002)
	if _faction in [0, 1, 4]:
		# Halterung für das Nachtsichtgerät, hinten das Gegengewicht
		kit.box(&"black", Vector3(0.026, 0.05, 0.04), Vector3(0.135, 0.212, 0.0), Vector3(0.0, 0.0, 0.3), 0.006)
		kit.box(&"pouch", Vector3(0.03, 0.05, 0.085), Vector3(-0.138, 0.2, 0.0), Vector3(0.0, 0.0, -0.2), 0.008)


func _limbs() -> void:
	for side: float in [-1.0, 1.0]:
		var is_left := side < 0.0
		_part(Bone.LEFT_THIGH if is_left else Bone.RIGHT_THIGH, "", func(kit: MeshKit) -> void:
			_upright(kit, &"cloth", [
				[-THIGH - 0.02, -0.002, 0.062, 0.066], [-THIGH + 0.05, 0.0, 0.072, 0.076], [-0.22, 0.004, 0.088, 0.096], [-0.08, 0.004, 0.097, 0.108],
				[0.02, 0.008, 0.088, 0.102], [0.06, 0.008, 0.05, 0.07]], 0.0, 9)
			kit.box(&"dim", Vector3(0.12, 0.15, 0.03), Vector3(-0.005, -0.24, 0.085 * side), Vector3(0.05 * side, 0.0, 0.0), 0.012)
			if not is_left:
				kit.box(&"strap", Vector3(0.12, 0.13, 0.035), Vector3(0.02, -0.1, 0.108), Vector3(0.0, 0.0, 0.15), 0.01)
				kit.box(&"black", Vector3(0.05, 0.08, 0.026), Vector3(-0.02, -0.02, 0.115), Vector3(0.0, 0.0, 0.35), 0.008))
		_part(Bone.LEFT_SHIN if is_left else Bone.RIGHT_SHIN, "", func(kit: MeshKit) -> void:
			_upright(kit, &"cloth", [
				[-0.3, 0.004, 0.046, 0.052], [-0.28, 0.004, 0.068, 0.074], [-0.23, 0.006, 0.066, 0.075], [-0.12, 0.012, 0.064, 0.076], [0.0, 0.0, 0.064, 0.07],
				[0.04, 0.0, 0.04, 0.045]], 0.0, 9)
			_upright(kit, &"boot", [[-SHIN - 0.02, 0.004, 0.043, 0.055], [-0.34, 0.006, 0.044, 0.053], [-0.28, 0.006, 0.051, 0.059]], 0.0, 9))
		_part(Bone.LEFT_SHIN if is_left else Bone.RIGHT_SHIN, "pads", func(kit: MeshKit) -> void:
			kit.box(&"gear", Vector3(0.036, 0.15, 0.1), Vector3(0.068, 0.0, 0.0), Vector3(0.0, 0.0, 0.05), 0.016)
			for y: float in [-0.055, 0.05]:
				_upright(kit, &"strap", [[y - 0.012, 0.004, 0.071, 0.079], [y + 0.012, 0.004, 0.071, 0.079]], 0.0, 9))
		_part(Bone.LEFT_FOOT if is_left else Bone.RIGHT_FOOT, "", func(kit: MeshKit) -> void:
			kit.spine(&"boot", [[-0.082, -0.03, 0.036, 0.036], [-0.03, -0.012, 0.046, 0.056], [0.05, -0.024, 0.047, 0.043], [0.13, -0.036, 0.048, 0.032], [0.185, -0.044, 0.03, 0.02]], 0.0, 9)
			kit.box(&"sole", Vector3(0.27, 0.022, 0.092), Vector3(0.05, -0.069, 0.0), Vector3.ZERO, 0.008))
		var arm := Bone.LEFT_ARM if is_left else Bone.RIGHT_ARM
		_part(arm, "", func(kit: MeshKit) -> void:
			_upright(kit, &"cloth", [
				[-UPPER_ARM - 0.015, 0.0, 0.043, 0.044], [-0.2, 0.0, 0.052, 0.055], [-0.08, 0.0, 0.061, 0.066], [0.0, 0.0, 0.068, 0.074], [0.05, 0.0, 0.05, 0.055],
				[0.072, 0.0, 0.02, 0.022]], 0.0, 8)
			kit.box(&"team", Vector3(0.075, 0.075, 0.014), Vector3(0.0, -0.09, 0.062 * side), Vector3(-0.05 * side, 0.0, 0.0), 0.004)
			kit.box(&"dim", Vector3(0.085, 0.1, 0.02), Vector3(0.0, -0.1, 0.055 * side), Vector3(-0.05 * side, 0.0, 0.0), 0.008))
		var hand := Bone.LEFT_HAND if is_left else Bone.RIGHT_HAND
		_part(hand, "-sleeves", func(kit: MeshKit) -> void:
			_upright(kit, &"cloth", [[-0.225, 0.0, 0.035, 0.036], [-0.2, 0.0, 0.04, 0.041], [-0.09, 0.0, 0.047, 0.048], [0.0, 0.0, 0.045, 0.045], [0.03, 0.0, 0.03, 0.03]], 0.0, 8))
		_part(hand, "sleeves", func(kit: MeshKit) -> void:
			_upright(kit, &"skin", [[-0.225, 0.0, 0.026, 0.028], [-0.1, 0.0, 0.037, 0.039], [-0.03, 0.0, 0.038, 0.04]], 0.0, 8)
			_upright(kit, &"cloth", [[-0.05, 0.0, 0.05, 0.051], [-0.02, 0.0, 0.051, 0.052], [0.03, 0.0, 0.034, 0.034]], 0.0, 8))
		_part(hand, "", func(kit: MeshKit) -> void:
			# Hand im Handschuh, um den Griff geschlossen
			_upright(kit, &"glove", [[-0.325, 0.0, 0.018, 0.026], [-0.3, -0.004, 0.03, 0.04], [-0.255, 0.0, 0.031, 0.038], [-0.215, 0.0, 0.029, 0.031]], 0.0, 7)
			kit.box(&"glove", Vector3(0.028, 0.05, 0.022), Vector3(0.038, -0.262, -0.012 * side), Vector3(0.3 * side, 0.0, 0.5), 0.008)
			kit.box(&"black", Vector3(0.034, 0.028, 0.012), Vector3(0.0, -0.2, 0.034 * side), Vector3.ZERO, 0.004))


func _packs(launcher: String) -> void:
	_part(Bone.CHEST, "pack:assault", func(kit: MeshKit) -> void:
		_upright(kit, &"pouch", [[0.14, 0.215, 0.12, 0.07, 3.2], [0.2, 0.225, 0.135, 0.085, 3.2], [0.44, 0.22, 0.13, 0.08, 3.2], [0.52, 0.2, 0.1, 0.05, 3.0]], 0.0, 10)
		kit.box(&"gear", Vector3(0.05, 0.16, 0.2), Vector3(-0.31, 0.25, 0.0), Vector3.ZERO, 0.02)
		kit.box(&"team", Vector3(0.014, 0.075, 0.12), Vector3(-0.312, 0.42, 0.0), Vector3(0.0, 0.0, 0.08), 0.003))
	_part(Bone.CHEST, "roll", func(kit: MeshKit) -> void:
		kit.tube(&"dim", 0.062, 0.34, Vector3(-0.22, 0.09, 0.0), Vector3.BACK, -1.0, 9)
		for z: float in [-0.1, 0.1]:
			kit.tube(&"strap", 0.066, 0.022, Vector3(-0.22, 0.09, z), Vector3.BACK, -1.0, 9))
	_part(Bone.CHEST, "pack:large", func(kit: MeshKit) -> void:
		_upright(kit, &"gear", [[0.06, 0.225, 0.14, 0.075, 3.2], [0.12, 0.245, 0.16, 0.105, 3.2], [0.5, 0.245, 0.155, 0.1, 3.2], [0.6, 0.22, 0.12, 0.065, 3.0]], 0.0, 10)
		for side: float in [-1.0, 1.0]:
			_upright(kit, &"pouch", [[0.12, 0.24, 0.035, 0.07, 3.0], [0.34, 0.24, 0.038, 0.07, 3.0], [0.38, 0.24, 0.02, 0.05, 3.0]], 0.175 * side, 8)
		kit.tube(&"dim", 0.06, 0.36, Vector3(-0.24, 0.65, 0.0), Vector3.BACK, -1.0, 9)
		kit.box(&"team", Vector3(0.014, 0.08, 0.13), Vector3(-0.35, 0.42, 0.0), Vector3.ZERO, 0.003))
	_part(Bone.CHEST, "pack:radio", func(kit: MeshKit) -> void:
		_upright(kit, &"pouch", [[0.14, 0.205, 0.11, 0.06, 3.4], [0.42, 0.205, 0.11, 0.06, 3.4], [0.46, 0.2, 0.09, 0.045, 3.0]], 0.0, 10)
		kit.box(&"black", Vector3(0.09, 0.05, 0.19), Vector3(-0.205, 0.475, 0.0), Vector3.ZERO, 0.012)
		kit.tube(&"black", 0.007, 0.95, Vector3(-0.27, 0.93, 0.07), Vector3(-0.12, 1.0, 0.05), 0.003, 5)
		kit.box(&"team", Vector3(0.014, 0.075, 0.12), Vector3(-0.27, 0.36, 0.0), Vector3.ZERO, 0.003))
	_part(Bone.CHEST, "pack:aerials", func(kit: MeshKit) -> void:
		# Zwei Flächenantennen für das Bild der Drohne
		_upright(kit, &"pouch", [[0.12, 0.21, 0.13, 0.065, 3.2], [0.46, 0.21, 0.13, 0.07, 3.2], [0.52, 0.2, 0.1, 0.05, 3.0]], 0.0, 10)
		for side: float in [-1.0, 1.0]:
			kit.tube(&"black", 0.009, 0.42, Vector3(-0.24, 0.72, 0.1 * side), Vector3(0.0, 1.0, 0.12 * side), -1.0, 5)
			kit.box(&"black", Vector3(0.025, 0.12, 0.12), Vector3(-0.24, 0.93, 0.125 * side), Vector3(0.12 * side, 0.0, 0.0), 0.008)
		kit.box(&"team", Vector3(0.014, 0.08, 0.13), Vector3(-0.286, 0.34, 0.0), Vector3.ZERO, 0.003))
	_part(Bone.CHEST, "pack:ammo", func(kit: MeshKit) -> void:
		_upright(kit, &"gear", [[0.12, 0.215, 0.12, 0.075, 3.4], [0.38, 0.22, 0.125, 0.08, 3.4], [0.42, 0.21, 0.1, 0.06, 3.0]], 0.0, 10)
		for side: float in [-1.0, 1.0]:
			kit.box(&"tube", Vector3(0.13, 0.17, 0.08), Vector3(-0.21, 0.51, 0.06 * side), Vector3(0.0, 0.0, 0.05), 0.012)
		kit.box(&"team", Vector3(0.014, 0.075, 0.12), Vector3(-0.306, 0.3, 0.0), Vector3.ZERO, 0.003))
	_part(Bone.CHEST, "pack:tube", func(kit: MeshKit) -> void:
		# Panzerfaust zum Wegwerfen, quer über dem Rücken
		_upright(kit, &"pouch", [[0.14, 0.2, 0.12, 0.055, 3.2], [0.42, 0.2, 0.12, 0.06, 3.2], [0.47, 0.19, 0.09, 0.04, 3.0]], 0.0, 10)
		var lie := Vector3(-0.08, 0.86, 0.5)
		kit.tube(&"tube", 0.043, 0.86, Vector3(-0.31, 0.4, -0.02), lie, -1.0, 10)
		for along: float in [-0.42, 0.42]:
			kit.tube(&"black", 0.054, 0.06, Vector3(-0.31, 0.4, -0.02) + lie.normalized() * along, lie, -1.0, 10)
		kit.box(&"team", Vector3(0.014, 0.07, 0.1), Vector3(-0.262, 0.25, 0.1), Vector3.ZERO, 0.003))
	_part(Bone.CHEST, "pack:spare", func(kit: MeshKit) -> void:
		# Der Ladeschütze trägt das nächste Rohr.
		_upright(kit, &"pouch", [[0.14, 0.2, 0.12, 0.055, 3.2], [0.44, 0.2, 0.12, 0.06, 3.2], [0.48, 0.19, 0.09, 0.04, 3.0]], 0.0, 10)
		kit.place(Transform3D(Basis(Vector3(0.0, 0.94, 0.34).normalized(), Vector3(-1.0, 0.0, 0.0), Vector3(0.0, -0.34, 0.94).normalized()), Vector3(-0.35, 0.52, 0.0)))
		_tube(kit, launcher, Vector3.ZERO)
		kit.place()
		kit.box(&"team", Vector3(0.014, 0.07, 0.1), Vector3(-0.262, 0.25, 0.12), Vector3.ZERO, 0.003))
	_part(Bone.CHEST, "slung", func(kit: MeshKit) -> void:
		# Das Gewehr hängt quer über dem Rücken.
		kit.place(Transform3D(Basis(Vector3(0.0, -0.8, 0.6), Vector3(0.0, 0.6, 0.8), Vector3(-1.0, 0.0, 0.0)), Vector3(-0.32, 0.42, -0.06)))
		_carbine(kit)
		kit.place())


## Gewehr oder Maschinengewehr am Griff, der Lauf zeigt nach vorne.
func _rifle(kind: String) -> void:
	var is_long := kind != "rifle" and kind != "grenadier"
	_part(Bone.WEAPON, "gun:" + kind, func(kit: MeshKit) -> void:
		if kind == "machine_gun":
			_machine_gun(kit)
			return
		_carbine(kit, 0.12 if is_long else 0.0)
		if kind == "grenadier":
			kit.tube(&"black", 0.026, 0.24, Vector3(0.34, -0.032, 0.0), Vector3.RIGHT, -1.0, 8)
			kit.box(&"gun", Vector3(0.1, 0.045, 0.04), Vector3(0.22, -0.035, 0.0), Vector3.ZERO, 0.01)
		_sight(kit, "large" if is_long else _nation.sight, is_long))
	if kind != "machine_gun":
		_part(Bone.MAGAZINE, "gun:" + kind, _magazine)


func _carbine(kit: MeshKit, longer := 0.0) -> void:
	var line := 0.03
	var hand_guard := 0.27 + longer * 0.6
	kit.box(&"gun", Vector3(0.24, 0.062, 0.042), Vector3(0.075, line - 0.006, 0.0), Vector3.ZERO, 0.01)
	kit.box(&"black", Vector3(0.038, 0.105, 0.032), Vector3(-0.018, -0.052, 0.0), Vector3(0.0, 0.0, -0.3), 0.01)
	kit.box(&"black", Vector3(0.06, 0.012, 0.012), Vector3(0.03, -0.045, 0.0), Vector3.ZERO, 0.003)
	if _nation.form == "eastern":
		# Gasrohr über dem Lauf, Handschutz aus Holz oder Kunststoff, Schaft aus dem Vollen
		kit.box(&"stock", Vector3(hand_guard * 0.62, 0.05, 0.046), Vector3(0.195 + hand_guard * 0.31, line - 0.008, 0.0), Vector3.ZERO, 0.014)
		kit.tube(&"stock", 0.017, hand_guard * 0.6, Vector3(0.195 + hand_guard * 0.3, line + 0.034, 0.0), Vector3.RIGHT, -1.0, 7)
		kit.tube(&"gun", 0.011, hand_guard * 0.5, Vector3(0.195 + hand_guard * 0.8, line + 0.034, 0.0), Vector3.RIGHT, -1.0, 6)
		kit.side_profile(&"stock", PackedVector2Array([Vector2(-0.045, line + 0.014), Vector2(-0.29, line + 0.0), Vector2(-0.295, line - 0.1), Vector2(-0.05, line - 0.03)]), 0.034, 0.0, 0.008)
		kit.box(&"gun", Vector3(0.012, 0.05, 0.008), Vector3(0.2 + hand_guard + 0.12, line + 0.03, 0.0), Vector3.ZERO, 0.002)
	else:
		kit.box(&"stock", Vector3(hand_guard, 0.05, 0.046), Vector3(0.195 + hand_guard / 2.0, line, 0.0), Vector3.ZERO, 0.012)
		kit.box(&"black", Vector3(hand_guard + 0.16, 0.012, 0.02), Vector3(0.12 + hand_guard / 2.0, line + 0.034, 0.0), Vector3.ZERO, 0.003)
		kit.tube(&"black", 0.015, 0.12, Vector3(-0.1, line, 0.0), Vector3.RIGHT, -1.0, 7)
		kit.side_profile(&"stock", PackedVector2Array([Vector2(-0.12, line + 0.022), Vector2(-0.275, line + 0.022), Vector2(-0.28, line - 0.085), Vector2(-0.25, line - 0.085), Vector2(-0.14, line - 0.028)]), 0.038, 0.0, 0.008)
	var from := 0.195 + hand_guard
	var barrel := 0.16 + longer * 0.6
	kit.tube(&"black", 0.0105, barrel, Vector3(from + barrel / 2.0, line, 0.0), Vector3.RIGHT, -1.0, 6)
	if _nation.silenced:
		kit.tube(&"gun", 0.022, 0.19, Vector3(from + barrel - 0.03, line, 0.0), Vector3.RIGHT, -1.0, 9)
	else:
		kit.tube(&"black", 0.016, 0.06, Vector3(from + barrel, line, 0.0), Vector3.RIGHT, -1.0, 7)


func _sight(kit: MeshKit, kind: String, is_long: bool) -> void:
	var base := Vector3(0.09, 0.085, 0.0)
	match kind:
		"large":
			kit.box(&"black", Vector3(0.05, 0.04, 0.03), base + Vector3(0.0, -0.02, 0.0), Vector3.ZERO, 0.006)
			kit.tube(&"black", 0.021, 0.2 if is_long else 0.14, base + Vector3(0.01, 0.018, 0.0), Vector3.RIGHT, -1.0, 9)
			kit.tube(&"black", 0.028, 0.05, base + Vector3(0.11 if is_long else 0.08, 0.018, 0.0), Vector3.RIGHT, -1.0, 9)
			kit.tube(&"glass", 0.024, 0.006, base + Vector3(0.138 if is_long else 0.108, 0.018, 0.0), Vector3.RIGHT, -1.0, 9)
		"tube":
			kit.box(&"black", Vector3(0.09, 0.05, 0.036), base, Vector3.ZERO, 0.01)
			kit.tube(&"glass", 0.017, 0.006, base + Vector3(0.047, 0.004, 0.0), Vector3.RIGHT, -1.0, 8)
		_:
			kit.box(&"black", Vector3(0.05, 0.02, 0.03), base + Vector3(0.0, -0.015, 0.0), Vector3.ZERO, 0.006)
			kit.box(&"glass", Vector3(0.012, 0.036, 0.034), base + Vector3(0.012, 0.012, 0.0), Vector3.ZERO, 0.006)


## Magazin am Schacht. Es löst sich beim Nachladen von der Waffe.
func _magazine(kit: MeshKit) -> void:
	var bend: float = _nation.curve
	for i in 4:
		var lean := bend * (0.08 + i * 0.17)
		var at := Vector3(bend * 0.013 * i * i, -0.02 - i * 0.041, 0.0)
		kit.box(&"magazine", Vector3(0.056, 0.052, 0.026), at, Vector3(0.0, 0.0, lean), 0.006)


func _machine_gun(kit: MeshKit) -> void:
	var line := 0.03
	kit.box(&"gun", Vector3(0.36, 0.085, 0.052), Vector3(0.12, line - 0.006, 0.0), Vector3.ZERO, 0.012)
	kit.box(&"black", Vector3(0.24, 0.02, 0.044), Vector3(0.13, line + 0.046, 0.0), Vector3.ZERO, 0.006)
	kit.box(&"black", Vector3(0.038, 0.105, 0.032), Vector3(-0.018, -0.06, 0.0), Vector3(0.0, 0.0, -0.3), 0.01)
	kit.side_profile(&"stock", PackedVector2Array([Vector2(-0.05, line + 0.022), Vector2(-0.31, line + 0.022), Vector2(-0.315, line - 0.09), Vector2(-0.2, line - 0.05), Vector2(-0.05, line - 0.035)]), 0.042, 0.0, 0.01)
	kit.box(&"stock", Vector3(0.2, 0.05, 0.05), Vector3(0.38, line - 0.012, 0.0), Vector3.ZERO, 0.012)
	kit.tube(&"black", 0.0155, 0.46, Vector3(0.7, line, 0.0), Vector3.RIGHT, 0.013, 8)
	kit.tube(&"black", 0.01, 0.3, Vector3(0.6, line - 0.034, 0.0), Vector3.RIGHT, -1.0, 6)
	kit.tube(&"black", 0.021, 0.07, Vector3(0.94, line, 0.0), Vector3.RIGHT, -1.0, 8)
	# Gurtkasten, Tragegriff und eingeklapptes Zweibein
	kit.box(&"pouch", Vector3(0.13, 0.14, 0.11), Vector3(0.15, -0.09, -0.01), Vector3.ZERO, 0.022)
	kit.box(&"brass", Vector3(0.07, 0.02, 0.07), Vector3(0.14, line + 0.012, -0.045), Vector3(0.5, 0.0, 0.0), 0.005)
	kit.tube(&"black", 0.009, 0.1, Vector3(0.4, line + 0.085, 0.02), Vector3.RIGHT, -1.0, 5)
	kit.tube(&"black", 0.007, 0.06, Vector3(0.36, line + 0.055, 0.01), Vector3(0.0, 1.0, 0.25), -1.0, 5)
	for side: float in [-1.0, 1.0]:
		kit.tube(&"black", 0.008, 0.27, Vector3(0.63, line - 0.07, 0.028 * side), Vector3(1.0, 0.22, -0.05 * side), -1.0, 5)
	_sight(kit, _nation.sight, false)


## Steuergerät mit Bildschirm, der zum Gesicht geneigt ist
func _controller() -> void:
	_part(Bone.WEAPON, "gun:pad", func(kit: MeshKit) -> void:
		kit.box(&"black", Vector3(0.17, 0.045, 0.27), Vector3.ZERO, Vector3(0.0, 0.0, 0.45), 0.016)
		kit.box(&"glass", Vector3(0.125, 0.012, 0.17), Vector3(-0.012, 0.024, 0.0), Vector3(0.0, 0.0, 0.45), 0.004)
		for side: float in [-1.0, 1.0]:
			kit.tube(&"black", 0.012, 0.03, Vector3(-0.03, 0.02, 0.112 * side), Vector3(-0.4, 1.0, 0.0), -1.0, 6)
			kit.tube(&"black", 0.007, 0.15, Vector3(0.1, 0.11, 0.1 * side), Vector3(0.3, 1.0, 0.0), -1.0, 5))


## Schraubenschlüssel und Schweißbrenner der Monteure
func _tools() -> void:
	_part(Bone.WEAPON, "gun:wrench", func(kit: MeshKit) -> void:
		kit.box(&"stock", Vector3(0.42, 0.03, 0.045), Vector3(0.12, 0.0, 0.08), Vector3(0.0, 0.3, 0.2), 0.01)
		kit.box(&"stock", Vector3(0.09, 0.04, 0.11), Vector3(0.33, 0.04, 0.02), Vector3(0.0, 0.3, 0.2), 0.01))
	_part(Bone.WEAPON, "gun:torch", func(kit: MeshKit) -> void:
		kit.tube(&"brass", 0.02, 0.36, Vector3(0.1, 0.0, 0.07), Vector3(1.0, -0.25, 0.0), -1.0, 8)
		kit.box(&"black", Vector3(0.14, 0.05, 0.045), Vector3(-0.04, 0.03, 0.07), Vector3(0.0, 0.0, -0.25), 0.01))


## Startrohr auf der rechten Schulter, Form und Farbe je nach Typ
func _launcher(kit: MeshKit, id: String) -> void:
	_tube(kit, id, Vector3(-0.2, 0.12, 0.04))
	var axis := Vector3(-0.2, 0.12, 0.04)
	kit.box(&"black", Vector3(0.035, 0.1, 0.03), Vector3(-0.005, -0.03, 0.0), Vector3(0.0, 0.0, -0.2), 0.008)
	match id:
		"javelin_team", "ua_javelin_team":
			kit.box(&"gear", Vector3(0.3, 0.24, 0.2), axis + Vector3(0.3, -0.06, -0.17), Vector3.ZERO, 0.03)
			kit.tube(&"glass", 0.07, 0.03, axis + Vector3(0.46, -0.03, -0.17), Vector3.RIGHT, -1.0, 12)
			kit.box(&"black", Vector3(0.06, 0.08, 0.08), axis + Vector3(0.13, 0.0, -0.17), Vector3.ZERO, 0.014)
		"hj_12_team":
			kit.box(&"black", Vector3(0.26, 0.2, 0.16), axis + Vector3(0.25, 0.0, -0.17), Vector3.ZERO, 0.03)
			kit.tube(&"glass", 0.055, 0.03, axis + Vector3(0.39, 0.03, -0.17), Vector3.RIGHT, -1.0, 12)
		"mells_team":
			kit.box(&"black", Vector3(0.32, 0.23, 0.2), axis + Vector3(0.28, -0.06, -0.18), Vector3.ZERO, 0.03)
			kit.tube(&"glass", 0.065, 0.03, axis + Vector3(0.45, -0.04, -0.18), Vector3.RIGHT, -1.0, 12)
		"konkurs_team":
			# Daneben das Periskop
			kit.box(&"gear", Vector3(0.18, 0.3, 0.14), axis + Vector3(0.24, 0.03, -0.17), Vector3.ZERO, 0.025)
			kit.tube(&"glass", 0.05, 0.03, axis + Vector3(0.34, 0.12, -0.17), Vector3.RIGHT, -1.0, 12)
		_:
			# Kornet: das Zielgerät sitzt unter dem Rohr
			kit.box(&"gear", Vector3(0.28, 0.2, 0.18), axis + Vector3(0.26, -0.12, -0.15), Vector3.ZERO, 0.025)
			kit.tube(&"glass", 0.055, 0.03, axis + Vector3(0.41, -0.12, -0.15), Vector3.RIGHT, -1.0, 12)


## Das Rohr allein, `at` ist seine Mitte.
func _tube(kit: MeshKit, id: String, at: Vector3) -> void:
	match id:
		"javelin_team", "ua_javelin_team":
			kit.tube(&"tube", 0.07, 1.1, at, Vector3.RIGHT, -1.0, 12)
			for x: float in [-0.54, 0.54]:
				kit.tube(&"black", 0.105, 0.13, at + Vector3(x, 0.0, 0.0), Vector3.RIGHT, -1.0, 12)
		"hj_12_team":
			kit.tube(&"tube", 0.078, 1.15, at, Vector3.RIGHT, -1.0, 12)
			kit.tube(&"black", 0.095, 0.1, at + Vector3(0.58, 0.0, 0.0), Vector3.RIGHT, -1.0, 12)
			kit.tube(&"black", 0.095, 0.1, at + Vector3(-0.58, 0.0, 0.0), Vector3.RIGHT, 0.115, 12)
		"mells_team":
			kit.tube(&"tube", 0.082, 1.2, at, Vector3.RIGHT, -1.0, 8)
			for x: float in [-0.58, 0.0, 0.58]:
				kit.tube(&"gear", 0.104, 0.09, at + Vector3(x, 0.0, 0.0), Vector3.RIGHT, -1.0, 8)
		"konkurs_team":
			# Kurzes dickes Rohr mit Wülsten an den Enden
			kit.tube(&"tube", 0.08, 1.08, at, Vector3.RIGHT, -1.0, 12)
			for x: float in [-0.51, 0.51]:
				kit.tube(&"tube", 0.1, 0.1, at + Vector3(x, 0.0, 0.0), Vector3.RIGHT, -1.0, 12)
			kit.tube(&"black", 0.086, 0.04, at + Vector3(0.57, 0.0, 0.0), Vector3.RIGHT, -1.0, 12)
		_:
			# Kornet: langes glattes Rohr
			kit.tube(&"tube", 0.076, 1.3, at, Vector3.RIGHT, -1.0, 12)
			kit.tube(&"black", 0.084, 0.05, at + Vector3(0.66, 0.0, 0.0), Vector3.RIGHT, -1.0, 12)
			kit.tube(&"tube", 0.09, 0.15, at + Vector3(-0.62, 0.0, 0.0), Vector3.RIGHT, -1.0, 12)
