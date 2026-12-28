# SPDX-License-Identifier: GPL-3.0-or-later
class_name LandmarkView
extends EntityView
## Ziviles Gebäude, das Trupps besetzen. Die Fahne am Mast zeigt, wer es hält. Während ein Trupp es
## besetzt, sinkt die alte, und die neue steigt.

const NEUTRAL := Color(0.86, 0.87, 0.82)

var state := {claim = 0.0, claimer = -1, is_contested = false, seconds = 0.0, visible = true}
var _model := {}
var _flag := MeshInstance3D.new()
var _cloth: StandardMaterial3D
var _movers: Array[MeshInstance3D] = []
var _hands: Array[Node3D] = []
var _time := 0.0


## `turn` ist die Drehung zur Straße, `style` eine Bauweise aus `HouseFactory`.
func setup(style: String, turn: float) -> void:
	_model = LandmarkFactory.build(type.id, type.size, style)
	rotation.y = turn
	for mesh: ArrayMesh in [_model.pad, _model.body]:
		var part := _part(mesh)
		part.set_instance_shader_parameter(&"powered", 1.0)
		add_child(part)
	for mover: Dictionary in _model.movers:
		var piece := _part(mover.mesh)
		piece.position = mover.at
		piece.set_instance_shader_parameter(&"powered", 1.0)
		add_child(piece)
		_movers.append(piece)
	if _model.has("clock"):
		for length: float in [0.62, 0.95]:
			_hands.append(House.pointer(length * (_model.get("hand", 1.0) as float), _model.clock))
			add_child(_hands[-1])
	if _model.has("sign"):
		var letters := Label3D.new()
		letters.text = _model.sign.text
		letters.position = _model.sign.at
		letters.pixel_size = _model.sign.width
		letters.font_size = 64
		letters.outline_size = 0
		letters.shaded = true
		add_child(letters)
	_flag.mesh = LandmarkFactory.flag()
	_cloth = _team_material()
	_cloth.cull_mode = BaseMaterial3D.CULL_DISABLED
	_flag.material_override = _cloth
	add_child(_flag)
	_raise()


func apply(new_state: Dictionary) -> void:
	state = new_state
	player = state.player
	_raise()


## Wessen Fahne ist zu sehen, und wie hoch hängt sie?
func _raise() -> void:
	var shown: int = player
	var height := 1.0
	if state.claimer >= 0:
		var share: float = state.claim
		if player >= 0:
			# Erst muss die alte herunter.
			height = absf(1.0 - share * 2.0)
			shown = player if share < 0.5 else state.claimer
		else:
			height = share
			shown = state.claimer
	_flag.visible = shown >= 0
	if shown >= 0:
		_cloth.albedo_color = TEAM_COLORS[shown]
		_cloth.emission = TEAM_COLORS[shown]
	_flag.position = _model.pole + Vector3(0.1, lerpf(LandmarkFactory.FLAG.y + 0.6, LandmarkFactory.FLAG_TOP, height), 0.0)


func _process(delta: float) -> void:
	_time += delta
	# Der Wind kommt für alle aus derselben Richtung.
	_flag.global_rotation = Vector3(0.0, 0.35 + 0.3 * sin(_time * 0.9) + 0.1 * sin(_time * 2.7), 0.0)
	for i in _movers.size():
		var mover: Dictionary = _model.movers[i]
		var turn := _time / (mover.period as float) * TAU
		_movers[i].basis = Basis(mover.axis, sin(turn) * mover.reach if mover.reach > 0.0 else turn)
	if _hands:
		var minutes := Town.START_TIME + _time / 60.0
		_hands[0].rotation.z = -minutes / 720.0 * TAU
		_hands[1].rotation.z = -minutes / 60.0 * TAU


## Mündungen der Kamine und die Fackel, falls es eine gibt
func smoke() -> Array[Vector3]:
	return _model.smoke


func flare() -> Vector3:
	return _model.get("flare", Vector3.INF)


## Über dem Gebäude steht, wem es gehört.
func top() -> Vector3:
	return position + Vector3.UP * minf(_model.height + 2.0, 24.0)


func is_hit_by(origin: Vector3, direction: Vector3) -> bool:
	var size := Vector3(_model.size.x, minf(_model.height, 16.0), _model.size.y)
	var box := AABB(Vector3(-size.x / 2.0, 0.0, -size.z / 2.0), size)
	var here := global_transform.affine_inverse()
	return box.intersects_ray(here * origin, here.basis * direction) != null
