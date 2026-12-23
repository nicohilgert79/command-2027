# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Spielt eine Partie ohne Fenster durch, vom Menü über echte Eingaben bis zum Sieger:
## godot --headless --path game --script res://tests/smoke.gd

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.size = Vector2i(1600, 900)
	var main: Node3D = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var commander: Commander = main.get_node("Interface/Commander")
	var camera: RtsCamera = main.get_node("CameraRig")
	camera.edge_scroll = false  # ohne Fenster steht die Maus immer in der Ecke
	var menu: Control = main.get_node("Interface/Hud/Menu")
	var simulation: RtsSimulation = main._simulation

	_check(menu.visible, "das Spiel beginnt mit dem Menü")
	_check(simulation.tick() == 0, "vor dem Start steht die Zeit still")
	for own in 4:
		main.start(own, 3 - own)
		await process_frame
		_check(commander.vehicles.size() == 18, "Partie mit Fraktion %d startet" % own)
	_check(not menu.visible, "beim Start verschwindet das Menü")

	# Bedienung mit Maus und Tastatur
	var own := commander._mine()
	await _click(commander._screen_position(own[0]), MOUSE_BUTTON_LEFT)
	_check(commander.selection() == [own[0]], "ein Klick wählt das Fahrzeug darunter")
	await _drag(Vector2(2, 2), root.get_visible_rect().size - Vector2(2, 2))
	_check(commander.selection().size() == 9, "ein Rahmen wählt alle eigenen Fahrzeuge")
	await _click(commander._screen_position(own[0]), MOUSE_BUTTON_LEFT)
	var start := own[0].position
	await _click(root.get_visible_rect().size * Vector2(0.5, 0.2), MOUSE_BUTTON_RIGHT)
	_advance(main, 20)
	_check(start.distance_to(own[0].position) > 5.0, "ein Rechtsklick schickt es los")
	var distance := camera._wanted_distance
	await _click(Vector2(400, 300), MOUSE_BUTTON_WHEEL_UP)
	_check(camera._wanted_distance < distance, "das Mausrad zoomt")
	await _press(KEY_ESCAPE)
	_check(menu.visible, "Esc hält das Spiel an")
	await _press(KEY_ESCAPE)
	_check(not menu.visible, "Esc setzt es fort")

	# Mit allen Fahrzeugen per Angriffsmarsch zum Gegner
	var enemies := commander.vehicles.values().filter(
		func(v: VehicleView) -> bool: return v.player != 0)
	await _press(KEY_T)
	_check(commander.selection().size() == 9, "T wählt alle eigenen Fahrzeuge")
	await _press(KEY_F)
	_check(commander.attack_move, "F bereitet den Angriffsmarsch vor")
	commander.attack_move = false
	commander.move_ordered.emit(enemies[0].position, true)
	_advance(main, 1200)
	_check(simulation.winner() >= 0, "das Gefecht hat einen Sieger")
	_check(commander.vehicles.size() < 18, "zerstörte Fahrzeuge sind nicht mehr wählbar")
	_check(menu.visible, "am Ende erscheint das Menü")

	main.queue_free()
	await process_frame
	quit(1 if _failures > 0 else 0)


## Ein Schritt entspricht fünf Ticks, mehr holt die Brücke pro Bild nicht auf.
func _advance(main: Node3D, steps: int) -> void:
	for i in steps:
		main._process(5.0 / 30.0)


func _mouse(at: Vector2, button: MouseButton, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = at
	event.global_position = at
	event.button_index = button
	event.pressed = pressed
	root.push_input(event, true)
	await process_frame


func _click(at: Vector2, button: MouseButton) -> void:
	await _mouse(at, button, true)
	await _mouse(at, button, false)


func _drag(from: Vector2, to: Vector2) -> void:
	await _mouse(from, MOUSE_BUTTON_LEFT, true)
	await _mouse(to, MOUSE_BUTTON_LEFT, false)


func _press(key: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = key
		event.pressed = pressed
		root.push_input(event)
		await process_frame


func _check(ok: bool, what: String) -> void:
	print("%s %s" % ["ok    " if ok else "FEHLER", what])
	_failures += int(not ok)
