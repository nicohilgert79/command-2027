# SPDX-License-Identifier: GPL-3.0-or-later
class_name Results
extends PanelContainer
## Auswertung am Ende einer Partie: Übersicht mit Auszeichnungen, Verlauf, Einheiten und Wirtschaft, darunter
## die Zeitleiste.

signal closed
signal watch_requested
signal replay_requested
## Die Wiederholung soll an dieser Stelle beginnen. `at` ist `Vector2.INF`, wenn der Ort gleich ist.
signal moment_requested(seconds: float, at: Vector2)

const MUTED := Color(0.7, 0.75, 0.69)
const PAGE := Vector2(1180, 400)
## Mit vielen Spielern wird die Zeitleiste höher und die Seite darüber niedriger.
const LOW_PAGE := 335.0
const TABS: Array[String] = ["Übersicht", "Verlauf", "Einheiten", "Wirtschaft"]
const ROWS: Array[Array] = [
	["Einheiten\ngebaut", "produced"], ["Einheiten\nverloren", "units_lost"], ["Gegner\nzerstört", "units_destroyed"],
	["Gebäude\nverloren", "structures_lost"], ["Gebäude\nzerstört", "structures_destroyed"], ["Wert des\nVerlorenen", "lost_worth"],
	["Wert des\nZerstörten", "worth"], ["Nachschub\ngeliefert", "delivered"],
]
## Reihen aus `RtsSimulation.course`. Mit `rate` zählt, was in der letzten Minute dazukam.
const COURSES: Array[Dictionary] = [
	{name = "Truppen", key = "strength", rate = false, text = "Wert der bewaffneten Einheiten in Nachschub. Beschädigte zählen nur mit dem Anteil, der ihnen geblieben ist."},
	{name = "Einnahmen", key = "income", rate = true, text = "Nachschub, der in der jeweils letzten Minute dazukam."},
	{name = "Ausgaben", key = "spent", rate = true, text = "Nachschub, der in der jeweils letzten Minute ausgegeben wurde."},
	{name = "Verluste", key = "lost", rate = false, text = "Wert aller bis dahin verlorenen Einheiten und Gebäude in Nachschub."},
	{name = "Zerstört", key = "destroyed", rate = false, text = "Wert aller bis dahin zerstörten Einheiten und Gebäude in Nachschub."},
]
## So viele Zeilen haben die Listen, wer wen zerstört hat.
const MOST_DUELS := 7

var _report: MatchReport
var _title := Label.new()
var _message := Label.new()
var _career := Label.new()
var _tabs: Array[Button] = []
var _pages: Array[Control] = []
var _table := GridContainer.new()
var _best := Label.new()
var _awards := GridContainer.new()
var _courses: Array[Button] = []
var _course_note := Menu.note("", 14)
var _chart := CourseChart.new()
var _players := HBoxContainer.new()
var _types := VBoxContainer.new()
var _duels := VBoxContainer.new()
var _ledger := LedgerTable.new()
var _timeline := Timeline.new()
var _frame := MarginContainer.new()
var _watch := Button.new()


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	var lines := VBoxContainer.new()
	lines.add_theme_constant_override("separation", 8)
	add_child(lines)
	var top := HBoxContainer.new()
	lines.add_child(top)
	_title.add_theme_font_override("font", ActionButton.BOLD)
	_title.add_theme_font_size_override("font_size", 38)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_title)
	_career.add_theme_color_override("font_color", UpgradeCard.GOLD)
	_career.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(_career)
	_message.add_theme_color_override("font_color", MUTED)
	lines.add_child(_message)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 6)
	lines.add_child(bar)
	var group := ButtonGroup.new()
	for tab in TABS.size():
		_tabs.append(_choice(TABS[tab], group, _show_page.bind(tab)))
		bar.add_child(_tabs[tab])
	_frame.custom_minimum_size = PAGE
	lines.add_child(_frame)
	for page: Control in [_make_overview(), _make_course(), _make_types(), _ledger]:
		_frame.add_child(page)
		_pages.append(page)
	lines.add_child(HSeparator.new())
	lines.add_child(_timeline)
	_timeline.picked.connect(func(seconds: float, at: Vector2) -> void:
		hide()
		moment_requested.emit(seconds, at))
	var legend := Legend.new()
	lines.add_child(legend)
	_add_buttons(lines)
	hide()


func _add_buttons(lines: Control) -> void:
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


func _make_overview() -> Control:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 12)
	_table.columns = 2 + ROWS.size()
	_table.add_theme_constant_override("h_separation", 24)
	_table.add_theme_constant_override("v_separation", 3)
	page.add_child(_table)
	_best.add_theme_color_override("font_color", MUTED)
	page.add_child(_best)
	_awards.columns = 3
	_awards.add_theme_constant_override("h_separation", 10)
	_awards.add_theme_constant_override("v_separation", 8)
	page.add_child(_awards)
	return page


