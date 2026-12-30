# SPDX-License-Identifier: GPL-3.0-or-later
class_name Effects
extends Node3D
## Geschosse, Mündungsfeuer, Einschläge, Explosionen, Brände, Abgase und Spuren am Boden.

const PUFF_SHADER := preload("res://scripts/puff.gdshader")
const SHELL_HEIGHT := 1.7
const LIGHTS := 14
## So viele Werte beschreiben ein Geschoss in `RtsSimulation.projectiles`.
const STRIDE := 9
## So lange bleiben Spuren von Fahrzeugen und Einschläge sichtbar.
const TRACK_SECONDS := 80.0
const SCAR_SECONDS := 240.0
## Abstand der Stücke einer Fahrspur in Metern.
const TRACK_STEP := 1.2
## So viel Luft lassen Geschosse über einem Dach.
const ROOF_GAP := 2.4

var battlefield: Battlefield
var camera: RtsCamera
var sounds: Sounds
## Dächer, über die alles hinwegfliegt
var skyline: Skyline
## Drohnen, die ein Trupp gerade steuert, nach dessen Kennung: `node` ist, wo sie fliegt, `weapon` ihre Waffe
## und `left` der Weg bis zum Ziel in Metern.
var feeds: Dictionary[int, Dictionary] = {}

var _now := 0.0
## Fliegende Geschosse nach Art: Panzergranaten, Leuchtspuren, Raketen, Artilleriegranaten.
var _shells: MultiMesh
var _tracers: MultiMesh
var _missiles: MultiMesh
var _rounds: MultiMesh
## Geschosse der Schläge nach Waffe.
var _strikes: Dictionary[int, MultiMesh] = {}
var _fire: Swarm
var _flash: Swarm
var _smoke: Swarm
var _dust: Swarm
var _flame: Swarm
var _shards: Swarm
var _sparks: Swarm
var _marks: Swarm
## Große Trichter. Sie brauchen ein feineres Netz, um dem Relief zu folgen.
var _craters: Swarm
var _lights: Array[OmniLight3D] = []
## Kraft und Restzeit jedes Lichts.
var _glow: Array[Vector3] = []
var _next_light := 0
## Dauerhafte Quellen: Brände und Kamine.
var _sources: Array[Dictionary] = []


func _ready() -> void:
	_shells = _swarm_of(_streak(0.07, 2.6, Color(1.0, 0.75, 0.35) * 4.0))
	_tracers = _swarm_of(_streak(0.028, 1.9, Color(1.0, 0.8, 0.45) * 3.0))
	_missiles = _swarm_of(_missile())
	_rounds = _swarm_of(_streak(0.12, 0.75, Color(0.16, 0.13, 0.11)))

	_dust = _puffs("dirt", 300, 1, {foot = 0.5})
	_flame = _puffs("flame", 500, 2, {foot = 0.5, heat = 1.0, loop = 0.55})
	_smoke = _puffs("puff", 3600, 3, {})
	_flash = _puffs("puff", 300, 4, {ember = 1.7, last_frame = 26.0})
	_fire = _puffs("fireball", 90, 4, {foot = 0.5, heat = 1.0})

	var chunk := BoxMesh.new()
	chunk.size = Vector3.ONE
	_shards = Swarm.new(chunk, _material(preload("res://scripts/shard.gdshader")), 900)
	_shards.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(_shards)
	_sparks = Swarm.new(QuadMesh.new(), _material(preload("res://scripts/spark.gdshader")), 900)
	add_child(_sparks)
	_marks = Swarm.new(_sheet(3), _material(preload("res://scripts/mark.gdshader")), 9000)
	add_child(_marks)
	_craters = Swarm.new(_sheet(31), _material(preload("res://scripts/mark.gdshader")), 60)
	add_child(_craters)

	for i in LIGHTS:
		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.68, 0.38)
		light.visible = false
		add_child(light)
		_lights.append(light)
		_glow.append(Vector3.ZERO)


func _swarms() -> Array[Swarm]:
	return [_dust, _flame, _smoke, _flash, _fire, _shards, _sparks, _marks, _craters]


## Räumt für eine neue Partie auf. Vorher muss das Schlachtfeld stehen.
func reset() -> void:
	for swarm: Swarm in _swarms():
		swarm.clear()
	_sources.clear()
	battlefield.props.effects = self
	battlefield.town.effects = self
	for mouth in battlefield.backdrop.smoke:
		_steam(battlefield.backdrop, mouth.at, mouth.size)
	battlefield.wildlife.effects = self
	for swarm: Swarm in [_marks, _craters]:
		swarm.material_override = battlefield.shaded(preload("res://scripts/mark.gdshader"))
		(swarm.material_override as ShaderMaterial).render_priority = -1
	for kind: MultiMesh in [_shells, _tracers, _missiles, _rounds] + _strikes.values():
		kind.visible_instance_count = 0


## Lässt die Zeit für alle Effekte vergehen. In der Pause steht sie still.
func advance(delta: float) -> void:
	_now += delta
	battlefield.props.advance(delta)
	battlefield.town.advance(delta)
	for swarm: Swarm in _swarms():
		swarm.show_time(_now)
	for i in LIGHTS:
		if _lights[i].visible:
			_glow[i].y -= delta
			_lights[i].light_energy = _glow[i].x * maxf(_glow[i].y / _glow[i].z, 0.0)
			_lights[i].visible = _glow[i].y > 0.0
	_sources = _sources.filter(func(source: Dictionary) -> bool: return is_instance_valid(source.node) and _now < source.until)
	for source in _sources:
		while source.next < _now:
			source.next += source.pause * randf_range(0.8, 1.2)
			var node: Node3D = source.node
			source.emit.call(node.to_global(source.at))


## Geschosse aus `RtsSimulation.projectiles`. Die Flughöhe gibt es nur hier: Granaten der
## Artillerie fliegen im Bogen, Lenkwaffen ziehen Rauch hinter sich her. `strikes` sind die
## Modelle der Geschosse, mit denen Schläge geführt werden, nach Waffe. `air_height` nennt zu einem
## Ort die Höhe des Fluggeräts, das dort getroffen wird.
func show_shells(values: PackedFloat32Array, weapons: Array[Dictionary], strikes: Dictionary[int, Dictionary], air_height: Callable, delta: float) -> void:
	var counts: Dictionary[MultiMesh, int] = {_shells: 0, _tracers: 0, _missiles: 0, _rounds: 0}
	for kind: MultiMesh in _strikes.values():
		counts[kind] = 0
	var steered := feeds.duplicate()
	@warning_ignore("integer_division")
	for i in values.size() / STRIDE:
		var weapon := weapons[int(values[i * STRIDE + 3])]
		var share := values[i * STRIDE + 4]
		var length := maxf(values[i * STRIDE + 5], 1.0)
		if strikes.has(int(values[i * STRIDE + 3])):
			var number := int(values[i * STRIDE + 3])
			if not _strikes.has(number):
				_strikes[number] = _swarm_of(strikes[number].mesh, true)
			var spot := Vector2(values[i * STRIDE], values[i * STRIDE + 1])
			var place: Transform3D
			if weapon.from_jet:
				var rest := Vector2.from_angle(-values[i * STRIDE + 2]) * length * (1.0 - share)
				var is_airborne := values[i * STRIDE + 7] > 0.5
				var goal: float = air_height.call(spot + rest) if is_airborne else 0.8
				place = _air_place(spot, values[i * STRIDE + 2], share, length, goal, strikes[number].course, is_airborne)
			else:
				place = _strike_place(spot, values[i * STRIDE + 2], share, length, strikes[number].course)
			var pilot := int(values[i * STRIDE + 8])
			if pilot:
				_follow_drone(pilot, place, number, length * (1.0 - share))
				steered.erase(pilot)
			_draw_exhaust(place, strikes[number], weapon.speed * delta)
			_put(_strikes[number], counts, place)
			continue
		var is_from_air := values[i * STRIDE + 6] > 0.5
		var from := SHELL_HEIGHT
		if is_from_air:
			var flown := Vector2.from_angle(-values[i * STRIDE + 2]) * length * share
			from = air_height.call(Vector2(values[i * STRIDE], values[i * STRIDE + 1]) - flown) - 0.6
		var to := SHELL_HEIGHT
		if values[i * STRIDE + 7] > 0.5:
			var rest := Vector2.from_angle(-values[i * STRIDE + 2]) * length * (1.0 - share)
			to = air_height.call(Vector2(values[i * STRIDE], values[i * STRIDE + 1]) + rest)
		var rise := length * (0.24 if weapon.ballistic else (0.035 if weapon.guided else 0.0))
		var height := lerpf(from, to, share) + 4.0 * rise * share * (1.0 - share)
		var slope := (to - from + 4.0 * rise * (1.0 - 2.0 * share)) / length
		var at := battlefield.ground(values[i * STRIDE], values[i * STRIDE + 1]) + Vector3.UP * height
		if is_from_air and values[i * STRIDE + 7] < 0.5:
			var spot := Vector2(values[i * STRIDE], values[i * STRIDE + 1])
			var on := Vector2.from_angle(-values[i * STRIDE + 2])
			at.y = _over_roofs(spot, on, share, length, at.y)
			slope = _over_roofs(spot + on, on, share + 1.0 / length, length, at.y + slope) - at.y if share * length < length - 1.0 else slope
		var way := (Vector3.RIGHT.rotated(Vector3.UP, values[i * STRIDE + 2]) + Vector3.UP * slope).normalized()
		var kind := _shells
		if weapon.guided:
			kind = _missiles
			_draw_trail(at - way, way, weapon.speed * delta)
		elif weapon.ballistic:
			kind = _rounds
		elif not weapon.heavy:
			kind = _tracers
		_put(kind, counts, Transform3D(Basis(Quaternion(Vector3.UP, way)), at))
	for kind in counts:
		kind.visible_instance_count = counts[kind]
	for pilot: int in steered:
		feeds[pilot].node.queue_free()
		feeds.erase(pilot)


