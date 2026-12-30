# SPDX-License-Identifier: GPL-3.0-or-later
class_name FieldWorks
extends RefCounted
## Baut Feldbefestigungen: Schützengräben, Panzersperren, Minenfelder und Bunker.

## Halbe Breite der Sohle und der Fuß der Brustwehr in Metern ab der Mitte des Grabens
const HALF := 0.8
const FOOT := 2.9
## Querschnitt der Brustwehr: Abstand von der Mitte und Höhe über dem Gelände
const PARAPET: Array[Vector2] = [Vector2(HALF, 0.1), Vector2(1.02, 0.42), Vector2(1.7, 0.4), Vector2(FOOT, -0.45)]
## So dicht liegen die Stützpunkte am Rand eines Grabens.
const STEP := 0.7

static var _soils: Dictionary[String, Material] = {}


## Stück Graben von `from` nach `to`, beides relativ zu `origin`. `others` sind die Nachbarn als Paare
## von Enden: Wo sie abzweigen, bleibt die Wand offen. `ground` liefert die Höhe des Geländes an einem
## Ort der Karte, als gäbe es keine Gräben. `foot` senkt den Fuß der Brustwehr zusätzlich.
static func trench(kit: MeshKit, origin: Vector3, from: Vector2, to: Vector2, others: Array[PackedVector2Array], ground: Callable, faction: int, foot := 0.0) -> void:
	kit.mud_height = 0.0
	var way := (to - from).normalized()
	var lift := func(at: Vector2, height: float) -> Vector3:
		return Vector3(at.x - origin.x, ground.call(at.x, at.y) - origin.y + height, at.y - origin.z)
	_floor(kit, from, to, lift)
	var rim := _rim(from, to)
	for i in rim.size() / 2:
		var a := i * 2
		var b := (a + 2) % rim.size()
		var out := [rim[a + 1], rim[b + 1]]
		var ends := [rim[a], rim[b]]
		if _is_open(others, ends[0] + out[0] * HALF) and _is_open(others, ends[1] + out[1] * HALF):
			continue
		var inner: Array[Vector3] = []
		inner.assign(range(2).map(func(e: int) -> Vector3: return -Vector3(out[e].x, 0.0, out[e].y)))
		kit.face(&"timber", [
			lift.call(ends[0] + out[0] * HALF, -Terrain.TRENCH_DEPTH), lift.call(ends[1] + out[1] * HALF, -Terrain.TRENCH_DEPTH),
			lift.call(ends[1] + out[1] * HALF, PARAPET[0].y), lift.call(ends[0] + out[0] * HALF, PARAPET[0].y),
		], [inner[0], inner[1], inner[1], inner[0]])
		if _covers(others, ends[0] + out[0] * 1.3) or _covers(others, ends[1] + out[1] * 1.3):
			continue
		for ring in PARAPET.size() - 1:
			var points: Array[Vector3] = []
			var normals: Array[Vector3] = []
			for corner: Vector2i in [Vector2i(0, ring), Vector2i(1, ring), Vector2i(1, ring + 1), Vector2i(0, ring + 1)]:
				var side: Vector2 = out[corner.x]
				var at: Vector2 = ends[corner.x] + side * PARAPET[corner.y].x
				var height := PARAPET[corner.y].y
				if corner.y in [1, 2]:
					height += _bumps(at)
				elif corner.y == 3:
					height -= foot
				points.append(lift.call(at, height))
				var slope: float = [-0.9, -0.35, 0.3, 0.45][corner.y]
				normals.append(Vector3(side.x * slope, 1.0, side.y * slope).normalized())
			kit.face(&"spoil", points, normals)
	# Pfosten halten die Bretter, bei einigen Nationen liegen Sandsäcke auf der Brustwehr.
	var length := from.distance_to(to)
	var normal := way.orthogonal()
	for side: float in [-1.0, 1.0]:
		for i in range(1, int(length / 1.9) + 1):
			var at := from + way * (i * 1.9 - 0.6) + normal * side * (HALF - 0.07)
			if not _covers(others, at):
				kit.box(&"wood", Vector3(0.13, Terrain.TRENCH_DEPTH + 0.3, 0.13), lift.call(at, -Terrain.TRENCH_DEPTH / 2.0 + 0.12), Vector3(0.0, -way.angle(), 0.0), 0.02)
		if faction in [0, 1, 4]:
			for i in int(length / 0.9):
				if (i + int(side)) % 5 == 0:
					continue
				var at := from + way * (i * 0.9 + 0.45) + normal * side * 1.12
				if not _covers(others, at):
					kit.box(&"cloth", Vector3(0.84, 0.26, 0.42), lift.call(at, 0.5 + _bumps(at)), Vector3(0.0, -way.angle() + 0.07 * (i % 3 - 1), 0.0), 0.08)


