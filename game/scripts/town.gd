# SPDX-License-Identifier: GPL-3.0-or-later
class_name Town
extends Node3D
## Ortschaften und Gleise der Karte. Wo Häuser stehen, was sie aushalten und wer darin sitzt, sagt die
## Simulation. Löcher, Ruß und Feuer gibt es allein in der Darstellung.

## Zeichen der Karte und was dort steht
const LANDMARKS: Dictionary[String, String] = {"R": "town_hall", "T": "petrol_station"}
## So viele Zellen weit laufen Gleise über den Kartenrand hinaus.
const BEYOND := 40
## Auf der Uhr ist es zu Beginn fünf vor zwölf.
const START_TIME := 11.0 * 60.0 + 55.0
const PRICES := "SUPER\n1,8%d⁹\nDIESEL\n1,7%d⁹"

var effects: Effects
## In der Reihenfolge der Simulation
var houses: Array[House] = []
## Freie Stellen in den Gärten
var gardens: Array[Vector2] = []
## Stellen für abgestellte Waggons mit ihrer Richtung, der Reihe nach entlang der Gleise
var sidings: Array[Transform3D] = []
## Je Bahnhof die Strecke, auf der sein Zug kommt: `from` ist ihr Anfang jenseits der Karte, `way` die
## Richtung, `station` der Weg bis vor den Bahnhof und `open`, bis wohin die Gleise liegen, in Metern.
var lines: Array[Dictionary] = []
## Zellen dieser Strecken
var served: Dictionary[Vector2i, bool] = {}
## Stellplätze auf den Parkplätzen, vorne ist +x.
var bays: Array[Transform3D] = []
## Stellplätze für Container, wo `look.yard` sie verlangt, vorne ist +x.
var stacks: Array[Transform3D] = []

var _field: Battlefield
var _rows: PackedStringArray
var _random := RandomNumberGenerator.new()
var _now := 0.0
var _cells: Dictionary[Vector2i, House] = {}
var _rails: Array[MultiMesh] = []
## Zu jedem Stück in `_rails` seine Zelle und Richtung
var _ties: Array[Array] = []
var _later: Array[Dictionary] = []


## `lots` sind die Grundstücke aus `RtsSimulation.lots`.
func _init(field: Battlefield, rows: PackedStringArray, lots: Array[Dictionary], chance: int) -> void:
	name = "Ortschaft"
	_field = field
	_rows = rows
	_random.seed = chance
	var used: Dictionary[Vector2i, bool] = {}
	for lot in lots:
		var form: String = LANDMARKS.get(lot.symbol, "")
		if not form:
			var style: Dictionary = HouseFactory.STYLES[field.look.houses]
			var forms: Array = style.forms if lot.symbol == "h" else [style.block]
			form = forms[_random.randi() % forms.size()]
		_settle(form, lot.cells, rows, used)
	for y in rows.size():
		for x in rows[y].length():
			var cell := Vector2i(x, y)
			var symbol := rows[y][x]
			if used.has(cell):
				continue
			if symbol == "P":
				var area := _whole(rows, cell)
				for i in area.get_area():
					used[area.position + Vector2i(i % area.size.x, i / area.size.x)] = true
				var ground := Rect2(Vector2(area.position) * Battlefield.CELL, Vector2(area.size) * Battlefield.CELL)
				if field.look.get("yard", "") == "container":
					_mark_stacks(ground)
				else:
					_mark_bays(ground)
			elif symbol in ["h", "H"]:
				gardens.append((Vector2(cell) + Vector2(_random.randf(), _random.randf())) * Battlefield.CELL)
	for y in rows.size():
		for x in rows[y].length():
			if rows[y][x] == "B":
				_connect(rows, Vector2i(x, y))
	_add_rails(rows)


## Das Rechteck aus gleichen Zeichen, das bei `cell` beginnt.
static func _whole(rows: PackedStringArray, cell: Vector2i) -> Rect2i:
	var extent := Vector2i.ONE
	while _is(rows, cell + Vector2i(extent.x, 0), rows[cell.y][cell.x]):
		extent.x += 1
	while _is(rows, cell + Vector2i(0, extent.y), rows[cell.y][cell.x]):
		extent.y += 1
	return Rect2i(cell, extent)