## Merkt sich, wo die Drohne eines Trupps gerade fliegt. Der Knoten gibt ihr den Klang.
func _follow_drone(pilot: int, place: Transform3D, weapon: int, left: float) -> void:
	if not feeds.has(pilot):
		var node := Node3D.new()
		add_child(node)
		feeds[pilot] = {node = node}
	feeds[pilot].weapon = weapon
	feeds[pilot].left = left
	(feeds[pilot].node as Node3D).transform = place


static func _put(kind: MultiMesh, counts: Dictionary[MultiMesh, int], place: Transform3D) -> void:
	var count: int = counts.get(kind, 0)
	if kind.instance_count <= count:
		kind.instance_count = count * 2 + 16
	kind.set_instance_transform(count, place)
	counts[kind] = count + 1


## Lage eines Geschosses, das einen Schlag führt, nach `share` seines `length` Meter langen Wegs.
func _strike_place(at: Vector2, turn: float, share: float, length: float, course: MissileFactory.Course) -> Transform3D:
	var flat := Vector3.RIGHT.rotated(Vector3.UP, turn)
	var way := Vector2(flat.x, flat.z)
	var level := _strike_level(at, way, share, length, course)
	# Am Ende des Wegs zeigt es dorthin, wohin es auf dem letzten Meter flog.
	var step := minf(1.0, length * 0.5) / length
	var slope := (level - _strike_level(at - way * step * length, way, share - step, length, course)) / (step * length)
	if share + step < 1.0:
		slope = (_strike_level(at + way * step * length, way, share + step, length, course) - level) / (step * length)
	return _pointing(at, level, flat + Vector3.UP * slope)


## Höhe in der Welt, in der es dort fliegt
func _strike_level(at: Vector2, way: Vector2, share: float, length: float, course: MissileFactory.Course) -> float:
	var height := _strike_height((1.0 - share) * length, course)
	if course == MissileFactory.Course.DRONE:
		# Ein Trupp startet sie aus der Hand.
		height *= smoothstep(-3.0, 16.0, share * length)
	return _over_roofs(at, way, share, length, battlefield.ground(at.x, at.y).y + height)


## Hebt eine Flughöhe über die Dächer an.
func _over_roofs(at: Vector2, way: Vector2, share: float, length: float, level: float) -> float:
	if skyline == null:
		return level
	var goal := at + way * (1.0 - share) * length
	var ground := battlefield.ground(goal.x, goal.y).y
	return Skyline.higher(level, skyline.along(at, ROOF_GAP, at - way * share * length, goal, ground))


## Lage einer Waffe, die ein Flugzeug aus seiner Flughöhe abgeworfen oder abgeschossen hat. `goal`
## ist die Höhe ihres Ziels.
func _air_place(at: Vector2, turn: float, share: float, length: float, goal: float, course: MissileFactory.Course, is_airborne: bool) -> Transform3D:
	var start := JetView.CRUISE - 1.0
	# Bomben fallen immer schneller, Lenkwaffen halten geradewegs auf ihr Ziel zu.
	var fallen := share * share if course == MissileFactory.Course.FALL else share
	var steepness := 2.0 * share if course == MissileFactory.Course.FALL else 1.0
	var flat := Vector3.RIGHT.rotated(Vector3.UP, turn)
	var level := battlefield.ground(at.x, at.y).y + lerpf(start, goal, fallen)
	if not is_airborne:
		level = _over_roofs(at, Vector2(flat.x, flat.z), share, length, level)
	return _pointing(at, level, flat + Vector3.UP * (goal - start) * steepness / length)


func _pointing(at: Vector2, level: float, direction: Vector3) -> Transform3D:
	var way := direction.normalized()
	var aside := way.cross(Vector3.UP).normalized()
	return Transform3D(Basis(way, aside.cross(way), aside), Vector3(at.x, level, at.y))


## Flughöhe, wenn es bis zum Ziel noch `left` Meter sind.
static func _strike_height(left: float, course: MissileFactory.Course) -> float:
	match course:
		MissileFactory.Course.ROCKET:
			# Steil von oben, der Aufstieg liegt weit hinter der Karte.
			return left * 1.15 + 1.0
		MissileFactory.Course.DRONE:
			return 1.4 + 9.0 * smoothstep(0.0, 26.0, left) + sin(left * 0.35) * 0.35
	return 2.0 + 24.0 * smoothstep(0.0, 62.0, left)


func _draw_exhaust(place: Transform3D, strike: Dictionary, length: float) -> void:
	var way := place.basis.x
	var tail: Vector3 = place.origin - way * strike.tail
	match strike.course:
		MissileFactory.Course.ROCKET, MissileFactory.Course.AIR:
			_draw_trail(tail, way, length)
		MissileFactory.Course.CRUISE:
			if length > 0.0:
				_puff(_smoke, tail, way * -3.0 + _any(0.3), Vector2(0.5, 1.9), randf_range(0.5, 0.9), 2.0, 0.2, Color(0.5, 0.5, 0.5, 0.12))


## Ein Geschoss wird abgefangen: `airborne` in der Luft durch die Flugabwehr, sonst kurz vor dem
## Ziel durch ein Schutzsystem. `strike` ist sein Modell oder leer.
func intercept(at: Vector3, airborne: bool, strike: Dictionary) -> void:
	if not airborne:
		burst(at + Vector3.UP * 3.0, 0.3)
		return
	var height := 9.0 if strike.get("course") == MissileFactory.Course.DRONE else 26.0
	burst(at + Vector3.UP * height, 0.45 if strike.get("course") == MissileFactory.Course.DRONE else 1.15)


## Rauch und Feuerschein hinter einer Rakete auf dem letzten Stück ihres Wegs.
func _draw_trail(at: Vector3, way: Vector3, length: float) -> void:
	var count := int(length / 0.8 + randf())
	for i in count:
		_puff(_smoke, at - way * (i + randf()) * length / count, _any(0.25), Vector2(0.45, randf_range(1.1, 1.6)), randf_range(0.9, 1.7), 1.5, 0.15, Color(0.76, 0.75, 0.73, 0.3))
	if length > 0.0:
		_puff(_flash, at, way * 20.0, Vector2(0.45, 0.2), 0.06, 1.0, 0.0, Color(0.6, 0.55, 0.5, 0.5))


