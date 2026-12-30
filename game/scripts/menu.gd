# SPDX-License-Identifier: GPL-3.0-or-later
class_name Menu
extends PanelContainer
## Hauptmenü mit Startseite und je einer Seite für Gefecht, Spielstände, Karten-Editor, Bilanz und Einstellungen.
## Während einer Partie dient dieselbe Startseite als Pausenmenü.

signal start_requested(map: String, seats: Array[Dictionary], terms: Dictionary)
signal test_requested(map: String, watches: bool)
signal resume_requested
signal save_requested(title: String)
signal load_requested(file: String)
signal replay_requested(file: String)
signal leave_requested
signal handbook_requested
## Runde mit anderen Menschen: die Partie anhalten oder weiterlaufen lassen, sie für alle beenden, die Runde
## verlassen
signal hold_requested
signal reopen_requested
signal quit_round_requested

const SHADE := Color(0.01, 0.015, 0.015, 0.45)
## Im Hauptmenü soll man das Gefecht dahinter sehen.
const LIGHT_SHADE := Color(0.01, 0.015, 0.015, 0.14)
const MUTED := Color(0.75, 0.8, 0.74)

var lobby := Lobby.new()
var online_page := OnlinePage.new()
var online: Online
var saves_page := SavesPage.new()
var settings_page := SettingsPage.new()
var career_page := CareerPage.new()
var editor := MapEditor.new()
## Die laufende Partie probiert eine Karte aus. Danach geht es im Editor weiter.
var is_trying := false
## Läuft im Hintergrund eine Partie, die man fortsetzen kann?
var can_resume := false

var _shade := StyleBoxFlat.new()
var _home := PanelContainer.new()
var _message := Label.new()
var _buttons := VBoxContainer.new()
var _pages: Array[Control] = []
var _latest: Dictionary = {}


func _init() -> void:
	name = "Menu"
	_shade.bg_color = SHADE
	add_theme_stylebox_override("panel", _shade)
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_add_home()
	for page: Array in [["Gefecht", lobby], ["Mehrspieler", online_page], ["Spielstände", saves_page], ["Karten-Editor", editor], ["Bilanz", career_page], ["Einstellungen", settings_page]]:
		_add_page(page[0], page[1])
	lobby.start_requested.connect(start_requested.emit)
	editor.saved.connect(func() -> void: lobby.list_maps())
	editor.test_requested.connect(func(map: String, watches: bool) -> void:
		is_trying = true
		test_requested.emit(map, watches))
	saves_page.save_requested.connect(save_requested.emit)
	saves_page.load_requested.connect(load_requested.emit)
	saves_page.replay_requested.connect(replay_requested.emit)
	hide()


static func heading(text: String, font_size := 26) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_override("font", ActionButton.BOLD)
	label.add_theme_font_size_override("font_size", font_size)
	return label


static func note(text: String, font_size := 15) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", MUTED)
	label.add_theme_font_size_override("font_size", font_size)
	return label


## Großer Knopf für das, worauf es auf einer Seite ankommt
static func big_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(0, 44)
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_override("font", ActionButton.BOLD)
	button.add_theme_font_size_override("font_size", 20)
	return button


## Zeigt die Startseite. `resumable` bietet an, die laufende Partie fortzusetzen.
func open(message: String, resumable: bool) -> void:
	can_resume = resumable
	_shade.bg_color = SHADE if resumable else LIGHT_SHADE
	_message.text = message
	_fill_home()
	if is_trying and not resumable:
		is_trying = false
		editor.tell("Zurück vom Ausprobieren. Der Entwurf ist, wie du ihn verlassen hast.")
		open_page(editor)
	else:
		open_page(_home)
	show()


## Eine Seite zurück. Liefert, ob es eine gab.
func go_back() -> bool:
	if _home.visible:
		return false
	_fill_home()
	open_page(_home)
	return true


func is_home() -> bool:
	return _home.is_visible_in_tree()


