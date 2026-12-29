# SPDX-License-Identifier: GPL-3.0-or-later
class_name Harbour
extends Node3D
## Kais, wo ein Parkplatz am Wasser liegt, mit Kränen und Schiffen davor, dazu Tonnen und ein Leuchtturm. Für die
## Regeln ist dort nur Wasser. Kräne und Schiffe stehen darum jenseits der letzten Zelle, auf die jemand kommt.

const CELL := Battlefield.CELL
## So weit reicht ein Kai ins Land und ins Wasser hinein, in Metern.
const INLAND := 4.0
const AFLOAT := 6.4
## Höhe des Kais über dem Boden der Parkplätze
const RISE := 0.05
const SHIP_LENGTH := 58.0

## Je Kai die Mitte seiner Kante, die Richtung zum Wasser `out`, die Länge und wie weit das Wasser reicht
var quays: Array[Dictionary] = []

var _field: Battlefield
var _random := RandomNumberGenerator.new()
var _afloat: Array[MeshInstance3D] = []
var _jibs: Array[MeshInstance3D] = []
var _lamps: Array[Node3D] = []
var _time := 0.0

static var _models: Dictionary[String, ArrayMesh] = {}


func _init(field: Battlefield, rows: PackedStringArray, chance: int) -> void:
	name = "Hafen"
	_field = field
	_random.seed = chance
	for out: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		_find(rows, out)
	for quay in quays:
		_build(quay)
	if field.look.get("swell", 0.0) > 0.0:
		_add_buoys(rows)
		_add_lighthouse(rows)


static func _is(rows: PackedStringArray, cell: Vector2i, symbol: String) -> bool:
	return cell.y >= 0 and cell.y < rows.size() and cell.x >= 0 and cell.x < rows[0].length() and rows[cell.y][cell.x] == symbol


## Alle geraden Ufer von Parkplätzen in dieser Richtung
func _find(rows: PackedStringArray, out: Vector2i) -> void:
	const LEAST := 4
	var along := Vector2i(absi(out.y), absi(out.x))
	for y in rows.size():
		for x in rows[y].length():
			var cell := Vector2i(x, y)
			var starts := func(at: Vector2i) -> bool: return _is(rows, at, "P") and _is(rows, at + out, "~")
			if not starts.call(cell) or starts.call(cell - along):
				continue
			var count := 0
			var depth := 40
			while starts.call(cell + along * count):
				var deep := 1
				while deep < depth and _is(rows, cell + along * count + out * (deep + 1), "~"):
					deep += 1
				# Am Kartenrand geht das Meer weiter.
				var last := cell + along * count + out * (deep + 1)
				if last.x >= 0 and last.y >= 0 and last.x < rows[0].length() and last.y < rows.size():
					depth = mini(depth, deep)
				count += 1
			if count < LEAST or depth < 2:
				continue
			var middle := (Vector2(cell) + Vector2.ONE / 2.0 + Vector2(along) * (count - 1) / 2.0 + Vector2(out) / 2.0) * CELL
			quays.append({at = middle, out = Vector2(out), length = count * CELL, depth = depth * CELL})


## Punkt an einem Kai: `x` Meter entlang der Kante, `z` Meter hinaus aufs Wasser.
static func _spot(quay: Dictionary, x: float, z: float) -> Vector2:
	var out: Vector2 = quay.out
	return quay.at + Vector2(out.y, -out.x) * x + out * z


