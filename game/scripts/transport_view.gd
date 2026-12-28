# SPDX-License-Identifier: GPL-3.0-or-later
class_name TransportView
extends AircraftView
## Transportflugzeug eines Versorgungsflugs. Es fliegt höher als alles andere und hört auf niemanden.

const CRUISE := 32.0
## So lange dauert ein Absturz.
const FALL_SECONDS := 2.6


func setup(model: Dictionary) -> void:
	super(model)
	hovers = false


func altitude() -> float:
	return CRUISE


func leave_traces(effects: Effects, delta: float) -> void:
	if health < 0.7:
		effects.trail_smoke(self, Vector3(-1.0, 0.6, 4.0), delta)


## Geht brennend über einen Flügel ab und zerschellt.
func perish(effects: Effects) -> void:
	_marker.free()
	var from := position
	var ahead := Vector3(_velocity.x, 0.0, _velocity.y) * 0.85
	var ground := effects.battlefield.ground(from.x + ahead.x * FALL_SECONDS, from.z + ahead.z * FALL_SECONDS)
	var start := basis.orthonormalized()
	var side := 1.0 if randf() < 0.5 else -1.0
	effects.burst(from + start * Vector3(0.5, 0.5, 4.0 * side), 0.9)
	effects.burn(self, Vector3(0.0, 0.8, 4.0 * side), 2.6, FALL_SECONDS, 0.4)
	var fall := func(share: float) -> void:
		position = from.lerp(ground, share)
		position.y = lerpf(from.y, ground.y + 1.4, share * share)
		basis = start * Basis(Vector3.BACK, -0.5 * share) * Basis(Vector3.RIGHT, 0.9 * share * side)
	var crash := func() -> void:
		set_process(false)
		_burn(self, SOOTY)
		_set_soot(1.0)
		for rotor in _rotors:
			rotor.visible = randf() < 0.5
		for i in 3:
			effects.explosion(ground + start.x * (i - 1) * 6.0, "fuel")
		effects.burn(self, Vector3(-2.0, 0.8, 0.0), 3.4, WRECK_SECONDS * 0.45, WRECK_SECONDS * 0.5)
	var tween := create_tween()
	tween.tween_method(fall, 0.0, 1.0, FALL_SECONDS)
	tween.tween_callback(crash)
	tween.tween_interval(WRECK_SECONDS)
	tween.tween_property(self, "position:y", ground.y - 6.0, 5.0)
	tween.tween_callback(queue_free)
