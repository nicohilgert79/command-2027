# SPDX-License-Identifier: GPL-3.0-or-later
class_name Chat
extends VBoxContainer
## Gespräch der Runde. Im Raum steht alles da, im Gefecht verblassen die Zeilen, und das Feld zum Schreiben
## erscheint erst auf Wunsch.

signal said(text: String, allies: bool)
## Das Feld zum Schreiben ging auf oder zu. So lange gehören die Tasten ihm.
signal typing_changed(is_typing: bool)

const LINES := 60
const VISIBLE_LINES := 7
const SHOW_SECONDS := 14.0
const LONGEST := 200

## Zeilen verblassen, und Schreiben beendet das Gespräch bis zum nächsten Mal.
var fades: bool

var _scroll: ScrollContainer
var _lines := VBoxContainer.new()
var _bar := HBoxContainer.new()
var _to := Menu.note("")
var _entry := LineEdit.new()
var _allies := false


func _init(in_battle: bool) -> void:
	fades = in_battle
	mouse_filter = Control.MOUSE_FILTER_IGNORE if fades else Control.MOUSE_FILTER_PASS
	add_theme_constant_override("separation", 6)
	_lines.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lines.add_theme_constant_override("separation", 2)
	if fades:
		_lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_lines.alignment = BoxContainer.ALIGNMENT_END
		add_child(_lines)
	else:
		_scroll = ScrollContainer.new()
		_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		_scroll.add_child(_lines)
		add_child(_scroll)
	_bar.add_theme_constant_override("separation", 8)
	add_child(_bar)
	_bar.add_child(_to)
	_entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_entry.max_length = LONGEST
	_entry.placeholder_text = "Nachricht, Enter schickt sie ab"
	_entry.keep_editing_on_text_submit = not fades
	_entry.context_menu_enabled = false
	_entry.text_submitted.connect(_submit)
	_entry.gui_input.connect(_on_entry_input)
	_bar.add_child(_entry)
	_bar.visible = not fades
	_to.visible = fades
	_to.add_theme_color_override("font_color", Color.WHITE)
	_outline(_to)


## Öffnet das Feld zum Schreiben.
func write(to_allies: bool) -> void:
	_allies = to_allies
	_to.text = "Verbündete:" if to_allies else "Alle:"
	_entry.placeholder_text = "Umschalt + Enter öffnet das Feld für alle, Esc bricht ab" if to_allies else "Enter schickt ab, Esc bricht ab"
	_bar.show()
	_entry.grab_focus()
	typing_changed.emit(true)


func is_typing() -> bool:
	return _entry.has_focus()


func stop() -> void:
	_entry.clear()
	_entry.release_focus()
	if fades and _bar.visible:
		_bar.hide()
		typing_changed.emit(false)


func clear() -> void:
	stop()
	for line in _lines.get_children():
		line.queue_free()


## `who` und `color` gehören dem Absender. Ohne Namen ist es eine Mitteilung des Spiels.
func add(who: String, color: Color, text: String, is_private := false) -> void:
	var line := HBoxContainer.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_constant_override("separation", 6)
	if who:
		var head := Label.new()
		head.text = "%s%s:" % [who, " (an Verbündete)" if is_private else ""]
		head.add_theme_color_override("font_color", color.lightened(0.25))
		head.add_theme_font_override("font", ActionButton.BOLD)
		head.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		line.add_child(head)
	var body := Label.new()
	body.text = text
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(body)
	if not who:
		body.add_theme_color_override("font_color", Menu.MUTED)
	for label: Label in line.get_children():
		label.add_theme_font_size_override("font_size", 16)
		if fades:
			_outline(label)
	_lines.add_child(line)
	while _lines.get_child_count() > (VISIBLE_LINES if fades else LINES):
		_lines.get_child(0).free()
	if fades:
		var tween := line.create_tween()
		tween.tween_interval(SHOW_SECONDS)
		tween.tween_property(line, "modulate:a", 0.0, 1.5)
		tween.tween_callback(line.queue_free)
	else:
		_scroll_down.call_deferred()


## Hebt Schrift vom Gelände ab.
static func _outline(label: Label) -> void:
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	label.add_theme_constant_override("outline_size", 6)


func _scroll_down() -> void:
	if is_inside_tree():
		await get_tree().process_frame
		_scroll.scroll_vertical = roundi(_scroll.get_v_scroll_bar().max_value)


func _submit(text: String) -> void:
	if not text.strip_edges().is_empty():
		said.emit(text.strip_edges(), _allies)
	_entry.clear()
	if fades:
		stop()


func _on_entry_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key and key.pressed and key.physical_keycode == KEY_ESCAPE:
		stop()
		accept_event()