func _build(quay: Dictionary) -> void:
	var length: float = quay.length
	var inner := _spot(quay, 0.0, -INLAND)
	var extent := Vector2(length, INLAND * 2.0) if absf(quay.out.y) > 0.5 else Vector2(INLAND * 2.0, length)
	var level := _field.terrain.flatten(inner, extent - Vector2.ONE * 1.5, 0.12, 3.0)
	var turn := atan2(quay.out.x, quay.out.y)
	var place := func(mesh: ArrayMesh, x: float, z: float, y: float, more := 0.0) -> MeshInstance3D:
		var view := MeshInstance3D.new()
		view.mesh = mesh
		var at := _spot(quay, x, z)
		view.position = Vector3(at.x, y, at.y)
		view.rotation.y = turn + more
		view.visibility_range_end = 520.0
		add_child(view)
		return view
	place.call(_wall(length), 0.0, 0.0, level + RISE)
	# Kräne nur dort, wo auch ein Schiff anlegen kann
	var is_deep: bool = quay.depth >= AFLOAT + 14.0
	if is_deep and length >= 28.0:
		var count := maxi(int(length / 30.0), 1)
		for i in count:
			var x := (i + 0.5) / count * length - length / 2.0 + _random.randf_range(-3.0, 3.0)
			place.call(_mesh("crane"), x, 3.0, level + RISE)
			var jib: MeshInstance3D = place.call(_mesh("jib"), x, 3.0, level + RISE + 8.6, _random.randf_range(-0.5, 0.5))
			jib.set_meta("rest", jib.rotation.y)
			_jibs.append(jib)
	var left := length
	while left > 14.0:
		var is_large := is_deep and left >= SHIP_LENGTH * 0.72
		var room := SHIP_LENGTH + 5.0 if is_large else 17.0
		var beam := 5.6 if is_large else 2.3
		var x := -length / 2.0 + (length - left) + minf(room, left) / 2.0
		var kind: String = "freighter" if is_large else ["trawler", "trawler", "barge"][_random.randi() % 3]
		if quay.depth >= AFLOAT + beam * 2.0 + 1.0:
			var ship: MeshInstance3D = place.call(_mesh(kind), x, AFLOAT + beam + 0.5, Battlefield.WATER_LEVEL, (0.0 if _random.randf() < 0.5 else PI))
			ship.set_meta("sway", _random.randf() * TAU)
			ship.set_meta("bulk", 0.25 if is_large else 1.0)
			_afloat.append(ship)
		left -= room


## Rote und grüne Tonnen im offenen Wasser
func _add_buoys(rows: PackedStringArray) -> void:
	var deep: Array[Vector2i] = []
	for y in range(3, rows.size() - 3):
		for x in range(3, rows[0].length() - 3):
			var is_open := true
			for side: Vector2i in [Vector2i.ZERO, Vector2i(3, 0), Vector2i(-3, 0), Vector2i(0, 3), Vector2i(0, -3)]:
				is_open = is_open and _is(rows, Vector2i(x, y) + side, "~")
			if is_open:
				deep.append(Vector2i(x, y))
	@warning_ignore("integer_division")
	for i in mini(deep.size() / 60, 8):
		var at := (Vector2(deep[_random.randi() % deep.size()]) + Vector2.ONE / 2.0) * CELL
		if _afloat.any(func(ship: MeshInstance3D) -> bool: return Vector2(ship.position.x, ship.position.z).distance_to(at) < 34.0):
			continue
		var buoy := MeshInstance3D.new()
		buoy.mesh = _mesh("red_buoy" if i % 2 else "green_buoy")
		buoy.position = Vector3(at.x, Battlefield.WATER_LEVEL, at.y)
		buoy.set_meta("sway", _random.randf() * TAU)
		buoy.set_meta("bulk", 2.4)
		add_child(buoy)
		_afloat.append(buoy)


