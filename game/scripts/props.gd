# SPDX-License-Identifier: GPL-3.0-or-later
class_name Props
extends Node3D
## Autos, Strommasten, Heuballen und anderer Kleinkram auf der Karte. Für die Regeln gibt es ihn
## nicht: Niemand stößt daran an, und schießen kann man nicht darauf. Er antwortet nur, wenn er
## überfahren oder getroffen wird.

## Was einem Stück geschieht, vom Schwächsten zum Stärksten: eine Druckwelle in der Nähe, eine Kugel,
## Räder, Ketten, eine Explosion.
enum Force { NUDGE, SHOT, WHEELS, TRACKS, BLAST }

const POLE_GAP := 26.0
const MOST_POLES_DOWN := 3
const ALARM_SECONDS := Vector2(14.0, 24.0)
## Leichtes, das nur wegfliegt oder platt wird, und wie es dabei klingt
const LIGHT: Dictionary[String, String] = {
	"bench": "crunch", "signpost": "crunch", "bin": "bonk", "playground": "clank", "trampoline": "bonk", "barbecue": "clank", "beach_chair": "crunch",
}

var effects: Effects

var _field: Battlefield
var _random := RandomNumberGenerator.new()
var _now := 0.0
## Alle Stücke nach Zelle
var _cells: Dictionary[Vector2i, Array] = {}
var _moving: Array[Prop] = []
## Autos mit Alarm und wann er endet
var _alarmed: Dictionary[Prop, float] = {}
## Was noch geschehen soll: `at` und `run`
var _later: Array[Dictionary] = []
## Leitungen: `a`, `b` und `view`
var _spans: Array[Dictionary] = []
## Ampeln, die gelb blinken
var _signals: Array[Prop] = []


## `kept` sind Zellen, die frei bleiben, `plots` die Felder.
func _init(field: Battlefield, rows: PackedStringArray, kept: Dictionary[Vector2i, bool], plots: Array[Rect2i], chance: int) -> void:
	name = "Kleinkram"
	_field = field
	_random.seed = chance
	var verge: Array[Vector2i] = []
	var meadow: Array[Vector2i] = []
	for y in rows.size():
		for x in rows[y].length():
			var cell := Vector2i(x, y)
			if rows[y][x] != "." or kept.has(cell) or field.forest.grows(_at(cell)):
				continue
			if Landscapes.beside(rows, cell, "="):
				verge.append(cell)
			else:
				meadow.append(cell)
	if field.look.poles:
		_add_poles(rows, kept)
	var taken: Array[Vector2i] = []
	for kind: String in field.look.roadside:
		for i: int in field.look.roadside[kind]:
			var cell := _pick(verge, taken, 5)
			if cell.x >= 0:
				_add_beside_road(kind, cell, rows)
	for kind: String in field.look.meadow:
		for i: int in field.look.meadow[kind]:
			var cell := _pick(meadow, taken, 6)
			if cell.x >= 0:
				_add_group(kind, _at(cell), rows)
	_add_beach(rows, taken)
	_add_lawns(rows, taken)
	for plot in plots:
		_add("scarecrow", _at(plot.get_center()) + Vector3(1.0, 0.0, 0.5), _random.randf_range(0.0, 1.6), PropFactory.PAINTS[_random.randi() % 9])
	_furnish(rows)


## Freie Zelle mit Abstand zu allen bisherigen, sonst (-1, -1)
func _pick(cells: Array[Vector2i], taken: Array[Vector2i], gap: int) -> Vector2i:
	for attempt in 40:
		if cells.is_empty():
			break
		var cell := cells[_random.randi() % cells.size()]
		if taken.all(func(other: Vector2i) -> bool: return (other - cell).length_squared() >= gap * gap):
			taken.append(cell)
			return cell
	return -Vector2i.ONE


func _add_beside_road(kind: String, cell: Vector2i, rows: PackedStringArray) -> void:
	var road := Landscapes.beside(rows, cell, "=")
	var is_parked := kind in ["car", "lorry", "container"]
	var at := _at(cell) + Vector3(road.x, 0.0, road.y) * Battlefield.CELL * (0.3 if kind == "car" else -0.05)
	if not is_parked:
		# Eine Bank steht längs und schaut auf die Straße.
		var turn := -atan2(road.y, road.x) + (PI / 2.0 if kind == "bench" else 0.0)
		_add(kind, at, turn, PropFactory.PAINTS[_random.randi() % 9])
		return
	# Parkt entlang der Straße, deren Richtung die Zellen ringsum verraten.
	var sum := Vector3.ZERO
	for y in range(-4, 5):
		for x in range(-4, 5):
			var other := cell + Vector2i(x, y)
			if other.y >= 0 and other.y < rows.size() and other.x >= 0 and other.x < rows[0].length() and rows[other.y][other.x] == "=":
				sum += Vector3(x * x, y * y, x * y)
	var turn := -0.5 * atan2(2.0 * sum.z, sum.x - sum.y) + _random.randf_range(-0.12, 0.12) + (PI if _random.randf() < 0.5 else 0.0)
	var paints := PropFactory.CRATES if kind == "container" else PropFactory.PAINTS
	_add(PropFactory.CARS[_random.randi() % 4] if kind == "car" else kind, at, turn, paints[_random.randi() % paints.size()])


