# SPDX-License-Identifier: GPL-3.0-or-later
class_name TeamDrone
extends Node3D
## Kleine Drohne eines Drohnentrupps. Sie steigt auf, sobald der Trupp steht, und kehrt zurück,
## bevor er weiterläuft. Für die Regeln gibt es sie nicht, getroffen werden kann nur der Trupp.

const CLIMB_SECONDS := 2.2
## Quadrokopter schweben und suchen sich ab und zu einen neuen Platz, Nurflügler ziehen Kreise.
const DRIFT := 5.0
const CIRCLE := 13.0
const CIRCLE_SPEED := 11.0

## Fliegt sie gerade?
var is_up := false
## Dächer, über denen sie bleibt, auf Bildern `null`
var skyline: Skyline

var _circles := false
var _height := 13.0
var _share := 0.0
var _time := randf() * 100.0
var _body: Node3D
var _rotors: Array[Node3D] = []
var _spins: Array[Dictionary] = []
var _before := Vector3.ZERO


## `model` stammt aus `ReconFactory.drone`, `part` macht aus einem Mesh ein Teil in Spielerfarbe.
func setup(model: Dictionary, part: Callable) -> void:
	_circles = model.circles
	_height = model.height
	_body = Node3D.new()
	_body.scale = Vector3.ONE * model.scale
	add_child(_body)
	_body.add_child(part.call(model.hull))
	_spins.assign(model.rotors)
	for spin in _spins:
		var rotor: Node3D = part.call(spin.mesh)
		rotor.position = spin.at
		_body.add_child(rotor)
		_rotors.append(rotor)
	visible = false


func _process(delta: float) -> void:
	_time += delta
	_share = move_toward(_share, 1.0 if is_up else 0.0, delta / CLIMB_SECONDS)
	visible = _share > 0.0
	if not visible:
		return
	for i in _rotors.size():
		_rotors[i].rotate_object_local(_spins[i].axis, _spins[i].rate * TAU * delta)
	var rise := smoothstep(0.0, 1.0, _share)
	var out := Vector2.ZERO
	if _circles:
		out = Vector2.from_angle(_time * CIRCLE_SPEED / CIRCLE) * CIRCLE
	else:
		out = Vector2(sin(_time * 0.31), sin(_time * 0.23 + 1.0)) * DRIFT
	var here := Vector3(out.x * rise, 1.2 + (_height + sin(_time * 1.7) * 0.25 - 1.2) * rise, out.y * rise)
	if skyline:
		var place := global_transform * here
		here.y = lerpf(here.y, Skyline.higher(here.y, skyline.over(Vector2(place.x, place.z), 2.5) - global_position.y), rise)
	var way := here - _before
	_before = here
	_body.position = here
	if _circles:
		# In der Kurve liegt die innere Fläche tiefer.
		_body.rotation = Vector3(0.42 * rise, -_time * CIRCLE_SPEED / CIRCLE - PI / 2.0, 0.0)
	else:
		_body.rotation = Vector3(way.z * 1.5, _time * 0.12, -way.x * 1.5)


## Für Bilder: steht `height` Meter über dem Trupp in der Luft.
func pose(height: float) -> void:
	is_up = true
	visible = true
	ready.connect(set_process.bind(false))
	_body.position = Vector3(0.6, height, 0.0)


## Ohne Trupp stürzt sie ab.
func crash() -> void:
	set_process(false)
	create_tween().tween_property(_body, "position:y", 0.15, 0.9).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