## Auf die felsigste Stelle am Wasser kommt der Leuchtturm.
func _add_lighthouse(rows: PackedStringArray) -> void:
	var best := Vector2i(-1, -1)
	var most := 5
	for y in rows.size():
		for x in rows[0].length():
			if rows[y][x] != "#":
				continue
			var stones := 0
			var is_near := false
			for i in 49:
				@warning_ignore("integer_division")
				var other := Vector2i(x + i % 7 - 3, y + i / 7 - 3)
				stones += int(absi(other.x - x) <= 1 and absi(other.y - y) <= 1 and _is(rows, other, "#"))
				is_near = is_near or _is(rows, other, "~")
			if is_near and stones > most:
				most = stones
				best = Vector2i(x, y)
	if best.x < 0:
		return
	var at := (Vector2(best) + Vector2.ONE / 2.0) * CELL
	var tower := MeshInstance3D.new()
	tower.mesh = _mesh("lighthouse")
	tower.position = Vector3(at.x, _field.terrain.flatten(at, Vector2(5, 5)), at.y)
	add_child(tower)
	var lamp := SpotLight3D.new()
	lamp.position = tower.position + Vector3.UP * 17.6
	lamp.rotation.x = -0.12
	lamp.spot_range = 90.0
	lamp.spot_angle = 9.0
	lamp.light_energy = 14.0
	lamp.light_color = Color(1.0, 0.93, 0.75)
	add_child(lamp)
	_lamps.append(lamp)


func _process(delta: float) -> void:
	_time += delta
	for ship in _afloat:
		var phase: float = ship.get_meta("sway")
		var bulk: float = ship.get_meta("bulk")
		ship.position.y = Battlefield.WATER_LEVEL + sin(_time * 0.8 + phase) * 0.07 * bulk
		ship.rotation.x = sin(_time * 0.62 + phase) * 0.03 * bulk
		ship.rotation.z = sin(_time * 0.47 + phase * 1.7) * 0.012 * bulk
	for i in _jibs.size():
		_jibs[i].rotation.y = _jibs[i].get_meta("rest") + sin(_time * 0.09 + i * 1.9) * 0.9
	for lamp in _lamps:
		lamp.rotation.y = _time * 0.9


static func _mesh(kind: String) -> ArrayMesh:
	if not _models.has(kind):
		var kit := MeshKit.new()
		match kind:
			"crane": _crane(kit)
			"jib": _jib(kit)
			"freighter": _freighter(kit)
			"trawler": _trawler(kit)
			"barge": _barge(kit)
			"lighthouse": _tower(kit)
			"red_buoy": _buoy(kit, &"red", false)
			"green_buoy": _buoy(kit, &"green", true)
		_models[kind] = kit.finish(_materials())
	return _models[kind]


static func _materials() -> Dictionary[StringName, Material]:
	var materials := HouseFactory._materials("plaster")
	materials[&"blue"] = StructureFactory.surface("scratched", Color(0.05, 0.16, 0.32), 2.4, 0.95, 0.6)
	materials[&"hull"] = StructureFactory.surface("scratched", Color(0.09, 0.11, 0.14), 3.0, 0.95, 0.8)
	materials[&"bottom"] = StructureFactory.surface("scratched", Color(0.36, 0.09, 0.07), 3.0, 0.95, 0.9)
	materials[&"deck"] = StructureFactory.surface("worn_metal", Color(0.36, 0.2, 0.15), 2.4, 0.9, 0.7)
	return materials


