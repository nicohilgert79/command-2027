# SPDX-License-Identifier: GPL-3.0-or-later
class_name Lobby
extends HBoxContainer
## Aufstellung eines Gefechts: links die Karten, in der Mitte die gewählte mit ihren Startplätzen, rechts je
## Platz ein Spieler mit Nation, Team, Startplatz und Farbe.
##
## Mit anderen Menschen ist die Seite zugleich der gemeinsame Raum. Dann bestimmt der Gastgeber, und seine Seite
## teilt jede Änderung den anderen mit. Ein Gast ändert nur seine eigene Zeile, und auch das ist ein Wunsch, den
## die Seite des Gastgebers prüft.

signal start_requested(map: String, seats: Array[Dictionary], terms: Dictionary)

const COUNTS: Array[int] = [0, 2, 3, 4, 6, 8]
## Wer auf einem Platz sitzt
enum { HUMAN = -1, FREE = -2, REMOVE = -3 }
## Stufe, mit der ein neuer Gegner beginnt
const MEDIUM := 2
## So viele Stufen kannte das Menü, bevor es sich ihre Zahl merkte.
const OLD_LEVELS := 3
const STANCES: Array[String] = [
	"Greift früh an und baut kaum Stellungen.", "Hält sich an keinen festen Plan.",
	"Baut Stellungen aus und kommt spät, dafür mit Übermacht.", "Ein schneller Trupp jagt Transporter, Fördertürme und Nachschubzentren.",
]

## Die Karte des Gastgebers liegt bei einem Gast so lange hier.
const RECEIVED := "user://empfangen.txt"

## Merkt sich die letzte Aufstellung. Bildskripte und Tests benutzen eine eigene Datei.
static var file := "user://gefecht.cfg"

## Je Platz `who` (HUMAN, FREE oder die Stufe des Computers), `stance` und `focus` (Spielweise des Computers, -1
## zufällig), `faction` (-1 zufällig), `team` (0 allein), `start` (-1 zufällig) und `color`. In einer Runde mit
## anderen ist `person` die Kennung des Menschen, sonst -1, dazu `name` und `ready`.
var seats: Array[Dictionary] = []
var rules := MatchRules.new()
## Die Runde, zu der dieser Raum gehört, oder null, wenn man allein spielt
var online: Online
var chat := Chat.new(false)

var _maps := VBoxContainer.new()
var _talk := VBoxContainer.new()
var _room := Menu.note("")
var _copy := Button.new()
var _presets := HBoxContainer.new()
var _is_starting := false
## Die Karte, die der Gastgeber geschickt hat. Sie steht nicht in der Liste, weil es dort nichts zu wählen gibt.
var _received: MapCard
## Aufstellung vom letzten Gefecht allein. Eine Runde mit anderen soll sie nicht überschreiben.
var _before: Array = []
var _cards: Array[MapCard] = []
var _card: MapCard
## Was die Zeilen gerade zeigen, siehe `_state`
var _shown := ""
## Die Zeilen sind veraltet, aber es ist noch eine Liste offen.
var _is_stale := false
var _group := ButtonGroup.new()
var _filter := 0
var _list := HFlowContainer.new()
var _filters := HBoxContainer.new()
var _preview := Control.new()
var _caption := Menu.heading("", 20)
var _description := Menu.note("")
var _table := GridContainer.new()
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


## Macht aus der Seite einen Raum für die Runde `round_of_others`, ohne eine wieder die Seite für ein Gefecht
## allein.
func enter(round_of_others: Online) -> void:
	online = round_of_others
	chat.clear()
	_talk.visible = online != null
	_maps.visible = not _is_guest()
	rules.locked = _is_guest()
	seats.clear()
	if not online:
		list_maps(_recall())
		return
	if online.is_host():
		var map := _recall()
		for i in seats.size():
			seats[i].who = HUMAN if i == 0 else FREE
		list_maps(map)
	else:
		_card = null
		for cell in _table.get_children():
			cell.queue_free()
		_caption.text = "Warte auf den Gastgeber …"
		_description.text = ""


func _is_guest() -> bool:
	return online != null and not online.is_host()


## Der eigene Platz
func _own_seat() -> int:
	if online:
		for i in seats.size():
			if seats[i].person == online.network.me():
				return i
		return -1
	return 0


