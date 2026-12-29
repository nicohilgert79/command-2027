# SPDX-License-Identifier: GPL-3.0-or-later
class_name Wildlife
extends Node3D
## Tiere auf der Karte. Für die Regeln gibt es sie nicht, und ihnen geschieht nie etwas: Kommt ihnen
## etwas zu nahe oder kracht es, laufen oder fliegen sie davon, notfalls schneller als jedes Fahrzeug.
## Sie erschrecken nur vor dem, was der Spieler selbst sieht, sonst verriete ihre Flucht den Gegner.

## `alarm` ist der Abstand in Metern, bei dem sie fliehen, `run` und `walk` ihr Tempo in m/s und
## `gait`, wie viele Meter ein Schritt weit ist.
const KINDS: Dictionary[String, Dictionary] = {
	"deer": {models = ["doe", "doe", "stag"], herd = Vector2i(4, 6), alarm = 42.0, run = 17.0, walk = 1.2, gait = 3.4, spread = 7.0, size = 1.12},
	"reindeer": {models = ["reindeer"], herd = Vector2i(5, 8), alarm = 40.0, run = 16.0, walk = 1.2, gait = 3.4, spread = 8.0, size = 1.12},
	"sheep": {models = ["sheep"], herd = Vector2i(7, 12), alarm = 34.0, run = 12.0, walk = 0.8, gait = 2.0, spread = 8.0, size = 1.15},
	"chamois": {models = ["chamois"], herd = Vector2i(4, 7), alarm = 44.0, run = 17.0, walk = 1.1, gait = 3.0, spread = 7.0, size = 1.0},
	"camel": {models = ["camel"], herd = Vector2i(4, 6), alarm = 32.0, run = 14.0, walk = 1.0, gait = 5.0, spread = 10.0, size = 1.0},
	"crow": {models = ["crow"], herd = Vector2i(9, 15), alarm = 26.0, run = 13.0, walk = 0.0, gait = 1.0, spread = 7.0, size = 1.25},
	"gull": {models = ["gull"], herd = Vector2i(8, 13), alarm = 26.0, run = 13.0, walk = 0.0, gait = 1.0, spread = 7.0, size = 1.3},
}
const BIRDS: Array[String] = ["crow", "gull"]
## So oft sieht sich eine Herde um.
const LOOK := 0.2
## Näher kommt einem Tier nichts, sonst liefe ein Panzer hindurch.
const ROOM := 5.0
## Zeichen auf der Karte, über die kein Tier läuft
const CLOSED := "~#hHRTKFEB"
const PLACES := 26
## Nach so vielen Sekunden wird für Nachzügler ein neuer Weg gesucht.
const PATIENCE := 16.0
## Davon halten sie Abstand: Lager, Ölfelder und zivile Gebäude
const BUSY := "$%oKFEB"
const HEIGHT := Vector2(11.0, 19.0)
const CLIMB := 6.0


## Eine Herde oder ein Schwarm. Alle Felder sind je Tier gleich lang.
class Herd:
	var kind: String
	var type: Dictionary
	var flies: bool
	## Hier leben sie oder hierher fliehen sie.
	var place: Vector2
	var fleeing := false
	var since := 0.0
	## In so vielen Sekunden sehen sie sich wieder um.
	var look: float
	## Was in der Nähe gefährlich ist
	var near := PackedVector2Array()
	## Fluchtweg am Boden, und wo ein fliegender Schwarm gerade ist
	var path := PackedVector2Array()
	var lead: Vector2

	var model := PackedStringArray()
	## Nummer im MultiMesh des Modells
	var index := PackedInt32Array()
	var slot := PackedVector2Array()
	var at := PackedVector2Array()
	var height := PackedFloat32Array()
	var speed := PackedFloat32Array()
	var facing := PackedFloat32Array()
	var phase := PackedFloat32Array()
	var stride := PackedFloat32Array()
	var tone := PackedFloat32Array()
	## Kopf unten und wie weit er es schon ist
	var low := PackedByteArray()
	var graze := PackedFloat32Array()
	var goal := PackedVector2Array()
	## Erreichter Punkt des Fluchtwegs
	var step := PackedInt32Array()
	## Wann es sich etwas Neues vornimmt und wann es losläuft
	var next := PackedFloat32Array()
	var wait := PackedFloat32Array()
	## Bis dahin hält es sich genau an den Weg, weil es irgendwo angestoßen ist.
	var tight := PackedFloat32Array()

	func middle() -> Vector2:
		var sum := Vector2.ZERO
		for one in at:
			sum += one
		return sum / at.size()


