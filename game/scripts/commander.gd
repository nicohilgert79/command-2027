# SPDX-License-Identifier: GPL-3.0-or-later
class_name Commander
extends Control
## Auswahl und Befehle mit Maus und Tastatur, dazu Auswahlrahmen und Zustandsbalken.

## Etwas ist geschehen, das man hören soll: "select", "order", "place" oder "deny".
signal acted(what: String)

const DRAG_THRESHOLD := 8.0
## So weit muss man die Maus in Metern ziehen, damit sich ein neues Gebäude dreht.
const TURN_THRESHOLD := 7.0
const PICK_RADIUS := 34.0
const LINE_COLOR := Color(0.75, 1.0, 0.7)
const GOLD := Color(1.0, 0.82, 0.36)
## So schnell hintereinander gedrückt springt die Ziffer einer Gruppe auch zu ihr.
const DOUBLE_PRESS_MSEC := 400
## Ab dieser Entfernung der Kamera tragen Einheiten Punkte in der Farbe ihres Spielers.
const MARK_DISTANCE := Vector2(135.0, 190.0)
const HIDDEN := preload("res://assets/icons/hidden.svg")
const REPAIR := preload("res://assets/icons/work.svg")
const TREATMENT := preload("res://assets/icons/care.svg")
const BOLD := preload("res://assets/fonts/BarlowSemiCondensed-Bold.ttf")

var player := 0
var camera: RtsCamera
var world: WorldView
var simulation: RtsSimulation
var ghost: BuildGhost

var enabled := false:
	set(value):
		enabled = value
		if not value:
			cancel()

## Der nächste Linksklick ist ein Angriffsmarsch.
var attack_move := false:
	set(value):
		attack_move = value
		_update_cursor()

## Gebäudetyp, für den gerade ein Bauplatz gesucht wird, sonst -1.
var placing := -1:
	set(value):
		placing = value
		attack_move = false
		_anchor = Vector2.INF
		if value >= 0:
			aiming = -1
		if ghost and value < 0:
			ghost.hide()

## Waffe eines Schlags, für den gerade ein Ziel gesucht wird, sonst -1.
var aiming := -1:
	set(value):
		aiming = value
		if value >= 0:
			placing = -1
		_update_cursor()

## Bauplatz unter der Maus aus `RtsSimulation.placement`: `position`, `rotation` und `problem`.
var _spot := {}
## Seite des Tors für das nächste Gebäude, zählt wie `facing` in `RtsSimulation.structures`.
var _facing := 0
## Hier wurde die Maustaste gedrückt. Solange sie unten ist, dreht Ziehen das Gebäude.
var _anchor := Vector2.INF
var _drag_start := Vector2.ZERO
var _dragging := false
## Nummer der Gruppe je Einheit. Jede gehört höchstens zu einer.
var _groups: Dictionary[int, int] = {}
var _last_group := 0
var _last_group_press := 0
## Angekündigte Schläge: `at`, `radius`, `color` und die Restzeit `left` in Sekunden.
var _warnings: Array[Dictionary] = []


func reset() -> void:
	_groups.clear()
	_warnings.clear()
	_dragging = false
	cancel()


## Bricht die Suche nach einem Bauplatz oder Ziel ab.
func cancel() -> void:
	placing = -1
	aiming = -1


func selection() -> Array[VehicleView]:
	return _filter(world.vehicles.values(), func(v: VehicleView) -> bool: return v.selected)


## Zahl der eigenen Einheiten, Transportflugzeuge zählen nicht.
func unit_count() -> int:
	return _mine().size()


## Das ausgewählte Gebäude oder null.
func selected_structure() -> StructureView:
	for view: StructureView in world.structures.values():
		if view.selected:
			return view
	return null


## Beginnt die Suche nach einem Bauplatz.
func place(kind: int) -> void:
	placing = kind
	var type := world.structure_types[kind]
	ghost.show_model(world.structure_model(kind, player), type.size.y, type.has_gate)
	_update_ghost()


