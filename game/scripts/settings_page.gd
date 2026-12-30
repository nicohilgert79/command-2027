# SPDX-License-Identifier: GPL-3.0-or-later
class_name SettingsPage
extends VBoxContainer
## Einstellungen für Steuerung, Tasten, Bild, Lesbarkeit und Ton. Jede Änderung gilt sofort.

signal changed

const TABS: Array[String] = ["Steuerung", "Tasten", "Bild", "Lesbarkeit", "Ton"]
enum Tab { CONTROLS, KEYS, PICTURE, READING, SOUND }
const WAITING := "Taste drücken …"

var settings: Settings
var fullscreen := CheckBox.new()

var _pages: Array[GridContainer] = []
var _tabs: Array[Button] = []
## Auswahl der Einzelwerte, damit eine Voreinstellung sie mitnimmt
var _parts: Dictionary[String, Control] = {}
var _quality: OptionButton
var _key_buttons: Dictionary[StringName, Button] = {}
## Aktion, für die gerade eine Taste gesucht wird
var _asking := &""
var _key_note := Menu.note("")


func _init() -> void:
	add_theme_constant_override("separation", 14)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	add_child(row)
	var group := ButtonGroup.new()
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var stack := MarginContainer.new()
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(stack)
	for tab in TABS.size():
		var button := Button.new()
		button.text = TABS[tab]
		button.toggle_mode = true
		button.button_group = group
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(130, 38)
		button.pressed.connect(turn_to.bind(tab))
		row.add_child(button)
		_tabs.append(button)
		var page := GridContainer.new()
		page.columns = 2
		page.add_theme_constant_override("h_separation", 24)
		page.add_theme_constant_override("v_separation", 14)
		stack.add_child(page)
		_pages.append(page)
	visibility_changed.connect(_stop_asking)
	turn_to(Tab.CONTROLS)


func turn_to(tab: Tab) -> void:
	_stop_asking()
	_tabs[tab].button_pressed = true
	for i in _pages.size():
		_pages[i].visible = i == tab


func fill(value: Settings) -> void:
	settings = value
	_fill_controls()
	_fill_keys()
	_fill_picture()
	_fill_reading()
	_fill_sound()


func _fill_controls() -> void:
	var page := _pages[Tab.CONTROLS]
	_add(page, "Befehle geben", _choice(["Mit der rechten Maustaste", "Mit der linken Maustaste"], int(settings.left_orders), func(index: int) -> void: _change("left_orders", index == 1)),
		"Mit links schickt ein Klick die Auswahl los, und rechts hebt sie auf.")
	_add(page, "Tempo der Kamera", _percent("scroll_speed", 50.0, 200.0, 10.0))
	_add(page, "Tempo beim Zoomen", _percent("zoom_speed", 50.0, 250.0, 25.0), "Wie viel eine Raste des Mausrads bewirkt")
	_add(page, "Am Bildschirmrand scrollen", _switch("edge_scroll"))
	_add(page, "Bild der Drohnenkamera", _switch("drone_picture"), "Zeigt den Anflug, wenn ein eigener Trupp eine Drohne steuert")


func _fill_picture() -> void:
	var page := _pages[Tab.PICTURE]
	_quality = _choice(Settings.QUALITIES + (["Eigene"] as Array[String]), 0, _take_preset)
	_quality.set_item_disabled(Settings.QUALITIES.size(), true)
	_add(page, "Grafik", _quality, "Setzt die fünf Werte darunter auf einmal")
	for part: Array in [
		["shadows", "– Schatten", Settings.SHADOWS, "Kosten auf schwachen Grafikkarten am meisten"],
		["effects", "– Lichteffekte", Settings.EFFECTS, "Schatten in Ecken, Streulicht und Spiegelungen im Wasser"],
		["smoothing", "– Kantenglättung", Settings.SMOOTHINGS, ""],
		["growth", "– Gras", Settings.GROWTHS, "Wie dicht die Wiesen stehen. Wälder bleiben immer gleich, denn sie verbergen Einheiten."],
	]:
		var choice := _choice(part[2], settings.get(part[0]), func(index: int) -> void: _change(part[0], index))
		_parts[part[0]] = choice
		_add(page, part[1], choice, part[3])
	_parts["weather"] = _switch("weather")
	_add(page, "– Schneefall und Sandschleier", _parts["weather"])
	_show_quality()
	var rates := Settings.FRAME_RATES.map(func(rate: int) -> String:
		return "Wie der Bildschirm" if rate == Settings.SCREEN_RATE else "Ohne Grenze" if rate == Settings.NO_LIMIT else "Höchstens %d" % rate)
	_add(page, "Bilder je Sekunde", _choice(rates, Settings.FRAME_RATES.find(settings.frame_rate), func(index: int) -> void: _change("frame_rate", Settings.FRAME_RATES[index])),
		"Weniger Bilder halten den Rechner kühl und leise.")
	_add(page, "Helligkeit", _percent("brightness", 70.0, 140.0, 5.0))
	_add(page, "Vorspann beim Start", _switch("intro"), "Jede Taste überspringt ihn.")
	_add(page, "Hinter dem Hauptmenü", _choice(["Standbild", "Gefecht"], int(settings.menu_battle), func(index: int) -> void: _change("menu_battle", index == 1)),
		"Zeigt Szenen aus deiner letzten Partie oder zwei Computer im Kampf. Das Standbild schont den Rechner.")
	_connect_switch(fullscreen, "fullscreen")
	_add(page, "Vollbild  [Alt+Enter]", fullscreen)
	if DisplayServer.get_screen_count() > 1:
		var screens: Array = ["Wo es sich öffnet"]
		for i in DisplayServer.get_screen_count():
			var room := DisplayServer.screen_get_size(i)
			screens.append("%d  (%d × %d)" % [i + 1, room.x, room.y])
		_add(page, "Bildschirm", _choice(screens, settings.screen + 1 if settings.screen + 1 < screens.size() else 0, func(index: int) -> void: _change("screen", index - 1)))


