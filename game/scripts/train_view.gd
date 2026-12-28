# SPDX-License-Identifier: GPL-3.0-or-later
class_name TrainView
extends Node3D
## Güterzug, der zum Liefertakt am Bahnhof einfährt, entlädt und zurückgeschoben wird. Für die Regeln
## gibt es ihn nicht: Vor Einheiten, die auf den Gleisen zu sehen sind, bremst er und hupt.

const SPEED := 13.0
const PULL := 0.9
const BRAKE := 1.7
## So viele Sekunden vor der Lieferung soll er stehen und so lange danach bleibt er.
const EARLY := 3.0
const STAY := 14.0
## Modell aus `PropFactory`, Länge über Puffer und Farbe
const CARS: Array[Array] = [
	["locomotive", 14.6, Color(0.5, 0.07, 0.05)], ["flat_car", 11.3, Color.WHITE], ["tanker", 11.3, Color(0.55, 0.56, 0.55)],
	["wagon", 11.3, Color(0.4, 0.2, 0.13)], ["flat_car", 11.3, Color.WHITE],
]
## So nah kommt er Hindernissen, und so weit reicht sein Profil zur Seite.
const GAP := 6.0
const WIDTH := 3.2
const HORN_PAUSE := 6.0

## Strecke aus `Town.lines`
var line := {}
var props: Props
## Weg der Spitze vom Anfang der Strecke in Metern und Tempo, rückwärts negativ
var way := 0.0
var speed := 0.0
var locomotive: MeshInstance3D

var _cars: Array[MeshInstance3D] = []
var _length := 0.0
var _goal := 0.0
var _seconds := INF
var _quiet := 0.0


func setup(field: Battlefield, route: Dictionary) -> void:
	line = route
	props = field.props
	for car in CARS:
		var view := MeshInstance3D.new()
		view.mesh = PropFactory.mesh(car[0])
		var tone := (car[2] as Color).srgb_to_linear()
		view.set_instance_shader_parameter(&"paint", Vector3(tone.r, tone.g, tone.b))
		view.set_meta("offset", _length + (car[1] as float) / 2.0)
		view.set_meta("half", (car[1] as float) / 2.0)
		add_child(view)
		_cars.append(view)
		_length += car[1]
	locomotive = _cars[0]
	_place(field)


## Hier steht die Spitze, wenn der Zug mitten am Bahnsteig hält.
func stop() -> float:
	return minf(line.station + _length / 2.0, line.open - 3.0)


func is_moving() -> bool:
	return absf(speed) > 0.3


## `seconds` sind es noch bis zur nächsten Lieferung, `every` liegen zwischen zweien. `units` sind die
## Orte aller sichtbaren Einheiten am Boden.
func advance(delta: float, field: Battlefield, sounds: Sounds, seconds: float, every: float, units: Array[Vector3]) -> void:
	if seconds > _seconds + 1.0 and way > stop() - 8.0:
		_load(false)
	_seconds = seconds
	var ride := stop() / SPEED + SPEED / 2.0 * (1.0 / PULL + 1.0 / BRAKE)
	if seconds < ride + EARLY:
		if _goal <= 0.0 and way <= 0.0:
			_load(true)
		_goal = stop()
	elif seconds < every - STAY and _goal > 0.0:
		_goal = 0.0
		_blow(sounds)
	_quiet = maxf(_quiet - delta, 0.0)
	var side := signf(_goal - way)
	var left := absf(_goal - way)
	if left < 0.05:
		way = _goal
		speed = 0.0
		return
	var clear := _clearance(side, units)
	if clear < 45.0 and clear < left:
		_blow(sounds)
	# So schnell darf er sein, um noch rechtzeitig zu stehen.
	var allowed := minf(SPEED, sqrt(2.0 * BRAKE * maxf(minf(left, clear), 0.0)) + 0.1)
	if clear <= 0.0:
		allowed = 0.0
	var pace := speed * side
	pace = minf(pace + PULL * delta, allowed) if pace <= allowed else maxf(pace - BRAKE * 2.0 * delta, allowed)
	speed = pace * side
	way += clampf(speed * delta, -left, left)
	_place(field)
	if is_moving():
		var tip := way if side > 0.0 else way - _length
		props.cross(_point(field, tip), 1.7, _ahead() * side, true)


## Freie Strecke bis zur nächsten Einheit in Fahrtrichtung
func _clearance(side: float, units: Array[Vector3]) -> float:
	var clear := INF
	var tip := way if side > 0.0 else way - _length
	for unit in units:
		var off := Vector2(unit.x, unit.z) - (line.from as Vector2)
		if absf(off.cross(line.way)) < WIDTH:
			var ahead := (off.dot(line.way) - tip) * side
			# Wer neben den Wagen steht, ist nicht mehr im Weg.
			if ahead > -2.0:
				clear = minf(clear, ahead - GAP)
	return clear


func _blow(sounds: Sounds) -> void:
	if _quiet <= 0.0:
		_quiet = HORN_PAUSE
		sounds.play("train_horn", locomotive.position)


## Was auf den Flachwagen steht, bleibt am Bahnhof.
func _load(is_full: bool) -> void:
	for i in CARS.size():
		if CARS[i][0] == "flat_car":
			_cars[i].mesh = PropFactory.mesh("flat_car" if is_full else "empty_car")


func _ahead() -> Vector3:
	return Vector3(line.way.x, 0.0, line.way.y)


func _point(field: Battlefield, at: float) -> Vector3:
	var spot: Vector2 = line.from + line.way * at
	return field.ground(spot.x, spot.y)


func _place(field: Battlefield) -> void:
	for car in _cars:
		var middle: float = way - (car.get_meta("offset") as float)
		var half: float = car.get_meta("half")
		car.visible = middle > half
		if not car.visible:
			continue
		var front := _point(field, middle + half * 0.6)
		var back := _point(field, middle - half * 0.6)
		var ahead := (front - back).normalized()
		var aside := ahead.cross(Vector3.UP).normalized()
		car.transform = Transform3D(Basis(ahead, aside.cross(ahead), aside), (front + back) / 2.0)
	locomotive.set_meta("working", is_moving() and locomotive.visible)
	locomotive.set_meta("pace", absf(speed) / SPEED)