## Beginnt die Suche nach dem Ziel eines Schlags, ein zweites Mal bricht sie ab.
func aim(weapon: int) -> void:
	aiming = weapon if weapon != aiming else -1


## Zeigt am Boden, wo ein Schlag einschlagen wird.
func warn(at: Vector2, weapon: int, own: bool) -> void:
	_warnings.append({at = at, radius = _reach(weapon), color = LINE_COLOR if own else Color(1.0, 0.35, 0.25), left = 8.0})


## Ein Geschoss ist eingeschlagen, die Ankündigung dort hat sich erledigt.
func landed(at: Vector2) -> void:
	for warning in _warnings:
		if at.distance_to(warning.at) <= warning.radius:
			warning.left = minf(warning.left, 0.5)


## Befehl an die Auswahl für einen Punkt am Boden: Sammelpunkt, Angriffsmarsch oder Fahrt.
func order_to(to: Vector2) -> void:
	var own := selected_structure()
	if aiming >= 0:
		_strike(to)
	elif own:
		simulation.order_rally(player, own.id, to)
		acted.emit("order")
	elif not selection().is_empty():
		simulation.order_move(player, _ids(selection()), to, attack_move)
		acted.emit("order")
	attack_move = false


## Der nächste Linksklick wird ein Angriffsmarsch, wenn jemand Bewaffnetes ausgewählt ist.
func prepare_attack_move() -> void:
	attack_move = not _ids(selection(), "armed").is_empty()


## Schaltet die Auto-Reparatur der gewählten Pioniere.
func tend(on: bool) -> void:
	simulation.order_tend(player, _ids(selection(), "builds"), on)
	acted.emit("order")


func stop() -> void:
	simulation.order_stop(player, _ids(selection()))


## Behält von der Auswahl nur Einheiten dieses Typs.
func narrow(kind: int) -> void:
	_select(_filter(selection(), func(v: VehicleView) -> bool: return v.kind == kind), false)


## Wählt nur diese Einheit aus.
func pick(unit: VehicleView) -> void:
	_select([unit], false)


func _process(delta: float) -> void:
	if enabled:
		for warning in _warnings:
			warning.left -= delta
		_warnings = _warnings.filter(func(warning: Dictionary) -> bool: return warning.left > 0.0)
	if enabled and placing >= 0:
		if _ids(selection(), "builds").is_empty():
			placing = -1
		else:
			_update_ghost()
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and _anchor != Vector2.INF:
		_turn((event as InputEventMouseMotion).position)
	var button := event as InputEventMouseButton
	if button and enabled:
		if button.button_index == MOUSE_BUTTON_LEFT:
			_left_button(button)
			accept_event()
		elif button.button_index == MOUSE_BUTTON_RIGHT and button.pressed:
			if attack_move or placing >= 0 or aiming >= 0:
				cancel()
			else:
				_order_at(button.position)
			accept_event()


func _unhandled_key_input(event: InputEvent) -> void:
	if not enabled or event.is_echo() or not event.is_pressed():
		return
	if event.is_action("order_attack_move"):
		prepare_attack_move()
	elif event.is_action("order_stop"):
		stop()
	elif event.is_action("select_all"):
		_select(_armed(_mine()), false)
	elif event.is_action("development") and placing >= 0:
		# Im Uhrzeigersinn. Die Entwicklung öffnet dieselbe Taste erst wieder nach dem Bauen.
		_facing = (_facing + 1) % 4
		get_viewport().set_input_as_handled()
	elif event.is_action("menu") and (placing >= 0 or aiming >= 0):
		cancel()
		get_viewport().set_input_as_handled()
	else:
		_group_key(event as InputEventKey)


