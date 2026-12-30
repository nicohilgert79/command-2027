# SPDX-License-Identifier: GPL-3.0-or-later
class_name OnlinePage
extends VBoxContainer
## Runde eröffnen oder einer beitreten: im eigenen Netz aus der Liste, sonst über Adresse oder Raumcode.

const SEARCH_PAUSE := 0.5

var online: Online:
	set(value):
		online = value
		_name.text = online.player_name
		_address.text = online.last_address
		_internet.set_pressed_no_signal(online.wants_relay)

var _name := LineEdit.new()
var _warning := Menu.note("Namen und Chat gehen unverschlüsselt über das Netz. Schreib dort nichts Vertrauliches.")
var _internet := CheckBox.new()
var _open := Menu.big_button("Runde eröffnen")
var _list := VBoxContainer.new()
var _address := LineEdit.new()
var _join := Button.new()
var _return := Menu.big_button("Zurück in die unterbrochene Partie")
var _note := Menu.note("")
var _shown := ""
var _wait := 0.0
var _is_busy := false


func _init() -> void:
	add_theme_constant_override("separation", 12)
	var who := _line("Dein Name")
	_name.max_length = 20
	_name.custom_minimum_size.x = 260
	_name.text_changed.connect(func(text: String) -> void: online.player_name = text.strip_edges() if text.strip_edges() else "Spieler")
	_name.focus_exited.connect(func() -> void: online.remember())
	who.add_child(_name)
	_warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_warning)
	_return.pressed.connect(func() -> void: _try(online.come_back))
	add_child(_return)

	add_child(Menu.heading("Runde eröffnen", 20))
	var hint := Menu.note("Du bestimmst Karte und Regeln, die anderen kommen dazu. Freie Plätze kann der Computer übernehmen. Alle brauchen dieselbe Version des Spiels.")
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(hint)
	_internet.text = "Auch über das Internet, mit Raumcode"
	_internet.focus_mode = Control.FOCUS_NONE
	_internet.toggled.connect(func(on: bool) -> void: online.wants_relay = on)
	add_child(_internet)
	_open.pressed.connect(_host)
	add_child(_open)

	add_child(HSeparator.new())
	add_child(Menu.heading("Beitreten", 20))
	var other := _line("Raumcode oder Adresse")
	_address.max_length = 80
	_address.placeholder_text = "z. B. K7QX4M oder 192.168.1.20"
	_address.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_address.text_submitted.connect(func(_text: String) -> void: _join.pressed.emit())
	other.add_child(_address)
	_join.text = "Beitreten"
	_join.focus_mode = Control.FOCUS_NONE
	_join.pressed.connect(func() -> void:
		if _address.text.strip_edges():
			_try(online.join.bind(_address.text)))
	other.add_child(_join)
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.custom_minimum_size.y = 24
	add_child(_note)
	add_child(Menu.note("Runden in deinem Netz:"))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_list.add_theme_constant_override("separation", 4)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)
	visibility_changed.connect(_on_visibility)


func _line(title: String) -> HBoxContainer:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 10)
	var label := Menu.note(title)
	label.custom_minimum_size.x = 170
	line.add_child(label)
	add_child(line)
	return line


## Sagt, warum es nicht geklappt hat.
func tell(text: String, color := Hud.BAD) -> void:
	_note.text = text
	_note.add_theme_color_override("font_color", color)
	_set_busy(false)


func _on_visibility() -> void:
	if not online:
		return
	var is_shown := is_visible_in_tree()
	online.network.search(is_shown, Online.addresses())
	_return.visible = online.can_return()
	_shown = "?"
	_wait = 0.0
	if is_shown and _is_busy:
		_set_busy(false)
	if not is_shown:
		_note.text = ""


func _process(delta: float) -> void:
	if not online or not is_visible_in_tree():
		return
	_wait -= delta
	if _wait <= 0.0:
		_wait = SEARCH_PAUSE
		_show_found(online.network.found(online.simulation))


func _show_found(found: Array[Dictionary]) -> void:
	if str(found) == _shown:
		return
	_shown = str(found)
	for row in _list.get_children():
		_list.remove_child(row)
		row.queue_free()
	if found.is_empty():
		_list.add_child(Menu.note("Noch keine gefunden. Die Suche läuft weiter."))
	for game in found:
		var button := Button.new()
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.focus_mode = Control.FOCUS_NONE
		var state := "%d von %d Plätzen besetzt" % [game.people, game.places]
		if not game.is_same_version:
			state = "andere Version des Spiels"
		elif game.is_playing:
			state = "spielt schon"
		button.text = "%s   ·   %s   ·   %s" % [game.host, game.map if game.map else "Karte offen", state]
		button.disabled = not game.is_same_version or game.is_playing or game.people >= game.places and game.places > 0 or _is_busy
		button.tooltip_text = game.address
		button.pressed.connect(func() -> void: _try(online.join.bind(game.address)))
		_list.add_child(button)


func _host() -> void:
	var problem := online.open()
	if problem:
		tell(problem)


func _try(action: Callable) -> void:
	tell("Verbinde …", Menu.MUTED)
	_set_busy(true)
	action.call()


func _set_busy(on: bool) -> void:
	_is_busy = on
	_shown = "?"
	for button: Button in [_open, _join, _return]:
		button.disabled = on