func _fill_reading() -> void:
	var page := _pages[Tab.READING]
	var scales := Settings.SCALES.map(func(step: float) -> String: return "%d %%" % roundi(step * 100))
	_add(page, "Größe der Oberfläche", _choice(scales, Settings.SCALES.find_custom(func(step: float) -> bool: return is_equal_approx(step, settings.scale)),
		func(index: int) -> void: _change("scale", Settings.SCALES[index])))
	_add(page, "Lebensbalken", _choice(Settings.BARS, settings.bars, func(index: int) -> void: _change("bars", index)))
	_add(page, "Farben für Farbenblinde", _switch("safe_colors"),
		"Andere Farben für Spieler und Balken, die sich auch bei Rot-Grün-Schwäche gut unterscheiden. Die Fahrzeuge einer laufenden Partie behalten ihre Farbe.")
	_add(page, "Untertitel", _choice(Settings.SUBTITLES, settings.subtitles, func(index: int) -> void: _change("subtitles", index)), "Funksprüche auf Deutsch mitlesen")
	_add(page, "Schrift der Untertitel", _choice(Settings.SUBTITLE_SIZES.values(), Settings.SUBTITLE_SIZES.keys().find(settings.subtitle_size),
		func(index: int) -> void: _change("subtitle_size", Settings.SUBTITLE_SIZES.keys()[index])))


func _fill_sound() -> void:
	for area: Array in [["Lautstärke", "volume", "Alles zusammen"], ["– Gefecht", "battle_volume", "Waffen, Fahrzeuge und Explosionen"],
			["– Sprache", "voice_volume", "Funksprüche und Lagemeldungen"], ["– Umgebung", "ambience_volume", "Wind, Vögel, Brandung"],
			["– Musik", "music_volume", "Titelmusik in Vorspann und Hauptmenü"]]:
		_add(_pages[Tab.SOUND], area[0], _percent(area[1], 0.0, 100.0, 5.0), area[2])


## Je Zeile zwei Aktionen, nach Themen geordnet
func _fill_keys() -> void:
	var page := _pages[Tab.KEYS]
	page.columns = 4
	page.add_theme_constant_override("v_separation", 6)
	_key_note.text = "Klicke auf eine Taste und drücke dann die neue. Esc bricht ab."
	_key_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_key_note.custom_minimum_size.x = 420
	var line := HBoxContainer.new()
	line.add_child(_key_note)
	var restore := Button.new()
	restore.text = "Alle zurücksetzen"
	restore.focus_mode = Control.FOCUS_NONE
	restore.pressed.connect(func() -> void:
		Keys.reset()
		_keep_keys("Alle Tasten liegen wieder, wo sie vorgesehen sind."))
	_span(page, line)
	line.add_child(restore)
	for topic in Keys.TOPICS:
		_span(page, Menu.heading(topic.title, 19))
		for entry: Array in topic.actions:
			var label := Label.new()
			label.text = entry[1]
			label.custom_minimum_size.x = 218
			page.add_child(label)
			var button := Button.new()
			button.custom_minimum_size.x = 130
			button.focus_mode = Control.FOCUS_NONE
			button.pressed.connect(_ask.bind(entry[0]))
			page.add_child(button)
			_key_buttons[entry[0]] = button
		if topic.actions.size() % 2:
			page.add_child(Control.new())
			page.add_child(Control.new())
	_show_keys()