## Verteilt alle, die da sind, auf die Plätze: zuerst auf freie, dann statt eines Computers.
func seat_people() -> void:
	if not online or not online.is_host() or not _card:
		return
	var people := online.network.people()
	var ids := people.map(func(person: Dictionary) -> int: return person.id)
	for seat in seats:
		if seat.person >= 0 and seat.person not in ids:
			seat.merge({who = FREE, person = -1, name = "", ready = false}, true)
	for person: Dictionary in people:
		var seat := _find(func(other: Dictionary) -> bool: return other.person == person.id)
		if not seat:
			seat = _find(func(other: Dictionary) -> bool: return other.who == FREE or other.who == HUMAN and other.person < 0)
		if not seat:
			seat = _find(func(other: Dictionary) -> bool: return other.who >= 0)
		if seat:
			seat.merge({who = HUMAN, person = person.id, name = person.name}, true)
	_refresh_if_changed()


func _find(wanted: Callable) -> Dictionary:
	var fitting := seats.filter(wanted)
	return fitting[0] if fitting else {}


## Ein Gast möchte seine Zeile ändern. Was jemand anders schon hat, bekommt er nicht.
func grant(person: int, wish: Dictionary) -> void:
	var index := seats.find_custom(func(seat: Dictionary) -> bool: return seat.person == person)
	if index < 0 or _is_starting:
		return
	var wanted := Online.clean_seats([wish])[0]
	var seat := seats[index]
	seat.ready = wanted.ready
	seat.faction = mini(wanted.faction, _factions.size() - 1)
	seat.team = wanted.team
	if not seats.any(func(other: Dictionary) -> bool: return other != seat and other.color == wanted.color):
		seat.color = wanted.color
	var holder := _find(func(other: Dictionary) -> bool: return other.start == wanted.start)
	if wanted.start < 0:
		seat.start = -1
	elif wanted.start < _card.places and (not holder or holder.person < 0):
		_take_start(index, wanted.start)
	_refresh()


## Der Gastgeber hat etwas geändert.
func follow(state: Dictionary) -> void:
	if not _is_guest() or not state.get("seats") is Array or not state.get("rules") is Dictionary:
		return
	seats = Online.clean_seats(state.seats)
	var values := {}
	for key: Variant in state.rules:
		if state.rules[key] is float:
			values[str(key)] = int(state.rules[key])
	rules.take(values)
	_refresh_if_changed()


## Die Karte des Gastgebers ist da.
func show_map(cells: String) -> void:
	if not _is_guest() or Landscapes.starts(cells).size() > Sides.MOST:
		return
	var copy := FileAccess.open(RECEIVED, FileAccess.WRITE)
	if copy:
		copy.store_string(cells)
		copy.close()
		if _received:
			_received.queue_free()
		_received = MapCard.new(RECEIVED, ButtonGroup.new())
		_received.hide()
		add_child(_received)
		_card = _received
		_describe_map()
		_refresh()


func _describe_map() -> void:
	_caption.text = "%s · %d Spieler" % [_card.notes.name.left(40), _card.places]
	_description.text = _card.notes.text.left(240)


## Liest alle Karten neu ein, zum Beispiel nach dem Bau einer eigenen.
func list_maps(wanted := "") -> void:
	if _is_guest():
		return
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
	if _is_stale and not _has_open_list():
		_refresh()
	if online:
		_show_room()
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
			person = seat.get("person", -1), name = seat.get("name", ""),
		})
	return result


func _plays(seat: Dictionary) -> bool:
	return seat.who != FREE


func _add_maps() -> void:
	var side := VBoxContainer.new()
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side.size_flags_stretch_ratio = 1.4
	side.custom_minimum_size.x = MapCard.SIZE.x + 12.0
	side.add_theme_constant_override("separation", 10)
	add_child(side)
	var column := _maps
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.size_flags_stretch_ratio = 1.6
	side.add_child(column)
	_add_talk(side)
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


