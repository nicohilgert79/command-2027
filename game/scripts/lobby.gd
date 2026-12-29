# SPDX-License-Identifier: GPL-3.0-or-later
class_name Lobby
extends HBoxContainer
## Aufstellung eines Gefechts: links die Karten, in der Mitte die gewählte mit ihren Startplätzen, rechts je
## Platz ein Spieler mit Nation, Team, Startplatz und Farbe.

signal start_requested(map: String, seats: Array[Dictionary], supplies: int)

const COUNTS: Array[int] = [0, 2, 3, 4, 6, 8]
const SUPPLIES: Array[int] = [4000, 8000, 16000, 40000]
const SUPPLY_NAMES: Array[String] = ["Knapp", "Normal", "Reichlich", "Überfluss"]
## Wer auf einem Platz sitzt
enum { HUMAN = -1, FREE = -2 }
## Stufe, mit der ein neuer Gegner beginnt
const MEDIUM := 2
## So viele Stufen kannte das Menü, bevor es sich ihre Zahl merkte.
const OLD_LEVELS := 3
const STANCES: Array[String] = [
	"Greift früh an und baut kaum Stellungen.", "Hält sich an keinen festen Plan.",
	"Baut Stellungen aus und kommt spät, dafür mit Übermacht.", "Ein schneller Trupp jagt Transporter, Fördertürme und Nachschubzentren.",
]

## Merkt sich die letzte Aufstellung. Bildskripte und Tests benutzen eine eigene Datei.
static var file := "user://gefecht.cfg"

## Je Platz `who` (HUMAN, FREE oder die Stufe des Computers), `stance` und `focus` (Spielweise des Computers, -1
## zufällig), `faction` (-1 zufällig), `team` (0 allein), `start` (-1 zufällig) und `color`
var seats: Array[Dictionary] = []
var supplies := 1

var _cards: Array[MapCard] = []
var _card: MapCard
var _group := ButtonGroup.new()
var _filter := 0
var _list := HFlowContainer.new()
var _filters := HBoxContainer.new()
var _preview := Control.new()
var _caption := Menu.heading("", 20)
var _description := Menu.note("")
var _table := GridContainer.new()
var _money := OptionButton.new()
var _problem := Menu.note("")
var _start := Menu.big_button("Gefecht beginnen")
var _portrait := TextureRect.new()
var _nation := Menu.note("")
var _factions := PackedStringArray()
var _levels := PackedStringArray()
var _stances := PackedStringArray()
var _focuses := PackedStringArray()
var _pictures: Array[Texture2D] = []


func _init() -> void:
	add_theme_constant_override("separation", 14)
	_add_maps()
	_add_preview()
	_add_seats()
	visibility_changed.connect(func() -> void: set_process(is_visible_in_tree()))


## `pictures` zeigt je Fraktion ein typisches Fahrzeug, die Namen stammen aus `simulation`.
func fill(simulation: RtsSimulation, pictures: Array[Texture2D]) -> void:
	_factions = simulation.faction_names()
	_levels = simulation.difficulty_names()
	_stances = simulation.stance_names()
	_focuses = simulation.focus_names()
	_pictures = pictures
	list_maps(_recall())


## Liest alle Karten neu ein, zum Beispiel nach dem Bau einer eigenen.
func list_maps(wanted := "") -> void:
	if wanted.is_empty() and _card:
		wanted = _card.map
	for card in _cards:
		card.queue_free()
	_cards.clear()
	_card = null
	for map in Landscapes.all():
		var card := MapCard.new(map, _group)
		card.pressed.connect(_choose.bind(card))
		_list.add_child(card)
		_cards.append(card)
		if map == wanted:
			_card = card
	_choose(_card if _card else _cards[0])
	_apply_filter()


## Zeichnet je Bild höchstens eine Übersicht, damit die Seite sofort aufgeht.
func _process(_delta: float) -> void:
	for card in _cards:
		if card.visible and not card.has_sketch():
			card.sketch()
			return