func _make_course() -> Control:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 6)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 6)
	page.add_child(bar)
	var group := ButtonGroup.new()
	for i in COURSES.size():
		_courses.append(_choice(COURSES[i].name, group, _show_course.bind(i)))
		bar.add_child(_courses[i])
	page.add_child(_course_note)
	_chart.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(_chart)
	return page


func _make_types() -> Control:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 6)
	_players.add_theme_constant_override("separation", 6)
	page.add_child(_players)
	var halves := HBoxContainer.new()
	halves.add_theme_constant_override("separation", 22)
	halves.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(halves)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 2)
	halves.add_child(left)
	left.add_child(TypeRow.new({}, 1, Color.WHITE))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.x = TypeRow.WIDTH + 14.0
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left.add_child(scroll)
	_types.add_theme_constant_override("separation", 0)
	scroll.add_child(_types)
	_duels.add_theme_constant_override("separation", 1)
	_duels.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	halves.add_child(_duels)
	return page


func _leave(done: Signal) -> void:
	hide()
	done.emit()


func _choice(text: String, group: ButtonGroup, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.toggle_mode = true
	button.button_group = group
	button.focus_mode = Control.FOCUS_NONE
	button.toggled.connect(func(on: bool) -> void:
		if on:
			action.call())
	return button


func _show_page(tab: int) -> void:
	for i in _pages.size():
		_pages[i].visible = i == tab


## `title` und `message` sagen, wie es ausging, `best` beschreibt die erfolgreichste eigene Einheit, `career` ist
## ein Satz aus der dauerhaften Bilanz. Mit `can_watch` kämpfen andere noch weiter.
func show_results(title: String, color: Color, message: String, report: MatchReport, best: String, career: String, can_watch: bool) -> void:
	_report = report
	_title.text = title
	_title.add_theme_color_override("font_color", color)
	_message.text = message
	_career.text = career
	_fill_table()
	_best.text = best
	_best.visible = not best.is_empty()
	_fill_awards()
	_fill_players()
	_ledger.show_report(report)
	_timeline.show_report(report)
	_watch.visible = can_watch
	_courses[0].set_pressed_no_signal(true)
	_show_course(0)
	_tabs[0].set_pressed_no_signal(true)
	_show_page(0)
	_frame.custom_minimum_size.y = PAGE.y if report.titles.size() <= 4 else LOW_PAGE
	show()
	set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)


static func clear(box: Control) -> void:
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()


func _fill_table() -> void:
	clear(_table)
	_table.add_child(Control.new())
	for row in ROWS:
		_table.add_child(_cell(row[0], MUTED, HORIZONTAL_ALIGNMENT_RIGHT, 14))
	_table.add_child(_cell("Spielweise\ndes Computers" if _report.plans.any(func(plan: Array) -> bool: return not plan.is_empty()) else "", MUTED, HORIZONTAL_ALIGNMENT_LEFT, 14))
	var is_full := _report.titles.size() > 4
	for player in _report.titles.size():
		_table.add_child(_heading("%s · %s" % [_report.titles[player], _report.factions[player]], Sides.color(player)))
		for row in ROWS:
			_table.add_child(_cell(Hud.format_number(_report.records[player][row[1]]), Color.WHITE, HORIZONTAL_ALIGNMENT_RIGHT))
		_table.add_child(_plan(_report.plans[player], is_full))


func _fill_awards() -> void:
	clear(_awards)
	# Bei vielen Spielern ist unter der Tabelle nur Platz für eine Reihe.
	var most := 3 if _report.titles.size() > 6 else MatchReport.MOST_AWARDS
	for award: Dictionary in _report.awards().slice(0, most):
		var line := HBoxContainer.new()
		line.custom_minimum_size.x = (PAGE.x - 20.0) / 3.0
		line.add_theme_constant_override("separation", 12)
		var picture := TextureRect.new()
		picture.texture = award.icon
		picture.modulate = UpgradeCard.GOLD
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		picture.custom_minimum_size = Vector2(44, 44)
		line.add_child(picture)
		var texts := VBoxContainer.new()
		texts.add_theme_constant_override("separation", -2)
		line.add_child(texts)
		var title := _cell(award.title, UpgradeCard.GOLD, HORIZONTAL_ALIGNMENT_LEFT, 18)
		title.add_theme_font_override("font", ActionButton.BOLD)
		texts.add_child(title)
		texts.add_child(_heading(_report.titles[award.player], Sides.color(award.player), 15))
		texts.add_child(_cell(award.text, MUTED, HORIZONTAL_ALIGNMENT_LEFT, 14))
		_awards.add_child(line)


