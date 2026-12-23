# SPDX-License-Identifier: GPL-3.0-or-later
class_name Effects
extends Node3D
## Geschosse, Mündungsfeuer, Einschläge, Explosionen, Brände, Abgase und Spuren am Boden.

const PUFF_SHADER := preload("res://scripts/puff.gdshader")
const SHELL_HEIGHT := 1.7
const LIGHTS := 14
## So lange bleiben Spuren von Fahrzeugen und Einschläge sichtbar.
const TRACK_SECONDS := 80.0
const SCAR_SECONDS := 240.0
## Abstand der Stücke einer Fahrspur in Metern.
const TRACK_STEP := 1.2

var battlefield: Battlefield
var camera: RtsCamera

var _now := 0.0
var _shells := MultiMesh.new()
var _fire: Swarm
var _flash: Swarm
var _smoke: Swarm
var _dust: Swarm
var _flame: Swarm
var _shards: Swarm
var _sparks: Swarm
var _marks: Swarm
var _lights: Array[OmniLight3D] = []
## Kraft und Restzeit jedes Lichts.
var _glow: Array[Vector3] = []
var _next_light := 0
## Dauerhafte Quellen: Brände und Kamine.
var _sources: Array[Dictionary] = []


func _ready() -> void:
	var shell := CapsuleMesh.new()
	shell.radius = 0.07
	shell.height = 2.6
	shell.radial_segments = 6
	shell.rings = 2
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Color(1.0, 0.75, 0.35) * 4.0
	shell.material = glow
	_shells.transform_format = MultiMesh.TRANSFORM_3D
	_shells.mesh = shell
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = _shells
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)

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
	var ground := PlaneMesh.new()
	ground.size = Vector2.ONE
	ground.subdivide_width = 3
	ground.subdivide_depth = 3
	_marks = Swarm.new(ground, _material(preload("res://scripts/mark.gdshader")), 9000)
	add_child(_marks)

	for i in LIGHTS:
		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.68, 0.38)
		light.visible = false
		add_child(light)
		_lights.append(light)
		_glow.append(Vector3.ZERO)


## Räumt für eine neue Partie auf. Vorher muss das Schlachtfeld stehen.
func reset() -> void:
	for swarm: Swarm in [_dust, _flame, _smoke, _flash, _fire, _shards, _sparks, _marks]:
		swarm.clear()
	_sources.clear()
	_marks.material_override = battlefield.shaded(preload("res://scripts/mark.gdshader"))
	(_marks.material_override as ShaderMaterial).render_priority = -1
	_shells.visible_instance_count = 0


## Lässt die Zeit für alle Effekte vergehen. In der Pause steht sie still.
func advance(delta: float) -> void:
	_now += delta
	for swarm: Swarm in [_dust, _flame, _smoke, _flash, _fire, _shards, _sparks, _marks]:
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


## Geschosse aus `RtsSimulation.projectiles`: x, z, Drehung.
func show_shells(values: PackedFloat32Array) -> void:
	@warning_ignore("integer_division")
	var count := values.size() / 3
	if _shells.instance_count < count:
		_shells.instance_count = count * 2
	_shells.visible_instance_count = count
	for i in count:
		var at := battlefield.ground(values[i * 3], values[i * 3 + 1]) + Vector3.UP * SHELL_HEIGHT
		var turn := Basis(Vector3.UP, values[i * 3 + 2]) * Basis(Vector3.FORWARD, PI / 2.0)
		_shells.set_instance_transform(i, Transform3D(turn, at))


