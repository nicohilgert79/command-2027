# SPDX-License-Identifier: GPL-3.0-or-later
class_name Commander
extends Control
## Auswahl und Befehle mit Maus und Tastatur, dazu Auswahlrahmen und Zustandsbalken.

## Etwas ist geschehen, das man hören soll: "select", "order", "place" oder "deny".
## `what` ist ein Ton aus `Sounds.SIGNALS`. `occasion` ist der Anlass, zu dem `units` antworten, oder eine Meldung
## aus `Speech.REPORTS`.
signal acted(what: String, occasion: String, units: Array)
## Alt und Klick: Diese Stelle möchte der Spieler seinen Verbündeten zeigen.
signal mark_requested(at: Vector2)

## Befehle, die auf ein Ziel warten: Der nächste Linksklick gibt es an.
enum Mission { NONE, ATTACK, PATROL, ESCORT }
## Was ein Klick an einer Stelle täte. Danach richtet sich der Mauszeiger.
enum Act { NONE, SELECT, MOVE, ATTACK, BOMBARD, MARCH, ENTER, REPAIR, SUPPLY, PATROL, ESCORT, CAPTURE, RALLY, DENY }

## Zeigerform, unter der das Bild für diese Handlung angemeldet ist, sein Name in `assets/cursors` und
## der Punkt, mit dem er klickt. Die Formen selbst nutzt die Oberfläche sonst nicht.
const CURSORS: Dictionary[Act, Array] = {
	Act.SELECT: [CURSOR_POINTING_HAND, "select", Vector2(24, 24)],
	Act.MOVE: [CURSOR_MOVE, "move", Vector2(24, 24)],
	Act.ATTACK: [CURSOR_CROSS, "attack", Vector2(24, 24)],
	Act.BOMBARD: [CURSOR_CROSS, "attack", Vector2(24, 24)],
	Act.MARCH: [CURSOR_VSIZE, "march", Vector2(24, 24)],
	Act.ENTER: [CURSOR_DRAG, "enter", Vector2(4, 3)],
	Act.REPAIR: [CURSOR_CAN_DROP, "repair", Vector2(4, 3)],
	Act.SUPPLY: [CURSOR_WAIT, "supply", Vector2(4, 3)],
	Act.PATROL: [CURSOR_BUSY, "patrol", Vector2(24, 24)],
	Act.ESCORT: [CURSOR_HELP, "escort", Vector2(4, 3)],
	Act.CAPTURE: [CURSOR_FDIAGSIZE, "capture", Vector2(4, 3)],
	Act.RALLY: [CURSOR_BDIAGSIZE, "rally", Vector2(24, 24)],
	Act.DENY: [CURSOR_FORBIDDEN, "deny", Vector2(24, 24)],
}

## Was Pioniere zu einem Feldwerk sagen, je nach `form`. Alles andere ist ein Gebäude mit Fundament.
const WORKS: Dictionary[String, String] = {"minefield": "mine", "trench": "trench", "barrier": "barrier", "decoy": "decoy", "clearing": "clear"}
const DRAG_THRESHOLD := 8.0
## So lange ist zu sehen, was jemand zeigt.
const HINT_SECONDS := 8.0
## So weit muss man die Maus in Metern ziehen, damit sich ein neues Gebäude dreht.
const TURN_THRESHOLD := 7.0
const PICK_RADIUS := 34.0
## Kästchen für einen Schuss in Bildpunkten und die Lücke dazwischen
const SHOT := Vector2(4.0, 9.0)
const SHOT_GAP := 3.0
const LINE_COLOR := Color(0.75, 1.0, 0.7)
const GOLD := Color(1.0, 0.82, 0.36)
const RADAR_COLOR := Color(0.55, 0.85, 1.0)
const JAMMING_COLOR := Color(0.85, 0.7, 1.0)
## So schnell hintereinander gedrückt springt die Ziffer einer Gruppe auch zu ihr.
const DOUBLE_PRESS_MSEC := 400
## Ab dieser Entfernung der Kamera tragen Einheiten Punkte in der Farbe ihres Spielers.
const MARK_DISTANCE := Vector2(135.0, 190.0)
## So nah in Pixeln muss man an ein Fahrzeug klicken, damit Trupps einsteigen, statt daneben zu gehen.
const BOARD_RADIUS := 24.0
const CREW := preload("res://assets/icons/crew.svg")
## Zeichen je Art von Trupp, nach `category`
const SQUADS: Dictionary[String, Texture2D] = {
	"infantry": preload("res://assets/icons/squad_infantry.svg"),
	"anti_tank_team": preload("res://assets/icons/squad_anti_tank_team.svg"),
	"drone_team": preload("res://assets/icons/squad_drone_team.svg"),
	"attack_drone_team": preload("res://assets/icons/squad_attack_drone_team.svg"),
}
const HIDDEN := preload("res://assets/icons/hidden.svg")
const HOLD := preload("res://assets/icons/hold.svg")
const JAMMED := preload("res://assets/icons/jammed.svg")
const LOCATED := preload("res://assets/icons/located.svg")
const HOLD_FIRE := preload("res://assets/icons/hold_fire.svg")
const DECOY := preload("res://assets/icons/decoy.svg")
## Farben der Linien, die zeigen, was die Auswahl vorhat
const PLAN_COLORS: Dictionary[int, Color] = {
	RtsSimulation.ON_THE_WAY: LINE_COLOR,
	RtsSimulation.ON_PATROL: GOLD,
	RtsSimulation.ON_ESCORT: Color(0.62, 0.86, 1.0),
}
## Einheiten, deren Ziele nicht weiter auseinanderliegen, teilen sich eine Linie.
const SHARED_PLAN := 35.0
const REPAIR := preload("res://assets/icons/work.svg")
const TREATMENT := preload("res://assets/icons/care.svg")
const BOLD := preload("res://assets/fonts/BarlowSemiCondensed-Bold.ttf")

var player := 0
var camera: RtsCamera
var world: WorldView
var simulation: RtsSimulation
var ghost: BuildGhost

## Befehle gibt die linke Maustaste, die rechte hebt die Auswahl auf.
var left_orders := false
## Wann über nicht ausgewählten Einheiten und Gebäuden ein Balken steht
var bars := Settings.Bars.DAMAGED

var enabled := false:
	set(value):
		enabled = value
		if not value:
			cancel()

## Dafür wird gerade ein Ziel gesucht.
var mission := Mission.NONE

## Gebäudetyp, für den gerade ein Bauplatz gesucht wird, sonst -1.
var placing := -1:
	set(value):
		placing = value
		mission = Mission.NONE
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
			mission = Mission.NONE

## Bauplatz unter der Maus aus `RtsSimulation.placement`: `position`, `rotation` und `problem`.
var _spot := {}
## Geplante Linie aus `RtsSimulation.line_plan`, wenn gerade ein Graben oder Sperren gezogen werden
var _line := {}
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
## Stellen, die jemand zeigt: `at`, `color`, `title` und die Restzeit `left` in Sekunden
var _hints: Array[Dictionary] = []


func _ready() -> void:
	for act in CURSORS:
		var cursor := CURSORS[act]
		var picture: Texture2D = load("res://assets/cursors/%s.svg" % cursor[1])
		Input.set_custom_mouse_cursor(picture.get_image(), cursor[0], cursor[2])


func reset() -> void:
	_groups.clear()
	_warnings.clear()
	_hints.clear()
	_dragging = false
	cancel()


## Bricht die Suche nach einem Bauplatz oder Ziel ab.
func cancel() -> void:
	placing = -1
	aiming = -1
	mission = Mission.NONE


func selection() -> Array[VehicleView]:
	return _filter(world.vehicles.values(), func(v: VehicleView) -> bool: return v.selected)


