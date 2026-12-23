# SPDX-License-Identifier: GPL-3.0-or-later
class_name Results
extends PanelContainer
## Auswertung am Ende einer Partie: Bilanz beider Seiten und die Truppenstärke im Verlauf.

signal closed

const MUTED := Color(0.7, 0.75, 0.69)
const ROWS: Array[Array] = [
	["Einheiten ausgeliefert", "produced"], ["Einheiten verloren", "units_lost"], ["Gegner zerstört", "units_destroyed"],
	["Gebäude verloren", "structures_lost"], ["Gebäude zerstört", "structures_destroyed"], ["Nachschub geliefert", "delivered"],
]

var _title := Label.new()
var _message := Label.new()
var _table := GridContainer.new()
var _best := Label.new()
var _chart := StrengthChart.new()


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	var lines := VBoxContainer.new()
	lines.add_theme_constant_override("separation", 12)
	add_child(lines)
	_title.add_theme_font_override("font", ActionButton.BOLD)
	_title.add_theme_font_size_override("font_size", 38)
	lines.add_child(_title)
	_message.add_theme_color_override("font_color", MUTED)
	lines.add_child(_message)
	var halves := HBoxContainer.new()
	halves.add_theme_constant_override("separation", 28)
	lines.add_child(halves)
	_table.columns = 3
	_table.add_theme_constant_override("h_separation", 22)
	_table.add_theme_constant_override("v_separation", 8)
	halves.add_child(_table)
	halves.add_child(_chart)
	_best.add_theme_color_override("font_color", UpgradeCard.GOLD)
	lines.add_child(_best)
	var button := Button.new()
	button.text = "Weiter"
	button.custom_minimum_size = Vector2(0, 44)
	button.add_theme_font_override("font", ActionButton.BOLD)
	button.add_theme_font_size_override("font_size", 20)
	button.pressed.connect(func() -> void:
		hide()
		closed.emit())
	lines.add_child(button)
	hide()


## `names` sind die Fraktionen, `records` und `histories` stammen aus `RtsSimulation`, der eigene
## Spieler steht jeweils vorne. `best` beschreibt die erfolgreichste eigene Einheit.
func show_results(won: bool, seconds: int, names: PackedStringArray, records: Array[Dictionary], histories: Array[PackedFloat32Array], best: String) -> void:
	_title.text = "Sieg" if won else "Niederlage"
	_title.add_theme_color_override("font_color", Hud.GOOD if won else Hud.BAD)
	@warning_ignore("integer_division")
	_message.text = "%s nach %d:%02d Minuten." % ["Der Gegner hat nichts mehr" if won else "Du hast alles verloren", seconds / 60, seconds % 60]
	for cell in _table.get_children():
		cell.queue_free()
	_table.add_child(Control.new())
	for player in 2:
		_table.add_child(_heading(names[player], EntityView.TEAM_COLORS[player]))
	for row in ROWS:
		_table.add_child(_cell(row[0], MUTED, HORIZONTAL_ALIGNMENT_LEFT))
		for player in 2:
			_table.add_child(_cell(Hud.format_number(records[player][row[1]]), Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT))
	_best.text = best
	_best.visible = not best.is_empty()
	_chart.show_histories(names, histories)
	show()


## Name einer Seite mit ihrer Farbe davor.
func _heading(text: String, color: Color) -> Control:
	var box := HBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_END
	var mark := ColorRect.new()
	mark.color = color
	mark.custom_minimum_size = Vector2(12, 12)
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.add_child(mark)
	var label := _cell(text, Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT)
	label.add_theme_font_override("font", ActionButton.BOLD)
	box.add_child(label)
	return box


func _cell(text: String, color: Color, alignment: HorizontalAlignment) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = alignment
	label.add_theme_color_override("font_color", color)
	return label


