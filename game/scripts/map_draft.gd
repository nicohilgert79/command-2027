# SPDX-License-Identifier: GPL-3.0-or-later
class_name MapDraft
extends RefCounted
## Eine Karte in Arbeit: Boden je Zelle und darüber Objekte mit ihrer Fläche. Objekte schützen ihren Platz,
## deshalb lässt sich nichts so malen, dass später ein Lager im Wasser stünde.

## Der Boden hat sich auf diesen Zellen geändert. Eine leere Liste heißt: alles ist neu.
signal repainted(cells: Array[Vector2i])
## Name, Landschaft, Beschreibung oder Größe sind andere.
signal renamed

enum Mirror { NONE, LEFT_RIGHT, TOP_BOTTOM, TURN, FOUR, TURN_FOUR, EIGHT }

const MIRROR_NAMES: Array[String] = ["Gar nicht", "Links – rechts", "Oben – unten", "Gedreht (180°)", "In vier Teile", "Vierfach gedreht", "In acht Teile"]
const GROUND := ".~#f^:=Pg"
## Darauf kann nichts stehen, und niemand kommt hindurch.
const OBSTACLES := "~#"
const HOUSES := "hHRT"
## So viele Zellen ringsum bleiben frei von Hindernissen, wie `CLEARANCE` in der Simulation.
const CLEARANCE := 3
const SMALLEST := 48
const LARGEST := 256
const MOST_STARTS := 8
const MOST_STEPS := 80
## `%` ist ein Lager, das hochkant steht. Im Entwurf heißt es wie jedes andere `$`.
const DEFAULT_SIZES: Dictionary[String, Vector2i] = {"$": Vector2i(5, 3), "%": Vector2i(3, 5), "o": Vector2i(5, 5), "h": Vector2i(3, 3), "H": Vector2i(3, 3), "R": Vector2i(7, 6), "T": Vector2i(7, 6)}

var size := Vector2i(104, 72)
var title := "Neue Karte"
var landscape := "temperate"
var text := ""
## Pfad der eigenen Kartendatei, leer, solange nichts gespeichert ist
var file := ""
var mirror := Mirror.TURN
## Fläche je Zeichen. Zivile Gebäude und die Zentrale ergänzt der Editor aus den Spieldaten.
var sizes: Dictionary[String, Vector2i] = DEFAULT_SIZES.duplicate()
## `symbol` und `area` in Zellen. Startplätze haben das Zeichen `1`, ihre Nummer folgt aus der Reihenfolge.
var objects: Array[Dictionary] = []

var _ground := PackedByteArray()
## Je Zelle: 0 frei, 1 darf kein Hindernis tragen, 2 gehört zu einem Objekt
var _guard := PackedByteArray()
var _past: Array[Dictionary] = []
var _future: Array[Dictionary] = []


func _init() -> void:
	clear(size)


## Leere Karte
func clear(extent: Vector2i) -> void:
	size = extent.clampi(SMALLEST, LARGEST)
	_ground.resize(size.x * size.y)
	_ground.fill(".".unicode_at(0))
	objects.clear()
	_refresh()


## Liest eine Kartendatei. Passt etwas nicht, bleibt alles, wie es war. Von Häuserblocks, die nicht in Grundstücke
## aufgehen, wird der Rest zu Boden.
func read(map: String) -> bool:
	if not Landscapes.is_sound(map):
		return false
	var rows := Landscapes.rows(map)
	var notes := Landscapes.about(map)
	title = notes.name
	landscape = notes.landscape
	text = notes.text
	size = Vector2i(rows[0].length(), rows.size())
	_ground.resize(size.x * size.y)
	objects.clear()
	var starts: Dictionary[String, Dictionary] = {}
	for y in size.y:
		for x in size.x:
			var symbol := rows[y][x]
			_ground[y * size.x + x] = (symbol if symbol in GROUND else ".").unicode_at(0)
			if symbol.is_valid_int():
				starts[symbol] = {symbol = "1", area = area_at("1", Vector2i(x, y))}
			elif symbol not in GROUND and symbol not in HOUSES:
				objects.append({symbol = "$" if symbol == "%" else symbol, area = area_at(symbol, Vector2i(x, y))})
	for lot in RtsSimulation.lots(map):
		objects.append({symbol = lot.symbol, area = lot.cells})
	var numbers := starts.keys()
	numbers.sort()
	for number: String in numbers:
		objects.append(starts[number])
	_refresh()
	return true