static func _is(rows: PackedStringArray, cell: Vector2i, symbol: String) -> bool:
	return cell.y >= 0 and cell.y < rows.size() and cell.x >= 0 and cell.x < rows[0].length() and rows[cell.y][cell.x] == symbol


func _settle(form: String, lot: Rect2i, rows: PackedStringArray, used: Dictionary[Vector2i, bool]) -> void:
	var is_landmark := form in LANDMARKS.values()
	var turn := _street(lot, rows, is_landmark)
	var extent := Vector2(lot.size) * Battlefield.CELL
	var centre := Vector2(lot.position) * Battlefield.CELL + extent / 2.0
	var size := extent if absf(sin(turn)) < 0.5 else Vector2(extent.y, extent.x)
	var house := House.new(form, _field.look.houses, size if is_landmark else Vector2.ZERO, _random)
	if not is_landmark:
		var spare := (extent - (house.model.size as Vector2).max(Vector2.ONE * 9.0)).max(Vector2.ZERO) * 0.3
		centre += Vector2(_random.randf_range(-1.0, 1.0), _random.randf_range(-1.0, 1.0)) * spare
		turn += _random.randf_range(-0.05, 0.05)
		for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			gardens.append(Vector2(lot.position) * Battlefield.CELL + extent / 2.0 + corner * (extent / 2.0 - Vector2.ONE * 0.7))
	house.position = _field.prepare(centre, house.model.size if not is_landmark else extent)
	house.rotation.y = turn
	if house.prices:
		house.prices.text = PRICES % [_random.randi_range(2, 8), _random.randi_range(1, 7)]
	house.set_clock(START_TIME)
	add_child(house)
	houses.append(house)
	for y in range(lot.position.y, lot.end.y):
		for x in range(lot.position.x, lot.end.x):
			used[Vector2i(x, y)] = true
			_cells[Vector2i(x, y)] = house


## Drehung eines zivilen Gebäudes, damit es zur nächsten Straße zeigt
func front_of(centre: Vector2, size: Vector2) -> float:
	var cells := Rect2i(((centre - size / 2.0) / Battlefield.CELL).round(), (size / Battlefield.CELL).round())
	return _street(cells, _rows, true)


## Drehung zur nächsten Straße. Wahrzeichen zeigen immer mit einer langen Seite dorthin.
func _street(lot: Rect2i, rows: PackedStringArray, along: bool) -> float:
	var middle := lot.position + lot.size / 2
	var best := 0.0
	var nearest := 100
	for side: Array in [[Vector2i.DOWN, 0.0], [Vector2i.RIGHT, PI / 2.0], [Vector2i.UP, PI], [Vector2i.LEFT, -PI / 2.0]]:
		var way: Vector2i = side[0]
		if along and (way.x != 0) != (lot.size.x < lot.size.y):
			continue
		var reach := (lot.size.x if way.x else lot.size.y) / 2
		for i in range(1, 9):
			if _is(rows, middle + way * (reach + i), "=") and i < nearest:
				nearest = i
				best = side[1]
	return best


## Teilt einen Parkplatz in Reihen aus Stellplätzen und zieht die Linien dazwischen.
func _mark_bays(area: Rect2) -> void:
	const BAY := Vector2(2.9, 5.2)
	const AISLE := 4.4
	var lines: Array[Transform3D] = []
	var count := int((area.size.x - 2.0) / BAY.x)
	var lanes := maxi(int((area.size.y + AISLE) / (BAY.y + AISLE)), 1)
	var gap := (area.size.y - lanes * BAY.y) / maxf(lanes - 1.0, 1.0)
	for lane in lanes:
		var y := area.position.y + BAY.y / 2.0 + lane * (BAY.y + gap)
		for i in count + 1:
			var x := area.get_center().x + (i - count / 2.0) * BAY.x
			lines.append(Transform3D(Basis.IDENTITY, _field.ground(x, y) + Vector3.UP * 0.02))
			if i < count:
				bays.append(Transform3D(Basis(Vector3.UP, PI / 2.0), _field.ground(x + BAY.x / 2.0, y)))
	_lay(lines, _line(Vector2(0.12, BAY.y)))


