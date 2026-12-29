# SPDX-License-Identifier: GPL-3.0-or-later
class_name House
extends EntityView
## Ein Haus oder Wahrzeichen in einer Ortschaft. Zustand und Besatzung kommen aus der Simulation, wie es
## dabei aussieht, entscheidet `Town`. Halten es Trupps besetzt, weht auf dem Dach ihre Fahne.

## So hoch steht die Fahne über dem Dach.
const MAST := 4.6

var form := ""
## Bauweise der Landschaft, siehe `HouseFactory.STYLES`
var style := ""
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
var _flag: Node3D


func _init(what: String, how: String, size: Vector2, chance: RandomNumberGenerator) -> void:
	form = what
	style = how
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
	_coat(_body, chance.randi(), chance.randi())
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
	_add_marker(StructureFactory.frame(model.size))


## Streicht Wände und Dach an.
func _coat(part: MeshInstance3D, wall: int, roof: int) -> void:
	for i in part.mesh.get_surface_count():
		match (part.mesh as ArrayMesh).surface_get_name(i):
			"wall": part.set_surface_override_material(i, HouseFactory.paint(style, "wall", wall))
			"roof": part.set_surface_override_material(i, HouseFactory.paint(style, "roof", roof))


## Zeigt, wessen Trupps darin sitzen, -1 für niemanden.
func fly_flag(holder: int) -> void:
	player = holder
	if _flag:
		_flag.queue_free()
		_flag = null
	if holder < 0:
		selected = false
		return
	_flag = Node3D.new()
	var pole := MeshInstance3D.new()
	var shaft := CylinderMesh.new()
	shaft.top_radius = 0.06
	shaft.bottom_radius = 0.09
	shaft.height = MAST
	shaft.material = StructureFactory.fitting(Color(0.5, 0.5, 0.5), 0.5)
	pole.mesh = shaft
	pole.position.y = MAST / 2.0
	_flag.add_child(pole)
	var cloth := MeshInstance3D.new()
	cloth.mesh = LandmarkFactory.flag()
	var paint: StandardMaterial3D = _team_material()
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	cloth.material_override = paint
	cloth.position = Vector3(0.1, MAST - LandmarkFactory.FLAG.y / 2.0 - 0.1, 0.0)
	_flag.add_child(cloth)
	_flag.position = Vector3(model.size.x * 0.22, model.height - 1.4, 0.0)
	add_child(_flag)
	# Der Wind kommt für alle aus derselben Richtung.
	_flag.rotation.y = 0.35 - rotation.y


## Mündung an der Hauswand in Richtung `way`, jedes Mal an einem anderen Fenster
func embrasure(way: Vector3) -> Vector3:
	var out := (global_basis.inverse() * way).normalized()
	var half: Vector2 = model.size / 2.0
	var far := minf(half.x / maxf(absf(out.x), 0.001), half.y / maxf(absf(out.z), 0.001))
	var at := out * far + Vector3(-out.z, 0.0, out.x) * randf_range(-1.6, 1.6)
	var stories := maxi(int((model.height - 2.0) / 2.75), 1)
	return to_global(Vector3(clampf(at.x, -half.x, half.x), 1.8 + randi() % stories * 2.75, clampf(at.z, -half.y, half.y)))


## Über dem Haus steht, wer darin sitzt.
func top() -> Vector3:
	return global_position + Vector3.UP * (model.height + 2.0)


func is_hit_by(origin: Vector3, direction: Vector3) -> bool:
	var size := Vector3(model.size.x, model.height, model.size.y)
	var here := global_transform.affine_inverse()
	return AABB(Vector3(-size.x / 2.0, 0.0, -size.z / 2.0), size).intersects_ray(here * origin, here.basis * direction) != null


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
	fly_flag(-1)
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