var effects: Effects
var herds: Array[Herd] = []

var _field: Battlefield
var _random := RandomNumberGenerator.new()
var _grid := AStarGrid2D.new()
## Ruhige Stellen auf freiem Feld
var _places: Array[Vector2] = []
var _crowds: Dictionary[String, MultiMeshInstance3D] = {}
var _now := 0.0


func _init(field: Battlefield, rows: PackedStringArray, chance: int) -> void:
	name = "Tiere"
	_field = field
	_random.seed = chance
	_grid.region = Rect2i(0, 0, rows[0].length(), rows.size())
	_grid.cell_size = Vector2.ONE * Battlefield.CELL
	_grid.offset = Vector2.ONE * Battlefield.CELL / 2.0
	_grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_grid.update()
	var starts: Array[Vector2i] = []
	var busy: Array[Vector2i] = []
	for y in rows.size():
		for x in rows[y].length():
			# Ufer sind ausgefranst, dort stünden sie sonst im Wasser.
			if rows[y][x] in CLOSED or Landscapes.beside(rows, Vector2i(x, y), "~") and not _is_narrow(rows, Vector2i(x, y)):
				_grid.set_point_solid(Vector2i(x, y))
			if rows[y][x].is_valid_int():
				starts.append(Vector2i(x, y))
			elif rows[y][x] in BUSY:
				busy.append(Vector2i(x, y))
	_find_places(rows, starts, busy)
	var numbers: Dictionary[String, int] = {}
	for kind: String in field.look.animals:
		for i: int in field.look.animals[kind]:
			_settle(kind, numbers)
	for model in numbers:
		_crowds[model].multimesh.instance_count = numbers[model]
	for herd in herds:
		for i in herd.at.size():
			_show(herd, i)


## Ein Damm, der so schmal ist, dass es nur am Rand entlanggeht. Auf breiten bleiben sie in der Mitte.
func _is_narrow(rows: PackedStringArray, cell: Vector2i) -> bool:
	if rows[cell.y][cell.x] != "=":
		return false
	for way: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		var next := cell + way
		if _grid.is_in_boundsv(next) and rows[next.y][next.x] == "=" and not Landscapes.beside(rows, next, "~"):
			return false
	return true


## Stellen mit Platz ringsum, abseits der Basen
func _find_places(rows: PackedStringArray, starts: Array[Vector2i], busy: Array[Vector2i]) -> void:
	var cells: Array[Vector2i] = []
	for y in range(3, rows.size() - 3):
		for x in range(3, rows[0].length() - 3):
			var cell := Vector2i(x, y)
			var is_near := func(other: Vector2i, reach: int) -> bool: return (other - cell).length_squared() < reach * reach
			if not starts.any(is_near.bind(21)) and not busy.any(is_near.bind(9)) and _is_wide(rows, cell):
				cells.append(cell)
	while _places.size() < PLACES and not cells.is_empty():
		var at := _grid.get_point_position(cells[_random.randi() % cells.size()])
		_places.append(at)
		cells = cells.filter(func(cell: Vector2i) -> bool: return _grid.get_point_position(cell).distance_to(at) > 26.0)


## Freies Feld in alle Richtungen
func _is_wide(rows: PackedStringArray, cell: Vector2i) -> bool:
	for y in range(-2, 3):
		for x in range(-2, 3):
			if rows[cell.y + y][cell.x + x] not in ".:^":
				return false
	return true


