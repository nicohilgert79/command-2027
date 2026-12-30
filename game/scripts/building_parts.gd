# SPDX-License-Identifier: GPL-3.0-or-later
class_name BuildingParts
extends RefCounted
## Bauteile, aus denen `StructureFactory` und die Gebäude der einzelnen Nationen bestehen. Vorne ist
## +z, alle Namen von Oberflächen stehen in `StructureFactory.materials`.

## Einfahrt in eine Halle, Breite und Höhe
const GATE := Vector2(5.2, 4.2)
## Mitte der beiden Landeplätze als Anteil der Fläche des Flugplatzes
## Landeplätze eines Heeresflugplatzes, seitlich und nach vorne von der Mitte aus wie `PADS` in der Simulation.
## Der mittlere liegt weiter hinten, damit sich die Flügel großer Drohnen nicht berühren.
const PADS: Array[Vector2] = [Vector2(-12.0, 7.2), Vector2(0.0, 6.2), Vector2(12.0, 7.2)]
## Einfahrt der Halle auf einem Heeresflugplatz
const HALL_DOOR := Vector3(-6.4, 0.0, -1.2)


static func floodlight(kit: MeshKit, at: Vector3, facing: float) -> void:
	kit.firm = true
	kit.tube(&"metal", 0.09, 5.6, at + Vector3.UP * 2.8, Vector3.UP, 0.06, 8)
	kit.box(&"concrete", Vector3(0.5, 0.4, 0.5), at + Vector3.UP * 0.3)
	kit.box(&"metal", Vector3(0.1, 0.1, 1.0), at + Vector3(0.0, 5.5, 0.0))
	for z: float in [-0.3, 0.3]:
		kit.box(&"metal", Vector3(0.22, 0.3, 0.4), at + Vector3(facing * 0.16, 5.5, z), Vector3(0, 0, -0.5 * facing))
		kit.box(&"lamp", Vector3(0.03, 0.22, 0.32), at + Vector3(facing * 0.28, 5.44, z), Vector3(0, 0, -0.5 * facing), 0.005)
	kit.firm = false


## Halle, die vorne ein offenes Tor hat und innen hohl ist, damit Fahrzeuge herausfahren können.
static func hall(kit: MeshKit, at: Vector3, size: Vector3, wall := &"wall", base := &"concrete") -> void:
	var wing := (size.x - GATE.x) / 2.0
	var front := at.z + size.z / 2.0
	for side: float in [-1.0, 1.0]:
		var x := at.x + side * (GATE.x + wing) / 2.0
		kit.box(wall, Vector3(wing, size.y, size.z), Vector3(x, size.y / 2.0, at.z), Vector3.ZERO, 0.05)
		# Betonsockel, Eckstützen und Regenrohre
		kit.box(base, Vector3(wing + 0.16, 0.9, size.z + 0.16), Vector3(x, 0.5, at.z), Vector3.ZERO, 0.04)
		for z: float in [-0.5, 0.5]:
			var corner := Vector3(at.x + side * size.x / 2.0, size.y / 2.0, at.z + z * size.z)
			kit.box(&"metal", Vector3(0.3, size.y, 0.3), corner)
			kit.tube(&"steel", 0.07, size.y, corner + Vector3(side * 0.08, 0.0, -signf(z) * 0.6), Vector3.UP, -1.0, 8)
		var bays := maxi(int(size.z / 3.2), 2)
		for i in range(1, bays):
			kit.box(&"metal", Vector3(0.14, size.y, 0.22), Vector3(at.x + side * (size.x / 2.0 + 0.04), size.y / 2.0, at.z + (i / float(bays) - 0.5) * size.z))
		# Warnstreifen und Rammschutz links und rechts vom Tor
		var post := Vector3(at.x + side * (GATE.x / 2.0 + 0.2), 0.0, front)
		for i in 7:
			kit.box(&"stripe" if i % 2 == 0 else &"dark", Vector3(0.35, GATE.y / 7.0, 0.08), post + Vector3(0, GATE.y * (i + 0.5) / 7.0, 0.04), Vector3.ZERO, 0.01)
		kit.tube(&"stripe", 0.13, 1.1, post + Vector3(side * 0.25, 0.7, 0.8), Vector3.UP, -1.0, 12)
		kit.box(&"lamp", Vector3(0.3, 0.12, 0.2), post + Vector3(0.0, GATE.y + 0.7, 0.18))
	kit.box(wall, Vector3(GATE.x, size.y - GATE.y, size.z), Vector3(at.x, (size.y + GATE.y) / 2.0, at.z))
	kit.box(wall, Vector3(GATE.x, GATE.y, 0.5), Vector3(at.x, GATE.y / 2.0, at.z - size.z / 2.0 + 0.25))
	kit.box(&"tar", Vector3(GATE.x, 0.05, size.z - 0.5), Vector3(at.x, 0.18, at.z + 0.2))
	# Rolltor, halb aufgewickelt
	kit.tube(&"metal", 0.36, GATE.x + 0.5, Vector3(at.x, GATE.y + 0.3, front + 0.1), Vector3.RIGHT, -1.0, 14)
	for i in 3:
		kit.box(&"steel", Vector3(GATE.x, 0.16, 0.06), Vector3(at.x, GATE.y - 0.08 - i * 0.18, front - 0.05), Vector3.ZERO, 0.02)
	kit.box(&"team", Vector3(size.x * 0.98, 0.34, 0.06), Vector3(at.x, size.y - 0.5, front + 0.03), Vector3.ZERO, 0.01)