## `way` ist die Richtung des Rohrs.
func muzzle_flash(at: Vector3, way: Vector3, heavy: bool) -> void:
	if not heavy:
		_light(at, 2.0, 7.0, 0.07)
		for i in 2:
			_puff(_flash, at, way * randf_range(4.0, 12.0), Vector2(0.25, 0.8), 0.12, 2.0, 0.0, Color(0.6, 0.55, 0.5, 0.5))
		_puff(_smoke, at, way * 2.0 + _any(0.5), Vector2(0.4, 1.4), 1.0, 2.0, 0.4, Color(0.55, 0.53, 0.5, 0.18))
		return
	_light(at, 7.0, 20.0, 0.14)
	var side := way.cross(Vector3.UP).normalized()
	for i in 6:
		_puff(_flash, at, way * randf_range(6.0, 34.0) + _any(1.5), Vector2(0.9, randf_range(2.0, 3.4)), randf_range(0.14, 0.28), 5.0, 0.6, Color(0.5, 0.42, 0.34, 0.8))
	for i in 9:
		_puff(_smoke, at, way * randf_range(2.0, 15.0) + side * randf_range(-3.0, 3.0) + _any(0.8), Vector2(0.9, randf_range(2.6, 4.4)),
			randf_range(1.4, 2.8), 3.5, 0.5, Color(0.62, 0.6, 0.57, 0.34))
	# Der Druck wirbelt unter der Mündung Staub auf.
	var below := battlefield.ground(at.x, at.z) + Vector3.UP * 0.4
	for i in 7:
		var out := Vector3.RIGHT.rotated(Vector3.UP, randf() * TAU)
		_puff(_smoke, below + out * 0.8, out * randf_range(3.0, 7.0) + way * 2.0, Vector2(0.8, randf_range(2.4, 3.6)), randf_range(0.9, 1.7), 3.2, 0.35, _dust_color(0.4))


## `target` ist "unit", "structure" oder leer für den Boden.
func impact(at: Vector3, target: String, heavy: bool) -> void:
	var strength := 1.0 if heavy else 0.35
	if target.is_empty():
		_ground_burst(at, strength)
		return
	var spot := at + Vector3.UP * (1.5 if target == "unit" else 2.4)
	_light(spot, 5.0 * strength, 12.0, 0.12)
	for i in int(24 * strength) + 4:
		_spark(spot, _any(1.0).normalized() * randf_range(5.0, 20.0) * (0.5 + strength * 0.6) + Vector3.UP * 4.0, 0.09 * (0.6 + strength * 0.5), randf_range(0.25, 0.7))
	for i in 3 if heavy else 1:
		_puff(_flash, spot, _any(3.0 * strength), Vector2(0.6, 2.4) * (0.4 + strength * 0.6), 0.2, 3.0, 0.8, Color(0.35, 0.28, 0.22, 0.8))
	for i in 5 if heavy else 1:
		_puff(_smoke, spot, _any(2.4 * strength) + Vector3.UP, Vector2(0.7, 2.8) * (0.4 + strength * 0.6), randf_range(0.9, 2.0), 2.2, 0.8, Color(0.26, 0.25, 0.24, 0.42))
	if target == "structure":
		_puff(_dust, at + _any(1.0) * Vector3(1, 0, 1), Vector3.ZERO, Vector2(2.5, 4.5) * (0.4 + strength * 0.6), 1.5, 1.0, 0.0, Color(0.72, 0.69, 0.64, 0.6))
	if heavy:
		_scatter_shards(spot, 5, 8.0, Color(0.16, 0.15, 0.14), 0.13, 0.5)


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


