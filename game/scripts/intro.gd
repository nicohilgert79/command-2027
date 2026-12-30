# SPDX-License-Identifier: GPL-3.0-or-later
class_name Intro
extends Control
## Vorspann von etwa 25 Sekunden. Das Spiel zeichnet ihn selbst: Zwei Computer spielen eine Partie, und die Regie
## filmt deren größtes Gefecht. Jede Taste überspringt ihn.

signal finished

## Die Partie für den Vorspann, ausgesucht, weil darin viel geschieht. Ändern sich die Regeln, verläuft sie anders,
## und die Regie findet trotzdem ihre Motive.
const CAST := {map = "res://data/maps/flusstal.txt", first = 0, second = 2, chance = 27}
## Je Einstellung: Dauer in Sekunden, Beginn in Sekunden vor dem größten Gefecht (negativ: danach) und Text
const SCENES: Array[Dictionary] = [
	{shot = Director.Shot.GLIDE, seconds = 4.6, before = 180.0, text = "Fünf Nationen."},
	{shot = Director.Shot.TRACK, seconds = 4.2, before = 22.0, text = "Reale Waffen."},
	{shot = Director.Shot.FLY, seconds = 3.6, before = 6.0, text = "Ein Gefechtsfeld."},
	{shot = Director.Shot.ORBIT, seconds = 4.4, before = -6.0, text = "Dein Befehl."},
	{shot = Director.Shot.RISE, seconds = 6.2, before = -14.0, text = ""},
]
## So lange ist es am Anfang mindestens schwarz. Darauf steht das Jahr.
const OPENING := 2.6
## So lange vor einem Schnitt ist jede Schrift ganz verschwunden. Der Aufbau der Welt hält das Bild kurz an, ein Rest
## bliebe dann stehen.
const CLEAR := 0.2
## Weiter als so viele Ticks rechnet niemand gern: Dann geht es über einen Zwischenstand.
const FAR := 60 * 30
## Solange das Bild schwarz ist, darf das Vorausrechnen mehr kosten als hinter dem Menü.
const SLICE := 40
const HORIZON := 7 * 60 * 30
const DIP := 0.28
## Höhe der schwarzen Balken als Anteil des Bildes
const BARS := 0.115

enum Stage { SCOUTING, SEEKING, SHOWING }

var battle_view: MenuBattle

var _stage := Stage.SCOUTING
var _seats: Array[Dictionary] = []
var _battle := {}
## Alle Gefechte der Partie. Nach dem Sprung zurück kennt die Simulation die späteren nicht mehr.
var _battles: Array[Dictionary] = []
var _scene := 0
## Sekunden seit Beginn der Einstellung oder des schwarzen Bilds
var _time := 0.0
var _black := ColorRect.new()
var _bars: Array[ColorRect] = []
var _year := Menu.heading("2027", 120)
var _text := Menu.heading("", 40)
var _title := VBoxContainer.new()
var _hint := Menu.note("Beliebige Taste überspringt", 14)


func _init() -> void:
	name = "Intro"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_black.color = Color.BLACK
	_black.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_black)
	for side in 2:
		var bar := ColorRect.new()
		bar.color = Color.BLACK
		bar.set_anchors_preset(Control.PRESET_FULL_RECT)
		bar.anchor_top = 0.0 if side == 0 else 1.0 - BARS
		bar.anchor_bottom = BARS if side == 0 else 1.0
		add_child(bar)
		_bars.append(bar)
	var name_ := Menu.heading("COMMAND 2027", 110)
	name_.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_child(name_)
	for item: Control in [_year, _text, _title, _hint]:
		item.grow_horizontal = Control.GROW_DIRECTION_BOTH
		item.grow_vertical = Control.GROW_DIRECTION_BOTH
		item.modulate.a = 0.0
		add_child(item)
	_year.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_title.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_text.anchor_left = 0.07
	_text.anchor_top = 1.0 - BARS - 0.09
	_text.anchor_bottom = _text.anchor_top
	_text.grow_horizontal = Control.GROW_DIRECTION_END
	_hint.anchor_left = 0.98
	_hint.anchor_right = 0.98
	_hint.anchor_top = 0.965
	_hint.anchor_bottom = 0.965
	_hint.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	for label: Label in [_text, name_]:
		label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
		label.add_theme_constant_override("shadow_offset_x", 2)
		label.add_theme_constant_override("shadow_offset_y", 2)
	hide()


func begin() -> void:
	_stage = Stage.SCOUTING
	_scene = 0
	_time = 0.0
	_seats = battle_view.start(CAST.map, CAST.first, CAST.second, CAST.chance)
	show()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	var is_press := (event is InputEventKey or event is InputEventMouseButton or event is InputEventJoypadButton) and event.is_pressed()
	if is_press:
		get_viewport().set_input_as_handled()
		_finish()


func advance(delta: float) -> void:
	_time += delta
	match _stage:
		Stage.SCOUTING:
			_show_year()
			if battle_view.scout(HORIZON, SLICE):
				_plan()
		Stage.SEEKING:
			# Erst muss ein Bild ohne das Jahr zu sehen gewesen sein.
			var is_clear := _year.modulate.a <= 0.0 and _time >= OPENING
			if _scene == 0:
				_show_year()
			_black.color.a = 1.0
			var is_there := battle_view.simulation.catch_up(_tick(), SLICE)
			if is_there and (_scene > 0 or is_clear):
				if _scene == 0:
					battle_view.opened.emit(_seats)
				else:
					battle_view.world.sync(battle_view.simulation)
				_open_scene()
		Stage.SHOWING:
			_show_scene(delta)


