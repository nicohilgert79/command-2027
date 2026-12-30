# SPDX-License-Identifier: GPL-3.0-or-later
class_name WatchBar
extends PanelContainer
## Leiste für Zuschauer und Wiederholungen: Tempo, wessen Sicht gezeigt wird und wie weit die Aufzeichnung
## ist.

## `player` ist -1, wenn alles zu sehen sein soll.
signal view_requested(player: int)
signal leave_requested
## Klick auf den Balken: Anteil der Aufzeichnung von 0 bis 1
signal seek_requested(share: float)

const SPEEDS: Array[float] = [0.0, 1.0, 2.0, 4.0, 8.0]

var speed := 1.0

var _title := Menu.heading("", 18)
var _view := OptionButton.new()
var _progress := ProgressBar.new()
var _clock := Menu.note("")
var _speeds: Array[Button] = []
var _leave := Button.new()


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	offset_top = -16.0
	offset_bottom = -16.0
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 8)
	add_child(line)
	line.add_child(_title)
	var group := ButtonGroup.new()
	for step in SPEEDS:
		var button := Button.new()
		button.text = "%d×" % int(step) if step > 0.0 else "II"
		button.tooltip_text = "Tempo" if step > 0.0 else "Anhalten"
		button.toggle_mode = true
		button.button_group = group
		button.focus_mode = Control.FOCUS_NONE
		button.toggled.connect(func(on: bool) -> void:
			if on:
				speed = step)
		line.add_child(button)
		_speeds.append(button)
	_view.focus_mode = Control.FOCUS_NONE
	_view.item_selected.connect(func(item: int) -> void: view_requested.emit(item - 1))
	line.add_child(_view)
	_progress.custom_minimum_size = Vector2(260, 18)
	_progress.tooltip_text = "Klick springt an diese Stelle"
	_progress.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_progress.gui_input.connect(_on_progress_input)
	_progress.show_percentage = false
	_progress.max_value = 1.0
	_progress.step = 0.001
	_progress.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(_progress)
	line.add_child(_clock)
	_leave.text = "Beenden"
	_leave.focus_mode = Control.FOCUS_NONE
	_leave.pressed.connect(leave_requested.emit)
	line.add_child(_leave)
	hide()


## `names` nennt die Fraktion jedes Spielers. Mit `is_shared` spielen andere Menschen noch: Dann bestimmt keiner
## allein das Tempo, und zu sehen ist nur, was die Verbündeten sehen.
func open(is_replay: bool, names: PackedStringArray, view: int, is_shared := false) -> void:
	_title.text = "Wiederholung" if is_replay else "Zuschauer"
	for button in _speeds:
		button.visible = not is_shared
	_view.visible = not is_shared
	_leave.visible = not is_shared
	_progress.visible = is_replay
	_clock.visible = is_replay
	_view.clear()
	_view.add_item("Alles sehen")
	for player in names.size():
		_view.add_item("%s · %s" % [Sides.title(player), names[player]])
	_view.select(view + 1)
	_speeds[1].button_pressed = true
	speed = 1.0
	show()


## Wessen Sicht gewählt ist, -1: alles
func view() -> int:
	return _view.selected - 1


## Nach einem Sprung bleibt, was vorher eingestellt war.
func go_on(player: int, tempo: float) -> void:
	_view.select(player + 1)
	_speeds[SPEEDS.find(tempo)].button_pressed = true
	speed = tempo
	show_seeking(false)


## Die Aufzeichnung spult gerade vor.
func show_seeking(is_seeking: bool) -> void:
	_title.text = "Spult vor …" if is_seeking else "Wiederholung"


func _on_progress_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		seek_requested.emit(clampf(event.position.x / _progress.size.x, 0.0, 1.0))


## Beides in Ticks
func show_progress(tick: int, end: int) -> void:
	if end > 0:
		_progress.value = float(tick) / end
		_clock.text = "%s / %s" % [Briefing.clock(tick / 30), Briefing.clock(end / 30)]
