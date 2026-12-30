# SPDX-License-Identifier: GPL-3.0-or-later
class_name StructureView
extends EntityView
## Darstellung eines Gebäudes. Während des Baus wächst es hinter einem Gerüst aus dem Boden. Treffer
## reißen Löcher, aus denen es raucht und brennt, und nach der Zerstörung bleibt eine Ruine. Radare,
## Lüfter und Kräne bewegen sich, solange das Gebäude steht, Strom hat oder etwas fertigt.

## Ab hier gibt es das erste Loch, danach je zehn Prozent Schaden ein weiteres.
const SOUND_HEALTH := 0.9
const SMOKING_HEALTH := 0.62
const CLICK_HEIGHT := 9.0
const BURNING_HEALTH := 0.36
## Helligkeit des Arbeitslichts
const LAMP_ENERGY := 5.0

## Letzter Stand aus `RtsSimulation.structures`.
var state := {}
## Fraktion des Besitzers, danach richtet sich die Bauweise.
var faction := 0

var _body: MeshInstance3D
var _scaffold: MeshInstance3D
var _height: float
## Drehbare Waffe auf bewaffneten Gebäuden.
var _gun: Node3D
var _muzzle: Vector3
var _aim: Vector3
var _fixed := false
## Gewählter Ausbau, wächst aus dem Dach, sobald er bestellt ist, und sein Modell aus `AnnexFactory`
var _annex: MeshInstance3D
var _annex_model := {}
## Bewegliche Teile, ihre Angaben aus `movers` des Modells und wie weit jedes schon gelaufen ist.
var _movers: Array[MeshInstance3D] = []
var _moves: Array[Dictionary] = []
var _travel: Array[float] = []
var _pad: MeshInstance3D
## Absperrung, solange auf dem Bauplatz noch Wald steht, seine Fläche und die Zahl der Waldfelder zu Beginn
var _stakes: MeshInstance3D
var _plot := Vector2.ZERO
var _most_trees := 0
var _model := {}
var _breakage: Breakage
## Wo es zuletzt eingeschlagen hat, dort entsteht das nächste Loch.
var _struck: Array[Vector4] = []
## Merkposten für `Effects.smoulder` und `Effects.fabricate`.
var fume := 0.0
var spark := 0.0
## Restzeit des Schraubenschlüssels über dem Gebäude, solange es jemand ausbessert.
var mending := 0.0
## Restzeit, solange eine Werkstatt in ihrer Nähe ein Fahrzeug instand setzt
var serving := 0.0
var _lamps: Array[OmniLight3D] = []
## Ohne Strom gehen die Lichter aus, und die Radare bleiben stehen.
var blackout := false:
	set(value):
		blackout = value
		_show_lights()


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
	_breakage = Breakage.new(_body, model.size, _height)
	if _gun:
		_breakage.smudge(_gun)
	_set_moving(model.movers, _body)
	for spot: Vector3 in model.lamps:
		var lamp := OmniLight3D.new()
		lamp.position = spot
		lamp.light_color = Color(1.0, 0.86, 0.62)
		lamp.light_energy = 0.0
		lamp.omni_range = 8.5
		lamp.visible = false
		_body.add_child(lamp)
		_lamps.append(lamp)
	_scaffold = _part(model.scaffold)
	add_child(_scaffold)
	_plot = model.size
	_add_marker(StructureFactory.frame(model.size))


func height() -> float:
	return _height


func _set_moving(moves: Array[Dictionary], on: Node3D) -> void:
	for mover in moves:
		var piece := _part(mover.mesh)
		piece.position = mover.at
		on.add_child(piece)
		_movers.append(piece)
		_moves.append(mover)
		# Nicht alle gleichen Gebäude drehen im selben Takt.
		_travel.append(randf())
		_breakage.smudge(piece)
	set_process(not _movers.is_empty())


## Zeigt den gewählten Ausbau so weit, wie er gewachsen ist.
func _show_annex() -> void:
	var grown: float = state.get("annex", -1.0)
	if grown >= 0.0 and not _annex:
		_annex_model = AnnexFactory.build(planned_annex().id, _model.size, faction)
		_annex = _part(_annex_model.mesh)
		_body.add_child(_annex)
		_breakage.include(_annex)
		_set_moving(_annex_model.movers, _annex)
	if _annex:
		_annex.scale.y = clampf(grown, 0.02, 1.0)
		_annex.position.y = _annex_model.floor * (1.0 - _annex.scale.y)


## Erdwälle und Grassoden bekommen die Farben der Landschaft `look`.
func dress(look: Dictionary) -> void:
	for part: MeshInstance3D in [_body, _pad]:
		for i in part.mesh.get_surface_count():
			match part.mesh.surface_get_name(i):
				"turf":
					part.set_surface_override_material(i, FieldWorks.soil(look, 0))
				"earth":
					part.set_surface_override_material(i, FieldWorks.soil(look, 2))


func apply(value: Dictionary) -> void:
	if state.get("built", 0.0) >= 1.0 and value.health > health and value.visible:
		mending = 0.6
	state = value
	health = state.health
	_show_damage()
	_body.position.y = (state.built - 1.0) * _height
	# Kamine rauchen erst, wenn das Gebäude steht.
	_body.set_meta("working", is_complete())
	_show_lights()
	_show_felling()
	_scaffold.visible = state.built < 1.0 and not is_wooded()
	_show_annex()
	if _gun and not _fixed:
		_gun.rotation.y = lerp_angle(_gun.rotation.y, state.gun - rotation.y, 0.4)


## Müssen hier erst noch Bäume weichen? Dann stecken nur Pflöcke den Platz ab.
func is_wooded() -> bool:
	return state.get("trees", 0) > 0


