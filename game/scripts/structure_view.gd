# SPDX-License-Identifier: GPL-3.0-or-later
class_name StructureView
extends EntityView
## Darstellung eines Gebäudes. Während des Baus wächst es hinter einem Gerüst aus dem Boden. Treffer
## reißen Löcher, aus denen es raucht und brennt, und nach der Zerstörung bleibt eine Ruine.

## So viele Löcher kann `damage.gdshaderinc` zeigen.
const HOLES := 8
## Ab hier gibt es das erste Loch, danach je zehn Prozent Schaden ein weiteres.
const SOUND_HEALTH := 0.9
const SMOKING_HEALTH := 0.62
const BURNING_HEALTH := 0.36
const COLLAPSE_SECONDS := 2.4
## So hoch bleiben die Mauern der Ruine im Mittel stehen.
const RUIN_HEIGHT := 0.9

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
var _rubble: MeshInstance3D
var _model := {}
## Mitte und Radius der Löcher im System des Modells.
var _holes: Array[Vector4] = []
## Wo es zuletzt eingeschlagen hat, dort entsteht das nächste Loch.
var _struck: Array[Vector4] = []
var _soot := 0.0
## Merkposten für `Effects.smoulder`.
var fume := 0.0
## Nächstes Loch der Ruine, das ein Fahrzeug bricht.
var _next_gap := 0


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


## Merkt sich einen Einschlag bei `at` als Stelle für das nächste Loch. `from_above`: Das Geschoss
## kommt von oben, sonst von der Seite, die `at` am nächsten ist.
func strike(at: Vector3, from_above: bool) -> void:
	var spot := to_local(at)
	var half: Vector2 = _model.size / 2.0
	var from := Vector3(clampf(spot.x, -half.x * 0.8, half.x * 0.8), _height + 2.0, clampf(spot.z, -half.y * 0.8, half.y * 0.8))
	var way := Vector3.DOWN
	if not from_above:
		var rise := randf_range(1.4, clampf(_height * 0.5, 2.0, 4.8))
		if absf(spot.x) / half.x > absf(spot.z) / half.y:
			way = Vector3(-signf(spot.x), 0.0, randf_range(-0.15, 0.15))
		else:
			way = Vector3(randf_range(-0.15, 0.15), 0.0, -signf(spot.z))
		from = Vector3(spot.x, rise, spot.z) - way * (maxf(half.x, half.y) + 2.0)
	var hole := _hole_at(from, way)
	if hole.w > 0.0:
		_struck.append(hole)
		if _struck.size() > 4:
			_struck.pop_front()


## Loch, wo der Strahl das Gebäude trifft, mit Radius 0, wenn er vorbeigeht.
func _hole_at(from: Vector3, way: Vector3) -> Vector4:
	if not _model.has("solid"):
		_model.solid = (_model.body as ArrayMesh).generate_triangle_mesh()
	var hit: Dictionary = (_model.solid as TriangleMesh).intersect_ray(from, way.normalized())
	if hit.is_empty():
		return Vector4.ZERO
	var at: Vector3 = hit.position
	return Vector4(at.x, at.y, at.z, randf_range(1.15, 1.9) * clampf(_model.size.x / 20.0, 0.6, 1.1))


## Ruß und Löcher passend zum Zustand. Wird repariert, schließen sie sich wieder.
func _show_damage() -> void:
	var soot := snappedf(clampf(0.95 - health, 0.0, 1.0) * 0.72, 0.03) if is_complete() else 0.0
	if soot != _soot:
		_soot = soot
		_set_damage(&"soot", soot)
	var due := clampi(ceili((SOUND_HEALTH - health) * 10.0), 0, HOLES) if is_complete() else 0
	while _holes.size() > due:
		_holes.pop_back()
		_set_damage("hole_%d" % _holes.size(), Vector4.ZERO)
	while _holes.size() < due:
		# Ohne beobachteten Treffer, etwa aus dem Nebel, irgendwo
		var hole: Vector4 = _struck.pop_back() if _struck else Vector4.ZERO
		for attempt in 6:
			if hole.w > 0.0:
				break
			var way := Vector3.FORWARD.rotated(Vector3.UP, randf() * TAU)
			var target := Vector3(randf_range(-0.3, 0.3) * _model.size.x, randf_range(1.5, minf(_height * 0.6, 5.5)), randf_range(-0.3, 0.3) * _model.size.y)
			hole = _hole_at(target - way * 40.0, way)
		_set_damage("hole_%d" % _holes.size(), hole)
		_holes.append(hole)


func _set_damage(property: StringName, value: Variant) -> void:
	for part: Node3D in [_body, _gun, _beam, _annex, _rubble]:
		if part:
			(part as MeshInstance3D).set_instance_shader_parameter(property, value)


## Stellen, aus denen es qualmt, in der Welt.
func wounds() -> Array[Vector3]:
	var result: Array[Vector3] = []
	for hole in _holes:
		if hole.w > 0.0:
			result.append(_body.to_global(Vector3(hole.x, hole.y, hole.z)))
	return result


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
	_rubble = _part(_model.rubble)
	add_child(_rubble)
	_rubble.position.y = -2.2
	_set_damage(&"soot", 0.75)
	_rubble.set_instance_shader_parameter(&"soot", 0.3)
	_pad.set_instance_shader_parameter(&"soot", 0.55)
	var fall := func(height: float) -> void: _body.set_instance_shader_parameter(&"cut", height)
	var tween := create_tween().set_parallel()
	tween.tween_method(fall, _height + 1.0, RUIN_HEIGHT, COLLAPSE_SECONDS).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tween.tween_property(_rubble, "position:y", 0.0, COLLAPSE_SECONDS * 0.6).set_delay(COLLAPSE_SECONDS * 0.4)
	if _gun:
		tween.tween_property(_gun, "position:y", _gun.position.y - 0.7, COLLAPSE_SECONDS * 0.5)
		tween.tween_property(_gun, "rotation:x", randf_range(0.25, 0.5), COLLAPSE_SECONDS * 0.5)
	if _beam:
		tween.tween_property(_beam, "position:y", 1.0, COLLAPSE_SECONDS * 0.7).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
		tween.tween_property(_beam, "rotation:z", 0.35, COLLAPSE_SECONDS * 0.7)


## Ein Fahrzeug bricht durch die Ruine. Liefert, ob dort noch etwas stand.
func break_through(at: Vector3) -> bool:
	var spot := to_local(at)
	if absf(spot.x) > _model.size.x / 2.0 or absf(spot.z) > _model.size.y / 2.0:
		return false
	for hole in _holes:
		if Vector2(hole.x - spot.x, hole.z - spot.z).length() < 1.6:
			return false
	while _holes.size() < HOLES:
		_holes.append(Vector4.ZERO)
	_holes[_next_gap] = Vector4(spot.x, 1.2, spot.z, 2.7)
	_set_damage("hole_%d" % _next_gap, _holes[_next_gap])
	_next_gap = (_next_gap + 1) % HOLES
	return true


## Lässt die Ruine im Boden verschwinden.
func sink() -> void:
	var tween := create_tween()
	tween.tween_property(self, "position:y", position.y - 3.5, 4.0)
	tween.tween_callback(queue_free)