## Ein Rasterfeld über die ganze Breite: Der Rest der Zeile bleibt leer und ohne eigene Breite.
func _span(page: GridContainer, content: Control) -> void:
	var holder := Control.new()
	holder.custom_minimum_size.y = maxf(content.get_combined_minimum_size().y, 34.0)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.position.y = 4.0
	holder.add_child(content)
	page.add_child(holder)
	for i in page.columns - 1:
		page.add_child(Control.new())


func _show_keys() -> void:
	for action in _key_buttons:
		_key_buttons[action].text = WAITING if action == _asking else Keys.label(action)


func _ask(action: StringName) -> void:
	_asking = action if action != _asking else &""
	_show_keys()


func _stop_asking() -> void:
	if _asking:
		_asking = &""
		_show_keys()


## Noch vor allen Knöpfen und Kürzeln: Die nächste Taste gehört der Aktion, die gefragt hat.
func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if not _asking or not key or not key.pressed or key.echo or not is_visible_in_tree():
		return
	get_viewport().set_input_as_handled()
	if key.physical_keycode == KEY_ESCAPE:
		_stop_asking()
		return
	if key.physical_keycode in Keys.RESERVED:
		_key_note.text = "%s ist fest vergeben." % Keys.name_of(key.physical_keycode)
		return
	var action := _asking
	var moved := Keys.assign(action, key.physical_keycode)
	var told := moved.map(func(other: StringName) -> String:
		return "„%s“ liegt dafür auf %s." % [Keys.title(other), Keys.label(other)] if Keys.of(other) != KEY_NONE else "„%s“ hat jetzt keine Taste mehr." % Keys.title(other))
	_keep_keys(" ".join(["„%s“ liegt jetzt auf %s." % [Keys.title(action), Keys.label(action)]] + told))


func _keep_keys(note: String) -> void:
	_asking = &""
	_key_note.text = note
	_show_keys()
	settings.save()
	changed.emit()


func _add(page: GridContainer, title: String, control: Control, hint := "") -> void:
	var label := Label.new()
	label.text = title
	label.tooltip_text = hint
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	label.custom_minimum_size.x = 260
	page.add_child(label)
	control.tooltip_text = hint
	control.custom_minimum_size.x = 280
	control.focus_mode = Control.FOCUS_NONE
	page.add_child(control)


func _choice(titles: Array, index: int, action: Callable) -> OptionButton:
	var choice := OptionButton.new()
	for title: String in titles:
		choice.add_item(title)
	choice.select(index)
	choice.item_selected.connect(action)
	return choice


func _switch(key: String) -> CheckBox:
	var box := CheckBox.new()
	_connect_switch(box, key)
	return box


## Schalter, der dazuschreibt, wie er steht
func _connect_switch(box: CheckBox, key: String) -> void:
	var tell := func(now: bool) -> void: box.text = "An" if now else "Aus"
	box.button_pressed = settings.get(key)
	tell.call(box.button_pressed)
	box.toggled.connect(tell)
	box.toggled.connect(func(on: bool) -> void: _change(key, on))


## Schieber für einen Wert, bei dem 1 für 100 % steht. Daneben steht, wie weit er geschoben ist.
func _percent(key: String, least: float, most: float, step: float) -> Control:
	var row := HBoxContainer.new()
	var slider := HSlider.new()
	slider.min_value = least
	slider.max_value = most
	slider.step = step
	slider.value = (settings.get(key) as float) * 100.0
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.focus_mode = Control.FOCUS_NONE
	row.add_child(slider)
	var shown := Menu.note("%d %%" % slider.value)
	shown.custom_minimum_size.x = 56
	shown.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(shown)
	slider.value_changed.connect(func(percent: float) -> void:
		shown.text = "%d %%" % percent
		_change(key, percent / 100.0))
	return row


func _take_preset(index: int) -> void:
	settings.quality = index
	for part: String in ["shadows", "effects", "smoothing", "growth"]:
		(_parts[part] as OptionButton).select(settings.get(part))
	var box := _parts["weather"] as CheckBox
	box.set_pressed_no_signal(settings.weather)
	box.text = "An" if settings.weather else "Aus"
	_change("quality", index)


func _show_quality() -> void:
	_quality.select(settings.quality if settings.quality >= 0 else Settings.QUALITIES.size())


func _change(key: String, value: Variant) -> void:
	settings.set(key, value)
	settings.save()
	_show_quality()
	changed.emit()