func _left_button(button: InputEventMouseButton) -> void:
	if button.pressed:
		if placing >= 0:
			_anchor = _ground(button.position)
			return
		if aiming >= 0:
			_strike(_ground(button.position))
			return
		if attack_move:
			attack_move = false
			simulation.order_move(player, _ids(selection()), _ground(button.position), true)
			acted.emit("order")
			return
		_dragging = true
		_drag_start = button.position
		if button.double_click:
			_dragging = false
			var clicked := _vehicle_at(button.position)
			if clicked and clicked.player == player:
				_select(_filter(_mine(), func(v: VehicleView) -> bool:
					return v.kind == clicked.kind and _is_on_screen(v)), button.shift_pressed)
	elif _anchor != Vector2.INF:
		_turn(button.position)
		_update_ghost()
		_build(button.shift_pressed)
	elif _dragging:
		_dragging = false
		var area := Rect2(_drag_start, button.position - _drag_start).abs()
		if area.size.length() > DRAG_THRESHOLD:
			_select(_armed(_filter(_mine(), func(v: VehicleView) -> bool:
				return _is_on_screen(v) and area.has_point(_screen_position(v)))), button.shift_pressed)
		else:
			_click(button.position, button.shift_pressed)


func _click(at: Vector2, add: bool) -> void:
	var vehicle := _vehicle_at(at)
	if vehicle and vehicle.player == player:
		_select([vehicle], add)
		return
	var structure := _structure_at(at)
	_select([], add)
	if structure and structure.player == player and not add:
		structure.selected = true
		acted.emit("select")


func _order_at(at: Vector2) -> void:
	var structure := _structure_at(at)
	var own := selected_structure()
	if own:
		simulation.order_rally(player, own.id, _ground(at))
		acted.emit("order")
		return
	var units := selection()
	if units.is_empty():
		return
	acted.emit("order")
	var target: EntityView = _vehicle_at(at)
	var pipe := _hit(world.pipes.values(), at)
	if not target:
		target = structure if structure else pipe
	if target and target.player != player:
		simulation.order_attack(player, _ids(units), target.id)
		return

	# Pioniere und Transporter arbeiten am angeklickten Gebäude, der Rest fährt nur hin.
	var others := _ids(units)
	var depot := _depot_at(at)
	if depot or (structure and structure.type.takes_supplies):
		simulation.order_supply(player, _ids(units, "hauls"), depot.id if depot else structure.id)
		others = _without(others, _ids(units, "hauls"))
	var site: EntityView = structure if structure else pipe
	if site:
		simulation.order_work(player, _ids(units, "builds"), site.id)
		others = _without(others, _ids(units, "builds"))
	if not others.is_empty():
		simulation.order_move(player, others, _ground(at), false)


func _build(again: bool) -> void:
	_anchor = Vector2.INF
	if _spot.problem:
		acted.emit("deny")
		return
	simulation.order_build(player, _ids(selection(), "builds"), placing, _spot.position, _facing)
	acted.emit("place")
	if not again:
		placing = -1


func _strike(at: Vector2) -> void:
	if simulation.strike_problem(player, aiming, at):
		acted.emit("deny")
		return
	simulation.order_strike(player, aiming, at)
	acted.emit("order")
	aiming = -1


## So weit um das Ziel herum kann ein Schlag treffen.
func _reach(weapon: int) -> float:
	return world.weapon_types[weapon].splash + world.weapon_types[weapon].scatter


func _update_cursor() -> void:
	mouse_default_cursor_shape = CURSOR_CROSS if attack_move or aiming >= 0 else CURSOR_ARROW


func _update_ghost() -> void:
	var at := _anchor if _anchor != Vector2.INF else _ground(get_local_mouse_position())
	_spot = simulation.placement(player, placing, at, _facing)
	ghost.place(world.battlefield.ground(_spot.position.x, _spot.position.y), _spot.rotation, _spot.problem.is_empty())


## Richtet das Tor des neuen Gebäudes auf die Maus aus, sobald sie weit genug gezogen ist.
func _turn(mouse: Vector2) -> void:
	var way := _ground(mouse) - _anchor
	if way.length() < TURN_THRESHOLD:
		return
	if absf(way.x) > absf(way.y):
		_facing = 3 if way.x > 0.0 else 1
	else:
		_facing = 0 if way.y > 0.0 else 2


