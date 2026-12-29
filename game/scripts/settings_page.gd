# SPDX-License-Identifier: GPL-3.0-or-later
class_name SettingsPage
extends GridContainer
## Einstellungen für Bild, Ton und Steuerung. Jede Änderung gilt sofort.

signal changed

var settings: Settings
var fullscreen := CheckBox.new()


func _init() -> void:
	columns = 2
	add_theme_constant_override("h_separation", 24)
	add_theme_constant_override("v_separation", 14)


func fill(value: Settings) -> void:
	settings = value
	var quality := OptionButton.new()
	for title in Settings.QUALITIES:
		quality.add_item(title)
	quality.select(settings.quality)
	quality.item_selected.connect(func(index: int) -> void: _change("quality", index))
	_add("Grafik", quality, "Schatten, Spiegelungen, Gras und Wetter")
	_switch(fullscreen, settings.fullscreen, func(on: bool) -> void: _change("fullscreen", on))
	_add("Vollbild  [Alt+Enter]", fullscreen)
	var scales := OptionButton.new()
	for step in Settings.SCALES:
		scales.add_item("%d %%" % roundi(step * 100))
		if is_equal_approx(step, settings.scale):
			scales.select(scales.item_count - 1)
	scales.item_selected.connect(func(index: int) -> void: _change("scale", Settings.SCALES[index]))
	_add("Größe der Oberfläche", scales)
	var picture := CheckBox.new()
	_switch(picture, settings.drone_picture, func(on: bool) -> void: _change("drone_picture", on))
	_add("Bild der Drohnenkamera", picture, "Zeigt den Anflug, wenn ein eigener Trupp eine Drohne steuert")
	for area: Array in [["Lautstärke", "volume", "Alles zusammen"], ["– Gefecht", "battle_volume", "Waffen, Fahrzeuge und Explosionen"],
			["– Sprache", "voice_volume", "Funksprüche und Lagemeldungen"], ["– Umgebung", "ambience_volume", "Wind, Vögel, Brandung"]]:
		_add(area[0], _slider(0.0, 100.0, 5.0, (settings.get(area[1]) as float) * 100.0, func(percent: float) -> void: _change(area[1], percent / 100.0)), area[2])
	var subtitles := OptionButton.new()
	for title in Settings.SUBTITLES:
		subtitles.add_item(title)
	subtitles.select(settings.subtitles)
	subtitles.item_selected.connect(func(index: int) -> void: _change("subtitles", index))
	_add("Untertitel", subtitles, "Funksprüche auf Deutsch mitlesen")
	_add("Tempo der Kamera", _slider(50.0, 200.0, 10.0, settings.scroll_speed * 100.0, func(percent: float) -> void: _change("scroll_speed", percent / 100.0)))
	var edge := CheckBox.new()
	_switch(edge, settings.edge_scroll, func(on: bool) -> void: _change("edge_scroll", on))
	_add("Am Bildschirmrand scrollen", edge)


func _add(title: String, control: Control, hint := "") -> void:
	var label := Label.new()
	label.text = title
	label.tooltip_text = hint
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	label.custom_minimum_size.x = 240
	add_child(label)
	control.custom_minimum_size.x = 260
	control.focus_mode = Control.FOCUS_NONE
	add_child(control)


## Schalter, der dazuschreibt, wie er steht
func _switch(box: CheckBox, on: bool, action: Callable) -> void:
	var tell := func(now: bool) -> void: box.text = "An" if now else "Aus"
	box.button_pressed = on
	tell.call(on)
	box.toggled.connect(tell)
	box.toggled.connect(action)


func _slider(least: float, most: float, step: float, value: float, action: Callable) -> HSlider:
	var slider := HSlider.new()
	slider.min_value = least
	slider.max_value = most
	slider.step = step
	slider.value = value
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.value_changed.connect(action)
	return slider


func _change(key: String, value: Variant) -> void:
	settings.set(key, value)
	settings.save()
	changed.emit()