## Am Wasser: jede Stelle bekommt ein paar Stücke nebeneinander, alle mit Blick auf die See.
func _add_beach(rows: PackedStringArray, taken: Array[Vector2i]) -> void:
	var wanted: Dictionary = _field.look.get("shore", {})
	if wanted.is_empty():
		return
	var beach: Array[Vector2i] = []
	for y in rows.size():
		for x in rows[y].length():
			if rows[y][x] in [".", ":"] and Landscapes.beside(rows, Vector2i(x, y), "~"):
				beach.append(Vector2i(x, y))
	for kind: String in wanted:
		for i: int in wanted[kind] / 3:
			var cell := _pick(beach, taken, 6)
			if cell.x < 0:
				continue
			var sea := Landscapes.beside(rows, cell, "~")
			var paint := PropFactory.PAINTS[_random.randi() % 9]
			for k in _random.randi_range(2, 4):
				var at := _at(cell) + Vector3(sea.y, 0.0, sea.x) * (k - 1.5) * 3.1 - Vector3(sea.x, 0.0, sea.y) * _random.randf_range(0.4, 1.6)
				var under := _cell(at)
				if Rect2i(0, 0, rows[0].length(), rows.size()).has_point(under) and rows[under.y][under.x] in [".", ":"]:
					_add(kind, at, -atan2(sea.y, sea.x) + _random.randf_range(-0.3, 0.3), paint)


## In den Gärten: freie Zellen gleich hinter den Häusern
func _add_lawns(rows: PackedStringArray, taken: Array[Vector2i]) -> void:
	var wanted: Dictionary = _field.look.get("lawn", {})
	if wanted.is_empty():
		return
	var lawns: Array[Vector2i] = []
	for y in rows.size():
		for x in rows[y].length():
			var cell := Vector2i(x, y)
			if rows[y][x] == "." and (Landscapes.beside(rows, cell, "h") or Landscapes.beside(rows, cell, "H")) and not Landscapes.beside(rows, cell, "="):
				lawns.append(cell)
	for kind: String in wanted:
		for i: int in wanted[kind]:
			var cell := _pick(lawns, taken, 2)
			if cell.x >= 0:
				_add(kind, _at(cell), _random.randf() * TAU, PropFactory.PAINTS[_random.randi() % 9])


## Containerstapel und Lastwagen auf einem Lagerplatz. Der obere Container steht für sich, damit er
## herunterfallen kann.
func _add_yard() -> void:
	for stack in _field.town.stacks:
		if _random.randf() < 0.36:
			continue
		var turn := stack.basis.get_euler().y + (PI if _random.randf() < 0.5 else 0.0)
		if _random.randf() < 0.1:
			_add("lorry", stack.origin, turn, PropFactory.PAINTS[_random.randi() % 9])
			continue
		for tier in 2 if _random.randf() < 0.38 else 1:
			var box := _add("container", stack.origin, turn + _random.randf_range(-0.02, 0.02), PropFactory.CRATES[_random.randi() % PropFactory.CRATES.size()])
			box.position.y += tier * 2.6


## Was in Ortschaften herumsteht: Autos, Laternen, Ampeln, Einkaufswagen, Gartenzwerge und Waggons.
func _furnish(rows: PackedStringArray) -> void:
	var kerbs: Array[Vector2i] = []
	var corners: Array[Vector2i] = []
	for y in rows.size():
		for x in rows[y].length():
			var cell := Vector2i(x, y)
			if rows[y][x] == "=":
				if _side(rows, cell, "hR") and not _side(rows, cell, "="):
					kerbs.append(cell)
			elif rows[y][x] in ["h", "H", "."] and _is_corner(rows, cell):
				corners.append(cell)
	var taken: Array[Vector2i] = []
	for i in mini(kerbs.size() / 7, 26):
		var cell := _pick(kerbs, taken, 4)
		if cell.x >= 0:
			_add_at_kerb("lantern" if i % 2 else PropFactory.CARS[_random.randi() % 4], cell, _side(rows, cell, "hR"))
	for i in mini(corners.size() / 3, 9):
		var cell := _pick(corners, taken, 9)
		if cell.x >= 0:
			var out := _is_corner(rows, cell)
			var light := _add("signal", _at(cell) + Vector3(out.x, 0.0, out.y) * 1.7, -atan2(out.y, out.x))
			_signals.append(light)
	_add_yard()
	for bay in _field.town.bays:
		if _random.randf() < 0.42:
			var turn := bay.basis.get_euler().y + (PI if _random.randf() < 0.4 else 0.0) + _random.randf_range(-0.05, 0.05)
			_add(PropFactory.CARS[_random.randi() % 4], bay.origin, turn, PropFactory.PAINTS[_random.randi() % 9])
		elif _random.randf() < 0.12:
			_add("trolley", bay.origin, _random.randf() * TAU)
	if _field.look.houses != "adobe":
		for i in mini(_field.town.houses.size() / 3, 18):
			var at: Vector2 = _field.town.gardens[_random.randi() % _field.town.gardens.size()]
			_add("gnome", _field.ground(at.x, at.y) + Vector3(_random.randf_range(-0.6, 0.6), 0.0, _random.randf_range(-0.6, 0.6)), _random.randf_range(-2.4, -0.7))
	# Zwei kurze Züge, Waggon an Waggon
	for start: float in [0.3, 0.74]:
		var number := 0
		var place := int(_field.town.sidings.size() * start)
		while number < 4 and place < _field.town.sidings.size():
			var siding := _field.town.sidings[place]
			_add("tanker" if (number + int(start * 2.0)) % 3 == 0 else "wagon", siding.origin, siding.basis.get_euler().y, [Color(0.4, 0.2, 0.13), Color(0.3, 0.34, 0.28), Color(0.55, 0.56, 0.55)][_random.randi() % 3])
			number += 1
			place += 3


## Richtung zur Zelle daneben, die eines der Zeichen trägt, sonst null.
func _side(rows: PackedStringArray, cell: Vector2i, symbols: String) -> Vector2i:
	for way: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		var other := cell + way
		if other.y < 0 or other.y >= rows.size() or other.x < 0 or other.x >= rows[0].length():
			continue
		if symbols != "=" and rows[other.y][other.x] in symbols:
			return way
		# Gegenüber einer Hauswand muss Platz für den Verkehr bleiben.
		if symbols == "=" and rows[other.y][other.x] not in "=hR":
			return way
	return Vector2i.ZERO