## Womit andere hereinfinden, und das Gespräch
func _add_talk(side: VBoxContainer) -> void:
	_talk.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_talk.add_theme_constant_override("separation", 6)
	side.add_child(_talk)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 8)
	_talk.add_child(line)
	_room.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_room.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(_room)
	_copy.text = "Kopieren"
	_copy.focus_mode = Control.FOCUS_NONE
	_copy.pressed.connect(func() -> void: DisplayServer.clipboard_set(online.network.room().code))
	line.add_child(_copy)
	chat.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_talk.add_child(chat)
	_talk.hide()


func _show_room() -> void:
	var room := online.network.room()
	_copy.visible = room.get("state") == "open"
	if room.is_empty():
		_room.text = "Du bist Gast. Der Gastgeber bestimmt Karte und Regeln und beginnt."
		return
	var addresses := Online.addresses()
	var text := "Andere in deinem Netz finden diese Runde unter „Mehrspieler“"
	text += ", sonst über %s:%d." % [addresses[0], room.port] if addresses else "."
	match room.state:
		"asking":
			text = "Der Raumcode kommt gleich. " + text
		"open":
			text = "Raumcode für das Internet: %s %s\n%s" % [room.code.left(3), room.code.substr(3), text]
		"unreachable":
			text = "Der Vermittlungsserver antwortet nicht, darum gibt es gerade keinen Raumcode. " + text
	_room.text = text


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
	var line := _presets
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
	column.add_child(HSeparator.new())
	column.add_child(rules)
	rules.changed.connect(func() -> void:
		if online:
			_refresh())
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
	_describe_map()
	_seat()
	if online:
		online.share_map(card.cells, card.notes.name, card.places)
		seat_people()
	else:
		_refresh()


## Passt die Plätze an die Karte an. Wer schon da ist, bleibt, solange es seinen Startplatz gibt.
func _seat() -> void:
	# Menschen bleiben, auch wenn weiter oben ein Computer oder niemand sitzt.
	while online and seats.size() > _card.places:
		var spare := seats.rfind_custom(func(seat: Dictionary) -> bool: return seat.person < 0)
		seats.remove_at(spare if spare >= 0 else seats.size() - 1)
	seats = seats.slice(0, _card.places)
	for seat in seats:
		if seat.start >= _card.places:
			seat.start = -1
	while seats.size() < _card.places:
		var starts := seats.map(func(seat: Dictionary) -> int: return seat.start)
		var colors := seats.map(func(seat: Dictionary) -> int: return seat.color)
		var free := range(_card.places).filter(func(place: int) -> bool: return place not in starts)
		seats.append({
			person = -1, name = "", ready = false,
			who = HUMAN if seats.is_empty() else FREE if online else MEDIUM, stance = -1, focus = -1, faction = 1 if seats.is_empty() else -1, team = 0,
			start = free[0], color = range(Sides.MOST).filter(func(hue: int) -> bool: return hue not in colors)[0],
		})


## Der Gastgeber hört alle zwei Sekunden, wer da ist. Meist hat sich dabei nur die Laufzeit geändert.
func _refresh_if_changed() -> void:
	if _state() != _shown:
		_refresh()


## Alles, wovon die Zeilen abhängen
func _state() -> String:
	var people := online.network.people().map(func(person: Dictionary) -> Array: return [person.id, person.name]) if online else []
	return JSON.stringify([seats, rules.values, people, _card.map if _card else ""])


func _has_open_list() -> bool:
	return _table.get_children().any(func(cell: Node) -> bool:
		return (cell is OptionButton or cell is MenuButton) and cell.get_popup().visible)


## Baut die Zeilen neu auf. Ist gerade eine Liste offen, wartet das, sonst ginge sie mitten in der Auswahl zu.
func _refresh() -> void:
	if _card and online and online.is_host():
		online.share_lobby({seats = seats, rules = rules.values})
	_is_stale = _has_open_list()
	if _is_stale:
		return
	_shown = _state()
	for cell in _table.get_children():
		_table.remove_child(cell)
		cell.queue_free()
	if not _card:
		return
	for title: String in ["", "Spieler", "Spielweise", "Nation", "Team", "Start"]:
		_table.add_child(Menu.note(title, 14))
	for i in seats.size():
		_add_row(i)
	var own_index := _own_seat()
	var own := seats[own_index] if own_index >= 0 else {faction = -1}
	_portrait.texture = _pictures[own.faction] if own.faction >= 0 else null
	_portrait.visible = own.faction >= 0
	_nation.text = "%s: %s" % [_factions[own.faction], Briefing.FACTIONS[own.faction].text] if own.faction >= 0 else "Deine Nation wird ausgelost."
	_problem.text = _find_problem()
	_problem.visible = not _problem.text.is_empty()
	_start.disabled = _problem.visible
	_presets.visible = not _is_guest()
	if _is_guest():
		var is_ready: bool = own.get("ready", false)
		_start.text = "Bereit – warte auf den Gastgeber" if is_ready else "Ich bin bereit"
		_start.disabled = own_index < 0
	_preview.queue_redraw()