## Strg+1 bis 9 merkt sich die Auswahl, die Ziffer allein ruft sie ab, zweimal kurz hintereinander
## springt sie zur Gruppe.
func _group_key(key: InputEventKey) -> void:
	var number := key.physical_keycode - KEY_0
	if number < 1 or number > 9:
		return
	if key.ctrl_pressed:
		_remember_group(number)
		return
	var members := _filter(_mine(), func(v: VehicleView) -> bool: return group_of(v) == number)
	if members.is_empty():
		return
	_select(members, false)
	var now := Time.get_ticks_msec()
	if number == _last_group and now - _last_group_press < DOUBLE_PRESS_MSEC:
		_look_at(members)
	_last_group = number
	_last_group_press = now


## Die Auswahl wird die Gruppe `number`. Ohne Auswahl bleibt die alte bestehen.
func _remember_group(number: int) -> void:
	var members := selection()
	if members.is_empty():
		return
	for id: int in _groups.keys():
		if _groups[id] == number or not world.vehicles.has(id):
			_groups.erase(id)
	for vehicle in members:
		_groups[vehicle.id] = number
	acted.emit("select")


## Nummer der Gruppe einer Einheit, 0 ohne Gruppe.
func group_of(vehicle: VehicleView) -> int:
	return _groups.get(vehicle.id, 0)


## Springt zu der Einheit, die der Mitte der Gruppe am nächsten ist. Die Mitte selbst könnte zwischen
## zwei weit entfernten Teilen liegen.
func _look_at(members: Array[VehicleView]) -> void:
	var middle := Vector3.ZERO
	for vehicle in members:
		middle += vehicle.position / members.size()
	var nearest := members[0]
	for vehicle in members:
		if vehicle.position.distance_squared_to(middle) < nearest.position.distance_squared_to(middle):
			nearest = vehicle
	camera.jump_to(Vector2(nearest.position.x, nearest.position.z))


func _select(picked: Array[VehicleView], add: bool) -> void:
	for vehicle in _mine():
		vehicle.selected = vehicle in picked or (add and vehicle.selected)
	for structure: StructureView in world.structures.values():
		structure.selected = false
	if not picked.is_empty():
		acted.emit("select")


func _mine() -> Array[VehicleView]:
	return _filter(world.vehicles.values(), _is_ours)


## Transportflugzeuge fliegen nach Plan, niemand kann sie auswählen.
func _is_ours(vehicle: VehicleView) -> bool:
	return vehicle.player == player and not vehicle is TransportView


## Nur die bewaffneten Fahrzeuge, damit ein Rahmen keine Transporter von der Arbeit abzieht.
## Sind keine bewaffneten dabei, bleiben alle.
func _armed(from: Array[VehicleView]) -> Array[VehicleView]:
	var armed := _filter(from, func(v: VehicleView) -> bool: return v.type.armed)
	return from if armed.is_empty() else armed


func _filter(from: Array, condition: Callable) -> Array[VehicleView]:
	var result: Array[VehicleView] = []
	result.assign(from.filter(condition))
	return result


## Kennungen der Fahrzeuge, auf Wunsch nur solche mit der Eigenschaft `trait_name` im Typ.
func _ids(from: Array[VehicleView], trait_name := "") -> PackedInt32Array:
	var ids := PackedInt32Array()
	for vehicle in from:
		if trait_name.is_empty() or vehicle.type[trait_name]:
			ids.append(vehicle.id)
	return ids


func _without(ids: PackedInt32Array, removed: PackedInt32Array) -> PackedInt32Array:
	return PackedInt32Array(Array(ids).filter(func(id: int) -> bool: return id not in removed))


func _vehicle_at(at: Vector2) -> VehicleView:
	var best: VehicleView = null
	var best_distance := PICK_RADIUS
	for vehicle: VehicleView in world.vehicles.values():
		if vehicle is TransportView and vehicle.player == player:
			continue
		var distance := _screen_position(vehicle).distance_to(at)
		if _is_on_screen(vehicle) and distance < best_distance:
			best = vehicle
			best_distance = distance
	return best