## `way` ist die Richtung des Rohrs, `weapon` stammt aus `RtsSimulation.weapon_types`.
func muzzle_flash(at: Vector3, way: Vector3, weapon: Dictionary) -> void:
	if weapon.falling:
		sounds.play("bomb", at)
	elif weapon.is_drone:
		for i in 6:
			var out := Vector3.RIGHT.rotated(Vector3.UP, randf() * TAU)
			_puff(_smoke, battlefield.ground(at.x, at.z) + out * 0.5 + Vector3.UP * 0.2, out * randf_range(1.5, 3.5), Vector2(0.4, randf_range(1.0, 1.7)), randf_range(0.6, 1.1), 3.0, 0.2, _dust_color(0.25))
	elif weapon.guided:
		_launch(at, way)
		sounds.play("launch", at)
	elif weapon.kind == "small_arms":
		sounds.play("rifle", at)
		_light(at, 0.8, 4.0, 0.05)
		_puff(_flash, at, way * randf_range(2.0, 6.0), Vector2(0.12, 0.38), 0.08, 2.0, 0.0, Color(0.6, 0.55, 0.5, 0.45))
	elif not weapon.heavy:
		sounds.play("autocannon", at)
		_light(at, 2.0, 7.0, 0.07)
		for i in 2:
			_puff(_flash, at, way * randf_range(4.0, 12.0), Vector2(0.25, 0.8), 0.12, 2.0, 0.0, Color(0.6, 0.55, 0.5, 0.5))
		_puff(_smoke, at, way * 2.0 + _any(0.5), Vector2(0.4, 1.4), 1.0, 2.0, 0.4, Color(0.55, 0.53, 0.5, 0.18))
	else:
		sounds.play("howitzer" if weapon.ballistic else "cannon", at)
		_cannon(at, way, 1.35 if weapon.ballistic else 1.0)


## Rakete verlässt das Rohr: Rauch nach vorne und als Rückstrahl nach hinten.
func _launch(at: Vector3, way: Vector3) -> void:
	_light(at, 3.5, 12.0, 0.16)
	for i in 5:
		_puff(_smoke, at, way * randf_range(1.0, 7.0) + _any(0.9), Vector2(0.5, randf_range(1.6, 2.6)), randf_range(1.0, 2.2), 2.6, 0.5, Color(0.74, 0.73, 0.7, 0.36))
		_puff(_smoke, at - way * 1.6, way * randf_range(-15.0, -4.0) + _any(1.2), Vector2(0.5, randf_range(1.8, 3.2)), randf_range(1.0, 2.0), 3.2, 0.4, Color(0.7, 0.68, 0.64, 0.36))
	for i in 3:
		_puff(_flash, at - way * 1.4, way * randf_range(-14.0, -3.0), Vector2(0.4, 1.3), 0.16, 3.0, 0.0, Color(0.5, 0.42, 0.34, 0.7))


func _cannon(at: Vector3, way: Vector3, size: float) -> void:
	_light(at, 7.0 * size, 20.0 * size, 0.14)
	var side := way.cross(Vector3.UP).normalized()
	for i in 6:
		_puff(_flash, at, way * randf_range(6.0, 34.0) + _any(1.5), Vector2(0.9, randf_range(2.0, 3.4)) * size, randf_range(0.14, 0.28), 5.0, 0.6, Color(0.5, 0.42, 0.34, 0.8))
	for i in int(9 * size):
		_puff(_smoke, at, way * randf_range(2.0, 15.0) + side * randf_range(-3.0, 3.0) * size + _any(0.8), Vector2(0.9, randf_range(2.6, 4.4)) * size,
			randf_range(1.4, 2.8) * size, 3.5, 0.5, Color(0.62, 0.6, 0.57, 0.34))
	# Der Druck wirbelt unter der Mündung Staub auf.
	var below := battlefield.ground(at.x, at.z) + Vector3.UP * 0.4
	for i in 7:
		var out := Vector3.RIGHT.rotated(Vector3.UP, randf() * TAU)
		_puff(_smoke, below + out * 0.8, out * randf_range(3.0, 7.0) + way * 2.0, Vector2(0.8, randf_range(2.4, 3.6)), randf_range(0.9, 1.7), 3.2, 0.35, _dust_color(0.4))


## `target` ist "unit", "squad", "structure" oder leer für den Boden.
func impact(at: Vector3, target: String, weapon: Dictionary) -> void:
	var heavy: bool = weapon.heavy
	var strength := 1.0 if heavy else (0.12 if weapon.kind == "small_arms" else 0.35)
	if not heavy:
		battlefield.props.graze(at, _any(1.0) * Vector3(1, 0, 1))
	if target.is_empty() or target == "squad":
		_ground_burst(at + _any(0.8) * Vector3(1, 0, 1), strength)
		sounds.play("explosion_small" if heavy else "dirt", at, 0.8 if heavy else strength * 3.0)
		if weapon.kind == "shaped_charge":
			_flare(at + Vector3.UP * 0.6, 0.8)
		return
	var spot := at + Vector3.UP * (1.5 if target == "unit" else 2.4)
	sounds.play("explosion_small" if heavy else "ricochet", at, 1.0 if heavy else strength * 3.0)
	if strength < 0.2:
		for i in 3:
			_spark(spot + _any(0.9), _any(1.0).normalized() * randf_range(3.0, 9.0) + Vector3.UP * 3.0, 0.05, randf_range(0.15, 0.35))
		return
	_light(spot, 5.0 * strength, 12.0, 0.12)
	for i in int(24 * strength) + 4:
		_spark(spot, _any(1.0).normalized() * randf_range(5.0, 20.0) * (0.5 + strength * 0.6) + Vector3.UP * 4.0, 0.09 * (0.6 + strength * 0.5), randf_range(0.25, 0.7))
	for i in 3 if heavy else 1:
		_puff(_flash, spot, _any(3.0 * strength), Vector2(0.6, 2.4) * (0.4 + strength * 0.6), 0.2, 3.0, 0.8, Color(0.35, 0.28, 0.22, 0.8))
	for i in 5 if heavy else 1:
		_puff(_smoke, spot, _any(2.4 * strength) + Vector3.UP, Vector2(0.7, 2.8) * (0.4 + strength * 0.6), randf_range(0.9, 2.0), 2.2, 0.8, Color(0.26, 0.25, 0.24, 0.42))
	if target == "structure":
		_puff(_dust, at + _any(1.0) * Vector3(1, 0, 1), Vector3.ZERO, Vector2(2.5, 4.5) * (0.4 + strength * 0.6), 1.5, 1.0, 0.0, Color(0.72, 0.69, 0.64, 0.6))
	if weapon.kind == "shaped_charge":
		_flare(spot, 1.2)
	if heavy:
		_scatter_shards(spot, 5, 8.0, Color(0.16, 0.15, 0.14), 0.13, 0.5)


## Kurzer Feuerball eines Gefechtskopfs.
func _flare(at: Vector3, size: float) -> void:
	_light(at, 8.0 * size, 16.0 * size, 0.2)
	for i in int(7 * size):
		_puff(_flash, at, _any(6.0 * size), Vector2(0.8, 2.8) * size, randf_range(0.16, 0.36), 3.0, 1.0, Color(0.38, 0.3, 0.23, 0.8))
	for i in int(6 * size):
		_puff(_smoke, at, _any(4.0 * size) + Vector3.UP * 1.5, Vector2(1.0, 3.6) * size, randf_range(1.4, 2.8), 1.8, 0.8, Color(0.17, 0.165, 0.16, 0.45))


## Treffer in der Luft oder ein Geschoss, das am Ziel vorbei zerplatzt.
func air_burst(at: Vector3, weapon: Dictionary, hit: bool) -> void:
	if weapon.kind == "small_arms":
		if hit:
			_spark(at + _any(1.0), _any(8.0), 0.05, 0.25)
	elif weapon.guided:
		burst(at, 0.55)
	else:
		# Wölkchen der Maschinenkanonen
		sounds.play("flak", at)
		_puff(_flash, at + _any(1.2), Vector3.ZERO, Vector2(0.3, 0.9), 0.1, 1.0, 0.0, Color(0.5, 0.42, 0.34, 0.7))
		_puff(_smoke, at + _any(1.2), _any(0.6), Vector2(0.5, 1.7), randf_range(0.8, 1.5), 1.5, 0.3, Color(0.2, 0.19, 0.185, 0.45))


