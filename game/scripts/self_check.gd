# SPDX-License-Identifier: GPL-3.0-or-later
class_name SelfCheck
extends RefCounted
## Prüft ein fertiges Paket: `"Command 2027" --headless -- --probe` beginnt auf jeder Karte eine Partie, baut die
## letzte auch auf und endet mit 0, wenn nichts fehlt. Mit `--probe=/pfad/bild.png` kommt ein Bild dazu, dann ohne
## `--headless`. Die Tests selbst gehören nicht ins Paket, und Skripte von außen startet ein fertiges Spiel nicht.

const FLAG := "--probe"
const SECONDS := 2


static func is_wanted() -> bool:
	return Array(OS.get_cmdline_user_args()).any(func(word: String) -> bool: return word.begins_with(FLAG))


static func run(main: Node3D) -> void:
	var missing: PackedStringArray = []
	var simulation: RtsSimulation = main._simulation
	for map in Landscapes.MAPS:
		var seats: Array[Dictionary] = []
		for place in Landscapes.starts(Landscapes.read(map)).size():
			seats.append({faction = place % 5, team = 0, start = place, computer = Lobby.MEDIUM, color = place})
		var error := simulation.start(main._scenario, Landscapes.read(map), seats, {}, 1)
		for step in SECONDS * 10:
			simulation.advance(0.1)
		if error or simulation.tick() < SECONDS * 30 - 5:
			missing.append("Karte %s (%s)" % [map, error])
	main._try_map(Landscapes.MAPS[-1], false)
	for title: String in Speech.BOOKS + [Speech.STAFF]:
		if (main._speech as Speech).count(title) == 0:
			missing.append("Funksprüche " + title)
	var picture := "".join(OS.get_cmdline_user_args()).get_slice("=", 1)
	if picture.begins_with("/") and DisplayServer.get_name() != "headless":
		main.get_node("Interface/Hud").hide_menu()
		for frame in 40:
			await main.get_tree().process_frame
		await RenderingServer.frame_post_draw
		main.get_viewport().get_texture().get_image().save_png(picture)
	print("Selbstprüfung: %d Karten, es fehlt: %s" % [Landscapes.MAPS.size(), ", ".join(missing) if missing else "nichts"])
	main.get_tree().quit(1 if missing else 0)