## Bringt die Plätze in die Form, die `RtsSimulation.start` braucht: ohne freie, Zufälliges ausgewürfelt.
func resolve() -> Array[Dictionary]:
	var taken := seats.filter(_plays).map(func(seat: Dictionary) -> int: return seat.start)
	var open: Array = range(_card.places).filter(func(place: int) -> bool: return place not in taken)
	open.shuffle()
	# Der Zufall mischt die Nationen: Erst wenn alle dabei sind, kommt eine zum zweiten Mal.
	var nations: Array[int] = []
	var result: Array[Dictionary] = []
	for seat in seats.filter(_plays):
		if nations.is_empty():
			nations.assign(range(_factions.size()))
			nations.shuffle()
		result.append({
			faction = seat.faction if seat.faction >= 0 else nations.pop_back(),
			team = seat.team, start = seat.start if seat.start >= 0 else open.pop_back(),
			computer = seat.who, stance = seat.stance, focus = seat.focus, color = seat.color,
		})
	return result


func _plays(seat: Dictionary) -> bool:
	return seat.who != FREE


func _add_maps() -> void:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_stretch_ratio = 1.4
	add_child(column)
	column.add_child(_filters)
	_filters.add_theme_constant_override("separation", 4)
	var choice := ButtonGroup.new()
	for count in COUNTS:
		var button := Button.new()
		button.text = str(count) if count else "Alle"
		button.tooltip_text = "Karten für %d Spieler" % count if count else "Alle Karten"
		button.toggle_mode = true
		button.button_group = choice
		button.button_pressed = count == 0
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(func() -> void:
			_filter = count
			_apply_filter())
		_filters.add_child(button)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.x = MapCard.SIZE.x + 12.0
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("h_separation", 8)
	_list.add_theme_constant_override("v_separation", 8)
	scroll.add_child(_list)


func _add_preview() -> void:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.custom_minimum_size.x = 270
	add_child(column)
	column.add_child(_caption)
	_description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_description.custom_minimum_size.y = 62
	column.add_child(_description)
	_preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_preview.custom_minimum_size.y = 240
	_preview.tooltip_text = "Ein Klick auf eine Nummer setzt dich dorthin."
	_preview.draw.connect(_draw_preview)
	_preview.gui_input.connect(_on_preview_input)
	column.add_child(_preview)


func _add_seats() -> void:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	add_child(column)
	_table.columns = 6
	_table.add_theme_constant_override("h_separation", 6)
	_table.add_theme_constant_override("v_separation", 5)
	column.add_child(_table)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 6)
	column.add_child(line)
	line.add_child(Menu.note("Teams:"))
	for preset: Array in [["Jeder für sich", _set_teams.bind(func(_i: int) -> int: return 0)], ["Zwei Teams", _split], ["Alle gegen mich", _set_teams.bind(func(i: int) -> int: return 1 if i == 0 else 2)]]:
		var button := Button.new()
		button.text = preset[0]
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_size_override("font_size", 15)
		button.pressed.connect(preset[1])
		line.add_child(button)
	var money := HBoxContainer.new()
	money.add_theme_constant_override("separation", 6)
	column.add_child(money)
	money.add_child(Menu.note("Nachschub zu Beginn:"))
	for i in SUPPLIES.size():
		_money.add_item("%s (%s)" % [SUPPLY_NAMES[i], Hud.format_number(SUPPLIES[i])])
	_money.focus_mode = Control.FOCUS_NONE
	_money.item_selected.connect(func(index: int) -> void: supplies = index)
	money.add_child(_money)
	var info := HBoxContainer.new()
	info.add_theme_constant_override("separation", 10)
	info.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(info)
	_portrait.custom_minimum_size = Vector2(112, 76)
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_portrait.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_portrait.clip_contents = true
	info.add_child(_portrait)
	_nation.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_nation.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_nation.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	info.add_child(_nation)
	_problem.add_theme_color_override("font_color", Hud.BAD)
	column.add_child(_problem)
	_start.pressed.connect(_request_start)
	column.add_child(_start)


func _apply_filter() -> void:
	for card in _cards:
		card.visible = _filter == 0 or card.places == _filter


func _choose(card: MapCard) -> void:
	_card = card
	card.button_pressed = true
	_caption.text = "%s · %d Spieler" % [card.notes.name, card.places]
	_description.text = card.notes.text
	_seat()
	_refresh()