## Explosion in der Luft, ohne Spuren am Boden.
func burst(at: Vector3, size: float) -> void:
	sounds.play("explosion_medium" if size > 0.9 else "explosion_small", at, 0.7 + size * 0.5)
	_light(at, 13.0 * size, 34.0 * size, 0.3)
	for i in int(14 * size) + 3:
		_puff(_flash, at, _any(11.0 * size), Vector2(1.4, 4.6) * size, randf_range(0.2, 0.5), 3.0, 0.6, Color(0.36, 0.28, 0.22, 0.85))
	for i in int(16 * size) + 4:
		_puff(_smoke, at, _any(7.0 * size), Vector2(1.6, 5.6) * size, randf_range(1.6, 3.6), 1.8, 0.4, Color(0.15, 0.145, 0.14, 0.5))
	for i in int(34 * size):
		_spark(at, _any(1.0).normalized() * randf_range(8.0, 26.0) * sqrt(size), 0.1, randf_range(0.4, 1.1))
	_scatter_shards(at, int(12 * size), 10.0, Color(0.13, 0.125, 0.12), 0.24, 0.7)


## Staub, den der Abwind eines Hubschraubers am Boden aufwirbelt.
func rotor_wash(at: Vector3) -> void:
	var out := Vector3.RIGHT.rotated(Vector3.UP, randf() * TAU)
	var foot := battlefield.ground(at.x + out.x * 5.0, at.z + out.z * 5.0) + Vector3.UP * 0.4
	_puff(_smoke, foot, out * randf_range(4.0, 8.0), Vector2(1.3, randf_range(3.4, 5.4)), randf_range(1.0, 1.9), 1.4, 0.25, _dust_color(0.2 * battlefield.look.dust))


## Rauchfahne einer beschädigten Maschine, bei schweren Schäden mit Flammen.
func trail_smoke(vehicle: VehicleView, at: Vector3, delta: float) -> void:
	vehicle.fume -= delta
	if vehicle.fume > 0.0:
		return
	vehicle.fume = lerpf(0.12, 0.4, vehicle.health * 2.0)
	var engine := vehicle.global_transform * at
	_puff(_smoke, engine, Vector3(0, 2.2, 0) + _any(0.4), Vector2(0.7, 3.0), randf_range(2.0, 3.6), 0.4, 0.8, Color(0.14, 0.135, 0.13, 0.42))
	if vehicle.health < 0.25:
		_puff(_flame, engine - Vector3.UP * 0.3, Vector3.ZERO, Vector2(1.2, 1.7), 0.7, 1.0, 0.0, Color(0.12, 0.11, 0.1, 0.5))


## Kondensfaden an einer Flügelspitze
func vapour(at: Vector3, velocity: Vector2, delta: float) -> void:
	var way := Vector3(velocity.x, 0.0, velocity.y)
	var count := int(way.length() * delta / 0.7 + randf())
	for i in count:
		_puff(_smoke, at - way * delta * randf(), way * 0.06, Vector2(0.16, 0.5), randf_range(0.45, 0.75), 1.0, 0.0, Color(0.9, 0.92, 0.95, 0.2))


## Zerstörung eines Fahrzeugs. Art: "vehicle", "ammo" für eine Munitionsexplosion, "fuel" für
## brennenden Treibstoff.
func explosion(at: Vector3, kind := "vehicle") -> void:
	var size := 1.0
	match kind:
		"ammo":
			size = 1.3
			# Stichflamme aus dem Turmkranz
			for i in 26:
				_puff(_flash, at + Vector3.UP * 1.8 + _any(0.4), Vector3(randf_range(-2.0, 2.0), randf_range(14.0, 34.0), randf_range(-2.0, 2.0)),
					Vector2(0.8, randf_range(2.0, 3.6)), randf_range(0.3, 0.75), 2.4, 1.0, Color(0.4, 0.3, 0.22, 0.8))
			for i in 60:
				_spark(at + Vector3.UP * 2.0, Vector3(randf_range(-7.0, 7.0), randf_range(8.0, 30.0), randf_range(-7.0, 7.0)), 0.11, randf_range(0.6, 1.5))
		"fuel":
			size = 1.12
			for i in 5:
				_puff(_flame, at + _any(2.0) * Vector3(1, 0, 1), Vector3.ZERO, Vector2(2.4, 3.6), randf_range(2.0, 4.5), 1.0, 0.0, Color(0.2, 0.18, 0.16, 0.7))
	_blast(at, size)


## Einschlag mit Sprengwirkung bis `radius` Meter, etwa von Artillerie und Bomben.
func detonate(at: Vector3, radius: float) -> void:
	var size := radius / 6.0
	_blast(at, size)
	_ground_burst(at, size * 1.6)


## Mehrere Explosionen über die Fläche eines Gebäudes, dazu Staub vom Einsturz. Danach brennt es noch.
func collapse(view: StructureView) -> void:
	var at := view.position
	var size: Vector2 = view.state.size
	for i in 8:
		var offset := Vector3(randf_range(-0.4, 0.4) * size.x, randf_range(0.0, 3.0), randf_range(-0.4, 0.4) * size.y)
		get_tree().create_timer(i * 0.2 + randf() * 0.1).timeout.connect(_blast.bind(at + offset, randf_range(0.8, 1.5)))
	tumble(view, size)
	# Wo Öl oder Treibstoff lagert, lodert es länger.
	var fuel := 2.0 if view.type.income > 0 else 1.0
	for i in 3 if size.x > 12.0 else 1:
		var spot := Vector3(randf_range(-0.3, 0.3) * size.x, 0.6, randf_range(-0.3, 0.3) * size.y)
		burn(view, spot, randf_range(1.8, 2.8) * sqrt(fuel), randf_range(16.0, 30.0) * fuel, randf_range(25.0, 45.0))
	if camera:
		camera.shake(at, 1.6)


## Ein ziviles Gebäude stürzt ein. Lagert dort Treibstoff, fliegt es in mehreren Schlägen in die Luft.
func wreck(view: LandmarkView) -> void:
	var size: Vector2 = view.type.size
	var burns: bool = view.type.fire_seconds > 0
	for i in 12 if burns else 5:
		var spot := view.to_global(Vector3(randf_range(-0.42, 0.42) * size.x, randf_range(0.0, 5.0), randf_range(-0.42, 0.42) * size.y))
		var boom := explosion.bind(spot, "fuel") if burns and i % 3 == 0 else _blast.bind(spot, randf_range(0.8, 1.5))
		get_tree().create_timer(i * 0.22 + randf() * 0.1).timeout.connect(boom)
	tumble(view, size)
	if not burns:
		for i in 2:
			burn(view, Vector3(randf_range(-0.3, 0.3) * size.x, 0.6, randf_range(-0.3, 0.3) * size.y), randf_range(1.6, 2.4), randf_range(12.0, 20.0), randf_range(20.0, 35.0))
	if camera:
		camera.shake(view.position, 2.4 if burns else 1.4)


## Brand in den Trümmern einer Raffinerie. Auch ringsum brennen Lachen, so weit, wie es gefährlich ist.
func blaze(view: LandmarkView, delta: float) -> void:
	view.fume -= delta
	if view.fume > 0.0:
		return
	view.fume = 0.045
	sounds.burn(view, 0.6)
	var half: Vector2 = view.type.size / 2.0
	# Zum Ende hin wird es kleiner.
	var share := clampf(view.state.fire / minf(view.type.fire_seconds, 12.0), 0.35, 1.0)
	var spot := randi() % 7
	var chance := hash(Vector2i(view.id, spot))
	var place := Vector3(((chance % 100) / 50.0 - 1.0) * 0.8 * half.x, 0.5, ((chance / 100 % 100) / 50.0 - 1.0) * 0.8 * half.y)
	_puff(_flame, view.to_global(place) + _any(1.6) * Vector3(1, 0.2, 1), Vector3.UP * 1.4, Vector2(2.6, 4.6) * share, randf_range(0.7, 1.3), 1.0, 0.4, Color(0.12, 0.11, 0.1, 0.6))
	if spot < 3:
		_puff(_smoke, view.to_global(place) + Vector3.UP * 3.0 + _any(1.0), Vector3(0.6, randf_range(4.0, 6.0), 0.3) + _any(0.5), Vector2(2.6, randf_range(8.0, 12.0)) * share, randf_range(5.0, 8.0), 0.2, 1.0, Color(0.05, 0.047, 0.045, 0.62))
	elif spot == 3:
		_light(view.to_global(place) + Vector3.UP * 4.0, 7.0 * share, 34.0, 0.35)
	var puddle := hash(Vector2i(view.id, 100 + randi() % 14))
	var out := Vector2.from_angle(puddle % 628 / 100.0)
	var wall := minf(half.x / maxf(absf(out.x), 0.001), half.y / maxf(absf(out.y), 0.001))
	var reach: float = wall + view.type.fire_radius * (0.15 + (puddle / 1000 % 100) / 140.0)
	var at := view.to_global(Vector3(out.x * reach, 0.0, out.y * reach))
	_puff(_flame, battlefield.ground(at.x, at.z) + Vector3.UP * 0.3 + _any(0.7) * Vector3(1, 0, 1), Vector3.UP * 0.6, Vector2(0.9, 1.8) * share, randf_range(0.5, 0.9), 1.0, 0.3, Color(0.12, 0.11, 0.1, 0.5))