## Zeigt an einer Straßenecke zur Kreuzung, sonst null.
func _is_corner(rows: PackedStringArray, cell: Vector2i) -> Vector2i:
	for way: Vector2i in [Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]:
		var is_corner := true
		for other: Vector2i in [cell + way, cell + Vector2i(way.x, 0), cell + Vector2i(0, way.y), cell + Vector2i(way.x * 3, 0), cell + Vector2i(0, way.y * 3)]:
			if other.y < 0 or other.y >= rows.size() or other.x < 0 or other.x >= rows[0].length():
				is_corner = false
				break
			var is_road := rows[other.y][other.x] == "="
			# Jenseits der Fahrbahn beginnt der nächste Block.
			if is_road == (absi(other.x - cell.x) == 3 or absi(other.y - cell.y) == 3):
				is_corner = false
				break
		if is_corner:
			return way
	return Vector2i.ZERO


func _add_at_kerb(kind: String, cell: Vector2i, side: Vector2i) -> void:
	var out := Vector3(side.x, 0.0, side.y)
	if kind == "lantern":
		_add(kind, _at(cell) + out * 2.3, -atan2(-side.y, -side.x))
		return
	var turn := (PI / 2.0 if side.x else 0.0) + (PI if _random.randf() < 0.5 else 0.0)
	_add(kind, _at(cell) + out * 0.8, turn + _random.randf_range(-0.04, 0.04), PropFactory.PAINTS[_random.randi() % 9])


func _add_group(kind: String, at: Vector3, rows: PackedStringArray) -> void:
	var count := {"bale": _random.randi_range(3, 6), "barrel": _random.randi_range(3, 5), "cable_drum": _random.randi_range(1, 3), "container": _random.randi_range(1, 2)}.get(kind, 1) as int
	var reach := {"bale": 9.0, "cable_drum": 2.2, "container": 3.6}.get(kind, 0.9) as float
	var paints := PropFactory.CRATES if kind == "container" else PropFactory.PAINTS
	var line := _random.randf() * PI
	for i in count:
		var off := Vector3.ZERO
		if count > 1:
			off = Vector3.RIGHT.rotated(Vector3.UP, i * TAU / count + _random.randf() * 0.6) * reach * _random.randf_range(0.6, 1.1)
		var cell := _cell(at + off)
		if not Rect2i(0, 0, rows[0].length(), rows.size()).has_point(cell) or rows[cell.y][cell.x] != ".":
			continue
		_add(kind, at + off, line + _random.randf_range(-0.2, 0.2) if kind == "bale" else _random.randf() * TAU, paints[_random.randi() % paints.size()])


## Eine oder zwei Leitungen quer durchs Land. Von vielen zufälligen Geraden gewinnt die, auf der am
## meisten Masten stehen können.
func _add_poles(rows: PackedStringArray, kept: Dictionary[Vector2i, bool]) -> void:
	for number in 2:
		var best: Array[Vector3] = []
		for attempt in 60:
			var way := Vector3.RIGHT.rotated(Vector3.UP, _random.randf() * PI)
			var at := Vector3(_random.randf_range(0.2, 0.8) * _field.size.x, 0.0, _random.randf_range(0.2, 0.8) * _field.size.y) - way * POLE_GAP * 20.0
			var places: Array[Vector3] = []
			var longest: Array[Vector3] = []
			for i in 40:
				at += way * POLE_GAP
				var cell := Vector2i(floori(at.x / Battlefield.CELL), floori(at.z / Battlefield.CELL))
				var free := cell.x >= 0 and cell.y >= 0 and cell.y < rows.size() and cell.x < rows[0].length() \
					and rows[cell.y][cell.x] in [".", "^", ":"] and not kept.has(cell) and near(at, 9.0).is_empty()
				if free:
					places.append(at)
				if places.size() > longest.size():
					longest = places.duplicate()
				if not free:
					places.clear()
			if longest.size() > best.size():
				best = longest
		if best.size() < 4:
			return
		var before: Prop = null
		for at in best:
			var way := best[1] - best[0]
			_field.forest.clear(Vector2(at.x, at.z), Vector2(3, 3))
			var pole := _add("pole", at, -atan2(way.z, way.x))
			if before:
				_join(before, pole)
			before = pole


func _join(a: Prop, b: Prop) -> void:
	a.line.append(b)
	b.line.append(a)
	var view := MeshInstance3D.new()
	view.visibility_range_end = 330.0
	view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(view)
	_spans.append({a = a, b = b, view = view})
	_string(_spans[-1])


## Zeichnet die durchhängenden Seile einer Leitung neu. Wo sie den Boden berühren, liegen sie auf.
func _string(span: Dictionary) -> void:
	const CUTS := 8
	const THICK := 0.028
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var from: Prop = span.a
	var to: Prop = span.b
	var aside := (to.position - from.position).cross(Vector3.UP).normalized() * THICK
	for wire in PropFactory.WIRES:
		var a := from.transform * wire
		var b := to.transform * wire
		var last := a
		for i in range(1, CUTS + 1):
			var share := i / float(CUTS)
			var next := a.lerp(b, share) + Vector3.DOWN * 5.2 * share * (1.0 - share)
			next.y = maxf(next.y, _field.terrain.at(next.x, next.z) + 0.05)
			for flank: Vector3 in [aside, Vector3.UP * THICK]:
				for corner: Vector3 in [last - flank, next - flank, next + flank, last - flank, next + flank, last + flank]:
					vertices.append(corner)
					normals.append(Vector3.UP)
			last = next
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _wire_material())
	(span.view as MeshInstance3D).mesh = mesh


static var _wire: StandardMaterial3D


static func _wire_material() -> StandardMaterial3D:
	if not _wire:
		_wire = StandardMaterial3D.new()
		_wire.albedo_color = Color(0.05, 0.05, 0.055)
		_wire.cull_mode = BaseMaterial3D.CULL_DISABLED
		_wire.roughness = 0.6
	return _wire