## Gedeckter Gang vom Ende `at` eines Grabens in den Bunker, der in Richtung `inward` steht
static func passage(kit: MeshKit, at: Vector3, inward: Vector2) -> void:
	const DEEP := Terrain.TRENCH_DEPTH
	# Vorne ist +x, also zum Bunker hin.
	kit.place(Transform3D(Basis(Vector3.UP, -inward.angle()), at))
	kit.box(&"dark", Vector3(0.1, DEEP + 0.4, HALF * 2.0), Vector3(0.8, 0.2 - DEEP / 2.0, 0.0), Vector3.ZERO, 0.01)
	for side: float in [-1.0, 1.0]:
		kit.box(&"wood", Vector3(0.24, DEEP + 0.7, 0.22), Vector3(0.62, 0.3 - DEEP / 2.0, side * (HALF - 0.04)), Vector3.ZERO, 0.02)
	kit.box(&"wood", Vector3(0.28, 0.24, HALF * 2.0 + 0.7), Vector3(0.6, 0.5, 0.0), Vector3.ZERO, 0.02)
	for i in 8:
		kit.tube(&"wood", 0.13, HALF * 2.0 + 1.0, Vector3(0.75 + i * 0.26, 0.72, 0.0), Vector3.BACK, -1.0, 8)
	BuildingParts.sandbags(kit, Vector3(0.62, 0.78, -1.2), Vector3(0.62, 0.78, 1.2), 2)
	kit.place()
	var wide := HALF * 2.0 + 1.4
	BuildingParts.mound(kit, at + Vector3(inward.x * 1.9, 0.8, inward.y * 1.9), Vector3(2.5, 0.62, wide) if inward.x else Vector3(wide, 0.62, 2.5), &"spoil")


## Sohle mit einem Rost aus Brettern
static func _floor(kit: MeshKit, from: Vector2, to: Vector2, lift: Callable) -> void:
	var way := (to - from).normalized()
	var side := way.orthogonal()
	var up: Array[Vector3] = [Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP]
	var strip := func(start: Vector2, end: Vector2, half: float, height: float, material: StringName) -> void:
		kit.face(material, [
			lift.call(start - side * half, height), lift.call(end - side * half, height),
			lift.call(end + side * half, height), lift.call(start + side * half, height),
		], up)
	var steps := ceili(from.distance_to(to) / 2.0)
	for i in steps:
		strip.call(from.lerp(to, float(i) / steps) - way * 0.4, from.lerp(to, (i + 1.0) / steps) + way * 0.4, HALF, -Terrain.TRENCH_DEPTH, &"spoil")
	for i in int(from.distance_to(to) / 0.42):
		var at := from + way * (0.42 * i + 0.1)
		strip.call(at, at + way * 0.24, 0.42, -Terrain.TRENCH_DEPTH + 0.06, &"wood")


## Punkte rund um das Stück, abwechselnd der Ort auf der Achse und die Richtung nach außen
static func _rim(from: Vector2, to: Vector2) -> PackedVector2Array:
	var rim := PackedVector2Array()
	var way := (to - from).normalized()
	var count := maxi(ceili(from.distance_to(to) / STEP), 1)
	for turn in 2:
		var start := from if turn == 0 else to
		var end := to if turn == 0 else from
		var side := (way if turn == 0 else -way).orthogonal()
		for i in count:
			rim.append_array([start.lerp(end, float(i) / count), side])
		for i in 7:
			rim.append_array([end, side.rotated((i / 7.0) * PI)])
	return rim


