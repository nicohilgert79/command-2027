# SPDX-License-Identifier: GPL-3.0-or-later
class_name Career
extends RefCounted
## Dauerhafte Bilanz über alle selbst gespielten Partien, in `user://bilanz.cfg`. Jede Partie zählt einmal, mit
## ihrem ersten Ergebnis: Wer nach einer Niederlage einen alten Stand lädt, macht sie nicht ungeschehen.

## Bildskripte und Tests benutzen eine eigene Datei.
static var file := "user://bilanz.cfg"

## So viele Partien erkennt die Bilanz wieder.
const MOST_KNOWN := 200
const TOTALS: Array[String] = ["matches", "wins", "seconds", "streak", "best_streak", "fastest", "worth", "lost_worth", "produced", "income"]
## Aufgeschlüsselt als Name → [Partien, Siege]
const GROUPS: Array[String] = ["factions", "foes", "maps"]

var _book := ConfigFile.new()


func _init() -> void:
	# Fehlt die Datei oder ist sie unleserlich, beginnt die Bilanz von vorn.
	_book.load(file)


func total(key: String) -> int:
	return _whole(_book.get_value("total", key, 0))


## Name → [Partien, Siege], das Häufigste zuerst
func group(key: String) -> Array[Array]:
	var rows: Array[Array] = []
	for name in _book.get_section_keys(key) if _book.has_section(key) else PackedStringArray():
		var pair := _numbers(key, name, 2)
		rows.append([name, pair[0], pair[1]])
	rows.sort_custom(func(a: Array, b: Array) -> bool: return a[1] > b[1] if a[1] != b[1] else a[0].naturalnocasecmp_to(b[0]) < 0)
	return rows


## Name → [gebaut, verloren, Abschüsse, Wert des Zerstörten], das Erfolgreichste zuerst
func units() -> Array[Array]:
	var rows: Array[Array] = []
	for name in _book.get_section_keys("units") if _book.has_section("units") else PackedStringArray():
		rows.append([name] + _numbers("units", name, 4))
	rows.sort_custom(func(a: Array, b: Array) -> bool: return a[4] > b[4] if a[4] != b[4] else a[1] > b[1])
	return rows


## Trägt eine Partie des Spielers `own` ein. `foe` nennt die Gegner, `mark` erkennt die Partie wieder. Liefert einen
## Satz für die Auswertung, leer, wenn sie schon zählt.
func note(report: MatchReport, own: int, won: bool, foe: String, map: String, mark: String) -> String:
	var known: Array = _known()
	if mark in known:
		return ""
	known.append(mark)
	_book.set_value("known", "marks", known.slice(-MOST_KNOWN))
	var streak := total("streak")
	streak = maxi(streak, 0) + 1 if won else mini(streak, 0) - 1
	var seconds := int(report.seconds)
	var fastest := total("fastest")
	var is_fastest := won and (fastest == 0 or seconds < fastest)
	var record := report.records[own]
	_book.set_value("total", "streak", streak)
	_book.set_value("total", "best_streak", maxi(total("best_streak"), streak))
	if is_fastest:
		_book.set_value("total", "fastest", seconds)
	for gain: Array in [["matches", 1], ["wins", int(won)], ["seconds", seconds], ["worth", record.worth], ["lost_worth", record.lost_worth], ["produced", record.produced], ["income", report.income(own)]]:
		_book.set_value("total", gain[0], total(gain[0]) + gain[1])
	for entry: Array in [["factions", report.factions[own]], ["foes", foe], ["maps", map]]:
		_add(entry[0], entry[1], [1, int(won)])
	for row in report.types(own):
		if row.thing.x == RtsSimulation.UNIT:
			_add("units", report.title_of(row.thing), [row.built, row.lost, row.kills, row.worth])
	_book.save(file)
	if is_fastest and total("wins") > 1:
		return "Dein schnellster Sieg bisher"
	if streak > 1:
		return "%d. Sieg in Folge" % streak
	var played := "%d %s" % [total("matches"), "Partie" if total("matches") == 1 else "Partien"]
	if won:
		return "Dein %d. Sieg in %s" % [total("wins"), played]
	return "Bisher %d %s in %s" % [total("wins"), "Sieg" if total("wins") == 1 else "Siege", played]


func clear() -> void:
	_book = ConfigFile.new()
	_book.save(file)


func _known() -> Array:
	var marks: Variant = _book.get_value("known", "marks", [])
	return (marks as Array).duplicate() if marks is Array else []


func _add(section: String, name: String, gains: Array) -> void:
	var values := _numbers(section, name, gains.size())
	for i in gains.size():
		values[i] += gains[i]
	_book.set_value(section, name, values)


## Zahlen aus der Datei. Was dort nicht hingehört, zählt als 0.
func _numbers(section: String, name: String, count: int) -> Array:
	var stored: Variant = _book.get_value(section, name, [])
	var numbers := []
	for i in count:
		numbers.append(_whole(stored[i]) if stored is Array and i < stored.size() else 0)
	return numbers


static func _whole(value: Variant) -> int:
	return int(value) if value is int or value is float else 0