## Inhalt der Kartendatei
func write() -> String:
	var cells := _ground.duplicate()
	var number := 0
	for object in objects:
		var symbol: String = object.symbol
		var area: Rect2i = object.area
		if symbol in HOUSES:
			for cell in cells_of(area):
				cells[cell.y * size.x + cell.x] = symbol.unicode_at(0)
			continue
		if symbol == "1":
			number += 1
			symbol = str(number)
		elif symbol == "$" and area.size.y > area.size.x:
			symbol = "%"
		var at := centre_of(area)
		cells[at.y * size.x + at.x] = symbol.unicode_at(0)
	var lines := PackedStringArray(["!name " + title.strip_edges(), "!landscape " + landscape])
	if text.strip_edges():
		lines.append("!text " + " ".join(text.split("\n", false)).strip_edges())
	for y in size.y:
		lines.append(cells.slice(y * size.x, (y + 1) * size.x).get_string_from_ascii())
	return "\n".join(lines) + "\n"


func symbol_at(cell: Vector2i) -> String:
	return char(_ground[cell.y * size.x + cell.x])


func has(cell: Vector2i) -> bool:
	return Rect2i(Vector2i.ZERO, size).has_point(cell)


## Fläche eines Objekts, dessen Zeichen auf dieser Zelle steht. So rechnet auch die Simulation.
func area_at(symbol: String, cell: Vector2i) -> Rect2i:
	var extent: Vector2i = sizes.get(symbol, Vector2i.ONE)
	return Rect2i(cell - (extent - Vector2i.ONE) / 2, extent)


static func centre_of(area: Rect2i) -> Vector2i:
	return area.position + (area.size - Vector2i.ONE) / 2