## Staub und Brocken von einem Bauwerk, das in sich zusammenfällt.
func tumble(view: Node3D, size: Vector2) -> void:
	var at := view.position
	for i in clampi(int(size.x * size.y / 7.0), 14, 40):
		var side := Vector2(randf_range(-0.5, 0.5) * size.x, randf_range(-0.5, 0.5) * size.y).rotated(-view.rotation.y)
		var out := Vector3(side.x, 0.0, side.y).normalized()
		_puff(_smoke, at + Vector3(side.x, randf_range(0.5, 3.0), side.y), out * randf_range(2.0, 9.0), Vector2(3.0, randf_range(7.0, 11.0)),
			randf_range(3.5, 7.5), 0.9, 0.5, Color(0.6, 0.57, 0.52, 0.5))
	_scatter_shards(at + Vector3.UP * 3.0, 24 if size.x < 13.0 else 70, 13.0, Color(0.2, 0.19, 0.175), 0.5, 0.0)
	sounds.play("collapse", at)
	if camera:
		camera.shake(at, 0.6)


## Rauch und Flammen aus den Löchern eines beschädigten Gebäudes.
func smoulder(view: EntityView, delta: float) -> void:
	if view.health > StructureView.SMOKING_HEALTH or not view.is_complete():
		return
	view.fume -= delta
	if view.fume > 0.0:
		return
	var wounds := view.wounds()
	if wounds.is_empty():
		return
	var burning := view.health < StructureView.BURNING_HEALTH
	view.fume = 0.085 if burning else 0.16
	# Der Rauch steigt vor allem aus den ersten beiden Löchern, sonst verteilte er sich zu sehr.
	var spot: Vector3 = wounds[randi() % mini(wounds.size(), 2)]
	_puff(_smoke, spot + Vector3.UP * 0.8, Vector3(0, randf_range(1.8, 3.0), 0) + _any(0.4), Vector2(1.2, 5.6 if burning else 4.2), randf_range(3.5, 6.0), 0.3, 0.9,
		Color(0.09, 0.085, 0.08, 0.5) if burning else Color(0.2, 0.195, 0.19, 0.42))
	if burning:
		sounds.burn(view, 0.6)
		if randf() < 0.75:
			_puff(_flame, wounds.pick_random() + _any(0.6) - Vector3.UP * 0.7, Vector3.ZERO, Vector2(1.7, 2.7), randf_range(0.6, 1.1), 1.0, 0.3, Color(0.12, 0.11, 0.1, 0.6))


## Mauerreste geben unter einem Fahrzeug nach.
func crumble(at: Vector3) -> void:
	for i in 4:
		_puff(_smoke, at + _any(1.6) * Vector3(1, 0, 1) + Vector3.UP * 0.6, _any(1.2) + Vector3.UP * 0.6, Vector2(1.2, 4.0), randf_range(1.2, 2.4), 1.4, 0.2, Color(0.55, 0.52, 0.48, 0.34))
	_scatter_shards(at + Vector3.UP * 0.8, 8, 5.0, Color(0.24, 0.23, 0.21), 0.3, 0.0)
	sounds.play("dirt", at, 1.4)


## Spritzer aus Bröckchen und Staub in einer Farbe: Glas, Stroh, Schnee, Melonen.
func splatter(at: Vector3, color: Color, count: int, speed: float, size: float) -> void:
	_scatter_shards(at, count, speed, color, size, 0.0)
	for i in ceili(count / 5.0):
		_puff(_smoke, at + _any(0.4), _any(speed * 0.35) + Vector3.UP, Vector2(0.5, 2.0), randf_range(0.6, 1.3), 2.4, -0.2, Color(color.r, color.g, color.b, 0.32))


## Funken von zerknülltem Blech
func crumple(at: Vector3) -> void:
	for i in 14:
		_spark(at + _any(0.8), _any(1.0).normalized() * randf_range(3.0, 10.0) + Vector3.UP * 3.0, 0.05, randf_range(0.2, 0.5))
	_scatter_shards(at, 8, 5.0, Color(0.2, 0.2, 0.2), 0.16, 0.0)
	dust(at, 3)


func dust(at: Vector3, count: int) -> void:
	for i in count:
		_puff(_smoke, at + _any(1.2) * Vector3(1, 0, 1) + Vector3.UP * 0.4, _any(1.4) + Vector3.UP * 0.6, Vector2(0.8, 3.2), randf_range(1.0, 1.9), 1.6, 0.2, _dust_color(0.3))


## Der Tank eines Autos geht hoch. Ohne Folgen für andere, deshalb kein `_blast`.
func pop(at: Vector3, size: float) -> void:
	sounds.play("explosion_small", at, size)
	_flare(at, size)


## Nasser Fleck
func puddle(at: Vector3, radius: float) -> void:
	_scar(battlefield.ground(at.x, at.z), radius, 2.0, 0.4)


## Wasser schießt aus dem Boden, am Ende immer schwächer.
func fountain(node: Node3D, seconds: float) -> void:
	var until := _now + seconds
	_add_source(node, Vector3.UP * 0.2, seconds, 0.035, func(spot: Vector3) -> void:
		var force := clampf((until - _now) / 6.0, 0.25, 1.0)
		var way := Vector3(randf_range(-1.3, 1.3), 17.0, randf_range(-1.3, 1.3)) * force
		_puff(_smoke, spot, way, Vector2(0.35, 1.7), randf_range(0.9, 1.5) * (0.6 + 0.4 * force), 2.1, -4.2 * force, Color(0.78, 0.87, 0.95, 0.42))
		_sparks.add(way * 0.75 + _any(1.2), Vector3(0.05, 1.3, _now), Vector3(battlefield.terrain.at(spot.x, spot.z), 0, 0), spot, Color(0.1, 0.14, 0.18)))


## Kurzschluss an einer Leitung
func arc(at: Vector3) -> void:
	_light(at, 5.0, 16.0, 0.25)
	for i in 30:
		_sparks.add(_any(1.0).normalized() * randf_range(3.0, 11.0), Vector3(0.06, randf_range(0.4, 1.1), _now), Vector3(battlefield.terrain.at(at.x, at.z), 0, 0), at, Color(0.55, 0.75, 1.0))


## Schweißarbeiten an einem Fahrzeug, das instand gesetzt wird.
func weld(vehicle: VehicleView) -> void:
	var side := Vector3(randf_range(-2.2, 2.2), randf_range(0.7, 1.7), (1.7 if randf() < 0.5 else -1.7))
	var at := vehicle.global_transform * side
	sounds.play("weld", at)
	_weld_at(at, 14)


