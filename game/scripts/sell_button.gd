# SPDX-License-Identifier: GPL-3.0-or-later
class_name SellButton
extends Button
## Verkauft ein Gebäude oder bricht seinen Bau ab. Der erste Druck fragt nach, erst der zweite gilt.
## Unter Beschuss ist der Knopf gesperrt.

signal confirmed

const SIZE := Vector2(166, 32)
## So viele Sekunden wartet die Nachfrage auf eine Antwort.
const PATIENCE := 4.0
const DANGER := Color(0.62, 0.17, 0.12)

## Restzeit der Nachfrage, 0: keine.
var _asking := 0.0


func _init() -> void:
	custom_minimum_size = SIZE
	focus_mode = Control.FOCUS_NONE
	add_theme_font_size_override("font_size", 15)
	var event := InputEventKey.new()
	event.physical_keycode = KEY_DELETE
	shortcut = Shortcut.new()
	shortcut.events = [event]
	shortcut_in_tooltip = false
	pressed.connect(_answer)


## Während der Nachfrage ist der Knopf rot.
func _color(is_asking: bool) -> void:
	if has_theme_stylebox_override("normal") == is_asking:
		return
	for state: String in ["normal", "hover", "pressed"]:
		if is_asking:
			var box := StyleBoxFlat.new()
			box.bg_color = DANGER.lightened(0.15) if state == "hover" else DANGER
			box.set_corner_radius_all(3)
			add_theme_stylebox_override(state, box)
		else:
			remove_theme_stylebox_override(state)


## Vergisst eine offene Nachfrage.
func reset() -> void:
	_asking = 0.0


## `alarm`: So viele Sekunden ist der Verkauf nach einem Treffer noch gesperrt.
func update(refund: int, alarm: float, is_complete: bool) -> void:
	disabled = alarm > 0.0
	if disabled:
		reset()
		text = "Beschossen · %d s" % ceili(alarm)
	elif _asking > 0.0:
		text = "Wirklich? +%s" % Hud.format_number(refund)
	else:
		text = ("Verkaufen  [Entf]" if is_complete else "Abbrechen  [Entf]")
	var hint := ("Bringt %s Nachschub, höchstens die Hälfte des Preises. Schäden mindern den Erlös." if is_complete
		else "Bricht den Bau ab und bringt %s Nachschub zurück. Schäden mindern den Betrag.") % Hud.format_number(refund)
	hint += "\nGeht erst, wenn das Gebäude zehn Sekunden nicht getroffen wurde."
	if tooltip_text != hint:
		tooltip_text = hint
	_color(_asking > 0.0)


func _process(delta: float) -> void:
	_asking = maxf(_asking - delta, 0.0)


func _answer() -> void:
	if _asking > 0.0:
		reset()
		confirmed.emit()
	else:
		_asking = PATIENCE