func _find_problem() -> String:
	var players := seats.filter(_plays)
	if online:
		var people := online.network.people()
		var standing := people.filter(func(person: Dictionary) -> bool: return not _find(func(seat: Dictionary) -> bool: return seat.person == person.id))
		if standing:
			return "Auf dieser Karte ist kein Platz für %s." % ", ".join(PackedStringArray(standing.map(func(person: Dictionary) -> String: return person.name)))
		var late := seats.filter(func(seat: Dictionary) -> bool: return seat.person > 0 and not seat.ready)
		if late and not _is_guest():
			return "Noch nicht bereit: %s" % ", ".join(PackedStringArray(late.map(func(seat: Dictionary) -> String: return seat.name)))
	if players.size() < 2:
		return "Es fehlt ein Gegner."
	var team: int = players[0].team
	if team > 0 and players.all(func(seat: Dictionary) -> bool: return seat.team == team):
		return "Alle sind im selben Team."
	return ""


func _add_row(index: int) -> void:
	# Nur zum Anzeigen. Bis jemand wählt, kann der Gastgeber die Plätze schon neu geschickt haben.
	var seat := seats[index]
	var is_mine := index == _own_seat()
	var swatch := Button.new()
	swatch.custom_minimum_size = Vector2(30, 30)
	swatch.tooltip_text = "%s. Ein Klick wechselt die Farbe." % Sides.swatch_name(seat.color)
	swatch.focus_mode = Control.FOCUS_NONE
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Sides.swatch(seat.color).lightened(0.2 if state == "hover" else 0.0)
		style.set_corner_radius_all(3)
		swatch.add_theme_stylebox_override(state, style)
	swatch.pressed.connect(_next_color.bind(index))
	swatch.disabled = _is_guest() and not is_mine
	_table.add_child(swatch)

	var who := _choice(136, func(id: int) -> void:
		if id == REMOVE:
			online.network.remove(seat.person)
		else:
			seats[index].who = id)
	who.disabled = _is_guest() or online != null and is_mine
	if seat.get("person", -1) >= 0:
		who.add_item("%s%s" % [seat.name, "  ✓" if seat.ready else ""])
		who.set_item_metadata(0, HUMAN)
		if not is_mine:
			who.add_item("Ausschließen")
			who.set_item_metadata(1, REMOVE)
	elif index == 0 and not online:
		who.add_item("Du", 0)
		who.set_item_metadata(0, HUMAN)
	else:
		who.add_item("Offen" if online else "Frei", 0)
		who.set_item_metadata(0, FREE)
	for level in _levels.size() if seat.get("person", -1) < 0 else 0:
		who.add_item("Computer: %s" % _levels[level] if index == 0 else _levels[level])
		who.set_item_metadata(level + 1, level)
	who.tooltip_text = "Wenn hier ein Computer spielt, schaust du zu." if index == 0 else "Stärke des Computers"
	if online:
		who.tooltip_text = "Auf offene Plätze kommt, wer beitritt. Bleiben sie leer, spielt dort niemand."
	who.tooltip_text += "\nBis „Elite“ spielt er nach denselben Regeln wie du. Nur „Übermacht“ bekommt mehr Nachschub."
	_pick(who, seat.who)
	var is_free: bool = seat.who == FREE
	_add_strategy(seat)

	var nation := _choice(138, func(id: int) -> void: seats[index].faction = id)
	nation.add_item("Zufällig")
	nation.set_item_metadata(0, -1)
	for faction in _factions.size():
		nation.add_icon_item(Briefing.FACTIONS[faction].flag, _factions[faction])
		nation.set_item_metadata(faction + 1, faction)
	_pick(nation, seat.faction)

	var team := _choice(70, func(id: int) -> void: seats[index].team = id)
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
		choice.disabled = is_free or _is_guest() and not is_mine