## Blöcke aus je drei Reihen Containern. Dazwischen und ringsum bleibt Platz zum Fahren.
func _mark_stacks(area: Rect2) -> void:
	const BOX := Vector2(6.9, 2.75)
	const LANE := 7.0
	const EDGE := 4.5
	var is_wide := area.size.x >= area.size.y
	var extent := (area.size if is_wide else Vector2(area.size.y, area.size.x)) - Vector2.ONE * EDGE * 2.0
	var columns := int(extent.x / BOX.x)
	for block in int((extent.y + LANE) / (BOX.y * 3.0 + LANE)) + 1:
		for row in 3:
			var y := block * (BOX.y * 3.0 + LANE) + (row + 0.5) * BOX.y
			if y + BOX.y / 2.0 > extent.y:
				return
			for i in columns:
				if columns > 5 and i % 5 == 4:
					continue
				var at := Vector2(EDGE + (i + 0.5) * extent.x / columns, EDGE + y)
				var spot := area.position + (at if is_wide else Vector2(at.y, at.x))
				stacks.append(Transform3D(Basis(Vector3.UP, 0.0 if is_wide else PI / 2.0), _field.ground(spot.x, spot.y)))


static func _line(size: Vector2) -> Mesh:
	var line := BoxMesh.new()
	line.size = Vector3(size.x, 0.05, size.y)
	var paint := StandardMaterial3D.new()
	paint.albedo_color = Color(0.66, 0.66, 0.63)
	paint.roughness = 0.9
	line.material = paint
	return line


func _lay(places: Array[Transform3D], mesh: Mesh) -> MultiMesh:
	var pieces := MultiMesh.new()
	pieces.transform_format = MultiMesh.TRANSFORM_3D
	pieces.mesh = mesh
	pieces.instance_count = places.size()
	for i in places.size():
		pieces.set_instance_transform(i, places[i])
	var view := MultiMeshInstance3D.new()
	view.multimesh = pieces
	add_child(view)
	return pieces


# Gleise

## Sucht zum Bahnhof bei `cell` das nächste Gleis, das zum Kartenrand führt. Auf dessen
## Zellen, `served`, steht nichts herum.
func _connect(rows: PackedStringArray, cell: Vector2i) -> void:
	var map := Rect2i(0, 0, rows[0].length(), rows.size())
	for distance in range(1, 8):
		for side: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var beside := cell + side * distance
			var way := Vector2i(absi(side.y), absi(side.x))
			if not _is(rows, beside, "g") or _run(rows, beside, way) < 3:
				continue
			for out: Vector2i in [way, -way]:
				var edge := _end(rows, beside, out)
				if map.has_point(edge + out):
					continue
				var buffer := _end(rows, beside, -out)
				var middle := func(at: Vector2i) -> Vector2: return (Vector2(at) + Vector2.ONE / 2.0) * Battlefield.CELL
				var from: Vector2 = middle.call(edge + out * BEYOND)
				lines.append({from = from, way = Vector2(-out), station = from.distance_to(middle.call(beside)), open = from.distance_to(middle.call(buffer))})
				for i in absi((edge - buffer).x + (edge - buffer).y) + 1:
					served[buffer + out * i] = true
				return


## Letzte Zelle des Gleises in dieser Richtung
func _end(rows: PackedStringArray, cell: Vector2i, way: Vector2i) -> Vector2i:
	var last := cell
	while _rail_beside(rows, cell, way):
		cell += way
		if _is(rows, cell, "g"):
			last = cell
	return last


## Strecke des Bahnhofs bei `at`, leer wenn dort kein Zug fährt
func line_to(at: Vector2) -> Dictionary:
	for line in lines:
		if ((line.from as Vector2) + (line.way as Vector2) * (line.station as float)).distance_to(at) < 40.0:
			return line
	return {}


## Verläuft hier die Strecke eines Zugs?
func is_on_line(at: Vector2, spare := 0.0) -> bool:
	return lines.any(func(line: Dictionary) -> bool:
		var off := at - (line.from as Vector2)
		return absf(off.cross(line.way)) < 7.0 + spare and off.dot(line.way) < line.open)


