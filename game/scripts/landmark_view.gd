# SPDX-License-Identifier: GPL-3.0-or-later
class_name LandmarkView
extends EntityView
## Ziviles Gebäude, das Trupps besetzen. Die Fahne am Mast zeigt, wer es hält. Während ein Trupp es
## besetzt, sinkt die alte, und die neue steigt. Zerstört liegt es in Trümmern, bis Pioniere es wieder aufbauen.

const NEUTRAL := Color(0.86, 0.87, 0.82)
## Farbe seines Zeichens, wenn es zerstört ist
const LOST := Color(0.5, 0.49, 0.46)
## So hoch ragt eine Ruine, wenn man auf sie klickt.
const RUIN_CLICK := 3.5

## Letzter Stand aus `RtsSimulation.landmarks`
var state := {claim = 0.0, claimer = -1, is_contested = false, seconds = 0.0, visible = false, health = 1.0, is_ruin = false, fire = 0.0, rebuilt = -1.0}
## Hat es eben Schaden genommen?
var is_struck := false
var _model := {}
var _flag := MeshInstance3D.new()
var _cloth: StandardMaterial3D
var _movers: Array[MeshInstance3D] = []
var _hands: Array[Node3D] = []
var _letters: Label3D
var _time := 0.0
var _breakage: Breakage
## Nur in der Ruine: der Schutt und, solange sie jemand aufbaut, das Gerüst
var _rubble: MeshInstance3D
var _scaffold: MeshInstance3D
var _fall: Tween


## `turn` ist die Drehung zur Straße, `style` eine Bauweise aus `HouseFactory`.
func setup(style: String, turn: float) -> void:
	_model = LandmarkFactory.build(type.id, type.size, style)
	rotation.y = turn
	for mesh: ArrayMesh in [_model.pad, _model.body]:
		var part := _part(mesh)
		part.set_instance_shader_parameter(&"powered", 1.0)
		add_child(part)
		if mesh == _model.body:
			_breakage = Breakage.new(part, _model.size, _model.height)
	for mover: Dictionary in _model.movers:
		var piece := _part(mover.mesh)
		piece.position = mover.at
		piece.set_instance_shader_parameter(&"powered", 1.0)
		add_child(piece)
		_movers.append(piece)
		_breakage.smudge(piece)
	if _model.has("clock"):
		for length: float in [0.62, 0.95]:
			_hands.append(House.pointer(length * (_model.get("hand", 1.0) as float), _model.clock))
			add_child(_hands[-1])
	if _model.has("sign"):
		_letters = Label3D.new()
		_letters.text = _model.sign.text
		_letters.position = _model.sign.at
		_letters.pixel_size = _model.sign.width
		_letters.font_size = 64
		_letters.outline_size = 0
		_letters.shaded = true
		add_child(_letters)
	_flag.mesh = LandmarkFactory.flag()
	_cloth = _team_material()
	_cloth.cull_mode = BaseMaterial3D.CULL_DISABLED
	_flag.material_override = _cloth
	add_child(_flag)
	_raise()


## Liefert, ob es gerade vor aller Augen eingestürzt ist.
func apply(new_state: Dictionary) -> bool:
	# Wer etwas erst später wiedersieht, hat den Einsturz verpasst.
	var watched: bool = state.visible and new_state.visible
	if watched and (new_state.health > health or new_state.rebuilt > state.rebuilt and state.rebuilt >= 0.0):
		mending = 0.6
	is_struck = new_state.health < health
	state = new_state
	player = state.player
	health = state.health
	set_meta("working", not is_ruin())
	_raise()
	if not is_ruin():
		if _rubble:
			_stand_up()
		_breakage.show(health)
		return false
	var has_fallen := not _rubble
	if has_fallen:
		_come_down(watched)
	if is_rebuilt():
		_grow(state.rebuilt)
	return has_fallen and watched


func is_ruin() -> bool:
	return state.is_ruin


## Baut jemand die Ruine wieder auf, oder hat er wenigstens damit begonnen?
func is_rebuilt() -> bool:
	return state.is_ruin and state.rebuilt >= 0.0


func is_damaged() -> bool:
	return not state.is_ruin and type.hit_points > 0 and health < 1.0


## Hält es jemand, und lässt es sich zerstören?
func is_target() -> bool:
	return player >= 0 and not state.is_ruin and type.hit_points > 0


func is_complete() -> bool:
	return not is_ruin()


func wounds() -> Array[Vector3]:
	return _breakage.wounds()


## Merkt sich einen Einschlag bei `at` als Stelle für das nächste Loch.
func strike(at: Vector3, from_above: bool) -> void:
	_breakage.strike(to_local(at), from_above)


## Liegt der Punkt in den Mauern oder dicht davor?
func covers(at: Vector3, gap := 1.0) -> bool:
	var spot := to_local(at)
	return absf(spot.x) < _model.size.x / 2.0 + gap and absf(spot.z) < _model.size.y / 2.0 + gap


func _come_down(watched: bool) -> void:
	_rubble = _part(_model.rubble)
	add_child(_rubble)
	_show_fittings(false)
	if not watched:
		_breakage.level(_rubble)
		return
	_fall = create_tween().set_parallel()
	_breakage.collapse(_fall, _rubble)


func _grow(share: float) -> void:
	if _fall:
		_fall.kill()
		_fall = null
	if not _scaffold:
		_scaffold = _part(_model.scaffold)
		add_child(_scaffold)
	_breakage.regrow(share, _rubble)


func _stand_up() -> void:
	if _fall:
		_fall.kill()
		_fall = null
	_breakage.regrow(1.0, _rubble)
	_rubble.queue_free()
	_rubble = null
	if _scaffold:
		_scaffold.queue_free()
		_scaffold = null
	_show_fittings(true)


## Was sich dreht, die Zeiger der Uhr und der Schriftzug fehlen in der Ruine.
func _show_fittings(on: bool) -> void:
	for piece in _movers:
		piece.visible = on
	for hand in _hands:
		hand.visible = on
	if _letters:
		_letters.visible = on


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
		_cloth.albedo_color = Sides.color(shown)
		_cloth.emission = Sides.color(shown)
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
	if is_ruin():
		return position + Vector3.UP * 7.0
	return position + Vector3.UP * minf(_model.height + 2.0, 24.0)


func is_hit_by(origin: Vector3, direction: Vector3) -> bool:
	var size := Vector3(_model.size.x, RUIN_CLICK if is_ruin() else minf(_model.height, 16.0), _model.size.y)
	var box := AABB(Vector3(-size.x / 2.0, 0.0, -size.z / 2.0), size)
	var here := global_transform.affine_inverse()
	return box.intersects_ray(here * origin, here.basis * direction) != null