func _settle(kind: String, numbers: Dictionary[String, int]) -> void:
	var free := _places.filter(func(at: Vector2) -> bool: return herds.all(func(herd: Herd) -> bool: return herd.place.distance_to(at) > 45.0))
	if free.is_empty():
		return
	var type := KINDS[kind]
	var place: Vector2 = free[_random.randi() % free.size()]
	var count := _random.randi_range(type.herd.x, type.herd.y)
	var herd := Herd.new()
	herd.kind = kind
	herd.type = type
	herd.flies = kind in BIRDS
	herd.place = place
	herd.lead = place
	herd.look = _random.randf() * LOOK
	for i in count:
		var model: String = type.models[i % type.models.size()]
		if not _crowds.has(model):
			_crowds[model] = _crowd(model)
			numbers[model] = 0
		herd.model.append(model)
		herd.index.append(numbers[model])
		numbers[model] += 1
		# Sonnenblumenmuster, so steht keins im anderen.
		var slot: Vector2 = Vector2.from_angle(i * 2.4 + _random.randf_range(-0.3, 0.3)) * type.spread * sqrt((i + 0.4) / count)
		herd.slot.append(slot)
		herd.at.append(place + slot)
		herd.goal.append(place + slot)
		herd.height.append(0.0)
		herd.speed.append(0.0)
		herd.facing.append(_random.randf() * TAU)
		herd.phase.append(_random.randf() * TAU)
		herd.stride.append(0.0)
		herd.graze.append(0.0)
		herd.step.append(0)
		herd.next.append(_random.randf_range(0.0, 7.0))
		herd.low.append(0)
		herd.tone.append(_random.randf_range(0.8, 1.15))
		herd.wait.append(0.0)
		herd.tight.append(0.0)
	herds.append(herd)


func _crowd(model: String) -> MultiMeshInstance3D:
	var crowd := MultiMeshInstance3D.new()
	crowd.multimesh = MultiMesh.new()
	crowd.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	crowd.multimesh.use_custom_data = true
	crowd.multimesh.mesh = AnimalFactory.mesh(model)
	crowd.custom_aabb = AABB(Vector3(-20, -20, -20), Vector3(_field.size.x + 40.0, 80.0, _field.size.y + 40.0))
	add_child(crowd)
	return crowd


## Hier steht jetzt ein Gebäude.
func block(centre: Vector2, extent: Vector2) -> void:
	var from := Vector2i(((centre - extent / 2.0) / Battlefield.CELL).floor())
	var to := Vector2i(((centre + extent / 2.0) / Battlefield.CELL).ceil())
	for y in range(from.y, to.y):
		for x in range(from.x, to.x):
			if _grid.is_in_boundsv(Vector2i(x, y)):
				_grid.set_point_solid(Vector2i(x, y))
	_places = _places.filter(func(at: Vector2) -> bool: return not Rect2(centre - extent / 2.0, extent).grow(12.0).has_point(at))
	for herd in herds:
		if herd.place.distance_to(centre) < extent.length() / 2.0 + 8.0:
			_flee(herd, PackedVector2Array([centre]))


## Es kracht. Wer es im Umkreis hört, flieht.
func startle(at: Vector3, radius: float) -> void:
	var here := Vector2(at.x, at.z)
	for herd in herds:
		if not herd.fleeing and herd.middle().distance_to(here) < radius:
			_flee(herd, PackedVector2Array([here]))


## `threats` sind die Orte aller sichtbaren Einheiten.
func advance(delta: float, threats: PackedVector2Array) -> void:
	if delta <= 0.0:
		return
	_now += delta
	for herd in herds:
		var alarm: float = herd.type.alarm
		herd.look -= delta
		if herd.look <= 0.0:
			herd.look = LOOK
			_look_around(herd, threats, alarm)
		if herd.flies:
			_fly(herd, delta)
		else:
			_roam(herd, delta)
		for i in herd.at.size():
			_show(herd, i)


func _look_around(herd: Herd, threats: PackedVector2Array, alarm: float) -> void:
	var middle := herd.middle()
	var near := PackedVector2Array()
	var closest := INF
	for threat in threats:
		if middle.distance_squared_to(threat) < 110.0 * 110.0:
			near.append(threat)
			for at in herd.at:
				closest = minf(closest, at.distance_to(threat))
	herd.near = near
	if closest < 25.0:
		# So nah zählt jeder Schritt.
		herd.look = 0.0
	if herd.fleeing:
		# Wartet am Ziel oder auf dem Weg dorthin jemand, geht es anderswohin.
		var is_cut_off := false
		var is_taken := false
		var foremost := 0
		for step in herd.step:
			foremost = maxi(foremost, step)
		var ahead := herd.path.slice(foremost + 1, foremost + 8)
		for threat in near:
			is_taken = is_taken or threat.distance_to(herd.place) < alarm
			for point in ahead:
				is_cut_off = is_cut_off or point.distance_to(threat) < 12.0
		if (is_cut_off or is_taken) and _now > herd.since + 1.5:
			_flee(herd, near)
	elif closest < alarm:
		_flee(herd, near)
	elif closest < alarm * 1.5:
		# Erst heben sie den Kopf und sehen hin.
		for i in herd.at.size():
			herd.low[i] = 0
			herd.next[i] = _now + _random.randf_range(1.5, 3.0)
			herd.goal[i] = herd.at[i]