## Jemand bessert ein Gebäude aus: Funken an den Außenwänden.
func patch(view: EntityView, delta: float) -> void:
	view.spark -= delta
	if view.spark > 0.0:
		return
	view.spark = randf_range(0.1, 0.35) if randf() < 0.75 else randf_range(0.7, 1.6)
	# Eine Zeit lang an derselben Stelle, dann an einer anderen Wand
	var turn := hash(Vector2i(view.id, int(_now / 2.5)))
	var half: Vector3 = Vector3(view.type.size.x, 0.0, view.type.size.y) * 0.42
	var along := (turn % 100) / 50.0 - 1.0
	var side := 1.0 if turn % 2 else -1.0
	var spot := Vector3(half.x * along, 0.0, half.z * side) if turn % 3 else Vector3(half.x * side, 0.0, half.z * along)
	var at := view.global_transform * (spot + Vector3.UP * (1.2 + (turn % 7) * 0.45)) + _any(0.2)
	if randf() < 0.25:
		sounds.play("weld", at, 0.7)
	_weld_at(at, 9)


## Ein Baum kracht zu Boden, Laub und Staub stieben auf.
func timber(at: Vector3) -> void:
	sounds.play("timber", at)
	for i in 5:
		_puff(_smoke, at + _any(1.8) + Vector3.UP * 0.8, _any(1.4) + Vector3.UP * 0.5, Vector2(1.0, 3.4), randf_range(1.0, 2.0), 1.4, 0.2, _dust_color(0.3))


## Ein Pionier gräbt und schiebt: Erde spritzt am Löffel auf, der Motor läuft unter Last. Wo Wald steht, sägt er
## erst, dann fliegen Späne.
func toil(vehicle: VehicleView, delta: float, fells := false) -> void:
	vehicle.pull = maxf(vehicle.pull, 1.4)
	vehicle.grit -= delta
	if vehicle.grit > 0.0:
		return
	vehicle.grit = randf_range(0.25, 0.7)
	var at := vehicle.tool_tip()
	at.y = battlefield.terrain.at(at.x, at.z) + 0.3
	if fells:
		_scatter_shards(at + Vector3.UP * 0.5, 9, 4.5, Color(0.52, 0.38, 0.2), 0.1, 0.0)
		if randf() < 0.45:
			sounds.play("saw", at)
		return
	_scatter_shards(at, 6, 3.5, Color(0.13, 0.085, 0.05), 0.16, 0.0)
	_puff(_smoke, at, Vector3.UP * 0.8 + _any(0.6), Vector2(0.8, randf_range(2.2, 3.6)), randf_range(1.0, 2.0), 1.4, 0.2, _dust_color(0.3))
	if randf() < 0.2:
		sounds.play("clank" if randf() < 0.5 else "crunch", at, 0.6)


## In einem Werk wird geschweißt, solange es etwas fertigt.
func fabricate(view: StructureView, delta: float) -> void:
	if not view.is_busy() or view.blackout:
		return
	view.spark -= delta
	if view.spark > 0.0:
		return
	var spots := view.sparks()
	if spots.is_empty():
		return
	# Kurze Stöße hintereinander, danach eine Pause
	view.spark = randf_range(0.08, 0.3) if randf() < 0.78 else randf_range(0.9, 2.4)
	if randf() < 0.12:
		sounds.play("weld", spots[0], 0.5)
	# Meistens arbeitet derselbe Schweißer weiter.
	var at := spots[int(_now / 3.0) % spots.size()] + _any(0.2)
	_weld_at(at, 7)


func _weld_at(at: Vector3, count: int) -> void:
	_light(at, 2.6, 9.0, 0.5)
	for i in count:
		_sparks.add(_any(1.0).normalized() * randf_range(1.5, 4.5) + Vector3.UP * 1.2, Vector3(0.035, randf_range(0.25, 0.7), _now),
			Vector3(battlefield.terrain.at(at.x, at.z), 0, 0), at, Color(1.0, 0.82, 0.5) if i % 3 else Color(0.65, 0.82, 1.0))


## Eine Drohne verliert die Verbindung und trudelt davon.
func jam(at: Vector3) -> void:
	sounds.play("jamming", at)
	for i in 14:
		_sparks.add(_any(1.0).normalized() * 6.0, Vector3(0.1, randf_range(0.2, 0.5), _now), Vector3(battlefield.terrain.at(at.x, at.z), 0, 0), at, Color(0.4, 0.75, 1.0))
	float_text(at, "Signal gestört", Color(0.6, 0.85, 1.0))


## Text, der kurz aufsteigt und verblasst, etwa der Wert einer Lieferung.
func float_text(at: Vector3, text: String, color: Color) -> void:
	var label := Label3D.new()
	label.text = text
	label.modulate = color
	label.font_size = 64
	label.outline_size = 16
	label.pixel_size = 0.03
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.position = at
	add_child(label)
	var tween := label.create_tween().set_parallel()
	tween.tween_property(label, "position:y", at.y + 5.0, 1.6)
	tween.tween_property(label, "modulate:a", 0.0, 0.6).set_delay(1.0)
	tween.tween_property(label, "outline_modulate:a", 0.0, 0.6).set_delay(1.0)
	tween.chain().tween_callback(label.queue_free)


## Feuer und Rauch an `node`: erst Flammen, danach nur noch Rauch.
func burn(node: Node3D, at: Vector3, size: float, flames: float, smoke: float) -> void:
	sounds.burn(node, flames)
	_add_source(node, at, flames, 0.16, func(spot: Vector3) -> void:
		_puff(_flame, spot + _any(size * 0.35) * Vector3(1, 0, 1), Vector3.ZERO, Vector2(0.8, 1.25) * size, randf_range(0.7, 1.3), 1.0, 0.3, Color(0.12, 0.11, 0.1, 0.6)))
	_add_source(node, at + Vector3.UP * size * 0.5, flames + smoke, 0.17, func(spot: Vector3) -> void:
		_puff(_smoke, spot + _any(size * 0.2), Vector3(0, randf_range(2.4, 3.6), 0) + _any(0.3), Vector2(0.7, 2.7) * size, randf_range(4.0, 6.5), 0.25, 0.9, Color(0.085, 0.08, 0.078, 0.55)))


## Nebelwerfer: Im Halbkreis vor dem Rohr platzen Nebelkörper, der erste dichte Rauch steht sofort.
func launch_smoke(at: Vector3, way: Vector3) -> void:
	sounds.play("smoke", at)
	var ahead := Vector3(way.x, 0.0, way.z).normalized()
	for i in 9:
		var side := ahead.rotated(Vector3.UP, lerpf(-1.4, 1.4, i / 8.0))
		var spot := at + side * randf_range(7.0, 10.0)
		spot.y = battlefield.terrain.at(spot.x, spot.z) + 3.0
		_puff(_flash, spot, Vector3.ZERO, Vector2(0.5, 1.5), 0.14, 0.0, 0.0, Color(1.0, 0.94, 0.8, 0.9))
		for k in 5:
			_puff(_smoke, spot + _any(1.0), _any(4.5) + Vector3.DOWN, Vector2(1.6, randf_range(5.5, 8.5)), randf_range(2.6, 4.2), 1.6, 0.1, Color(0.86, 0.87, 0.88, 0.62))
	for i in 16:
		var out := Vector3.RIGHT.rotated(Vector3.UP, randf() * TAU)
		_puff(_smoke, at + ahead * 2.0 + Vector3.UP * randf_range(0.6, 2.2), out * randf_range(2.0, 8.0), Vector2(2.4, randf_range(6.0, 9.0)), randf_range(2.4, 4.0), 1.4, 0.1, Color(0.84, 0.85, 0.86, 0.6))


## Täuschkörper: Fackeln fallen brennend zu beiden Seiten, dazwischen glitzert eine Wolke aus Düppeln.
func decoys(craft: AircraftView) -> void:
	var frame := craft.global_transform
	var ahead := craft.velocity()
	var foot := frame.origin - frame.basis.x * 1.5
	sounds.play("flares", foot)
	_light(foot, 6.0, 30.0, 0.7)
	for i in 8:
		var start := _now + (i >> 1) * 0.13
		var side := frame.basis.z * (1.0 if i % 2 else -1.0)
		var speed := ahead * 0.7 + side * randf_range(6.0, 10.0) - frame.basis.x * randf_range(1.0, 5.0) + Vector3.UP * randf_range(-1.0, 2.5)
		_add_source(self, Vector3.ZERO, 1.7 + (i >> 1) * 0.13, 0.025, func(_spot: Vector3) -> void:
			var age := _now - start
			if age < 0.0:
				return
			var at := foot + speed * (1.0 - exp(-1.3 * age)) / 1.3 + Vector3.DOWN * 2.6 * age * age
			_puff(_flash, at, Vector3.ZERO, Vector2(1.1, 0.5), 0.09, 0.0, 0.0, Color(1.0, 0.86, 0.62, 1.0))
			_puff(_smoke, at, _any(0.3), Vector2(0.25, randf_range(1.0, 1.6)), randf_range(1.2, 2.4), 1.0, 0.1, Color(0.88, 0.88, 0.9, 0.34)))
	for i in 46:
		var spot := foot + _any(2.4) - ahead * randf() * 0.3
		_puff(_flash, spot, ahead * 0.25 + _any(3.0) + Vector3.DOWN, Vector2(0.09, 0.05), randf_range(0.5, 1.6), 1.6, 0.0, Color(0.92, 0.95, 1.0, 0.9))