## Kaimauer: x entlang der Kante, +z zum Wasser
static func _wall(length: float) -> ArrayMesh:
	var kit := MeshKit.new()
	var deep := INLAND + AFLOAT
	kit.box(&"slab", Vector3(length, 5.0, deep), Vector3(0.0, -2.5, (AFLOAT - INLAND) / 2.0), Vector3.ZERO, 0.04)
	kit.box(&"concrete", Vector3(length + 0.1, 0.34, 0.7), Vector3(0.0, -0.02, AFLOAT - 0.3), Vector3.ZERO, 0.05)
	kit.box(&"stripe", Vector3(length, 0.03, 0.2), Vector3(0.0, 0.01, AFLOAT - 0.95), Vector3.ZERO, 0.005)
	for z: float in [0.7, 5.1]:
		kit.box(&"steel", Vector3(length - 1.0, 0.08, 0.12), Vector3(0.0, 0.02, z), Vector3.ZERO, 0.01)
	var count := int(length / 4.0)
	for i in count:
		var x := (i + 0.5) / count * length - length / 2.0
		kit.tube(&"rubber", 0.42, 1.5, Vector3(x, -0.9, AFLOAT + 0.18), Vector3.UP, -1.0, 10)
		if i % 2 == 0:
			kit.tube(&"dark", 0.17, 0.5, Vector3(x, 0.35, AFLOAT - 0.45), Vector3.UP, 0.13, 10)
			kit.tube(&"dark", 0.27, 0.12, Vector3(x, 0.6, AFLOAT - 0.45), Vector3.UP, -1.0, 10)
		elif i % 6 == 1:
			for y in 6:
				kit.box(&"steel", Vector3(0.5, 0.05, 0.08), Vector3(x, -0.3 - y * 0.35, AFLOAT + 0.12), Vector3.ZERO, 0.01)
	return kit.finish(_materials())


## Portal eines Drehkrans auf Schienen
static func _crane(kit: MeshKit) -> void:
	for x: float in [-2.7, 2.7]:
		for z: float in [-2.2, 2.2]:
			kit.box(&"blue", Vector3(0.5, 7.4, 0.5), Vector3(x * 0.92, 4.3, z * 0.92), Vector3(z * 0.02, 0.0, -x * 0.02), 0.04)
			kit.box(&"metal", Vector3(1.7, 0.6, 0.55), Vector3(x, 0.42, z), Vector3.ZERO, 0.05)
			for wheel: float in [-0.5, 0.5]:
				kit.tube(&"steel", 0.28, 0.2, Vector3(x + wheel, 0.28, z), Vector3.BACK, -1.0, 12)
		kit.box(&"blue", Vector3(0.4, 0.5, 4.4), Vector3(x * 0.9, 3.6, 0.0), Vector3.ZERO, 0.04)
	for z: float in [-2.0, 2.0]:
		kit.box(&"blue", Vector3(5.2, 0.5, 0.4), Vector3(0.0, 3.6, z), Vector3.ZERO, 0.04)
	kit.box(&"blue", Vector3(5.6, 0.7, 4.8), Vector3(0.0, 8.0, 0.0), Vector3.ZERO, 0.06)
	kit.tube(&"metal", 1.7, 0.4, Vector3(0.0, 8.5, 0.0), Vector3.UP, -1.0, 20)
	for i in 11:
		kit.box(&"steel", Vector3(0.9, 0.05, 0.25), Vector3(-2.2 + i * 0.4, 4.0 + i * 0.36, -2.6), Vector3.ZERO, 0.005)