func _show_course(index: int) -> void:
	var course := COURSES[index]
	_course_note.text = course.text
	var series: Array[PackedFloat32Array] = []
	for player in _report.titles.size():
		var values: PackedFloat32Array = _report.courses[player][course.key]
		series.append(_gain(values) if course.rate else values)
	_chart.show_series(_report.titles, series)


## Was in der Minute vor jedem Messpunkt dazukam
static func _gain(values: PackedFloat32Array) -> PackedFloat32Array:
	var minute := roundi(60.0 / RtsSimulation.HISTORY_SECONDS)
	var gains := PackedFloat32Array()
	for i in values.size():
		gains.append(values[i] - values[maxi(i - minute, 0)])
	return gains


func _fill_players() -> void:
	clear(_players)
	var group := ButtonGroup.new()
	for player in _report.titles.size():
		var button := _choice(_report.titles[player], group, _show_types.bind(player))
		button.icon = _swatch(Sides.color(player))
		_players.add_child(button)
	(_players.get_child(maxi(Sides.own, 0)) as Button).set_pressed_no_signal(true)
	_show_types(maxi(Sides.own, 0))


static func _swatch(color: Color) -> Texture2D:
	var image := Image.create(12, 12, false, Image.FORMAT_RGBA8)
	image.fill(color)
	return ImageTexture.create_from_image(image)


func _show_types(player: int) -> void:
	clear(_types)
	var rows := _report.types(player)
	var most := 1
	for row in rows:
		most = maxi(most, row.worth)
	var group := ButtonGroup.new()
	for row in rows:
		row.name = _report.title_of(row.thing)
		var line := TypeRow.new(row, most, Sides.color(player))
		line.button_group = group
		line.toggled.connect(func(on: bool) -> void:
			if on:
				_show_duels(player, row.thing))
		_types.add_child(line)
	clear(_duels)
	if rows:
		(_types.get_child(0) as Button).button_pressed = true


func _show_duels(player: int, thing: Vector2i) -> void:
	clear(_duels)
	_duels.add_child(Menu.heading(_report.title_of(thing), 19))
	_list_duels("Hat zerstört", "Noch keinen Gegner", _report.victims_of(player, thing))
	if thing.x != RtsSimulation.STRIKE:
		_list_duels("Wurde zerstört von", "Niemandem", _report.killers_of(player, thing))


func _list_duels(title: String, nobody: String, entries: Array[Array]) -> void:
	_duels.add_child(_cell(title, MUTED, HORIZONTAL_ALIGNMENT_LEFT, 14))
	if entries.is_empty():
		_duels.add_child(_cell(nobody, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, 15))
	for entry in entries.slice(0, MOST_DUELS):
		_duels.add_child(_heading("%d × %s" % [entry[2], _report.title_of(entry[0])], Sides.color(entry[1]), 15))
	var rest: int = entries.slice(MOST_DUELS).reduce(func(sum: int, entry: Array) -> int: return sum + entry[2], 0)
	if rest > 0:
		_duels.add_child(_cell("und %d weitere" % rest, MUTED, HORIZONTAL_ALIGNMENT_LEFT, 14))


## Text mit der Farbe einer Seite davor
func _heading(text: String, color: Color, font_size := 17) -> Control:
	var box := HBoxContainer.new()
	var mark := ColorRect.new()
	mark.color = color
	mark.custom_minimum_size = Vector2(12, 12) if font_size > 15 else Vector2(9, 9)
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.add_child(mark)
	var label := _cell(text, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT, font_size)
	if font_size > 15:
		label.add_theme_font_override("font", ActionButton.BOLD)
	box.add_child(label)
	return box


## Womit der Computer begann und wobei er endete. Alles dazwischen steht im Hinweis. `is_brief` nennt nur das
## Ende.
func _plan(steps: Array, is_brief := false) -> Control:
	var text: String = steps[-1 if is_brief else 0][1] if steps else ""
	if steps.size() > 1 and not is_brief:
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


## Balken mit seinem Wert dahinter. Er beginnt gerade und endet rund.
static func draw_bar(canvas: Control, at: Vector2, length: float, color: Color, text: String) -> void:
	if length >= 1.0:
		var box := StyleBoxFlat.new()
		box.bg_color = color
		box.corner_radius_top_right = 3
		box.corner_radius_bottom_right = 3
		canvas.draw_style_box(box, Rect2(at.x, at.y - 5.0, maxf(length, 2.0), 10.0))
	CourseChart.write(canvas, Vector2(at.x + length + (7.0 if length >= 1.0 else 0.0), at.y + 5.0), text, Color.WHITE, 14)