## Zahl der eigenen Einheiten, Transportflugzeuge zählen nicht.
func unit_count(of: int) -> int:
	return world.vehicles.values().filter(func(view: VehicleView) -> bool: return view.player == of and not view is TransportView).size()


## Das ausgewählte Gebäude oder null.
func selected_structure() -> StructureView:
	for view: StructureView in world.structures.values():
		if view.selected:
			return view
	return null


## Das ausgewählte Haus, in dem eigene Trupps sitzen, oder null.
func selected_house() -> House:
	for house: House in world.houses.values():
		if house.selected:
			return house
	return null


## Beginnt die Suche nach einem Bauplatz.
func place(kind: int) -> void:
	placing = kind
	var type := world.structure_types[kind]
	if type.is_line:
		ghost.hide()
	else:
		ghost.show_model(world.structure_model(kind, player), type.size.y, type.has_gate)
	_update_ghost()


## Beginnt die Suche nach dem Ziel eines Schlags, ein zweites Mal bricht sie ab.
func aim(weapon: int) -> void:
	aiming = weapon if weapon != aiming else -1


## Zeigt am Boden, wo ein Schlag einschlagen wird.
func warn(at: Vector2, weapon: int, own: bool) -> void:
	_warnings.append({at = at, radius = reach_of(weapon), color = LINE_COLOR if own else Color(1.0, 0.35, 0.25), left = 8.0})


## Jemand zeigt diese Stelle.
func point_out(at: Vector2, color: Color, title: String) -> void:
	_hints.append({at = at, color = color, title = title, left = HINT_SECONDS})