## Fenster auf einer Wand, die nach vorne zeigt oder um `turn` gedreht ist.
static func window_row(kit: MeshKit, from: Vector3, to: Vector3, count: int, turn := 0.0, pane := Vector2(0.94, 0.74), frame := &"metal") -> void:
	var facing := Vector3(0.0, turn, 0.0)
	var out := Vector3.BACK.rotated(Vector3.UP, turn)
	for i in count:
		var at := from.lerp(to, i / maxf(count - 1.0, 1.0))
		kit.box(frame, Vector3(pane.x + 0.18, pane.y + 0.18, 0.06), at, facing, 0.015)
		kit.box(&"glass", Vector3(pane.x, pane.y, 0.04), at + out * 0.02, facing, 0.005)
		kit.box(frame, Vector3(0.05, pane.y, 0.06), at + out * 0.02, facing, 0.005)
		kit.box(&"concrete", Vector3(pane.x + 0.26, 0.07, 0.18), at + out * 0.06 + Vector3.DOWN * (pane.y / 2.0 + 0.13), facing, 0.01)


## Lüftungsgerät auf dem Dach.
static func air_unit(kit: MeshKit, at: Vector3, size := Vector3(1.6, 1.0, 1.3)) -> void:
	kit.box(&"steel", size, at + Vector3.UP * (size.y / 2.0 + 0.1), Vector3.ZERO, 0.05)
	kit.tube(&"dark", size.z * 0.36, 0.04, at + Vector3.UP * (size.y + 0.12), Vector3.UP, -1.0, 16)
	for i in 4:
		kit.box(&"metal", Vector3(size.z * 0.68, 0.03, 0.06), at + Vector3.UP * (size.y + 0.15), Vector3(0, i * PI / 4.0, 0), 0.005)
	for i in 4:
		kit.box(&"dark", Vector3(size.x * 0.8, 0.06, 0.03), at + Vector3(0.0, 0.3 + i * size.y * 0.2, size.z / 2.0 + 0.005), Vector3.ZERO, 0.005)
	kit.pipe(&"metal", 0.09, [at + Vector3(size.x * 0.5, 0.4, 0), at + Vector3(size.x * 0.5 + 0.5, 0.4, 0), at + Vector3(size.x * 0.5 + 0.5, 0.0, 0)], 8)


## Flachdach mit Brüstung.
static func flat_roof(kit: MeshKit, at: Vector3, size: Vector2) -> void:
	kit.box(&"tar", Vector3(size.x, 0.16, size.y), at + Vector3.UP * 0.05)
	for side: float in [-0.5, 0.5]:
		kit.box(&"concrete", Vector3(size.x + 0.3, 0.55, 0.22), at + Vector3(0.0, 0.2, size.y * side), Vector3.ZERO, 0.04)
		kit.box(&"concrete", Vector3(0.22, 0.55, size.y + 0.3), at + Vector3(size.x * side, 0.2, 0.0), Vector3.ZERO, 0.04)


## Schutzwall aus gefüllten Drahtkörben.
static func barrier(kit: MeshKit, from: Vector3, to: Vector3) -> void:
	var count := maxi(int(from.distance_to(to) / 1.15), 1)
	for i in count:
		var at := from.lerp(to, (i + 0.5) / count)
		kit.box(&"sand", Vector3(1.1, 1.3, 1.1), at + Vector3.UP * 0.75, Vector3.ZERO, 0.12)
		for y: float in [0.2, 1.36]:
			kit.box(&"metal", Vector3(1.13, 0.03, 1.13), at + Vector3.UP * y, Vector3.ZERO, 0.005)


static func barrels(kit: MeshKit, at: Vector3) -> void:
	for i in 5:
		var spot := at + Vector3((i % 3) * 0.68, 0.6, floorf(i / 3.0) * 0.68 + (i % 2) * 0.06)
		var paint: StringName = [&"red", &"metal", &"paint", &"metal", &"red"][i]
		kit.tube(paint, 0.29, 0.88, spot, Vector3.UP, -1.0, 14)
		for y: float in [-0.15, 0.15]:
			kit.tube(paint, 0.305, 0.03, spot + Vector3.UP * y, Vector3.UP, -1.0, 14)


## Satteldach mit First entlang z, `at` ist die Mitte der Traufe.
static func gable(kit: MeshKit, at: Vector3, size: Vector2, rise: float, cover := &"roof", ends := &"wall") -> void:
	var half := size.x / 2.0
	kit.side_profile(cover, [
		Vector2(at.x - half - 0.35, at.y - 0.12), Vector2(at.x, at.y + rise - 0.12), Vector2(at.x + half + 0.35, at.y - 0.12),
		Vector2(at.x + half + 0.35, at.y + 0.06), Vector2(at.x, at.y + rise + 0.06), Vector2(at.x - half - 0.35, at.y + 0.06),
	], size.y + 0.7, at.z, 0.03)
	kit.side_profile(ends, [
		Vector2(at.x - half, at.y - 0.1), Vector2(at.x + half, at.y - 0.1), Vector2(at.x, at.y + rise - 0.1),
	], size.y, at.z, 0.03)
	kit.tube(&"metal", 0.12, size.y + 0.7, Vector3(at.x, at.y + rise + 0.04, at.z), Vector3.BACK, -1.0, 8)


static func container(kit: MeshKit, paint: StringName, at: Vector3) -> void:
	kit.box(paint, Vector3(2.4, 2.4, 4.4), at + Vector3.UP * 1.2, Vector3.ZERO, 0.04)
	for x: float in [-1.2, 1.2]:
		for z: float in [-2.2, 2.2]:
			kit.box(&"metal", Vector3(0.16, 2.44, 0.16), at + Vector3(x, 1.2, z))
	for x: float in [-0.75, -0.3, 0.3, 0.75]:
		kit.tube(&"steel", 0.025, 2.2, at + Vector3(x, 1.2, 2.24), Vector3.UP, -1.0, 6)