static func cells_of(area: Rect2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			cells.append(Vector2i(x, y))
	return cells


## Index des Objekts auf dieser Zelle, sonst -1
func object_at(cell: Vector2i) -> int:
	return objects.find_custom(func(object: Dictionary) -> bool: return object.area.has_point(cell))


func count(symbol: String) -> int:
	return objects.filter(func(object: Dictionary) -> bool: return object.symbol == symbol).size()


## Nummer eines Startplatzes, ab 1
func number_of(index: int) -> int:
	return objects.slice(0, index + 1).filter(func(object: Dictionary) -> bool: return object.symbol == "1").size()


## Geht die Spiegelung bei dieser Größe? Vierteldrehungen brauchen ein Quadrat.
func allows(wanted: Mirror) -> bool:
	return size.x == size.y or wanted not in [Mirror.TURN_FOUR, Mirror.EIGHT]


## Die Fläche selbst und alle ihre Spiegelbilder. Von den Objekten drehen sich nur Lager mit.
func images(area: Rect2i, symbol := "") -> Array[Rect2i]:
	var across := func(r: Rect2i) -> Rect2i: return Rect2i(size.x - r.end.x, r.position.y, r.size.x, r.size.y)
	var down := func(r: Rect2i) -> Rect2i: return Rect2i(r.position.x, size.y - r.end.y, r.size.x, r.size.y)
	var quarter := func(r: Rect2i) -> Rect2i:
		# Doppelt gerechnet, damit auch die Mitte zwischen zwei Zellen genau stimmt
		var middle := r.position * 2 + r.size
		var extent := Vector2i(r.size.y, r.size.x) if symbol == "$" else r.size
		return Rect2i((Vector2i(size.y * 2 - middle.y, middle.x) - extent) / 2, extent)
	var found: Array[Rect2i] = [area]
	match mirror if allows(mirror) else Mirror.TURN:
		Mirror.LEFT_RIGHT:
			found.append(across.call(area))
		Mirror.TOP_BOTTOM:
			found.append(down.call(area))
		Mirror.TURN:
			found.append(down.call(across.call(area)))
		Mirror.FOUR:
			found.append_array([down.call(across.call(area)), across.call(area), down.call(area)])
		Mirror.TURN_FOUR, Mirror.EIGHT:
			for i in 3:
				found.append(quarter.call(found[-1]))
			if mirror == Mirror.EIGHT:
				for image: Rect2i in found.duplicate():
					found.append(across.call(image))
	var unique: Array[Rect2i] = []
	for image in found:
		if image not in unique:
			unique.append(image)
	return unique


## Malt Boden auf diese Zellen und ihre Spiegelbilder. Was unter Objekten liegt, bleibt.
func paint(cells: Array[Vector2i], symbol: String) -> void:
	var value := symbol.unicode_at(0)
	var most := 0 if symbol in OBSTACLES else 1
	var changed: Array[Vector2i] = []
	for cell in cells:
		for image in images(Rect2i(cell, Vector2i.ONE)):
			var at := image.position
			if not has(at):
				continue
			var index := at.y * size.x + at.x
			if _guard[index] <= most and _ground[index] != value:
				_ground[index] = value
				changed.append(at)
	if changed:
		repainted.emit(changed)


## Zusammenhängende Zellen mit demselben Boden
func patch_around(start: Vector2i) -> Array[Vector2i]:
	var found: Array[Vector2i] = []
	if not has(start):
		return found
	var kind := _ground[start.y * size.x + start.x]
	var seen := PackedByteArray()
	seen.resize(_ground.size())
	seen[start.y * size.x + start.x] = 1
	found.append(start)
	var next := 0
	while next < found.size():
		var cell := found[next]
		next += 1
		for side: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var at := cell + side
			var index := at.y * size.x + at.x
			if has(at) and not seen[index] and _ground[index] == kind:
				seen[index] = 1
				found.append(at)
	return found


## Stellt ein Objekt und seine Spiegelbilder auf und räumt ihnen Platz frei. `at` ist die Zelle seines Zeichens.
## Liefert, was dagegen spricht, sonst einen leeren Text.
func place(symbol: String, at: Vector2i) -> String:
	var areas := images(_inside(area_at(symbol, at), symbol), symbol)
	if symbol == "1" and count("1") + areas.size() > MOST_STARTS:
		return "Mehr als acht Startplätze gehen nicht."
	for i in areas.size():
		for k in i:
			if _reach(areas[i], symbol).intersects(areas[k]):
				return "Zu nah an seinem eigenen Spiegelbild."
		for object in objects:
			if _clashes(symbol, areas[i], object):
				return "Hier ist kein Platz, da steht schon etwas."
	var changed: Array[Vector2i] = []
	for area in areas:
		objects.append({symbol = symbol, area = area})
		for cell in cells_of(_reach(area, symbol)):
			var before := symbol_at(cell)
			if before in OBSTACLES or area.has_point(cell) and before in "f=Pg":
				_ground[cell.y * size.x + cell.x] = ".".unicode_at(0)
				changed.append(cell)
	_guard_objects()
	repainted.emit(changed)
	return ""


## Räumt das Objekt und seine Spiegelbilder weg.
func remove(index: int) -> void:
	var symbol: String = objects[index].symbol
	var areas := images(objects[index].area, symbol)
	objects = objects.filter(func(object: Dictionary) -> bool: return object.symbol != symbol or object.area not in areas)
	_guard_objects()
	repainted.emit([] as Array[Vector2i])


## Neue Größe, der Inhalt bleibt in der Mitte. Was nicht mehr darauf passt, fällt weg.
func resize(extent: Vector2i) -> void:
	var before := {size = size, ground = _ground.duplicate(), objects = objects.duplicate(true)}
	clear(extent)
	var offset: Vector2i = (size - before.size) / 2
	for y in before.size.y:
		for x in before.size.x:
			var at := Vector2i(x, y) + offset
			if has(at):
				_ground[at.y * size.x + at.x] = before.ground[y * before.size.x + x]
	for object: Dictionary in before.objects:
		object.area.position += offset
		if _inside(object.area, object.symbol) == object.area:
			objects.append(object)
	_refresh()


## Merkt sich den Stand vor einer Änderung.
func remember() -> void:
	_past.append(_snapshot())
	if _past.size() > MOST_STEPS:
		_past.pop_front()
	_future.clear()


func undo() -> void:
	_step(_past, _future)


func redo() -> void:
	_step(_future, _past)


func can_undo() -> bool:
	return not _past.is_empty()


func can_redo() -> bool:
	return not _future.is_empty()


func _step(from: Array[Dictionary], to: Array[Dictionary]) -> void:
	if from.is_empty():
		return
	to.append(_snapshot())
	var state: Dictionary = from.pop_back()
	for key: String in ["size", "title", "landscape", "text", "file"]:
		set(key, state[key])
	_ground = state.ground
	objects.assign(state.objects)
	_refresh()


func _snapshot() -> Dictionary:
	return {size = size, title = title, landscape = landscape, text = text, file = file, ground = _ground.duplicate(), objects = objects.duplicate(true)}


func _refresh() -> void:
	_guard_objects()
	renamed.emit()
	repainted.emit([] as Array[Vector2i])


func _guard_objects() -> void:
	_guard.resize(size.x * size.y)
	_guard.fill(0)
	for level: int in [1, 2]:
		for object in objects:
			var area := _reach(object.area, object.symbol) if level == 1 else object.area as Rect2i
			for cell in cells_of(area.intersection(Rect2i(Vector2i.ZERO, size))):
				_guard[cell.y * size.x + cell.x] = level


## Fläche mit dem Platz, den das Objekt um sich herum braucht. Häuser dürfen dicht an dicht stehen.
func _reach(area: Rect2i, symbol: String) -> Rect2i:
	return area if symbol in HOUSES else area.grow(CLEARANCE)


## Rückt die Fläche so weit auf die Karte, dass ringsum genug Platz bleibt.
func _inside(area: Rect2i, symbol: String) -> Rect2i:
	var margin := Vector2i.ZERO if symbol in HOUSES else Vector2i.ONE * CLEARANCE
	return Rect2i(area.position.clamp(margin, size - area.size - margin), area.size)


func _clashes(symbol: String, area: Rect2i, other: Dictionary) -> bool:
	# Aus zwei Rathäusern nebeneinander würde sonst eines.
	var gap := 1 if symbol == other.symbol and symbol in "RT" else 0
	return _reach(area, symbol).grow(gap).intersects(other.area) or _reach(other.area, other.symbol).intersects(area)