func _structure_at(at: Vector2) -> StructureView:
	return _hit(world.structures.values(), at) as StructureView


func _depot_at(at: Vector2) -> DepotView:
	return _hit(world.depots.values(), at) as DepotView


## Getroffenes Gebäude oder Lager, das der Kamera am nächsten ist.
func _hit(views: Array, at: Vector2) -> EntityView:
	var origin := camera.camera.project_ray_origin(at)
	var direction := camera.camera.project_ray_normal(at)
	var hits := views.filter(func(view: EntityView) -> bool: return view.is_hit_by(origin, direction))
	hits.sort_custom(func(a: EntityView, b: EntityView) -> bool:
		return a.position.distance_to(origin) < b.position.distance_to(origin))
	return hits[0] if hits else null


func _ground(at: Vector2) -> Vector2:
	var point := camera.ground_point(at)
	return Vector2(point.x, point.z)


## Einheitentyp, für den die Hinweise zum Boden gelten sollen: der erste ausgewählte, der nicht
## fliegt, oder -1.
func grounded_kind() -> int:
	for vehicle in selection():
		if not vehicle.type.flies:
			return vehicle.kind
	return -1


## Ort unter der Maus, `Vector2.INF` über Bedienfeldern.
func pointed_at() -> Vector2:
	if not enabled or placing >= 0 or aiming >= 0 or get_viewport().gui_get_hovered_control() != self:
		return Vector2.INF
	return _ground(get_local_mouse_position())


func _is_on_screen(view: EntityView) -> bool:
	return camera.camera.is_position_in_frustum(view.global_position)


func _screen_position(view: EntityView) -> Vector2:
	return camera.camera.unproject_position(view.global_position + Vector3.UP)


func _draw() -> void:
	if not enabled:
		return
	_draw_marks()
	for vehicle: VehicleView in world.vehicles.values():
		if (vehicle.selected or vehicle.health < 1.0) and _is_on_screen(vehicle):
			_draw_bar(vehicle.global_position + Vector3.UP * 5.0, 44.0, vehicle.health, health_color(vehicle.health))
		if vehicle.rank > 0 and _is_on_screen(vehicle):
			_draw_rank(camera.camera.unproject_position(vehicle.global_position + Vector3.UP * 5.0) + Vector2(30.0, 7.0), vehicle.rank)
		if group_of(vehicle) > 0 and _is_on_screen(vehicle):
			_draw_group(camera.camera.unproject_position(vehicle.global_position + Vector3.UP * 5.0) + Vector2(-32.0, 2.5), group_of(vehicle))
		if vehicle.concealed and vehicle.player == player and _is_on_screen(vehicle):
			var top := camera.camera.unproject_position(vehicle.global_position + Vector3.UP * 5.0)
			draw_circle(top + Vector2(0.0, -16.0), 13.0, Color(0, 0, 0, 0.55), true, -1.0, true)
			draw_texture_rect(HIDDEN, Rect2(top + Vector2(-10.0, -26.0), Vector2(20, 20)), false, LINE_COLOR)
		if vehicle.mending > 0.0 and _is_on_screen(vehicle):
			_draw_care(vehicle)
	for structure: StructureView in world.structures.values():
		if _is_on_screen(structure):
			_draw_structure(structure)
	for pipe: PipeView in world.pipes.values():
		if pipe.health < 1.0 and pipe.is_complete() and pipe.state.visible and _is_on_screen(pipe):
			_draw_bar(pipe.global_position + Vector3.UP * 2.0, 34.0, pipe.health, health_color(pipe.health))
	_draw_care_radius()
	if placing >= 0 and world.structure_types[placing].income > 0:
		for field: Vector2 in world.oil_fields:
			_draw_circle_on_ground(field, 12.0, Color(1.0, 0.86, 0.4, 0.8))
	if placing >= 0:
		var beside := get_local_mouse_position() + Vector2(18, -10)
		if _spot.problem:
			_draw_text(beside, _spot.problem, Color(1.0, 0.55, 0.45))
		_draw_text(beside + Vector2(0, 20), "Ziehen oder %s: drehen" % ActionButton.key_name(KEY_R), Color(0.85, 0.9, 0.82, 0.75))
	for warning in _warnings:
		var pulse := 0.6 + 0.4 * sin(warning.left * 9.0)
		_draw_circle_on_ground(warning.at, warning.radius, Color(warning.color, pulse * minf(warning.left, 1.0)))
	if aiming >= 0:
		var at := _ground(get_local_mouse_position())
		var problem := simulation.strike_problem(player, aiming, at)
		_draw_circle_on_ground(at, _reach(aiming), Color(1.0, 0.5, 0.4) if problem else Color(1.0, 0.86, 0.4))
		if problem:
			_draw_text(get_local_mouse_position() + Vector2(18, -10), problem, Color(1.0, 0.55, 0.45))
	if _dragging:
		var area := Rect2(_drag_start, get_local_mouse_position() - _drag_start).abs()
		draw_rect(area, Color(LINE_COLOR, 0.12))
		draw_rect(area, Color(LINE_COLOR, 0.9), false, 1.5)