func _at(cell: Vector2i) -> Vector3:
	return _field.ground((cell.x + 0.5) * Battlefield.CELL, (cell.y + 0.5) * Battlefield.CELL)


func _add(kind: String, at: Vector3, turn: float, paint := Color.WHITE) -> Prop:
	var prop := Prop.new()
	prop.setup(kind, paint)
	prop.position = _field.ground(at.x, at.z)
	prop.rotation.y = turn
	prop.visibility_range_end = 420.0
	prop.landed.connect(_land.bind(prop))
	add_child(prop)
	_file(prop)
	return prop


func _cell(at: Vector3) -> Vector2i:
	return Vector2i(floori(at.x / Battlefield.CELL), floori(at.z / Battlefield.CELL))


## Merkt sich, in welcher Zelle ein Stück liegt.
func _file(prop: Prop) -> void:
	var cell := _cell(prop.centre())
	if prop.cell == cell:
		return
	if _cells.has(prop.cell):
		_cells[prop.cell].erase(prop)
	if not _cells.has(cell):
		_cells[cell] = []
	_cells[cell].append(prop)
	prop.cell = cell


func _drop(prop: Prop) -> void:
	_cells[prop.cell].erase(prop)
	_moving.erase(prop)
	_alarmed.erase(prop)
	_signals.erase(prop)
	for span: Dictionary in _spans.duplicate():
		if span.a == prop or span.b == prop:
			(span.view as Node).queue_free()
			_spans.erase(span)
	for neighbour in prop.line:
		neighbour.line.erase(prop)
	prop.queue_free()


## Alle Stücke, die bis auf `radius` an `at` heranreichen
func near(at: Vector3, radius: float) -> Array[Prop]:
	var found: Array[Prop] = []
	var reach := ceili((radius + 3.0) / Battlefield.CELL)
	var middle := _cell(at)
	for y in range(-reach, reach + 1):
		for x in range(-reach, reach + 1):
			for prop: Prop in _cells.get(middle + Vector2i(x, y), []):
				var off := prop.centre() - at
				# Ein Mast steht mit dem Fuß im Weg, nicht mit seiner Mitte.
				if prop.kind in ["pole", "lantern", "signal"]:
					off = prop.position - at
				if Vector2(off.x, off.z).length() < radius + prop.reach():
					found.append(prop)
	return found


## Räumt eine Fläche, etwa für ein Gebäude.
func clear(centre: Vector2, extent: Vector2) -> void:
	var area := Rect2(centre - extent / 2.0, extent)
	for prop in near(Vector3(centre.x, 0.0, centre.y), extent.length() / 2.0):
		if area.has_point(Vector2(prop.position.x, prop.position.z)):
			_drop(prop)


## Ein Fahrzeug fährt durch den Punkt `at`.
func cross(at: Vector3, radius: float, way: Vector3, tracked: bool) -> void:
	for prop in near(at, radius):
		_strike(prop, Force.TRACKS if tracked else Force.WHEELS, way)


## Eine Explosion reißt alles im Umkreis mit, dahinter kommt nur noch die Druckwelle an.
func blast(at: Vector3, radius: float) -> void:
	for prop in near(at, radius + 18.0):
		var out := (prop.centre() - at) * Vector3(1, 0, 1)
		var is_close := out.length() < radius + prop.reach()
		_strike(prop, Force.BLAST if is_close else Force.NUDGE, out.normalized() if out else Vector3.RIGHT)


## Eine Kugel oder ein kleines Geschoss schlägt bei `at` ein.
func graze(at: Vector3, way: Vector3) -> void:
	for prop in near(at, 0.8):
		_strike(prop, Force.SHOT, way)


func _strike(prop: Prop, force: Force, way: Vector3) -> void:
	if _now < prop.quiet_until or not prop.visible or not effects:
		return
	match prop.kind:
		"toilet": _hit_toilet(prop, force, way)
		"hydrant": _hit_hydrant(prop, force, way)
		"bale": _hit_bale(prop, force, way)
		"pole":
			if force >= Force.WHEELS:
				_fell(prop, way, MOST_POLES_DOWN)
		"snowman", "snow_head": _hit_snowman(prop, force, way)
		"melon_stand": _hit_melons(prop, force, way)
		"melon": _hit_melon(prop, force, way)
		"scarecrow": _hit_scarecrow(prop, force, way)
		"barrel": _hit_barrel(prop, force, way)
		"lantern", "signal": _hit_lamp(prop, force, way)
		"gnome": _hit_gnome(prop, force, way)
		"trolley": _hit_trolley(prop, force, way)
		"wagon", "tanker": _hit_wagon(prop, force, way)
		"container": _hit_container(prop, force, way)
		"cable_drum", "trunk": _hit_roller(prop, force, way)
		"log_pile": _hit_logs(prop, force, way)
		"pool": _hit_pool(prop, force, way)
		_ when LIGHT.has(prop.kind): _hit_light(prop, force, way)
		_: _hit_car(prop, force, way)
	if force > Force.NUDGE:
		prop.quiet_until = _now + 0.35
	if prop.motion != Prop.Motion.REST or prop.is_flat:
		_start(prop)


func _start(prop: Prop) -> void:
	if prop not in _moving:
		_moving.append(prop)


## Tut etwas später, außer `who` gibt es dann nicht mehr.
func _soon(who: Node3D, seconds: float, run: Callable) -> void:
	_later.append({at = _now + seconds, run = run, who = who.get_instance_id()})