## Oberwagen mit Ausleger, er zeigt über das Wasser, also nach +z.
static func _jib(kit: MeshKit) -> void:
	kit.place(Transform3D(Basis(Vector3.UP, -PI / 2.0), Vector3.ZERO))
	kit.box(&"blue", Vector3(6.4, 2.6, 3.0), Vector3(-1.4, 1.5, 0.0), Vector3.ZERO, 0.08)
	kit.box(&"concrete", Vector3(1.4, 2.2, 3.4), Vector3(-5.0, 1.4, 0.0), Vector3.ZERO, 0.06)
	kit.box(&"porcelain", Vector3(1.8, 2.0, 1.4), Vector3(2.4, 2.4, 1.6), Vector3.ZERO, 0.06)
	kit.box(&"glass", Vector3(0.1, 1.2, 1.2), Vector3(3.32, 2.6, 1.6), Vector3.ZERO, 0.01)
	kit.box(&"glass", Vector3(1.3, 1.0, 0.08), Vector3(2.5, 2.7, 2.32), Vector3.ZERO, 0.01)
	var foot := Vector3(1.6, 2.6, 0.0)
	var tip := Vector3(17.0, 17.6, 0.0)
	var top := Vector3(-1.2, 8.6, 0.0)
	kit.firm = true
	for z: float in [-0.7, 0.7]:
		var aside := Vector3(0.0, 0.0, z)
		kit.pipe(&"stripe", 0.13, [foot + aside, tip + aside * 0.3], 6)
		kit.pipe(&"stripe", 0.11, [foot + aside + Vector3(-0.4, 1.3, 0.0), tip + aside * 0.3 + Vector3(-0.1, 0.3, 0.0)], 6)
		kit.pipe(&"blue", 0.14, [Vector3(1.0, 2.8, z), top + aside * 0.4], 6)
		kit.pipe(&"blue", 0.14, [Vector3(-3.6, 2.8, z), top + aside * 0.4], 6)
		kit.pipe(&"metal", 0.04, [top + aside * 0.4, tip + aside * 0.2], 4)
		for i in 12:
			var low := (i + 0.2) / 12.0
			var high := (i + 0.9) / 12.0
			kit.pipe(&"stripe", 0.05, [(foot + aside).lerp(tip + aside * 0.3, low), (foot + aside + Vector3(-0.4, 1.3, 0.0)).lerp(tip + aside * 0.3 + Vector3(-0.1, 0.3, 0.0), high)], 4)
	for i in 12:
		var share := (i + 0.5) / 12.0
		var wide := lerpf(0.7, 0.21, share)
		var spot := foot.lerp(tip, share)
		kit.pipe(&"stripe", 0.05, [spot + Vector3(0.0, 0.0, -wide), spot + Vector3(0.0, 0.0, wide)], 4)
	for z: float in [-0.14, 0.14]:
		kit.pipe(&"dark", 0.03, [tip + Vector3(0.1, 0.0, z), Vector3(tip.x + 0.1, 3.4, z)], 4)
	kit.box(&"stripe", Vector3(0.6, 0.9, 0.5), Vector3(tip.x + 0.1, 3.0, 0.0), Vector3.ZERO, 0.06)
	kit.pipe(&"metal", 0.07, [Vector3(tip.x + 0.1, 2.6, 0.0), Vector3(tip.x + 0.1, 2.1, 0.0), Vector3(tip.x + 0.4, 1.9, 0.0), Vector3(tip.x + 0.6, 2.2, 0.0)], 6)
	kit.ball(&"beacon", Vector3.ONE * 0.16, tip + Vector3.UP * 0.5, 8)
	kit.firm = false
	kit.place()


## Halber Umriss eines Rumpfs in der Draufsicht, der Bug zeigt nach +x.
static func _outline(length: float, beam: float, bow := 1.0) -> PackedVector2Array:
	var half := length / 2.0
	return PackedVector2Array([
		Vector2(half * bow, 0.0), Vector2(half * bow * 0.93, beam * 0.16), Vector2(half * bow * 0.8, beam * 0.33), Vector2(half * 0.6, beam * 0.46),
		Vector2(half * 0.35, beam * 0.5), Vector2(-half * 0.84, beam * 0.5), Vector2(-half * 0.96, beam * 0.44), Vector2(-half, beam * 0.3), Vector2(-half, 0.0),
	])