static func transformer(kit: MeshKit, at: Vector3) -> void:
	kit.box(&"concrete", Vector3(3.0, 0.3, 2.6), at + Vector3.UP * 0.25)
	kit.box(&"metal", Vector3(2.2, 1.8, 1.5), at + Vector3.UP * 1.3, Vector3.ZERO, 0.06)
	for side: float in [-1.0, 1.0]:
		for fin in 9:
			kit.box(&"metal", Vector3(0.05, 1.5, 0.36), at + Vector3(-0.95 + fin * 0.237, 1.25, side * 0.92), Vector3.ZERO, 0.01)
	kit.tube(&"metal", 0.24, 1.5, at + Vector3(0.0, 2.6, -0.45), Vector3.RIGHT, -1.0, 14)
	for j in 3:
		var foot := at + Vector3((j - 1) * 0.7, 2.2, 0.25)
		for ring in 5:
			kit.tube(&"red", 0.13 - ring * 0.012, 0.09, foot + Vector3.UP * (0.12 + ring * 0.17), Vector3.UP, 0.08, 10)
		kit.tube(&"steel", 0.035, 1.1, foot + Vector3.UP * 0.55, Vector3.UP, -1.0, 6)
		kit.pipe(&"dark", 0.02, [foot + Vector3.UP * 1.1, foot + Vector3(0.0, 2.6, 0.6), Vector3(foot.x, 5.7, 7.4)], 4)


## Halbkreis oder flacher Bogen in der Seitenansicht, von rechts nach links.
static func arc(middle: Vector2, half: float, rise: float, steps := 12) -> PackedVector2Array:
	var outline := PackedVector2Array()
	for i in steps + 1:
		var turn := lerpf(0.0, PI, i / float(steps))
		outline.append(middle + Vector2(cos(turn) * half, sin(turn) * rise))
	return outline


## Gewölbe mit Wandstärke, innen hohl.
static func vault(middle: Vector2, half: float, rise: float, wall: float, steps := 16) -> PackedVector2Array:
	var outline := arc(middle, half, rise, steps)
	var inner := arc(middle, half - wall, rise - wall, steps)
	inner.reverse()
	outline.append_array(inner)
	return outline


## Walmdach, `at` ist die Mitte der Traufe. Mit `lift` schwingen die Traufen nach oben aus.
static func hip_roof(kit: MeshKit, cover: StringName, at: Vector3, size: Vector2, rise: float, lift := 0.0) -> void:
	var layers := []
	var ridge := Vector2(maxf(size.x - size.y, size.x * 0.3) * 0.5, 0.12)
	kit.place(Transform3D(Basis.IDENTITY, at))
	for share: float in [0.0, 0.25, 0.55, 1.0] if lift > 0.0 else [0.0, 1.0]:
		var half := (size / 2.0).lerp(ridge, share)
		layers.append([[half, Vector2(-half.x, half.y)], rise * (share - lift * sin(share * PI))])
	kit.loft(cover, layers)
	if lift > 0.0:
		# Grate und hochgezogene Ecken
		kit.tube(&"stone", 0.16, ridge.x * 2.0 + 0.5, Vector3(0.0, rise + 0.06, 0.0), Vector3.RIGHT, -1.0, 8)
		for x: float in [-1.0, 1.0]:
			kit.box(&"stone", Vector3(0.3, 0.55, 0.26), Vector3(x * (ridge.x + 0.2), rise + 0.2, 0.0), Vector3(0.0, 0.0, -x * 0.25), 0.04)
			for z: float in [-1.0, 1.0]:
				var line := PackedVector3Array()
				for share: float in [-0.07, 0.0, 0.25, 0.55, 1.0]:
					var half := (size / 2.0).lerp(ridge, share)
					var y := rise * (share - lift * sin(maxf(share, 0.0) * PI)) + 0.05 + (0.35 if share < 0.0 else 0.0)
					line.append(Vector3(half.x * x, y, half.y * z))
				kit.pipe(&"stone", 0.1, line, 6)
	kit.place()


## Kamin mit Ringen, liefert die Mündung. `bands` streicht das obere Drittel in zwei Farben.
static func chimney(kit: MeshKit, foot: Vector3, tall: float, radius: float, body: StringName, bands := false) -> Vector3:
	kit.firm = true
	var narrow := radius * 0.72
	kit.tube(body, radius, tall, foot + Vector3.UP * tall / 2.0, Vector3.UP, narrow, 20)
	for i in 3:
		var share := (i + 1) * 0.22
		kit.tube(&"metal", lerpf(radius, narrow, share) + 0.04, 0.12, foot + Vector3.UP * tall * share, Vector3.UP, -1.0, 20)
	if bands:
		for i in 5:
			var share := 0.62 + i * 0.08
			var wide := lerpf(radius, narrow, share) + 0.02
			kit.tube(&"red" if i % 2 == 0 else &"white", wide, tall * 0.08, foot + Vector3.UP * tall * share, Vector3.UP, wide - radius * 0.02, 20)
	kit.tube(&"metal", narrow + 0.08, 0.22, foot + Vector3.UP * (tall - 0.1), Vector3.UP, -1.0, 20)
	kit.tube(&"dark", narrow * 0.8, 0.05, foot + Vector3.UP * (tall + 0.02), Vector3.UP, -1.0, 18)
	kit.firm = false
	return foot + Vector3.UP * (tall + 0.2)


## Funkmast aus Stahlgitter.
static func lattice_mast(kit: MeshKit, foot: Vector3, tall: float, paint := &"metal") -> void:
	kit.firm = true
	var reach := 0.3 + tall * 0.012
	var corner := func(i: int, y: float) -> Vector3:
		var turn := i * TAU / 3.0
		return foot + Vector3(cos(turn), 0.0, sin(turn)) * lerpf(reach, 0.12, y / tall) + Vector3.UP * y
	var fields := maxi(int(tall / 0.8), 4)
	for i in 3:
		kit.pipe(paint, 0.045, [corner.call(i, 0.0), corner.call(i, tall)], 6)
	for i in fields:
		var low := tall * i / fields
		var high := tall * (i + 1) / fields
		kit.pipe(paint if i % 2 == 0 or paint == &"metal" else &"white", 0.028, [corner.call(i, low), corner.call(i + 1, high)], 4)
		kit.pipe(paint, 0.022, [corner.call(i + 1, high), corner.call(i + 2, high)], 4)
	for i in 3:
		kit.box(&"metal", Vector3(1.5 - i * 0.35, 0.06, 0.06), foot + Vector3.UP * tall * (0.6 + i * 0.13))
		kit.box(&"steel", Vector3(0.14, 0.9, 0.24), foot + Vector3(0.35 - i * 0.35, tall * 0.8, 0.3 * (i - 1)), Vector3.ZERO, 0.03)
	kit.ball(&"beacon", Vector3.ONE * 0.13, foot + Vector3.UP * (tall + 0.1), 8)
	kit.firm = false