## Lässt die Zeit vergehen, gerufen von `Effects.advance`.
func advance(delta: float) -> void:
	_now += delta
	var due := _later.filter(func(entry: Dictionary) -> bool: return entry.at <= _now)
	_later = _later.filter(func(entry: Dictionary) -> bool: return entry.at > _now)
	for entry in due:
		if is_instance_id_valid(entry.who):
			entry.run.call()
	var restless := false
	for prop: Prop in _moving.duplicate():
		restless = restless or prop.motion == Prop.Motion.TOPPLE
		# Große Schritte zerlegen, sonst fliegt etwas durch den Boden.
		var steps := ceili(delta / 0.034)
		var goes_on := false
		for i in steps:
			goes_on = prop.advance(delta / steps, _field)
		if prop.motion != Prop.Motion.FLY and prop.motion != Prop.Motion.TOPPLE and _field.is_wet(prop.position):
			effects.splatter(prop.centre() + Vector3.UP * 0.6, Color(0.6, 0.72, 0.76), 14, 6.0, 0.1)
			effects.sounds.play("splash", prop.position)
			_drop(prop)
			continue
		_file(prop)
		if not goes_on:
			_moving.erase(prop)
	if restless:
		for span in _spans:
			if (span.a as Prop).motion == Prop.Motion.TOPPLE or (span.b as Prop).motion == Prop.Motion.TOPPLE:
				_string(span)
	for car: Prop in _alarmed.keys():
		var on := _now < _alarmed[car]
		car.set_instance_shader_parameter("blink", 1.0 if on and fmod(_now, 0.62) < 0.31 else 0.0)
		if not on:
			_alarmed.erase(car)
	for i in _signals.size():
		# Wer getroffen wurde, blinkt nervös weiter.
		var beat := 0.23 if _signals[i].spent else 1.1
		_signals[i].set_instance_shader_parameter("blink", 1.0 if fmod(_now + i * 0.37, beat) < beat / 2.0 else 0.0)


## Der erste Aufprall ist zu hören, danach rollt, was rollen kann.
func _land(speed: float, prop: Prop) -> void:
	if speed < 2.5:
		return
	var loud := clampf(speed / 9.0, 0.4, 1.4)
	match prop.kind:
		"toilet":
			effects.sounds.play("bonk", prop.position, loud)
			if not prop.is_empty:
				prop.is_empty = true
				_spill(prop.centre(), 26)
		"bale", "cable_drum", "trunk":
			effects.sounds.play("crunch", prop.position, loud)
			prop.roll(prop.velocity)
		"container":
			effects.sounds.play("clank", prop.position, loud * 1.4)
			effects.dust(prop.position, 5)
		_ when LIGHT.has(prop.kind):
			effects.sounds.play(LIGHT[prop.kind], prop.position, loud * 0.6)
		"barrel":
			effects.sounds.play("clank", prop.position, loud)
			if prop.velocity.length() > 2.0:
				prop.roll(prop.velocity)
		"snow_head":
			effects.sounds.play("crunch", prop.position, loud)
			prop.roll(prop.velocity)
		"melon":
			_burst_melon(prop)
		"pole":
			effects.dust(prop.transform * Vector3(0.0, 7.0, 0.0), 4)
		"hydrant", "lantern", "signal", "trolley":
			effects.sounds.play("clank", prop.position, loud * 0.7)
		"gnome":
			effects.sounds.play("bonk", prop.position, loud * 0.5)
		"scarecrow":
			effects.sounds.play("crunch", prop.position, loud)
			effects.splatter(prop.centre(), Color(0.72, 0.57, 0.26), 10, 3.5, 0.13)
		_:
			effects.sounds.play("crush", prop.position, loud)
			effects.dust(prop.position, 3)


func _hit_car(car: Prop, force: Force, way: Vector3) -> void:
	match force:
		Force.NUDGE, Force.SHOT:
			_alarm(car)
			if force == Force.SHOT and not car.is_empty:
				car.is_empty = true
				effects.sounds.play("glass", car.position)
				effects.splatter(car.position + Vector3.UP * 1.3, Color(0.6, 0.7, 0.72), 9, 4.0, 0.07)
		Force.WHEELS:
			if car.is_flat:
				return
			# Räder rollen nicht darüber, sie schieben es zur Seite.
			var aside := Vector3.UP.cross(way) * (1.0 if way.cross(car.basis.x).y > 0.0 else -1.0)
			car.launch(way * 4.5 + aside * 3.5 + Vector3.UP * 2.6, Vector3.UP * randf_range(-2.2, 2.2))
			effects.sounds.play("crush", car.position, 0.6)
			if not car.spent:
				effects.sounds.play("horn", car.position)
			_alarm(car)
		Force.TRACKS:
			if car.is_flat:
				return
			car.press()
			effects.sounds.play("crush", car.position)
			effects.crumple(car.position + Vector3.UP * 0.8)
			if not car.spent:
				effects.sounds.play("glass", car.position)
				effects.splatter(car.position + Vector3.UP, Color(0.6, 0.7, 0.72), 22, 6.0, 0.08)
			_silence(car, true)
			car.spent = true
		Force.BLAST:
			if car.is_flat:
				return
			car.launch(way * randf_range(3.0, 7.0) + Vector3.UP * randf_range(7.5, 11.5), _any_axis() * randf_range(3.0, 6.0))
			_silence(car, false)
			if not car.spent:
				car.spent = true
				car.set_instance_shader_parameter("burnt", 1.0)
				effects.pop(car.centre(), 0.9)
				effects.burn(car, Vector3.UP * 0.7, 1.7, randf_range(12.0, 20.0), 16.0)