func _add_rails(rows: PackedStringArray) -> void:
	var map := Rect2i(0, 0, rows[0].length(), rows.size())
	# Je Stück Zelle und Richtung
	var track: Array[Array] = []
	var crossing: Array[Array] = []
	var buffers: Array[Array] = []
	for y in rows.size():
		for x in rows[y].length():
			var cell := Vector2i(x, y)
			for way: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN]:
				# Zwei Gleise nebeneinander sind keins quer dazu.
				if _run(rows, cell, way) < _run(rows, cell, Vector2i(way.y, way.x)):
					continue
				var before := _rail_beside(rows, cell, -way)
				var after := _rail_beside(rows, cell, way)
				if rows[y][x] == "g" and (before or after):
					track.append([cell, way])
					for end: Array in [[before, -way], [after, way]]:
						var out: Vector2i = end[1]
						if end[0]:
							continue
						if map.has_point(cell + out):
							buffers.append([cell, out])
						else:
							for i in BEYOND:
								track.append([cell + out * (i + 1), way])
					if before and after and not served.has(cell) and _is(rows, cell + way * 2, "g") and _is(rows, cell - way * 2, "g"):
						sidings.append(_piece(cell, way))
				elif rows[y][x] == "=" and before and after:
					track.append([cell, way])
					crossing.append([cell, way])
	for part: Array in [[track, _track()], [crossing, _planks()], [buffers, _buffer()]]:
		if (part[0] as Array).is_empty():
			continue
		var places: Array[Transform3D] = []
		for tie: Array in part[0]:
			places.append(_piece(tie[0], tie[1]))
		_rails.append(_lay(places, part[1]))
		_ties.append(part[0])


## Zahl der Zellen mit Gleisen in dieser Richtung und der entgegengesetzten
func _run(rows: PackedStringArray, cell: Vector2i, way: Vector2i) -> int:
	var count := 0
	for side: int in [-1, 1]:
		var at := cell
		while _rail_beside(rows, at, way * side) and count < 12:
			at += way * side
			count += 1
	return count


## Geht es in dieser Richtung mit Gleisen weiter, notfalls jenseits einer Straße?
func _rail_beside(rows: PackedStringArray, cell: Vector2i, way: Vector2i) -> bool:
	for i in range(1, 5):
		if _is(rows, cell + way * i, "g"):
			return true
		if not _is(rows, cell + way * i, "="):
			return false
	return false


## Ein Stück Gleis auf dem Gelände, vorne ist +x.
func _piece(cell: Vector2i, way: Vector2i) -> Transform3D:
	var middle := (Vector2(cell) + Vector2.ONE * 0.5) * Battlefield.CELL
	var half := Vector2(way) * Battlefield.CELL / 2.0
	var from := _field.ground(middle.x - half.x, middle.y - half.y)
	var to := _field.ground(middle.x + half.x, middle.y + half.y)
	var ahead := (to - from).normalized()
	var aside := ahead.cross(Vector3.UP).normalized()
	return Transform3D(Basis(ahead, aside.cross(ahead), aside), (from + to) / 2.0)


static func _track() -> ArrayMesh:
	var kit := MeshKit.new()
	var length := Battlefield.CELL + 0.05
	kit.side_profile(&"ballast", [Vector2(-length / 2.0, -0.6), Vector2(length / 2.0, -0.6), Vector2(length / 2.0, 0.16), Vector2(-length / 2.0, 0.16)], 3.3, 0.0, 0.2)
	for i in 6:
		kit.box(&"wood", Vector3(0.24, 0.16, 2.5), Vector3((i - 2.5) * length / 6.0, 0.19, 0.0), Vector3.ZERO, 0.02)
	for side: float in [-0.75, 0.75]:
		kit.box(&"steel", Vector3(length, 0.16, 0.08), Vector3(0.0, 0.34, side), Vector3.ZERO, 0.01)
	return kit.finish(_rail_materials())


## Bohlen, damit Fahrzeuge über die Schienen kommen
static func _planks() -> ArrayMesh:
	var kit := MeshKit.new()
	for i in 5:
		kit.box(&"wood", Vector3(Battlefield.CELL, 0.12, 0.24), Vector3(0.0, 0.36, (i - 2) * 0.27), Vector3.ZERO, 0.01)
	for side: float in [-1.0, 1.0]:
		kit.box(&"wood", Vector3(Battlefield.CELL, 0.12, 0.6), Vector3(0.0, 0.34, side * 1.15), Vector3(side * 0.12, 0.0, 0.0), 0.01)
	return kit.finish(_rail_materials())