## Küstenmotorschiff mit Containern an Deck. Die Höhen zählen von der Wasserlinie.
static func _freighter(kit: MeshKit) -> void:
	const L := SHIP_LENGTH
	const B := 10.6
	kit.loft(&"bottom", [[_outline(L * 0.95, B * 0.9, 0.96), -1.6], [_outline(L * 0.98, B, 0.97), 0.35]])
	kit.loft(&"hull", [[_outline(L * 0.98, B, 0.97), 0.35], [_outline(L * 0.99, B, 0.99), 2.2], [_outline(L, B, 1.03), 3.4]])
	kit.box(&"deck", Vector3(L * 0.78, 0.1, B - 0.5), Vector3(-2.4, 3.42, 0.0), Vector3.ZERO, 0.01)
	# Back am Bug
	kit.place(Transform3D(Basis.IDENTITY, Vector3(L * 0.38, 0.0, 0.0)))
	kit.loft(&"hull", [[PackedVector2Array([Vector2(8.8, 0.0), Vector2(7.6, 1.7), Vector2(5.0, 3.7), Vector2(0.0, 5.0), Vector2(0.0, 0.0)]), 3.4], [PackedVector2Array([Vector2(9.6, 0.0), Vector2(8.2, 1.8), Vector2(5.2, 3.9), Vector2(0.0, 5.1), Vector2(0.0, 0.0)]), 5.0]])
	kit.box(&"metal", Vector3(1.8, 0.9, 2.4), Vector3(3.6, 5.4, 0.0), Vector3.ZERO, 0.1)
	kit.tube(&"porcelain", 0.16, 7.0, Vector3(2.0, 8.4, 0.0), Vector3.UP, 0.09, 8)
	kit.place()
	# Ladung
	var paints: Array[StringName] = [&"red", &"blue", &"stripe", &"green", &"steel", &"bottom", &"blue", &"porcelain"]
	for i in 5:
		for row in 3:
			for tier in 2 if (i * 3 + row) % 4 != 1 else 1:
				var paint := paints[(i * 5 + row * 3 + tier * 2) % paints.size()]
				var at := Vector3(-9.0 + i * 6.3, 4.0 + 1.3 + tier * 2.62, (row - 1) * 2.6)
				kit.box(paint, Vector3(6.06, 2.58, 2.44), at, Vector3.ZERO, 0.04)
				for rib in 9:
					kit.box(paint, Vector3(0.3, 2.3, 2.5), at + Vector3((rib - 4) * 0.62, 0.0, 0.0), Vector3.ZERO, 0.02)
	kit.box(&"metal", Vector3(32.4, 0.7, 8.4), Vector3(3.6, 3.7, 0.0), Vector3.ZERO, 0.04)
	# Aufbauten achtern
	var house := Vector3(-L * 0.36, 3.4, 0.0)
	for i in 3:
		kit.box(&"porcelain", Vector3(8.4 - i * 1.0, 2.7, B - 1.0 - i * 0.7), house + Vector3(-i * 0.3, 1.35 + i * 2.7, 0.0), Vector3.ZERO, 0.06)
		for side: float in [-1.0, 1.0]:
			for k in 4:
				kit.tube(&"glass", 0.24, 0.06, house + Vector3(-2.6 + k * 1.7, 1.5 + i * 2.7, side * (B - 1.0 - i * 0.7) / 2.0), Vector3.BACK, -1.0, 10)
	var bridge := house + Vector3(1.6, 8.1, 0.0)
	kit.box(&"porcelain", Vector3(3.6, 2.5, B + 0.4), bridge + Vector3.UP * 1.25, Vector3.ZERO, 0.08)
	kit.box(&"glass", Vector3(3.7, 0.95, B - 0.2), bridge + Vector3.UP * 1.55, Vector3.ZERO, 0.02)
	kit.box(&"porcelain", Vector3(4.2, 0.2, B + 0.8), bridge + Vector3.UP * 2.6, Vector3.ZERO, 0.04)
	kit.tube(&"porcelain", 0.12, 4.4, bridge + Vector3(-0.6, 4.8, 0.0), Vector3.UP, 0.07, 8)
	kit.box(&"porcelain", Vector3(0.2, 0.22, 2.4), bridge + Vector3(-0.4, 5.4, 0.0), Vector3(0.0, 0.5, 0.0), 0.02)
	kit.box(&"blue", Vector3(2.4, 4.0, 2.2), house + Vector3(-3.0, 9.6, 0.0), Vector3.ZERO, 0.2)
	kit.box(&"porcelain", Vector3(2.44, 0.8, 2.24), house + Vector3(-3.0, 10.4, 0.0), Vector3.ZERO, 0.2)
	kit.box(&"dark", Vector3(1.8, 0.3, 1.6), house + Vector3(-3.0, 11.7, 0.0), Vector3.ZERO, 0.05)
	for side: float in [-1.0, 1.0]:
		kit.box(&"stripe", Vector3(4.4, 1.1, 1.5), house + Vector3(-1.4, 6.4, side * (B / 2.0 - 0.3)), Vector3.ZERO, 0.4)
		kit.pipe(&"porcelain", 0.04, [Vector3(-L * 0.46, 4.4, side * B * 0.46), Vector3(-L * 0.24, 4.4, side * B * 0.49), Vector3(L * 0.3, 4.4, side * B * 0.48)], 4)
		for i in 18:
			kit.tube(&"porcelain", 0.035, 0.9, Vector3(-L * 0.24 + i * 1.85, 3.95, side * B * 0.485), Vector3.UP, -1.0, 4)


