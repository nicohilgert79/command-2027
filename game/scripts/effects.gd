# SPDX-License-Identifier: GPL-3.0-or-later
class_name Effects
extends Node3D
## Leuchtspuren, Mündungsfeuer, Einschläge und Explosionen.

const SHELL_HEIGHT := 1.7

var battlefield: Battlefield

var _shells := MultiMesh.new()
var _puff := QuadMesh.new()


func _ready() -> void:
	var shell := BoxMesh.new()
	shell.size = Vector3(2.4, 0.1, 0.1)
	shell.material = _glow(Color(1.0, 0.75, 0.35), 5.0)
	_shells.transform_format = MultiMesh.TRANSFORM_3D
	_shells.mesh = shell
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = _shells
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)

	# Weicher runder Fleck, der sich immer zur Kamera dreht
	var fade := Gradient.new()
	fade.set_color(0, Color.WHITE)
	fade.set_color(1, Color(1, 1, 1, 0))
	var blob := GradientTexture2D.new()
	blob.gradient = fade
	blob.fill = GradientTexture2D.FILL_RADIAL
	blob.fill_from = Vector2(0.5, 0.5)
	blob.fill_to = Vector2(0.5, 0.0)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.vertex_color_use_as_albedo = true
	material.albedo_texture = blob
	_puff.material = material


## Geschosse aus `RtsSimulation.projectiles`: x, z, Drehung.
func show_shells(values: PackedFloat32Array) -> void:
	@warning_ignore("integer_division")
	var count := values.size() / 3
	if _shells.instance_count < count:
		_shells.instance_count = count * 2
	_shells.visible_instance_count = count
	for i in count:
		var at := battlefield.ground(values[i * 3], values[i * 3 + 1]) + Vector3.UP * SHELL_HEIGHT
		_shells.set_instance_transform(i, Transform3D(Basis(Vector3.UP, values[i * 3 + 2]), at))


func muzzle_flash(at: Vector3, heavy: bool) -> void:
	var strength := 1.0 if heavy else 0.35
	_flash(at, 5.0 * strength, 0.09)
	_burst(at, 7, 0.12, 0.7 * strength, 5.0 * strength, Color(1.0, 0.8, 0.45), Color(1.0, 0.4, 0.1, 0.0))
	if heavy:
		_burst(at, 10, 0.9, 1.3, 2.5, Color(0.75, 0.73, 0.7, 0.4), Color(0.7, 0.68, 0.65, 0.0))


func impact(at: Vector3, hit: bool, heavy: bool) -> void:
	var strength := 1.0 if heavy else 0.4
	if hit:
		var height := at + Vector3.UP * 1.4
		_flash(height, 4.0 * strength, 0.1)
		_burst(height, 10, 0.25, 0.5 * strength, 9.0 * strength, Color(1.0, 0.85, 0.5), Color(1.0, 0.35, 0.05, 0.0))
	else:
		_burst(at, 12, 1.0, 1.1 * strength, 4.5 * strength, Color(0.5, 0.43, 0.32, 0.75), Color(0.5, 0.45, 0.36, 0.0))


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


## Mehrere Explosionen über die Fläche eines Gebäudes verteilt.
func collapse(at: Vector3, size: Vector2) -> void:
	for i in 7:
		var offset := Vector3(randf_range(-0.4, 0.4) * size.x, randf_range(0.0, 4.0), randf_range(-0.4, 0.4) * size.y)
		get_tree().create_timer(i * 0.18).timeout.connect(explosion.bind(at + offset))


func explosion(at: Vector3) -> void:
	var centre := at + Vector3.UP * 1.5
	_flash(centre, 14.0, 0.35)
	_burst(centre, 26, 0.6, 3.0, 9.0, Color(1.0, 0.72, 0.3), Color(0.8, 0.16, 0.02, 0.0))
	_burst(centre, 22, 2.4, 3.6, 5.0, Color(0.1, 0.09, 0.08, 0.85), Color(0.2, 0.19, 0.18, 0.0))


## Rauchsäule über einem Wrack, sie verschwindet mit ihm.
func add_smoke(wreck: Node3D) -> void:
	var smoke := _particles(18, 3.2, 2.4, Color(0.09, 0.085, 0.08, 0.6), Color(0.3, 0.3, 0.3, 0.0))
	smoke.direction = Vector3(0.25, 1.0, 0.1)
	smoke.spread = 10.0
	smoke.initial_velocity_min = 2.4
	smoke.initial_velocity_max = 3.6
	wreck.add_child(smoke)
	smoke.emitting = true


func _burst(at: Vector3, amount: int, life: float, puff: float, speed: float, from: Color, to: Color) -> void:
	var burst := _particles(amount, life, puff, from, to)
	burst.one_shot = true
	burst.explosiveness = 0.95
	burst.direction = Vector3.UP
	burst.spread = 75.0
	burst.initial_velocity_min = speed * 0.3
	burst.initial_velocity_max = speed
	burst.damping_min = speed * 0.8
	burst.damping_max = speed * 1.2
	burst.position = at
	add_child(burst)
	burst.emitting = true
	burst.finished.connect(burst.queue_free)


func _particles(amount: int, life: float, puff: float, from: Color, to: Color) -> CPUParticles3D:
	var particles := CPUParticles3D.new()
	particles.emitting = false
	particles.amount = amount
	particles.lifetime = life
	particles.mesh = _puff
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.gravity = Vector3.ZERO
	particles.scale_amount_min = puff * 0.7
	particles.scale_amount_max = puff * 1.3
	var growth := Curve.new()
	growth.add_point(Vector2(0.0, 0.35))
	growth.add_point(Vector2(1.0, 1.0))
	particles.scale_amount_curve = growth
	var ramp := Gradient.new()
	ramp.set_color(0, from)
	ramp.set_color(1, to)
	particles.color_ramp = ramp
	return particles


func _flash(at: Vector3, energy: float, seconds: float) -> void:
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.7, 0.4)
	light.light_energy = energy
	light.omni_range = 16.0
	light.position = at
	add_child(light)
	var tween := light.create_tween()
	tween.tween_property(light, "light_energy", 0.0, seconds)
	tween.tween_callback(light.queue_free)


func _glow(color: Color, energy: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = energy
	return material