## Sucht die beste Zuflucht und den Weg dorthin.
func _flee(herd: Herd, near: PackedVector2Array) -> void:
	var from := herd.middle()
	var best := -INF
	var place := herd.place
	for at in _places:
		var way := at - from
		if way.length() < 45.0:
			continue
		var calm := 130.0
		var meets := 0.0
		for threat in near:
			calm = minf(calm, threat.distance_to(at))
			meets = maxf(meets, way.normalized().dot((threat - from).normalized()))
		for other in herds:
			if other.place == at:
				calm = minf(calm, 30.0)
		var worth := calm * 1.6 - way.length() * 0.35 - maxf(meets, 0.0) * 90.0 + _random.randf() * 15.0
		if worth > best:
			best = worth
			place = at
	var is_new := not herd.fleeing
	herd.place = place
	herd.fleeing = true
	herd.since = _now
	for i in herd.at.size():
		herd.low[i] = 0
		herd.goal[i] = place + herd.slot[i] if _is_open(place + herd.slot[i]) else place
		herd.step[i] = 0
		if is_new:
			herd.wait[i] = _now + _random.randf_range(0.0, 0.45)
	if herd.flies:
		if is_new:
			herd.lead = from
			if effects:
				effects.sounds.play("wings", Vector3(from.x, _field.terrain.at(from.x, from.y) + 2.0, from.y))
		return
	var cells: Array[Vector2i] = []
	for threat in near:
		var middle := _cell(threat)
		for y in range(-5, 6):
			for x in range(-5, 6):
				var cell := middle + Vector2i(x, y)
				if _grid.is_in_boundsv(cell):
					_grid.set_point_weight_scale(cell, 9.0)
					cells.append(cell)
	herd.path = _grid.get_point_path(_open_cell(from), _open_cell(place), true)
	for i in herd.at.size():
		# Wer schon ein Stück weiter ist, kehrt nicht erst zum Anfang des Wegs zurück.
		var closest := INF
		for k in mini(herd.path.size(), 12):
			if herd.at[i].distance_to(herd.path[k]) < closest:
				closest = herd.at[i].distance_to(herd.path[k])
				herd.step[i] = k
	for cell in cells:
		_grid.set_point_weight_scale(cell, 1.0)


func _cell(at: Vector2) -> Vector2i:
	return Vector2i((at / Battlefield.CELL).floor()).clamp(Vector2i.ZERO, _grid.region.size - Vector2i.ONE)


func _is_open(at: Vector2) -> bool:
	return Rect2(Vector2.ONE * 2.0, _field.size - Vector2.ONE * 4.0).has_point(at) and not _grid.is_point_solid(_cell(at))


## Die Zelle an diesem Ort oder die nächste, auf der man stehen kann
func _open_cell(at: Vector2) -> Vector2i:
	var cell := _cell(at)
	for reach in 9:
		for y in range(-reach, reach + 1):
			for x in range(-reach, reach + 1):
				var here := cell + Vector2i(x, y)
				if maxi(absi(x), absi(y)) == reach and _grid.is_in_boundsv(here) and not _grid.is_point_solid(here):
					return here
	return cell