## Passt die Plätze an die Karte an. Wer schon da ist, bleibt, solange es seinen Startplatz gibt.
func _seat() -> void:
	seats = seats.slice(0, _card.places)
	for seat in seats:
		if seat.start >= _card.places:
			seat.start = -1
	while seats.size() < _card.places:
		var starts := seats.map(func(seat: Dictionary) -> int: return seat.start)
		var colors := seats.map(func(seat: Dictionary) -> int: return seat.color)
		var free := range(_card.places).filter(func(place: int) -> bool: return place not in starts)
		seats.append({
			who = HUMAN if seats.is_empty() else MEDIUM, stance = -1, focus = -1, faction = 1 if seats.is_empty() else -1, team = 0,
			start = free[0], color = range(Sides.MOST).filter(func(hue: int) -> bool: return hue not in colors)[0],
		})


func _refresh() -> void:
	for cell in _table.get_children():
		_table.remove_child(cell)
		cell.queue_free()
	for title: String in ["", "Spieler", "Spielweise", "Nation", "Team", "Start"]:
		_table.add_child(Menu.note(title, 14))
	for i in seats.size():
		_add_row(i)
	_money.select(supplies)
	var own := seats[0]
	_portrait.texture = _pictures[own.faction] if own.faction >= 0 else null
	_portrait.visible = own.faction >= 0
	_nation.text = "%s: %s" % [_factions[own.faction], Briefing.FACTIONS[own.faction].text] if own.faction >= 0 else "Deine Nation wird ausgelost."
	_problem.text = _find_problem()
	_problem.visible = not _problem.text.is_empty()
	_start.disabled = _problem.visible
	_preview.queue_redraw()


func _find_problem() -> String:
	var players := seats.filter(_plays)
	if players.size() < 2:
		return "Es fehlt ein Gegner."
	var team: int = players[0].team
	if team > 0 and players.all(func(seat: Dictionary) -> bool: return seat.team == team):
		return "Alle sind im selben Team."
	return ""


func _add_row(index: int) -> void:
	var seat := seats[index]
	var swatch := Button.new()
	swatch.custom_minimum_size = Vector2(30, 30)
	swatch.tooltip_text = "%s. Ein Klick wechselt die Farbe." % Sides.COLOR_NAMES[seat.color]
	swatch.focus_mode = Control.FOCUS_NONE
	for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Sides.COLORS[seat.color].lightened(0.2 if state == "hover" else 0.0)
		style.set_corner_radius_all(3)
		swatch.add_theme_stylebox_override(state, style)
	swatch.pressed.connect(_next_color.bind(index))
	_table.add_child(swatch)

	var who := _choice(136, func(id: int) -> void: seat.who = id)
	if index == 0:
		who.add_item("Du", 0)
		who.set_item_metadata(0, HUMAN)
	else:
		who.add_item("Frei", 0)
		who.set_item_metadata(0, FREE)
	for level in _levels.size():
		who.add_item("Computer: %s" % _levels[level] if index == 0 else _levels[level])
		who.set_item_metadata(level + 1, level)
	who.tooltip_text = "Wenn hier ein Computer spielt, schaust du zu." if index == 0 else "Stärke des Computers"
	who.tooltip_text += "\nBis „Elite“ spielt er nach denselben Regeln wie du. Nur „Übermacht“ bekommt mehr Nachschub."
	_pick(who, seat.who)
	var is_free: bool = seat.who == FREE
	_add_strategy(seat)

	var nation := _choice(128, func(id: int) -> void: seat.faction = id)
	nation.add_item("Zufällig")
	nation.set_item_metadata(0, -1)
	for faction in _factions.size():
		nation.add_icon_item(Briefing.FACTIONS[faction].flag, _factions[faction])
		nation.set_item_metadata(faction + 1, faction)
	_pick(nation, seat.faction)

	var team := _choice(70, func(id: int) -> void: seat.team = id)
	for number in 5:
		team.add_item(str(number) if number else "–")
		team.set_item_metadata(number, number)
	team.tooltip_text = "Wer im selben Team ist, teilt Sicht und Sieg. „–“ kämpft allein."
	_pick(team, seat.team)

	var start := _choice(62, func(id: int) -> void: _take_start(index, id))
	start.add_item("?")
	start.set_item_metadata(0, -1)
	for place in _card.places:
		start.add_item(str(place + 1))
		start.set_item_metadata(place + 1, place)
	start.tooltip_text = "Startplatz auf der Karte, „?“ wird ausgelost"
	_pick(start, seat.start)
	for choice: OptionButton in [nation, team, start]:
		choice.disabled = is_free