static func _buffer() -> ArrayMesh:
	var kit := MeshKit.new()
	for side: float in [-0.75, 0.75]:
		kit.pipe(&"red", 0.09, [Vector3(0.2, 0.4, side), Vector3(1.4, 1.3, side)], 6)
		kit.pipe(&"red", 0.09, [Vector3(1.5, 0.3, side), Vector3(1.4, 1.3, side)], 6)
		kit.tube(&"steel", 0.2, 0.3, Vector3(1.15, 1.25, side), Vector3.RIGHT, -1.0, 10)
	kit.box(&"white", Vector3(0.16, 0.4, 2.3), Vector3(1.4, 1.3, 0.0), Vector3.ZERO, 0.02)
	return kit.finish(_rail_materials())


static func _rail_materials() -> Dictionary[StringName, Material]:
	var materials := StructureFactory.materials(Color(0.45, 0.43, 0.36))
	materials[&"ballast"] = Landscapes.surface("gravel", Color(0.72, 0.68, 0.62), 2.2)
	return materials


## Wo gebaut wird, kommen die Schienen weg.
func clear(centre: Vector2, extent: Vector2) -> void:
	var area := Rect2(centre - extent / 2.0, extent)
	for pieces in _rails:
		for i in pieces.instance_count:
			var place := pieces.get_instance_transform(i)
			if area.has_point(Vector2(place.origin.x, place.origin.z)):
				pieces.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), place.origin + Vector3.DOWN * 5.0))
	for line in lines:
		var start: Vector2 = line.from
		if area.intersects(Rect2(start, Vector2.ZERO).expand(start + (line.way as Vector2) * (line.open as float))):
			# Bis kurz vor die Lücke kommt der Zug noch.
			line.open = minf(line.open, maxf((area.get_center() - start).dot(line.way) - absf(area.size.dot(line.way)) / 2.0 - 2.0, 0.0))


## Legt die Schienen neu auf den Boden, der sich um einen Bauplatz herum gesenkt oder gehoben hat.
func settle(centre: Vector2, extent: Vector2) -> void:
	var area := Rect2(centre - extent / 2.0, extent).grow(Terrain.SLOPE + 4.0)
	for i in _rails.size():
		for j in _ties[i].size():
			var tie: Array = _ties[i][j]
			if area.has_point((Vector2(tie[0] as Vector2i) + Vector2.ONE / 2.0) * Battlefield.CELL) and _rails[i].get_instance_transform(j).basis.x.length() > 0.5:
				_rails[i].set_instance_transform(j, _piece(tie[0], tie[1]))


# Was den Häusern geschieht

func _cell(at: Vector3) -> Vector2i:
	return Vector2i(floori(at.x / Battlefield.CELL), floori(at.z / Battlefield.CELL))


func _near(at: Vector3, radius: float) -> Array[House]:
	var found: Array[House] = []
	var reach := ceili(radius / Battlefield.CELL)
	var middle := _cell(at)
	for y in range(-reach, reach + 1):
		for x in range(-reach, reach + 1):
			var house: House = _cells.get(middle + Vector2i(x, y))
			if house and house not in found:
				found.append(house)
	return found


## Schiebt einen Punkt vor die nächste Hauswand, damit niemand in der Mauer steht.
func outside(at: Vector2) -> Vector2:
	const GAP := 0.6
	var house: House = _cells.get(Vector2i(at / Battlefield.CELL))
	if not house or house.is_fallen:
		return at
	var spot := house.to_local(Vector3(at.x, house.position.y, at.y))
	var half: Vector2 = house.model.size / 2.0 + Vector2.ONE * GAP
	var left := half - Vector2(absf(spot.x), absf(spot.z))
	if left.x <= 0.0 or left.y <= 0.0:
		return at
	if left.x < left.y:
		spot.x = half.x * (1.0 if spot.x >= 0.0 else -1.0)
	else:
		spot.z = half.y * (1.0 if spot.z >= 0.0 else -1.0)
	var moved := house.to_global(spot)
	return Vector2(moved.x, moved.z)


## Das Haus an dieser Stelle, `null` wenn dort keines mehr steht
func house_at(at: Vector3) -> House:
	var house: House = _cells.get(_cell(at))
	return house if house and not house.is_fallen else null


## Übernimmt, was die Simulation von den Häusern weiß: je Haus vier Zahlen wie in `RtsSimulation.houses`.
## Mit `is_start` steht der Schutt schon länger da.
func apply(states: PackedInt32Array, types: Array[Dictionary], is_start: bool) -> void:
	for i in houses.size():
		var house := houses[i]
		house.id = states[i * 4]
		if house.kind != states[i * 4 + 1]:
			house.kind = states[i * 4 + 1]
			house.type = types[house.kind]
		if house.player != states[i * 4 + 2]:
			house.fly_flag(states[i * 4 + 2])
		var health := states[i * 4 + 3] / 1000.0
		if health < house.health:
			_weaken(house, health, is_start)