static func _distance(leg: PackedVector2Array, at: Vector2) -> float:
	return at.distance_to(Geometry2D.get_closest_point_to_segment(at, leg[0], leg[1]))


## Liegt die Stelle in einem anderen Graben?
static func _is_open(others: Array[PackedVector2Array], at: Vector2) -> bool:
	return others.any(func(leg: PackedVector2Array) -> bool: return _distance(leg, at) < HALF - 0.03)


static func _covers(others: Array[PackedVector2Array], at: Vector2) -> bool:
	return others.any(func(leg: PackedVector2Array) -> bool: return _distance(leg, at) < HALF + 0.12)


## Unregelmäßigkeiten der Brustwehr, überall auf der Karte dieselben
static func _bumps(at: Vector2) -> float:
	return sin(at.x * 1.7 + at.y * 0.9) * 0.06 + sin(at.x * 0.6 - at.y * 1.3) * 0.07


## Panzersperre auf einer Zelle: Höckersperren oder Tschechenigel, je nach Nation. `seed_value`
## bestimmt die Unregelmäßigkeiten.
static func barrier(faction: int, seed_value: int) -> MeshKit:
	var kit := MeshKit.new()
	var random := RandomNumberGenerator.new()
	random.seed = seed_value
	for spot: Vector2 in [Vector2(-1.1, -0.9), Vector2(1.0, -1.2), Vector2(-0.2, 1.1)]:
		var at := Vector3(spot.x + random.randf_range(-0.15, 0.15), 0.0, spot.y + random.randf_range(-0.15, 0.15))
		var turn := random.randf() * TAU
		if faction in [1, 3]:
			_tooth(kit, at, turn, faction)
		else:
			_hedgehog(kit, at, turn)
	return kit


## Betonhöcker auf einer Platte
static func _tooth(kit: MeshKit, at: Vector3, turn: float, faction: int) -> void:
	kit.place(Transform3D(Basis(Vector3.UP, turn), at))
	kit.box(&"concrete", Vector3(1.5, 0.3, 1.5), Vector3(0.0, 0.1, 0.0), Vector3.ZERO, 0.04)
	var layers := []
	for layer: Vector2 in [Vector2(0.62, 0.22), Vector2(0.4, 0.8), Vector2(0.17, 1.38)]:
		var half := layer.x
		var cut := half * 0.2
		layers.append([[Vector2(half, half - cut), Vector2(half - cut, half), Vector2(cut - half, half), Vector2(-half, half - cut)], layer.y])
	kit.loft(&"concrete", layers)
	if faction == 1:
		kit.box(&"stripe", Vector3(0.5, 0.18, 0.5), Vector3(0.0, 1.32, 0.0), Vector3.ZERO, 0.03)
	kit.pipe(&"steel", 0.035, [Vector3(-0.1, 1.36, 0.0), Vector3(-0.1, 1.56, 0.0), Vector3(0.1, 1.56, 0.0), Vector3(0.1, 1.36, 0.0)], 5)
	kit.place()


## Drei gekreuzte Stahlträger
static func _hedgehog(kit: MeshKit, at: Vector3, turn: float) -> void:
	var stance := Basis(Vector3.UP, turn) * Basis(Vector3(1.0, 0.0, -1.0).normalized(), 0.9553)
	kit.place(Transform3D(stance, at + Vector3.UP * 0.78))
	for axis in 3:
		var size := Vector3.ONE * 0.09
		size[axis] = 2.0
		for flange: float in [-0.1, 0.1]:
			var offset := Vector3.ZERO
			offset[(axis + 1) % 3] = flange
			var plate := size
			plate[(axis + 1) % 3] = 0.03
			plate[(axis + 2) % 3] = 0.2
			kit.box(&"rust", plate, offset, Vector3.ZERO, 0.006)
		var web := size
		web[(axis + 1) % 3] = 0.2
		web[(axis + 2) % 3] = 0.03
		kit.box(&"rust", web, Vector3.ZERO, Vector3.ZERO, 0.006)
	kit.place()