## Haltung und Schwerpunkt des Computers in einem Menü, das beim Wählen offen bleibt
func _add_strategy(seat: Dictionary) -> void:
	var button := MenuButton.new()
	button.flat = false
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size.x = 172
	button.clip_text = true
	button.add_theme_font_size_override("font_size", 15)
	button.disabled = seat.who < 0
	button.tooltip_text = "Haltung und Schwerpunkt des Computers. Geht der Plan nicht auf, ändert er ihn ab „Mittel“ von selbst."
	button.text = strategy_title(seat)
	var popup := button.get_popup()
	popup.hide_on_checkable_item_selection = false
	for part: Array in [["stance", "Haltung", _stances], ["focus", "Schwerpunkt", _focuses]]:
		popup.add_separator(part[1])
		for value in range(-1, part[2].size()):
			popup.add_radio_check_item(part[2][value] if value >= 0 else "Zufällig")
			var item := popup.item_count - 1
			popup.set_item_metadata(item, [part[0], value])
			popup.set_item_checked(item, seat[part[0]] == value)
			if part[0] == "stance" and value >= 0:
				popup.set_item_tooltip(item, STANCES[value])
	popup.index_pressed.connect(func(item: int) -> void:
		var choice: Array = popup.get_item_metadata(item)
		seat[choice[0]] = choice[1]
		for other in popup.item_count:
			var meta: Variant = popup.get_item_metadata(other)
			if meta is Array and meta[0] == choice[0]:
				popup.set_item_checked(other, other == item)
		button.text = strategy_title(seat))
	_table.add_child(button)


func strategy_title(seat: Dictionary) -> String:
	if seat.who < 0:
		return "–"
	var parts := PackedStringArray()
	if seat.stance >= 0:
		parts.append(_stances[seat.stance])
	if seat.focus >= 0:
		parts.append(_focuses[seat.focus])
	return " · ".join(parts) if parts else "Zufällig"


func _choice(width: float, action: Callable) -> OptionButton:
	var choice := OptionButton.new()
	choice.custom_minimum_size.x = width
	choice.focus_mode = Control.FOCUS_NONE
	choice.add_theme_font_size_override("font_size", 15)
	choice.clip_text = true
	choice.fit_to_longest_item = false
	choice.item_selected.connect(func(item: int) -> void:
		action.call(choice.get_item_metadata(item))
		_refresh())
	_table.add_child(choice)
	return choice


func _pick(choice: OptionButton, value: int) -> void:
	for item in choice.item_count:
		if choice.get_item_metadata(item) == value:
			choice.select(item)


## Wer schon dort sitzt, bekommt dafür den alten Platz.
func _take_start(index: int, place: int) -> void:
	for seat in seats:
		if place >= 0 and seat.start == place:
			seat.start = seats[index].start
	seats[index].start = place


func _next_color(index: int) -> void:
	var taken := seats.map(func(seat: Dictionary) -> int: return seat.color)
	for step in range(1, Sides.MOST):
		var hue: int = (seats[index].color + step) % Sides.MOST
		if hue not in taken:
			seats[index].color = hue
			_refresh()
			return
	# Alle Farben sind vergeben: mit dem nächsten tauschen
	var other := (index + 1) % seats.size()
	var hue: int = seats[index].color
	seats[index].color = seats[other].color
	seats[other].color = hue
	_refresh()


func _set_teams(rule: Callable) -> void:
	for i in seats.size():
		seats[i].team = rule.call(i)
	_refresh()