## Weit herausgezoomt sind die Farbstreifen der Einheiten nicht mehr zu erkennen. Dann zeigt ein Punkt,
## wem sie gehören: rund am Boden, eine Raute in der Luft.
func _draw_marks() -> void:
	var strength := smoothstep(MARK_DISTANCE.x, MARK_DISTANCE.y, camera.distance())
	if strength <= 0.0:
		return
	for vehicle: VehicleView in world.vehicles.values():
		if not _is_on_screen(vehicle):
			continue
		var at := camera.camera.unproject_position(vehicle.global_position + Vector3.UP * 2.0)
		var color := Color(EntityView.TEAM_COLORS[vehicle.player].lightened(0.15), strength)
		var dark := Color(0, 0, 0, 0.65 * strength)
		var corners := 4 if vehicle.type.flies else 12
		draw_colored_polygon(_polygon(at, 6.0, corners), dark)
		draw_colored_polygon(_polygon(at, 4.5, corners), color)


func _polygon(at: Vector2, radius: float, corners: int) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in corners:
		points.append(at + Vector2.from_angle(i * TAU / corners) * radius)
	return points


## Zeichen über einer Einheit, die gerade instand gesetzt oder behandelt wird.
func _draw_care(vehicle: VehicleView) -> void:
	var at := camera.camera.unproject_position(vehicle.global_position + Vector3.UP * 5.0) + Vector2(29.0 if vehicle.concealed else 0.0, -16.0)
	_draw_sign(at, vehicle.type.infantry)


## Schraubenschlüssel oder Äskulapstab, der leicht pulsiert
func _draw_sign(at: Vector2, is_treatment: bool, side := 19.0) -> void:
	draw_circle(at, side * 0.63, Color(0.04, 0.3, 0.16, 0.85) if is_treatment else Color(0, 0, 0, 0.6), true, -1.0, true)
	side += 2.0 * sin(Time.get_ticks_msec() * 0.006)
	draw_texture_rect(TREATMENT if is_treatment else REPAIR, Rect2(at - Vector2.ONE * side / 2.0, Vector2.ONE * side), false, Color.WHITE if is_treatment else GOLD)


## So weit helfen die Werkstatt oder das Lazarett, das ausgewählt ist oder gerade geplant wird.
func _draw_care_radius() -> void:
	var color := Color(0.6, 0.95, 0.8, 0.75)
	if placing >= 0:
		var type := world.structure_types[placing]
		if type.care_radius > 0.0:
			_draw_circle_on_ground(_spot.position, type.care_radius + type.size.x / 2.0, color, false)
	var structure := selected_structure()
	var care := structure.care() if structure else {}
	if care:
		_draw_circle_on_ground(Vector2(structure.position.x, structure.position.z), care.care_radius + structure.type.size.x / 2.0, color, false)