## Muster einer Schneise fürs Baumenü: links und rechts Fichten, dazwischen Stümpfe und gestapelte Stämme
static func clearing() -> MeshKit:
	var kit := MeshKit.new()
	for spot: Vector3 in [Vector3(-4.1, 1.0, -4.0), Vector3(-4.4, 0.85, 0.2), Vector3(-3.9, 1.1, 3.9), Vector3(4.0, 1.1, -4.0), Vector3(4.3, 0.9, -0.4), Vector3(4.1, 0.95, 3.8)]:
		var foot := Vector3(spot.x, 0.0, spot.z)
		var growth := spot.y
		kit.tube(&"timber", 0.22 * growth, 1.6 * growth, foot + Vector3.UP * 0.8 * growth, Vector3.UP, -1.0, 7)
		for i in 4:
			kit.tube(&"fir", (1.75 - i * 0.38) * growth, 1.9 * growth, foot + Vector3.UP * (1.9 + i * 1.15) * growth, Vector3.UP, 0.08, 9)
	for spot: Vector2 in [Vector2(-1.9, -3.6), Vector2(1.4, -1.9), Vector2(-1.2, 0.9), Vector2(2.0, 4.2)]:
		var stump := Vector3(spot.x, 0.0, spot.y)
		kit.tube(&"timber", 0.44, 0.6, stump + Vector3.UP * 0.3, Vector3.UP, 0.36, 9)
		kit.tube(&"cut", 0.35, 0.04, stump + Vector3.UP * 0.62, Vector3.UP, -1.0, 9)
	for log: Vector3 in [Vector3(-1.75, 0.36, 3.6), Vector3(-0.95, 0.36, 3.6), Vector3(-1.35, 1.0, 3.6)]:
		kit.tube(&"timber", 0.36, 4.6, log, Vector3.BACK, 0.3, 9)
		for end: float in [-2.31, 2.31]:
			kit.tube(&"cut", 0.31, 0.04, log + Vector3.BACK * end, Vector3.BACK, -1.0, 9)
	return kit


## Minenfeld mit Warnschildern und Absperrband. `count` Minen liegen halb vergraben darin, `at` hebt
## die Punkte auf das Gelände.
static func minefield(size: Vector2, count: int, at: Callable) -> MeshKit:
	var kit := MeshKit.new()
	var half := size / 2.0 - Vector2.ONE * 0.5
	var spots := mine_spots(size)
	for i in mini(count, spots.size()):
		var spot: Vector3 = at.call(spots[i])
		kit.tube(&"spoil", 0.85, 0.2, spot + Vector3.UP * 0.02, Vector3.UP, 0.45, 10)
		kit.tube(&"shell", 0.27, 0.12, spot + Vector3.UP * 0.13, Vector3.UP, 0.25, 14)
		kit.tube(&"metal", 0.09, 0.07, spot + Vector3.UP * 0.21, Vector3.UP, 0.08, 10)
	var corners: Array[Vector2] = [Vector2(-half.x, -half.y), Vector2(half.x, -half.y), Vector2(half.x, half.y), Vector2(-half.x, half.y)]
	for i in 4:
		var line := PackedVector3Array()
		for share: float in [0.0, 0.5, 1.0]:
			var post: Vector3 = at.call(corners[i].lerp(corners[(i + 1) % 4], share))
			kit.tube(&"wood", 0.045, 1.0, post + Vector3.UP * 0.45, Vector3.UP, -1.0, 6)
			line.append(post + Vector3.UP * (0.86 if share != 0.5 else 0.8))
		kit.pipe(&"red", 0.022, line, 4)
		# Dreieckiges Schild an jeder Seite
		var sign_at: Vector3 = at.call(corners[i].lerp(corners[(i + 1) % 4], 0.5))
		kit.place(Transform3D(Basis(Vector3.UP, -i * PI / 2.0 + PI), sign_at + Vector3(0.0, 1.0, 0.0)))
		for face: float in [-1.0, 1.0]:
			kit.face(&"crimson", [Vector3(-0.42, 0.42, face * 0.03), Vector3(0.42, 0.42, face * 0.03), Vector3(0.0, -0.32, face * 0.03), Vector3(0.0, -0.32, face * 0.03)],
				[Vector3(0, 0, face), Vector3(0, 0, face), Vector3(0, 0, face), Vector3(0, 0, face)])
			kit.face(&"mark", [Vector3(-0.17, 0.27, face * 0.04), Vector3(0.17, 0.27, face * 0.04), Vector3(0.0, -0.05, face * 0.04), Vector3(0.0, -0.05, face * 0.04)],
				[Vector3(0, 0, face), Vector3(0, 0, face), Vector3(0, 0, face), Vector3(0, 0, face)])
		kit.place()
	return kit