## Zwei Teams, deren Spieler nebeneinander beginnen. Der eigene Startplatz bleibt.
func _split() -> void:
	var cells := Landscapes.starts(Landscapes.read(_card.map))
	var rows := Landscapes.rows(Landscapes.read(_card.map))
	var middle := Vector2(rows[0].length(), rows.size()) / 2.0
	var ring := range(_card.places)
	ring.sort_custom(func(a: int, b: int) -> bool: return (Vector2(cells[a]) - middle).angle() < (Vector2(cells[b]) - middle).angle())
	var first := maxi(ring.find(seats[0].start), 0)
	var playing := seats.filter(_plays)
	var taken: Array[int] = []
	for i in playing.size():
		# Das zweite Team sitzt dem ersten genau gegenüber.
		@warning_ignore("integer_division")
		var step := i / 2 + (ceili(ring.size() / 2.0) if i % 2 else 0)
		playing[i].team = i % 2 + 1
		playing[i].start = ring[(first + step) % ring.size()]
		taken.append(playing[i].start)
	var left := ring.filter(func(place: int) -> bool: return place not in taken)
	for seat in seats:
		if seat not in playing:
			seat.start = left.pop_back()
	_refresh()


func _draw_preview() -> void:
	var colors: Array[Color] = []
	for place in _card.places:
		var color := MapSketch.FREE
		for seat in seats:
			if seat.start == place and _plays(seat):
				color = Sides.COLORS[seat.color]
		colors.append(color)
	_card.sketch().draw(_preview, Rect2(Vector2.ZERO, _preview.size), Color.WHITE, colors, 12.0)


func _on_preview_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if not button or not button.pressed or button.button_index != MOUSE_BUTTON_LEFT:
		return
	var place := _card.sketch().place_in(Rect2(Vector2.ZERO, _preview.size))
	for i in _card.sketch().starts.size():
		if button.position.distance_to(place.position + _card.sketch().starts[i] * place.size) < 18.0:
			_take_start(0, i)
			_refresh()


func _request_start() -> void:
	# Große Karten brauchen einige Sekunden. Das soll dastehen, bevor das Bild so lange stillsteht.
	_start.text = "Karte wird aufgebaut …"
	_start.disabled = true
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
	var memory := ConfigFile.new()
	memory.set_value("gefecht", "karte", _card.map)
	memory.set_value("gefecht", "plaetze", seats)
	memory.set_value("gefecht", "stufen", _levels.size())
	memory.set_value("gefecht", "nachschub", supplies)
	memory.save(file)
	start_requested.emit(_card.map, resolve(), SUPPLIES[supplies])
	_start.text = "Gefecht beginnen"
	_start.disabled = _problem.visible


## Holt die letzte Aufstellung zurück und nennt ihre Karte. Passt etwas nicht, bleibt es bei der Vorgabe.
func _recall() -> String:
	var memory := ConfigFile.new()
	if memory.load(file) != OK:
		return ""
	supplies = clampi(memory.get_value("gefecht", "nachschub", supplies), 0, SUPPLIES.size() - 1)
	var map: String = memory.get_value("gefecht", "karte", "")
	var before: Array = memory.get_value("gefecht", "plaetze", [])
	# Früher gab es nur Leicht, Mittel und Schwer. Heute kommt Rekrut davor.
	var shift := 1 if memory.get_value("gefecht", "stufen", OLD_LEVELS) == OLD_LEVELS else 0
	var colors := {}
	var starts := {}
	for i in mini(before.size(), Sides.MOST):
		var seat: Variant = before[i]
		if not seat is Dictionary or not seat.has_all(["who", "faction", "team", "start", "color"]):
			return map
		if seat.who >= 0:
			seat.who += shift
		seat.who = clampi(seat.who, HUMAN if i == 0 else FREE, _levels.size() - 1)
		if i > 0 and seat.who == HUMAN:
			seat.who = MEDIUM
		seat.stance = clampi(seat.get("stance", -1), -1, _stances.size() - 1)
		seat.focus = clampi(seat.get("focus", -1), -1, _focuses.size() - 1)
		seat.faction = clampi(seat.faction, -1, _factions.size() - 1)
		seat.team = clampi(seat.team, 0, 4)
		seat.start = clampi(seat.start, -1, Sides.MOST - 1)
		seat.color = clampi(seat.color, 0, Sides.MOST - 1)
		if colors.has(seat.color) or seat.start >= 0 and starts.has(seat.start):
			seats.clear()
			return map
		colors[seat.color] = true
		starts[seat.start] = true
		seats.append(seat)
	return map