## Fischkutter mit Ausleger und Netz
static func _trawler(kit: MeshKit) -> void:
	kit.loft(&"bottom", [[_outline(12.4, 3.5, 0.92), -0.9], [_outline(13.0, 4.3, 0.95), 0.2]])
	kit.loft(&"blue", [[_outline(13.0, 4.3, 0.95), 0.2], [_outline(13.8, 4.6, 1.0), 1.1], [_outline(14.2, 4.6, 1.06), 1.7]])
	kit.box(&"wood", Vector3(10.6, 0.08, 3.7), Vector3(-1.4, 1.68, 0.0), Vector3.ZERO, 0.01)
	kit.box(&"porcelain", Vector3(3.2, 2.5, 2.8), Vector3(2.2, 2.9, 0.0), Vector3.ZERO, 0.08)
	kit.box(&"glass", Vector3(3.26, 0.8, 2.4), Vector3(2.2, 3.4, 0.0), Vector3.ZERO, 0.02)
	kit.box(&"glass", Vector3(2.4, 0.7, 2.86), Vector3(2.3, 3.4, 0.0), Vector3.ZERO, 0.02)
	kit.box(&"red", Vector3(3.7, 0.16, 3.2), Vector3(2.2, 4.2, 0.0), Vector3.ZERO, 0.03)
	kit.firm = true
	kit.tube(&"wood", 0.13, 7.0, Vector3(-0.4, 5.0, 0.0), Vector3.UP, 0.08, 8)
	for side: float in [-1.0, 1.0]:
		kit.pipe(&"stripe", 0.08, [Vector3(-0.6, 2.4, side * 0.4), Vector3(-1.6, 7.0, side * 3.4)], 6)
		kit.pipe(&"metal", 0.025, [Vector3(-0.4, 8.3, 0.0), Vector3(-1.6, 7.0, side * 3.4)], 4)
		kit.ball(&"red", Vector3.ONE * 0.32, Vector3(-3.6, 2.0, side * 1.8), 9)
	kit.pipe(&"metal", 0.025, [Vector3(-0.4, 8.4, 0.0), Vector3(6.6, 2.4, 0.0)], 4)
	kit.pipe(&"metal", 0.025, [Vector3(-0.4, 8.4, 0.0), Vector3(-6.4, 2.2, 0.0)], 4)
	kit.firm = false
	kit.tube(&"metal", 0.45, 2.2, Vector3(-2.2, 2.3, 0.0), Vector3.BACK, -1.0, 12)
	kit.ball(&"green", Vector3(1.3, 0.55, 1.2), Vector3(-4.6, 2.0, 0.0), 10)
	for i in 5:
		kit.box(&"stripe" if i % 2 else &"porcelain", Vector3(0.7, 0.36, 0.5), Vector3(-0.8 - (i % 3) * 0.75, 1.92 + floorf(i / 3.0) * 0.38, 1.4), Vector3.ZERO, 0.03)


