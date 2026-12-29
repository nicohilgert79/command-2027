# SPDX-License-Identifier: GPL-3.0-or-later
class_name MatchRules
extends GridContainer
## Abmachungen für ein Gefecht, je Zeile zwei. Die Vorgaben ergeben das übliche Gefecht.

signal changed

const MINUTE := 60
## Kennung, Name, Hinweis, Vorgabe und was zur Wahl steht, jeweils Aufschrift und Wert. Außer `supplies` und
## `tempo` versteht `RtsSimulation.start` sie unter derselben Kennung.
const TOPICS: Array[Array] = [
	["supplies", "Nachschub", "Damit beginnt jeder.", 1,
		[["Knapp (4.000)", 4000], ["Normal (8.000)", 8000], ["Reichlich (16.000)", 16000], ["Überfluss (40.000)", 40000]]],
	["tempo", "Spieltempo", "Wie schnell alles abläuft, in Prozent", 2,
		[["Sehr langsam", 50], ["Langsam", 75], ["Normal", 100], ["Schnell", 125], ["Sehr schnell", 150], ["Doppelt", 200]]],
	["truce", "Frieden", "So lange kann niemand schießen oder zuschlagen. Bauen, erkunden und besetzen geht schon.", 0,
		[["Keiner", 0], ["2 Minuten", 2 * MINUTE], ["5 Minuten", 5 * MINUTE], ["10 Minuten", 10 * MINUTE], ["15 Minuten", 15 * MINUTE], ["20 Minuten", 20 * MINUTE]]],
	["limit", "Zeitlimit", "Danach siegt, wessen Team Gegner im höheren Wert zerstört hat.", 0,
		[["Keines", 0], ["15 Minuten", 15 * MINUTE], ["20 Minuten", 20 * MINUTE], ["30 Minuten", 30 * MINUTE], ["45 Minuten", 45 * MINUTE], ["60 Minuten", 60 * MINUTE]]],
	["goal", "Verloren hat", "Eine Kommandozentrale zählt, sobald sie fertig ist. Mit der letzten geht auch der Rest unter.", 0,
		[["wer nichts mehr hat", 0], ["wer keine Zentrale hat", 1]]],
	["disclosure", "Karte", "Getarntes bleibt immer verborgen, bis jemand nah genug ist.", 0,
		[["Unerkundet", 0], ["Gelände bekannt", 1], ["Ganz aufgedeckt", 2]]],
	["strikes", "Schläge", "Marschflugkörper, Raketenwerfer und Drohnenschwärme aus der Entwicklung", 0,
		[["Erlaubt", true], ["Keine", false]]],
]

## Gewählte Zeile je Kennung
var values: Dictionary[String, int] = {}
## Im Mehrspieler legt nur der Gastgeber die Regeln fest.
var locked := false:
	set(value):
		locked = value
		for choice: OptionButton in _choices.values():
			choice.disabled = value

var _choices: Dictionary[String, OptionButton] = {}


func _init() -> void:
	columns = 4
	add_theme_constant_override("h_separation", 8)
	add_theme_constant_override("v_separation", 6)
	for topic in TOPICS:
		values[topic[0]] = topic[3]
		var label := Menu.note(topic[1])
		label.tooltip_text = topic[2]
		label.mouse_filter = Control.MOUSE_FILTER_PASS
		add_child(label)
		var choice := OptionButton.new()
		choice.custom_minimum_size.x = 196
		choice.focus_mode = Control.FOCUS_NONE
		choice.tooltip_text = topic[2]
		choice.add_theme_font_size_override("font_size", 15)
		for option: Array in topic[4]:
			choice.add_item(option[0])
		choice.select(topic[3])
		choice.item_selected.connect(func(index: int) -> void:
			values[topic[0]] = index
			changed.emit())
		add_child(choice)
		_choices[topic[0]] = choice


## Übernimmt gemerkte oder empfangene Zeilen. Unbekanntes und Ungültiges bleibt weg.
func take(wanted: Dictionary) -> void:
	for topic in TOPICS:
		var index: Variant = wanted.get(topic[0], values[topic[0]])
		if index is int and index >= 0 and index < topic[4].size():
			values[topic[0]] = index
			_choices[topic[0]].select(index)


## Die Werte hinter den gewählten Zeilen
func resolve() -> Dictionary:
	var result := {}
	for topic in TOPICS:
		result[topic[0]] = topic[4][values[topic[0]]][1]
	return result


## Was vom üblichen Gefecht abweicht, zum Nachlesen
static func describe(terms: Dictionary) -> PackedStringArray:
	var lines := PackedStringArray()
	for topic in TOPICS:
		for index: int in topic[4].size():
			if topic[4][index][1] == terms.get(topic[0]) and index != topic[3]:
				lines.append("%s: %s" % [topic[1], topic[4][index][0]])
	return lines