## Satellitenschüssel auf einem Fuß.
static func dish(kit: MeshKit, foot: Vector3, aim: Vector3, radius: float, paint := &"white") -> void:
	aim = aim.normalized()
	var hub := foot + Vector3.UP * radius * 1.05
	kit.tube(&"metal", 0.12 + radius * 0.08, radius, foot + Vector3.UP * radius * 0.5, Vector3.UP, 0.1 + radius * 0.05, 12)
	for i in 4:
		var near := i / 4.0
		var far := (i + 1) / 4.0
		kit.tube(paint, radius * maxf(near, 0.12), radius * 0.09, hub + aim * radius * (near * near * 0.36 + 0.04), aim, radius * far, 22)
	for i in 3:
		var rim := hub + aim.cross(Vector3.UP).normalized().rotated(aim, i * TAU / 3.0) * radius * 0.92 + aim * radius * 0.36
		kit.pipe(&"metal", 0.025, [rim, hub + aim * radius], 5)
	kit.ball(&"metal", Vector3.ONE * (0.06 + radius * 0.06), hub + aim * radius, 8)


## Weiße Schutzkuppel über einer Antenne.
static func radome(kit: MeshKit, foot: Vector3, radius: float) -> void:
	kit.tube(&"shell", radius * 0.86, radius * 0.5, foot + Vector3.UP * radius * 0.25, Vector3.UP, radius * 0.84, 22)
	var middle := foot + Vector3.UP * radius * 1.0
	kit.ball(&"shell", Vector3.ONE * radius, middle, 20)
	for i in 6:
		var turn := i * TAU / 6.0
		var rib := PackedVector3Array()
		for j in 8:
			var rise := lerpf(-0.6, PI / 2.0, j / 7.0)
			rib.append(middle + Vector3(cos(turn) * cos(rise), sin(rise), sin(turn) * cos(rise)) * radius * 1.005)
		kit.pipe(&"steel", 0.03, rib, 5)


## Betonmauer aus einzelnen Stelen mit breitem Fuß.
static func t_walls(kit: MeshKit, from: Vector3, to: Vector3, tall := 2.8) -> void:
	var way := to - from
	var count := maxi(int(way.length() / 1.35), 1)
	var turn := Vector3(0.0, -atan2(way.z, way.x), 0.0)
	for i in count:
		var at := from.lerp(to, (i + 0.5) / count)
		var lean := Vector3(0.0, 0.0, 0.02 * ((i * 7) % 3 - 1))
		kit.box(&"concrete", Vector3(1.28, tall, 0.26), at + Vector3.UP * (tall / 2.0 + 0.1), turn + lean, 0.04)
		kit.box(&"concrete", Vector3(1.28, 0.45, 0.85), at + Vector3.UP * 0.32, turn, 0.08)


## Zaun aus Betonplatten mit Rautenmuster zwischen Pfosten.
static func panel_fence(kit: MeshKit, from: Vector3, to: Vector3, tall := 2.3) -> void:
	var way := to - from
	var count := maxi(int(way.length() / 2.6), 1)
	var wide := way.length() / count
	var turn := -atan2(way.z, way.x)
	for i in count:
		kit.place(Transform3D(Basis(Vector3.UP, turn), from.lerp(to, (i + 0.5) / count)))
		kit.box(&"concrete", Vector3(wide - 0.18, tall, 0.14), Vector3(0.0, tall / 2.0 + 0.1, 0.0), Vector3.ZERO, 0.02)
		kit.box(&"concrete", Vector3(0.24, tall + 0.2, 0.3), Vector3(wide / 2.0, tall / 2.0 + 0.1, 0.0), Vector3.ZERO, 0.03)
		for side: float in [-1.0, 1.0]:
			for column in 3:
				for row in 2:
					kit.box(&"concrete", Vector3(0.46, 0.46, 0.1), Vector3((column - 1) * wide * 0.28, tall * (0.33 + row * 0.36), side * 0.08), Vector3(0.0, 0.0, PI / 4.0), 0.045)
	kit.place()


## Lagen von Sandsäcken.
static func sandbags(kit: MeshKit, from: Vector3, to: Vector3, rows := 3) -> void:
	var way := to - from
	var count := maxi(int(way.length() / 0.86), 1)
	var turn := -atan2(way.z, way.x)
	for row in rows:
		for i in count - row % 2:
			var at := from.lerp(to, (i + 0.5 + (row % 2) * 0.5) / count)
			kit.box(&"cloth", Vector3(0.94, 0.31, 0.46), at + Vector3.UP * (0.14 + row * 0.25), Vector3(0.0, turn + 0.05 * (i % 3 - 1), 0.0), 0.09)


## Erdwall, `size` ist die Fläche am Fuß.
static func mound(kit: MeshKit, at: Vector3, size: Vector3, cover := &"earth") -> void:
	kit.place(Transform3D(Basis.IDENTITY, at))
	var layers := []
	for layer: Vector2 in [Vector2(1.0, 0.0), Vector2(0.86, 0.45), Vector2(0.66, 0.82), Vector2(0.4, 1.0)]:
		var half := Vector2(maxf(size.x / 2.0 - (1.0 - layer.x) * size.y * 0.9, 0.2), maxf(size.z / 2.0 - (1.0 - layer.x) * size.y * 0.9, 0.2))
		var cut := minf(half.x, half.y) * 0.45
		layers.append([[Vector2(half.x, half.y - cut), Vector2(half.x - cut, half.y), Vector2(cut - half.x, half.y), Vector2(-half.x, half.y - cut)], size.y * layer.y])
	kit.loft(cover, layers)
	kit.place()


