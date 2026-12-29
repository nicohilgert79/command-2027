# SPDX-License-Identifier: GPL-3.0-or-later
class_name Development
extends PanelContainer
## Fenster mit den Entwicklungswegen der eigenen Fraktion. Punkte gibt es für zerstörte Gegner,
## jede Stufe kostet welche. Ab der zweiten legt man sich auf einen Weg fest.

signal research_requested(upgrade: int)

var paths: Array[Dictionary] = []
var upgrades: Array[Dictionary] = []
var weapon_types: Array[Dictionary] = []
var portraits: Portraits

## Karten nach Stufe.
var _cards: Dictionary[int, UpgradeCard] = {}
## Zeile unter dem Namen jedes Wegs.
var _notes: Dictionary[int, Label] = {}
var _faction := -1
var _points := Label.new()
var _rows := VBoxContainer.new()


func _ready() -> void:
	var lines := VBoxContainer.new()
	lines.add_theme_constant_override("separation", 10)
	add_child(lines)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	lines.add_child(head)
	var title := _label("Entwicklung", 26, Color.WHITE, ActionButton.BOLD)
	head.add_child(title)
	var about := _label("Zerstöre Gegner und sammle Punkte. Ab der zweiten Stufe brauchst du ein Forschungszentrum und legst dich auf einen Weg fest.", 14, Color(0.7, 0.75, 0.69))
	about.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(about)
	var star := TextureRect.new()
	star.texture = UpgradeCard.STAR
	star.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	star.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	star.custom_minimum_size = Vector2(24, 24)
	star.self_modulate = UpgradeCard.GOLD
	head.add_child(star)
	_points.add_theme_font_override("font", ActionButton.BOLD)
	_points.add_theme_font_size_override("font_size", 24)
	head.add_child(_points)
	var close := Button.new()
	close.icon = preload("res://assets/icons/cancel.svg")
	close.tooltip_text = "Schließen"
	close.focus_mode = Control.FOCUS_NONE
	close.add_theme_constant_override("icon_max_width", 18)
	close.pressed.connect(hide)
	head.add_child(close)
	_rows.add_theme_constant_override("separation", 8)
	lines.add_child(_rows)


## Baut die Karten für eine Fraktion auf.
func reset(faction: int) -> void:
	hide()
	if faction == _faction:
		return
	_faction = faction
	_cards.clear()
	_notes.clear()
	for row in _rows.get_children():
		row.queue_free()
	for index in paths.size():
		if paths[index].faction == faction:
			_rows.add_child(_row(index))


## `states` stammt aus `RtsSimulation.upgrade_states`.
func update(points: int, states: PackedStringArray) -> void:
	_points.text = Hud.format_number(points)
	for index in _cards:
		_cards[index].show_state(states[index], _hint(index, states))
	for index in _notes:
		var path := paths[index]
		var steps: PackedInt32Array = path.steps
		var later := Array(steps.slice(1)).map(func(step: int) -> String: return states[step])
		var is_closed := "closed" in later
		var note := _notes[index]
		var others := ", ".join(_names(path.closes))
		if is_closed:
			note.text = "Verschlossen durch: %s" % others
		elif not others:
			note.text = "Lässt sich mit jedem Weg verbinden."
		elif "owned" in later:
			note.text = "Festgelegt. Verschlossen: %s" % others
		else:
			note.text = "Ab Stufe 2 verschlossen: %s" % others
		note.add_theme_color_override("font_color", Hud.BAD if is_closed else Color(0.66, 0.71, 0.65))


func _row(index: int) -> Control:
	var path := paths[index]
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var about := VBoxContainer.new()
	about.custom_minimum_size.x = 196
	about.alignment = BoxContainer.ALIGNMENT_CENTER
	about.add_theme_constant_override("separation", 1)
	about.add_child(_label(path.name, 19, Color.WHITE, ActionButton.BOLD))
	about.add_child(_label(path.text, 13, Color(0.8, 0.84, 0.78)))
	_notes[index] = _label("", 12, Color.WHITE)
	about.add_child(_notes[index])
	row.add_child(about)
	for step: int in path.steps:
		if step != path.steps[0]:
			var arrow := _label("›", 28, Color(0.6, 0.68, 0.58), ActionButton.BOLD)
			arrow.autowrap_mode = TextServer.AUTOWRAP_OFF
			row.add_child(arrow)
		var card := UpgradeCard.new(upgrades[step], portraits.upgrade(upgrades[step]))
		card.pressed.connect(research_requested.emit.bind(step))
		row.add_child(card)
		_cards[step] = card
	return row


func _hint(index: int, states: PackedStringArray) -> String:
	var state := states[index]
	var upgrade := upgrades[index]
	var path := paths[upgrade.path]
	var text := "[b]%s[/b]\n%s" % [upgrade.name, upgrade.text]
	for effect: String in upgrade.effects:
		text += "\n[color=#9fd08a]%s[/color]" % effect
	if upgrade.strike >= 0:
		text += "\n\n" + Briefing.of_strike(weapon_types[upgrade.strike])
	text += "\n\n[color=#a9b5a6]Vorbild: %s[/color]" % upgrade.armament
	match state:
		"points":
			text += "\n\n[color=#ff8a70]Dir fehlen noch Punkte.[/color]"
		"step":
			# Was in dieser Partie nicht erlaubt ist, wird übersprungen.
			var before := Array(path.steps.slice(0, upgrade.step)).filter(func(step: int) -> bool: return states[step] not in ["owned", "banned"])
			text += "\n\n[color=#ff8a70]Zuerst nötig: %s[/color]" % upgrades[before[0]].name
		"banned":
			text += "\n\n[color=#ff8a70]Schläge sind in dieser Partie nicht erlaubt.[/color]"
		"centre":
			text += "\n\n[color=#ff8a70]Zuerst nötig: Forschungszentrum[/color]"
		"closed":
			text += "\n\n[color=#ff8a70]Verschlossen, weil du einen anderen Weg gewählt hast.[/color]"
		"available" when upgrade.step == 1 and path.closes:
			text += "\n\n[color=#ffd66b]Verschließt für diese Partie: %s[/color]" % ", ".join(_names(path.closes))
	return text


func _names(of: PackedInt32Array) -> PackedStringArray:
	var names := PackedStringArray()
	for index in of:
		names.append(paths[index].name)
	return names


static func _label(text: String, font_size: int, color: Color, font: Font = null) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	if font:
		label.add_theme_font_override("font", font)
		label.autowrap_mode = TextServer.AUTOWRAP_OFF
	return label
