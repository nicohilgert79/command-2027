# SPDX-License-Identifier: GPL-3.0-or-later
class_name Keys
extends RefCounted
## Tastenbelegung. Jede Aktion hängt an der Lage einer Taste, beschriftet wird sie nach der Tastatur des
## Spielers. Dieselbe Taste darf zweierlei bedeuten, wenn nie beides zugleich in Frage kommt.

## Lagen, in denen eine Aktion gilt: Kampfeinheiten, Pioniere oder ein Gebäude ausgewählt, Bauplatz gesucht
const UNITS := 1
const WORKERS := 2
const BUILDING := 4
const PLACING := 8
const TROOPS := UNITS | WORKERS | PLACING
## Beim Bauen dreht dieselbe Taste zuerst das Gebäude.
const PLAYING := UNITS | WORKERS | BUILDING
const ALWAYS := 15

## Aktionen nach Themen: Kennung, Name, Vorgabe und Lagen
const TOPICS: Array[Dictionary] = [
	{title = "Kamera", actions = [
		[&"camera_up", "Nach oben", KEY_W, ALWAYS],
		[&"camera_down", "Nach unten", KEY_S, ALWAYS],
		[&"camera_left", "Nach links", KEY_A, ALWAYS],
		[&"camera_right", "Nach rechts", KEY_D, ALWAYS],
		[&"camera_turn_left", "Links drehen", KEY_Q, ALWAYS],
		[&"camera_turn_right", "Rechts drehen", KEY_E, ALWAYS],
		[&"show_alarm", "Zum letzten Angriff", KEY_SPACE, ALWAYS],
	]},
	{title = "Auswählen", actions = [
		[&"select_all", "Alle Kampfeinheiten", KEY_T, ALWAYS],
		[&"select_wings", "Alle Flugzeuge", KEY_F7, ALWAYS],
		[&"next_idle", "Nächster untätiger Arbeiter", KEY_TAB, ALWAYS],
	]},
	{title = "Führen", actions = [
		[&"order_attack_move", "Angriffsmarsch", KEY_F, TROOPS],
		[&"order_stop", "Halt", KEY_X, TROOPS],
		[&"hold", "Position halten", KEY_F2, TROOPS],
		[&"hold_fire", "Feuer einstellen", KEY_F3, TROOPS],
		[&"patrol", "Patrouille", KEY_F4, TROOPS],
		[&"escort", "Begleiten", KEY_F5, TROOPS],
		[&"retreat", "Rückzug", KEY_F6, TROOPS],
		[&"smoke", "Nebelwand", KEY_N, UNITS],
		[&"tend", "Auto-Reparatur", KEY_Z, TROOPS],
		[&"unload", "Aussteigen", KEY_P, PLAYING],
	]},
	{title = "Bauen und bestellen", actions = [
		[&"build_1", "Obere Reihe, Knopf 1", KEY_C, WORKERS | BUILDING | PLACING],
		[&"build_2", "Obere Reihe, Knopf 2", KEY_V, WORKERS | BUILDING | PLACING],
		[&"build_3", "Obere Reihe, Knopf 3", KEY_B, WORKERS | BUILDING | PLACING],
		[&"build_4", "Obere Reihe, Knopf 4", KEY_N, WORKERS | BUILDING | PLACING],
		[&"build_5", "Obere Reihe, Knopf 5", KEY_M, BUILDING],
		[&"build_6", "Untere Reihe, Knopf 1", KEY_G, WORKERS | BUILDING | PLACING],
		[&"build_7", "Untere Reihe, Knopf 2", KEY_H, WORKERS | BUILDING | PLACING],
		[&"build_8", "Untere Reihe, Knopf 3", KEY_J, WORKERS | BUILDING | PLACING],
		[&"build_9", "Untere Reihe, Knopf 4", KEY_K, WORKERS | BUILDING | PLACING],
		[&"build_10", "Untere Reihe, Knopf 5", KEY_L, BUILDING],
		[&"next_tab", "Nächster Reiter im Baumenü", KEY_M, WORKERS | PLACING],
		[&"rotate", "Gebäude drehen", KEY_R, PLACING],
		[&"project_1", "Erste Forschung", KEY_F, BUILDING],
		[&"project_2", "Zweite Forschung", KEY_X, BUILDING],
		[&"sell", "Gebäude verkaufen", KEY_DELETE, BUILDING],
	]},
	{title = "Entwicklung und Schläge", actions = [
		[&"development", "Entwicklung öffnen", KEY_R, PLAYING],
		[&"strike_1", "Erster Schlag", KEY_Y, ALWAYS],
		[&"strike_2", "Zweiter Schlag", KEY_U, ALWAYS],
		[&"strike_3", "Dritter Schlag", KEY_I, ALWAYS],
		[&"strike_4", "Vierter Schlag", KEY_O, ALWAYS],
	]},
	{title = "Spiel", actions = [
		[&"handbook", "Feldhandbuch", KEY_F1, ALWAYS],
		[&"faster", "Schneller spielen", KEY_BRACKETRIGHT, ALWAYS],
		[&"slower", "Langsamer spielen", KEY_SLASH, ALWAYS],
		[&"quick_save", "Schnell speichern", KEY_F8, ALWAYS],
		[&"quick_load", "Schnell laden", KEY_F9, ALWAYS],
		[&"players", "Wer mitspielt", KEY_F10, ALWAYS],
	]},
]
## Diese Tasten bleiben, was sie sind: Menü, Gruppen, Pfeile und alles zum Dazudrücken.
const RESERVED: Array[Key] = [
	KEY_ESCAPE, KEY_ENTER, KEY_KP_ENTER, KEY_0, KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9,
	KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META, KEY_CAPSLOCK, KEY_NUMLOCK, KEY_PRINT,
]
const NAMES: Dictionary[Key, String] = {
	KEY_NONE: "–", KEY_DELETE: "Entf", KEY_SPACE: "Leertaste", KEY_INSERT: "Einfg", KEY_HOME: "Pos1", KEY_END: "Ende",
	KEY_PAGEUP: "Bild auf", KEY_PAGEDOWN: "Bild ab", KEY_BACKSPACE: "Rücktaste",
}