## Ein voller Container ist zu schwer, um ihn plattzufahren. Wer dagegen fährt, schiebt ihn vor sich her.
func _hit_container(box: Prop, force: Force, way: Vector3) -> void:
	match force:
		Force.SHOT:
			effects.sounds.play("clank", box.position, 0.5)
		Force.WHEELS, Force.TRACKS:
			var push := 5.5 if force == Force.TRACKS else 2.6
			box.launch(way * push + Vector3.UP * 0.9, Vector3.UP * randf_range(-0.8, 0.8))
			effects.sounds.play("clank", box.position)
			for other in near(box.position, 0.6):
				# Was darauf stand, rutscht nach.
				if other != box and other.kind == "container" and other.position.y > box.position.y + 1.5 and other.motion == Prop.Motion.REST:
					other.launch(way * push * 0.4, Vector3.UP * randf_range(-0.3, 0.3))
					_start(other)
		Force.BLAST:
			box.launch(way * randf_range(2.0, 4.5) + Vector3.UP * randf_range(3.0, 6.0), _any_axis() * randf_range(0.8, 1.8))
			effects.sounds.play("clank", box.position, 1.4)


## Rollt davon: Kabeltrommeln und Baumstämme
func _hit_roller(roller: Prop, force: Force, way: Vector3) -> void:
	match force:
		Force.WHEELS, Force.TRACKS:
			effects.sounds.play("crunch", roller.position, 0.7)
			roller.roll(way * randf_range(4.0, 7.0))
		Force.BLAST:
			roller.launch(way * randf_range(4.0, 8.0) + Vector3.UP * randf_range(4.0, 7.0), _any_axis() * randf_range(1.0, 3.0))


## Der Stapel löst sich in einzelne Stämme auf.
func _hit_logs(pile: Prop, force: Force, way: Vector3) -> void:
	if force < Force.WHEELS:
		return
	effects.sounds.play("crunch", pile.position, 1.3)
	for spot in PropFactory.TRUNKS:
		var trunk := _add("trunk", pile.transform * (spot * Vector3(1, 0, 1)), pile.rotation.y)
		trunk.position.y += spot.y
		trunk.quiet_until = _now + 0.5
		var aside := pile.basis.z * (signf(spot.z) if spot.z else 1.0)
		if force == Force.BLAST:
			trunk.launch((way + aside * 0.5) * randf_range(3.0, 6.0) + Vector3.UP * randf_range(3.0, 8.0), _any_axis() * randf_range(1.0, 3.0))
		else:
			trunk.roll(aside * randf_range(2.0, 4.5) + way * 1.5)
		_start(trunk)
	_drop(pile)


func _hit_pool(pool: Prop, force: Force, way: Vector3) -> void:
	if force == Force.NUDGE or pool.is_flat:
		return
	effects.sounds.play("splash", pool.position)
	effects.splatter(pool.position + Vector3.UP, Color(0.5, 0.72, 0.8), 12 if force == Force.SHOT else 40, 6.0, 0.12)
	if force == Force.SHOT:
		return
	if force == Force.BLAST:
		pool.launch(way * 3.0 + Vector3.UP * randf_range(4.0, 7.0), _any_axis() * 2.0)
	else:
		pool.press()


func _hit_light(prop: Prop, force: Force, way: Vector3) -> void:
	if force == Force.NUDGE or prop.is_flat:
		return
	effects.sounds.play(LIGHT[prop.kind], prop.position, 0.7)
	match force:
		Force.SHOT:
			if prop.reach() < 1.2:
				prop.launch(way * 1.6 + Vector3.UP * 1.8, _any_axis() * 2.0)
		Force.WHEELS:
			prop.launch(way * randf_range(4.0, 6.5) + Vector3.UP * randf_range(2.0, 3.6), _any_axis() * randf_range(2.0, 5.0))
		Force.TRACKS:
			prop.press()
			effects.splatter(prop.position + Vector3.UP * 0.5, Color(0.5, 0.42, 0.3), 12, 4.0, 0.1)
		Force.BLAST:
			prop.launch(way * randf_range(4.0, 8.0) + Vector3.UP * randf_range(7.0, 12.0), _any_axis() * randf_range(3.0, 7.0))


func _alarm(car: Prop) -> void:
	if car.spent or _alarmed.has(car):
		return
	var seconds := randf_range(ALARM_SECONDS.x, ALARM_SECONDS.y)
	_alarmed[car] = _now + seconds
	effects.sounds.last("car_alarm", car, seconds)


func _silence(car: Prop, slowly: bool) -> void:
	if not _alarmed.has(car):
		return
	_alarmed.erase(car)
	car.set_instance_shader_parameter("blink", 0.0)
	effects.sounds.hush("car_alarm", car)
	if slowly:
		effects.sounds.play("alarm_dying", car.position)


## Chemisch blau
func _spill(at: Vector3, count: int) -> void:
	effects.sounds.play("splash", at)
	effects.splatter(at, Color(0.05, 0.22, 0.62), count, 7.0, 0.14)
	effects.puddle(at, 2.2)


func _hit_toilet(toilet: Prop, force: Force, way: Vector3) -> void:
	if force == Force.NUDGE or toilet.is_flat:
		return
	match force:
		Force.SHOT, Force.WHEELS:
			if toilet.motion == Prop.Motion.REST and toilet.basis.y.y > 0.8:
				toilet.topple(way)
				effects.sounds.play("bonk", toilet.position, 0.6)
		Force.TRACKS:
			toilet.press()
			effects.sounds.play("bonk", toilet.position)
			toilet.is_empty = true
			_spill(toilet.position + Vector3.UP * 0.6, 34)
		Force.BLAST:
			# Steil nach oben, die Drehung kommt von selbst.
			toilet.launch(way * randf_range(2.0, 5.0) + Vector3.UP * randf_range(17.0, 23.0), _any_axis() * randf_range(5.0, 9.0))
			for i in 12:
				_soon(toilet, 0.1 + i * 0.12, func() -> void:
					if toilet.motion == Prop.Motion.FLY:
						effects.splatter(toilet.centre(), Color(0.05, 0.22, 0.62), 2, 2.0, 0.11))


