# SPDX-License-Identifier: GPL-3.0-or-later
class_name StructureView
extends EntityView
## Darstellung eines Gebäudes. Während des Baus wächst es hinter einem Gerüst aus dem Boden. Treffer
## reißen Löcher, aus denen es raucht und brennt, und nach der Zerstörung bleibt eine Ruine.

## Ab hier gibt es das erste Loch, danach je zehn Prozent Schaden ein weiteres.
const SOUND_HEALTH := 0.9
const SMOKING_HEALTH := 0.62
const BURNING_HEALTH := 0.36

## Letzter Stand aus `RtsSimulation.structures`.
var state := {}

var _body: MeshInstance3D
var _scaffold: MeshInstance3D
var _height: float
## Drehbare Waffe auf bewaffneten Gebäuden.
var _gun: Node3D
var _muzzle: Vector3
var _aim: Vector3
var _fixed := false
## Anbau, wächst aus dem Dach, sobald er bestellt ist.
var _annex: MeshInstance3D
## Schwengel der Ölpumpe, wippt, solange sie fördert.
var _beam: Node3D
var _swing := randf() * TAU
var _pad: MeshInstance3D
var _model := {}
var _breakage: Breakage
## Wo es zuletzt eingeschlagen hat, dort entsteht das nächste Loch.
var _struck: Array[Vector4] = []
## Merkposten für `Effects.smoulder`.
var fume := 0.0


## `model` stammt aus `StructureFactory.build`, `player` und `type` müssen gesetzt sein.
func setup(model: Dictionary) -> void:
	_model = model
	_height = model.height
	_pad = _part(model.pad)
	add_child(_pad)
	_body = _part(model.body)
	add_child(_body)
	if model.has("turret"):
		_gun = _part(model.turret)
		_gun.position = model.mount
		_muzzle = model.muzzle
		_aim = model.aim
		_fixed = model.get("fixed", false)
		_body.add_child(_gun)
	if model.has("beam"):
		_beam = _part(model.beam)
		_beam.position = model.pivot
		_body.add_child(_beam)
	if model.has("annex"):
		_annex = _part(model.annex)
		_annex.hide()
		_body.add_child(_annex)
	_breakage = Breakage.new(_body, model.size, _height)
	for part: Node3D in [_gun, _beam, _annex]:
		if part:
			_breakage.include(part)
	_scaffold = _part(model.scaffold)
	add_child(_scaffold)
	_add_marker(StructureFactory.frame(model.size))


func apply(value: Dictionary) -> void:
	state = value
	health = state.health
	_show_damage()
	_body.position.y = (state.built - 1.0) * _height
	# Kamine rauchen erst, wenn das Gebäude steht.
	_body.set_meta("working", is_complete())
	_scaffold.visible = state.built < 1.0
	if _annex:
		_annex.visible = state.annex >= 0.0
		_annex.scale.y = clampf(state.annex, 0.02, 1.0)
		_annex.position.y = _model.annex_floor * (1.0 - _annex.scale.y)
	if _gun and not _fixed:
		_gun.rotation.y = lerp_angle(_gun.rotation.y, state.gun - rotation.y, 0.4)


## Ein Hub der Pumpe dauert so lange wie ihr Klang.
func _process(delta: float) -> void:
	if _beam and is_pumping():
		_swing = fposmod(_swing + delta * TAU / 4.0, TAU)
		_beam.rotation.z = sin(_swing) * 0.24


## Ist es ein fertiger Förderturm?
func is_pumping() -> bool:
	return _beam != null and state.has("built") and is_complete()


func muzzle_direction() -> Vector3:
	return _gun.global_basis * _aim if _gun else Vector3.UP


func muzzle_position() -> Vector3:
	return _gun.global_transform * _muzzle if _gun else position


## Der sichtbare Teil, der beim Bau aus dem Boden wächst.
func body() -> Node3D:
	return _body


func is_complete() -> bool:
	return state.built >= 1.0


func has_annex() -> bool:
	return state.get("annex", -1.0) >= 1.0


## Wem das Gebäude in seiner Nähe hilft: Angaben mit `care_radius` oder leer.
func care() -> Dictionary:
	if state.is_empty() or not is_complete():
		return {}
	if type.care_radius > 0.0:
		return type
	return type.annex if has_annex() else {}


func is_hit_by(origin: Vector3, direction: Vector3) -> bool:
	var size := Vector3(state.size.x, _height, state.size.y)
	var box := AABB(position - Vector3(size.x, 0.0, size.z) / 2.0, size)
	return box.intersects_ray(origin, direction) != null


## Merkt sich einen Einschlag bei `at` als Stelle für das nächste Loch.
func strike(at: Vector3, from_above: bool) -> void:
	var hole := _breakage.hole_from(to_local(at), from_above)
	if hole.w > 0.0:
		_struck.append(hole)
		if _struck.size() > 4:
			_struck.pop_front()


## Ruß und Löcher passend zum Zustand. Wird repariert, schließen sie sich wieder.
func _show_damage() -> void:
	_breakage.blacken(snappedf(clampf(0.95 - health, 0.0, 1.0) * 0.72, 0.03) if is_complete() else 0.0)
	var due := clampi(ceili((SOUND_HEALTH - health) * 10.0), 0, Breakage.HOLES) if is_complete() else 0
	while _breakage.holes.size() > due:
		_breakage.mend()
	while _breakage.holes.size() < due:
		# Ohne beobachteten Treffer, etwa aus dem Nebel, irgendwo
		_breakage.open(_struck.pop_back() if _struck else _breakage.hole_anywhere())


## Stellen, aus denen es qualmt, in der Welt.
func wounds() -> Array[Vector3]:
	return _breakage.wounds()


func _team_material() -> Material:
	return StructureFactory.team_material(TEAM_COLORS[player] if player >= 0 else Color(0.8, 0.75, 0.6))


## Baut das Gebäude nach einem Verkauf ab und entfernt es dann.
func dismantle() -> void:
	_marker.free()
	_scaffold.visible = false
	var tween := create_tween()
	tween.tween_property(_body, "position:y", -_height, 2.2).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tween.tween_callback(queue_free)


## Lässt das Gebäude von oben her einstürzen. Stehen bleiben Mauerreste und Schutt.
func collapse() -> void:
	_marker.free()
	_scaffold.visible = false
	if _annex:
		_annex.hide()
	set_process(false)
	_body.set_meta("working", false)
	var rubble := _part(_model.rubble)
	add_child(rubble)
	_pad.set_instance_shader_parameter(&"soot", 0.55)
	var tween := create_tween().set_parallel()
	_breakage.collapse(tween, rubble)
	if _gun:
		tween.tween_property(_gun, "position:y", _gun.position.y - 0.7, Breakage.COLLAPSE_SECONDS * 0.5)
		tween.tween_property(_gun, "rotation:x", randf_range(0.25, 0.5), Breakage.COLLAPSE_SECONDS * 0.5)
	if _beam:
		tween.tween_property(_beam, "position:y", 1.0, Breakage.COLLAPSE_SECONDS * 0.7).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
		tween.tween_property(_beam, "rotation:z", 0.35, Breakage.COLLAPSE_SECONDS * 0.7)


## Ein Fahrzeug bricht durch die Ruine. Liefert, ob dort noch etwas stand.
func break_through(at: Vector3) -> bool:
	return _breakage.break_through(to_local(at))


## Lässt die Ruine im Boden verschwinden.
func sink() -> void:
	var tween := create_tween()
	tween.tween_property(self, "position:y", position.y - 3.5, 4.0)
	tween.tween_callback(queue_free)