func _draw_hints() -> void:
	for hint in _hints:
		var tip := world.battlefield.ground(hint.at.x, hint.at.y) + Vector3.UP * 1.5
		if camera.camera.is_position_behind(tip):
			continue
		var at := camera.camera.unproject_position(tip) + Vector2.UP * (8.0 + 7.0 * absf(sin(hint.left * 4.0)))
		var color := Color((hint.color as Color).lightened(0.2), minf(hint.left, 1.0))
		for ring: Array in [[Color(0, 0, 0, 0.6 * color.a), 3.0], [color, 0.0]]:
			var wide: float = ring[1]
			draw_colored_polygon(PackedVector2Array([at + Vector2(0, wide * 1.6), at + Vector2(-13 - wide, -20 - wide), at + Vector2(13 + wide, -20 - wide)]), ring[0])
		var width := BOLD.get_string_size(hint.title, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x
		draw_string_outline(BOLD, at + Vector2(-width / 2.0, -30), hint.title, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, 6, Color(0, 0, 0, 0.8 * color.a))
		draw_string(BOLD, at + Vector2(-width / 2.0, -30), hint.title, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, color)


## Ein Geschoss ist eingeschlagen, die Ankündigung dort hat sich erledigt.
func landed(at: Vector2) -> void:
	for warning in _warnings:
		if at.distance_to(warning.at) <= warning.radius:
			warning.left = minf(warning.left, 0.5)


## Befehl an die Auswahl für einen Punkt am Boden: Sammelpunkt, Fahrt oder was gerade ein Ziel sucht.
func order_to(to: Vector2) -> void:
	var own := selected_structure()
	if aiming >= 0:
		_strike(to)
	elif own:
		simulation.order_rally(player, own.id, to)
		_respond("order")
	elif mission != Mission.NONE:
		_fulfil(to, null, Input.is_key_pressed(KEY_SHIFT))
	elif not selection().is_empty():
		_send(_ids(selection()), to, false, Input.is_key_pressed(KEY_SHIFT))
		_respond("order", "move", selection())


## Der nächste Linksklick gibt das Ziel dieses Befehls an, ein zweites Mal bricht er ab.
func prepare(wanted: Mission) -> void:
	var able := not _ids(selection(), "armed" if wanted == Mission.ATTACK else "").is_empty()
	var chosen := wanted if able and wanted != mission else Mission.NONE
	cancel()
	mission = chosen


## Schaltet einen Dauerbefehl der Auswahl: `RtsSimulation.TENDS`, `HOLDS` oder `HOLDS_FIRE`.
func set_habit(habit: int, on: bool) -> void:
	simulation.order_habit(player, _ids(selection(), "builds" if habit == RtsSimulation.TENDS else "armed"), habit, on)
	_respond("order", "hold" if habit == RtsSimulation.HOLDS and on else "", selection())


func stop() -> void:
	simulation.order_stop(player, _ids(selection()))


## Zur nächsten Werkstatt, zum nächsten Lazarett oder Landeplatz.
func retreat() -> void:
	simulation.order_retreat(player, _ids(selection()))
	_respond("order", "retreat", selection())


## Nebelwerfer aller ausgewählten Fahrzeuge, die welche haben
func smoke() -> void:
	simulation.order_smoke(player, _ids(selection(), "has_smoke"))
	_respond("order", "smoke", _filter(selection(), func(v: VehicleView) -> bool: return v.type.has_smoke))


## Trupps verlassen die ausgewählten Fahrzeuge, den ausgewählten Bunker oder das ausgewählte Haus.
func unload() -> void:
	var carriers: Array[EntityView] = []
	carriers.assign(selection())
	if selected_structure():
		carriers.append(selected_structure())
	if selected_house():
		carriers.append(selected_house())
	for carrier in carriers:
		if world.crews.has(carrier.id):
			simulation.order_unload(player, carrier.id)
			_respond("order", "unload", world.crews[carrier.id])


## Nur dieser Trupp steigt aus.
func alight(squad: int) -> void:
	simulation.order_alight(player, squad)
	if world.vehicles.has(squad):
		_respond("order", "unload", [world.vehicles[squad]])


## Gibt den wartenden Befehl mit dem Ziel `to`. Beim Begleiten zählt die angeklickte Einheit `clicked`, beim
## Angriffsmarsch der Gegner dort: Wer ihn treffen kann, greift ihn an. Mit `more` wird es ein weiterer
## Wegpunkt, und der nächste Klick setzt noch einen.
func _fulfil(to: Vector2, clicked: EntityView, more: bool) -> void:
	var units := _ids(selection())
	match mission:
		Mission.ATTACK:
			if clicked:
				var able := _ids(_filter(selection(), func(v: VehicleView) -> bool: return _can_hit([v], clicked)))
				_attack(able, clicked, more)
				units = _without(units, able)
			if not units.is_empty():
				_send(units, to, true, more)
		Mission.PATROL:
			simulation.order_patrol(player, units, to, more)
		Mission.ESCORT:
			more = false
			var ward := clicked as VehicleView
			if not ward or not _is_friend(ward) or units == PackedInt32Array([ward.id]):
				_respond("deny", "deny", selection())
				return
			simulation.order_escort(player, units, ward.id)
	_respond("order", (Mission.find_key(mission) as String).to_lower(), selection())
	if not more:
		mission = Mission.NONE


## Lässt Einheiten dieses Ziel angreifen, mit `later` erst nach allem, was sie schon vorhaben.
func _attack(units: PackedInt32Array, target: EntityView, later: bool) -> void:
	if later:
		simulation.append_attack(player, units, target.id)
	else:
		simulation.order_attack(player, units, target.id)


## Schickt Einheiten los, mit `later` erst nach allem, was sie schon vorhaben.
func _send(units: PackedInt32Array, to: Vector2, attack: bool, later: bool) -> void:
	if later:
		simulation.append_move(player, units, to, attack)
	else:
		simulation.order_move(player, units, to, attack)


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
	for hint in _hints:
		hint.left -= delta
	_hints = _hints.filter(func(hint: Dictionary) -> bool: return hint.left > 0.0)
	if enabled and placing >= 0:
		if _ids(selection(), "builds").is_empty():
			placing = -1
		else:
			_update_ghost()
	_update_cursor()
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and _anchor != Vector2.INF and not _draws_line():
		_turn((event as InputEventMouseMotion).position)
	var button := event as InputEventMouseButton
	if button and enabled:
		if button.button_index == MOUSE_BUTTON_LEFT and button.alt_pressed and not _dragging and _anchor == Vector2.INF:
			if button.pressed:
				mark_requested.emit(_ground(button.position))
			accept_event()
		elif button.button_index == MOUSE_BUTTON_LEFT:
			_left_button(button)
			accept_event()
		elif button.button_index == MOUSE_BUTTON_RIGHT and button.pressed:
			if mission != Mission.NONE or placing >= 0 or aiming >= 0:
				cancel()
			elif left_orders:
				_select([], false)
			elif button.ctrl_pressed and not selected_structure():
				_bombard(button.position)
			else:
				_order_at(button.position, button.shift_pressed)
			accept_event()


func _unhandled_key_input(event: InputEvent) -> void:
	if not enabled or event.is_echo() or not event.is_pressed():
		return
	if event.is_action("order_attack_move"):
		prepare(Mission.ATTACK)
	elif event.is_action("order_stop"):
		stop()
	elif event.is_action("select_all"):
		# Flugzeuge führt man für sich, sonst startete mit dem Heer auch jeder Bomber.
		_select(_armed(_filter(_mine(), func(v: VehicleView) -> bool: return not v is JetView)), false)
	elif event.is_action("select_wings"):
		_select(_filter(_mine(), func(v: VehicleView) -> bool: return v is JetView), false)
	elif event.is_action("rotate") and placing >= 0:
		# Im Uhrzeigersinn. Mit derselben Taste öffnet sich die Entwicklung erst wieder nach dem Bauen.
		_facing = (_facing + 1) % 4
		get_viewport().set_input_as_handled()
	elif event.is_action("menu") and (placing >= 0 or aiming >= 0 or mission != Mission.NONE):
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
		if mission != Mission.NONE:
			var clicked := _target_at(button.position) if mission == Mission.ATTACK else _vehicle_at(button.position)
			_fulfil(_ground(button.position), clicked, button.shift_pressed)
			return
		if button.ctrl_pressed and not selection().is_empty():
			_bombard(button.position)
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
		if not _draws_line():
			_turn(button.position)
		_update_ghost()
		_build(button.shift_pressed)
	elif _dragging:
		_dragging = false
		var area := Rect2(_drag_start, button.position - _drag_start).abs()
		if area.size.length() > DRAG_THRESHOLD:
			_select(_armed(_filter(_mine(), func(v: VehicleView) -> bool:
				return _is_on_screen(v) and area.has_point(_screen_position(v)))), button.shift_pressed)
		elif left_orders and _commands_at(button.position):
			_order_at(button.position, button.shift_pressed)
		else:
			_click(button.position, button.shift_pressed)


## Gibt ein Klick hier der Auswahl einen Befehl, statt etwas anderes auszuwählen? Nur für Befehle mit links.
func _commands_at(at: Vector2) -> bool:
	match _act_at(at, false):
		Act.NONE, Act.SELECT:
			return false
		Act.MOVE, Act.DENY, Act.RALLY:
			var vehicle := _vehicle_at(at)
			var structure := _structure_at(at)
			return not (vehicle and _is_ours(vehicle) or structure and structure.player == player)
	return true


func _click(at: Vector2, add: bool) -> void:
	var vehicle := _vehicle_at(at)
	if vehicle and vehicle.player == player:
		_select([vehicle], add)
		return
	var structure := _structure_at(at)
	_select([], add)
	var held: EntityView = structure if structure else _house_at(at)
	if held and held.player == player and not add:
		held.selected = true
		_respond("select")


## Strg und Klick: Die Auswahl schießt auf das, was dort steht, oder einfach auf den Boden.
func _bombard(at: Vector2) -> void:
	var units := selection()
	var target := _target_at(at)
	if target and _can_hit(units, target):
		simulation.order_attack(player, _ids(units), target.id)
	elif _can_hit(units, null):
		simulation.order_bombard(player, _ids(units, "armed"), _ground(at))
	else:
		if not units.is_empty():
			_respond("deny", "deny", units)
		return
	_respond("order", "attack", _armed(units))


## Gegner an dieser Stelle, auf den man schießen kann, sonst `null`. Auf Gräben und Minen schießt
## niemand, auf zivile Gebäude nur, wenn er sie hält.
func _target_at(at: Vector2) -> EntityView:
	# Im Frieden ist niemand ein Ziel.
	if simulation.truce_left() > 0.0:
		return null
	var target: EntityView = _vehicle_at(at)
	if not target:
		target = _structure_at(at)
	if not target:
		target = _hit(world.pipes.values() + world.works.values(), at)
	if not target:
		var landmark := _landmark_at(at)
		target = landmark if landmark and landmark.is_target() else null
	if not target:
		target = _house_at(at)
		if target and target.player < 0:
			return null
	if not target or Sides.are_allied(target.player, player) or target is WorkView and target.type.form != "barrier":
		return null
	return target


## Worauf ein einfacher Rechtsklick zielt. Ist ein Trupp dabei, soll er ein ziviles Gebäude besetzen, statt dass es
## die anderen zerstören. Wer das will, gibt ihnen einen Angriffsmarsch darauf.
func _goal_at(at: Vector2, units: Array[VehicleView]) -> EntityView:
	var target := _target_at(at)
	return null if target is LandmarkView and not _squads(units).is_empty() else target


## Was Pioniere davon abhält, an diesem zivilen Gebäude zu arbeiten, sonst leer
func _work_problem(landmark: LandmarkView) -> String:
	if landmark.is_ruin() and not landmark.is_rebuilt():
		if landmark.state.fire > 0.0:
			return "Hier brennt es noch %d s" % ceili(landmark.state.fire)
		if simulation.supplies(player) < landmark.type.cost:
			return "Zu wenig Nachschub, der Aufbau kostet %s" % Hud.format_number(landmark.type.cost)
	return ""


## Gibt es an diesem zivilen Gebäude etwas zu tun, und dürfen eigene Pioniere daran arbeiten?
func _needs_work(landmark: LandmarkView) -> bool:
	return (landmark.player < 0 or Sides.are_allied(landmark.player, player)) and (landmark.is_ruin() or landmark.is_damaged())


## Reicht die Bewaffnung mindestens einer Einheit für dieses Ziel? `null` ist der Boden.
func _can_hit(units: Array[VehicleView], target: EntityView) -> bool:
	if simulation.truce_left() > 0.0:
		return false
	var flies: bool = target is VehicleView and target.type.flies and not (target is AircraftView and (target as AircraftView).parked)
	return units.any(func(v: VehicleView) -> bool:
		return v.type.armed and world.weapon_types[v.type.weapon_index]["hits_air" if flies else "hits_ground"])


## Was ein Klick an dieser Stelle täte, dieselbe Reihenfolge wie in `_order_at`. Wo dort mehrere
## Einheiten Verschiedenes tun, zählt das Auffälligste.
func _act_at(at: Vector2, forced: bool) -> Act:
	if not enabled or placing >= 0 or _dragging:
		return Act.NONE
	if aiming >= 0:
		return Act.DENY if simulation.strike_problem(player, aiming, _ground(at)) else Act.ATTACK
	match mission:
		Mission.ATTACK:
			var foe := _target_at(at)
			return Act.ATTACK if foe and _can_hit(selection(), foe) else Act.MARCH
		Mission.PATROL:
			return Act.PATROL
		Mission.ESCORT:
			var ward := _vehicle_at(at)
			return Act.ESCORT if ward and _is_friend(ward) and _ids(selection()) != PackedInt32Array([ward.id]) else Act.DENY
	var structure := _structure_at(at)
	var own := selected_structure()
	var units := selection()
	if units.is_empty():
		var vehicle := _vehicle_at(at)
		if vehicle and _is_ours(vehicle) or not vehicle and structure and structure.player == player and structure != own:
			return Act.SELECT
		var house := _house_at(at)
		if not vehicle and not structure and house and house.player == player and not house.selected:
			return Act.SELECT
		return Act.RALLY if own and own.is_complete() and own.type.has_gate else Act.NONE
	var target := _target_at(at) if forced else _goal_at(at, units)
	if forced and not (target and _can_hit(units, target)):
		return Act.BOMBARD if _can_hit(units, null) else Act.DENY
	if _carrier_at(at):
		return Act.ENTER
	if target:
		return Act.ATTACK if _can_hit(units, target) else Act.DENY
	var landmark := _landmark_at(at)
	if landmark and not landmark.is_ruin() and not Sides.are_allied(landmark.player, player) and not _squads(units).is_empty():
		return Act.CAPTURE
	if landmark and _needs_work(landmark) and not _ids(units, "builds").is_empty():
		return Act.DENY if _work_problem(landmark) else Act.REPAIR
	if structure and structure.player == player:
		if structure.type.stands and not _ids(units, "payload").is_empty() or structure.type.pads and structure.is_complete() and not _ids(units, "needs_pad").is_empty():
			return Act.ENTER
		if structure.type.takes_supplies and not _ids(units, "hauls").is_empty():
			return Act.SUPPLY
	if _depot_at(at) and not _ids(units, "hauls").is_empty():
		return Act.SUPPLY
	if not _ids(units, "builds").is_empty():
		var site: EntityView = structure if structure else _hit(world.pipes.values() + world.works.values(), at)
		if site and Sides.are_allied(site.player, player) and (site.health < 1.0 or not site.is_complete()):
			return Act.REPAIR
	return Act.MOVE


## Rechtsklick: Das Ziel bestimmt den Befehl. Mit `later` kommt er erst nach allen anderen dran.
func _order_at(at: Vector2, later: bool) -> void:
	var structure := _structure_at(at)
	var own := selected_structure()
	if own:
		simulation.order_rally(player, own.id, _ground(at))
		_respond("order")
		return
	var units := selection()
	if units.is_empty():
		return
	var target := _goal_at(at, units)
	var carrier := _carrier_at(at)
	var act := _act_at(at, false)
	if act == Act.DENY:
		_respond("deny", "deny", units)
		return
	_confirm(act, units, _landmark_at(at))
	if carrier and not later:
		var squads := _squads(units)
		simulation.order_board(player, squads, carrier.id)
		var rest := _without(_without(_ids(units), squads), [carrier.id])
		if rest:
			simulation.order_move(player, rest, _ground(at), false)
		return
	if target:
		_attack(_ids(units), target, later)
		return
	if later:
		var goal := _landmark_at(at)
		_send(_ids(units), _beside(goal, units[0].id) if goal else _ground(at), false, true)
		return

	# Pioniere und Transporter arbeiten am angeklickten Gebäude, der Rest fährt nur hin.
	var others := _ids(units)
	var landmark := _landmark_at(at)
	if landmark and not landmark.is_ruin():
		for squad in _squads(units):
			simulation.order_move(player, [squad], _beside(landmark, squad), false)
		others = _without(others, _squads(units))
	if landmark and _needs_work(landmark):
		simulation.order_work(player, _ids(units, "builds"), landmark.id)
		others = _without(others, _ids(units, "builds"))
	if structure and structure.type.stands and structure.player == player:
		simulation.order_retreat(player, _ids(units, "payload"))
		others = _without(others, _ids(units, "payload"))
	if structure and structure.type.pads and structure.player == player and structure.is_complete():
		simulation.order_land(player, _ids(units, "needs_pad"), structure.id)
		others = _without(others, _ids(units, "needs_pad"))
	var depot := _depot_at(at)
	if depot or structure and structure.type.takes_supplies and structure.player == player:
		simulation.order_supply(player, _ids(units, "hauls"), depot.id if depot else structure.id)
		others = _without(others, _ids(units, "hauls"))
	var site: EntityView = structure if structure else _hit(world.pipes.values() + world.works.values(), at)
	if site:
		simulation.order_work(player, _ids(units, "builds"), site.id)
		others = _without(others, _ids(units, "builds"))
	if not others.is_empty():
		simulation.order_move(player, others, _ground(at), false)


## Wer den Rechtsklick ausführt, bestätigt ihn, passend zu dem, was er tut. `landmark` ist das zivile Gebäude an
## dieser Stelle oder `null`.
func _confirm(act: Act, units: Array[VehicleView], landmark: LandmarkView = null) -> void:
	var squads := _filter(units, func(v: VehicleView) -> bool: return v.type.infantry)
	match act:
		Act.ATTACK:
			_respond("order", "attack", _armed(units))
		Act.ENTER:
			_respond("order", "board" if squads else "retreat", squads if squads else units)
		Act.CAPTURE:
			_respond("order", "capture", squads)
		Act.SUPPLY:
			_respond("order", "supply", _filter(units, func(v: VehicleView) -> bool: return v.type.hauls))
		Act.REPAIR:
			_respond("order", "rebuild" if landmark and landmark.is_ruin() else "repair", _filter(units, func(v: VehicleView) -> bool: return v.type.builds))
		_:
			_respond("order", "move", units)


func _respond(tone: String, occasion := "", units: Array = []) -> void:
	acted.emit(tone, occasion, units.filter(func(unit: VehicleView) -> bool: return unit != null))


func _build(again: bool) -> void:
	var from := _anchor
	_anchor = Vector2.INF
	if _spot.problem or _draws_line() and _line.pieces.is_empty():
		_respond("deny", "no_site")
		return
	var engineers := _ids(selection(), "builds")
	if _draws_line():
		simulation.order_fortify(player, engineers, placing, from, _spot.position)
	else:
		simulation.order_build(player, engineers, placing, _spot.position, _facing)
	_respond("place", WORKS.get(world.structure_types[placing].form, "build"), _filter(selection(), func(v: VehicleView) -> bool: return v.type.builds))
	if not again:
		placing = -1


func _strike(at: Vector2) -> void:
	if simulation.strike_problem(player, aiming, at):
		_respond("deny")
		return
	simulation.order_strike(player, aiming, at)
	_respond("order")
	aiming = -1


## So weit um das Ziel herum kann ein Schlag treffen.
func reach_of(weapon: int) -> float:
	return world.weapon_types[weapon].splash + world.weapon_types[weapon].scatter


func _update_cursor() -> void:
	var act := Act.NONE
	if get_viewport().gui_get_hovered_control() == self:
		act = _act_at(get_local_mouse_position(), Input.is_key_pressed(KEY_CTRL))
	var shape: CursorShape = CURSORS[act][0] if CURSORS.has(act) else CURSOR_ARROW
	if mouse_default_cursor_shape != shape:
		mouse_default_cursor_shape = shape


## Wird gerade ein Graben oder eine Reihe Sperren gezogen?
func _draws_line() -> bool:
	return placing >= 0 and world.structure_types[placing].is_line


func _update_ghost() -> void:
	if _draws_line():
		var end := _ground(get_local_mouse_position())
		_line = simulation.line_plan(player, placing, _anchor if _anchor != Vector2.INF else end, end)
		_spot = {position = end, rotation = 0.0, problem = _line.problem}
		return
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
	_respond("select")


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
		vehicle.selected = not vehicle.aboard and (vehicle in picked or (add and vehicle.selected))
	for structure: StructureView in world.structures.values():
		structure.selected = false
	for house: House in world.houses.values():
		house.selected = false
	if not picked.is_empty():
		_respond("select", "select", picked)


func _mine() -> Array[VehicleView]:
	return _filter(world.vehicles.values(), _is_ours)


## Transportflugzeuge fliegen nach Plan, und Attrappen können nichts. Beide kann niemand auswählen.
func _is_ours(vehicle: VehicleView) -> bool:
	return vehicle.player == player and not vehicle is TransportView and not vehicle.is_decoy


## Eigene Einheit oder die eines Verbündeten
func _is_friend(vehicle: VehicleView) -> bool:
	return Sides.are_allied(vehicle.player, player) and not vehicle is TransportView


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


func _squads(from: Array[VehicleView]) -> PackedInt32Array:
	return _ids(_filter(from, func(v: VehicleView) -> bool: return v.type.infantry))


## Eigener Schützenpanzer, eigener Bunker oder Haus mit freiem Platz an dieser Stelle, wenn Trupps
## ausgewählt sind.
func _carrier_at(at: Vector2) -> EntityView:
	if _squads(selection()).is_empty():
		return null
	var vehicle := _vehicle_at(at, BOARD_RADIUS)
	if vehicle:
		return vehicle if _has_room(vehicle, vehicle.type.seats) else null
	var structure := _structure_at(at)
	if structure:
		return structure if structure.is_complete() and _has_room(structure, structure.type.garrison) else null
	var house := _house_at(at)
	return house if house and _has_room(house, house.type.garrison) else null


func _has_room(carrier: EntityView, seats: int) -> bool:
	return (carrier.player == player or carrier is House and carrier.player < 0) and world.crews.get(carrier.id, []).size() < seats


func _without(ids: PackedInt32Array, removed: PackedInt32Array) -> PackedInt32Array:
	return PackedInt32Array(Array(ids).filter(func(id: int) -> bool: return id not in removed))


func _vehicle_at(at: Vector2, radius := PICK_RADIUS) -> VehicleView:
	var best: VehicleView = null
	var best_distance := radius
	for vehicle: VehicleView in world.vehicles.values():
		if vehicle.player == player and (vehicle is TransportView or vehicle.is_decoy):
			continue
		var distance := _screen_position(vehicle).distance_to(at)
		if _is_on_screen(vehicle) and distance < best_distance:
			best = vehicle
			best_distance = distance
	return best


func _structure_at(at: Vector2) -> StructureView:
	return _hit(world.structures.values(), at) as StructureView


## Haus an dieser Stelle, das noch steht
func _house_at(at: Vector2) -> House:
	var ground := camera.ground_point(at)
	# Weiter weg vom Boden unter der Maus ist auch das höchste Dach nicht zu treffen.
	var near := world.houses.values().filter(func(house: House) -> bool:
		return not house.is_fallen and house.position.distance_squared_to(ground) < 2500.0)
	return _hit(near, at) as House


func _depot_at(at: Vector2) -> DepotView:
	return _hit(world.depots.values(), at) as DepotView


func _landmark_at(at: Vector2) -> LandmarkView:
	return _hit(world.landmarks.values(), at) as LandmarkView


## Platz am zivilen Gebäude, von dem aus diese Einheit es besetzt
func _beside(landmark: LandmarkView, unit: int) -> Vector2:
	var from := world.vehicles[unit].position
	return simulation.landmark_approach(landmark.id, Vector2(from.x, from.z))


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
	if not enabled or placing >= 0 or aiming >= 0 or mission != Mission.NONE or get_viewport().gui_get_hovered_control() != self:
		return Vector2.INF
	return _ground(get_local_mouse_position())


func _is_on_screen(view: EntityView) -> bool:
	return view.visible and camera.camera.is_position_in_frustum(view.global_position)


func _screen_position(view: EntityView) -> Vector2:
	return camera.camera.unproject_position(view.global_position + Vector3.UP)


func _draw() -> void:
	if not enabled:
		return
	_draw_marks()
	_draw_hints()
	_draw_plans()
	for vehicle: VehicleView in world.vehicles.values():
		if _needs_bar(vehicle) and _is_on_screen(vehicle):
			_draw_bar(vehicle.global_position + Vector3.UP * 5.0, 44.0, vehicle.health, health_color(vehicle.health))
		if (vehicle is JetView or vehicle.type.drones) and vehicle.player == player and (vehicle.selected or vehicle.cargo < 1.0) and _is_on_screen(vehicle):
			_draw_shots(vehicle)
		if vehicle.rank > 0 and _is_on_screen(vehicle):
			_draw_rank(camera.camera.unproject_position(vehicle.global_position + Vector3.UP * 5.0) + Vector2(30.0, 7.0), vehicle.rank)
		if group_of(vehicle) > 0 and _is_on_screen(vehicle):
			_draw_group(camera.camera.unproject_position(vehicle.global_position + Vector3.UP * 5.0) + Vector2(-32.0, 2.5), group_of(vehicle))
		if _is_on_screen(vehicle):
			_draw_signs(vehicle)
	for structure: StructureView in world.structures.values():
		if _is_on_screen(structure):
			_draw_structure(structure)
	for landmark: LandmarkView in world.landmarks.values():
		if _is_on_screen(landmark):
			_draw_landmark(landmark)
	for house: House in world.houses.values():
		if house.player >= 0 and _is_on_screen(house):
			_draw_house(house)
	for pipe: PipeView in world.pipes.values():
		if _needs_bar(pipe) and pipe.health < 1.0 and pipe.is_complete() and pipe.state.visible and _is_on_screen(pipe):
			_draw_bar(pipe.global_position + Vector3.UP * 2.0, 34.0, pipe.health, health_color(pipe.health))
	for work: WorkView in world.works.values():
		if _needs_bar(work) and work.health < 1.0 and work.is_complete() and work.state.visible and _is_on_screen(work):
			_draw_bar(work.global_position + Vector3.UP * 2.0, 34.0, work.health, health_color(work.health))
	_draw_care_radius()
	_draw_recon()
	_draw_fire_field()
	if placing >= 0 and world.structure_types[placing].income > 0:
		for field: Vector2 in world.oil_fields:
			_draw_circle_on_ground(field, 12.0, Color(1.0, 0.86, 0.4, 0.8))
	if placing >= 0:
		var beside := get_local_mouse_position() + Vector2(18, -10)
		var hint := "Ziehen oder %s: drehen" % Keys.label(&"rotate")
		if _draws_line():
			hint = "Ziehen: Länge und Richtung"
			_draw_line_plan()
			if _anchor != Vector2.INF and _line.cost:
				hint = "%s Nachschub" % Hud.format_number(_line.cost)
		if _spot.problem:
			_draw_text(beside, _spot.problem, Color(1.0, 0.55, 0.45))
		_draw_text(beside + Vector2(0, 20), hint, Color(0.85, 0.9, 0.82, 0.75))
		var trees: int = (_line if _draws_line() else _spot).trees
		if trees and not _spot.problem:
			_draw_text(beside + Vector2(0, 40), Briefing.of_felling(trees), Color(0.72, 0.88, 0.5, 0.95))
	for warning in _warnings:
		var pulse := 0.6 + 0.4 * sin(warning.left * 9.0)
		_draw_circle_on_ground(warning.at, warning.radius, Color(warning.color, pulse * minf(warning.left, 1.0)))
	if mission == Mission.ESCORT:
		var ward := _vehicle_at(get_local_mouse_position())
		if ward and _is_friend(ward):
			_draw_circle_on_ground(Vector2(ward.position.x, ward.position.z), ward.type.radius + 3.0, PLAN_COLORS[RtsSimulation.ON_ESCORT], false)
		else:
			_draw_text(get_local_mouse_position() + Vector2(18, -10), "Wen begleiten?", PLAN_COLORS[RtsSimulation.ON_ESCORT])
	if placing < 0 and aiming < 0 and mission == Mission.NONE and not _dragging:
		var carrier := _carrier_at(get_local_mouse_position())
		var landmark := _landmark_at(get_local_mouse_position())
		if carrier:
			_draw_text(get_local_mouse_position() + Vector2(18, -10), "Einsteigen" if carrier is VehicleView else "Besetzen", LINE_COLOR)
		elif landmark and not _vehicle_at(get_local_mouse_position()) and get_viewport().gui_get_hovered_control() == self:
			_explain(landmark, get_local_mouse_position() + Vector2(18, -10))
		if carrier is House:
			var left: int = carrier.type.garrison - world.crews.get(carrier.id, []).size()
			_draw_text(get_local_mouse_position() + Vector2(18, 10), "%s, Platz für %s" % [carrier.type.name, "einen Trupp" if left == 1 else "%d Trupps" % left], Color(0.85, 0.9, 0.82, 0.85))
	if aiming >= 0:
		var at := _ground(get_local_mouse_position())
		var problem := simulation.strike_problem(player, aiming, at)
		_draw_circle_on_ground(at, reach_of(aiming), Color(1.0, 0.5, 0.4) if problem else Color(1.0, 0.86, 0.4))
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
		var color := Color(Sides.color(vehicle.player).lightened(0.15), strength)
		var dark := Color(0, 0, 0, 0.65 * strength)
		var corners := 4 if vehicle.type.flies else 12
		draw_colored_polygon(_polygon(at, 6.0, corners), dark)
		draw_colored_polygon(_polygon(at, 4.5, corners), color)


## Wegpunkte, Streifen und Geleit der Auswahl als Linien am Boden. Wer nur zu einem Ziel unterwegs ist,
## bekommt keine.
func _draw_plans() -> void:
	for route in _routes():
		var color: Color = PLAN_COLORS[route.mode]
		var from: Vector2 = route.from
		for i in route.points.size():
			var to: Vector2 = route.points[i]
			_draw_line_on_ground(from, to, Color(color, 0.8 if i == 0 else 0.55))
			from = to
		if route.mode == RtsSimulation.ON_ESCORT:
			continue
		for i in route.points.size():
			var spot: Vector2 = route.points[i]
			var ground := world.battlefield.ground(spot.x, spot.y)
			if _in_front(ground):
				var at := camera.camera.unproject_position(ground)
				draw_circle(at, 7.0, Color(0, 0, 0, 0.6), true, -1.0, true)
				draw_circle(at, 5.0, color, true, -1.0, true)


## Zusammengefasste Vorhaben der Auswahl: `from`, `points`, `mode` und `count`, die Zahl der
## Einheiten. Auf Streife schließt sich der Kreis.
func _routes() -> Array[Dictionary]:
	var routes: Array[Dictionary] = []
	var plans := simulation.plans(player, _ids(selection()))
	var at := 0
	while at < plans.size():
		var unit := world.vehicles.get(int(plans[at])) as VehicleView
		var points := PackedVector2Array()
		var id := plans[at]
		var mode := RtsSimulation.ON_THE_WAY
		while at < plans.size() and plans[at] == id:
			points.append(Vector2(plans[at + 1], plans[at + 2]))
			mode = int(plans[at + 3])
			at += 4
		if not unit or points.size() < 2 and mode == RtsSimulation.ON_THE_WAY:
			continue
		# Meist steht der laufende Punkt der Streife schon wieder hinten in der Liste.
		if mode == RtsSimulation.ON_PATROL and points[0].distance_to(points[-1]) > 8.0:
			points.append(points[0])
		var from := Vector2(unit.position.x, unit.position.z)
		var is_new := true
		for route in routes:
			if _runs_along(route, points, mode):
				is_new = false
				var weight: float = 1.0 / (route.count + 1.0)
				route.count += 1
				route.from = route.from.lerp(from, weight)
				for i in points.size():
					route.points[i] = route.points[i].lerp(points[i], weight)
				break
		if is_new:
			routes.append({from = from, points = points, mode = mode, count = 1})
	return routes


func _runs_along(route: Dictionary, points: PackedVector2Array, mode: int) -> bool:
	if route.mode != mode or route.points.size() != points.size():
		return false
	for i in points.size():
		if points[i].distance_to(route.points[i]) > SHARED_PLAN:
			return false
	return true


## Stücke der Linie, die gerade gezogen wird: grün, was entsteht, und rot, wo es nicht geht.
func _draw_line_plan() -> void:
	var is_trench: bool = world.structure_types[placing].form == "trench"
	for i in range(0, _line.pieces.size(), 5):
		var from := Vector2(_line.pieces[i], _line.pieces[i + 1])
		var to := Vector2(_line.pieces[i + 2], _line.pieces[i + 3])
		_draw_band(from, to, 2.2 if is_trench else 3.4, Sides.verdict(_line.pieces[i + 4] > 0.0))
	if is_trench and _anchor == Vector2.INF:
		_draw_circle_on_ground(_spot.position, 1.6, Sides.verdict(_spot.problem.is_empty()), false)


## Gefüllter Streifen auf dem Boden
func _draw_band(from: Vector2, to: Vector2, width: float, color: Color) -> void:
	var steps := maxi(ceili(from.distance_to(to) / 2.0), 1)
	var side := from.direction_to(to).orthogonal() * width / 2.0
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	for i in steps + 1:
		var at := from.lerp(to, lerpf(0.02, 0.98, float(i) / steps))
		for flank: Vector2 in [side, -side]:
			var spot := Vector3(at.x + flank.x, world.battlefield.terrain.natural(at.x + flank.x, at.y + flank.y) + 0.3, at.y + flank.y)
			if not _in_front(spot):
				return
			(left if flank == side else right).append(camera.camera.unproject_position(spot))
	for i in steps:
		draw_colored_polygon(PackedVector2Array([left[i], left[i + 1], right[i + 1], right[i]]), Color(color, 0.4))
	right.reverse()
	var outline := left + right
	outline.append(left[0])
	draw_polyline(outline, Color(color, 0.9), 1.5, true)


## Gestrichelte Linie, die dem Gelände folgt.
func _draw_line_on_ground(from: Vector2, to: Vector2, color: Color) -> void:
	const DASH := 3.0
	var count := int(from.distance_to(to) / DASH / 2.0)
	var way := from.direction_to(to) * DASH
	for i in count:
		var a := from + way * (i * 2.0 + 0.5)
		var b := a + way
		var start := world.battlefield.ground(a.x, a.y) + Vector3.UP * 0.3
		var end := world.battlefield.ground(b.x, b.y) + Vector3.UP * 0.3
		if _in_front(start) and _in_front(end):
			var ends := [camera.camera.unproject_position(start), camera.camera.unproject_position(end)]
			draw_line(ends[0], ends[1], Color(0, 0, 0, color.a * 0.5), 4.5)
			draw_line(ends[0], ends[1], color, 2.5)


func _polygon(at: Vector2, radius: float, corners: int) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in corners:
		points.append(at + Vector2.from_angle(i * TAU / corners) * radius)
	return points


## Zeichen über einer Einheit, nebeneinander: getarnt, Feuer eingestellt, hält ihre Position und wird
## gerade instand gesetzt oder behandelt.
func _draw_signs(vehicle: VehicleView) -> void:
	const STEP := 29.0
	var states: Array[Texture2D] = []
	var crew: Array = world.crews.get(vehicle.id, [])
	if vehicle.player == player:
		if vehicle.concealed:
			states.append(HIDDEN)
		if vehicle.holds_fire:
			states.append(HOLD_FIRE)
		if vehicle.holds and vehicle.selected:
			states.append(HOLD)
	if vehicle.jammed and vehicle.player == player:
		states.append(JAMMED)
	if vehicle.located:
		states.append(LOCATED)
	if vehicle.is_decoy:
		states.append(DECOY)
	var is_treated := vehicle.mending > 0.0
	if states.is_empty() and not is_treated and crew.is_empty():
		return
	var at := camera.camera.unproject_position(vehicle.global_position + Vector3.UP * 5.0) + Vector2(0.0, -16.0)
	if crew:
		_draw_crew(at, crew, vehicle.type.seats)
		at.y -= STEP
	at.x -= STEP / 2.0 * (states.size() + int(is_treated) - 1)
	for state in states:
		draw_circle(at, 13.0, Color(0, 0, 0, 0.55), true, -1.0, true)
		draw_texture_rect(state, Rect2(at - Vector2(10, 10), Vector2(20, 20)), false, Color(1.0, 0.62, 0.45) if state in [HOLD_FIRE, JAMMED, LOCATED] else LINE_COLOR)
		at.x += STEP
	if is_treated:
		_draw_sign(at, vehicle.type.infantry)


## Ein Feld je Platz: Waffe des Trupps und darunter sein Zustand, freie Plätze bleiben leer. `at` ist die Mitte.
func _draw_crew(at: Vector2, crew: Array, seats: int) -> void:
	const SEAT := Vector2(27, 27)
	const STEP := 30.0
	at.x -= STEP / 2.0 * (maxi(seats, crew.size()) - 1)
	for i in maxi(seats, crew.size()):
		var box := Rect2(at - SEAT / 2.0, SEAT)
		draw_rect(box, Color(0.03, 0.05, 0.04, 0.72 if i < crew.size() else 0.38))
		draw_rect(box, Color(LINE_COLOR, 0.55 if i < crew.size() else 0.4), false, 1.0)
		if i < crew.size():
			var squad: VehicleView = crew[i]
			draw_texture_rect(SQUADS[squad.type.category], Rect2(at - Vector2(10.5, 12.0), Vector2(21, 21)), false, LINE_COLOR)
			var bar := Rect2(box.position + Vector2(2.0, SEAT.y - 6.0), Vector2(SEAT.x - 4.0, 4.0))
			draw_rect(bar, Color(0, 0, 0, 0.7))
			draw_rect(Rect2(bar.position, Vector2(bar.size.x * squad.health, bar.size.y)), health_color(squad.health))
		at.x += STEP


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


## Umkreis ausgewählter Radare und Störsender, blass, solange sie noch nicht arbeiten. Wer Drohnen
## führt oder einen Schlag ansetzt, sieht auch die bekannten Störsender des Gegners.
func _draw_recon() -> void:
	var minds_jammers := aiming >= 0
	for vehicle in selection():
		minds_jammers = minds_jammers or vehicle.type.blind_sight > 0.0
		var reach: float = maxf(vehicle.type.radar, vehicle.type.jamming)
		if reach > 0.0:
			var color := RADAR_COLOR if vehicle.type.radar > 0.0 else JAMMING_COLOR
			_draw_circle_on_ground(Vector2(vehicle.position.x, vehicle.position.z), reach, Color(color, 0.7 if vehicle.set_up else 0.25), false)
	if minds_jammers:
		for vehicle: VehicleView in world.vehicles.values():
			if not Sides.are_allied(vehicle.player, player) and vehicle.type.jamming > 0.0 and vehicle.set_up:
				_draw_circle_on_ground(Vector2(vehicle.position.x, vehicle.position.z), vehicle.type.jamming, Color(1.0, 0.4, 0.3, 0.6), false)


## Schussfeld einer Stellung, die ausgewählt ist oder gerade geplant wird. Bei einer einzelnen Einheit
## erscheint es, solange man ein Ziel für sie sucht. Häuser und Felsen schneiden Stücke heraus.
func _draw_fire_field() -> void:
	const COLOR := Color(1.0, 0.8, 0.45, 0.75)
	if placing >= 0:
		if not _draws_line():
			_draw_area_on_ground(simulation.planned_fire_field(player, placing, _spot.position), COLOR)
		return
	var structure := selected_structure()
	var house := selected_house()
	var units := selection()
	var gunner := -1
	if structure:
		gunner = structure.id
	elif house:
		gunner = house.id
	elif units.size() == 1 and (mission == Mission.ATTACK or Input.is_key_pressed(KEY_CTRL)):
		gunner = units[0].id
	if gunner >= 0:
		_draw_area_on_ground(simulation.fire_field(player, gunner), COLOR)


## Geschlossene Linie auf dem Boden. Was davon hinter der Kamera liegt, bleibt weg.
func _draw_area_on_ground(rim: PackedVector2Array, color: Color) -> void:
	var points := PackedVector2Array()
	for i in rim.size() + 1 if rim else 0:
		var spot := rim[i % rim.size()]
		var ground := world.battlefield.ground(spot.x, spot.y) + Vector3.UP * 0.3
		if _in_front(ground):
			points.append(camera.camera.unproject_position(ground))
		if (not _in_front(ground) or i == rim.size()) and points.size() > 1:
			draw_polyline(points, Color(0, 0, 0, color.a * 0.5), 4.0, true)
			draw_polyline(points, color, 2.0, true)
		if not _in_front(ground):
			points.clear()


func _draw_structure(structure: StructureView) -> void:
	if not structure.state.visible:
		return
	var top := structure.global_position + Vector3.UP * 10.0
	if _needs_bar(structure) and (structure.selected or structure.is_complete()):
		_draw_bar(top, 90.0, structure.health, health_color(structure.health))
	if not structure.is_complete():
		# Grün, solange erst noch gerodet wird
		var fells := structure.is_wooded()
		_draw_bar(top, 90.0, structure.felled() if fells else structure.state.built, Color(0.5, 0.78, 0.35) if fells else Color(0.95, 0.75, 0.25))
	var crew: Array = world.crews.get(structure.id, [])
	if crew or structure.selected and structure.is_complete() and structure.type.garrison:
		_draw_crew(camera.camera.unproject_position(top) + Vector2(0.0, -18.0), crew, structure.type.garrison)
	if structure.mending > 0.0:
		_draw_sign(camera.camera.unproject_position(top) + Vector2(0.0, -24.0 if crew.is_empty() else -54.0), false, 27.0)
	if structure.selected and structure.state.has_rally:
		var rally := world.battlefield.ground(structure.state.rally.x, structure.state.rally.y)
		var gate: Vector3 = structure.global_position + structure.global_basis.z * structure.type.size.y / 2.0
		if _in_front(rally) and _in_front(gate):
			var end := camera.camera.unproject_position(rally)
			draw_dashed_line(camera.camera.unproject_position(gate), end, LINE_COLOR, 2.0, 8.0)
			draw_circle(end, 6.0, LINE_COLOR)


## Besetztes Haus: welche Trupps darin sitzen und wie lange es noch steht. Beim Gegner ist nur zu sehen, dass es
## besetzt ist.
func _draw_house(house: House) -> void:
	var top := house.top() + Vector3.UP * 3.0
	if _needs_bar(house):
		_draw_bar(top, 60.0, house.health, health_color(house.health))
	var at := camera.camera.unproject_position(top) + Vector2(0.0, -18.0)
	if world.crews.has(house.id):
		_draw_crew(at, world.crews[house.id], house.type.garrison)
		return
	draw_circle(at, 13.0, Color(0, 0, 0, 0.55), true, -1.0, true)
	draw_texture_rect(CREW, Rect2(at - Vector2(10, 10), Vector2(20, 20)), false, Sides.color(house.player).lightened(0.25))


## Schild über einem zivilen Gebäude in der Farbe dessen, der es hält. Der Ring zeigt, wie weit ein
## Trupp mit dem Besetzen ist, und pulst, solange ihn ein Gegner daran hindert.
func _draw_landmark(landmark: LandmarkView) -> void:
	var at := camera.camera.unproject_position(landmark.top())
	var color := Sides.color(landmark.player) if landmark.player >= 0 else LandmarkView.NEUTRAL
	if landmark.is_ruin():
		color = LandmarkView.LOST
	draw_circle(at, 15.0, Color(0, 0, 0, 0.6), true, -1.0, true)
	draw_arc(at, 14.0, 0.0, TAU, 32, Color(color, 0.95), 2.5, true)
	draw_texture_rect(Briefing.LANDMARKS[landmark.type.id].icon, Rect2(at - Vector2(9, 9), Vector2(18, 18)), false, color.lightened(0.45))
	if landmark.is_ruin():
		draw_line(at + Vector2(-9.0, 9.0), at + Vector2(9.0, -9.0), Color(1.0, 0.45, 0.35), 2.5, true)
	if landmark.is_rebuilt():
		_draw_bar(landmark.top(), 60.0, landmark.state.rebuilt, Color(0.95, 0.75, 0.25), 24.0)
	elif landmark.is_damaged() and bars != Settings.Bars.SELECTED:
		_draw_bar(landmark.top(), 60.0, landmark.health, health_color(landmark.health), 24.0)
	if landmark.mending > 0.0:
		_draw_sign(at + Vector2(0.0, -32.0), false, 27.0)
	if landmark.state.claimer < 0:
		return
	var tone := Sides.color(landmark.state.claimer)
	if landmark.state.is_contested:
		tone = Color(1.0, 0.8, 0.3, 0.6 + 0.4 * sin(Time.get_ticks_msec() * 0.01))
	draw_arc(at, 19.0, -PI / 2.0, -PI / 2.0 + TAU, 40, Color(0, 0, 0, 0.6), 6.0, true)
	draw_arc(at, 19.0, -PI / 2.0, -PI / 2.0 + TAU * maxf(landmark.state.claim, 0.02), 40, tone, 4.0, true)


## Was unter der Maus steht, wem es gehört und was es bringt
func _explain(landmark: LandmarkView, at: Vector2) -> void:
	var holder := "gehört niemandem"
	if landmark.player == player:
		holder = "gehört dir"
	elif Sides.are_allied(landmark.player, player):
		holder = "gehört einem Verbündeten"
	elif landmark.player >= 0:
		holder = "in der Hand des Gegners"
	if landmark.state.is_contested:
		holder += ", umkämpft"
	var color := Sides.color(landmark.player).lightened(0.45) if landmark.player >= 0 else LINE_COLOR
	if landmark.is_ruin():
		_draw_text(at, "%s · zerstört" % landmark.type.name, color)
		_explain_ruin(landmark, at + Vector2(0, 20))
		return
	_draw_text(at, "%s · %s" % [landmark.type.name, holder], color)
	var note := Briefing.of_landmark(landmark.type)
	if landmark.type.every >= 60:
		note += ", der nächste Zug in %s" % Briefing.clock(ceili(landmark.state.seconds))
	_draw_text(at + Vector2(0, 20), note, Color(0.85, 0.9, 0.82, 0.85))
	var act := _act_at(get_local_mouse_position(), Input.is_key_pressed(KEY_CTRL))
	var hint: String = {Act.CAPTURE: "Rechtsklick: besetzen", Act.REPAIR: "Rechtsklick: ausbessern", Act.ATTACK: "Rechtsklick: angreifen"}.get(act, "")
	if hint and mission == Mission.NONE:
		_draw_text(at + Vector2(0, 40), hint, LINE_COLOR)


## Wie es um eine Ruine steht und was Pioniere damit anfangen können
func _explain_ruin(landmark: LandmarkView, at: Vector2) -> void:
	const PALE := Color(0.85, 0.9, 0.82, 0.85)
	if landmark.is_rebuilt():
		_draw_text(at, "Wiederaufbau zu %d %% fertig" % floori(landmark.state.rebuilt * 100.0), PALE)
	elif landmark.state.fire > 0.0:
		_draw_text(at, "Brennt noch %d s, haltet %d m Abstand" % [ceili(landmark.state.fire), roundi(landmark.type.fire_radius)], Color(1.0, 0.62, 0.35))
		return
	else:
		_draw_text(at, "Pioniere bauen es für %s Nachschub wieder auf" % Hud.format_number(landmark.type.cost), PALE)
	if _ids(selection(), "builds").is_empty():
		return
	var problem := _work_problem(landmark)
	_draw_text(at + Vector2(0, 20), problem if problem else "Rechtsklick: wieder aufbauen", Color(1.0, 0.55, 0.45) if problem else LINE_COLOR)


## Kreis, der dem Gelände folgt, bei Zielen mit Fadenkreuz.
func _draw_circle_on_ground(at: Vector2, radius: float, color: Color, cross := true) -> void:
	var points := PackedVector2Array()
	var arcs: Array[PackedVector2Array] = []
	var steps := clampi(roundi(radius), 48, 144)
	for i in steps + 1:
		var spot := at + Vector2.from_angle(i * TAU / steps) * radius
		var ground := world.battlefield.ground(spot.x, spot.y) + Vector3.UP * 0.3
		# Von großen Kreisen liegt ein Stück hinter der Kamera. Das bleibt weg.
		if _in_front(ground):
			points.append(camera.camera.unproject_position(ground))
		if (not _in_front(ground) or i == steps) and points:
			arcs.append(points)
			points = PackedVector2Array()
	var is_whole := arcs.size() == 1 and arcs[0].size() == steps + 1
	if is_whole:
		draw_colored_polygon(arcs[0].slice(1), Color(color, color.a * 0.12))
	for arc in arcs:
		if arc.size() > 1:
			draw_polyline(arc, Color(0, 0, 0, color.a * 0.5), 5.0, true)
			draw_polyline(arc, color, 2.5, true)
	if not is_whole:
		return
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


## Steht über dieser Einheit oder diesem Gebäude ein Balken?
func _needs_bar(view: EntityView) -> bool:
	return view.selected or bars == Settings.Bars.ALWAYS or bars == Settings.Bars.DAMAGED and view.health < 1.0


static func health_color(health: float) -> Color:
	if Sides.wants_safe:
		return Color(0.9, 0.42, 0.0).lerp(Color(0.4, 0.75, 1.0), health)
	return Color(0.85, 0.2, 0.15).lerp(Color(0.45, 0.85, 0.35), health)


func _draw_bar(at: Vector3, width: float, share: float, color: Color, drop := 0.0) -> void:
	var top := camera.camera.unproject_position(at) + Vector2(0.0, drop)
	var bar := Rect2(top - Vector2(width / 2.0, 0.0), Vector2(width, 5.0))
	draw_rect(bar.grow(1.0), Color(0, 0, 0, 0.65))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * share, bar.size.y)), color)


## Hohe, schmale Kästchen unter dem Balken: was ein Flugzeug noch verschießen kann oder ein Trupp an
## Drohnen hat
func _draw_shots(vehicle: VehicleView) -> void:
	var payload: int = maxi(vehicle.type.payload, vehicle.type.drones)
	var row := payload * SHOT.x + (payload - 1) * SHOT_GAP
	var top := camera.camera.unproject_position(vehicle.global_position + Vector3.UP * 5.0) + Vector2(-row / 2.0, 9.0)
	for i in payload:
		var box := Rect2(top + Vector2(i * (SHOT.x + SHOT_GAP), 0.0), SHOT)
		draw_rect(box.grow(1.0), Color(0, 0, 0, 0.65))
		if i < roundi(vehicle.cargo * payload):
			draw_rect(box, GOLD)


func _draw_text(at: Vector2, text: String, color: Color) -> void:
	var font := get_theme_default_font()
	draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, 6, Color(0, 0, 0, 0.8))
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, color)
