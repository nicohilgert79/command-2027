# SPDX-License-Identifier: GPL-3.0-or-later
class_name Saves
extends RefCounted
## Spielstände in `user://spielstaende`. Jede Datei enthält vorn eine kurze Beschreibung für die Liste und
## dahinter den gepackten Zustand der Simulation. Daraus entsteht auch die Wiederholung.

const ENDING := ".partie"
## Feste Namen: Schnellspeichern, automatisch alle paar Minuten und die zuletzt beendete Partie
const QUICK := "schnell"
const AUTO := "automatisch"
const LAST := "letzte_partie"
const TITLES: Dictionary[String, String] = {QUICK: "Schnellspeicher", AUTO: "Automatisch gespeichert", LAST: "Letzte beendete Partie"}
## Mehr nimmt ein Spielstand nie ein, auch ausgepackt. Schützt vor beschädigten Dateien.
const MOST_BYTES := 256 * 1024 * 1024

## Bildskripte und Tests benutzen einen eigenen Ordner.
static var folder := "user://spielstaende"


## `notes` enthält `title`, `map`, `seconds`, `seats`, `own` und `is_over`. Liefert, ob es geklappt hat.
static func write(file: String, simulation: RtsSimulation, notes: Dictionary) -> bool:
	var state := simulation.save()
	if state.is_empty():
		return false
	DirAccess.make_dir_recursive_absolute(folder)
	# Erst daneben schreiben: So bleibt bei einem Absturz der alte Stand erhalten.
	var draft := path_of(file) + ".neu"
	var out := FileAccess.open(draft, FileAccess.WRITE)
	if not out:
		return false
	var head := notes.duplicate()
	head.date = Time.get_datetime_string_from_system(false, true)
	head.bytes = state.size()
	out.store_var(head)
	out.store_var(state.compress(FileAccess.COMPRESSION_ZSTD))
	var is_written := out.get_error() == OK
	out.close()
	return is_written and DirAccess.rename_absolute(draft, path_of(file)) == OK


## Alle Spielstände, der neueste zuerst. Zur Beschreibung kommt `file` dazu.
static func list() -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for name in DirAccess.get_files_at(folder) if DirAccess.dir_exists_absolute(folder) else PackedStringArray():
		if name.ends_with(ENDING):
			var notes := read_notes(name.trim_suffix(ENDING))
			if notes:
				found.append(notes)
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.date > b.date)
	return found


## Beschreibung eines Spielstands, leer, wenn die Datei fehlt oder nichts taugt
static func read_notes(file: String) -> Dictionary:
	var input := FileAccess.open(path_of(file), FileAccess.READ)
	if not input:
		return {}
	var notes: Variant = _head(input)
	if notes == null:
		return {}
	notes.file = file
	return notes


static func read_state(file: String) -> PackedByteArray:
	var input := FileAccess.open(path_of(file), FileAccess.READ)
	if not input:
		return PackedByteArray()
	var notes: Variant = _head(input)
	if notes == null:
		return PackedByteArray()
	var packed: Variant = input.get_var()
	if not packed is PackedByteArray:
		return PackedByteArray()
	return (packed as PackedByteArray).decompress(notes.bytes, FileAccess.COMPRESSION_ZSTD)


static func erase(file: String) -> void:
	DirAccess.remove_absolute(path_of(file))


static func path_of(file: String) -> String:
	return folder.path_join(file + ENDING)


## Dateiname für einen neuen, selbst benannten Spielstand
static func fresh_name() -> String:
	return Time.get_datetime_string_from_system().replace(":", "-")


## Datum und Uhrzeit, wie man sie hier schreibt
static func when(notes: Dictionary) -> String:
	var time := Time.get_datetime_dict_from_datetime_string(notes.date, false)
	return "%02d.%02d.%d, %02d:%02d Uhr" % [time.day, time.month, time.year, time.hour, time.minute] if time else ""


static func title_of(notes: Dictionary) -> String:
	return TITLES.get(notes.file, notes.title)


static func _head(input: FileAccess) -> Variant:
	if input.get_length() < 8:
		return null
	var notes: Variant = input.get_var()
	if not notes is Dictionary:
		return null
	for key: Array in [["title", TYPE_STRING], ["map", TYPE_STRING], ["date", TYPE_STRING], ["seconds", TYPE_INT], ["seats", TYPE_ARRAY], ["own", TYPE_INT], ["is_over", TYPE_BOOL], ["bytes", TYPE_INT]]:
		if typeof(notes.get(key[0])) != key[1]:
			return null
	if notes.bytes < 1 or notes.bytes > MOST_BYTES:
		return null
	for seat: Variant in notes.seats:
		if not seat is Dictionary or not seat.get("color") is int or seat.color < 0 or seat.color >= Sides.COLORS.size():
			return null
	return notes