## Plätze der Minen, versetzt wie auf einem Würfel
static func folded_decoy(size: Vector2) -> MeshKit:
	# Zusammengelegte Hülle, daneben Gebläse und Schlauch
	var kit := MeshKit.new()
	kit.box(&"paint", Vector3(size.x * 0.5, 0.55, size.y * 0.24), Vector3(0.0, 0.28, 0.0))
	kit.box(&"net", Vector3(size.x * 0.34, 0.3, size.y * 0.18), Vector3(-0.4, 0.68, 0.1))
	kit.box(&"metal", Vector3(0.9, 0.6, 0.7), Vector3(size.x * 0.34, 0.3, size.y * 0.24))
	kit.pipe(&"shell", 0.12, PackedVector3Array([Vector3(size.x * 0.34, 0.35, size.y * 0.24), Vector3(size.x * 0.32, 0.2, size.y * 0.1), Vector3(size.x * 0.22, 0.3, 0.0)]), 8)
	return kit


static func mine_spots(size: Vector2) -> Array[Vector2]:
	var spots: Array[Vector2] = []
	for share: Vector2 in [Vector2(-0.3, -0.28), Vector2(0.3, 0.28), Vector2(0.28, -0.3), Vector2(-0.28, 0.3), Vector2(0.02, 0.02), Vector2(-0.02, -0.36)]:
		spots.append(share * size)
	return spots


## Materialien für alles im Feld. `look` ist die Landschaft aus `Landscapes.LOOKS`: Der Aushub hat
## die Farbe ihrer kahlen Stellen.
static func materials(look: Dictionary, faction: int) -> Dictionary[StringName, Material]:
	var result := StructureFactory.coats(faction).duplicate()
	result[&"spoil"] = soil(look, 2)
	result[&"timber"] = StructureFactory.surface("siding", Color(0.42, 0.32, 0.22), 1.6, 0.85, 0.5)
	result[&"rust"] = StructureFactory.surface("worn_metal", Color(0.34, 0.22, 0.16), 1.4, 0.75, 0.6, 0.3)
	result[&"fir"] = StructureFactory.fitting(Color(0.09, 0.17, 0.07), 0.95)
	result[&"cut"] = StructureFactory.fitting(Color(0.72, 0.55, 0.33), 0.85)
	result[&"shell"] = StructureFactory.fitting(Color(0.22, 0.25, 0.13), 0.6)
	return result


## Eine Bodenschicht der Landschaft für Erdwälle: 0 der Bewuchs, 2 die kahlen Stellen
static func soil(look: Dictionary, layer: int) -> Material:
	var key := "%s %d" % [look.layers[layer], look.seed]
	if not _soils.has(key):
		var material := StructureFactory.surface(look.layers[layer], look.tints[layer] * 0.92, look.sizes[layer], 0.0, 0.0)
		material.set_shader_parameter("dull", 0.9)
		_soils[key] = material
	return _soils[key]


