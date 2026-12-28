# SPDX-License-Identifier: GPL-3.0-or-later
class_name House
extends Node3D
## Ein Haus oder Wahrzeichen in einer Ortschaft. Was ihm geschieht, entscheidet `Town`.

const TOUGHNESS: Dictionary[String, float] = {"flats": 5.0, "town_hall": 10.0, "petrol_station": 2.4}

var form := ""
## Übrige Standfestigkeit, eine Explosion wie die eines Panzers nimmt etwa 1.
var strength := 3.0
var is_fallen := false
var is_burning := false
## Hier brennt es. Beim Einsturz sinkt das Feuer mit.
var fire := Node3D.new()
var breakage: Breakage
var model := {}
## Zeiger der Uhr: Stunde, Minute
var hands: Array[Node3D] = []
## Bis dahin drehen sie durch.
var spinning := 0.0
var prices: Label3D

var _body: MeshInstance3D


func _init(what: String, style: String, size: Vector2, chance: RandomNumberGenerator) -> void:
	form = what
	strength = TOUGHNESS.get(form, 3.0)
	model = HouseFactory.build(form, style, size)
	_body = MeshInstance3D.new()
	_body.mesh = model.body
	_body.visibility_range_end = 480.0
	add_child(_body)
	add_child(fire)
	if model.has("pad"):
		var pad := MeshInstance3D.new()
		pad.mesh = model.pad
		pad.visibility_range_end = 480.0
		add_child(pad)
	_coat(_body, style, chance.randi(), chance.randi())
	breakage = Breakage.new(_body, model.size, model.height)
	if model.has("clock"):
		for length: float in [0.62, 0.95]:
			hands.append(pointer(length, model.clock))
			add_child(hands[-1])
	if model.has("board"):
		prices = Label3D.new()
		prices.position = model.board
		prices.pixel_size = 0.0105
		prices.font_size = 56
		prices.outline_size = 0
		prices.modulate = Color(1.0, 0.74, 0.2)
		prices.shaded = false
		add_child(prices)


## Streicht Wände und Dach an.
func _coat(part: MeshInstance3D, style: String, wall: int, roof: int) -> void:
	for i in part.mesh.get_surface_count():
		match (part.mesh as ArrayMesh).surface_get_name(i):
			"wall": part.set_surface_override_material(i, HouseFactory.paint(style, "wall", wall))
			"roof": part.set_surface_override_material(i, HouseFactory.paint(style, "roof", roof))


## Zeiger einer Uhr mit der Mitte `at`
static func pointer(length: float, at: Vector3) -> Node3D:
	var pivot := Node3D.new()
	pivot.position = at
	var bar := MeshInstance3D.new()
	var shape := BoxMesh.new()
	shape.size = Vector3(0.1, length, 0.04)
	shape.material = StructureFactory.fitting(Color(0.02, 0.02, 0.02), 0.6)
	bar.mesh = shape
	bar.position.y = length * 0.42
	pivot.add_child(bar)
	return pivot


## Stellt die Uhr, gezählt in Minuten seit Mitternacht.
func set_clock(minutes: float) -> void:
	if hands:
		hands[0].rotation.z = -TAU * minutes / 720.0
		hands[1].rotation.z = -TAU * minutes / 60.0


## Liegt der Punkt in den Mauern? `gap` weitet sie.
func covers(at: Vector3, gap := 0.0) -> bool:
	var spot := to_local(at)
	return absf(spot.x) < model.size.x / 2.0 + gap and absf(spot.z) < model.size.y / 2.0 + gap


## Abstand eines Punkts von den Mauern in der Ebene
func distance_to(at: Vector3) -> float:
	var spot := to_local(at)
	return Vector2(maxf(absf(spot.x) - model.size.x / 2.0, 0.0), maxf(absf(spot.z) - model.size.y / 2.0, 0.0)).length()


## Stürzt ein. Zwischen den Mauerresten bleibt Schutt.
func fall() -> void:
	is_fallen = true
	var rubble := MeshInstance3D.new()
	rubble.mesh = model.rubble
	rubble.visibility_range_end = 480.0
	add_child(rubble)
	for i in rubble.mesh.get_surface_count():
		for j in _body.mesh.get_surface_count():
			if (rubble.mesh as ArrayMesh).surface_get_name(i) == (_body.mesh as ArrayMesh).surface_get_name(j):
				rubble.set_surface_override_material(i, _body.get_surface_override_material(j))
	var tween := create_tween().set_parallel()
	breakage.collapse(tween, rubble)
	rubble.set_instance_shader_parameter(&"soot", 0.5)
	tween.tween_property(fire, "position", Vector3(fire.position.x * 0.4, 0.9, fire.position.z * 0.4), Breakage.COLLAPSE_SECONDS)
	for hand in hands:
		hand.hide()
	if prices:
		prices.hide()
