# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Nimmt das Bild für den Start auf: Kampfhubschrauber kurz vor dem größten Gefecht des Vorspanns.
##
##     .tools/Godot… --path game --script "$PWD/art/splash.gd" -- /tmp/start.png
##     python3 art/splash.py /tmp/start.png game/assets/splash.png

const SIZE := Vector2i(1920, 1080)
## Sekunden vor dem Gefecht und wie lange die Kamera schon fliegt
const BEFORE := 6.0
const FLIGHT := 1.7


func _initialize() -> void:
	_shoot.call_deferred()


func _shoot() -> void:
	MenuBattle.is_allowed = false
	var view := SubViewport.new()
	view.size = SIZE
	view.msaa_3d = Viewport.MSAA_8X
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var main: Node3D = load("res://scenes/main.tscn").instantiate()
	view.add_child(main)
	await process_frame
	main.set_process(false)
	(main.get_node("Interface") as CanvasLayer).hide()
	var battle: MenuBattle = main._menu_battle
	var seats := battle.start(Intro.CAST.map, Intro.CAST.first, Intro.CAST.second, Intro.CAST.chance)
	while not battle.scout(Intro.HORIZON, 1000):
		pass
	var battles := battle.simulation.battles(MenuBattle.MOST_SCENES)
	var worths := battles.map(MenuBattle._worth)
	var scene := battles[worths.find(worths.max())]
	var tick := roundi((scene.begin - BEFORE) * 30.0)
	battle.simulation.jump(tick)
	while not battle.simulation.catch_up(tick, 1000):
		pass
	battle.opened.emit(seats)
	for i in 6:
		battle.run(1.0 / 30.0)
	battle.director.cut(Director.Shot.FLY, scene.position, 5.0, battle.director.find_aircraft(scene.position))
	for i in roundi(FLIGHT * 30.0):
		battle.run(1.0 / 30.0)
		battle.director.advance(1.0 / 30.0)
		await process_frame
	await RenderingServer.frame_post_draw
	view.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0])
	quit()