## Hält die Nebelwände aus `RtsSimulation.clouds` dicht, bis sie verziehen.
func show_clouds(values: PackedFloat32Array, delta: float) -> void:
	for i in range(0, values.size(), 3):
		var left := values[i + 2]
		# Zum Ende hin kommt nichts mehr nach, dann lichtet sich der Rauch.
		if left < 2.0:
			continue
		for k in int(delta * 38.0 + randf()):
			var out := Vector2.from_angle(randf() * TAU) * sqrt(randf()) * (RtsSimulation.SMOKE_RADIUS - 1.0)
			var spot := Vector3(values[i] + out.x, 0.0, values[i + 1] + out.y)
			spot.y = battlefield.terrain.at(spot.x, spot.z) + randf_range(0.8, 3.6)
			_puff(_smoke, spot, Vector3(0.7, 0.25, 0.2) + _any(0.5), Vector2(4.0, randf_range(7.0, 10.0)), randf_range(2.8, 4.4), 0.5, 0.12, Color(0.83, 0.84, 0.86, 0.52))


## Dampf aus einem Kamin, solange es `node` gibt.
func chimney(node: Node3D, at: Vector3) -> void:
	_add_source(node, at, INF, 0.4, func(spot: Vector3) -> void:
		if node.get_meta("working", true):
			_puff(_smoke, spot, Vector3(0, 2.6, 0) + _any(0.25), Vector2(1.1, 5.0), randf_range(4.0, 6.0), 0.35, 0.8, Color(0.82, 0.82, 0.82, 0.3)))


## Dampf aus einem Kühlturm oder Schlot in der Ferne
func _steam(node: Node3D, at: Vector3, size: float) -> void:
	_add_source(node, at, INF, 0.55, func(spot: Vector3) -> void:
		_puff(_smoke, spot + _any(size * 0.5), Vector3(1.6, 3.4, 0.9) + _any(0.4), Vector2(1.6, 4.6) * size, randf_range(7.0, 10.0), 0.12, 0.7, Color(0.86, 0.86, 0.85, 0.36)))


## Fackel einer Raffinerie, solange es `node` gibt
func flare(node: Node3D, at: Vector3) -> void:
	_add_source(node, at, INF, 0.09, func(spot: Vector3) -> void:
		if node.get_meta("working", true):
			_puff(_flame, spot, Vector3(0.5, 2.2, 0.0) + _any(0.4), Vector2(1.0, 2.4), randf_range(0.5, 0.9), 1.0, 0.3, Color(0.12, 0.11, 0.1, 0.6)))


## Abgase, Staub und Spuren eines fahrenden Fahrzeugs. Beschädigte rauchen und brennen.
func drive(vehicle: VehicleView, delta: float) -> void:
	var frame := vehicle.global_transform
	var speed := vehicle.speed
	# Unter Last bläst der Motor dunklen Ruß aus, sonst flimmert nur dünner Dunst.
	var load := clampf(vehicle.pull * 0.35, 0.0, 1.0)
	vehicle.breath -= delta * (0.9 + speed * 0.25 + load * 22.0)
	if vehicle.breath <= 0.0 and vehicle.exhausts.size() > 0:
		vehicle.breath = 1.0
		for pipe: Vector3 in vehicle.exhausts:
			var away := (frame.basis * Vector3(pipe.x, 0.0, pipe.z)).normalized()
			if vehicle.exhaust_up:
				away = Vector3.UP
			var tone := lerpf(0.34, 0.07, load)
			_puff(_smoke, frame * pipe, away * lerpf(0.8, 3.4, load) + Vector3.UP * lerpf(0.3, 1.5, load) + _any(0.25),
				Vector2(0.35, lerpf(1.3, 3.4, load)), lerpf(0.9, 2.6, load) * randf_range(0.8, 1.2), 1.4, 0.8, Color(tone, tone * 0.97, tone * 0.94, lerpf(0.1, 0.55, load)))

	if vehicle.gauge > 0.0:
		vehicle.since_mark += speed * delta
		if vehicle.since_mark >= TRACK_STEP:
			_lay_track(vehicle, frame)
			vehicle.since_mark = 0.0
			if speed > 2.0:
				var foot := frame * Vector3(-vehicle.type.radius * 0.8, 0.3, randf_range(-0.5, 0.5) * vehicle.gauge)
				_puff(_smoke, foot, -frame.basis.x * 0.8 + Vector3.UP * 0.7 + _any(0.5), Vector2(1.0, randf_range(2.6, 4.2)), randf_range(1.4, 2.8), 1.2, 0.35,
					_dust_color(0.32 * battlefield.look.dust * clampf(speed / 9.0, 0.3, 1.2)))

	if vehicle.health < 0.5:
		trail_smoke(vehicle, Vector3(-vehicle.type.radius * 0.45, 1.9, 0.0), delta)


func _lay_track(vehicle: VehicleView, frame: Transform3D) -> void:
	var here := frame.origin
	var before := vehicle.last_mark
	vehicle.last_mark = here
	var way := Vector3(here.x - before.x, 0.0, here.z - before.z)
	if way.length() < 0.3 or way.length() > TRACK_STEP * 4.0:
		return
	var aside := Vector3(-way.z, 0.0, way.x).normalized() * (vehicle.gauge + vehicle.track_width)
	var run := fposmod(vehicle.travel, 10.0) / 10.0
	_marks.add(way * 1.12, Vector3(_now, TRACK_SECONDS, 0.0 if vehicle.tracked else 1.0), aside, (here + before) / 2.0,
		Color(vehicle.track_width / (vehicle.gauge + vehicle.track_width), run, 0.0, 0.62))
	for side: float in [-0.5, 0.5]:
		battlefield.trample(here + aside.normalized() * vehicle.gauge * side, 0.6)
	var ahead: Vector3 = here + way.normalized() * vehicle.type.radius * 0.8
	if battlefield.forest.grows(ahead):
		_fell(ahead, vehicle.gauge * 0.75, way.normalized())
	battlefield.props.cross(ahead, vehicle.gauge * 0.7, way.normalized(), vehicle.tracked)
	battlefield.town.cross(ahead, vehicle.tracked)


## Fällt Bäume, dabei fliegen Laub und Staub auf.
func _fell(at: Vector3, radius: float, way := Vector3.ZERO) -> void:
	for i in mini(battlefield.forest.knock(at, radius, way) * 3, 9):
		_puff(_smoke, at + way * 3.0 + _any(1.5) + Vector3.UP, _any(1.5), Vector2(1.0, 3.6), randf_range(1.0, 2.2), 1.4, 0.2, _dust_color(0.3))


