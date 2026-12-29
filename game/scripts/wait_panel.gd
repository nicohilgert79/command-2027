# SPDX-License-Identifier: GPL-3.0-or-later
class_name WaitPanel
extends PanelContainer
## Sagt in einer Partie mit mehreren Menschen, warum gerade nichts weitergeht, und was sich dagegen tun lässt.

signal resume_requested
signal replace_requested(person: int)
signal alone_requested
signal leave_requested

var online: Online

var _text := Label.new()
var _buttons := HBoxContainer.new()
var _shown := ""


func _init() -> void:
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	var lines := VBoxContainer.new()
	lines.add_theme_constant_override("separation", 10)
	add_child(lines)
	_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_text.add_theme_font_size_override("font_size", 18)
	lines.add_child(_text)
	_buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	_buttons.add_theme_constant_override("separation", 8)
	lines.add_child(_buttons)
	hide()


## `is_wanted` ist falsch, solange keine Partie zu sehen ist.
func update(is_wanted: bool) -> void:
	var state := _describe() if is_wanted else {text = "", buttons = []}
	visible = not state.text.is_empty()
	if not visible or str(state) == _shown:
		return
	_shown = str(state)
	_text.text = state.text
	for button in _buttons.get_children():
		_buttons.remove_child(button)
		button.queue_free()
	for choice: Array in state.buttons:
		var button := Button.new()
		button.text = choice[0]
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(func() -> void: emit_signal.callv(choice.slice(1)))
		_buttons.add_child(button)
	_buttons.visible = not state.buttons.is_empty()
	set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	position.y = 150.0


## Der Text und je Knopf seine Aufschrift, das Signal und dessen Werte
func _describe() -> Dictionary:
	if online.lost_for >= 0.0:
		return {
			text = "Die Verbindung ist abgebrochen. Ein neuer Versuch läuft …",
			buttons = [["Allein weiterspielen", &"alone_requested"], ["Aufgeben", &"leave_requested"]],
		}
	var standing := online.network.standing()
	var buttons: Array[Array] = []
	if not standing.missing.is_empty():
		var lines := PackedStringArray()
		for missing: Vector2i in standing.missing:
			lines.append("%s ist nicht mehr zu erreichen. In %d Sekunden übernimmt der Computer." % [online.name_of(missing.x), missing.y])
			if online.is_host():
				buttons.append(["%s sofort ersetzen" % online.name_of(missing.x), &"replace_requested", missing.x])
		return {text = "\n".join(lines), buttons = buttons}
	if not standing.loading.is_empty():
		var names := Array(standing.loading).map(online.name_of)
		return {text = "Warte auf %s …" % ", ".join(PackedStringArray(names)), buttons = buttons}
	if standing.paused_by >= 0:
		var who := "dir" if standing.paused_by == online.network.me() else online.name_of(standing.paused_by)
		return {text = "Angehalten von %s" % who, buttons = [["Weiterspielen", &"resume_requested"]]}
	if standing.slow >= 0:
		if online.is_host() and standing.slow != online.network.me():
			buttons.append(["%s durch den Computer ersetzen" % online.name_of(standing.slow), &"replace_requested", standing.slow])
		return {text = "Der Rechner von %s kommt nicht nach." % online.name_of(standing.slow), buttons = buttons}
	return {text = "", buttons = buttons}