## Wert der kampfbereiten Truppe beider Seiten über die Spielzeit.
class StrengthChart extends Control:
	const LEFT := 58.0
	const TOP := 30.0
	const BOTTOM := 26.0
	const RIGHT := 84.0

	var _names := PackedStringArray()
	var _histories: Array[PackedFloat32Array] = []
	var _step := 1.0
	var _top := 1.0

	func _init() -> void:
		custom_minimum_size = Vector2(560, 280)
		mouse_entered.connect(queue_redraw)
		mouse_exited.connect(queue_redraw)

	func show_histories(names: PackedStringArray, histories: Array[PackedFloat32Array]) -> void:
		_names = names
		_histories = histories
		var most := 1.0
		for history in histories:
			for value in history:
				most = maxf(most, value)
		# Runde Schritte: höchstens fünf Linien
		_step = 1000.0
		for step: float in [500.0, 1000.0, 2000.0, 5000.0, 10000.0, 20000.0, 50000.0]:
			_step = step
			if most / step <= 5.0:
				break
		_top = ceilf(most / _step) * _step
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseMotion:
			queue_redraw()

	func _area() -> Rect2:
		return Rect2(LEFT, TOP, size.x - LEFT - RIGHT, size.y - TOP - BOTTOM)

	func _point(area: Rect2, index: int, value: float, count: int) -> Vector2:
		return Vector2(area.position.x + area.size.x * index / maxf(count - 1, 1.0), area.end.y - area.size.y * value / _top)

	func _draw() -> void:
		var area := _area()
		_text(Vector2(0.0, 14.0), "Truppenstärke (Wert in Nachschub)", Color.WHITE, 15)
		var value := 0.0
		while value <= _top:
			var y := _point(area, 0, value, 2).y
			draw_line(Vector2(area.position.x, y), Vector2(area.end.x, y), Color(1, 1, 1, 0.16 if value == 0.0 else 0.07), 1.0)
			_text(Vector2(area.position.x - 8.0, y + 5.0), Hud.format_number(int(value)), MUTED, 12, true)
			value += _step
		var count := _histories[0].size() if _histories else 0
		if count < 2:
			return
		var minutes := (count - 1) * RtsSimulation.HISTORY_SECONDS / 60.0
		var stride := 1
		while minutes / stride > 8.0:
			stride *= 2
		for minute in range(0, floori(minutes) + 1, stride):
			var x := area.position.x + area.size.x * minute / minutes
			_text(Vector2(x + 6.0, area.end.y + 18.0), "%d min" % minute, MUTED, 12, false, true)
		var ends := PackedFloat32Array()
		for player in _histories.size():
			var line := PackedVector2Array()
			for i in count:
				line.append(_point(area, i, _histories[player][i], count))
			draw_polyline(line, EntityView.TEAM_COLORS[player], 2.0, true)
			ends.append(line[-1].y)
		# Die Namen stehen am Ende der Linien und weichen einander aus.
		if absf(ends[0] - ends[1]) < 16.0:
			var middle := clampf((ends[0] + ends[1]) / 2.0, area.position.y + 8.0, area.end.y - 8.0)
			var upper := 0 if ends[0] < ends[1] else 1
			ends[upper] = middle - 8.0
			ends[1 - upper] = middle + 8.0
		for player in _histories.size():
			draw_circle(Vector2(area.end.x + 10.0, ends[player]), 4.0, EntityView.TEAM_COLORS[player], true, -1.0, true)
			_text(Vector2(area.end.x + 18.0, ends[player] + 5.0), _names[player], Color.WHITE, 13)
		_draw_reading(area, count)

	## Werte unter der Maus
	func _draw_reading(area: Rect2, count: int) -> void:
		var at := get_local_mouse_position()
		if not area.grow(6.0).has_point(at):
			return
		var index := clampi(roundi((at.x - area.position.x) / area.size.x * (count - 1)), 0, count - 1)
		var x := _point(area, index, 0.0, count).x
		draw_line(Vector2(x, area.position.y), Vector2(x, area.end.y), Color(1, 1, 1, 0.35), 1.0)
		var seconds := int(index * RtsSimulation.HISTORY_SECONDS)
		@warning_ignore("integer_division")
		var lines := ["%d:%02d" % [seconds / 60, seconds % 60]]
		for player in _histories.size():
			var spot := _point(area, index, _histories[player][index], count)
			draw_circle(spot, 6.0, Color(0.045, 0.058, 0.056), true, -1.0, true)
			draw_circle(spot, 4.0, EntityView.TEAM_COLORS[player], true, -1.0, true)
			lines.append("%s  %s" % [Hud.format_number(roundi(_histories[player][index])), _names[player]])
		var box := Rect2(x + 12.0, area.position.y + 4.0, 132.0, 58.0)
		if box.end.x > area.end.x:
			box.position.x = x - 12.0 - box.size.x
		draw_rect(box, Color(0.1, 0.13, 0.12, 0.96))
		for i in lines.size():
			_text(box.position + Vector2(24.0 if i > 0 else 10.0, 17.0 + i * 17.0), lines[i], Color.WHITE if i > 0 else MUTED, 13)
			if i > 0:
				draw_circle(box.position + Vector2(14.0, 12.5 + i * 17.0), 4.0, EntityView.TEAM_COLORS[i - 1], true, -1.0, true)

	func _text(at: Vector2, text: String, color: Color, font_size: int, right := false, centred := false) -> void:
		var font := get_theme_default_font()
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		if right:
			at.x -= width
		elif centred:
			at.x -= width / 2.0
		draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