## Explosion bei `at`, die bis `radius` reicht. Sie reißt Löcher.
func blast(at: Vector3, radius: float) -> void:
	var reach := radius * 0.8 + 1.0
	for house in _near(at, reach):
		var gap := house.distance_to(at)
		if gap >= reach or house.is_fallen:
			continue
		var hole := house.breakage.hole_from(house.to_local(at), gap < 0.5)
		if hole.w > 0.0 and house.breakage.holes.size() < Breakage.HOLES and radius / 4.6 * (1.0 - 0.7 * gap / reach) > 0.25:
			house.breakage.open(hole)
		_startle(house)


## Ein Fahrzeug fährt durch den Punkt `at`: über die Trümmer, mit Ketten auch durch die Wand.
func cross(at: Vector3, tracked: bool) -> void:
	var house: House = _cells.get(_cell(at))
	if not house or not house.covers(at) or not house.is_fallen and not (tracked and house.type.get("thin", true)):
		return
	if not house.breakage.break_through(house.to_local(at)):
		return
	effects.crumble(at)
	if not house.is_fallen:
		effects.splatter(at + Vector3.UP * 1.6, Color(0.5, 0.3, 0.22), 26, 7.0, 0.26)
		effects.sounds.play("crush", at)
		_startle(house)


## Je schlechter es um ein Haus steht, desto rußiger wird es. Zuletzt brennt es und stürzt ein.
func _weaken(house: House, health: float, is_start: bool) -> void:
	house.health = health
	house.breakage.blacken((1.0 - health) * 0.62)
	if health < 0.45 and not house.is_burning and not is_start:
		house.is_burning = true
		var wounds := house.breakage.wounds()
		var spot: Vector3 = wounds.pick_random() if wounds else house.position + Vector3.UP * 2.0
		house.fire.global_position = spot
		effects.burn(house.fire, Vector3.ZERO, 1.7, randf_range(18.0, 30.0), 25.0)
	if health <= 0.0 and not house.is_fallen:
		if is_start:
			house.fall()
		else:
			_fell(house)


## Uhr, Glocke und Preistafel nehmen Treffer persönlich.
func _startle(house: House) -> void:
	if house.hands and house.spinning <= _now:
		house.spinning = _now + randf_range(3.0, 5.0)
	if house.form == "town_hall":
		for i in 3:
			_soon(0.1 + i * 0.85, effects.sounds.play.bind("bell", house.position + Vector3.UP * 12.0))
	if house.prices:
		for i in 14:
			var share := i / 13.0
			_soon(share * 1.6, func() -> void:
				var price := lerpf(1.8, 9.9, share * share)
				house.prices.text = ("SUPER\n%.2f⁹\nDIESEL\n%.2f⁹" % [price, price - 0.01]).replace(".", ","))


func _fell(house: House) -> void:
	house.fall()
	effects.tumble(house, house.model.size)
	if house.form == "petrol_station":
		for i in house.model.pumps.size():
			var pump: Vector3 = house.to_global(house.model.pumps[i])
			_soon(0.15 + i * 0.35, func() -> void:
				effects.explosion(pump, "fuel")
				effects.burn(house, house.to_local(pump), 2.6, randf_range(25.0, 40.0), 20.0))


func _soon(seconds: float, run: Callable) -> void:
	_later.append({at = _now + seconds, run = run})


## Lässt die Zeit vergehen, gerufen von `Effects.advance`.
func advance(delta: float) -> void:
	_now += delta
	var due := _later.filter(func(entry: Dictionary) -> bool: return entry.at <= _now)
	_later = _later.filter(func(entry: Dictionary) -> bool: return entry.at > _now)
	for entry in due:
		entry.run.call()
	for house in houses:
		if house.hands and not house.is_fallen:
			if _now < house.spinning:
				house.hands[0].rotation.z += delta * 9.0
				house.hands[1].rotation.z -= delta * 23.0
			elif house.spinning == 0.0:
				house.set_clock(START_TIME + _now / 60.0)