## Mehrere Explosionen über die Fläche eines Gebäudes, dazu Staub vom Einsturz.
func collapse(at: Vector3, size: Vector2) -> void:
	for i in 8:
		var offset := Vector3(randf_range(-0.4, 0.4) * size.x, randf_range(0.0, 3.0), randf_range(-0.4, 0.4) * size.y)
		get_tree().create_timer(i * 0.2 + randf() * 0.1).timeout.connect(_blast.bind(at + offset, randf_range(0.8, 1.5)))
	for i in 34:
		var side := Vector2(randf_range(-0.5, 0.5) * size.x, randf_range(-0.5, 0.5) * size.y)
		var out := Vector3(side.x, 0.0, side.y).normalized()
		_puff(_smoke, at + Vector3(side.x, randf_range(0.5, 3.0), side.y), out * randf_range(2.0, 9.0), Vector2(3.0, randf_range(7.0, 11.0)),
			randf_range(3.5, 7.5), 0.9, 0.5, Color(0.6, 0.57, 0.52, 0.5))
	_scatter_shards(at + Vector3.UP * 3.0, 70, 13.0, Color(0.2, 0.19, 0.175), 0.5, 0.0)
	if camera:
		camera.shake(at, 1.6)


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
	_add_source(node, at, flames, 0.16, func(spot: Vector3) -> void:
		_puff(_flame, spot + _any(size * 0.35) * Vector3(1, 0, 1), Vector3.ZERO, Vector2(0.8, 1.25) * size, randf_range(0.7, 1.3), 1.0, 0.3, Color(0.12, 0.11, 0.1, 0.6)))
	_add_source(node, at + Vector3.UP * size * 0.5, flames + smoke, 0.17, func(spot: Vector3) -> void:
		_puff(_smoke, spot + _any(size * 0.2), Vector3(0, randf_range(2.4, 3.6), 0) + _any(0.3), Vector2(0.7, 2.7) * size, randf_range(4.0, 6.5), 0.25, 0.9, Color(0.085, 0.08, 0.078, 0.55)))


## Dampf aus einem Kamin, solange es `node` gibt.
func chimney(node: Node3D, at: Vector3) -> void:
	_add_source(node, at, INF, 0.4, func(spot: Vector3) -> void:
		if node.get_meta("working", true):
			_puff(_smoke, spot, Vector3(0, 2.6, 0) + _any(0.25), Vector2(1.1, 5.0), randf_range(4.0, 6.0), 0.35, 0.8, Color(0.82, 0.82, 0.82, 0.3)))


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
		vehicle.fume -= delta
		if vehicle.fume <= 0.0:
			vehicle.fume = lerpf(0.14, 0.4, vehicle.health * 2.0)
			var engine := frame * Vector3(-vehicle.type.radius * 0.45, 1.9, 0.0)
			_puff(_smoke, engine, Vector3(0, 2.2, 0) + _any(0.4), Vector2(0.7, 3.0), randf_range(2.0, 3.6), 0.4, 0.8, Color(0.14, 0.135, 0.13, 0.42))
			if vehicle.health < 0.25:
				_puff(_flame, engine - Vector3.UP * 0.3, Vector3.ZERO, Vector2(1.2, 1.7), 0.7, 1.0, 0.0, Color(0.12, 0.11, 0.1, 0.5))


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


## Explosion mit Feuerball, Trümmern, Druckwelle und Brandfleck. Größe 1 passt zu einem Panzer.
func _blast(at: Vector3, size: float) -> void:
	_light(at + Vector3.UP * 2.0, 16.0 * size, 34.0 * size, 0.55)
	_puff(_fire, at, Vector3.ZERO, Vector2(8.0, 11.5) * size * randf_range(0.9, 1.1), randf_range(2.0, 2.6), 1.0, 0.0, Color(0.34, 0.32, 0.31, 0.95))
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


func _scatter_shards(at: Vector3, count: int, speed: float, color: Color, size: float, heat: float) -> void:
	for i in count:
		var way := Vector3(randfn(0.0, 0.7), randf_range(0.5, 1.5), randfn(0.0, 0.7)).normalized() * speed * randf_range(0.35, 1.0)
		var tone := color * randf_range(0.7, 1.3)
		_shards.add(way, Vector3(size * randf_range(0.35, 1.0), randf_range(6.0, 14.0), _now),
			Vector3(battlefield.terrain.at(at.x, at.z) + 0.03, randf_range(0.5, 2.5), heat * randf()), at + _any(0.3), tone)


func _scar(at: Vector3, radius: float, kind: float, strength: float) -> void:
	var turn := Vector3.RIGHT.rotated(Vector3.UP, randf() * TAU) * radius * 2.0
	_marks.add(turn, Vector3(_now, SCAR_SECONDS, kind), Vector3(-turn.z, 0.0, turn.x), at, Color(0, 0, 0, strength))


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


static func _material(shader: Shader) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
	return material