## Erklärt die Zeichen der Zeitleiste.
class Legend extends Control:
	func _init() -> void:
		custom_minimum_size.y = 18.0

	func _draw() -> void:
		var x := 6.0
		for entry in Timeline.LEGEND:
			Timeline.draw_sign(self, entry[0], Vector2(x, 9.0), MUTED)
			CourseChart.write(self, Vector2(x + 12.0, 14.0), entry[1], MUTED, 13)
			x += 32.0 + get_theme_default_font().get_string_size(entry[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		CourseChart.write(self, Vector2(size.x - 14.0, 14.0), "Ein Klick springt in die Wiederholung", MUTED, 13, 1.0)


## Zeile der Tabelle je Typ. Ohne `row` ist es die Kopfzeile.
class TypeRow extends Button:
	const WIDTH := 730.0
	const NUMBERS: Array[Array] = [["Gebaut", "built", 330.0], ["Verloren", "lost", 415.0], ["Abschüsse", "kills", 505.0]]
	const BAR := 535.0

	var _row := {}
	var _most := 1
	var _color := Color.WHITE

	func _init(row: Dictionary, most: int, color: Color) -> void:
		_row = row
		_most = most
		_color = color
		custom_minimum_size = Vector2(WIDTH, 25)
		focus_mode = Control.FOCUS_NONE
		toggle_mode = true
		flat = true
		disabled = row.is_empty()

	func _draw() -> void:
		if button_pressed or is_hovered() and not disabled:
			draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, 0.12 if button_pressed else 0.05))
		var middle := size.y / 2.0
		CourseChart.write(self, Vector2(8.0, middle + 5.0), _row.get("name", "Typ"), Color.WHITE if _row else MUTED, 15 if _row else 13)
		for column in NUMBERS:
			var text: String = (str(_row[column[1]]) if _row[column[1]] > 0 else "–") if _row else column[0]
			CourseChart.write(self, Vector2(column[2], middle + 5.0), text, Color.WHITE if _row and text != "–" else MUTED, 15 if _row else 13, 1.0)
		if _row.is_empty():
			CourseChart.write(self, Vector2(BAR, middle + 5.0), "Wert des Zerstörten", MUTED, 13)
		elif _row.worth > 0:
			Results.draw_bar(self, Vector2(BAR, middle), (WIDTH - BAR - 60.0) * _row.worth / _most, _color, Hud.format_number(_row.worth))


## Woher der Nachschub kam und wohin er ging, je Spieler eine Spalte. Alle Balken haben denselben Maßstab.
class LedgerTable extends Control:
	const LEFT := 190.0
	const LINE := 27.0

	var _report: MatchReport

	func show_report(report: MatchReport) -> void:
		_report = report
		queue_redraw()

	func _draw() -> void:
		if not _report:
			return
		var players := _report.titles.size()
		var width := (size.x - LEFT) / players
		for player in players:
			draw_rect(Rect2(LEFT + player * width, 6.0, 10.0, 10.0), Sides.color(player))
			CourseChart.write(self, Vector2(LEFT + player * width + 16.0, 16.0), _report.titles[player], Color.WHITE, 15 if players < 7 else 13)
		var most := 1
		for record in _report.records:
			for key: String in ["income", "spent"]:
				for value: int in record[key]:
					most = maxi(most, value)
		var y := LINE + 12.0
		for part: Array in [["Einnahmen", "income", _report.sources], ["Ausgaben", "spent", _report.expenses]]:
			y = _draw_part(y, part[0], part[1], part[2], width, most) + 12.0

	func _draw_part(y: float, title: String, key: String, names: PackedStringArray, width: float, most: int) -> float:
		var font := ActionButton.BOLD
		draw_string(font, Vector2(0.0, y + 5.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color.WHITE)
		for player in _report.records.size():
			var sum: int = Array(_report.records[player][key]).reduce(func(total: int, value: int) -> int: return total + value, 0)
			draw_string(font, Vector2(LEFT + player * width, y + 5.0), Hud.format_number(sum), HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color.WHITE)
		draw_line(Vector2(0.0, y + 13.0), Vector2(size.x, y + 13.0), Color(1, 1, 1, 0.13), 1.0)
		y += LINE
		for i in names.size():
			# Was in dieser Partie bei keinem vorkam, fehlt.
			if _report.records.all(func(record: Dictionary) -> bool: return record[key][i] == 0):
				continue
			CourseChart.write(self, Vector2(0.0, y + 5.0), names[i], MUTED, 15)
			for player in _report.records.size():
				var value: int = _report.records[player][key][i]
				var text := Hud.format_number(value) if value else "–"
				var left := LEFT + player * width
				if _report.records.size() > 4:
					# In schmalen Spalten steht die Zahl über dem Balken.
					CourseChart.write(self, Vector2(left, y + 3.0), text, Color.WHITE, 14)
					draw_rect(Rect2(left, y + 7.0, (width - 18.0) * value / most, 4.0), Sides.color(player))
				else:
					Results.draw_bar(self, Vector2(left, y), (width - 76.0) * value / most, Sides.color(player), text)
			y += LINE
		return y