## Bunker: niedriger Betonbau mit Schießscharten nach allen Seiten, bis zu den Scharten mit Erde
## angeschüttet. Der Eingang liegt vorne, also bei +z.
static func bunker(site: BuildingSite) -> void:
	var kit := site.kit
	const WALL := 3.55
	const TOP := 2.35
	# Anschüttung, vorne offen für den Eingang
	for side: float in [-1.0, 1.0]:
		BuildingParts.mound(kit, Vector3(side * 4.35, 0.0, -0.1), Vector3(2.7, 1.25, 10.6), &"turf")
		BuildingParts.mound(kit, Vector3(side * 3.6, 0.0, 4.5), Vector3(3.7, 1.25, 2.4), &"turf")
	BuildingParts.mound(kit, Vector3(0.0, 0.0, -4.5), Vector3(10.6, 1.25, 2.4), &"turf")
	# Sockel, Pfeiler an den Ecken und die Scharten dazwischen
	kit.box(&"concrete", Vector3(WALL * 2.0, 1.35, WALL * 2.0), Vector3(0.0, 0.67, 0.0), Vector3.ZERO, 0.06)
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			kit.box(&"concrete", Vector3(1.9, 0.85, 1.9), Vector3(x * (WALL - 0.95), 1.7, z * (WALL - 0.95)), Vector3.ZERO, 0.05)
	kit.box(&"dark", Vector3(WALL * 2.0 - 1.4, 0.8, WALL * 2.0 - 1.4), Vector3(0.0, 1.72, 0.0), Vector3.ZERO, 0.01)
	for i in 4:
		kit.place(Transform3D(Basis(Vector3.UP, i * PI / 2.0), Vector3.ZERO))
		kit.box(&"concrete", Vector3(0.34, 0.85, 0.7), Vector3(0.0, 1.7, WALL - 0.4), Vector3.ZERO, 0.04)
		kit.box(&"steel", Vector3(WALL * 2.0 - 3.6, 0.1, 0.24), Vector3(0.0, 1.38, WALL - 0.2), Vector3.ZERO, 0.02)
	kit.place()
	# Dachplatte in zwei Stufen
	kit.box(&"concrete", Vector3(WALL * 2.0 + 0.8, 0.42, WALL * 2.0 + 0.8), Vector3(0.0, TOP, 0.0), Vector3.ZERO, 0.12)
	match site.faction:
		0, 1:
			kit.box(&"concrete", Vector3(5.2, 0.34, 5.2), Vector3(0.0, TOP + 0.36, 0.0), Vector3.ZERO, 0.1)
			for side: float in [-1.0, 1.0]:
				BuildingParts.sandbags(kit, Vector3(-3.4, TOP + 0.2, side * 3.4), Vector3(3.4, TOP + 0.2, side * 3.4), 2)
		2:
			kit.box(&"stone", Vector3(5.4, 0.5, 5.4), Vector3(0.0, TOP + 0.4, 0.0), Vector3.ZERO, 0.22)
			BuildingParts.mound(kit, Vector3(0.0, TOP + 0.6, 0.0), Vector3(4.8, 0.5, 4.8), &"turf")
		_:
			# Balkenlage mit Erde darüber
			for i in 9:
				kit.tube(&"wood", 0.27, 8.2, Vector3(-3.4 + i * 0.85, TOP + 0.42, 0.0), Vector3.BACK, -1.0, 9)
			BuildingParts.mound(kit, Vector3(0.0, TOP + 0.6, 0.0), Vector3(6.8, 0.75, 6.8), &"turf")
	# Eingang mit Stahltür zwischen zwei Flügelmauern
	for side: float in [-1.0, 1.0]:
		kit.box(&"concrete", Vector3(0.35, 1.9, 2.0), Vector3(side * 0.95, 0.95, WALL + 0.95), Vector3.ZERO, 0.05)
	kit.box(&"concrete", Vector3(2.25, 0.3, 2.0), Vector3(0.0, 1.95, WALL + 0.95), Vector3.ZERO, 0.05)
	kit.box(&"metal", Vector3(1.5, 1.7, 0.12), Vector3(0.0, 0.85, WALL + 0.12), Vector3.ZERO, 0.03)
	kit.box(&"team", Vector3(1.5, 0.3, 0.06), Vector3(0.0, 1.95, WALL + 1.98), Vector3.ZERO, 0.01)
	for side: float in [-1.0, 1.0]:
		kit.box(&"team", Vector3(0.05, 0.22, 1.2), Vector3(side * (WALL + 0.42), TOP, 0.0), Vector3.ZERO, 0.01)
	# Entlüftung und Antenne
	kit.tube(&"metal", 0.16, 0.9, Vector3(-2.2, TOP + 0.7, 2.2), Vector3.UP, -1.0, 10)
	kit.tube(&"metal", 0.28, 0.14, Vector3(-2.2, TOP + 1.2, 2.2), Vector3.UP, 0.12, 10)
	kit.tube(&"metal", 0.025, 3.2, Vector3(2.5, TOP + 1.7, -2.4), Vector3.UP, 0.012, 5)