## Wie weit die Rodung ist, von 0 bis 1
func felled() -> float:
	return 1.0 - state.trees / maxf(_most_trees, 1.0)


func _show_felling() -> void:
	_most_trees = maxi(_most_trees, state.get("trees", 0))
	_pad.visible = not is_wooded()
	_body.visible = not is_wooded()
	if is_wooded() and not _stakes:
		_stakes = _part(StructureFactory.site_stakes(_plot).finish(StructureFactory.pipe_materials()))
		add_child(_stakes)
	elif _stakes and not is_wooded():
		_stakes.queue_free()
		_stakes = null


func _process(delta: float) -> void:
	if not state.has("built") or not is_visible_in_tree():
		return
	for lamp in _lamps:
		lamp.light_energy = move_toward(lamp.light_energy, LAMP_ENERGY if is_busy() and not blackout else 0.0, delta * LAMP_ENERGY * 2.0)
		lamp.visible = lamp.light_energy > 0.0
	for i in _movers.size():
		var mover := _moves[i]
		if not _runs(mover.when):
			continue
		_travel[i] = fposmod(_travel[i] + delta / mover.period, 1.0)
		var turn := _travel[i] * TAU
		if mover.way != Vector3.ZERO:
			_movers[i].position = mover.at + mover.way * sin(turn)
		else:
			_movers[i].basis = Basis(mover.axis, sin(turn) * mover.reach if mover.reach > 0.0 else turn)


func _runs(when: StringName) -> bool:
	match when:
		&"busy":
			return is_busy()
		&"powered":
			return is_powered()
	return is_complete()


## Schießscharte eines Bunkers, aus der man in diese Richtung feuert
func embrasure(way: Vector3) -> Vector3:
	return position + way / maxf(absf(way.x), absf(way.z)) * 3.7 + Vector3.UP * 1.75


func is_powered() -> bool:
	return is_complete() and not blackout


## Fertigt es gerade etwas oder setzt etwas instand?
func is_busy() -> bool:
	return is_complete() and (serving > 0.0 or not (state.queue as PackedInt32Array).is_empty())


## Ist es ein fertiger Förderturm?
func is_pumping() -> bool:
	return type.income > 0 and state.has("built") and is_complete()


## Stellen in der Welt, an denen geschweißt wird.
func sparks() -> Array[Vector3]:
	var result: Array[Vector3] = []
	for spot: Vector3 in _model.sparks:
		result.append(_body.to_global(spot))
	return result


func _show_lights() -> void:
	var power := 1.0 if state.has("built") and is_powered() else 0.0
	if _body.get_instance_shader_parameter(&"powered") != power:
		_body.set_instance_shader_parameter(&"powered", power)
		for piece in _movers:
			piece.set_instance_shader_parameter(&"powered", power)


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


## Angaben zum gewählten Ausbau, auch wenn er noch wächst, sonst leer
func planned_annex() -> Dictionary:
	var choice: int = state.get("annex_choice", -1)
	return type.annexes[choice] if choice >= 0 else {}


## Kamine des fertigen Ausbaus
func annex_smoke() -> Array[Vector3]:
	return _annex_model.smoke if has_annex() else [] as Array[Vector3]


## Wem das Gebäude in seiner Nähe hilft: Angaben mit `care_radius` oder leer.
func care() -> Dictionary:
	if state.is_empty() or not is_complete():
		return {}
	if type.care_radius > 0.0:
		return type
	var annex := planned_annex() if has_annex() else {}
	return annex if annex.get("care_radius", 0.0) > 0.0 else {}


func is_hit_by(origin: Vector3, direction: Vector3) -> bool:
	# Masten und Kamine zählen nicht, sonst verdeckten sie beim Klicken, was dahinter steht.
	var size := Vector3(state.size.x, minf(_height, CLICK_HEIGHT), state.size.y)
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
	return StructureFactory.team_material(Sides.color(player))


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
	for lamp in _lamps:
		lamp.hide()
	set_process(false)
	blackout = true
	_body.set_meta("working", false)
	var rubble := _part(_model.rubble)
	add_child(rubble)
	_pad.set_instance_shader_parameter(&"soot", 0.55)
	var tween := create_tween().set_parallel()
	_breakage.collapse(tween, rubble)
	if _gun:
		tween.tween_property(_gun, "position:y", _gun.position.y - 0.7, Breakage.COLLAPSE_SECONDS * 0.5)
		tween.tween_property(_gun, "rotation:x", randf_range(0.25, 0.5), Breakage.COLLAPSE_SECONDS * 0.5)
	for piece in _movers:
		# Was sich eben noch drehte, liegt danach schief im Schutt.
		var tilt := Vector3(randf_range(-0.7, 0.7), piece.rotation.y, randf_range(0.3, 0.8) * (1.0 if randf() < 0.5 else -1.0))
		tween.tween_property(piece, "position:y", minf(piece.position.y, randf_range(0.8, 1.4)), Breakage.COLLAPSE_SECONDS * 0.7).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
		tween.tween_property(piece, "rotation", tilt, Breakage.COLLAPSE_SECONDS * 0.7).set_ease(Tween.EASE_IN)


## Ein Fahrzeug bricht durch die Ruine. Liefert, ob dort noch etwas stand.
func break_through(at: Vector3) -> bool:
	return _breakage.break_through(to_local(at))


## Lässt die Ruine im Boden verschwinden.
func sink() -> void:
	var tween := create_tween()
	tween.tween_property(self, "position:y", position.y - 3.5, 4.0)
	tween.tween_callback(queue_free)