## Explosion mit Feuerball, Trümmern, Druckwelle und Brandfleck. Größe 1 passt zu einem Panzer.
func _blast(at: Vector3, size: float) -> void:
	sounds.play("explosion_large" if size > 1.9 else "explosion_medium", at, size if size < 1.9 else size * 0.5)
	_light(at + Vector3.UP * 2.0, 16.0 * size, 34.0 * size, 0.55)
	_puff(_fire, at, Vector3.ZERO, Vector2(8.0, 11.5) * size * randf_range(0.9, 1.1), randf_range(2.0, 2.6), 1.0, 0.0, Color(0.2, 0.185, 0.175, 0.95))
	for i in int(6 * size) + 2:
		_puff(_flash, at + Vector3.UP + _any(size), _any(7.0 * size) + Vector3.UP * 3.0, Vector2(1.5, 4.0) * size, randf_range(0.18, 0.4), 3.0, 1.0, Color(0.4, 0.3, 0.22, 0.8))
	for i in int(34 * size):
		var way := Vector3(randfn(0.0, 1.0), absf(randfn(0.0, 1.0)) + 0.3, randfn(0.0, 1.0)).normalized()
		_spark(at + Vector3.UP, way * randf_range(8.0, 27.0) * sqrt(size), 0.12, randf_range(0.5, 1.4))
	_scatter_shards(at + Vector3.UP, int(16 * size), 12.0 * sqrt(size), Color(0.12, 0.115, 0.11), 0.3, 1.0)
	# Druckwelle: ein flacher Ring aus Staub
	var ground := battlefield.ground(at.x, at.z)
	for i in 14:
		var out := Vector3.RIGHT.rotated(Vector3.UP, i * TAU / 14.0 + randf() * 0.3)
		_puff(_smoke, ground + out * 1.5 * size + Vector3.UP * 0.5, out * randf_range(9.0, 14.0) * size, Vector2(1.4, 4.4) * size, randf_range(1.2, 2.2), 2.8, 0.3, _dust_color(0.34))
	for i in int(6 * size) + 2:
		_puff(_smoke, at + Vector3.UP * randf_range(2.0, 5.0) * size + _any(size), Vector3(0, randf_range(1.5, 3.5), 0) + _any(1.0), Vector2(2.5, 6.5) * size,
			randf_range(3.5, 6.5), 0.5, 0.8, Color(0.13, 0.125, 0.12, 0.42))
	_scar(ground, 4.6 * size, 2.0, 0.85)
	battlefield.trample(ground, 3.4 * size)
	_fell(ground, 5.5 * size)
	battlefield.props.blast(ground, 4.6 * size)
	battlefield.town.blast(ground, 4.6 * size)
	battlefield.wildlife.startle(ground, 70.0 + 25.0 * size)
	if camera:
		camera.shake(at, size)


## Einschlag im Boden: Erde spritzt hoch, ein Trichter bleibt.
func _ground_burst(at: Vector3, strength: float) -> void:
	var soil: Color = battlefield.look.mud
	_puff(_dust, at, Vector3.ZERO, Vector2(3.0, 5.5) * (0.35 + strength * 0.65), 1.3 + strength * 0.5, 1.0, 0.0, _dust_color(0.75))
	for i in int(8 * strength) + 1:
		_puff(_smoke, at + Vector3.UP * 0.4, Vector3(randf_range(-2.0, 2.0), randf_range(4.0, 12.0), randf_range(-2.0, 2.0)) * (0.4 + strength * 0.6),
			Vector2(0.5, 2.6) * (0.4 + strength * 0.6), randf_range(0.7, 1.7), 2.4, -0.4, Color(soil.r * 0.8, soil.g * 0.8, soil.b * 0.8, 0.5))
	_scatter_shards(at, int(20 * strength) + 2, 10.0 * (0.5 + strength * 0.5), soil * 0.42, 0.2, 0.0)
	if strength > 0.6:
		_scar(at, 2.1 * strength + 0.6, 3.0, 0.9)
		battlefield.trample(at, 1.3 * strength)
		_fell(at, 2.6 * strength)
		battlefield.props.blast(at, 2.6 * strength)
		battlefield.town.blast(at, 2.6 * strength)
		battlefield.wildlife.startle(at, 60.0)


func _scatter_shards(at: Vector3, count: int, speed: float, color: Color, size: float, heat: float) -> void:
	for i in count:
		var way := Vector3(randfn(0.0, 0.7), randf_range(0.5, 1.5), randfn(0.0, 0.7)).normalized() * speed * randf_range(0.35, 1.0)
		var tone := color * randf_range(0.7, 1.3)
		_shards.add(way, Vector3(size * randf_range(0.35, 1.0), randf_range(6.0, 14.0), _now),
			Vector3(battlefield.terrain.at(at.x, at.z) + 0.03, randf_range(0.5, 2.5), heat * randf()), at + _any(0.3), tone)


func _scar(at: Vector3, radius: float, kind: float, strength: float) -> void:
	var turn := Vector3.RIGHT.rotated(Vector3.UP, randf() * TAU) * radius * 2.0
	var swarm := _craters if radius > 5.0 else _marks
	swarm.add(turn, Vector3(_now, SCAR_SECONDS, kind), Vector3(-turn.z, 0.0, turn.x), at, Color(0, 0, 0, strength))


func _spark(at: Vector3, speed: Vector3, size: float, life: float) -> void:
	_sparks.add(speed, Vector3(size, life, _now), Vector3(battlefield.terrain.at(at.x, at.z), 0, 0), at, Color(1.0, randf_range(0.45, 0.75), 0.2))


func _puff(swarm: Swarm, at: Vector3, speed: Vector3, sizes: Vector2, life: float, drag: float, lift: float, color: Color) -> void:
	swarm.add(speed, Vector3(sizes.x, sizes.y, life), Vector3(drag, lift, _now), at, color)


func _light(at: Vector3, energy: float, reach: float, seconds: float) -> void:
	var light := _lights[_next_light]
	light.position = at
	light.omni_range = reach
	light.light_energy = energy
	light.visible = true
	_glow[_next_light] = Vector3(energy, seconds, seconds)
	_next_light = (_next_light + 1) % LIGHTS


func _add_source(node: Node3D, at: Vector3, seconds: float, pause: float, emit: Callable) -> void:
	_sources.append({node = node, at = at, until = _now + seconds, pause = pause, next = _now + randf() * pause, emit = emit})


func _dust_color(strength: float) -> Color:
	var mud: Color = battlefield.look.mud
	var tone := mud.lerp(Color(0.8, 0.76, 0.68), 0.35)
	return Color(tone.r, tone.g, tone.b, strength)


static func _any(reach: float) -> Vector3:
	return Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * reach


func _puffs(sheet: String, capacity: int, priority: int, settings: Dictionary) -> Swarm:
	var material := _material(PUFF_SHADER)
	material.render_priority = priority
	material.set_shader_parameter("sheet", load("res://assets/textures/%s.webp" % sheet))
	for key: String in settings:
		material.set_shader_parameter(key, settings[key])
	var swarm := Swarm.new(QuadMesh.new(), material, capacity)
	add_child(swarm)
	return swarm


## Ebene mit `cuts` Unterteilungen je Seite.
static func _sheet(cuts: int) -> PlaneMesh:
	var mesh := PlaneMesh.new()
	mesh.size = Vector2.ONE
	mesh.subdivide_width = cuts
	mesh.subdivide_depth = cuts
	return mesh


## Leuchtender oder dunkler Strich entlang +y.
static func _streak(radius: float, length: float, color: Color) -> Mesh:
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = length
	mesh.radial_segments = 6
	mesh.rings = 2
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	mesh.material = material
	return mesh


## Rakete mit Leitwerk und glühendem Triebwerk, Spitze nach +y.
static func _missile() -> Mesh:
	var kit := MeshKit.new()
	kit.tube(&"body", 0.1, 1.5, Vector3.ZERO, Vector3.UP, -1.0, 8)
	kit.tube(&"body", 0.1, 0.32, Vector3.UP * 0.9, Vector3.UP, 0.02, 8)
	for i in 2:
		kit.box(&"fin", Vector3(0.62, 0.26, 0.02), Vector3.DOWN * 0.6, Vector3(0.0, i * PI / 2.0, 0.0), 0.004)
	kit.tube(&"glow", 0.07, 0.6, Vector3.DOWN * 1.05, Vector3.DOWN, 0.01, 8)
	var materials: Dictionary[StringName, Material] = {}
	for key: StringName in [&"body", &"fin", &"glow"]:
		var material := StandardMaterial3D.new()
		material.albedo_color = {&"body": Color(0.62, 0.62, 0.58), &"fin": Color(0.2, 0.2, 0.2), &"glow": Color(1.0, 0.7, 0.35) * 5.0}[key]
		if key == &"glow":
			material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		materials[key] = material
	return kit.finish(materials)


func _swarm_of(mesh: Mesh, shadows := false) -> MultiMesh:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = multimesh
	if not shadows:
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)
	return multimesh


static func _material(shader: Shader) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
	return material