## Was der Spieler geändert hat. Alles andere liegt, wo es vorgesehen ist.
static var _changed: Dictionary[StringName, Key] = {}


## Taste dieser Aktion, `KEY_NONE` ohne
static func of(action: StringName) -> Key:
	return _changed.get(action, _entry(action)[2])


## Beschriftung der Tasten dieser Aktionen
static func label(action: StringName) -> String:
	return name_of(of(action))


## Beschriftung einer Taste auf der Tastatur des Spielers
static func name_of(key: Key) -> String:
	if NAMES.has(key):
		return NAMES[key]
	# Ohne Fenster, etwa bei den Tests, gibt es keine Tastatur.
	var printed := KEY_NONE if DisplayServer.get_name() == "headless" else DisplayServer.keyboard_get_keycode_from_physical(key)
	return OS.get_keycode_string(printed if printed else key).replace("Kp ", "Num ")


static func title(action: StringName) -> String:
	return _entry(action)[1]


static func shortcut(action: StringName) -> Shortcut:
	var result := Shortcut.new()
	if of(action) != KEY_NONE:
		var event := InputEventKey.new()
		event.physical_keycode = of(action)
		result.events = [event]
	return result


## Legt eine Aktion auf eine andere Taste. Wer dort schon liegt, bekommt die alte, wenn sie für ihn frei ist.
## Liefert die Aktionen, die dafür weichen mussten.
static func assign(action: StringName, key: Key) -> Array[StringName]:
	var before := of(action)
	var moved: Array[StringName] = []
	if key == before or key in RESERVED:
		return moved
	moved.assign(_rivals(action, key))
	for other in moved:
		_changed[other] = KEY_NONE
	_changed[action] = key
	for other in moved:
		if _rivals(other, before).is_empty():
			_changed[other] = before
	apply()
	return moved


static func reset() -> void:
	_changed.clear()
	apply()


static func is_default() -> bool:
	return actions().all(func(action: StringName) -> bool: return of(action) == _entry(action)[2])


static func actions() -> Array[StringName]:
	var result: Array[StringName] = []
	for topic in TOPICS:
		for entry: Array in topic.actions:
			result.append(entry[0])
	return result


## Überträgt die Belegung auf Godots Aktionen. Die Pfeiltasten bewegen die Kamera immer.
static func apply() -> void:
	for action in actions():
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for event in InputMap.action_get_events(action):
			if event is InputEventKey and event.physical_keycode not in RESERVED:
				InputMap.action_erase_event(action, event)
		for event in shortcut(action).events:
			InputMap.action_add_event(action, event)


static func read(file: ConfigFile) -> void:
	_changed.clear()
	for action in actions():
		var key: Variant = file.get_value("tasten", action) if file.has_section_key("tasten", action) else null
		if key is int and key not in RESERVED:
			_changed[action] = key as Key
	# Eine Datei von Hand oder aus einer anderen Fassung könnte eine Taste doppelt vergeben.
	for action in actions():
		if of(action) != KEY_NONE and _rivals(action, of(action)):
			_changed.clear()
			break
	apply()


static func write(file: ConfigFile) -> void:
	for action in _changed:
		if _changed[action] != _entry(action)[2]:
			file.set_value("tasten", action, _changed[action])


## Andere Aktionen auf dieser Taste, die in derselben Lage gelten können
static func _rivals(action: StringName, key: Key) -> Array:
	if key == KEY_NONE:
		return []
	return actions().filter(func(other: StringName) -> bool:
		return other != action and of(other) == key and _entry(other)[3] & _entry(action)[3] != 0)


static func _entry(action: StringName) -> Array:
	for topic in TOPICS:
		for entry: Array in topic.actions:
			if entry[0] == action:
				return entry
	assert(false, "Keine Aktion %s" % action)
	return [action, "", KEY_NONE, ALWAYS]
