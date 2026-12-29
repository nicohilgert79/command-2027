# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Schreibt die Lizenzhinweise von Godot und seinen Bestandteilen in die Datei, die auf der Kommandozeile hinter `--`
## steht. Aufgerufen von `package.sh`.


func _init() -> void:
	var file := FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.WRITE)
	file.store_string("GODOT ENGINE\n\n%s\n\nBESTANDTEILE VON GODOT\n" % Engine.get_license_text())
	for component in Engine.get_copyright_info():
		file.store_string("\n%s\n" % component.name)
		for part: Dictionary in component.parts:
			for line: String in part.copyright:
				file.store_string("  © %s\n" % line)
			file.store_string("  Lizenz: %s\n" % part.license)
	file.store_string("\nLIZENZTEXTE\n")
	var texts := Engine.get_license_info()
	for title: String in texts:
		file.store_string("\n--- %s ---\n\n%s\n" % [title, texts[title]])
	quit()
