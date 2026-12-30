# SPDX-License-Identifier: GPL-3.0-or-later
class_name MenuBattle
extends Node
## Gefecht hinter dem Hauptmenü. Nach einer Partie zeigt es deren größte Gefechte noch einmal, sonst kämpfen zwei
## Computer. Damit immer etwas los ist, rechnet es eine Partie zuerst ohne Bild zu Ende und springt dann zu
## ihren Gefechten.

## In der Simulation liegt eine neue Szene. Der Empfänger baut die Welt dafür auf. `own` ist wie in `Sides`.
signal opened(seats: Array[Dictionary])

enum Stage { IDLE, SCOUTING, SEEKING, PLAYING, SKIPPING }

## So viele Millisekunden je Bild darf das Vorausrechnen kosten, mit Bild dahinter und bei schwarzem Vorhang.
const SLICE := 12
const DARK_SLICE := 30
## So viele Ticks reicht der Blick voraus.
const HORIZON := 14 * 60 * 30
## Eine Szene beginnt so viele Sekunden vor dem Gefecht und endet so viele danach.
const LEAD := 9.0
const TAIL := 7.0
## Liegt das nächste Gefecht weiter weg, springt das Bild dorthin.
const LULL := 25.0
const MOST_SCENES := 6
const FADE := 0.7

## Tests und Bildskripte schalten das Gefecht ab, sonst liefe ihnen die Zeit davon.
static var is_allowed := DisplayServer.get_name() != "headless"

var simulation: RtsSimulation
var world: WorldView
var director := Director.new()
## Verdeckt das Bild bei einem Schnitt. Liegt unter dem Menü.
var curtain := ColorRect.new()
## Text des Szenarios
var scenario := ""
## In der Simulation liegt noch die letzte echte Partie.
var has_match := false
## Gerade kommt ein Ruckler ungelegen: Eine neue Karte wird erst aufgebaut, wenn das wieder vorbei ist.
var is_held := false

var _stage := Stage.IDLE
var _seats: Array[Dictionary] = []
var _scenes: Array[Dictionary] = []
var _until := 0.0
var _tick := 0


func _init() -> void:
	curtain.color = Color(0.0, 0.0, 0.0, 0.0)
	curtain.set_anchors_preset(Control.PRESET_FULL_RECT)
	curtain.mouse_filter = Control.MOUSE_FILTER_IGNORE


## Läuft gerade ein Gefecht, sodass auch etwas zu hören ist?
func is_playing() -> bool:
	return _stage == Stage.PLAYING


## Hört auf. Beim nächsten `advance` beginnt eine neue Szene.
func stop() -> void:
	_stage = Stage.IDLE
	_scenes.clear()
	curtain.color.a = 0.0


## Übernimmt eine Partie, die der Vorspann schon zeigt.
func take_over(seats: Array[Dictionary], scenes: Array[Dictionary]) -> void:
	_seats = seats
	_scenes = scenes
	_until = simulation.tick() / 30.0 + 20.0
	_stage = Stage.PLAYING


func advance(delta: float) -> void:
	match _stage:
		Stage.IDLE:
			_choose()
		Stage.SCOUTING:
			if scout(HORIZON, DARK_SLICE if curtain.color.a >= 1.0 else SLICE):
				_scenes = simulation.battles(MOST_SCENES)
				if _scenes:
					_jump()
				else:
					_stage = Stage.IDLE
		Stage.SEEKING:
			if simulation.catch_up(_tick, SLICE) and not is_held and _draw_curtain(1.0, delta):
				opened.emit(_seats)
				_show()
		Stage.PLAYING:
			_draw_curtain(0.0, delta)
			run(delta)
			director.advance(delta)
			_look_ahead()
		Stage.SKIPPING:
			# Erst wenn es dunkel ist, springt die Simulation.
			if _draw_curtain(1.0, delta) and simulation.catch_up(_tick, SLICE):
				world.sync(simulation)
				_show()


## Eine Szene aus der letzten Partie oder zwei neue Gegner
func _choose() -> void:
	if has_match:
		has_match = false
		var battles := simulation.battles(MOST_SCENES)
		if battles:
			var worths := battles.map(_worth)
			_seats = Sides.seats
			_scenes = battles.slice(worths.find(worths.max()))
			_jump()
			return
	var maps := Landscapes.MAPS.filter(func(map: String) -> bool: return Landscapes.starts(Landscapes.read(map)).size() == 2)
	var factions := range(simulation.faction_names().size())
	factions.shuffle()
	start(maps.pick_random(), factions[0], factions[1], randi())
	_stage = Stage.SCOUTING


static func _worth(battle: Dictionary) -> int:
	return Array(battle.lost).reduce(func(sum: int, lost: int) -> int: return sum + lost, 0)


## Lässt zwei Computer gegeneinander antreten, vorerst ohne Bild.
func start(map: String, first: int, second: int, chance: int) -> Array[Dictionary]:
	# Die letzte echte Partie wird überschrieben.
	has_match = false
	_seats = []
	for place in 2:
		_seats.append({faction = [first, second][place], team = 0, start = place, computer = Lobby.MEDIUM + 1, color = place})
	simulation.start(scenario, Landscapes.read(map), _seats, {}, chance)
	return _seats


## Rechnet `slice` Millisekunden voraus. Liefert, ob die Partie entschieden oder bis zum Tick `horizon` gerechnet ist.
func scout(horizon := HORIZON, slice := SLICE) -> bool:
	return simulation.winner() >= 0 or simulation.catch_up(horizon, slice)


func _jump() -> void:
	_tick = roundi(maxf(_scenes[0].begin - LEAD, 0.0) * 30.0)
	simulation.jump(_tick)
	_stage = Stage.SEEKING


func _show() -> void:
	var scene: Dictionary = _scenes.pop_front()
	_until = scene.end + TAIL
	director.cut(Director.Shot.ORBIT, scene.position, 60.0)
	_stage = Stage.PLAYING


## Ist das Gefecht vorbei, geht es zum nächsten.
func _look_ahead() -> void:
	var now := simulation.tick() / 30.0
	if now < _until and simulation.tick() < simulation.last_tick():
		return
	if _scenes.is_empty():
		if not is_held:
			_stage = Stage.IDLE
		return
	var next: float = _scenes[0].begin
	if next - LEAD - now > LULL:
		_tick = roundi((next - LEAD) * 30.0)
		_stage = Stage.SKIPPING
	else:
		# Es geht gleich nebenan weiter, die Regie findet selbst hin.
		_until = maxf(_scenes.pop_front().end, now) + TAIL


## Lässt die Simulation laufen und zeigt, was geschieht.
func run(delta: float) -> void:
	simulation.advance(delta)
	for event: Dictionary in simulation.take_events():
		director.watch(event)
		# Wer nur zusieht, braucht keine Zahlen über den Lastwagen.
		if event.type != "delivered":
			world.show_event(event)
	world.sync(simulation, delta)
	world.effects.advance(delta)


func _draw_curtain(wanted: float, delta: float) -> bool:
	curtain.color.a = move_toward(curtain.color.a, wanted, delta / FADE)
	return is_equal_approx(curtain.color.a, wanted)