## Sucht das größte Gefecht und springt vor die erste Einstellung.
func _plan() -> void:
	_battles = battle_view.simulation.battles(MenuBattle.MOST_SCENES)
	if _battles.is_empty():
		_finish()
		return
	var worths := _battles.map(MenuBattle._worth)
	_battle = _battles[worths.find(worths.max())]
	battle_view.simulation.jump(_tick())
	_stage = Stage.SEEKING


## Tick, an dem die Einstellung `_scene` beginnt. Die Zeit läuft nur vorwärts.
func _tick() -> int:
	var before: float = SCENES[_scene].before
	var wanted := roundi(maxf(_battle.begin - before, 20.0) * 30.0)
	return wanted if _scene == 0 else maxi(wanted, battle_view.simulation.tick())


func _open_scene() -> void:
	var scene := SCENES[_scene]
	# Erst nach ein paar Schritten ist zu erkennen, wer fährt.
	for i in 6:
		battle_view.run(1.0 / 30.0)
	var director := battle_view.director
	director.shift = 0.0
	var at: Vector2 = _battle.position
	var subject: EntityView = null
	var shot: Director.Shot = scene.shot
	match shot:
		Director.Shot.GLIDE:
			at = _find_base()
		Director.Shot.TRACK:
			subject = director.find_vehicle(at)
		Director.Shot.FLY:
			subject = director.find_aircraft(at)
			if not subject:
				subject = director.find_vehicle(at)
				shot = Director.Shot.TRACK
	director.cut(shot, at, scene.seconds + 1.0, subject)
	_text.text = scene.text
	_time = 0.0
	_stage = Stage.SHOWING


## Die Basis, in der sich am wenigsten staut, bei Gleichstand die größere
func _find_base() -> Vector2:
	var spots: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
	var counts := [0, 0]
	for structure: StructureView in battle_view.world.structures.values():
		counts[structure.player] += 1
		spots[structure.player] += Vector2(structure.position.x, structure.position.z)
	var crowds := [0, 0]
	for player in 2:
		spots[player] /= maxi(counts[player], 1)
		crowds[player] = _count_crowded(player, spots[player])
	if crowds[0] == crowds[1]:
		return spots[0 if counts[0] >= counts[1] else 1]
	return spots[0 if crowds[0] < crowds[1] else 1]


## So viele Kampffahrzeuge des Spielers stehen um `spot` dicht an einem anderen. Lastwagen zählen nicht, die
## stehen am Lager immer an.
func _count_crowded(player: int, spot: Vector2) -> int:
	var cars: Array[Vector3] = []
	for vehicle: VehicleView in battle_view.world.vehicles.values():
		var is_near := Vector2(vehicle.position.x, vehicle.position.z).distance_to(spot) < 70.0
		if vehicle.player == player and is_near and vehicle.type.armed and not vehicle.type.flies and not vehicle.type.infantry:
			cars.append(vehicle.position)
	return cars.filter(func(at: Vector3) -> bool:
		return cars.any(func(other: Vector3) -> bool: return other != at and other.distance_to(at) < 9.0)).size()


func _show_scene(delta: float) -> void:
	var scene := SCENES[_scene]
	var is_last := _scene == SCENES.size() - 1
	battle_view.run(delta)
	battle_view.director.advance(delta)
	_year.modulate.a = 0.0
	var seconds: float = scene.seconds
	var fade := 0.9 if _scene == 0 else DIP
	_black.color.a = maxf(1.0 - _time / fade, 0.0 if is_last else 1.0 - (seconds - _time) / DIP)
	_text.modulate.a = clampf((_time - 0.4) / 0.6, 0.0, 1.0) * clampf((seconds - CLEAR - _time) / 0.5, 0.0, 1.0)
	_hint.modulate.a = move_toward(_hint.modulate.a, 0.0 if is_last else 0.8, delta)
	if is_last:
		_title.modulate.a = clampf((_time - 0.8) / 1.2, 0.0, 1.0) * clampf((seconds - CLEAR - _time) / 0.8, 0.0, 1.0)
		# Am Ende weichen die Balken, und das Menü übernimmt das Bild.
		var open := smoothstep(seconds - 1.0, seconds, _time)
		_bars[0].anchor_bottom = BARS * (1.0 - open)
		_bars[1].anchor_top = 1.0 - BARS * (1.0 - open)
	if _time < seconds:
		return
	if is_last:
		_finish()
		return
	_scene += 1
	_time = 0.0
	_stage = Stage.SEEKING
	if _tick() - battle_view.simulation.tick() > FAR:
		battle_view.simulation.jump(_tick())


func _show_year() -> void:
	_year.modulate.a = clampf((_time - 0.3) / 0.7, 0.0, 1.0) * clampf((OPENING - CLEAR - _time) / 0.5, 0.0, 1.0)


func _finish() -> void:
	hide()
	if _stage == Stage.SHOWING or _scene > 0:
		var now := battle_view.simulation.tick() / 30.0
		battle_view.take_over(_seats, _battles.filter(func(battle: Dictionary) -> bool: return battle.begin > now))
	else:
		battle_view.stop()
	finished.emit()