func _hit_hydrant(hydrant: Prop, force: Force, way: Vector3) -> void:
	if force == Force.NUDGE:
		return
	if not hydrant.spent:
		hydrant.spent = true
		var source := Node3D.new()
		source.position = hydrant.position
		add_child(source)
		var seconds := randf_range(26.0, 40.0)
		effects.fountain(source, seconds)
		effects.sounds.last("water", source, seconds)
		effects.sounds.play("clank", hydrant.position)
		effects.sounds.play("splash", hydrant.position)
		_soon(source, seconds, source.queue_free)
	hydrant.launch(way * randf_range(2.0, 6.0) + Vector3.UP * (12.0 if force == Force.BLAST else 8.0), _any_axis() * 9.0)


func _hit_bale(bale: Prop, force: Force, way: Vector3) -> void:
	if bale.is_flat:
		return
	match force:
		Force.NUDGE:
			if bale.motion == Prop.Motion.REST and randf() < 0.4:
				bale.roll(way * randf_range(1.5, 4.0))
		Force.SHOT:
			_ignite(bale)
			bale.roll(way * randf_range(2.5, 5.0))
		Force.WHEELS:
			bale.roll(way * randf_range(6.0, 9.0))
			effects.sounds.play("crunch", bale.position)
		Force.TRACKS:
			bale.press()
			effects.sounds.play("crunch", bale.position, 1.4)
			effects.splatter(bale.position + Vector3.UP * 0.7, Color(0.72, 0.57, 0.26), 30, 6.0, 0.16)
		Force.BLAST:
			_ignite(bale)
			bale.launch(way * randf_range(6.0, 10.0) + Vector3.UP * randf_range(4.0, 8.0), Vector3.UP.cross(way) * 6.0)


func _ignite(bale: Prop) -> void:
	if bale.spent:
		return
	bale.spent = true
	effects.burn(bale, Vector3.UP * 0.8, 1.9, randf_range(14.0, 22.0), 10.0)
	_soon(bale, 8.0, func() -> void: bale.set_instance_shader_parameter("burnt", 1.0))


## Ein Mast fällt und reißt seine Nachbarn mit.
func _fell(pole: Prop, way: Vector3, rest: int) -> void:
	if pole.spent:
		return
	pole.spent = true
	pole.topple(way)
	_start(pole)
	effects.sounds.play("timber", pole.position)
	effects.sounds.play("zap", pole.position)
	effects.arc(pole.position + Vector3.UP * 8.3)
	if rest == 0:
		return
	for next in pole.line:
		var away := (next.position - pole.position).normalized()
		_soon(next, randf_range(0.45, 0.65), func() -> void:
			_fell(next, away + Vector3(randf_range(-0.3, 0.3), 0.0, randf_range(-0.3, 0.3)), rest - 1))


func _hit_snowman(snowman: Prop, force: Force, way: Vector3) -> void:
	if force == Force.NUDGE or snowman.is_flat:
		return
	var white := Color(0.88, 0.92, 0.97)
	effects.sounds.play("crunch", snowman.position)
	if snowman.kind == "snow_head":
		if force == Force.TRACKS:
			snowman.press()
			effects.splatter(snowman.centre(), white, 10, 4.0, 0.14)
		else:
			snowman.launch(way * 5.0 + Vector3.UP * (12.0 if force == Force.BLAST else 4.0), _any_axis() * 6.0)
		return
	if not snowman.spent:
		# Den Kopf verliert er immer als Erstes.
		snowman.spent = true
		snowman.become("snow_body")
		var head := _add("snow_head", snowman.position, snowman.rotation.y)
		head.position.y += 1.55
		head.quiet_until = _now + 0.6
		head.launch(way * randf_range(2.0, 4.0) + Vector3.UP * {Force.SHOT: 3.0, Force.BLAST: 15.0}.get(force, 8.0), Vector3.UP.cross(way) * 5.0 + _any_axis())
		_start(head)
		if force == Force.SHOT:
			effects.splatter(head.position, white, 8, 3.0, 0.1)
			return
	effects.splatter(snowman.position + Vector3.UP * 0.9, white, 34, 7.0, 0.2)
	if force == Force.TRACKS or force == Force.WHEELS:
		snowman.press()
	else:
		snowman.visible = false


func _hit_melons(stand: Prop, force: Force, way: Vector3) -> void:
	if force == Force.NUDGE or stand.is_flat:
		return
	if not stand.spent:
		stand.spent = true
		stand.become("melon_table")
		for i in 16:
			var at := stand.transform * Vector3(randf_range(-0.5, 0.6), 1.1, randf_range(-1.4, 1.4))
			var melon := _add("melon", at, randf() * TAU)
			melon.position.y = at.y
			melon.quiet_until = _now + 0.5
			if force == Force.BLAST:
				melon.launch(way * randf_range(1.0, 5.0) + _any_axis() * 3.0 + Vector3.UP * randf_range(7.0, 14.0), _any_axis() * 6.0)
			else:
				melon.roll(way * randf_range(2.0, 5.0) + _any_axis() * 2.5)
			_start(melon)
	match force:
		Force.TRACKS:
			stand.press()
			effects.sounds.play("timber", stand.position)
		Force.WHEELS:
			if stand.motion == Prop.Motion.REST and stand.basis.y.y > 0.8:
				stand.topple(way)
				effects.sounds.play("timber", stand.position)
		Force.BLAST:
			stand.launch(way * 4.0 + Vector3.UP * 9.0, _any_axis() * 4.0)


func _hit_melon(melon: Prop, force: Force, _way: Vector3) -> void:
	if force > Force.NUDGE:
		_burst_melon(melon)


func _burst_melon(melon: Prop) -> void:
	melon.visible = false
	melon.motion = Prop.Motion.REST
	effects.sounds.play("splash", melon.position, 0.4)
	effects.splatter(melon.centre(), Color(0.62, 0.05, 0.06), 12, 4.5, 0.13)
	effects.splatter(melon.centre(), Color(0.12, 0.3, 0.08), 5, 4.0, 0.16)


