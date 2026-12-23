# SPDX-License-Identifier: GPL-3.0-or-later
class_name CommandPanel
extends PanelContainer
## Zeigt die Auswahl und was man damit tun kann: Gebäude errichten, Fahrzeuge bestellen,
## Aufträge streichen, verkaufen.

signal build_requested(kind: int)
signal produce_requested(kind: int)
signal cancel_requested(index: int)
signal sell_requested

## Zwei Reihen wie auf der Tastatur
const ACTION_KEYS: Array[Key] = [KEY_C, KEY_V, KEY_B, KEY_N, KEY_G, KEY_H, KEY_J, KEY_K]

var unit_types: Array[Dictionary] = []
var structure_types: Array[Dictionary] = []

## Beschreibt, was gerade angezeigt wird. Ändert es sich nicht, bleiben die Knöpfe stehen.
var _shown := ""
## Je Knopf: `button`, `cost` und `requires` (Gebäudetyp oder -1).
var _actions: Array[Dictionary] = []
var _progress: ProgressBar

@onready var _summary: Label = %Summary
@onready var _details: Label = %Details
@onready var _buttons: GridContainer = %Actions
@onready var _queue: HBoxContainer = %Queue


func show_selection(units: Array[VehicleView], structure: StructureView) -> void:
	visible = structure != null or not units.is_empty()
	if structure:
		_show_structure(structure)
	elif units:
		_show_units(units)
	else:
		_shown = ""


## Sperrt, was zu teuer ist oder noch ein anderes Gebäude braucht.
func update_actions(supplies: int, has_structure: Callable) -> void:
	for action in _actions:
		var missing: bool = action.requires >= 0 and not has_structure.call(action.requires)
		action.button.disabled = missing or action.cost > supplies
		action.button.tooltip_text = (
			"Zuerst nötig: %s" % structure_types[action.requires].name if missing else action.hint
		)


func _show_units(units: Array[VehicleView]) -> void:
	var counts: Dictionary[int, int] = {}
	for vehicle in units:
		counts[vehicle.kind] = counts.get(vehicle.kind, 0) + 1
	if not _begin(str(counts)):
		return
	var lines := PackedStringArray()
	for kind in counts:
		lines.append("%d × %s" % [counts[kind], unit_types[kind].name])
	_summary.text = "\n".join(lines)
	_details.visible = counts.size() == 1
	if counts.size() == 1:
		var type := unit_types[units[0].kind]
		_details.text = "%s · %s\nVorbild: %s" % [type.role, type.weapon, type.armament]
	if units.any(func(v: VehicleView) -> bool: return v.type.builds):
		for kind in structure_types.size():
			var type := structure_types[kind]
			_add_action(type, type.requires, build_requested.emit.bind(kind))


func _show_structure(structure: StructureView) -> void:
	var queue: PackedInt32Array = structure.state.queue
	var complete := structure.is_complete()
	if _begin("%d %s %s" % [structure.id, complete, queue]):
		_summary.text = structure.type.name
		_details.visible = not complete
		_details.text = "Im Bau"
		for kind: int in structure.state.products:
			_add_action(unit_types[kind], -1, produce_requested.emit.bind(kind))
		_add_button("Verkaufen" if complete else "Bau abbrechen", KEY_DELETE,
			"Bringt die Hälfte des Preises" if complete else "Bringt den vollen Preis zurück",
			sell_requested.emit)
		for i in queue.size():
			_add_queued(unit_types[queue[i]], i)
	if _progress:
		_progress.value = structure.state.progress


## Räumt für eine neue Anzeige auf. Liefert `false`, wenn schon das Richtige zu sehen ist.
func _begin(description: String) -> bool:
	if description == _shown:
		return false
	_shown = description
	_actions.clear()
	_progress = null
	for child in _buttons.get_children() + _queue.get_children():
		child.get_parent().remove_child(child)
		child.queue_free()
	return true


func _add_action(type: Dictionary, requires: int, pressed: Callable) -> void:
	var key: Key = ACTION_KEYS[_actions.size()] if _actions.size() < ACTION_KEYS.size() else KEY_NONE
	var hint := "%s Sekunden" % type.seconds
	if type.get("power", 0):
		hint += "\n%s %d Strom" % ["Erzeugt" if type.power > 0 else "Verbraucht", absi(type.power)]
	var button := _add_button("%s\n%s" % [type.name, Hud.format_number(type.cost)], key, hint, pressed)
	_actions.append({button = button, cost = type.cost, requires = requires, hint = hint})


func _add_button(text: String, key: Key, hint: String, pressed: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.tooltip_text = hint
	button.custom_minimum_size = Vector2(150, 56)
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(pressed)
	if key != KEY_NONE:
		var event := InputEventKey.new()
		event.physical_keycode = key
		var shortcut := Shortcut.new()
		shortcut.events = [event]
		button.shortcut = shortcut
		button.text += "  [%s]" % ("Entf" if key == KEY_DELETE else OS.get_keycode_string(key))
	_buttons.add_child(button)
	return button


func _add_queued(type: Dictionary, index: int) -> void:
	var button := Button.new()
	button.text = type.name
	button.tooltip_text = "Klick streicht den Auftrag"
	button.add_theme_font_size_override("font_size", 12)
	button.custom_minimum_size.y = 34.0
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(cancel_requested.emit.bind(index))
	_queue.add_child(button)
	if index == 0:
		_progress = ProgressBar.new()
		_progress.max_value = 1.0
		_progress.show_percentage = false
		_progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_progress.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		_progress.offset_top = -5.0
		button.add_child(_progress)
