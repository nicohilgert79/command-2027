# SPDX-License-Identifier: GPL-3.0-or-later
class_name OldFolder
extends RefCounted
## Bis Dezember 2026 hieß das Spiel „Command 2000 (Arbeitstitel)“, und danach hieß auch der Ordner mit den Daten
## des Spielers. Beim ersten Start unter neuem Namen werden sie kopiert. Der alte Ordner bleibt, wie er ist.

const PARTS: Array[String] = ["einstellungen.cfg", "gefecht.cfg", "entwurf.txt", "karten", "spielstaende"]
## Steht im neuen Ordner, sobald die Übernahme erledigt ist. Sonst käme Gelöschtes immer wieder.
const MARK := "uebernommen"


static func path() -> String:
	# Godot schreibt seinen Ordner unter Linux klein, sonst groß.
	for engine: String in ["godot", "Godot"]:
		var place := OS.get_data_dir().path_join(engine).path_join("app_userdata/Command 2000 (Arbeitstitel)")
		if DirAccess.dir_exists_absolute(place):
			return place
	return ""


## Kopiert, was es dort noch nicht gibt, und liefert die Zahl der Dateien.
static func fetch(from := path(), to := "user://") -> int:
	if FileAccess.file_exists(to.path_join(MARK)):
		return 0
	var count := 0
	if from:
		for part in PARTS:
			count += _copy(from.path_join(part), to.path_join(part))
	var mark := FileAccess.open(to.path_join(MARK), FileAccess.WRITE)
	if mark:
		mark.store_line("%d Dateien aus %s" % [count, from])
	return count


static func _copy(from: String, to: String) -> int:
	if FileAccess.file_exists(from):
		return int(not FileAccess.file_exists(to) and DirAccess.copy_absolute(from, to) == OK)
	if not DirAccess.dir_exists_absolute(from):
		return 0
	DirAccess.make_dir_recursive_absolute(to)
	var count := 0
	for file in DirAccess.get_files_at(from):
		count += _copy(from.path_join(file), to.path_join(file))
	return count