func _hit_scarecrow(scarecrow: Prop, force: Force, way: Vector3) -> void:
	if force == Force.NUDGE or scarecrow.is_flat:
		return
	effects.splatter(scarecrow.position + Vector3.UP * 1.4, Color(0.72, 0.57, 0.26), 6 if force == Force.SHOT else 22, 5.0, 0.13)
	match force:
		Force.WHEELS:
			scarecrow.topple(way)
		Force.TRACKS:
			scarecrow.press()
			effects.sounds.play("crunch", scarecrow.position)
		Force.BLAST:
			scarecrow.launch(way * 5.0 + Vector3.UP * randf_range(13.0, 18.0), way * 11.0 + _any_axis() * 2.0)


func _hit_barrel(barrel: Prop, force: Force, way: Vector3) -> void:
	if force == Force.NUDGE or barrel.is_flat:
		return
	effects.sounds.play("clank", barrel.position)
	match force:
		Force.SHOT:
			barrel.roll(way * randf_range(2.0, 4.0))
		Force.WHEELS:
			barrel.roll((way + _any_axis() * 0.4) * randf_range(6.0, 9.0))
		Force.TRACKS:
			barrel.press()
			effects.crumple(barrel.position + Vector3.UP * 0.4)
		Force.BLAST:
			barrel.launch(way * randf_range(4.0, 8.0) + Vector3.UP * randf_range(8.0, 15.0), _any_axis() * 8.0)


func _hit_lamp(lamp: Prop, force: Force, way: Vector3) -> void:
	if force < Force.WHEELS or lamp.motion == Prop.Motion.TOPPLE:
		return
	if not lamp.spent:
		lamp.spent = true
		lamp.topple(way)
		effects.sounds.play("clank", lamp.position)
		effects.sounds.play("zap", lamp.position, 0.6)
		effects.arc(lamp.position + Vector3.UP * lamp.mesh.get_aabb().end.y * 0.9)
	elif force == Force.TRACKS and not lamp.is_flat and lamp.motion == Prop.Motion.REST:
		effects.sounds.play("crush", lamp.position, 0.5)


## Ein Gartenzwerg ist hart im Nehmen und fliegt weit.
func _hit_gnome(gnome: Prop, force: Force, way: Vector3) -> void:
	if gnome.is_flat:
		return
	match force:
		Force.NUDGE:
			# Er wackelt nur und dreht sich weg.
			gnome.rotation.y += randf_range(-0.8, 0.8)
		Force.SHOT, Force.WHEELS:
			gnome.launch(way * randf_range(3.0, 6.0) + Vector3.UP * randf_range(6.0, 9.0), _any_axis() * 9.0)
			effects.sounds.play("bonk", gnome.position, 0.5)
		Force.TRACKS:
			gnome.press()
			effects.sounds.play("glass", gnome.position)
			for color: Color in [PropFactory.COLORS[&"red"], PropFactory.COLORS[&"white"], PropFactory.COLORS[&"green"]]:
				effects.splatter(gnome.position + Vector3.UP * 0.5, color, 7, 5.0, 0.11)
		Force.BLAST:
			gnome.launch(way * randf_range(4.0, 9.0) + Vector3.UP * randf_range(19.0, 27.0), _any_axis() * 14.0)
			effects.sounds.play("bonk", gnome.position)


func _hit_trolley(trolley: Prop, force: Force, way: Vector3) -> void:
	if trolley.is_flat:
		return
	match force:
		Force.NUDGE, Force.SHOT, Force.WHEELS:
			if trolley.basis.y.y < 0.8:
				return
			trolley.spin = Vector3.UP * randf_range(-5.0, 5.0)
			trolley.roll((way + _any_axis() * 0.3) * {Force.NUDGE: 4.0, Force.SHOT: 5.0}.get(force, 9.0))
			effects.sounds.play("clank", trolley.position, 0.5)
		Force.TRACKS:
			trolley.press()
			effects.crumple(trolley.position + Vector3.UP * 0.4)
			effects.sounds.play("crush", trolley.position, 0.5)
		Force.BLAST:
			trolley.launch(way * randf_range(4.0, 8.0) + Vector3.UP * randf_range(11.0, 17.0), _any_axis() * 9.0)


## Schwer genug, um nur auf den Schienen auszuweichen. Ketten und Explosionen werfen ihn um, und was
## im Kessel ist, brennt.
func _hit_wagon(wagon: Prop, force: Force, way: Vector3) -> void:
	match force:
		Force.NUDGE:
			return
		Force.SHOT:
			effects.sounds.play("clank", wagon.position)
			return
		Force.WHEELS:
			if wagon.basis.y.y > 0.8:
				wagon.roll(way.project(wagon.basis.x) * 5.0)
				effects.sounds.play("clank", wagon.position)
			return
	if not wagon.spent:
		wagon.spent = true
		var aside := wagon.basis.z * (1.0 if way.dot(wagon.basis.z) >= 0.0 else -1.0)
		wagon.launch(aside * 4.0 + Vector3.UP * (9.0 if force == Force.BLAST else 4.5), Vector3.UP.cross(aside) * (1.3 if force == Force.BLAST else 2.2))
		effects.sounds.play("crush", wagon.position, 1.3)
		if wagon.kind == "tanker":
			_soon(wagon, 0.5, func() -> void:
				wagon.set_instance_shader_parameter("burnt", 1.0)
				effects.explosion(wagon.position, "fuel")
				effects.burn(wagon, Vector3.UP * 2.0, 3.4, randf_range(30.0, 45.0), 30.0))
		elif force == Force.BLAST:
			effects.burn(wagon, Vector3.UP * 2.0, 2.6, randf_range(20.0, 30.0), 22.0)


static func _any_axis() -> Vector3:
	return Vector3(randfn(0.0, 1.0), randfn(0.0, 0.4), randfn(0.0, 1.0)).normalized()
