# SPDX-License-Identifier: GPL-3.0-or-later
class_name CareerPage
extends VBoxContainer
## Bilanz des Spielers über alle Partien, siehe `Career`.

const MUTED := Color(0.7, 0.75, 0.69)
const BAR := Color(0.62, 0.78, 0.55)
const PARTS: Array[Array] = [["factions", "Nach Nation"], ["foes", "Nach Gegner"], ["maps", "Nach Karte"]]
const MOST_UNITS := 10

var _career: Career
var _tiles := HBoxContainer.new()
var _left := VBoxContainer.new()
var _right := VBoxContainer.new()
var _empty := Menu.note("Hier steht nach deiner ersten beendeten Partie, wie du dich schlägst: Siege, Serien und deine erfolgreichsten Einheiten.")
var _halves := HBoxContainer.new()
var _erase := Button.new()


func _init() -> void:
	add_theme_constant_override("separation", 14)
	_tiles.add_theme_constant_override("separation", 10)
	add_child(_tiles)
	_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_empty)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_halves.add_theme_constant_override("separation", 34)
	_halves.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_halves)
	for half: VBoxContainer in [_left, _right]:
		half.add_theme_constant_override("separation", 2)
		half.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_halves.add_child(half)
	var foot := HBoxContainer.new()
	add_child(foot)
	var note := Menu.note("Es zählen Partien, die du bis zum Ende gespielt hast, jede einmal mit ihrem ersten Ergebnis.", 14)
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(note)
	_erase.focus_mode = Control.FOCUS_NONE
	_erase.pressed.connect(_on_erase)
	foot.add_child(_erase)


func fill() -> void:
	_career = Career.new()
	_erase.text = "Bilanz löschen"
	for box: Control in [_tiles, _left, _right]:
		Results.clear(box)
	var matches := _career.total("matches")
	_empty.visible = matches == 0
	_erase.visible = matches > 0
	if matches == 0:
		return
	var wins := _career.total("wins")
	var streak := _career.total("streak")
	var fastest := _career.total("fastest")
	_tile(Hud.format_number(matches), "Partie" if matches == 1 else "Partien")
	_tile("%d %%" % roundi(100.0 * wins / matches), "gewonnen, %d %s" % [wins, "Sieg" if wins == 1 else "Siege"])
	_tile(str(absi(streak)), ("Sieg" if streak == 1 else "Siege") + " in Folge" if streak > 0 else ("Niederlage" if streak == -1 else "Niederlagen") + " in Folge")
	_tile(str(_career.total("best_streak")), "längste Siegesserie")
	_tile(Briefing.clock(fastest) if fastest else "–", "schnellster Sieg")
	@warning_ignore("integer_division")
	_tile("%d:%02d h" % [_career.total("seconds") / 3600, _career.total("seconds") / 60 % 60], "gespielt")
	for part in PARTS:
		_left.add_child(Menu.heading(part[1], 18))
		for row in _career.group(part[0]):
			_left.add_child(ShareRow.new(row[0], row[1], row[2]))
		_left.add_child(_gap())
	_right.add_child(Menu.heading("Deine erfolgreichsten Einheiten", 18))
	for row in _career.units().slice(0, MOST_UNITS):
		_right.add_child(_line(row[0], "%s zerstört" % Hud.format_number(row[4]), "%d gebaut, %d verloren, %d Abschüsse. Rechts steht der Wert des Zerstörten in Nachschub." % [row[1], row[2], row[3]]))
	_right.add_child(_gap())
	_right.add_child(Menu.heading("Insgesamt", 18))
	for fact: Array in [["Einheiten gebaut", "produced"], ["Nachschub eingenommen", "income"], ["Wert des Zerstörten", "worth"], ["Wert des Verlorenen", "lost_worth"]]:
		_right.add_child(_line(fact[0], Hud.format_number(_career.total(fact[1]))))


func _on_erase() -> void:
	if _erase.text == "Bilanz löschen":
		_erase.text = "Wirklich alles löschen?"
		return
	_career.clear()
	fill()


func _tile(value: String, text: String) -> void:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", -4)
	box.add_child(Menu.heading(value, 32))
	box.add_child(Menu.note(text, 14))
	_tiles.add_child(box)


func _gap() -> Control:
	var gap := Control.new()
	gap.custom_minimum_size.y = 10.0
	return gap


func _line(name: String, value: String, hint := "") -> Control:
	var line := HBoxContainer.new()
	line.tooltip_text = hint
	var title := Menu.note(name)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.clip_text = true
	line.add_child(title)
	var number := Label.new()
	number.text = value
	number.add_theme_font_size_override("font_size", 15)
	line.add_child(number)
	return line


## Name, Anteil der Siege als Balken und die Zahlen dazu
class ShareRow extends Control:
	const BEGIN := 0.44
	const END := 0.72

	var _name := ""
	var _matches := 0
	var _wins := 0

	func _init(name_: String, matches: int, wins: int) -> void:
		_name = name_
		_matches = matches
		_wins = wins
		custom_minimum_size.y = 24.0
		tooltip_text = "%d von %d Partien gewonnen" % [wins, matches]

	func _draw() -> void:
		var middle := size.y / 2.0
		var track := Rect2(size.x * BEGIN, middle - 4.0, size.x * (END - BEGIN), 8.0)
		draw_string(get_theme_default_font(), Vector2(0.0, middle + 5.0), _name, HORIZONTAL_ALIGNMENT_LEFT, track.position.x - 8.0, 15, MUTED)
		draw_rect(track, Color(1, 1, 1, 0.08))
		draw_rect(Rect2(track.position, Vector2(track.size.x * _wins / maxi(_matches, 1), 8.0)), BAR)
		CourseChart.write(self, Vector2(size.x, middle + 5.0), "%d von %d" % [_wins, _matches], Color.WHITE, 15, 1.0)