func _draw_structure(structure: StructureView) -> void:
	if not structure.state.visible:
		return
	var top := structure.global_position + Vector3.UP * 10.0
	if structure.selected or structure.health < 1.0 and structure.is_complete():
		_draw_bar(top, 90.0, structure.health, health_color(structure.health))
	if not structure.is_complete():
		_draw_bar(top, 90.0, structure.state.built, Color(0.95, 0.75, 0.25))
	if structure.mending > 0.0:
		_draw_sign(camera.camera.unproject_position(top) + Vector2(0.0, -24.0), false, 27.0)
	if structure.selected and structure.state.has_rally:
		var rally := world.battlefield.ground(structure.state.rally.x, structure.state.rally.y)
		var gate: Vector3 = structure.global_position + structure.global_basis.z * structure.type.size.y / 2.0
		if _in_front(rally) and _in_front(gate):
			var end := camera.camera.unproject_position(rally)
			draw_dashed_line(camera.camera.unproject_position(gate), end, LINE_COLOR, 2.0, 8.0)
			draw_circle(end, 6.0, LINE_COLOR)


## Kreis, der dem Gelände folgt, bei Zielen mit Fadenkreuz.
func _draw_circle_on_ground(at: Vector2, radius: float, color: Color, cross := true) -> void:
	var points := PackedVector2Array()
	for i in 49:
		var spot := at + Vector2.from_angle(i * TAU / 48.0) * radius
		var ground := world.battlefield.ground(spot.x, spot.y) + Vector3.UP * 0.3
		if not _in_front(ground):
			return
		points.append(camera.camera.unproject_position(ground))
	draw_colored_polygon(points.slice(1), Color(color, color.a * 0.12))
	draw_polyline(points, Color(0, 0, 0, color.a * 0.5), 5.0, true)
	draw_polyline(points, color, 2.5, true)
	for i in 4 if cross else 0:
		var way := Vector2.from_angle(i * TAU / 4.0) * radius
		var ends := PackedVector2Array()
		for share: float in [0.72, 1.18]:
			var spot := at + way * share
			ends.append(camera.camera.unproject_position(world.battlefield.ground(spot.x, spot.y) + Vector3.UP * 0.3))
		draw_line(ends[0], ends[1], color, 2.5, true)


func _in_front(point: Vector3) -> bool:
	return not camera.camera.is_position_behind(point)


## Ein Winkel je Rang, der oberste sitzt auf `at`.
func _draw_rank(at: Vector2, rank: int) -> void:
	for i in rank:
		var tip := at - Vector2(0.0, i * 5.0)
		var angle := PackedVector2Array([tip + Vector2(-6.0, 0.0), tip + Vector2(0.0, -5.0), tip + Vector2(6.0, 0.0)])
		draw_polyline(angle, Color(0, 0, 0, 0.8), 5.0, true)
		draw_polyline(angle, GOLD, 2.5, true)


## Nummer der Gruppe als kleines Schild, `at` ist seine Mitte.
func _draw_group(at: Vector2, number: int) -> void:
	const SIZE := Vector2(13.0, 16.0)
	draw_rect(Rect2(at - SIZE / 2.0, SIZE), Color(0, 0, 0, 0.6))
	draw_string(BOLD, at + Vector2(-SIZE.x / 2.0, 4.5), str(number), HORIZONTAL_ALIGNMENT_CENTER, SIZE.x, 13, LINE_COLOR)


static func health_color(health: float) -> Color:
	return Color(0.85, 0.2, 0.15).lerp(Color(0.45, 0.85, 0.35), health)


func _draw_bar(at: Vector3, width: float, share: float, color: Color) -> void:
	var top := camera.camera.unproject_position(at)
	var bar := Rect2(top - Vector2(width / 2.0, 0.0), Vector2(width, 5.0))
	draw_rect(bar.grow(1.0), Color(0, 0, 0, 0.65))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * share, bar.size.y)), color)


func _draw_text(at: Vector2, text: String, color: Color) -> void:
	var font := get_theme_default_font()
	draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, 6, Color(0, 0, 0, 0.8))
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, color)