## Tarnnetz über Stangen. `half` ist die halbe Fläche, in der Mitte steht es am höchsten.
static func camo_net(kit: MeshKit, middle: Vector3, half: Vector2, edge: float, peak: float) -> void:
	var rows: Array[PackedVector3Array] = []
	const FIELDS := 10
	for r in FIELDS + 1:
		var row := PackedVector3Array()
		for c in FIELDS + 1:
			var at := Vector2(c, r) / FIELDS * 2.0 - Vector2.ONE
			# Zwischen den Stangen hängt es durch, der Rand fällt unregelmäßig.
			var share := (1.0 - at.x * at.x) * (1.0 - at.y * at.y)
			var sag := absf(sin(at.x * PI)) * absf(sin(at.y * PI)) * 0.55 + sin(c * 2.3 + r * 1.7) * 0.09
			var ragged := 1.0 + sin(c * 1.9 + r * 2.7) * 0.03
			row.append(middle + Vector3(at.x * half.x * ragged, lerpf(edge, peak, sqrt(share)) - sag, at.y * half.y * ragged))
		rows.append(row)
	kit.sheet(&"net", rows)
	for x: float in [-1.0, 0.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			var tall := lerpf(edge, peak, 0.0 if x != 0.0 else 0.2)
			kit.tube(&"wood", 0.06, tall, middle + Vector3(x * half.x, tall / 2.0, z * half.y), Vector3.UP, -1.0, 6)


## Reihen von Solarmodulen, nach vorne geneigt.
static func solar_field(kit: MeshKit, at: Vector3, columns: int, rows: int, lift := 0.9, tilt := 0.5) -> void:
	for row in rows:
		for column in columns:
			var panel := at + Vector3((column - (columns - 1) / 2.0) * 2.25, lift, (row - (rows - 1) / 2.0) * 2.4)
			kit.box(&"solar", Vector3(2.1, 0.06, 1.6), panel, Vector3(tilt, 0.0, 0.0), 0.01)
			kit.box(&"steel", Vector3(2.2, 0.05, 1.7), panel - Vector3(0.0, 0.04, 0.02), Vector3(tilt, 0.0, 0.0), 0.01)
			kit.box(&"steel", Vector3(0.03, 0.07, 1.6), panel, Vector3(tilt, 0.0, 0.0), 0.003)
			if lift > 0.5:
				for x: float in [-0.8, 0.8]:
					kit.tube(&"metal", 0.045, lift, panel + Vector3(x, -lift / 2.0, -0.1), Vector3.UP, -1.0, 6)


## Kühlturm mit geschwungener Schale, liefert die Mündung.
static func cooling_tower(kit: MeshKit, foot: Vector3, radius: float, tall: float) -> Vector3:
	const RINGS := 9
	var wide := func(share: float) -> float:
		return radius * (0.6 + 0.4 * pow(absf(share - 0.76) / 0.76, 1.8))
	for i in 18:
		var turn := i * TAU / 18.0
		var out := Vector3(cos(turn), 0.0, sin(turn)) * radius
		var next := Vector3(cos(turn + TAU / 36.0), 0.0, sin(turn + TAU / 36.0)) * radius
		kit.pipe(&"concrete", 0.09, [foot + out * 1.02 + Vector3.UP * 0.1, foot + next * 0.99 + Vector3.UP * tall * 0.1], 5)
		kit.pipe(&"concrete", 0.09, [foot + next * 0.99 + Vector3.UP * tall * 0.1, foot + out.rotated(Vector3.UP, -TAU / 18.0) * 1.02 + Vector3.UP * 0.1], 5)
	kit.tube(&"dark", radius * 0.86, tall * 0.1, foot + Vector3.UP * tall * 0.06, Vector3.UP, -1.0, 24)
	for i in RINGS:
		var low := lerpf(0.09, 1.0, i / float(RINGS))
		var high := lerpf(0.09, 1.0, (i + 1.0) / RINGS)
		kit.tube(&"concrete", wide.call(low), (high - low) * tall, foot + Vector3.UP * tall * (low + high) / 2.0, Vector3.UP, wide.call(high), 32)
	kit.tube(&"concrete", wide.call(1.0) + 0.12, 0.3, foot + Vector3.UP * tall, Vector3.UP, -1.0, 32)
	kit.tube(&"dark", wide.call(1.0) - 0.22, 0.06, foot + Vector3.UP * (tall + 0.14), Vector3.UP, -1.0, 32)
	return foot + Vector3.UP * (tall + 0.6)


## Lüfterrad zum Drehen, liegt waagerecht.
static func fan(radius: float) -> MeshKit:
	var piece := BuildingSite.part()
	piece.tube(&"metal", radius * 0.2, 0.12, Vector3.ZERO, Vector3.UP, radius * 0.14, 10)
	for i in 5:
		var turn := Basis(Vector3.UP, i * TAU / 5.0)
		piece.box(&"steel", Vector3(radius * 0.76, 0.03, radius * 0.34), turn * Vector3(radius * 0.54, 0.0, 0.0), Vector3(0.38, i * TAU / 5.0, 0.0), 0.005)
	return piece


## Gehäuse für ein Lüfterrad, das sich darin dreht.
static func roof_fan(site: BuildingSite, at: Vector3, radius := 0.75) -> void:
	site.kit.tube(&"steel", radius * 1.12, 0.5, at + Vector3.UP * 0.25, Vector3.UP, -1.0, 18)
	site.kit.tube(&"dark", radius, 0.04, at + Vector3.UP * 0.5, Vector3.UP, -1.0, 18)
	site.spin(fan(radius * 0.94), at + Vector3.UP * 0.57, 1.3)


## Flache Radarantenne mit Rückenträger, nach vorne geneigt.
static func radar_panel(size: Vector2, paint := &"paint") -> MeshKit:
	var piece := BuildingSite.part()
	piece.tube(&"metal", 0.2, 0.7, Vector3(0.0, 0.0, 0.0), Vector3.UP, 0.16, 12)
	var middle := Vector3(0.0, 0.35 + size.y / 2.0, 0.2)
	var tilt := Vector3(-0.2, 0.0, 0.0)
	piece.box(paint, Vector3(size.x, size.y, 0.18), middle, tilt, 0.03)
	piece.box(&"mark", Vector3(size.x * 0.94, size.y * 0.9, 0.04), middle + Vector3(0.0, 0.02, 0.1), tilt, 0.01)
	for i in 5:
		piece.box(&"metal", Vector3(size.x * 0.94, 0.03, 0.05), middle + Vector3(0.0, (i - 2) * size.y * 0.17, 0.12 - (i - 2) * size.y * 0.034), tilt, 0.005)
	for x: float in [-0.3, 0.3]:
		piece.pipe(&"metal", 0.05, [Vector3(x * size.x, 0.35, -0.2), Vector3(x * size.x, size.y * 0.9, -0.1)], 6)
		piece.pipe(&"metal", 0.05, [Vector3(0.0, 0.3, -0.5), Vector3(x * size.x, size.y * 0.75, -0.05)], 6)
	return piece


## Rundsuchantenne aus zwei Reihen gekreuzter Stäbe auf einem breiten Träger.
static func radar_rods(span: float) -> MeshKit:
	var piece := BuildingSite.part()
	piece.tube(&"metal", 0.13, 1.8, Vector3(0.0, 0.9, 0.0), Vector3.UP, 0.1, 10)
	for y: float in [1.0, 1.9]:
		piece.box(&"steel", Vector3(span, 0.12, 0.12), Vector3(0.0, y, 0.0), Vector3.ZERO, 0.02)
		for i in 8:
			var x := (i - 3.5) * span / 8.0
			piece.pipe(&"steel", 0.025, [Vector3(x, y, -0.5), Vector3(x, y, 1.35)], 4)
			for j in 4:
				var z := -0.4 + j * 0.55
				piece.pipe(&"mark", 0.018, [Vector3(x, y - 0.36 + j * 0.03, z), Vector3(x, y + 0.36 - j * 0.03, z)], 4)
	for x: float in [-1.0, 1.0]:
		piece.pipe(&"metal", 0.03, [Vector3(0.0, 2.4, 0.0), Vector3(x * span * 0.46, 1.9, 0.0)], 4)
	piece.pipe(&"metal", 0.05, [Vector3(0.0, 1.8, 0.0), Vector3(0.0, 2.45, 0.0)], 6)
	return piece


## Gewölbter Gitterreflektor eines Suchradars mit Speisehorn.
static func radar_scoop(size: Vector2, paint := &"mark") -> MeshKit:
	var piece := BuildingSite.part()
	piece.tube(&"metal", 0.24, 0.9, Vector3(0.0, 0.3, 0.0), Vector3.UP, 0.18, 12)
	const COLUMNS := 9
	var rows: Array[PackedVector3Array] = []
	for r in 5:
		var row := PackedVector3Array()
		for c in COLUMNS:
			var at := Vector2(c / (COLUMNS - 1.0), r / 4.0) * 2.0 - Vector2.ONE
			var round_off := 1.0 - 0.28 * at.x * at.x
			row.append(Vector3(at.x * size.x / 2.0, 0.8 + size.y / 2.0 + at.y * size.y / 2.0 * round_off, at.x * at.x * size.x * 0.13 + at.y * at.y * size.y * 0.12 - at.y * 0.18))
		rows.append(row)
	for row in rows:
		piece.pipe(paint, 0.035, row, 5)
	for c in COLUMNS:
		var column := PackedVector3Array()
		for row in rows:
			column.append(row[c])
		piece.pipe(paint, 0.03, column, 5)
	for r in 9:
		var fine := PackedVector3Array()
		for c in COLUMNS:
			var share := r / 8.0 * 4.0
			fine.append(rows[mini(int(share), 3)][c].lerp(rows[mini(int(share), 3) + 1][c], share - mini(int(share), 3)))
		piece.pipe(paint, 0.018, fine, 4)
	piece.pipe(&"metal", 0.06, [Vector3(0.0, 0.7, 0.0), Vector3(0.0, 0.7, size.x * 0.34), Vector3(0.0, 1.0, size.x * 0.38)], 6)
	piece.box(&"red", Vector3(0.3, 0.24, 0.3), Vector3(0.0, 1.1, size.x * 0.36), Vector3(-0.4, 0.0, 0.0), 0.03)
	piece.box(&"metal", Vector3(0.7, 0.6, 0.7), Vector3(0.0, 0.85, -0.45), Vector3.ZERO, 0.04)
	return piece


## Verbindungsbau einer Kaserne mit Appellplatz, Fahne und Gepäck. Auf sein Dach passt das Lazarett.
static func barracks_yard(site: BuildingSite, wall := &"wall", national := false) -> void:
	var kit := site.kit
	var size := site.size
	var hall := Vector3(size.x - 13.8, 3.6, 4.2)
	var back := -size.y / 2.0 + hall.z / 2.0 + 1.6
	kit.box(wall, hall, Vector3(0.0, hall.y / 2.0, back), Vector3.ZERO, 0.05)
	flat_roof(kit, Vector3(0.0, hall.y, back), Vector2(hall.x, hall.z))
	kit.box(&"metal", Vector3(1.9, 2.4, 0.08), Vector3(0.0, 1.4, back + hall.z / 2.0 + 0.02), Vector3.ZERO, 0.02)
	kit.box(&"glass", Vector3(1.5, 0.7, 0.04), Vector3(0.0, 2.0, back + hall.z / 2.0 + 0.06), Vector3.ZERO, 0.005)
	kit.box(&"concrete", Vector3(2.8, 0.14, 1.4), Vector3(0.0, 2.9, back + hall.z / 2.0 + 0.6), Vector3.ZERO, 0.03)
	kit.box(&"tar", Vector3(hall.x, 0.06, size.y * 0.62), Vector3(0.0, 0.17, 1.6))
	site.flag(Vector3(-1.9, 0.0, back + 4.6), 8.6, Vector2(2.2, 1.3), national)
	for i in 5:
		kit.box(&"paint", Vector3(0.9, 0.42, 0.55), Vector3(2.0, 0.42 + (i % 2) * 0.44, back + 3.4 + floorf(i / 2.0) * 0.75), Vector3(0.0, i * 0.07, 0.0), 0.02)


## Vorfeld eines Flugplatzes mit zwei Landeplätzen, Windsack und Tankstelle.
static func apron(site: BuildingSite, ground := &"tar") -> void:
	var kit := site.kit
	var size := site.size
	kit.box(ground, Vector3(size.x - 0.8, 0.08, size.y - 0.8), Vector3(0.0, 0.17, 0.0), Vector3.ZERO, 0.02)
	for spot in PADS:
		var at := Vector3(spot.x, 0.23, spot.y)
		for i in 28:
			var turn := i * TAU / 28.0
			kit.box(&"mark", Vector3(0.26, 0.03, 1.0), at + Vector3(cos(turn), 0.0, sin(turn)) * 4.2, Vector3(0.0, -turn, 0.0), 0.002)
		for side: float in [-1.0, 1.0]:
			kit.box(&"mark", Vector3(0.42, 0.03, 3.0), at + Vector3(side * 1.05, 0.0, 0.0), Vector3.ZERO, 0.002)
		kit.box(&"mark", Vector3(1.8, 0.03, 0.42), at, Vector3.ZERO, 0.002)
		for i in 8:
			var turn := (i + 0.5) * TAU / 8.0
			kit.tube(&"stripe", 0.13, 0.12, at + Vector3(cos(turn), 0.05, sin(turn)) * 4.6, Vector3.UP, 0.1, 8)
			kit.ball(&"lamp", Vector3.ONE * 0.09, at + Vector3(cos(turn) * 4.6, 0.13, sin(turn) * 4.6), 6)
	windsock(site, Vector3(size.x * 0.46, 0.0, size.y * 0.44), 3.6)
	kit.tube(&"steel", 0.75, 3.0, Vector3(size.x * 0.08, 1.0, -size.y * 0.4), Vector3.RIGHT, -1.0, 16)
	barrels(kit, Vector3(size.x * 0.13, 0.0, -size.y * 0.3))


## Stellplätze eines Fliegerhorsts, seitlich und nach vorne von der Mitte aus wie `STANDS` in der
## Simulation. Gelandet wird von hinten über die Fläche, darum ist dazwischen alles niedrig.
const STANDS: Array[Vector2] = [Vector2(-11.1, -1.5), Vector2(-4.9, 2.5), Vector2(4.9, 2.5), Vector2(11.1, -1.5)]
## Mitte des Turms zwischen den inneren Bahnen. Unten ist nur für einen schmalen Schaft Platz.
const TOWER := Vector3(0.0, 0.0, -9.4)


## Fläche eines Fliegerhorsts: vier Bahnen mit Haltelinien, Lichtern und dem Gerät zum Beladen.
static func flight_line(site: BuildingSite, ground := &"tar") -> void:
	var kit := site.kit
	var size := site.size
	kit.box(ground, Vector3(size.x - 0.6, 0.08, size.y - 0.6), Vector3(0.0, 0.17, 0.0), Vector3.ZERO, 0.02)
	for i in STANDS.size():
		var stand := STANDS[i]
		# Leitlinie, daneben die Schwelle mit Balken, an der sie aufsetzen
		for step in 12:
			var z := -size.y / 2.0 + 1.4 + step * (size.y - 2.6) / 11.0
			if step % 2 == 0 or absf(z - stand.y) < 3.0:
				kit.box(&"stripe", Vector3(0.2, 0.03, 1.5), Vector3(stand.x, 0.222, z), Vector3.ZERO, 0.002)
		for bar in 6:
			kit.box(&"mark", Vector3(0.32, 0.03, 1.7), Vector3(stand.x + (bar - 2.5) * 0.7, 0.222, -size.y / 2.0 + 1.5), Vector3.ZERO, 0.002)
		# Halteplatz für das Bugrad und Reifenspuren
		kit.box(&"stripe", Vector3(2.2, 0.03, 0.2), Vector3(stand.x, 0.225, stand.y + 2.6), Vector3.ZERO, 0.002)
		for side: float in [-1.0, 1.0]:
			kit.box(&"rubber", Vector3(0.18, 0.02, size.y * 0.4), Vector3(stand.x + side * 0.85, 0.214, -size.y * 0.24), Vector3.ZERO, 0.001)
			for spot in 5:
				var z := -size.y / 2.0 + 0.8 + spot * (size.y - 1.6) / 4.0
				kit.tube(&"metal", 0.1, 0.1, Vector3(stand.x + side * 2.7, 0.24, z), Vector3.UP, 0.08, 8)
				kit.ball(&"lamp", Vector3(0.08, 0.07, 0.08), Vector3(stand.x + side * 2.7, 0.31, z), 6)
		# Nummer des Platzes als Reihe von Punkten in der Farbe des Spielers
		for dot in i + 1:
			kit.box(&"team", Vector3(0.42, 0.03, 0.42), Vector3(stand.x + (dot - i / 2.0) * 0.62, 0.224, size.y / 2.0 - 1.2), Vector3.ZERO, 0.002)
	# Bombenwagen und Tankkarren zwischen den Plätzen, so flach, dass die Flügel darüber passen
	for side: float in [-1.0, 1.0]:
		for cart in 2:
			var at := Vector3(side * 8.0, 0.2, -5.6 + cart * 13.4)
			kit.box(&"stripe", Vector3(0.9, 0.12, 2.3), at + Vector3.UP * 0.36, Vector3.ZERO, 0.02)
			for wheel in 4:
				kit.tube(&"rubber", 0.18, 0.12, at + Vector3(0.48 * (1.0 if wheel % 2 == 0 else -1.0), 0.18, 0.75 if wheel < 2 else -0.75), Vector3.RIGHT, -1.0, 10)
			for bomb in 2:
				var place := at + Vector3((bomb - 0.5) * 0.44, 0.56, 0.0)
				kit.tube(&"green", 0.15, 1.3, place, Vector3.BACK, -1.0, 12)
				kit.tube(&"green", 0.15, 0.4, place + Vector3.BACK * 0.84, Vector3.BACK, 0.03, 12)
				kit.box(&"metal", Vector3(0.34, 0.03, 0.26), place + Vector3.FORWARD * 0.74, Vector3(0.0, 0.0, 0.78), 0.003)
				kit.box(&"metal", Vector3(0.34, 0.03, 0.26), place + Vector3.FORWARD * 0.74, Vector3(0.0, 0.0, -0.78), 0.003)
	# Feuerlöscher und Schlauchtrommel vor dem Turm
	for item in 3:
		kit.tube(&"red", 0.16, 0.8, Vector3((item - 1) * 0.5, 0.6, TOWER.z + 2.2), Vector3.UP, 0.13, 10)
	kit.tube(&"steel", 0.5, 0.5, Vector3(0.0, 0.72, TOWER.z + 3.4), Vector3.RIGHT, -1.0, 16)
	kit.tube(&"rubber", 0.4, 0.4, Vector3(0.0, 0.72, TOWER.z + 3.4), Vector3.RIGHT, -1.0, 16)
	windsock(site, Vector3(0.0, 0.0, size.y / 2.0 - 0.8), 4.2)


static func windsock(site: BuildingSite, foot: Vector3, tall: float) -> void:
	site.kit.firm = true
	site.kit.tube(&"metal", 0.05, tall, foot + Vector3.UP * tall / 2.0, Vector3.UP, -1.0, 6)
	site.kit.firm = false
	var sock := BuildingSite.part()
	for i in 4:
		sock.tube(&"red" if i % 2 == 0 else &"white", 0.25 - i * 0.035, 0.42, Vector3(-0.25 - i * 0.4, -0.04 - i * 0.05, 0.0), Vector3(-1.0, -0.14, 0.0), 0.22 - i * 0.035, 10)
	site.sway(sock, foot + Vector3.UP * (tall - 0.15), 0.35, 6.0, Vector3.UP, &"built")


## Umspannanlage vor einem Kraftwerk: drei Transformatoren unter einem Portal mit Leitungen.
static func substation(kit: MeshKit) -> void:
	for i in 3:
		transformer(kit, Vector3((i - 1) * 4.6, 0.0, 6.0))
	kit.firm = true
	for x: float in [-7.6, 7.6]:
		for z: float in [7.0, 7.8]:
			kit.pipe(&"metal", 0.07, [Vector3(x, 0.0, z), Vector3(x, 6.8, 7.4)], 6)
	kit.box(&"metal", Vector3(15.8, 0.2, 0.2), Vector3(0.0, 6.7, 7.4))
	kit.firm = false
	for i in 7:
		kit.pipe(&"concrete", 0.07, [Vector3((i - 3) * 2.2, 6.6, 7.4), Vector3((i - 3) * 2.2, 6.0, 7.4)], 8)
		if i < 6:
			kit.pipe(&"dark", 0.02, [Vector3((i - 3) * 2.2, 6.0, 7.4), Vector3((i - 2.5) * 2.2, 5.7, 7.4), Vector3((i - 2) * 2.2, 6.0, 7.4)], 4)


## Einfriedung in der Bauweise der Nation: Drahtkörbe, Leitwand mit Gitter, Mauer mit Sockel,
## Betonblöcke oder Sandsäcke.
static func wall_run(site: BuildingSite, from: Vector3, to: Vector3) -> void:
	var kit := site.kit
	var way := to - from
	var count := maxi(int(way.length() / 2.2), 1)
	var wide := way.length() / count
	var turn := Vector3(0.0, -atan2(way.z, way.x), 0.0)
	match site.faction:
		0:
			barrier(kit, from, to)
		1:
			for i in count:
				var at := from.lerp(to, (i + 0.5) / count)
				kit.box(&"concrete", Vector3(wide - 0.06, 0.36, 0.7), at + Vector3.UP * 0.32, turn, 0.06)
				kit.box(&"concrete", Vector3(wide - 0.06, 0.7, 0.26), at + Vector3.UP * 0.8, turn, 0.06)
				for y: float in [1.35, 1.7]:
					kit.box(&"steel", Vector3(wide, 0.05, 0.05), at + Vector3.UP * y, turn, 0.01)
				kit.tube(&"steel", 0.05, 0.9, at + Vector3.UP * 1.35, Vector3.UP, -1.0, 6)
		2:
			for i in count:
				var at := from.lerp(to, (i + 0.5) / count)
				kit.box(&"stone", Vector3(wide, 0.5, 0.75), at + Vector3.UP * 0.35, turn, 0.05)
				kit.box(&"plaster", Vector3(wide, 0.85, 0.5), at + Vector3.UP * 0.95, turn, 0.03)
				kit.box(&"glaze", Vector3(wide, 0.16, 0.8), at + Vector3.UP * 1.44, turn, 0.06)
		3:
			for row in 2:
				for i in count - row:
					var at := from.lerp(to, (i + 0.5 + row * 0.5) / count)
					kit.box(&"concrete", Vector3(wide - 0.08, 0.62, 0.66), at + Vector3.UP * (0.45 + row * 0.64), turn + Vector3(0.0, 0.03 * (i % 3 - 1), 0.0), 0.05)
		_:
			sandbags(kit, from + Vector3.UP * 0.12, to + Vector3.UP * 0.12, 5)
			for i in count + 1:
				kit.tube(&"wood", 0.1, 1.5, from.lerp(to, i / float(count)) + Vector3.UP * 0.8, Vector3.UP, -1.0, 7)
