# SPDX-License-Identifier: GPL-3.0-or-later
class_name Results
extends PanelContainer
## Auswertung am Ende einer Partie: Bilanz aller Spieler und die Truppenstärke im Verlauf.

signal closed
signal watch_requested
signal replay_requested

const MUTED := Color(0.7, 0.75, 0.69)
const ROWS: Array[Array] = [
	["Einheiten\ngebaut", "produced"], ["Einheiten\nverloren", "units_lost"], ["Gegner\nzerstört", "units_destroyed"],
	["Gebäude\nverloren", "structures_lost"], ["Gebäude\nzerstört", "structures_destroyed"], ["Wert des\nZerstörten", "worth"], ["Nachschub\ngeliefert", "delivered"],
]

var _title := Label.new()
var _message := Label.new()
var _table := GridContainer.new()
var _best := Label.new()
var _chart := StrengthChart.new()
var _watch := Button.new()


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	var lines := VBoxContainer.new()
	lines.add_theme_constant_override("separation", 10)
	add_child(lines)
	_title.add_theme_font_override("font", ActionButton.BOLD)
	_title.add_theme_font_size_override("font_size", 38)
	lines.add_child(_title)
	_message.add_theme_color_override("font_color", MUTED)
	lines.add_child(_message)
	_table.columns = 2 + ROWS.size()
	_table.add_theme_constant_override("h_separation", 24)
	_table.add_theme_constant_override("v_separation", 4)
	lines.add_child(_table)
	_best.add_theme_color_override("font_color", UpgradeCard.GOLD)
	lines.add_child(_best)
	lines.add_child(_chart)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 8)
	lines.add_child(buttons)
	var button := Menu.big_button("Weiter")
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(_leave.bind(closed))
	buttons.add_child(button)
	_watch.text = "Weiter zuschauen"
	_watch.focus_mode = Control.FOCUS_NONE
	_watch.pressed.connect(_leave.bind(watch_requested))
	buttons.add_child(_watch)
	var replay := Button.new()
	replay.text = "Wiederholung ansehen"
	replay.focus_mode = Control.FOCUS_NONE
	replay.pressed.connect(_leave.bind(replay_requested))
	buttons.add_child(replay)
	hide()


func _leave(done: Signal) -> void:
	hide()
	done.emit()


## `names` sind die Fraktionen, `records` und `histories` stammen aus `RtsSimulation`, `plans` nennt die
## Spielweisen der Computer als [Beginn in Sekunden, Name], je Spieler ein Eintrag. `title` und `message` sagen, wie es ausging, `best` beschreibt die erfolgreichste eigene Einheit.
## Mit `can_watch` kämpfen andere noch weiter.
func show_results(title: String, color: Color, message: String, names: PackedStringArray, records: Array[Dictionary], histories: Array[PackedFloat32Array], plans: Array[Array], best: String, can_watch: bool) -> void:
	_title.text = title
	_title.add_theme_color_override("font_color", color)
	_message.text = message
	for cell in _table.get_children():
		_table.remove_child(cell)
		cell.queue_free()
	_table.add_child(Control.new())
	for row in ROWS:
		_table.add_child(_cell(row[0], MUTED, HORIZONTAL_ALIGNMENT_RIGHT, 14))
	_table.add_child(_cell("Spielweise\ndes Computers" if plans.any(func(plan: Array) -> bool: return not plan.is_empty()) else "", MUTED, HORIZONTAL_ALIGNMENT_LEFT, 14))
	for player in names.size():
		_table.add_child(_heading("%s · %s" % [Sides.title(player), names[player]], Sides.color(player)))
		for row in ROWS:
			_table.add_child(_cell(Hud.format_number(records[player][row[1]]), Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT))
		_table.add_child(_plan(plans[player]))
	_best.text = best
	_best.visible = not best.is_empty()
	_watch.visible = can_watch
	var titles := PackedStringArray()
	for player in names.size():
		titles.append(Sides.title(player))
	_chart.custom_minimum_size.y = 280.0 if names.size() <= 4 else 190.0
	_chart.show_histories(titles, histories)
	show()


## Name einer Seite mit ihrer Farbe davor.
func _heading(text: String, color: Color) -> Control:
	var box := HBoxContainer.new()
	var mark := ColorRect.new()
	mark.color = color
	mark.custom_minimum_size = Vector2(12, 12)
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.add_child(mark)
	var label := _cell(text, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
	label.add_theme_font_override("font", ActionButton.BOLD)
	box.add_child(label)
	return box


## Womit der Computer begann und wobei er endete. Alles dazwischen steht im Hinweis.
func _plan(steps: Array) -> Control:
	var text: String = steps[0][1] if steps else ""
	if steps.size() > 1:
		text += "\n%s %s" % ["→" if steps.size() == 2 else "→ … →", steps[-1][1]]
	var label := _cell(text, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, 14)
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	label.tooltip_text = "\n".join(PackedStringArray(steps.map(func(step: Array) -> String: return "ab %s  %s" % [Briefing.clock(step[0]), step[1]])))
	return label


func _cell(text: String, color: Color, alignment: HorizontalAlignment, font_size := 17) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = alignment
	label.add_theme_color_override("font_color", color)
	label.add_theme_font_size_override("font_size", font_size)
	return label


## Wert der kampfbereiten Truppe aller Spieler über die Spielzeit.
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
			draw_polyline(line, Sides.color(player), 2.0, true)
			ends.append(line[-1].y)
		# Die Namen stehen am Ende der Linien und weichen einander aus.
		var order := range(ends.size())
		order.sort_custom(func(a: int, b: int) -> bool: return ends[a] < ends[b])
		var gap := minf(16.0, area.size.y / maxf(order.size() - 1, 1.0))
		for i in range(1, order.size()):
			ends[order[i]] = maxf(ends[order[i]], ends[order[i - 1]] + gap)
		for i in range(order.size() - 1, -1, -1):
			var lowest := area.end.y if i == order.size() - 1 else ends[order[i + 1]] - gap
			ends[order[i]] = minf(ends[order[i]], lowest)
		for player in _histories.size():
			draw_circle(Vector2(area.end.x + 10.0, ends[player]), 4.0, Sides.color(player), true, -1.0, true)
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
			draw_circle(spot, 4.0, Sides.color(player), true, -1.0, true)
			lines.append("%s  %s" % [Hud.format_number(roundi(_histories[player][index])), _names[player]])
		var box := Rect2(x + 12.0, area.position.y + 4.0, 150.0, 8.0 + 17.0 * lines.size())
		if box.end.x > area.end.x:
			box.position.x = x - 12.0 - box.size.x
		draw_rect(box, Color(0.1, 0.13, 0.12, 0.96))
		for i in lines.size():
			_text(box.position + Vector2(24.0 if i > 0 else 10.0, 17.0 + i * 17.0), lines[i], Color.WHITE if i > 0 else MUTED, 13)
			if i > 0:
				draw_circle(box.position + Vector2(14.0, 12.5 + i * 17.0), 4.0, Sides.color(i - 1), true, -1.0, true)

	func _text(at: Vector2, text: String, color: Color, font_size: int, right := false, centred := false) -> void:
		var font := get_theme_default_font()
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		if right:
			at.x -= width
		elif centred:
			at.x -= width / 2.0
		draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