func open_page(page: Control) -> void:
	for other in _pages:
		other.visible = other == page or other.is_ancestor_of(page)


func _add_home() -> void:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 70)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(margin)
	_home.custom_minimum_size.x = 380
	_home.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_home.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	margin.add_child(_home)
	var lines := VBoxContainer.new()
	lines.add_theme_constant_override("separation", 10)
	_home.add_child(lines)
	lines.add_child(heading("COMMAND 2027", 42))
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message.add_theme_color_override("font_color", MUTED)
	_message.custom_minimum_size.y = 50
	lines.add_child(_message)
	_buttons.add_theme_constant_override("separation", 8)
	lines.add_child(_buttons)
	_pages.append(_home)


func _add_page(title: String, page: Control) -> void:
	var margin := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 14)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(margin)
	var frame := PanelContainer.new()
	margin.add_child(frame)
	if page not in [lobby, editor]:
		frame.custom_minimum_size.x = 1000 if page == career_page else 800
		frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var lines := VBoxContainer.new()
	lines.add_theme_constant_override("separation", 10)
	frame.add_child(lines)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 16)
	lines.add_child(line)
	var back := Button.new()
	back.text = "‹  Zurück"
	back.focus_mode = Control.FOCUS_NONE
	back.pressed.connect(go_back)
	line.add_child(back)
	var head := heading(title)
	line.add_child(head)
	if page == lobby:
		page.visibility_changed.connect(func() -> void: head.text = "Gemeinsamer Raum" if online and online.is_open() else title)
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lines.add_child(page)
	margin.hide()
	_pages.append(margin)


func _fill_home() -> void:
	for button in _buttons.get_children():
		_buttons.remove_child(button)
		button.queue_free()
	if online and online.is_open():
		if can_resume:
			_add_choice("Weiterspielen", resume_requested.emit, true)
			_add_choice("Partie anhalten" if online.network.standing().paused_by < 0 else "Partie weiterlaufen lassen", hold_requested.emit)
			if online.is_host():
				_add_choice("Partie beenden, zurück in den Raum", reopen_requested.emit)
		else:
			_add_choice("Zurück in den Raum", open_page.bind(lobby), true)
		_add_choice("Runde für alle beenden" if online.is_host() else "Runde verlassen", quit_round_requested.emit)
	elif can_resume:
		_add_choice("Weiterspielen", resume_requested.emit, true)
		_add_choice("Speichern und Laden", _open_saves)
		_add_choice("Zurück zum Editor" if is_trying else "Gefecht beenden", leave_requested.emit)
	else:
		_latest = {}
		for notes in Saves.list():
			if not notes.is_over:
				_latest = notes
				break
		if _latest:
			var clock := "%d:%02d" % [_latest.seconds / 60, _latest.seconds % 60]
			_add_choice("Fortsetzen", func() -> void: load_requested.emit(_latest.file), true).tooltip_text = "%s, %s Minuten\n%s" % [_latest.map, clock, Saves.when(_latest)]
		_add_choice("Gefecht", open_page.bind(lobby), _latest.is_empty())
		_add_choice("Mehrspieler", open_page.bind(online_page))
		_add_choice("Spielstände und Wiederholungen", _open_saves)
		_add_choice("Karten-Editor", open_page.bind(editor))
		_add_choice("Bilanz", func() -> void:
			career_page.fill()
			open_page(career_page))
	_add_choice("Feldhandbuch  [%s]" % Keys.label(&"handbook"), handbook_requested.emit)
	_add_choice("Einstellungen", open_page.bind(settings_page))
	_add_choice("Beenden", func() -> void: get_tree().quit())


func _add_choice(text: String, action: Callable, is_first := false) -> Button:
	var button := big_button(text)
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	if is_first:
		button.add_theme_color_override("font_color", Color(0.75, 1.0, 0.7))
	button.pressed.connect(action)
	_buttons.add_child(button)
	return button


func _open_saves() -> void:
	saves_page.fill(can_resume)
	open_page(saves_page)
