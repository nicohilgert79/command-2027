# SPDX-License-Identifier: GPL-3.0-or-later
class_name SavesPage
extends VBoxContainer
## Liste der Spielstände: laden, als Wiederholung ansehen, löschen und während einer Partie speichern.

signal save_requested(title: String)
signal load_requested(file: String)
signal replay_requested(file: String)

var _writer := HBoxContainer.new()
var _title := LineEdit.new()
var _hint := Menu.note("")
var _rows := VBoxContainer.new()


func _init() -> void:
	add_theme_constant_override("separation", 10)
	_writer.add_theme_constant_override("separation", 8)
	add_child(_writer)
	_title.placeholder_text = "Name des Spielstands"
	_title.max_length = 40
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.text_submitted.connect(func(_text: String) -> void: _save())
	_writer.add_child(_title)
	var save := Button.new()
	save.text = "Speichern"
	save.focus_mode = Control.FOCUS_NONE
	save.pressed.connect(_save)
	_writer.add_child(save)
	add_child(_hint)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", 6)
	scroll.add_child(_rows)


## `can_save`: Es läuft eine Partie, die man speichern kann.
func fill(can_save: bool) -> void:
	_writer.visible = can_save
	_title.text = ""
	for row in _rows.get_children():
		_rows.remove_child(row)
		row.queue_free()
	var saves := Saves.list()
	_hint.text = "%s speichert schnell, %s lädt diesen Stand. Alle fünf Minuten wird automatisch gespeichert." % [Keys.label(&"quick_save"), Keys.label(&"quick_load")] if saves else "Hier stehen deine Spielstände und die Aufzeichnung der letzten Partie."
	for notes in saves:
		_rows.add_child(_row(notes))


func _save() -> void:
	save_requested.emit(_title.text.strip_edges())
	fill(true)


func _row(notes: Dictionary) -> Control:
	var frame := PanelContainer.new()
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 10)
	frame.add_child(line)
	var texts := VBoxContainer.new()
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.add_theme_constant_override("separation", 0)
	line.add_child(texts)
	var title := Menu.heading(Saves.title_of(notes), 19)
	title.clip_text = true
	texts.add_child(title)
	texts.add_child(Menu.note("%s · %d:%02d Minuten · %d Spieler · %s" % [notes.map, notes.seconds / 60, notes.seconds % 60, notes.seats.size(), Saves.when(notes)]))
	for seat: Dictionary in notes.seats:
		var mark := ColorRect.new()
		mark.color = Sides.swatch(seat.color)
		mark.custom_minimum_size = Vector2(10, 22)
		mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(mark)
	if not notes.is_over:
		_add_button(line, "Laden", load_requested.emit.bind(notes.file))
	_add_button(line, "Wiederholung", replay_requested.emit.bind(notes.file))
	var remove := _add_button(line, "Löschen", Callable())
	# Erst der zweite Klick löscht.
	remove.pressed.connect(func() -> void:
		if remove.text == "Löschen":
			remove.text = "Wirklich?"
			return
		Saves.erase(notes.file)
		frame.queue_free())
	remove.mouse_exited.connect(func() -> void: remove.text = "Löschen")
	return frame


func _add_button(line: Control, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if action.is_valid():
		button.pressed.connect(action)
	line.add_child(button)
	return button