func _roam(herd: Herd, delta: float) -> void:
	var type: Dictionary = herd.type
	var path := herd.path
	var near := herd.near
	var arrived := 0
	var straggler := 0
	for i in herd.at.size():
		var at := herd.at[i]
		var goal := herd.goal[i]
		var pace := 0.0
		if herd.fleeing and _now >= herd.wait[i]:
			var is_tight := _now < herd.tight[i]
			var slot := Vector2.ZERO if is_tight else herd.slot[i] * 0.55
			var reach := 1.5 if is_tight else 5.0
			while herd.step[i] < path.size() and at.distance_to(path[herd.step[i]] + slot) < reach:
				herd.step[i] += 1
			if herd.step[i] < path.size():
				goal = path[herd.step[i]] + slot
				if not _is_open(goal):
					goal = path[herd.step[i]]
					if at.distance_to(goal) < 5.0:
						herd.step[i] += 1
			pace = type.run * (0.92 + 0.16 * fposmod(herd.tone[i] * 37.0, 1.0))
			if herd.step[i] >= path.size() and at.distance_to(goal) < 9.0:
				pace *= 0.45
			if at.distance_to(goal) < 1.5:
				pace = 0.0
				arrived += 1
		elif not herd.fleeing:
			if _now > herd.next[i]:
				herd.next[i] = _now + _random.randf_range(3.0, 9.0)
				herd.low[i] = int(_random.randf() < 0.72)
				if _random.randf() < 0.4:
					var stroll: Vector2 = herd.place + herd.slot[i] + Vector2.from_angle(_random.randf() * TAU) * _random.randf() * 5.0
					if _is_open(stroll):
						herd.goal[i] = stroll
			if at.distance_to(goal) > 0.6:
				pace = type.walk
		var way := (goal - at).normalized() if pace > 0.0 else Vector2.ZERO
		var aside := Vector2.ZERO
		for threat in near:
			var gap := at - threat
			if gap.length_squared() < 196.0:
				# Der nächste Schritt führt auch an dem vorbei, was ihnen den Weg abschneidet.
				aside += gap.normalized() * (1.0 - gap.length() / 14.0) * 2.5
				pace = maxf(pace, type.run * 1.35)
		herd.speed[i] = move_toward(herd.speed[i], pace, delta * (type.run * 1.6 if pace > herd.speed[i] else type.run))
		way = (way + aside).normalized()
		if way != Vector2.ZERO:
			var next: Vector2 = at + way * herd.speed[i] * delta
			if not _is_open(next):
				next = _around(at, way, herd.speed[i] * delta)
				herd.tight[i] = _now + 2.0
			herd.facing[i] = rotate_toward(herd.facing[i], -way.angle(), delta * (7.0 if herd.fleeing else 2.0))
			at = next
		for threat in near:
			if at.distance_to(threat) < ROOM:
				at = at.move_toward(_way_out(at, threat), delta * 90.0)
		herd.at[i] = at
		_move_legs(herd, i, delta)
		if herd.fleeing and pace > 0.0:
			straggler = i
	if herd.fleeing and arrived == herd.at.size():
		herd.fleeing = false
	elif herd.fleeing and _now > herd.since + PATIENCE:
		# Einer findet nicht hin, etwa weil er auf der falschen Seite eines Felsens stand.
		herd.since = _now
		var shown := path.size()
		herd.path = _grid.get_point_path(_open_cell(herd.at[straggler]), _open_cell(herd.place), true)
		for i in herd.at.size():
			herd.step[i] = herd.path.size() if herd.step[i] >= shown and i != straggler else 0


## Nächste freie Stelle mit genug Abstand zu etwas, das schon fast über ihm ist
func _way_out(at: Vector2, threat: Vector2) -> Vector2:
	var out := (at - threat).normalized() if at.distance_to(threat) > 0.01 else Vector2.RIGHT
	for reach: float in [ROOM + 0.5, ROOM * 1.8]:
		for turn: float in [0.0, 0.5, -0.5, 1.0, -1.0, 1.6, -1.6, 2.3, -2.3, PI]:
			var spot := threat + out.rotated(turn) * reach
			if _is_open(spot):
				return spot
	return at


## Weicht aus, bis die Richtung frei ist.
func _around(at: Vector2, way: Vector2, reach: float) -> Vector2:
	for turn: float in [0.6, -0.6, 1.2, -1.2, 1.9, -1.9]:
		var next := at + way.rotated(turn) * reach
		if _is_open(next):
			return next
	# Steht es schon, wo es nicht hingehört, geht es auf dem kürzesten Weg heraus.
	return at if _is_open(at) else at.move_toward(_grid.get_point_position(_open_cell(at)), reach)


func _move_legs(herd: Herd, i: int, delta: float) -> void:
	var type: Dictionary = herd.type
	var share: float = herd.speed[i] / type.run
	var wanted := 0.0 if herd.speed[i] < 0.1 else clampf(0.28 + share * 0.75, 0.0, 1.0)
	herd.stride[i] = move_toward(herd.stride[i], wanted, delta * 3.0)
	herd.phase[i] = fposmod(herd.phase[i] + herd.speed[i] / (type.gait * lerpf(0.42, 1.0, share)) * TAU * delta, TAU)
	herd.graze[i] = move_toward(herd.graze[i], float(herd.low[i]) if herd.speed[i] < 0.1 else 0.0, delta * 1.6)