## Schute mit Kohle
static func _barge(kit: MeshKit) -> void:
	kit.box(&"hull", Vector3(15.0, 2.6, 4.4), Vector3(0.0, 0.1, 0.0), Vector3.ZERO, 0.3)
	kit.box(&"deck", Vector3(14.2, 0.1, 3.8), Vector3(0.0, 1.42, 0.0), Vector3.ZERO, 0.01)
	for side: float in [-1.0, 1.0]:
		kit.box(&"metal", Vector3(11.0, 0.8, 0.16), Vector3(0.6, 1.8, side * 1.7), Vector3.ZERO, 0.02)
	for i in 5:
		kit.ball(&"coal", Vector3(1.7, 1.1, 1.5), Vector3(-3.8 + i * 2.2, 1.5, 0.0), 10)
	kit.box(&"porcelain", Vector3(1.6, 1.9, 2.4), Vector3(-6.2, 2.3, 0.0), Vector3.ZERO, 0.06)
	kit.box(&"glass", Vector3(1.66, 0.6, 2.0), Vector3(-6.2, 2.6, 0.0), Vector3.ZERO, 0.02)


static func _buoy(kit: MeshKit, paint: StringName, is_pointed: bool) -> void:
	kit.tube(paint, 0.95, 0.9, Vector3.UP * 0.1, Vector3.UP, -1.0, 16)
	for i in 4:
		var turn := i * PI / 2.0
		kit.pipe(paint, 0.05, [Vector3(cos(turn) * 0.6, 0.5, sin(turn) * 0.6), Vector3(cos(turn) * 0.2, 2.4, sin(turn) * 0.2)], 5)
	if is_pointed:
		kit.tube(paint, 0.4, 0.8, Vector3.UP * 2.8, Vector3.UP, 0.02, 12)
	else:
		kit.tube(paint, 0.36, 0.7, Vector3.UP * 2.8, Vector3.UP, -1.0, 12)
	kit.ball(&"beacon" if paint == &"red" else &"lamp", Vector3.ONE * 0.13, Vector3.UP * 3.35, 8)


static func _tower(kit: MeshKit) -> void:
	kit.tube(&"stone", 2.9, 2.4, Vector3.UP * 0.4, Vector3.UP, 2.6, 24)
	for i in 5:
		var low := 2.3 - i * 0.16
		kit.tube(&"red" if i % 2 else &"porcelain", low, 3.0, Vector3.UP * (3.0 + i * 3.0), Vector3.UP, low - 0.16, 24)
	kit.box(&"door", Vector3(0.1, 2.1, 1.0), Vector3(2.32, 2.5, 0.0), Vector3.ZERO, 0.02)
	for i in 3:
		kit.box(&"glass", Vector3(0.1, 0.9, 0.5), Vector3(2.12 - i * 0.24, 5.6 + i * 3.6, 0.0), Vector3.ZERO, 0.01)
	kit.tube(&"concrete", 2.3, 0.3, Vector3.UP * 16.6, Vector3.UP, -1.0, 24)
	for y: float in [17.2, 17.7]:
		var rail := PackedVector3Array()
		for i in 17:
			rail.append(Vector3(cos(i * TAU / 16.0) * 2.2, y, sin(i * TAU / 16.0) * 2.2))
		kit.pipe(&"metal", 0.04, rail, 4)
	kit.tube(&"glass", 1.05, 1.9, Vector3.UP * 17.7, Vector3.UP, -1.0, 16)
	kit.ball(&"lamp", Vector3.ONE * 0.5, Vector3.UP * 17.6, 10)
	kit.tube(&"red", 1.4, 1.1, Vector3.UP * 19.2, Vector3.UP, 0.1, 18)
	kit.tube(&"metal", 0.04, 1.4, Vector3.UP * 20.3, Vector3.UP, -1.0, 5)