## Haltung und Schwerpunkt des Computers in einem Menü, das beim Wählen offen bleibt
func _add_strategy(seat: Dictionary) -> void:
	var button := MenuButton.new()
	button.flat = false
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size.x = 172
	button.clip_text = true
	button.add_theme_font_size_override("font_size", 15)
	button.disabled = seat.who < 0 or _is_guest()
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
		button.text = strategy_title(seat)
		if online:
			online.share_lobby({seats = seats, rules = rules.values}))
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
		_changed())
	_table.add_child(choice)
	return choice


## Der Spieler hat etwas gewählt. Ein Gast bittet damit nur darum.
func _changed() -> void:
	if _is_guest():
		var own := _own_seat()
		if own >= 0:
			var seat := seats[own]
			online.network.wish(JSON.stringify({faction = seat.faction, team = seat.team, start = seat.start, color = seat.color, ready = seat.ready}))
	else:
		_refresh()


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
			_changed()
			return
	if _is_guest():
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
	var first := maxi(ring.find(seats[maxi(_own_seat(), 0)].start), 0)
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
	if not _card:
		return
	var colors: Array[Color] = []
	for place in _card.places:
		var color := MapSketch.FREE
		for seat in seats:
			if seat.start == place and _plays(seat):
				color = Sides.swatch(seat.color)
		colors.append(color)
	_card.sketch().draw(_preview, Rect2(Vector2.ZERO, _preview.size), Color.WHITE, colors, 12.0)


func _on_preview_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if not button or not button.pressed or button.button_index != MOUSE_BUTTON_LEFT or not _card or _own_seat() < 0:
		return
	var place := _card.sketch().place_in(Rect2(Vector2.ZERO, _preview.size))
	for i in _card.sketch().starts.size():
		if button.position.distance_to(place.position + _card.sketch().starts[i] * place.size) < 18.0:
			_take_start(_own_seat(), i)
			_changed()


func _request_start() -> void:
	if _is_guest():
		seats[_own_seat()].ready = not seats[_own_seat()].ready
		_changed()
		return
	_is_starting = true
	# Große Karten brauchen einige Sekunden. Das soll dastehen, bevor das Bild so lange stillsteht.
	_start.text = "Karte wird aufgebaut …"
	_start.disabled = true
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
	var memory := ConfigFile.new()
	memory.set_value("gefecht", "karte", _card.map)
	memory.set_value("gefecht", "plaetze", seats if not online else _before)
	memory.set_value("gefecht", "stufen", _levels.size())
	memory.set_value("gefecht", "regeln", rules.values)
	memory.save(file)
	start_requested.emit(_card.map, resolve(), rules.resolve())
	_is_starting = false
	_start.text = "Gefecht beginnen"
	_start.disabled = _problem.visible


## Nach einer Partie treffen sich alle wieder hier. Bereit ist dann noch niemand.
func regroup() -> void:
	for seat in seats:
		seat.ready = false
	if online and online.is_host():
		seat_people()
	else:
		_changed()


## Holt die letzte Aufstellung zurück und nennt ihre Karte. Passt etwas nicht, bleibt es bei der Vorgabe.
func _recall() -> String:
	var memory := ConfigFile.new()
	if memory.load(file) != OK:
		return ""
	# Bis Ende 2026 war nur der Nachschub wählbar.
	var before_rules: Variant = memory.get_value("gefecht", "regeln", {supplies = memory.get_value("gefecht", "nachschub", 1)})
	if before_rules is Dictionary:
		rules.take(before_rules)
	var map: String = memory.get_value("gefecht", "karte", "")
	var before: Array = memory.get_value("gefecht", "plaetze", [])
	_before = before.duplicate(true)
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
		seat.merge({person = -1, name = "", ready = false}, true)
		if colors.has(seat.color) or seat.start >= 0 and starts.has(seat.start):
			seats.clear()
			return map
		colors[seat.color] = true
		starts[seat.start] = true
		seats.append(seat)
	return map