func _fly(herd: Herd, delta: float) -> void:
	var type: Dictionary = herd.type
	var is_away := herd.lead.distance_to(herd.place) > 4.0
	if herd.fleeing:
		herd.lead = herd.lead.move_toward(herd.place, type.run * 0.85 * delta)
	var landed := 0
	for i in herd.at.size():
		var at := herd.at[i]
		var ground := _field.terrain.at(at.x, at.y)
		if not herd.fleeing or _now < herd.wait[i]:
			# Am Boden picken sie und hüpfen ab und zu ein Stück weiter.
			if _now > herd.next[i]:
				herd.next[i] = _now + _random.randf_range(0.6, 4.0)
				herd.low[i] = int(_random.randf() < 0.5)
				if _random.randf() < 0.3 and at.distance_to(herd.place + herd.slot[i]) < 3.0:
					herd.facing[i] += _random.randf_range(-1.2, 1.2)
					herd.at[i] = at + Vector2.from_angle(-herd.facing[i]) * 0.3
			herd.stride[i] = move_toward(herd.stride[i], 0.0, delta * 4.0)
			continue
		var slot := herd.slot[i]
		var goal: Vector2 = herd.lead + slot.rotated(_now * 0.7) * 1.3 if is_away else herd.place + slot
		var height := lerpf(HEIGHT.x, HEIGHT.y, fposmod(herd.tone[i] * 53.0, 1.0)) if is_away else 0.0
		var way := goal - at
		var limit: float = type.run * 1.25
		if not is_away and herd.height[i] < 3.0:
			limit = 4.0
		herd.speed[i] = move_toward(herd.speed[i], minf(way.length() * 1.6, limit), delta * 16.0)
		if way.length() > 0.05:
			herd.at[i] = at + way.normalized() * minf(herd.speed[i] * delta, way.length())
			herd.facing[i] = rotate_toward(herd.facing[i], -way.angle(), delta * 4.5)
		# Erst über dem Ziel geht es hinunter.
		if is_away or way.length() < 14.0:
			herd.height[i] = move_toward(herd.height[i], height, delta * (CLIMB if height > herd.height[i] else CLIMB * 0.8))
		var is_down: bool = not is_away and herd.height[i] <= 0.01 and way.length() < 0.6
		landed += int(is_down)
		herd.stride[i] = move_toward(herd.stride[i], 0.0 if is_down else 1.0, delta * 5.0)
		herd.phase[i] = fposmod(herd.phase[i] + delta * (17.0 if height > herd.height[i] else 11.0), TAU)
		herd.low[i] = 0
		if _field.is_wet(Vector3(at.x, ground, at.y)):
			herd.height[i] = maxf(herd.height[i], Battlefield.WATER_LEVEL + 1.0 - ground)
	if herd.fleeing and landed == herd.at.size():
		herd.fleeing = false


func _show(herd: Herd, i: int) -> void:
	var at := herd.at[i]
	var turned := Basis(Vector3.UP, herd.facing[i])
	var ground := _field.terrain.at(at.x, at.y)
	if not herd.flies:
		# Am Hang steht der Rumpf schräg.
		var ahead := turned.x
		var rise := _field.terrain.at(at.x + ahead.x, at.y + ahead.z) - _field.terrain.at(at.x - ahead.x, at.y - ahead.z)
		turned = turned * Basis(Vector3.BACK, atan(rise / 2.0) * 0.8)
	else:
		# Pickt der ganze Vogel, sieht man es auch von oben.
		herd.graze[i] = move_toward(herd.graze[i], float(herd.low[i]), 0.12)
		turned = turned * Basis(Vector3.BACK, -0.75 * herd.graze[i])
	var crowd := _crowds[herd.model[i]].multimesh
	var pose := Transform3D(turned.scaled(Vector3.ONE * herd.type.size), Vector3(at.x, ground + herd.height[i], at.y))
	crowd.set_instance_transform(herd.index[i], pose)
	crowd.set_instance_custom_data(herd.index[i], Color(herd.phase[i], herd.stride[i], 0.0 if herd.flies else herd.graze[i], herd.tone[i]))
