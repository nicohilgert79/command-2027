# SPDX-License-Identifier: GPL-3.0-or-later
extends SceneTree
## Spielt eine Partie ohne Fenster durch, vom Menü über Basisbau mit echten Eingaben bis zum
## Sieger: godot --headless --path game --script res://tests/smoke.gd
## Mit `-- base`, `-- opponent` und so weiter laufen nur einzelne Teile, siehe `PARTS`. So lassen
## sie sich nebeneinander ausführen.

const CELL := Battlefield.CELL
const PARTS: Array[String] = ["base", "oil", "opponent", "arms", "development", "care", "landscapes", "landscapes_2", "scenery", "results", "sounds", "voices", "damage", "props", "props_2", "town", "houses", "nations", "works", "timber", "recon", "soldiers", "pilots", "landmarks", "animals", "animals_2", "wings", "pads", "skirmish", "saves", "ruse", "editor", "settings", "intro", "terms", "online", "guest", "relay"]
## Spielstände, eigene Karten und die Aufstellung der Tests landen nicht bei denen des Spielers.
var _folder := "user://test_%d" % OS.get_process_id()
## Hier steht die Basis des Gegners.
const ENEMY_BASE := Vector2(330, 46)

var _failures := 0
var _main: Node3D
var _world: WorldView
var _commander: Commander
var _simulation: RtsSimulation
var _panel: CommandPanel


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.size = Vector2i(1600, 900)
	DirAccess.make_dir_recursive_absolute(_folder)
	Saves.folder = _folder
	Landscapes.own_folder = _folder
	Lobby.file = _folder.path_join("gefecht.cfg")
	Online.file = _folder.path_join("mehrspieler.cfg")
	Career.file = _folder.path_join("bilanz.cfg")
	MapEditor.draft_file = _folder.path_join("entwurf.karte")
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	await process_frame
	_world = _main.get_node("World")
	_commander = _main.get_node("Interface/Commander")
	_simulation = _main._simulation
	_panel = _main.get_node("Interface/Hud").panel
	var camera: RtsCamera = _main.get_node("CameraRig")
	camera.edge_scroll = false  # ohne Fenster steht die Maus immer in der Ecke

	var wanted := OS.get_cmdline_user_args()
	for part in PARTS:
		if not wanted.is_empty() and part not in wanted:
			continue
		match part:
			"base":
				await _test_menu_and_selection(camera)
				await _test_minimap(camera)
				await _test_base_building()
				await _test_production()
				await _test_handbook()
				await _test_victory()
			"oil":
				await _test_oil()
				await _test_airdrop()
			"opponent":
				await _test_opponent()
				await _test_fog()
			"arms":
				await _test_arms()
			"development":
				await _test_development()
			"care":
				await _test_care()
			"landscapes", "landscapes_2":
				await _test_landscapes(_maps_of(part))
			"scenery":
				await _test_scenery()
			"results":
				await _test_results()
			"sounds":
				await _test_sounds()
			"voices":
				await _test_voices()
			"damage":
				await _test_damage()
			"props":
				await _test_props()
			"props_2":
				_test_clutter()
			"town":
				await _test_town()
			"houses":
				await _test_houses()
			"nations":
				await _test_nations()
			"works":
				await _test_works()
			"recon":
				await _test_recon()
			"soldiers":
				_test_soldiers()
			"settings":
				await _test_settings()
			"intro":
				await _test_intro()
			"terms":
				await _test_terms()
			"online":
				await _test_online()
			"guest":
				await _test_guest()
			"relay":
				await _test_relay()
			"pilots":
				await _test_pilots()
			"landmarks":
				await _test_landmarks()
				await _test_train()
			"animals", "animals_2":
				await _test_animals(_maps_of(part))
			"wings":
				await _test_wings()
			"pads":
				await _test_pads()
			"timber":
				await _test_timber()
			"skirmish":
				await _test_skirmish()
			"saves":
				await _test_saves()
			"ruse":
				await _test_ruse()
			"editor":
				await _test_editor()

	var sounds: Sounds = _main.get_node("Sounds")
	sounds.silence()
	for player in sounds._signals:
		player.stop()
	_main.queue_free()
	for file in DirAccess.get_files_at(_folder):
		DirAccess.remove_absolute(_folder.path_join(file))
	DirAccess.remove_absolute(_folder)
	# Der Ton läuft in einem eigenen Thread, der seine Klänge erst freigeben muss.
	await create_timer(1.0).timeout
	quit(1 if _failures > 0 else 0)


## Eine Schlacht mit allen Waffengattungen. Zu hören sein muss jede Waffe.
func _test_sounds() -> void:
	var sounds: Sounds = _main.get_node("Sounds")
	for title in Sounds.LOOPS:
		var stream: AudioStreamWAV = sounds._loops[title][0].stream
		_check(stream.loop_mode == AudioStreamWAV.LOOP_FORWARD and stream.loop_end > 1000, "%s klingt ohne Ende" % title)
	for landscape in Landscapes.LOOKS:
		_check(ResourceLoader.exists(Sounds.FOLDER % ("ambience_" + landscape)), "%s hat einen eigenen Hintergrund" % landscape)
	var army := ""
	for role in ["MainBattleTank", "Artillery", "AirDefence", "InfantryFightingVehicle", "Infantry", "AntiTankTeam", "AttackHelicopter", "ReconDrone"]:
		army += "(role: %s, count: 3)," % role
	var original: String = _main._scenario
	_main._scenario = original.left(original.find("army:")) + "army: [%s])" % army
	_main.start(1, 3, -1)
	_simulation.viewer = -1
	var loops := {}
	var busiest := 0
	for i in 900:
		if i % 60 == 0:
			for player in 2:
				var own := PackedInt32Array()
				for vehicle: VehicleView in _world.vehicles.values():
					if vehicle.player == player:
						own.append(vehicle.id)
				_simulation.order_move(player, own, Vector2(192, 128), true)
		_main.get_node("CameraRig").position = Vector3(192, 0, 128)
		_main._process(1.0 / 10.0)
		sounds._process(1.0 / 10.0)
		for voices: Array in sounds._voices.values():
			busiest = maxi(busiest, voices.filter(func(v: AudioStreamPlayer3D) -> bool: return v.playing).size())
		for title in Sounds.LOOPS:
			if sounds._loops[title].any(func(v: AudioStreamPlayer3D) -> bool: return sounds._source(v) != null):
				loops[title] = true
	_main._scenario = original
	# Ob eine Kugel in Hörweite in den Boden geht, ist Glückssache.
	_world.effects.impact(Vector3(192, 0, 128), "", {heavy = false, kind = "small_arms"})
	for title: String in ["cannon", "howitzer", "autocannon", "rifle", "launch", "explosion_small", "explosion_medium", "ricochet", "dirt"]:
		_check(sounds._started.has(title), "zu hören: %s" % title)
	_check(loops.has_all(["engine", "tracks", "rotor", "drone", "fire"]),
		"Motoren, Ketten, Rotoren und Feuer begleiten ihre Quellen (%s)" % ", ".join(loops.keys()))
	_check(busiest > 4 and busiest <= 8, "vom selben Klang höchstens %d zugleich" % busiest)
	var settings: Settings = _main._settings
	var before := settings.volume
	settings.volume = 0.0
	_main._apply_settings()
	_check(AudioServer.is_bus_mute(0), "der Ton lässt sich abschalten")
	settings.volume = before
	_main._apply_settings()
	_check(not AudioServer.is_bus_mute(0), "und wieder einschalten")
	var battle := AudioServer.get_bus_index(&"Battle")
	var level := AudioServer.get_bus_volume_db(battle)
	settings.battle_volume = 0.5
	_main._apply_settings()
	_main._apply_settings()
	_check(absf(AudioServer.get_bus_volume_db(battle) - level + 12.04) < 0.1, "das Gefecht lässt sich für sich leiser stellen")
	settings.battle_volume = 1.0
	_main._apply_settings()
	_check(absf(AudioServer.get_bus_volume_db(battle) - level) < 0.1, "und zurück")
	var ear: Vector3 = sounds._listener.global_position
	var heard := func(distance: float) -> String:
		sounds._now += 1.0
		sounds._started.erase("cannon")
		for voice: AudioStreamPlayer3D in sounds._voices["cannon"]:
			voice.stop()
		sounds.play("cannon", ear + Vector3.RIGHT * distance)
		var playing: Array = sounds._voices["cannon"].filter(func(v: AudioStreamPlayer3D) -> bool: return v.playing)
		return playing[0].stream.resource_path.get_file() if playing else ""
	_check(heard.call(40.0).begins_with("cannon_") and not heard.call(40.0).contains("far"), "nah knallt eine Kanone hell")
	_check(heard.call(250.0).begins_with("cannon_far_") and heard.call(600.0) == "", "von fern grollt sie nur, und ganz weit weg ist sie still")


## Funksprüche: jede Aufnahme gehört zu einem Satz, und wer antwortet, passt zu Einheit und Befehl.
func _test_voices() -> void:
	var speech: Speech = _main.get_node("Speech")
	for book in Speech.BOOKS + [Speech.STAFF]:
		var wanted := {}
		var crews: Dictionary = speech._book(book).get("crews", {})
		for crew: String in crews:
			for owner: String in [""] + crews[crew].units.keys():
				var lines: Dictionary = crews[crew].units[owner] if owner else crews[crew].lines
				for occasion: String in lines:
					for i: int in lines[occasion].size():
						wanted["%s/%s%s_%d.ogg" % [crew, owner + "_" if owner else "", occasion, i + 1]] = true
			for unit: String in crews[crew].units:
				_check(_world.unit_types.any(func(t: Dictionary) -> bool: return t.id == unit and Speech.CREWS[t.category] == crew), "%s spricht für %s" % [crew, unit])
		var missing := wanted.keys().filter(func(file: String) -> bool: return not ResourceLoader.exists("%s%s/%s" % [Speech.FOLDER, book, file]))
		_check(missing.is_empty() or missing.size() == wanted.size(), "%s: %d Sätze, ohne Aufnahme %s" % [book, wanted.size(), missing.slice(0, 5)])
		for crew: String in crews:
			var spare := Array(ResourceLoader.list_directory("%s%s/%s" % [Speech.FOLDER, book, crew])).filter(func(file: String) -> bool: return not wanted.has("%s/%s" % [crew, file]))
			_check(spare.is_empty(), "%s/%s: keine Aufnahme zu viel %s" % [book, crew, spare.slice(0, 5)])
	for report in Speech.REPORTS:
		_check(speech._book(Speech.STAFF).crews.staff.lines.has(report), "Lagemeldung %s hat einen Text" % report)
	for type in _world.unit_types:
		_check(type.category == "cargo_plane" or Speech.CREWS.has(type.category), "%s hat eine Besatzung mit Stimme" % type.name)

	var said: Array[String] = []
	speech.said.connect(func(text: String, _seconds: float, _is_foreign: bool) -> void: said.append(text))
	_main.start(1, 3, -1)
	_check(said.size() == 1 and speech._staff.playing, "zu Beginn meldet sich der Gefechtsstand: %s" % [said])
	speech.reset()
	var tanks := _commander._filter(_own("armed"), func(v: VehicleView) -> bool: return v.type.category == "main_battle_tank")
	var spoken := func() -> String: return speech._radio.stream.resource_path.trim_prefix(Speech.FOLDER) if speech._radio.playing else ""
	_commander._select(tanks, false)
	_check(spoken.call().begins_with("europe/armor/") and spoken.call().contains("select"), "ausgewählte Panzer melden sich: %s" % spoken.call())
	speech._process(3.0)
	_commander.order_to(Vector2(tanks[0].position.x + 20.0, tanks[0].position.z))
	_check(spoken.call().contains("armor/move"), "und bestätigen den Marsch: %s" % spoken.call())
	var before := said.size()
	_commander.order_to(Vector2(tanks[0].position.x + 24.0, tanks[0].position.z))
	_check(said.size() == before, "wer sofort noch einmal klickt, hört es nicht doppelt")
	speech._process(3.0)
	_commander.prepare(Commander.Mission.ATTACK)
	_commander.order_to(ENEMY_BASE)
	_check(spoken.call().contains("attack"), "Angriffsmarsch: %s" % spoken.call())
	for i in Speech.PATIENCE + 2:
		speech._process(0.5)
		_commander.pick(tanks[0])
	_check(spoken.call().contains("annoyed"), "ständiges Anklicken nervt: %s" % spoken.call())
	speech._process(5.0)
	_commander.pick(tanks[0])
	_check(spoken.call().contains("select"), "nach einer Pause ist alles vergessen")
	var engineers := _own("builds")
	_commander._select(engineers, false)
	_check(spoken.call().begins_with("europe/engineers/"), "Pioniere haben eine eigene Stimme: %s" % spoken.call())
	_commander._confirm(Commander.Act.REPAIR, engineers)
	_check(spoken.call().contains("repair"), "wer repariert, sagt das auch: %s" % spoken.call())
	for form: String in ["minefield", "trench", "barrier", "decoy", "clearing"]:
		var kind := _world.structure_types.find_custom(func(t: Dictionary) -> bool: return t.form == form)
		_check(kind >= 0 and speech._book("europe").crews.engineers.lines.has(Commander.WORKS[form]), "für %s gibt es eigene Sätze" % form)
	speech._process(5.0)
	var mines := _world.structure_types.find_custom(func(t: Dictionary) -> bool: return t.form == "minefield")
	_commander.placing = mines
	_commander._spot = {problem = "", position = Vector2(engineers[0].position.x, engineers[0].position.z), trees = 0}
	_commander._build(false)
	_check(spoken.call().contains("engineers/mine"), "wer Minen legt, spricht nicht vom Fundament: %s" % spoken.call())
	for type in _world.unit_types:
		if type.category == "cargo_plane":
			continue
		var book: String = Speech.BOOKS[type.faction]
		var crew: String = Speech.CREWS[type.category]
		var pick := speech._pick(book, crew, "ready", type.id)
		_check(not pick.is_empty() and pick.file.contains("/%s_ready" % type.id), "%s meldet sich bereit: %s" % [type.name, pick.get("text", "")])
		_check(pick.get("is_foreign", false) == (book != "europe"), "in seiner Landessprache")
	for book in Speech.BOOKS:
		for crew: String in speech._book("europe").crews:
			var known: Array = speech._book(book).crews[crew].lines.keys()
			_check(speech._book("europe").crews[crew].lines.keys().all(func(occasion: String) -> bool: return known.has(occasion)), "%s/%s kennt jeden Anlass" % [book, crew])

	var last := ""
	var is_varied := true
	for i in 60:
		var text: String = speech._pick("europe", "armor", "select", "leopard_2a7v").text
		is_varied = is_varied and text != last
		last = text
	_check(is_varied, "nie zweimal hintereinander derselbe Satz")

	_check(not speech.call_in("hit", tanks[0]), "ungefragt redet niemand dazwischen")
	speech._radio.stop()
	speech._process(5.0)
	_check(speech.call_in("hit", tanks[0]) and spoken.call().contains("hit"), "unter Beschuss meldet sich die Besatzung")
	speech._radio.stop()
	speech._process(5.0)
	_check(not speech.call_in("hit", tanks[0]), "aber nicht bei jedem Treffer")

	var reported := func() -> String: return speech._staff.stream.resource_path.get_file().rstrip("_0123456789.ogg") if speech._staff.playing else ""
	speech._staff.stop()
	speech._process(0.1)
	_check(speech.tell("built") and speech.tell("researched") and speech._queue.size() == 1, "Lagemeldungen warten aufeinander")
	speech.tell("base_attacked")
	_check(reported.call().begins_with("base_attacked"), "Dringendes geht vor")
	before = said.size()
	_check(speech.tell("base_attacked") and said.size() == before, "und wiederholt sich nicht gleich")
	speech._staff.stop()
	speech._process(20.0)
	_check(speech._queue.is_empty() and not speech._staff.playing, "was zu lange wartet, entfällt")
	_check(_simulation.home_stock(0) == 100 and _main._stock_calls == 0, "anfangs sind die eigenen Lager voll")
	var calls: Array[String] = []
	for stock in [60, 26, 25, 10, 0, 0]:
		speech._staff.stop()
		speech._queue.clear()
		speech._process(20.0)
		_main._watch_stock(stock)
		speech._process(0.1)
		calls.append(reported.call())
	_check(calls[1] == "" and calls[2].begins_with("depots_low") and calls[3] == "" and calls[4].begins_with("depots_empty") and calls[5] == "", "gehen sie zur Neige, sagt das jemand einmal: %s" % [calls])
	_main._stock_calls = 0

	_main._hud.show_subtitle("Probe", 1.0)
	_check(_main._hud._subtitle.text == "„Probe“" and _main._hud._subtitle.modulate.a == 1.0, "Untertitel")
	_main._settings.voice_volume = 0.0
	_main._apply_settings()
	_check(not speech.answer("select", tanks) and not speech.tell("victory"), "ohne Sprache bleibt es bei den Tönen")
	_main._settings.voice_volume = 1.0
	_main._apply_settings()
	speech._books["europe"] = {}
	_main.get_node("Sounds")._started.erase("select")
	_commander.pick(tanks[0])
	_check(_main.get_node("Sounds")._started.has("select"), "ebenso ohne Aufnahmen")
	speech._books.erase("europe")


## Vier Panzer schießen die gegnerische Zentrale in Trümmer.
func _test_damage() -> void:
	_main.start(1, 3, -1)
	_simulation.viewer = -1
	_world.sync(_simulation)
	var base := _enemy_base()
	_check(base._breakage.holes.is_empty() and base.wounds().is_empty(), "ein unversehrtes Gebäude hat keine Löcher")
	# Die Verteidiger schießen nicht zurück, damit es nur um das Gebäude geht.
	var defenders := PackedInt32Array()
	for vehicle: VehicleView in _world.vehicles.values():
		if vehicle.player == 1:
			defenders.append(vehicle.id)
	_simulation.order_habit(1, defenders, RtsSimulation.HOLDS_FIRE, true)
	_simulation.order_move(0, _commander._ids(_own("armed")), ENEMY_BASE, true)
	var most := 0
	var smoke := false
	for i in 1500:
		_advance(1)
		if _world.ruins.has(base):
			break
		most = maxi(most, base._breakage.holes.size())
		smoke = smoke or base.health < StructureView.BURNING_HEALTH and base.fume > 0.0
	_check(most == Breakage.HOLES, "Treffer reißen Löcher (%d)" % most)
	_check(smoke, "schwer beschädigt brennt es")
	_check(_world.ruins == [base] and not _world.structures.has(base.id), "danach bleibt eine Ruine")
	_check(is_instance_valid(base) and base._breakage._parts.size() > 1, "mit Schutt")
	_check(base.break_through(base.position) and not base.break_through(base.position), "Fahrzeuge brechen hindurch, aber nur einmal je Stelle")
	_check(not base.break_through(base.position + Vector3(40.0, 0.0, 0.0)), "daneben steht nichts im Weg")
	_world._clear_ruins(base.position + Vector3(8.0, 0.0, 0.0), base.state.size)
	_check(_world.ruins.is_empty(), "ein Neubau räumt sie weg")
	# Schäden aus dem Nebel und ihre Reparatur
	var own := _structure("headquarters")
	var state := own.state.duplicate()
	state.health = 0.45
	own.apply(state)
	_check(own._breakage.holes.size() == 5 and own._breakage._soot > 0.2, "auch ungesehene Treffer hinterlassen Spuren")
	state.health = 1.0
	own.apply(state)
	_check(own._breakage.holes.is_empty() and own._breakage._soot == 0.0, "die Reparatur schließt alle Löcher")


## Jede zweite Karte, der Teil mit `_2` nimmt die übrigen
func _maps_of(part: String) -> Array:
	return range(int(not part.ends_with("_2")), Landscapes.MAPS.size(), 2).map(func(i: int) -> String: return Landscapes.MAPS[i])


func _test_clutter() -> void:
	for map in Landscapes.MAPS:
		_main.map = map
		_main.start(0, 1, -1)
		var kinds := {}
		var blocked := 0
		var rows := Landscapes.rows(Landscapes.read(map))
		for prop in _props():
			kinds[prop.kind] = kinds.get(prop.kind, 0) + 1
			var cell := Vector2i(floori(prop.position.x / CELL), floori(prop.position.z / CELL))
			blocked += int(rows[cell.y][cell.x] in ["#", "~", "$", "%", "o"])
		_check(kinds.size() >= 7 and kinds.pole >= 4 and blocked == 0, "%s: %d Arten Kleinkram, nichts im Wasser oder im Fels" % [map, kinds.size()])


## Ein Panzer rollt über ein Auto, dann bekommt alles andere sein Fett weg.
func _test_props() -> void:
	# Hier führt der Weg des Panzers an nichts vorbei, dem er ausweichen müsste.
	_main.map = "kleinstadt"
	_main.start(0, 1, -1)
	var field: Battlefield = _main.get_node("Battlefield")
	var props := field.props
	var sounds: Sounds = _main.get_node("Sounds")
	var tank := _own("heavy")[0]
	var way := (field.ground(field.size.x / 2.0, tank.position.z) - tank.position).normalized()
	var car := props._add("saloon", tank.position + way * 16.0, 0.4)
	props.blast(car.position + Vector3(9.0, 0.0, 0.0), 3.0)
	_check(props._alarmed.has(car) and not car.spent, "eine Explosion in der Nähe löst den Alarm aus")
	_check(sounds._lasting["car_alarm"].has(car.get_instance_id()), "und der ist zu hören")
	var goal := tank.position + way * 34.0
	_simulation.order_move(0, PackedInt32Array([tank.id]), Vector2(goal.x, goal.z), false)
	for i in 80:
		_advance(1)
		if car.is_flat:
			break
	_check(car.is_flat and not props._alarmed.has(car), "der Panzer walzt das Auto platt, der Alarm verstummt")
	_advance(4)
	_check(car.get_aabb().size.y > 1.0 and car._pressed == 1.0 and car.motion == Prop.Motion.REST, "danach bleibt es liegen")

	var at := goal + way * 20.0
	var struck := func(kind: String, force: Props.Force) -> Prop:
		var prop := props._add(kind, at, 0.0)
		props._strike(prop, force, Vector3.RIGHT)
		return prop
	var pass_time := func(seconds: float) -> void:
		for i in int(seconds * 20.0):
			_world.effects.advance(0.05)
	# Zu hören ist nur, was in der Nähe der Kamera geschieht.
	(_main.get_node("CameraRig") as RtsCamera).look_at_point(at, 0.0)
	await process_frame
	await process_frame
	var toilet: Prop = struck.call("toilet", Props.Force.BLAST)
	var highest := 0.0
	for i in 160:
		pass_time.call(0.05)
		highest = maxf(highest, toilet.position.y - at.y)
	_check(highest > 6.0 and toilet.motion == Prop.Motion.REST, "das Toilettenhäuschen fliegt %.0f m hoch und landet wieder" % highest)
	var hydrant: Prop = struck.call("hydrant", Props.Force.WHEELS)
	_check(hydrant.spent and not sounds._lasting["water"].is_empty(), "aus dem Hydranten schießt Wasser")
	var bale: Prop = struck.call("bale", Props.Force.SHOT)
	pass_time.call(2.0)
	_check(bale.spent and bale.position.distance_to(at) > 1.5, "der Heuballen rollt brennend davon")
	var snowman: Prop = struck.call("snowman", Props.Force.SHOT)
	_check(snowman.mesh == PropFactory.mesh("snow_body") and _props().any(func(p: Prop) -> bool: return p.kind == "snow_head"), "der Schneemann verliert den Kopf")
	struck.call("melon_stand", Props.Force.BLAST)
	_check(_props().filter(func(p: Prop) -> bool: return p.kind == "melon").size() == 16, "Melonen fliegen durch die Luft")
	# Eine Leitung hat vielleicht schon der Panzer auf dem Gewissen.
	var standing := _props().filter(func(p: Prop) -> bool: return p.kind == "pole" and not p.spent)
	var pole: Prop = standing.filter(func(p: Prop) -> bool: return p.line.size() == 2)[0]
	props.cross(pole.position, 1.0, Vector3.RIGHT, true)
	pass_time.call(5.0)
	var fallen := standing.filter(func(p: Prop) -> bool: return p.spent)
	_check(fallen.size() >= 3 and fallen.size() <= 7 and fallen.all(func(p: Prop) -> bool: return p.basis.y.y < 0.2), "%d Strommasten fallen nacheinander" % fallen.size())
	var spans := props._spans.size()
	field.level(Vector2(pole.position.x, pole.position.z), Vector2(12, 12))
	await process_frame
	_check(not is_instance_valid(pole) and props._spans.size() == spans - 2, "ein Bauplatz wird auch davon geräumt")
	pass_time.call(40.0)
	_check(props._moving.is_empty() and props._later.is_empty(), "am Ende kommt alles zur Ruhe")
	_main.map = Landscapes.MAPS[0]


## Häuser und alles, was in einer Stadt herumsteht
func _test_town() -> void:
	_main.map = "kleinstadt"
	_main.start(1, 3, -1)
	_main.set_process(false)
	var field: Battlefield = _main.get_node("Battlefield")
	var town := field.town
	var effects := _world.effects
	var pass_time := func(seconds: float) -> void:
		for i in int(seconds / 0.05):
			effects.advance(0.05)
	var forms := {}
	for house in town.houses:
		forms[house.form] = forms.get(house.form, 0) + 1
	_check(forms.get("town_hall") == 1 and forms.get("petrol_station") == 2 and town.houses.size() > 55, "in der Kleinstadt stehen %d Häuser und alle Wahrzeichen" % town.houses.size())
	var kinds := {}
	for prop in _props():
		kinds[prop.kind] = true
	_check(kinds.has_all(["lantern", "signal", "gnome", "trolley", "wagon", "tanker"]), "Laternen, Ampeln, Zwerge, Einkaufswagen und Waggons stehen herum")

	var plain := town.houses.filter(func(h: House) -> bool: return h.form == "gabled")
	var house: House = plain[0]
	var inside := Vector2(house.position.x, house.position.z)
	var moved := town.outside(inside + Vector2(1.0, 0.5))
	_check(not house.covers(Vector3(moved.x, house.position.y, moved.y), 0.3) and town.outside(moved).distance_to(moved) < 0.1, "Soldaten weichen den Hauswänden aus")

	# Den Zustand gibt sonst die Simulation vor.
	var states := _simulation.houses()
	var give := func(to: House, health: float) -> void:
		states[town.houses.find(to) * 4 + 3] = roundi(health * 1000.0)
		town.apply(states, _world.house_types, false)
	town.blast(house.to_global(Vector3(0.0, 1.0, 5.5)), 4.6)
	_check(house.breakage.wounds().size() == 1 and not house.is_fallen, "ein Treffer reißt ein Loch ins Haus")
	give.call(house, 0.3)
	_check(house.is_burning and not house.is_fallen, "schwer beschädigt brennt es")
	give.call(house, 0.0)
	_check(house.is_fallen and town.outside(inside) == inside, "am Ende stürzt es ein")

	var wall: House = plain[1]
	town.cross(wall.to_global(Vector3(2.0, 0.0, 0.0)), false)
	_check(wall.breakage.holes.is_empty(), "Räder brechen durch keine Wand")
	town.cross(wall.to_global(Vector3(2.0, 0.0, 0.0)), true)
	_check(not wall.breakage.holes.is_empty(), "ein Panzer bricht durch die Wand")

	var hall: House = town.houses.filter(func(h: House) -> bool: return h.form == "town_hall")[0]
	var before := hall.hands[1].rotation.z
	town.blast(hall.to_global(Vector3(3.0, 1.0, 8.0)), 4.6)
	pass_time.call(0.6)
	_check(absf(hall.hands[1].rotation.z - before) > 1.0 and not hall.is_fallen, "die Rathausuhr dreht durch")

	var petrol: House = town.houses.filter(func(h: House) -> bool: return h.form == "petrol_station")[0]
	var price := petrol.prices.text
	town.blast(petrol.position + Vector3(9.0, 0.0, 0.0), 4.6)
	pass_time.call(1.7)
	_check(petrol.prices.text != price and petrol.prices.text.contains("9,90"), "die Spritpreise schießen in die Höhe")

	var props := field.props
	var pick := func(kind: String) -> Prop: return _props().filter(func(p: Prop) -> bool: return p.kind == kind)[0]
	var gnome: Prop = pick.call("gnome")
	var ground := gnome.position.y
	props._strike(gnome, Props.Force.BLAST, Vector3.RIGHT)
	var highest := 0.0
	for i in 60:
		effects.advance(0.05)
		highest = maxf(highest, gnome.position.y - ground)
	_check(highest > 10.0, "der Gartenzwerg fliegt %.0f m hoch" % highest)
	var trolley: Prop = pick.call("trolley")
	var start := trolley.position
	props._strike(trolley, Props.Force.WHEELS, Vector3.RIGHT)
	pass_time.call(3.0)
	_check(trolley.position.distance_to(start) > 4.0 and trolley.basis.y.y > 0.99, "der Einkaufswagen rollt %.0f m auf seinen Rädern davon (%.2f)" % [trolley.position.distance_to(start), trolley.basis.y.y])
	var wagon: Prop = pick.call("wagon")
	start = wagon.position
	props._strike(wagon, Props.Force.WHEELS, (wagon.basis.x + wagon.basis.z).normalized())
	pass_time.call(4.0)
	var off := wagon.position - start
	_check(off.length() > 1.0 and absf(off.dot(wagon.basis.z)) < 0.2, "ein Waggon rollt nur auf den Schienen")
	var tanker: Prop = pick.call("tanker")
	props._strike(tanker, Props.Force.BLAST, tanker.basis.z)
	pass_time.call(4.0)
	_check(tanker.basis.y.y < 0.5, "der Kesselwagen kippt um")
	var lantern: Prop = pick.call("lantern")
	props.cross(lantern.position, 1.0, Vector3.RIGHT, true)
	pass_time.call(2.0)
	_check(lantern.basis.y.y < 0.3, "die Laterne knickt um")
	pass_time.call(90.0)
	_check(props._moving.is_empty() and props._later.is_empty() and town._later.is_empty(), "am Ende kommt alles zur Ruhe")
	_main.set_process(true)
	_main.map = Landscapes.MAPS[0]


## Jede Nation baut anders, aber überall passen Fahrzeuge, Hubschrauber und das Lazarett hinein.
func _test_nations() -> void:
	const NAMES: Array[String] = ["USA", "Europa", "China", "Russland", "Ukraine"]
	var sizes: Dictionary[String, Vector2] = {}
	for type in _world.structure_types:
		sizes[type.id] = type.size
	var shapes := {}
	for faction in NAMES.size():
		var solids: Dictionary[String, TriangleMesh] = {}
		var beyond: Array[String] = []
		for id in sizes:
			var model := StructureFactory.build(id, sizes[id], faction)
			var box: AABB = model.body.get_aabb()
			var half := sizes[id] / 2.0 + Vector2.ONE * 0.15
			if id not in ["pipeline", "trench"] and (maxf(-box.position.x, box.end.x) > half.x or maxf(-box.position.z, box.end.z) > half.y):
				beyond.append(id)
			solids[id] = model.body.generate_triangle_mesh()
			if id in ["headquarters", "barracks", "vehicle_factory", "airfield", "power_plant"]:
				shapes[box] = true
			if id in ["headquarters", "vehicle_factory", "barracks"]:
				# Ausfahrt von der Mitte bis zum vorderen Rand
				var blocked := 0
				for x: float in [-1.7, 0.0, 1.7]:
					for y: float in [0.8, 1.8, 2.8]:
						blocked += int(not solids[id].intersect_segment(Vector3(x, y, 1.0), Vector3(x, y, sizes[id].y / 2.0 + 0.5)).is_empty())
				_check(blocked == 0, "%s: Ausfahrt frei (%s)" % [NAMES[faction], id])
		_check(beyond.is_empty(), "%s: kein Gebäude steht über seine Fläche hinaus %s" % [NAMES[faction], beyond])
		var floor_at: Dictionary = solids.barracks.intersect_ray(Vector3(0.0, 20.0, -6.3), Vector3.DOWN)
		_check(absf(floor_at.position.y - AnnexFactory.BARRACKS_ROOF) < 0.2, "%s: das Lazarett passt aufs Dach" % NAMES[faction])
		var misplaced := PackedStringArray()
		for type in _world.structure_types:
			var half: Vector2 = type.size / 2.0 + Vector2.ONE * 0.3
			for annex: Dictionary in type.annexes:
				var mesh: ArrayMesh = AnnexFactory.build(annex.id, type.size, faction).mesh
				var box := mesh.get_aabb()
				var solid := mesh.generate_triangle_mesh()
				var ways: Array[Vector3] = []
				if type.stands:
					# Die Bahnen müssen in voller Breite der Flügel frei bleiben.
					for stand in BuildingParts.STANDS:
						for wing: float in [-3.8, -1.5, 0.0, 1.5, 3.8]:
							ways.append_array([Vector3(stand.x + wing, 1.2, half.y), Vector3(stand.x + wing, 3.2, half.y)])
				elif type.pads:
					for pad in BuildingParts.PADS:
						ways.append_array([Vector3(pad.x - 3.4, 1.2, half.y), Vector3(pad.x, 1.2, half.y), Vector3(pad.x + 3.4, 1.2, half.y)])
				elif type.has_gate:
					ways.append(Vector3(0.0, 1.8, half.y))
				var is_blocked := ways.any(func(way: Vector3) -> bool:
					return not solid.intersect_segment(Vector3(way.x, way.y, -half.y if type.stands else 1.0), way).is_empty())
				if maxf(-box.position.x, box.end.x) > half.x or maxf(-box.position.z, box.end.z) > half.y or is_blocked:
					misplaced.append(annex.id)
		_check(misplaced.is_empty(), "%s: jeder Ausbau passt auf die Fläche und lässt das Tor frei %s" % [NAMES[faction], misplaced])
		var covered := 0
		for pad in BuildingParts.PADS:
			for i in 9:
				var out := Vector2.from_angle(i * TAU / 8.0) * (0.0 if i == 8 else 4.0)
				var at := Vector3(pad.x + out.x, 0.4, pad.y + out.y)
				covered += int(not solids.airfield.intersect_ray(at, Vector3.UP).is_empty())
		_check(covered == 0, "%s: alle drei Landeplätze sind frei" % NAMES[faction])
	_check(shapes.size() == NAMES.size() * 5, "die fünf großen Gebäude sehen überall anders aus")

	# Bewegung nur mit Strom, manches nur während der Fertigung
	_main.start(0, 1, -1)
	var base := _structure("headquarters")
	var state := base.state.duplicate()
	var moved := func(view: StructureView, when: StringName) -> bool:
		var before := view._travel.duplicate()
		view._process(0.1)
		var result := false
		for i in view._movers.size():
			if view._moves[i].when == when:
				result = result or view._travel[i] != before[i]
		return result
	_check(moved.call(base, &"powered") and base._body.get_instance_shader_parameter(&"powered") == 1.0, "das Radar dreht sich, und es brennt Licht")
	_world.show_blackout(0, true)
	_check(not moved.call(base, &"powered") and base._body.get_instance_shader_parameter(&"powered") == 0.0, "bei Strommangel steht es im Dunkeln")
	_check(moved.call(base, &"built"), "die Fahne weht trotzdem")
	_world.show_blackout(0, false)
	state.built = 0.5
	base.apply(state)
	_check(not moved.call(base, &"built") and not base.is_powered(), "auf der Baustelle bewegt sich nichts")
	var kind := _world.structure_types.find_custom(func(type: Dictionary) -> bool: return type.id == "vehicle_factory")
	var plant := _world.new_structure_view(kind, 0)
	_world.add_child(plant)
	state = {built = 1.0, health = 1.0, annex = -1.0, gun = 0.0, size = sizes.vehicle_factory, queue = PackedInt32Array(), visible = true}
	plant.apply(state)
	_check(not moved.call(plant, &"busy") and not plant.is_busy(), "ohne Auftrag ruht der Kran im Werk")
	_world.effects.fabricate(plant, 1.0)
	_check(plant.spark == 0.0, "und niemand schweißt")
	state.queue = PackedInt32Array([0])
	plant.apply(state)
	_world.effects.fabricate(plant, 1.0)
	_check(moved.call(plant, &"busy") and plant.spark > 0.0 and not plant.sparks().is_empty(), "während der Fertigung schwenkt er, und es wird geschweißt")
	plant.free()


func _props() -> Array[Prop]:
	var found: Array[Prop] = []
	for child in _main.get_node("Battlefield").props.get_children():
		if child is Prop and not child.is_queued_for_deletion():
			found.append(child)
	return found


## Der Gegner überrennt einen untätigen Spieler.
func _test_results() -> void:
	_main.match_seed = 5
	_main.start(0, 3, 3)
	_main._counts = true
	var promoted := false
	for i in 9000:
		_main._process(5.0 / 30.0)
		promoted = promoted or _world.vehicles.values().any(func(v: VehicleView) -> bool: return v.rank > 0)
		if _simulation.winner() >= 0:
			break
	_main.match_seed = -1
	_check(_simulation.winner() == 1, "der Gegner gewinnt")
	_check(promoted, "bewährte Einheiten steigen im Rang")
	var hud: Hud = _main.get_node("Interface/Hud")
	await process_frame
	_check(hud.results.visible and not hud.menu.visible, "danach kommt die Auswertung")
	_check(root.get_visible_rect().encloses(hud.results.get_global_rect()), "sie passt auf den Bildschirm")
	var courses := [_simulation.course(0), _simulation.course(1)]
	_check(courses[0].strength.size() == courses[1].strength.size() and courses[0].strength[-1] == 0.0 and courses[1].strength[-1] > 0.0
		and courses[1].income[-1] > 0.0 and courses[1].destroyed[-1] <= _simulation.record(1).worth, "sie kennt den Verlauf beider Seiten")
	_check(_simulation.record(1).units_destroyed == _simulation.record(0).units_lost, "die Bilanzen passen zueinander")
	var plans: Array = hud.results._table.get_children().filter(func(cell: Node) -> bool: return cell is Label and "," in cell.text)
	_check(plans.size() == 1 and "ab 0:00" in plans[0].tooltip_text, "die Auswertung verrät, wie der Computer gespielt hat")
	await _test_report(hud)
	await _test_seeking(hud)
	_test_career(hud)


## Reiter, Auszeichnungen und Zeitleiste der Auswertung
func _test_report(hud: Hud) -> void:
	var results := hud.results
	var report := results._report
	for tab in Results.TABS.size():
		results._tabs[tab].button_pressed = true
		await process_frame
		_check(results._pages[tab].visible and results._pages.filter(func(page: Control) -> bool: return page.visible).size() == 1
			and root.get_visible_rect().encloses(results.get_global_rect()), "der Reiter %s passt auf den Bildschirm" % Results.TABS[tab])
	_check(results._awards.get_child_count() == report.awards().size() and report.awards().size() >= 2
		and report.awards().all(func(award: Dictionary) -> bool: return not "%" in award.text), "die Auswertung verleiht Auszeichnungen")
	for button in results._courses:
		button.button_pressed = true
	_check(results._chart._series.size() == 2 and results._chart._top >= 1000.0, "der Verlauf lässt sich umschalten")
	(results._players.get_child(1) as Button).button_pressed = true
	var kills: int = report.types(1).reduce(func(sum: int, row: Dictionary) -> int: return sum + row.kills, 0)
	var record := report.records[1]
	_check(kills == record.units_destroyed + record.structures_destroyed and results._types.get_child_count() == report.types(1).size(),
		"je Typ stehen Gebautes, Verlorenes und Abschüsse da")
	var best := report.types(1)[0]
	var victims := report.victims_of(1, best.thing)
	_check(victims.size() > 0 and report.killers_of(0, victims[0][0]).any(func(entry: Array) -> bool: return entry[0] == best.thing and entry[2] == victims[0][2]),
		"wer wen zerstört hat, stimmt von beiden Seiten")
	_check(report.income(1) > 0 and record.income.size() == report.sources.size() and record.spent.size() == report.expenses.size(),
		"die Wirtschaft ist nach Posten aufgeschlüsselt")
	_check(not report.battles.is_empty() and report.moments.any(func(moment: Dictionary) -> bool: return moment.type == "beaten" and moment.player == 0),
		"die Zeitleiste kennt Gefechte und Niederlagen")
	_check(report.moments.all(func(moment: Dictionary) -> bool: return not report.describe(moment).is_empty()), "zu jedem Zeichen gibt es einen Text")


## Ein Klick auf die Zeitleiste springt in die Wiederholung, der Balken vor und zurück.
func _test_seeking(hud: Hud) -> void:
	var timeline := hud.results._timeline
	var end := _simulation.tick()
	var spot := timeline._spots[0]
	var motion := InputEventMouseMotion.new()
	motion.position = spot.at
	timeline._gui_input(motion)
	_check(timeline._hovered == spot, "unter der Maus steht, was geschah")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = spot.at
	timeline._gui_input(click)
	var arrive := func() -> void:
		for i in 4000:
			if _main._seek < 0:
				break
			_main._process(1.0 / 60.0)
	_check(_main._seek >= 0 and not hud.results.visible and hud.watch.visible, "die Wiederholung spult vor")
	arrive.call()
	var wanted := roundi(maxf(spot.seconds - Timeline.LEAD, 0.0) * 30.0)
	_check(_simulation.is_replay() and _simulation.tick() == wanted and _simulation.last_tick() == end and _main._running,
		"der Klick springt an die Stelle")
	var rig: RtsCamera = _main.get_node("CameraRig")
	_check(Vector2(rig.position.x, rig.position.z).distance_to(spot.position) < 1.0, "die Kamera zeigt den Ort")
	_check(_world.vehicles.size() > 0 and _world.structures.size() > 0, "dort steht, was damals stand")
	hud.watch._speeds[3].button_pressed = true
	for target: float in [0.75, 0.25]:
		var press := click.duplicate() as InputEventMouseButton
		press.position = Vector2(hud.watch._progress.size.x * target, 4.0)
		hud.watch._on_progress_input(press)
		arrive.call()
		_check(absi(_simulation.tick() - roundi(end * target)) <= 1 and hud.watch.speed == 4.0, "der Balken springt auf %d %%" % (target * 100))
	var at := _simulation.tick()
	_main._process(0.5)
	_check(_simulation.tick() > at, "von dort läuft sie weiter")
	_main._leave()
	_check(hud.menu.visible, "danach geht es zum Menü")


## Die dauerhafte Bilanz zählt jede Partie einmal.
func _test_career(hud: Hud) -> void:
	var career := Career.new()
	_check(career.total("matches") == 1 and career.total("wins") == 0 and career.total("streak") == -1, "die Niederlage steht in der Bilanz")
	var report := hud.results._report
	_check(career.note(report, 0, true, "Menschen", "Flusstal", _simulation.fingerprint()).is_empty() and career.total("matches") == 1,
		"dieselbe Partie zählt kein zweites Mal")
	for i in 2:
		career.note(report, 1, true, "Menschen", "Flusstal", "probe%d" % i)
	career = Career.new()
	_check(career.total("wins") == 2 and career.total("best_streak") == 2 and career.group("foes").size() == 2 and career.units()[0][4] > 0,
		"Siege, Serien und Einheiten bleiben gespeichert")
	hud.menu.career_page.fill()
	_check(hud.menu.career_page._tiles.get_child_count() == 6 and hud.menu.career_page._left.get_child_count() > 6, "die Seite Bilanz zeigt sie")
	hud.menu.career_page._on_erase()
	_check(Career.new().total("matches") == 3, "Löschen fragt erst nach")
	hud.menu.career_page._on_erase()
	_check(Career.new().total("matches") == 0 and not hud.menu.career_page._tiles.get_child_count(), "danach beginnt die Bilanz von vorn")


func _test_landscapes(maps: Array) -> void:
	for map: String in maps:
		_main.map = map
		_main.start(0, 1, -1)
		await process_frame
		var field: Battlefield = _main.get_node("Battlefield")
		var cells := Landscapes.rows(Landscapes.read(map))
		_check(field.size == Vector2(cells[0].length(), cells.size()) * CELL and field.look == Landscapes.look(Landscapes.read(map)),
			"die Karte %s wird aufgebaut" % Landscapes.about(Landscapes.read(map)).name)
		_test_plants(field, cells)
	if maps[-1] != Landscapes.MAPS[-1]:
		return
	# Mit einem Panzer durch den nächsten Wald auf der letzten Karte
	var forest: Forest = _main.get_node("Battlefield").forest
	var tank := _own("heavy")[0]
	var deep := func(cell: Vector2i) -> bool: return forest._is_wooded(cell + Vector2i.ONE) and forest._is_wooded(cell - Vector2i.ONE)
	var trees: Array = forest._trees.keys().filter(deep).map(func(cell: Vector2i) -> Vector3:
		return forest._trees[cell][0].place.origin)
	trees.sort_custom(func(a: Vector3, b: Vector3) -> bool:
		return a.distance_squared_to(tank.position) < b.distance_squared_to(tank.position))
	_simulation.order_move(0, PackedInt32Array([tank.id]), Vector2(trees[0].x, trees[0].z), false)
	for i in 120:
		_advance(1)
		if forest.is_wooded(tank.position):
			break
	_check(forest.is_wooded(tank.position), "der Panzer erreicht den Wald")
	_check(not forest._shown.is_empty(), "über ihm wird das Laub durchsichtig")
	_advance(1)
	_check(tank.concealed, "im Wald steht er getarnt")
	var wood := _simulation.ground_at(Vector2(tank.position.x, tank.position.z), tank.kind)
	_check(wood.name == "Wald" and wood.conceals and wood.effects["Tempo"] < 0 and wood.effects["Schutz vor Luftangriffen"] > 0,
		"die Brücke nennt Vor- und Nachteile")
	_main.set_process(false)
	_main._hud.show_ground(wood, tank.type.name)
	await process_frame
	await process_frame
	var hint: GroundInfo = _main._hud._ground_info
	_check(hint.visible and hint.get_global_rect().end.y < _main._hud.minimap.global_position.y, "der Hinweis steht über der Übersichtskarte")
	_main.set_process(true)
	_check(_simulation.ground_at(Vector2(tank.position.x, tank.position.z), -1).effects.is_empty(), "ohne Auswahl gibt es nur eine Beschreibung")
	_check(forest.knock(tank.position, 9.0) > 0, "Bäume lassen sich fällen")
	_main.map = Landscapes.MAPS[0]


## Außerhalb der Wälder wächst nur Vereinzeltes, und nichts davon steht im Weg.
func _test_plants(field: Battlefield, cells: PackedStringArray) -> void:
	var kinds := {}
	for group in ["trees", "undergrowth", "bank", "open"]:
		for kind: String in field.look[group]:
			kinds[kind] = true
	_check(kinds.size() >= 6, "dort wachsen %d Arten" % kinds.size())
	var forest := field.forest
	var misplaced := 0
	var alone: Array[Vector3] = []
	var open := 0
	for y in cells.size():
		for x in cells[y].length():
			var at := Vector3((x + 0.5) * CELL, 0.0, (y + 0.5) * CELL)
			open += int(cells[y][x] in [".", "^"])
			if not forest.grows(at):
				continue
			if cells[y][x] in ["#", "$", "%", "o"]:
				misplaced += 1
			elif cells[y][x] == ".":
				alone.append(at)
	_check(misplaced == 0, "kein Fels, kein Lager und kein Ölfeld ist zugewachsen")
	# Sonnenblumenfelder zählen mit, sie sind höchstens sechsmal 63 Zellen groß.
	_check(alone.size() > 20 and alone.size() < open * 0.12 + 400, "auf freiem Feld stehen einzelne Gewächse (%d von %d Zellen)" % [alone.size(), open])
	var spot := alone[0]
	field.level(Vector2(spot.x, spot.z), Vector2(12, 12))
	_check(not forest.grows(spot), "auf einem Bauplatz wird gerodet")
	_check(forest.knock(alone[-1], 3.0) > 0, "auch einzelne Gewächse lassen sich umfahren")


## Hafen, Kulisse und Straßen am Rand der Karte, dazu Lager, die hochkant stehen.
func _test_scenery() -> void:
	var begin := func(map: String) -> Battlefield:
		_main.map = map
		_main.start(0, 1, -1)
		return _main.get_node("Battlefield")
	for map: String in ["containerhafen", "fischerdorf"]:
		var field: Battlefield = begin.call(map)
		var rows := Landscapes.rows(Landscapes.read(map))
		var symbol := func(at: Vector2) -> String:
			var cell := Vector2i((at / CELL).floor())
			return rows[cell.y][cell.x] if Rect2i(0, 0, rows[0].length(), rows.size()).has_point(cell) else "~"
		var harbour := field.harbour
		var on_edge := harbour.quays.all(func(quay: Dictionary) -> bool:
			return symbol.call(quay.at - quay.out * 2.0) == "P" and symbol.call(quay.at + quay.out * 2.0) == "~")
		_check(harbour.quays.size() >= 1 and on_edge, "%s: %d Kais, jeder genau am Wasser" % [map, harbour.quays.size()])
		var afloat := harbour._afloat.filter(func(ship: MeshInstance3D) -> bool: return symbol.call(Vector2(ship.position.x, ship.position.z)) == "~")
		_check(afloat.size() >= 3 and afloat.size() == harbour._afloat.size(), "%d Schiffe und Tonnen schwimmen, keine liegt an Land" % afloat.size())
	_check((_main.get_node("Battlefield") as Battlefield).harbour._lamps.size() == 1, "vor dem Fischerdorf leuchtet ein Leuchtturm")
	_check(not begin.call("containerhafen").harbour._jibs.is_empty(), "im Containerhafen stehen Kräne")

	for map: String in ["huettenwerk", "gartenstadt", "kohlenrevier"]:
		var field: Battlefield = begin.call(map)
		var inside := Rect2(Vector2.ZERO, field.size)
		_check(field.exits.size() >= 2 and field.exits.all(func(exit: Dictionary) -> bool:
			return field.is_on_way(exit.from + exit.way * 60.0) and not inside.has_point(exit.from + exit.way * CELL)), "%s: %d Straßen führen über den Rand hinaus" % [map, field.exits.size()])
		var places := field.backdrop._places
		_check(places.size() >= 2 and places.all(func(place: Dictionary) -> bool:
			return not inside.has_point(place.at) and not field.is_on_way(place.at)), "%d Bauten stehen jenseits davon, keiner auf der Straße" % places.size())
		var rig: RtsCamera = _main.get_node("CameraRig")
		var hides := func(place: Dictionary) -> bool:
			for i in 40:
				field.backdrop._process(0.05)
			return place.view.transparency == 1.0 and not place.view.visible
		var south := places.filter(func(place: Dictionary) -> bool: return place.at.y > field.size.y)
		var north := places.filter(func(place: Dictionary) -> bool: return place.at.y < 0.0)
		for place: Dictionary in south.slice(0, 1):
			rig.look_at_point(Vector3(place.at.x, 0.0, field.size.y - 40.0), 0.0)
			await process_frame
			_check(hides.call(place), "was vor der Kamera stünde, blendet sich aus")
		for place: Dictionary in north.slice(0, 1):
			rig.look_at_point(Vector3(place.at.x, 0.0, 40.0), 0.0)
			await process_frame
			_check(not hides.call(place) and place.view.transparency == 0.0, "was dahinter steht, bleibt zu sehen")

	begin.call("huettenwerk")
	_simulation.viewer = -1
	_advance(1)
	var upright := 0
	var lying := 0
	for depot: DepotView in _world.depots.values():
		var yard: Node3D = depot.get_child(0)
		var is_turned := absf(yard.rotation.y) > 1.0
		_check(is_turned == (depot._size.y > depot._size.x), "der Hof liegt wie seine Fläche")
		upright += int(is_turned)
		lying += int(not is_turned)
	_check(upright >= 4 and lying >= 4, "%d Lager stehen hochkant, %d quer" % [upright, lying])
	_main.map = Landscapes.MAPS[0]


func _test_menu_and_selection(camera: RtsCamera) -> void:
	var menu: Control = _main.get_node("Interface/Hud/Menu")
	_check(menu.visible, "das Spiel beginnt mit dem Menü")
	_check(_simulation.tick() == 0, "vor dem Start steht die Zeit still")
	for own in _simulation.faction_names().size():
		# Ohne Befehle des Computers, damit niemand die folgenden Prüfungen stört
		_main.start(own, (own + 2) % 5, -1)
		await process_frame
		_check(_world.vehicles.size() == 5 and _world.structures.size() == 1 and _world.depots.size() == 2,
			"Partie mit Fraktion %d startet" % own)
	_check(not menu.visible, "beim Start verschwindet das Menü")

	var tank := _own("heavy")[0]
	await _click(_commander._screen_position(tank), MOUSE_BUTTON_LEFT)
	_check(_commander.selection() == [tank], "ein Klick wählt das Fahrzeug darunter")
	await _drag(Vector2(2, 2), root.get_visible_rect().size - Vector2(2, 2))
	_check(_commander.selection().size() == 4, "ein Rahmen wählt die bewaffneten Fahrzeuge")
	await _click(_commander._screen_position(tank), MOUSE_BUTTON_LEFT)
	var start := tank.position
	await _click(root.get_visible_rect().size * Vector2(0.5, 0.2), MOUSE_BUTTON_RIGHT)
	_advance(20)
	_check(start.distance_to(tank.position) > 5.0, "ein Rechtsklick schickt es los")
	_check(_world.effects._marks._next > 0, "es hinterlässt Spuren")
	var distance := camera._wanted_distance
	await _click(Vector2(400, 300), MOUSE_BUTTON_WHEEL_UP)
	_check(camera._wanted_distance < distance, "das Mausrad zoomt")
	await _test_camera(camera)
	await _press(KEY_ESCAPE)
	_check(menu.visible, "Esc hält das Spiel an")
	await _press(KEY_ESCAPE)
	_check(not menu.visible, "Esc setzt es fort")
	await _press(KEY_T)
	_check(_commander.selection().size() == 4, "T wählt alle Kampffahrzeuge")
	await _press(KEY_F)
	_check(_commander.mission == Commander.Mission.ATTACK, "F bereitet den Angriffsmarsch vor")
	await _test_orders(tank)
	await process_frame
	_check(_panel._members.size() == 2, "die Leiste zeigt je Typ ein Bild")
	_panel._members.values()[0].pressed.emit()
	await process_frame
	_check(_commander.selection().size() == 2, "ein Klick darauf behält nur diesen Typ")
	await _press(KEY_TAB)
	_check(_commander.selection() == _own("builds"), "Tab wählt den untätigen Pionier")
	await _test_pointer(tank)
	await _test_groups(camera, tank)


## Dauerbefehle, Wegpunkte, Streife, Geleit und Rückzug
func _test_orders(tank: VehicleView) -> void:
	await _press(KEY_ESCAPE)
	_check(_commander.mission == Commander.Mission.NONE, "Esc bricht die Zielsuche ab")
	for habit: Array in [[KEY_F2, RtsSimulation.HOLDS], [KEY_F3, RtsSimulation.HOLDS_FIRE]]:
		for on: bool in [true, false]:
			await _press(habit[0])
			_advance(1)
			await process_frame
			_check(tank.has_habit(habit[1]) == on and _panel._habits[habit[1]].lit == on, "Dauerbefehl %d lässt sich schalten" % habit[1])
	var centre := root.get_visible_rect().size / 2.0
	var spots: Array[Vector2] = [centre + Vector2(-120, -160), centre + Vector2(120, -160)]
	await _press(KEY_F4)
	_check(_panel._missions[Commander.Mission.PATROL].active, "F4 wartet auf ein Ziel")
	await _click(spots[0], MOUSE_BUTTON_LEFT)
	_advance(2)
	var routes := _commander._routes()
	_check(not routes.is_empty() and routes[0].mode == RtsSimulation.ON_PATROL and routes[0].points.size() == 3, "die Streife geht hin und zurück")
	_check(_commander.mission == Commander.Mission.NONE, "nach dem Klick ist der Befehl gegeben")
	await _click(spots[0], MOUSE_BUTTON_RIGHT)
	_advance(1)
	_check(_commander._routes().is_empty(), "ein neuer Befehl beendet die Streife")
	_commander._order_at(spots[1], true)
	_advance(1)
	routes = _commander._routes()
	_check(not routes.is_empty() and routes[0].points.size() == 2, "mit Umschalt kommt ein Wegpunkt dazu")
	_commander.prepare(Commander.Mission.ESCORT)
	_commander._fulfil(Vector2.ZERO, null, false)
	_check(_commander.mission == Commander.Mission.ESCORT, "begleiten kann man nur eigene Einheiten")
	_commander._fulfil(Vector2.ZERO, _own("builds")[0], false)
	_advance(1)
	routes = _commander._routes()
	_check(not routes.is_empty() and routes[0].mode == RtsSimulation.ON_ESCORT, "sie begleiten den Pionier")
	await _press(KEY_F6)
	_advance(2)
	_check(_commander._routes().is_empty(), "F6 ruft sie zurück")
	await _press(KEY_X)
	_advance(1)


## Der Mauszeiger verrät, was ein Klick täte, und Strg beschießt jeden Punkt.
func _test_pointer(tank: VehicleView) -> void:
	var engineer := _own("builds")[0]
	var act := func(view: EntityView, forced := false) -> Commander.Act:
		return _commander._act_at(_commander._screen_position(view), forced)
	var open := Vector2.ZERO
	for i in 40:
		open = root.get_visible_rect().size * Vector2(0.35 + (i % 8) * 0.05, 0.15 + i / 8 * 0.05)
		if not _commander._vehicle_at(open) and not _commander._structure_at(open):
			break
	_commander._select([], false)
	_check(act.call(tank) == Commander.Act.SELECT and _commander._act_at(open, false) == Commander.Act.NONE, "ohne Auswahl zeigt er, was man wählen kann")
	_commander._select([engineer], false)
	_check(_commander._act_at(open, false) == Commander.Act.MOVE, "über freiem Boden fährt man")
	_check(_commander._act_at(open, true) == Commander.Act.DENY, "ein Pionier kann nichts beschießen")
	var base := _structure("headquarters")
	base.health = 0.5
	_check(act.call(base) == Commander.Act.REPAIR, "über einem beschädigten Gebäude steht der Schraubenschlüssel")
	base.health = 1.0
	_commander._select([tank], false)
	_check(_commander._act_at(open, true) == Commander.Act.BOMBARD, "mit Strg wird daraus ein Fadenkreuz")
	var before := tank.position
	await _click(open, MOUSE_BUTTON_LEFT, true)
	_check(tank.selected, "Strg und Klick behält die Auswahl")
	var fired := [0]
	for i in 40:
		_advance(1)
		fired[0] += int(tank._recoil > 0.9)
	_check(fired[0] > 0 and tank.position.distance_to(before) < 60.0, "der Panzer beschießt den Boden")
	tank._process(0.02)
	_check(tank._barrel.position.length() > 0.1 and tank._gun_mesh.position == Vector3.ZERO, "beim Schuss läuft nur das Rohr zurück")
	for i in 60:
		tank._process(0.05)
	_check(tank._barrel.position.is_zero_approx(), "danach steht es wieder vorn")
	await _press(KEY_X)
	for act_kind in Commander.CURSORS:
		_check(ResourceLoader.exists("res://assets/cursors/%s.svg" % Commander.CURSORS[act_kind][1]), "Zeiger %s ist da" % Commander.CURSORS[act_kind][1])


func _test_camera(camera: RtsCamera) -> void:
	var before := camera.position
	for i in 30:
		await _click(Vector2(400, 300), MOUSE_BUTTON_WHEEL_DOWN)
	_check(is_equal_approx(camera._wanted_distance, 260.0), "es zoomt bis 260 m hinaus")
	camera._distance = 260.0
	camera._place()
	for corner: Vector2 in [Vector2(0.0, 1.0), Vector2(1.0, 1.0)]:
		var to: Vector2 = camera.bounds.size * corner
		camera.position = Vector3(to.x, 0.0, to.y)
		camera._scroll(0.0)
		camera._place()
		var seen := camera.camera.unproject_position(_world.battlefield.ground(to.x, to.y))
		_check(seen.y < root.get_visible_rect().size.y - camera.covered and camera.covered > 100.0, "die Bedienfelder verdecken die Ecke %s der Karte nicht" % corner)
	camera._wanted_distance = 75.0
	camera._distance = 75.0
	camera.position = Vector3(200, 0, 128)
	camera._place()
	await _mouse(Vector2(800, 450), MOUSE_BUTTON_MIDDLE, true)
	var grabbed := camera._level_point(Vector2(800, 450))
	var motion := InputEventMouseMotion.new()
	motion.position = Vector2(600, 550)
	motion.relative = Vector2(-200, 100)
	root.push_input(motion, true)
	camera._process(0.02)
	_check(camera._level_point(Vector2(600, 550)).distance_to(grabbed) < 1.0, "mit der mittleren Maustaste zieht man die Karte")
	await _mouse(Vector2(600, 550), MOUSE_BUTTON_MIDDLE, false)
	var at := camera.position
	camera._process(0.02)
	_check(camera.position.x > at.x, "danach rollt sie aus")
	for i in 60:
		camera._process(0.02)
	_check(camera._velocity == Vector2.ZERO, "und bleibt stehen")
	at = camera.position
	Input.action_press("camera_right")
	camera._process(0.02)
	var first := camera.position.x - at.x
	for i in 60:
		camera._process(0.02)
	at = camera.position
	camera._process(0.02)
	Input.action_release("camera_right")
	_check(first > 0.0 and first < (camera.position.x - at.x) * 0.3, "die Kamera nimmt weich Fahrt auf")
	_check(camera._edge_push(1.0) == 1.0 and camera._edge_push(10.0) < 0.6 and camera._edge_push(20.0) == 0.0, "am Rand zählt der Abstand")
	camera.look_at_point(before, 0.0)


func _test_groups(camera: RtsCamera, tank: VehicleView) -> void:
	var before := camera.position
	await _press(KEY_T)
	await _press(KEY_1, true)
	_check(_commander._mine().filter(func(v: VehicleView) -> bool: return _commander.group_of(v) == 1).size() == 4, "Strg+1 merkt sich die Auswahl")
	_commander._select([tank], false)
	await _press(KEY_2, true)
	_check(_commander.group_of(tank) == 2, "eine neue Nummer ersetzt die alte")
	await _press(KEY_1)
	_check(_commander.selection().size() == 3 and not tank.selected, "die Ziffer wählt nur, wer noch zur Gruppe gehört")
	_commander._select([], false)
	await _press(KEY_1, true)
	await _press(KEY_1)
	_check(_commander.selection().size() == 3, "ohne Auswahl bleibt die Gruppe bestehen")
	camera.jump_to(Vector2(300, 60))
	await _press(KEY_2)
	_check(camera.position.x > 250.0, "einmal gedrückt bleibt die Kamera stehen")
	await _press(KEY_2)
	_check(Vector2(camera.position.x, camera.position.z).distance_to(Vector2(tank.position.x, tank.position.z)) < 2.0, "zweimal gedrückt springt sie zur Gruppe")
	camera.position = before


func _test_minimap(camera: RtsCamera) -> void:
	var ground: Control = _main.get_node("Interface/Hud/Minimap/Ground")
	var area := ground.get_global_rect()
	_check(root.get_visible_rect().encloses(area) and area.size.x > 200.0, "die Übersichtskarte ist zu sehen")
	var before := camera.position
	await _click(area.position + area.size * Vector2(0.75, 0.5), MOUSE_BUTTON_LEFT)
	_check(camera.position.distance_to(Vector3(288, 0, 128)) < 4.0, "ein Klick darauf versetzt die Kamera")
	camera.position = before
	var tank := _own("heavy")[0]
	_commander._select([tank], false)
	var start := tank.position
	await _click(area.position + area.size * Vector2(0.4, 0.6), MOUSE_BUTTON_RIGHT)
	_advance(20)
	var way := tank.position - start
	_check(way.length() > 5.0 and way.x > 0.0 and way.z < 0.0, "ein Rechtsklick darauf schickt Fahrzeuge los")


func _test_base_building() -> void:
	var base := _structure("headquarters")
	var engineer := _own("builds")[0]
	await _click(_commander._screen_position(engineer), MOUSE_BUTTON_LEFT)
	await process_frame
	_check(_panel.visible and _panel._actions.size() == 6 and _panel._tabs.visible, "der Pionier bietet sechs Gebäude für die Wirtschaft an")
	await _press(KEY_M)
	await process_frame
	_check(_panel._actions.size() == 5 and _panel._tab == "military", "M blättert zu fünf weiteren für das Militär")
	_check(_panel._actions[0].button.disabled, "das Fahrzeugwerk braucht zuerst Nachschub")
	await _click(_panel._tabs.get_child(0).get_global_rect().get_center(), MOUSE_BUTTON_LEFT)
	await process_frame

	await _press(KEY_V)
	_check(_commander.placing == 1, "V sucht einen Platz für das Nachschubzentrum")
	await _press(KEY_ESCAPE)
	_check(_commander.placing == -1 and _main._running, "Esc bricht nur die Suche ab")
	await _press(KEY_V)
	await _click_at(base.position, MOUSE_BUTTON_LEFT)
	_check(_world.structures.size() == 1 and _commander.placing == 1, "auf der Zentrale lässt sich nicht bauen")
	await _press(KEY_R)
	_check(_commander._facing == 1 and not _main._hud.development.visible, "R dreht es, statt die Entwicklung zu öffnen")
	var before := _simulation.supplies(0)
	await _drag_at(base.position + Vector3(9.0 * CELL, 0.0, 0.0), Vector3(0.0, 0.0, 12.0))
	_advance(1)
	_check(_world.structures.size() == 2 and _commander.placing == -1, "beim Loslassen entsteht die Baustelle")
	_check(_simulation.supplies(0) == before - 1800, "sie kostet sofort ihren Preis")
	var centre := _structure("supply_centre")
	_check(centre and not centre.is_complete(), "das Gebäude ist noch im Bau")
	_check(centre.state.facing == 0, "Ziehen dreht das Tor zur Maus")
	_advance(60)
	engineer._process(0.5)
	_check(engineer.workplace == centre.position and engineer._toil > 0.0, "dabei arbeitet er mit Schild und Arm")
	_advance(140)
	_check(centre.is_complete(), "der Pionier stellt es fertig")
	_check(engineer.workplace == Vector3.INF, "danach ruht er")
	_check(_main.get_node("Interface/Hud").get_node("%Feed").get_child_count() > 0, "eine Meldung sagt es dem Spieler")
	_check(_own("hauls").size() == 1, "ein Transporter ist dabei")
	before = _simulation.supplies(0)
	_advance(200)
	_check(_simulation.supplies(0) > before, "er bringt Nachschub")


## Das Auswahlfenster bleibt, wo es ist, und verkauft nur nach einer Nachfrage.
func _test_selling(centre: StructureView) -> void:
	_commander._select([], false)
	centre.selected = true
	await process_frame
	await process_frame
	var place := _panel.get_global_rect()
	var spot := _panel._sell.get_global_rect()
	_check(_panel._queue.get_child_count() == CommandPanel.QUEUE_SLOTS, "die Warteschlange zeigt alle Plätze")
	for i in 9:
		_simulation.order_produce(0, centre.id, centre.state.products[0])
	_advance(1)
	await process_frame
	await process_frame
	_check(_panel.get_global_rect() == place and _panel._sell.get_global_rect() == spot, "auch voll verschiebt sie weder Fenster noch Knöpfe")
	_check(place.end.x < 600.0, "das Fenster bleibt im linken Drittel")
	for i in 9:
		_simulation.order_cancel(0, centre.id, 0)
	_advance(1)
	await _press(KEY_DELETE)
	await process_frame
	_check(_world.structures.has(centre.id) and "Wirklich" in _panel._sell.text, "Entf fragt erst nach")
	_panel._sell._process(SellButton.PATIENCE)
	await process_frame
	_check(not "Wirklich" in _panel._sell.text, "ohne Antwort verfällt die Nachfrage")
	_panel._sell.update(900, 7.2, true)
	_check(_panel._sell.disabled and "8 s" in _panel._sell.text, "unter Beschuss ist der Knopf gesperrt")
	_commander._select(_own("builds"), false)
	for i in 3:
		await process_frame
	_check(_panel.get_global_rect().end.y <= 885.0, "das Fenster des Pioniers ragt nicht aus dem Bild")
	await _press(KEY_Z)
	_advance(1)
	await process_frame
	_check(_own("builds")[0].tends and _panel._habits[RtsSimulation.TENDS].lit, "die Auto-Reparatur lässt sich einschalten")
	_panel._habits[RtsSimulation.TENDS].pressed.emit()
	_advance(1)
	await process_frame
	_check(not _own("builds")[0].tends and not _panel._habits[RtsSimulation.TENDS].lit, "und wieder aus")


## F1 hält das Gefecht an und schlägt nach, was ausgewählt ist.
func _test_handbook() -> void:
	var book: Handbook = _main._hud.handbook
	var base := _structure("headquarters")
	_commander._select([], false)
	base.selected = true
	await _press(KEY_F1)
	_check(book.visible and not _main._running, "F1 öffnet das Feldhandbuch und hält das Gefecht an")
	_check(book._tab == Handbook.Tab.STRUCTURES and book._chosen[Handbook.Tab.STRUCTURES] == base.kind, "es zeigt das gewählte Gebäude")
	for tab in Handbook.TABS.size():
		book._turn_to(tab)
		_check(book._page.get_child_count() > 0, "Seite „%s“ hat Inhalt" % Handbook.TABS[tab])
	for kind in _world.unit_types.size():
		_check(Briefing.ROLES.has(_world.unit_types[kind].category), "%s hat einen Text" % _world.unit_types[kind].name)
	for type in _world.structure_types:
		_check(Briefing.STRUCTURES.has(type.id), "%s hat einen Text" % type.name)
	await _press(KEY_ESCAPE)
	_check(not book.visible and _main._running, "Esc schließt es, und es geht weiter")


func _test_production() -> void:
	var centre := _structure("supply_centre")
	await _click_at(centre.position + Vector3(5.0, 3.0, 0.0), MOUSE_BUTTON_LEFT)
	await process_frame
	_check(_commander.selected_structure() == centre, "ein Klick wählt das Gebäude")
	await _press(KEY_C)
	_advance(1)
	await process_frame
	_check(centre.state.queue.size() == 1, "C bestellt einen Transporter")
	var before := _simulation.supplies(0)
	await _click(_panel._queue.get_child(0).get_global_rect().get_center(), MOUSE_BUTTON_LEFT)
	_advance(1)
	_check(centre.state.queue.is_empty() and _simulation.supplies(0) >= before + 600,
		"ein Klick in der Warteschlange streicht ihn wieder")
	await _press(KEY_C)
	_advance(1)
	await process_frame
	_panel._actions[0].button.right_pressed.emit()
	_advance(1)
	_check(centre.state.queue.is_empty(), "ein Rechtsklick auf das Bild ebenso")
	await _click_at(centre.position + Vector3(22.0, 0.0, -8.0), MOUSE_BUTTON_RIGHT)
	_advance(1)
	_check(centre.state.has_rally, "ein Rechtsklick setzt den Sammelpunkt")

	await _test_selling(centre)
	_commander._select(_own("builds"), false)
	await process_frame
	_panel.show_tab("military")
	await process_frame
	_check(not _panel._actions[0].button.disabled, "jetzt lässt sich das Fahrzeugwerk bauen")
	_panel.show_tab("economy")
	_commander.placing = 3
	await _drag_at(_structure("headquarters").position + Vector3(2.0, 0.0, -10.0) * CELL, Vector3(12.0, 0.0, 0.0))
	_advance(300)
	var factory := _structure("vehicle_factory")
	_check(factory and factory.is_complete(), "das Fahrzeugwerk steht")
	if not factory:
		return
	_check(factory.state.facing == 3 and factory.state.size == Vector2(5, 7) * CELL
		and factory.global_basis.z.is_equal_approx(Vector3.RIGHT), "sein Tor zeigt nach Osten")
	await process_frame
	var power: Label = _main.get_node("Interface/Hud").get_node("%Power")
	_check(power.text == "2 / 6", "ohne Kraftwerk wird der Strom knapp")
	_commander._select(_own("builds"), false)
	_commander.placing = 2
	_check(_simulation.placement(0, 2, Vector2(2, 2), 0).problem == "Zu nah am Kartenrand", "die Brücke nennt den wahren Grund")
	await _click_at(_structure("headquarters").position + Vector3(-8.0, 0.0, -4.0) * CELL, MOUSE_BUTTON_LEFT)
	_advance(150)
	await process_frame
	_check(power.text == "10 / 6", "ein Kraftwerk behebt den Mangel")
	var tanks := _own("heavy").size()
	await _click_at(factory.position + Vector3(9.0, 3.0, 0.0), MOUSE_BUTTON_LEFT)
	await process_frame
	for i in 3:
		await _press(KEY_C)
	_advance(330)
	_check(_own("heavy").size() == tanks + 3, "es liefert drei Kampfpanzer")


## Förderturm auf dem Feld neben der Basis, dann seine Pipeline.
func _test_oil() -> void:
	var original: String = _main._scenario
	_main._scenario = original.replace("supplies: 8000", "supplies: 30000")
	_main.start(1, 3, -1)
	_main._scenario = original
	await process_frame
	_check(_world.oil_fields.size() == 1, "nur das Ölfeld neben der Basis ist bekannt")
	var field: OilFieldView = _world.oil_fields.values()[0]
	_check(field._wellhead.visible, "auf dem freien Feld wartet die Bohrung")
	await _build("supply_centre", _structure("headquarters").position + Vector3(9.0, 0.0, 0.0) * CELL)
	await _build("oil_derrick", field.position + Vector3(9.0, 0.0, 6.0))
	var well := _structure("oil_derrick")
	_check(well and well.is_complete() and well.position.distance_to(field.position) < 1.0, "der Förderturm rastet auf dem Ölfeld ein")
	if not well:
		return
	_check(not field._wellhead.visible, "er steht über der Bohrung")
	_choose(well)
	await process_frame
	_check("Strommangel" in _panel._details.text, "ohne Kraftwerk fehlt ihm Strom")
	await _build("power_plant", _structure("headquarters").position + Vector3(-8.0, 0.0, -2.0) * CELL)
	_simulation.order_stop(0, _commander._ids(_own("hauls")))
	_advance(12)
	var before := _simulation.supplies(0)
	_advance(120)
	_check(_simulation.supplies(0) - before == 200, "er fördert von selbst (%d in 20 s)" % (_simulation.supplies(0) - before))

	_choose(well)
	await process_frame
	_check(_panel._details.text.begins_with("Fördert 600/min"), "die Leiste nennt die Fördermenge")
	_check(_panel._actions.size() == 1 and _panel._actions[0].cost > 0, "sie bietet die Pipeline an")
	await _press(KEY_C)
	_advance(3)
	await process_frame
	_check(_world.pipes.size() >= 2, "C verlegt sie in Stücken (%d)" % _world.pipes.size())
	_check(_world.structures.values().all(func(v: StructureView) -> bool: return v.type.form != "pipeline"), "sie zählen nicht als Gebäude")
	_check(_panel._actions.size() == 1 and _panel._actions[0].cost == 0, "bis sie fertig ist, lässt sich ein Pionier schicken")
	_advance(300)
	await process_frame
	_check(well.state.connected and _world.pipes.values().all(func(p: PipeView) -> bool: return p.is_complete()), "ein Pionier stellt sie fertig")
	_check(_panel._actions.is_empty() and "Pipeline in Betrieb" in _panel._details.text, "die Leiste meldet den Betrieb")
	before = _simulation.supplies(0)
	_advance(360)
	_check(absi(_simulation.supplies(0) - before - 1000) <= 100, "damit fördert er mehr (%d in 60 s)" % (_simulation.supplies(0) - before))
	var pipe: PipeView = _world.pipes.values()[0]
	_commander.camera.look_at_point(pipe.position, 0.0)
	_check(_commander._hit(_world.pipes.values(), _commander.camera.camera.unproject_position(pipe.position)) != null, "die Maus trifft die Rohre")


## Abwurfzone, erster Versorgungsflug und einer, der nicht ankommt.
func _test_airdrop() -> void:
	var home := _structure("headquarters").position
	await _build("vehicle_factory", home + Vector3(2.0, 0.0, -10.0) * CELL)
	await _build("airfield", home + Vector3(-9.0, 0.0, 5.0) * CELL)
	await _build("drop_zone", home + Vector3(12.0, 0.0, -10.0) * CELL)
	var zone := _structure("drop_zone")
	_check(zone and zone.is_complete(), "die Abwurfzone steht")
	if not zone:
		return
	_choose(zone)
	await process_frame
	_check("Nächster Flug in" in _panel._details.text, "die Leiste zählt bis zum nächsten Flug")
	var plane: TransportView = null
	var dropped := false
	var before := 0
	var most := 0
	var units: int = _commander.unit_count(0)
	var sounds: Sounds = _main.get_node("Sounds")
	var heard := {}
	for i in 1000:
		if not dropped:
			before = _simulation.supplies(0)
		_advance(1)
		_commander.camera.look_at_point(zone.position, 0.0)
		sounds._process(1.0 / 6.0)
		for title in ["plane", "pump"]:
			if sounds._loops[title].any(func(v: AudioStreamPlayer3D) -> bool: return sounds._source(v) != null):
				heard[title] = true
		for vehicle: VehicleView in _world.vehicles.values():
			if vehicle is TransportView:
				plane = vehicle
		if not dropped and _world.get_children().any(func(node: Node) -> bool: return node is SupplyDrop):
			dropped = true
			before = _simulation.supplies(0)
		if dropped:
			most = maxi(most, _simulation.supplies(0) - before)
			if most >= 1500:
				break
	_check(plane != null, "ein Transportflugzeug kommt")
	_check(dropped and most >= 1500, "seine Kisten bringen Nachschub (%d)" % most)
	_check(heard.has("plane"), "man hört es")
	if plane and is_instance_valid(plane):
		_check(_commander.unit_count(0) == units and not plane in _commander._mine(), "es untersteht niemandem")
	for faction in _simulation.faction_names().size():
		var kind := _world.unit_types.find_custom(func(t: Dictionary) -> bool: return t.faction == faction and t.category == "cargo_plane")
		var model := _world.unit_model(kind)
		_check(model.hull.get_aabb().size.x > 10.0, "Fraktion %d hat ein Transportflugzeug" % faction)


func _choose(structure: StructureView) -> void:
	_commander._select([], false)
	structure.selected = true


## Wählt die Pioniere, sucht den Platz mit der Maus und wartet, bis das Gebäude steht.
func _build(id: String, at: Vector3) -> void:
	_commander._select(_own("builds"), false)
	_commander.place(_world.structure_types.find_custom(func(t: Dictionary) -> bool: return t.id == id))
	await _click_at(at, MOUSE_BUTTON_LEFT)
	for i in 80:
		_advance(5)
		if _structure(id) and _structure(id).is_complete():
			break


## Gräben, Sperren, Minen, ein Bunker und Trupps, die ihn besetzen oder im Schützenpanzer mitfahren.
func _test_works() -> void:
	var original: String = _main._scenario
	_main._scenario = original.left(original.find("army:")).replace("supplies: 8000", "supplies: 30000") \
		+ "army: [(role: Engineer, count: 1), (role: InfantryFightingVehicle, count: 1), (role: Infantry, count: 2)])"
	_main.start(1, 3, -1)
	_main._scenario = original
	await process_frame
	var home := _structure("headquarters").position
	var terrain: Terrain = _main.get_node("Battlefield").terrain
	await _build("barracks", home + Vector3(9.0, 0.0, 0.0) * CELL)
	await _click(_commander._screen_position(_own("builds")[0]), MOUSE_BUTTON_LEFT)
	await process_frame
	await _press(KEY_M)
	await process_frame
	await _press(KEY_M)
	await process_frame
	_check(_panel._tab == "fortification" and _panel._actions.size() == 8, "der dritte Reiter bietet acht Stellungen an")
	await _press(KEY_M)
	await process_frame
	_check(_panel._tab == "economy", "danach geht es von vorne los")

	var before := _simulation.supplies(0)
	var start := home + Vector3(-2.0, 0.0, -8.0) * CELL
	var way := Vector3(7.0, 0.0, 0.0) * CELL
	var trench := _world.structure_types.find_custom(func(t: Dictionary) -> bool: return t.id == "trench")
	_commander.place(trench)
	_commander._update_ghost()
	_check(not _commander.ghost.visible and _commander._draws_line(), "einen Graben zieht man als Linie")
	await _drag_at(start, way)
	_advance(1)
	_check(_world.works.size() >= 2 and _commander.placing == -1, "Ziehen legt ihn in Stücken an (%d)" % _world.works.size())
	_check(before - _simulation.supplies(0) == _world.works.size() * 60, "jedes Stück kostet 60 Nachschub")
	_check(is_equal_approx(terrain.at(start.x + 10.0, start.z), terrain.natural(start.x + 10.0, start.z)), "noch ist nichts ausgehoben")
	_advance(150)
	_check(_world.works.values().all(func(w: WorkView) -> bool: return w.is_complete()), "der Pionier hebt alle aus")
	var middle: Vector2 = _world.works.values()[0].to
	_check(terrain.at(middle.x, middle.y) < terrain.natural(middle.x, middle.y) - 1.0, "der Boden ist vertieft")
	_check(_simulation.ground_at(middle, -1).name == "Schützengraben", "der Bodenhinweis nennt den Graben")

	var squads := _own("infantry")
	_simulation.order_move(0, PackedInt32Array([squads[0].id]), middle, false)
	_advance(150)
	var dug_in := squads[0] as SquadView
	_check(dug_in.concealed and dug_in.position.distance_to(Vector3(middle.x, dug_in.position.y, middle.y)) < 6.0, "ein Trupp geht hinein und ist dort getarnt")
	var strays := dug_in._soldiers.filter(func(soldier: SquadView.Soldier) -> bool:
		var at := soldier.place
		return _world.trenches.leg_at(at).is_empty() or terrain.at(at.x, at.y) > terrain.natural(at.x, at.y) - 0.5)
	_check(strays.is_empty(), "kein Soldat steht neben dem Graben (%d)" % strays.size())

	var carrier := _own("seats")[0]
	_commander._select([squads[1]], false)
	_commander.camera.look_at_point(carrier.position, 0.0)
	await _click_at(carrier.position + Vector3.UP, MOUSE_BUTTON_RIGHT)
	_advance(120)
	_check(squads[1].aboard and not squads[1].visible and _world.crews.has(carrier.id), "ein Rechtsklick lässt einen Trupp in den Schützenpanzer steigen")
	_check(not squads[1].selected and _commander.unit_count(0) == 4, "er ist nicht mehr auszuwählen, zählt aber noch")
	_commander._select([carrier], false)
	await process_frame
	_check("An Bord: 1 von 1" in _panel._details.text, "die Leiste nennt ihn")
	await _press(KEY_P)
	_advance(10)
	_check(not squads[1].aboard and squads[1].visible, "P lässt ihn aussteigen")

	await _build("bunker", home + Vector3(-8.0, 0.0, 0.0) * CELL)
	var bunker := _structure("bunker")
	_check(bunker and bunker.is_complete(), "der Bunker steht")
	if not bunker:
		return
	_commander._select([squads[1]], false)
	await _click_at(bunker.position + Vector3.UP * 2.0, MOUSE_BUTTON_RIGHT)
	_advance(200)
	_choose(bunker)
	await process_frame
	_check(_world.crews.has(bunker.id) and "Besetzt" in _panel._details.text, "ein Rechtsklick besetzt ihn")
	for turn in 8:
		var aim := Vector3.RIGHT.rotated(Vector3.UP, turn * TAU / 8.0)
		var slit := bunker.embrasure(aim) - bunker.position
		_check(absf(maxf(absf(slit.x), absf(slit.z)) - 3.7) < 0.01, "geschossen wird aus der Scharte")
	await _press(KEY_P)
	_advance(20)
	_check(not _world.crews.has(bunker.id), "P räumt ihn wieder")

	var count := _world.works.size()
	await _build("minefield", home + Vector3(-7.0, 0.0, -7.0) * CELL)
	_advance(120)
	var fields := _world.works.values().filter(func(w: WorkView) -> bool: return w.is_minefield())
	_check(_world.works.size() == count + 1 and fields[0].is_complete() and fields[0].state.mines == 6, "ein Minenfeld mit sechs Minen liegt bereit")


## Im Wald fällen Pioniere erst die Bäume, dann bauen sie. Eine Schneise ist nur Rodung.
func _test_timber() -> void:
	var original: String = _main._scenario
	_main._scenario = original.left(original.find("army:")) + "army: [(role: Engineer, count: 1), (role: MainBattleTank, count: 1)])"
	_main.map = "alpenpass"
	_main.start(1, 3, -1)
	_main._scenario = original
	_main.map = Landscapes.MAPS[0]
	await process_frame
	var field: Battlefield = _main.get_node("Battlefield")
	var kind := _world.structure_types.find_custom(func(t: Dictionary) -> bool: return t.id == "power_plant")
	var home := _structure("headquarters").position
	var site := Vector3.INF
	for ring in range(6, 40):
		for step in 24:
			var at := Vector2(home.x, home.z) + Vector2.from_angle(step * TAU / 24.0) * ring * CELL
			var spot := _simulation.placement(0, kind, at, 0)
			if site == Vector3.INF and spot.problem.is_empty() and spot.trees >= 18:
				site = Vector3(spot.position.x, 0.0, spot.position.y)
	_check(site != Vector3.INF, "auch im Wald lässt sich bauen")
	if site == Vector3.INF:
		return
	var middle := Vector2(site.x, site.z)
	var trees: int = _simulation.placement(0, kind, middle, 0).trees
	_check(field.forest.is_wooded(site) and field.forest.grows(site), "dort stehen Bäume")
	_commander._select(_own("builds"), false)
	_commander.place(kind)
	_commander.camera.look_at_point(site, 0.0)
	await process_frame
	_check( Briefing.of_felling(trees) == "%d Waldfelder roden: %d s für einen Pionier" % [trees, roundi(trees * 0.8)], "der Bauplatz nennt die Rodungszeit (%s)" % Briefing.of_felling(trees))
	await _click_at(site, MOUSE_BUTTON_LEFT)
	_advance(1)
	var plant := _structure("power_plant")
	_check(plant.is_wooded() and plant.state.trees == trees and not plant._pad.visible and not plant._scaffold.visible and plant._stakes, "erst steckt nur eine Absperrung den Platz ab")
	_check(field.forest.grows(site), "bis der Pionier da ist, stehen die Bäume")
	for i in 200:
		_advance(1)
		if plant.state.trees < trees:
			break
	_check(plant.state.trees < trees and plant.state.built == 0.0 and plant.felled() > 0.0, "dann fällt er sie, und gebaut wird noch nicht")
	_check(field.forest._falling.size() > 0 and _world._felled.size() == trees - plant.state.trees, "wo er rodet, kippen sie um")
	_choose(plant)
	await process_frame
	_check("Pioniere roden, noch" in _panel._details.text, "die Leiste nennt den Rest")
	for i in 60:
		_advance(2)
		if not plant.is_wooded():
			break
	_check(plant._pad.visible and plant._scaffold.visible and not plant._stakes and not field.forest.is_wooded(site), "danach beginnt der Bau")
	_check(field.overview.get_pixelv(Vector2i(middle / CELL)).get_luminance() > (field.look.overview_forest as Color).get_luminance() + 0.05, "auf der Übersichtskarte ist der Wald weg")
	_advance(120)
	_check(plant.is_complete() and not field.forest.grows(site), "und das Kraftwerk steht")

	# Schneise durch den nächsten Streifen Wald
	var cut := Vector3.INF
	for ring in range(4, 40):
		for step in 24:
			var at := middle + Vector2.from_angle(step * TAU / 24.0) * ring * CELL
			var wooded := range(-1, 6).all(func(i: int) -> bool: return field.forest.is_wooded(Vector3(at.x + i * CELL, 0.0, at.y)))
			if cut == Vector3.INF and wooded:
				cut = Vector3(at.x, 0.0, at.y)
	var way := Vector3(4.0, 0.0, 0.0) * CELL
	var before := _simulation.supplies(0)
	_commander._select(_own("builds"), false)
	_commander.place(_world.structure_types.find_custom(func(t: Dictionary) -> bool: return t.id == "clearing"))
	await _drag_at(cut, way)
	_advance(1)
	var swathes := _world.works.values().filter(func(w: WorkView) -> bool: return w.is_clearing())
	_check(swathes.size() >= 1 and _simulation.supplies(0) >= before, "eine Schneise zieht man wie einen Graben, sie kostet nichts (%d)" % swathes.size())
	var middles := swathes.map(func(w: WorkView) -> Vector3: return Vector3(w.from.x + w.to.x, 0.0, w.from.y + w.to.y) / 2.0)
	cut = middles[0]
	for i in 400:
		_advance(2)
		if _world.works.is_empty():
			break
	_check(_world.works.is_empty() and not middles.any(field.forest.is_wooded), "ist der letzte Baum gefallen, bleibt nur die Gasse")
	_check(field.forest._stumps.visible_instance_count > 0, "Stümpfe zeigen, wo er stand")
	_check(_simulation.ground_at(Vector2(cut.x, cut.z), -1).is_empty(), "der Boden zählt nicht mehr als Wald")

	# Aus einem Spielstand geladen, sind sie schon weg.
	var gone := _world._felled.size()
	_world.reset(_main._factions)
	field.build(_simulation.map_text())
	_world.sync(_simulation)
	_check(_world._felled.size() == gone and field.forest._falling.is_empty() and not field.forest.is_wooded(cut) and not field.forest.grows(cut), "nach dem Laden ist der Wald dort ebenfalls gerodet")


## Trupps verschanzen sich in einem Wohnblock und werden herausgeschossen.
func _test_houses() -> void:
	var original: String = _main._scenario
	_main._scenario = original.left(original.find("army:")) + "army: [(role: Engineer, count: 1), (role: MainBattleTank, count: 2), (role: Infantry, count: 2)])"
	_main.map = "kleinstadt"
	_main.start(1, 3, -1)
	_main._scenario = original
	_main.map = Landscapes.MAPS[0]
	await process_frame
	var states := _simulation.houses()
	_check(_world.houses.size() == states.size() / 4 and _world.houses.size() == _main.get_node("Battlefield").town.houses.size(), "jedes Haus der Karte kennt auch die Simulation (%d)" % _world.houses.size())
	var home := _structure("headquarters").position
	var blocks := _world.houses.values().filter(func(h: House) -> bool: return h.type.id == "block")
	blocks.sort_custom(func(a: House, b: House) -> bool: return a.position.distance_to(home) < b.position.distance_to(home))
	var block: House = blocks[0]
	_check(block.form == "flats" and block.type.garrison == 3, "auf der Karte stehen Wohnblocks mit Platz für drei Trupps")

	var kind := _world.structure_types.find_custom(func(t: Dictionary) -> bool: return t.id == "bunker")
	var stand := Vector2(block.position.x, block.position.z) + Vector2(0.0, 12.0)
	var field := _simulation.planned_fire_field(0, kind, stand)
	var reaches := Array(field).map(func(rim: Vector2) -> float: return rim.distance_to(stand))
	_check(field.size() == 180 and reaches.min() < 9.0 and reaches.max() > 30.0, "neben einem Haus endet das Schussfeld an seiner Mauer (%.0f bis %.0f m)" % [reaches.min(), reaches.max()])
	var tank: VehicleView = _own("heavy")[0]
	_check(_simulation.fire_field(0, tank.id).size() == 180 and _simulation.fire_field(0, _own("builds")[0].id).is_empty(), "nur wer eine Waffe hat, hat auch ein Schussfeld")

	var squads := _own("infantry")
	_commander._select([squads[0], squads[1]], false)
	_commander.camera.look_at_point(block.position, 0.0)
	await process_frame
	var at := _commander._screen_position(block)
	_check(_commander._act_at(at, false) == Commander.Act.ENTER, "der Mauszeiger zeigt, dass ein Trupp ihn betreten kann")
	await _click_at(block.position + Vector3.UP * 3.0, MOUSE_BUTTON_RIGHT)
	for i in 12:
		_advance(60)
	_check(block.player == 0 and _world.crews.get(block.id, []).size() == 2, "ein Rechtsklick schickt beide Trupps hinein (%d)" % _world.crews.get(block.id, []).size())
	_check(block._flag != null, "auf dem Dach weht ihre Fahne")
	for turn in 8:
		var aim := Vector3.RIGHT.rotated(Vector3.UP, turn * TAU / 8.0)
		var window := block.embrasure(aim)
		_check(block.distance_to(window) < 0.6 and not block.covers(window, -2.0) and window.y < block.position.y + block.model.height, "geschossen wird aus einem Fenster")
	_commander._select([], false)
	await _click_at(block.position + Vector3.UP * 3.0, MOUSE_BUTTON_LEFT)
	await process_frame
	_check(_commander.selected_house() == block and "Besetzt" in _panel._details.text, "ein Klick wählt das Haus aus, die Leiste nennt die Trupps")
	_check("Besetzt: 2 von 3" in _panel._details.text and _panel._crew.size() == 2 and _panel._seats.get_child_count() == 3, "sie zeigt je Platz ein Feld, auch den freien")
	_panel._crew[squads[0].id].pressed.emit()
	_advance(30)
	_check(not squads[0].aboard and squads[1].aboard and block.player == 0, "ein Klick auf einen Trupp schickt nur diesen hinaus")
	await process_frame
	_check("Besetzt: 1 von 3" in _panel._details.text and _panel._crew.size() == 1, "die Leiste zieht nach")
	await _press(KEY_P)
	_advance(30)
	_check(block.player < 0 and squads.all(func(s: VehicleView) -> bool: return not s.aboard), "P schickt sie wieder hinaus")

	var tanks := PackedInt32Array(_own("armed").filter(func(v: VehicleView) -> bool: return not v.type.infantry).map(func(v: VehicleView) -> int: return v.id))
	_simulation.order_bombard(0, tanks, Vector2(block.position.x, block.position.z))
	var was_burning := false
	for i in 40:
		_advance(30)
		was_burning = was_burning or block.is_burning and not block.is_fallen
		if block.is_fallen:
			break
	_check(was_burning and block.is_fallen, "Panzer schießen das Haus in Brand und in Trümmer")
	_commander._select([squads[0]], false)
	_check(_commander._carrier_at(_commander._screen_position(block)) == null, "eine Ruine besetzt niemand mehr")


## Spähwagen, Radar, Störsender und Drohnentrupp: Gerät im Stand, Anzeigen und Störung.
func _test_recon() -> void:
	var original: String = _main._scenario
	_main._scenario = original.left(original.find("army:")) \
		+ "army: [(role: ScoutVehicle, count: 1), (role: CounterBatteryRadar, count: 1), (role: Jammer, count: 1), (role: DroneTeam, count: 1), (role: Artillery, count: 1)])"
	for faction in 5:
		_main.start(faction, 3, -1)
		_simulation.viewer = -1
		_advance(1)
		for category: String in ["scout_vehicle", "counter_battery_radar", "jammer"]:
			_check(_with_role(category, 0)._rig != null, "%s hat ein eigenes Gerät" % _with_role(category, 0).type.name)
		_check((_with_role("drone_team", 0) as SquadView)._drone != null, "%s hat eine Drohne" % _with_role("drone_team", 0).type.name)
	_main.start(1, 3, -1)
	_main._scenario = original
	await process_frame
	var radar := _with_role("counter_battery_radar", 0)
	var team := _with_role("drone_team", 0) as SquadView
	var scout := _with_role("scout_vehicle", 0)
	_simulation.order_move(0, PackedInt32Array([radar.id, team.id, scout.id]), Vector2(radar.position.x + 24.0, radar.position.z), false)
	_advance(4)
	_check(not radar.set_up and not team.set_up, "unterwegs ist nichts aufgebaut")
	_commander._select([radar], false)
	await process_frame
	_check("Baut auf" in _panel._details.text, "die Leiste sagt es")
	_advance(80)
	await process_frame
	_check(radar.set_up and "Im Einsatz" in _panel._details.text, "im Stand arbeitet das Radar")
	_check(scout.concealed, "der Spähwagen steht getarnt")
	for i in 90:
		radar._process(1.0 / 30.0)
		team._drone._process(1.0 / 30.0)
	_check(is_zero_approx(radar._rig.rotation.z) and team._drone.visible and team._drone._body.position.y > 8.0, "die Antenne steht, die Drohne ist oben")

	# Ein Drohnentrupp des Gegners sieht für seine Haubitze. Unser Radar findet sie, obwohl sie im
	# Nebel steht. Danach rückt der Störsender heran.
	_simulation.viewer = 1
	_advance(1)
	var howitzer := _with_role("artillery", 1)
	var ids := PackedInt32Array([howitzer.id, _with_role("drone_team", 1).id, _with_role("jammer", 1).id])
	var from := Vector2(team.position.x, team.position.z)
	var way := from.direction_to(Vector2(howitzer.position.x, howitzer.position.z))
	_simulation.order_move(1, PackedInt32Array([ids[0]]), from + way * 135.0, false)
	_simulation.order_move(1, PackedInt32Array([ids[1]]), from + way * 85.0, false)
	_simulation.viewer = 0
	_advance(1)
	team = _with_role("drone_team", 0) as SquadView  # Der Seitenwechsel hat alle Ansichten erneuert.
	var seen_located := false
	for i in 400:
		_advance(1)
		if _world.vehicles.has(ids[0]) and _world.vehicles[ids[0]].located:
			seen_located = true
			break
	_check(seen_located, "das Radar ortet die feuernde Haubitze")
	# Damit die Geschütze den Versuch nicht vorzeitig beenden
	var guns := PackedInt32Array([_with_role("artillery", 0).id, _with_role("scout_vehicle", 0).id])
	_simulation.order_habit(0, guns, RtsSimulation.HOLDS_FIRE, true)
	_simulation.order_move(1, ids.slice(0, 1), from + way * 250.0, false)
	_simulation.order_move(1, ids.slice(2), from + way * 85.0, false)
	for i in 500:
		_advance(1)
		if not _world.vehicles.has(team.id) or team.jammed:
			break
	_check(team.jammed, "der Störsender legt die Drohne lahm")
	_commander._select([team], false)
	await process_frame
	_check("Gestört" in _panel._details.text, "die Leiste meldet es")
	_check(_world.vehicles.has(ids[2]), "wer sendet, ist zu sehen")


## Wie sich die Soldaten eines Trupps bewegen: Marsch, Gefecht, Deckung und Nachladen.
func _test_soldiers() -> void:
	var original: String = _main._scenario
	_main._scenario = original.left(original.find("army:")) + "army: [(role: Infantry, count: 2), (role: AntiTankTeam, count: 1)])"
	_main.map = "kleinstadt"
	seed(4)
	_main.match_seed = 4
	_main.start(1, 3, -1)
	_main.match_seed = -1
	_main._scenario = original
	_advance(2)
	var squad := _with_role("infantry", 0) as SquadView
	var soldiers := squad._soldiers
	_check(soldiers.map(func(s: SquadView.Soldier) -> String: return s.role).count("leader") == 1 and soldiers.size() == 7, "ein Trupp hat einen Führer und sechs weitere Soldaten")
	_check(soldiers.all(func(s: SquadView.Soldier) -> bool: return s.raised == 0.0), "ohne Gegner ist keine Waffe im Anschlag")
	_advance(80)
	_check(squad._is_settled and soldiers.any(func(s: SquadView.Soldier) -> bool: return s.posture == 1.0) and soldiers.any(func(s: SquadView.Soldier) -> bool: return s.posture == 0.0),
		"in Ruhe knien einige, dann rechnet niemand mehr")

	var seen: Dictionary[String, bool] = {}
	_simulation.viewer = -1
	_advance(30)
	squad = _with_role("infantry", 0) as SquadView
	soldiers = squad._soldiers
	var foe := _with_role("infantry", 1)
	var from := Vector2(squad.position.x, squad.position.z)
	var to := Vector2(foe.position.x, foe.position.z)
	_simulation.order_move(0, PackedInt32Array([squad.id]), (from + to) / 2.0, true)
	_simulation.order_move(1, PackedInt32Array([foe.id]), (from + to) / 2.0, true)
	for i in 3000:
		_main._process(1.0 / 30.0)
		if not is_instance_valid(squad) or squad.health <= 0.0 or not _world.vehicles.has(squad.id):
			break
		for soldier: SquadView.Soldier in soldiers:
			if soldier.deed == SquadView.Deed.ADVANCE:
				seen["signal"] = true
			if soldier.stride > 0.8 and soldier.raised == 0.0 and not squad._engaged:
				seen["march"] = true
			if squad._engaged and soldier.fallen == 0.0:
				if soldier.raised == 1.0:
					seen["raised"] = true
				if soldier.deed == SquadView.Deed.RELOAD:
					seen["reload"] = true
				if soldier.cover.z > 0.0:
					seen["cover"] = true
		if seen.size() == 5:
			break
	_check(seen.has("signal"), "der Führer gibt das Zeichen zum Abmarsch %s" % [seen.keys()])
	_check(seen.has("march"), "auf dem Marsch bleibt die Waffe unten")
	_check(seen.has("raised") and seen.has("cover"), "im Gefecht legen sie an und suchen Deckung")
	_check(seen.has("reload"), "nach einigen Schüssen lädt einer nach")
	var others := _world.vehicles.values().filter(func(view: VehicleView) -> bool:
		return view is SquadView and view.player == 0 and view.type.category == "infantry" and view != squad)
	var spared := others[0] as SquadView
	spared.hit_from(Vector2.ZERO, Vector2(spared.position.x + 9.0, spared.position.z))
	_advance(12)
	_check(spared._soldiers.all(func(s: SquadView.Soldier) -> bool: return s.fallen > 0.0 or s.posture == 2.0), "schlägt es neben ihnen ein, werfen sie sich hin")

	# Wo Bäume stehen, findet sich Deckung auf der vom Gegner abgewandten Seite.
	var field: Battlefield = _main.get_node("Battlefield")
	var found := 0
	for cell: Vector2i in field.forest._trees:
		var at := (Vector2(cell) + Vector2.ONE * 0.5) * Battlefield.CELL
		var trunks := field.forest.trunks_near(Vector3(at.x, 0.0, at.y), 4.0)
		var spot := _world.cover.find(at, Vector2.RIGHT, PackedVector2Array())
		if trunks and spot.z > 0.0:
			found += 1
			var is_behind := field.solid_near(Vector3(spot.x, 0.0, spot.y), 6.0).any(func(thing: Vector4) -> bool: return thing.x > spot.x and absf(thing.z - spot.y) < 0.1)
			if not is_behind and field.props.near(Vector3(spot.x, 0.0, spot.y), 4.0).is_empty() and field.town.near(Vector3(spot.x, 0.0, spot.y), 6.0).is_empty():
				_check(false, "die Deckung bei %s liegt auf der falschen Seite" % spot)
		if found == 20:
			break
	_check(found == 20, "hinter Bäumen ist Deckung")


## Tasten, Befehle mit der linken Maustaste und alles andere auf der Seite „Einstellungen“
## Vorspann und Gefecht hinter dem Hauptmenü. In allen anderen Teilen sind beide aus.
func _test_intro() -> void:
	var hud: Hud = _main._hud
	var camera: RtsCamera = _main._camera
	var intro: Intro = _main._intro
	var battle: MenuBattle = _main._menu_battle
	_check(not intro.visible and battle._stage == MenuBattle.Stage.IDLE, "ohne Fenster bleiben Vorspann und Menügefecht aus")
	MenuBattle.is_allowed = true
	battle.has_match = false
	var music: Music = _main._music
	if not music.stream:
		music.stream = AudioStreamGenerator.new()

	hud.hide_menu()
	_main._play_intro()
	_check(intro.visible and not hud.visible, "der Vorspann verdeckt Menü und Anzeigen")
	_main._process(0.0)
	music._process(Music.FADE_IN)
	_check(music.playing and music.volume_linear > 0.99, "mit ihm beginnt die Titelmusik")
	var shots: Array[Director.Shot] = []
	var blind := 0
	var rests := 0
	var crowd := -1
	var jostle := 0
	for i in 4000:
		var was_showing := intro._stage == Intro.Stage.SHOWING
		var letters := maxf(intro._year.modulate.a, intro._text.modulate.a)
		_main._process(0.05)
		if was_showing != (intro._stage == Intro.Stage.SHOWING) and intro.visible:
			# Vor jedem Schnitt war zuletzt ein Bild ohne Schrift zu sehen.
			rests += int(letters > 0.0)
			if crowd < 0:
				crowd = intro._count_crowded(1, intro._find_base()) + intro._count_crowded(0, intro._find_base())
		if intro._stage == Intro.Stage.SHOWING and intro.visible:
			if intro._scene == shots.size():
				shots.append(battle.director._shot)
				if battle.director._shot == Director.Shot.TRACK and battle.director._subject is VehicleView:
					jostle = maxi(jostle, battle.director.count_near(battle.director._subject, 9.0))
			var at := camera.camera.global_position
			blind += int(at.y < _main._battlefield.terrain.at(at.x, at.z) + 1.0)
		if not intro.visible:
			break
	_check(shots.size() == Intro.SCENES.size() and blind == 0, "alle Einstellungen laufen, und die Kamera bleibt über dem Boden: %s" % [shots])
	_check(rests == 0, "vor jedem Schnitt ist die Schrift ganz verschwunden (%d Reste)" % rests)
	_check(crowd in range(5), "in der ersten Einstellung staut sich niemand (%d dicht an dicht)" % crowd)
	_check(jostle <= 2, "wen die Kamera begleitet, der fährt frei (%d dicht daneben)" % jostle)
	_check(not intro.visible and hud.visible and hud.menu.is_home(), "danach steht das Hauptmenü da")
	_check(battle.is_playing() and _world.vehicles.size() > 0 and not hud.minimap.visible, "dahinter geht das Gefecht ohne Übersichtskarte weiter")
	var tick := _simulation.tick()
	_advance(10)
	_check(_simulation.tick() > tick and not _main._running, "es läuft, ohne dass der Spieler etwas steuert")
	music._process(0.1)
	_check(music.playing and music.volume_linear > 0.99, "und die Musik spielt im Menü weiter")

	# In einem Untermenü baut es keine neue Karte auf.
	hud.menu.open_page(hud.menu.settings_page)
	battle._scenes.clear()
	battle._until = 0.0
	_advance(3)
	_check(battle.is_playing(), "solange der Spieler ein Untermenü liest, bleibt es bei der alten Szene")
	_main._settings.menu_battle = false
	tick = _simulation.tick()
	_advance(5)
	_check(_simulation.tick() == tick, "als Standbild steht es still")
	var file: ConfigFile = _main._settings.write()
	_main._settings.menu_battle = true
	_main._settings.intro = false
	_main._settings.read(file)
	_check(_main._settings.intro and not _main._settings.menu_battle, "beide Schalter werden gespeichert")
	_main._settings.music_volume = 0.0
	file = _main._settings.write()
	_main._settings.music_volume = 1.0
	_main._settings.read(file)
	_main._apply_settings()
	_check(_main._settings.music_volume == 0.0 and AudioServer.is_bus_mute(AudioServer.get_bus_index(&"Music")), "die Musik lässt sich für sich abschalten")
	_main._settings.music_volume = 1.0
	_main._apply_settings()
	_main._settings.menu_battle = true

	# Eine neue Partie bekommt alles so, wie sie es kennt.
	_main.match_seed = 7
	var seats: Array[Dictionary] = [
		{faction = 2, team = 0, start = 0, computer = 2, color = 0}, {faction = 3, team = 0, start = 1, computer = 2, color = 1}]
	_main.map = "res://data/maps/fischerdorf.txt"
	_main.begin(seats)
	_check(_main._running and hud.minimap.visible and _main._fog.visible and not camera._is_filming and is_equal_approx(_main._settings.hush, 1.0),
		"in der Partie sind Karte, Nebel, Kamera und Lautstärke wieder normal")
	_main._process(0.0)
	music._process(Music.FADE_OUT * 0.5)
	_check(music.playing and music.volume_linear < 0.3, "die Musik blendet aus")
	music._process(Music.FADE_OUT)
	_check(not music.playing, "und schweigt während der Partie")
	_main._toggle_pause()
	tick = _simulation.tick()
	_advance(5)
	_check(hud.menu.can_resume and _simulation.tick() == tick and hud.minimap.visible, "in der Pause bleibt die eigene Partie stehen")
	_check(not music.is_wanted, "und es bleibt ohne Musik")
	_main._toggle_pause()
	while _simulation.winner() < 0 and _simulation.tick() < 40000:
		_simulation.advance(0.1)
	_simulation.take_events()
	var battles := _simulation.battles(MenuBattle.MOST_SCENES)
	var worths := battles.map(MenuBattle._worth)
	var best := battles[worths.find(worths.max())]
	_main._leave()
	_check(not hud.minimap.visible and hud.menu.is_home(), "nach der Partie zeigt das Hauptmenü keine Karte")
	for i in 2000:
		_main._process(0.05)
		if battle.is_playing():
			break
	var seconds := _simulation.tick() / 30.0
	_check(battle.is_playing() and absf(seconds - maxf(best.begin - MenuBattle.LEAD, 0.0)) < 1.0 and Sides.seats[0].faction == 2,
		"dahinter läuft deren größtes Gefecht ab %d s (beginnt bei %d s)" % [seconds, best.begin])

	# Wer sofort eine Taste drückt, landet im Menü.
	_main._play_intro()
	_main._process(0.05)
	await _press(KEY_SPACE)
	_check(not intro.visible and hud.menu.is_home() and not battle.has_match, "jede Taste überspringt den Vorspann")
	battle.stop()
	MenuBattle.is_allowed = false
	_main.match_seed = -1


func _test_settings() -> void:
	var actions := Keys.actions()
	var doubles := actions.filter(func(action: StringName) -> bool: return not Keys._rivals(action, Keys.of(action)).is_empty())
	_check(doubles.is_empty(), "keine Taste ist ab Werk doppelt vergeben %s" % [doubles])
	for group: String in CommandPanel.TABS:
		var offered := _world.structure_types.filter(func(type: Dictionary) -> bool: return type.group == group and type.form != "pipeline")
		_check(offered.size() <= 8, "im Reiter %s kommen alle Gebäude mit vier Spalten aus" % CommandPanel.TABS[group])

	var hud: Hud = _main._hud
	var page := hud.menu.settings_page
	hud.show_menu("")
	hud.menu.open_page(page)
	for tab in SettingsPage.TABS.size():
		page.turn_to(tab)
		await process_frame
		_check(root.get_visible_rect().encloses(page.get_global_rect()), "Seite %s passt auf den Bildschirm" % SettingsPage.TABS[tab])
	page.turn_to(SettingsPage.Tab.KEYS)
	await process_frame
	page._key_buttons[&"order_attack_move"].pressed.emit()
	_check(page._key_buttons[&"order_attack_move"].text == SettingsPage.WAITING, "ein Klick fragt nach der neuen Taste")
	await _press(KEY_1)
	_check(page._asking == &"order_attack_move" and Keys.of(&"order_attack_move") == KEY_F, "Ziffern bleiben den Gruppen")
	await _press(KEY_X)
	_check(Keys.of(&"order_attack_move") == KEY_X and Keys.of(&"order_stop") == KEY_F and Keys.of(&"project_2") == KEY_X,
		"wer dort lag, tauscht. Was nur bei Gebäuden gilt, bleibt: %s" % page._key_note.text)
	page._key_buttons[&"rotate"].pressed.emit()
	await _press(KEY_G)
	_check(Keys.of(&"rotate") == KEY_G and Keys.of(&"build_6") == KEY_NONE and "keine Taste" in page._key_note.text,
		"ist kein Tausch möglich, sagt die Seite Bescheid: %s" % page._key_note.text)
	var file: ConfigFile = _main._settings.write()
	Keys.reset()
	_check(Keys.is_default() and Keys.of(&"order_stop") == KEY_X, "alle Tasten lassen sich zurücksetzen")
	_main._settings.read(file)
	_check(Keys.of(&"order_attack_move") == KEY_X and Keys.of(&"rotate") == KEY_G and Keys.of(&"build_6") == KEY_NONE, "die Belegung wird gespeichert")

	# Im Gefecht gelten die neuen Tasten sofort.
	_main.start(1, 3, -1)
	_main._apply_settings()
	_advance(2)
	var tank := _with_role("main_battle_tank", 0)
	_commander.pick(tank)
	_advance(1)
	await _press(KEY_X)
	_check(_commander.mission == Commander.Mission.ATTACK, "der Angriffsmarsch liegt jetzt auf X")
	_commander.cancel()
	Keys.reset()
	_main._apply_settings()
	_advance(1)
	await _press(KEY_F)
	_check(_commander.mission == Commander.Mission.ATTACK, "und danach wieder auf F")
	_commander.cancel()

	# Befehle mit links: Boden und Gegner sind Ziele, Eigenes wird ausgewählt.
	var settings: Settings = _main._settings
	settings.left_orders = true
	_main._apply_settings()
	var middle := root.get_visible_rect().size / 2.0
	var camera: RtsCamera = _main.get_node("CameraRig")
	camera.jump_to(Vector2(tank.position.x, tank.position.z))
	await process_frame
	var free := _commander._screen_position(tank) + Vector2(0.0, 150.0)
	_mouse(free, MOUSE_BUTTON_LEFT, true)
	_mouse(free, MOUSE_BUTTON_LEFT, false)
	_advance(1)
	_check(tank.selected and _simulation.plans(0, PackedInt32Array([tank.id])).size() > 0, "ein Linksklick schickt den Panzer los")
	_mouse(middle, MOUSE_BUTTON_RIGHT, true)
	_mouse(middle, MOUSE_BUTTON_RIGHT, false)
	_check(not tank.selected, "rechts hebt die Auswahl auf")
	var on_tank := _commander._screen_position(tank)
	_mouse(on_tank, MOUSE_BUTTON_LEFT, true)
	_mouse(on_tank, MOUSE_BUTTON_LEFT, false)
	_check(not _commander.selection().is_empty(), "und ein Klick auf eigene Einheiten wählt sie aus")
	settings.left_orders = false

	settings.quality = 0
	_check(settings.shadows == 1 and settings.growth == 0 and settings.quality == 0, "die Voreinstellung setzt die Einzelwerte")
	settings.shadows = 0
	_check(settings.quality == -1, "eigene Werte gehören zu keiner Voreinstellung")
	_main._apply_settings()
	_check(not (_main.get_node("Sun") as DirectionalLight3D).shadow_enabled, "Schatten lassen sich abschalten")
	settings.quality = 2
	settings.brightness = 1.2
	settings.zoom_speed = 2.0
	settings.bars = Settings.Bars.ALWAYS
	settings.safe_colors = true
	_main._apply_settings()
	_check(is_equal_approx((_main.get_node("Environment") as WorldEnvironment).environment.adjustment_brightness, 1.2), "die Helligkeit wirkt")
	_check(_commander._needs_bar(tank), "der Lebensbalken steht auf Wunsch immer da")
	_check(Sides.swatch(0) == Sides.COLORS[8] and Sides.color(0) == Sides.COLORS[0], "eine laufende Partie behält ihre Farben")
	_main.start(1, 3, -1)
	_check(Sides.color(0) == Sides.COLORS[8] and Commander.health_color(1.0).b > 0.9, "die nächste bekommt die anderen")
	settings.safe_colors = false
	settings.brightness = 1.0
	settings.zoom_speed = 1.0
	settings.bars = Settings.Bars.DAMAGED
	_main._apply_settings()


## Partie-Regeln: Frieden, Zeitlimit, aufgedeckte Karte, Verbot von Schlägen und Spieltempo
func _test_terms() -> void:
	var hud: Hud = _main._hud
	var lobby: Lobby = hud.menu.lobby
	hud.show_menu("")
	lobby.list_maps("kleinstadt")
	hud.menu.open_page(lobby)
	await process_frame
	_check(root.get_visible_rect().encloses(lobby.get_global_rect()), "die Regeln passen mit auf die Seite")
	_check(lobby.rules.resolve() == {supplies = 8000, tempo = 100, truce = 0, limit = 0, goal = 0, disclosure = 0, strikes = true}, "ab Werk gilt das übliche Gefecht")
	_check(MatchRules.describe(lobby.rules.resolve()).is_empty(), "dann gibt es nichts zu erklären")
	lobby.rules.take({supplies = 2, tempo = 4, truce = 1, limit = 1, goal = 1, disclosure = 2, strikes = 1, unsinn = 5})
	_check(MatchRules.describe(lobby.rules.resolve()).size() == 7, "sonst steht jede Abweichung da")
	lobby.seats[1].who = 0
	lobby._start.pressed.emit()
	await process_frame
	_check(_simulation.terms() == {goal = 1, disclosure = 2, strikes = false, truce = 120, limit = 900}, "die Partie hält sich daran")
	_check(_simulation.supplies(0) == 16000 and is_equal_approx(_main._tempo, 1.5), "auch Nachschub und Tempo stimmen")
	var before := _simulation.tick()
	for i in 20:
		_main._process(0.05)
	_check(_simulation.tick() - before in range(44, 48), "bei 150 %% vergehen in einer Sekunde %d Ticks" % (_simulation.tick() - before))
	await _press(KEY_SLASH)
	_check(is_equal_approx(_main._tempo, 1.25), "das Tempo lässt sich auch unterwegs ändern")
	_check("Frieden" in hud._clock.text, "die Uhr zeigt den Frieden: %s" % hud._clock.text)
	_check(_enemy_base() != null, "die Basis des Gegners ist von Anfang an zu sehen")
	var states := _simulation.upgrade_states(0)
	hud.toggle_development()
	_advance(1)
	_check(states.has("banned") and hud.development._cards.values().any(func(card: UpgradeCard) -> bool: return card._state == "banned"), "Schläge lassen sich nicht erforschen")
	hud.toggle_development()
	var tank := _with_role("main_battle_tank", 0)
	_commander.pick(tank)
	_check(not _commander._can_hit([tank] as Array[VehicleView], null), "im Frieden ist niemand ein Ziel")
	while _simulation.truce_left() > 0.0:
		_main._process(1.0)
	_main._process(0.1)
	_check("vorbei" in hud._notice.text and "noch" in hud._clock.text, "danach zählt die Uhr bis zum Ende: %s" % hud._clock.text)
	_check(_commander._can_hit([tank] as Array[VehicleView], null), "und es wird geschossen")
	_check(_main._save(Saves.QUICK), "gespeichert")
	_main._tempo = 1.0
	_check(_main._load(Saves.QUICK) and is_equal_approx(_main._tempo, 1.25) and _simulation.terms().limit == 900, "ein Spielstand kennt Regeln und Tempo")

	# Zwei, die nichts tun, trennen sich nach der Zeit.
	_main.map = "kleinstadt"
	_main.begin([{faction = 1, team = 0, start = 0, computer = -1, color = 0}, {faction = 3, team = 0, start = 1, computer = -1, color = 1}] as Array[Dictionary], {limit = 120})
	_advance(100)
	_check(_simulation.winner() < 0, "vor der Zeit ist nichts entschieden")
	for i in 700:
		if not _main._running:
			break
		_advance(1)
	_check(_simulation.winner() >= 0 and hud.results.visible and "Zeit ist um" in hud.results._message.text, "das Zeitlimit beendet die Partie: %s" % hud.results._message.text)
	hud.results.hide()


## Zweiter Mensch am anderen Ende der Leitung, ohne Bild
class Partner:
	extends Node
	var network := RtsNetwork.new()
	var simulation := RtsSimulation.new()
	var notices: Array[Dictionary] = []
	var lobby := {}
	var seats: Array = []
	## Sein Ausweis für die Rückkehr
	var key := PackedInt64Array()

	func _init(files: Dictionary) -> void:
		simulation.load_rules(files)

	func _process(delta: float) -> void:
		for notice: Dictionary in network.poll():
			notices.append(notice)
			match notice.type:
				"shared":
					if notice.topic == Online.Topic.LOBBY:
						lobby = JSON.parse_string(notice.text)
					elif notice.topic == Online.Topic.SEATS:
						seats = JSON.parse_string(notice.text)
				"start", "resume":
					simulation.open_online(network)
					simulation.viewer = network.player()
					key = network.key()
					network.loaded()
		simulation.advance(delta)

	func heard(type: String) -> Array[Dictionary]:
		return notices.filter(func(notice: Dictionary) -> bool: return notice.type == type)


## Ein Kabel zwischen Gast und Gastgeber, das sich durchtrennen lässt
class Wire:
	extends Node
	var port: int
	var _far: int
	var _server := TCPServer.new()
	var _pairs: Array[Array] = []

	func _init(far: int) -> void:
		_far = far
		for i in 20:
			port = 27200 + (OS.get_process_id() + i) % 700
			if _server.listen(port, "127.0.0.1") == OK:
				break

	func _process(_delta: float) -> void:
		while _server.is_connection_available():
			var far := StreamPeerTCP.new()
			far.connect_to_host("127.0.0.1", _far)
			_pairs.append([_server.take_connection(), far])
		for pair in _pairs:
			for end: StreamPeerTCP in pair:
				end.poll()
			if pair.all(func(end: StreamPeerTCP) -> bool: return end.get_status() == StreamPeerTCP.STATUS_CONNECTED):
				for ends: Array in [[pair[0], pair[1]], [pair[1], pair[0]]]:
					var waiting: int = ends[0].get_available_bytes()
					if waiting > 0:
						ends[1].put_data(ends[0].get_data(waiting)[1])

	func cut() -> void:
		for pair in _pairs:
			for end: StreamPeerTCP in pair:
				end.disconnect_from_host()
		_pairs.clear()


func _partner() -> Partner:
	var files := {}
	for file: String in _main.RULE_FILES:
		files[file] = FileAccess.get_file_as_string("res://data/%s.ron" % file)
	var partner := Partner.new(files)
	root.add_child(partner)
	return partner


## Auswahl in einer Zeile des Raums, von links: Spieler, Nation, Team, Start
func _seat_choice(lobby: Lobby, row: int, column: int) -> OptionButton:
	var cells := lobby._table.get_children().slice(6 + row * 6, 12 + row * 6)
	return cells.filter(func(cell: Node) -> bool: return cell is OptionButton)[column]


## Wartet, bis etwas eintritt, höchstens aber `seconds`. Hier läuft die echte Uhr, denn das Netz kennt keine andere.
func _until(done: Callable, seconds := 40.0) -> bool:
	var end := Time.get_ticks_msec() + roundi(seconds * 1000.0)
	while not done.call() and Time.get_ticks_msec() < end:
		await process_frame
	return done.call()


## Spielt so viele Ticks weiter.
func _play_on(ticks: int) -> bool:
	var goal := _simulation.tick() + ticks
	return await _until(func() -> bool: return _simulation.tick() >= goal, 20.0 + ticks / 10.0)


## Runde als Gastgeber: Raum, Wünsche, Beginn, Gespräch, Markierung, Pause, Ausfall und Rückkehr
func _test_online() -> void:
	var hud: Hud = _main._hud
	var lobby: Lobby = hud.menu.lobby
	var online: Online = _main._online
	hud.show_menu("")
	lobby.list_maps(_write_map("runde"))
	var alone := lobby.seats.duplicate(true)
	hud.menu.open_page(hud.menu.online_page)
	await process_frame
	_check(root.get_visible_rect().encloses(hud.menu.online_page.get_global_rect()), "die Seite passt auf den Bildschirm")
	hud.menu.online_page._name.text_changed.emit("Anna")
	hud.menu.online_page._open.pressed.emit()
	_check(await _until(func() -> bool: return lobby.is_visible_in_tree()), "die Runde öffnet ihren Raum")
	_check(online.is_host() and lobby._own_seat() == 0 and lobby.seats.slice(1).all(func(seat: Dictionary) -> bool: return seat.who == Lobby.FREE), "alle anderen Plätze sind offen")
	_check(lobby._start.disabled, "allein geht es nicht los")

	var partner := _partner()
	partner.network.search(true, PackedStringArray())
	_check(await _until(func() -> bool:
		return partner.network.found(partner.simulation).any(func(game: Dictionary) -> bool: return game.host == "Anna" and game.is_same_version)), "sie ist im Netz zu finden")
	var port: int = online.network.room().port
	partner.network.join(partner.simulation, "127.0.0.1:%d" % port, "Bernd", PackedInt64Array())
	_check(await _until(func() -> bool: return partner.lobby.has("seats") and lobby.seats[1].name == "Bernd"), "der Gast bekommt den ersten offenen Platz")
	await process_frame
	_check(root.get_visible_rect().encloses(lobby.get_global_rect()), "der Raum passt auf den Bildschirm")
	_check(lobby._start.disabled and "Bernd" in lobby._problem.text, "der Gastgeber wartet, bis der Gast bereit ist: %s" % lobby._problem.text)
	partner.network.wish(JSON.stringify({faction = 4, team = 2, start = 3, color = 0, ready = false}))
	_check(await _until(func() -> bool: return lobby.seats[1].faction == 4 and lobby.seats[1].start == 3), "er wählt Nation und Startplatz")
	_check(lobby.seats[1].color != 0 and lobby.seats[0].color == 0, "eine vergebene Farbe bekommt er nicht")
	partner.network.wish("{\"faction\": \"Unsinn\", \"start\": 99, \"team\": -7, \"ready\": true}")
	_check(await _until(func() -> bool: return lobby.seats[1].ready), "und meldet sich bereit")
	_check(lobby.seats[1].team == 0 and lobby.seats[1].faction == -1, "Unsinn richtet nichts an")

	var nation := _seat_choice(lobby, 0, 1)
	var told := partner.heard("shared").size()
	var greeted := partner.heard("people").size()
	nation.show_popup()
	_check(await _until(func() -> bool: return partner.heard("people").size() > greeted + 1) and nation.get_popup().visible, "eine offene Liste bleibt offen, auch wenn sich der Gast meldet")
	_check(partner.heard("shared").size() == told, "ohne Änderung bekommt er keine neue Aufstellung")
	partner.network.wish(JSON.stringify({faction = 3, team = 0, start = 3, color = 5, ready = true}))
	_check(await _until(func() -> bool: return partner.lobby.seats[1].faction == 3) and is_instance_valid(nation) and nation.get_popup().visible, "auch eine Änderung schließt sie nicht")
	nation.get_popup().hide()
	await process_frame
	await process_frame
	_check(_seat_choice(lobby, 1, 1).get_selected_metadata() == 3, "danach zeigt die Zeile den neuen Stand")
	lobby.seats[2].who = Lobby.MEDIUM
	lobby.seats[0].team = 1
	lobby.seats[1].team = 1
	lobby._refresh()
	partner.network.chat("Hallo!", false)
	_check(await _until(func() -> bool: return lobby.chat._lines.get_child_count() == 1), "im Raum lässt sich reden")

	lobby.rules.take({supplies = 2, tempo = 2})
	lobby._start.pressed.emit()
	_check(await _until(func() -> bool: return _simulation.is_online() and partner.simulation.tick() > 30), "die Partie beginnt auf beiden Rechnern")
	_check(Sides.title(1) == "Bernd" and Sides.title(0) == "Du" and Sides.are_allied(0, 1), "der Verbündete heißt, wie er sich nennt")
	_check(_simulation.supplies(0) == 16000 and partner.network.player() == 1 and partner.simulation.supplies(1) == 16000, "die Regeln gelten für beide")
	_check(Saves.list().all(func(notes: Dictionary) -> bool: return notes.file != Saves.AUTO), "gespeichert wird unterwegs nicht")

	# Befehle beider Seiten kommen auf beiden Seiten an, aber nur für die eigenen Einheiten.
	var mine := _with_role("main_battle_tank", 0)
	var theirs := _with_role("main_battle_tank", 1)
	var from := [mine.position, theirs.position]
	_simulation.order_move(0, PackedInt32Array([mine.id, theirs.id]), Vector2(mine.position.x + 30.0, mine.position.z + 20.0), false)
	await _play_on(60)
	_check(mine.position.distance_to(from[0]) > 5.0 and theirs.position.distance_to(from[1]) < 1.0, "jeder befiehlt nur seinen Einheiten")
	partner.simulation.order_move(1, PackedInt32Array([theirs.id]), Vector2(theirs.position.x - 30.0, theirs.position.z - 20.0), false)
	_check(await _until(func() -> bool: return theirs.position.distance_to(from[1]) > 5.0), "auch die des Gastes kommen an")

	partner.network.mark(Vector2(100, 100))
	partner.network.chat("Dorthin!", true)
	_check(await _until(func() -> bool: return _commander._hints.size() == 1 and hud.chat._lines.get_child_count() == 1), "Markierung und Nachricht des Verbündeten erscheinen")
	_check(_commander._hints[0].title == "Bernd", "mit seinem Namen")
	await _press(KEY_ENTER)
	_check(hud.chat.is_typing() and not _main.get_node("CameraRig").enabled, "Enter öffnet das Feld, die Kamera hört solange nicht auf Tasten")
	hud.chat._entry.text = "Ich komme"
	hud.chat._entry.text_submitted.emit(hud.chat._entry.text)
	_check(await _until(func() -> bool: return partner.heard("chat").any(func(notice: Dictionary) -> bool: return notice.text == "Ich komme" and notice.allies)), "die Antwort kommt an")
	_check(not hud.chat.is_typing() and _main.get_node("CameraRig").enabled, "danach gehören die Tasten wieder dem Gefecht")
	hud.toggle_players()
	await _play_on(2)
	_check(_simulation.players().size() == 3 and hud.players.visible, "die Liste zeigt alle Spieler")
	hud.toggle_players()

	# Das Menü hält die Partie nicht an, eine Pause schon.
	_main._toggle_pause()
	_check(await _play_on(20), "im Menü geht die Partie weiter")
	_main._toggle_pause()
	partner.network.pause(true)
	_check(await _until(func() -> bool: return hud.waiting.visible and "Bernd" in hud.waiting._text.text), "eine Pause sagt, von wem sie kommt")
	await create_timer(0.6).timeout  # Der Vorrat an Zügen läuft noch aus.
	var before := _simulation.tick()
	await create_timer(0.4).timeout
	_check(_simulation.tick() == before, "und hält alle an")
	hud.waiting.resume_requested.emit()
	_check(await _play_on(20), "jeder darf sie beenden")
	await _press(KEY_BRACKETRIGHT)
	_check(await _until(func() -> bool: return partner.network.standing().tempo == 125), "das Tempo gilt für alle")
	await _press(KEY_F8)
	_check(Saves.list().is_empty(), "schnell speichern geht hier nicht")

	# Der Gast verschwindet und kommt wieder.
	var key := partner.network.key()
	partner.free()
	_check(await _until(func() -> bool: return hud.waiting.visible and "übernimmt der Computer" in hud.waiting._text.text), "wer fehlt, auf den wird gewartet: %s" % hud.waiting._text.text)
	online.network.replace(1)
	_check(await _until(func() -> bool: return _simulation.players()[1].computer >= 0), "oder der Computer übernimmt sofort")
	partner = _partner()
	partner.network.join(partner.simulation, "127.0.0.1:%d" % port, "Bernd", key)
	_check(await _until(func() -> bool: return partner.simulation.tick() > 0 and _simulation.players()[1].computer < 0), "kommt er zurück, bekommt er seinen Platz wieder")
	await _play_on(30)
	_check(absi(partner.simulation.tick() - _simulation.tick()) < 20, "und ist auf demselben Stand")

	# Zurück in den Raum und noch einmal
	hud.menu.reopen_requested.emit()
	_check(await _until(func() -> bool: return lobby.is_visible_in_tree()), "danach treffen sich alle wieder im Raum")
	_check(partner.heard("reopened").size() == 1 and not lobby.seats[1].ready, "bereit ist dann noch niemand")

	# Die nächste Partie gegeneinander, diesmal bis zum Ende: Der andere gibt seine Zentrale auf.
	lobby.seats[2].who = Lobby.FREE
	lobby.seats[0].team = 0
	lobby.rules.take({goal = 1})
	partner.network.wish(JSON.stringify({faction = 1, team = 0, start = 1, color = 1, ready = true}))
	await _until(func() -> bool: return lobby.seats[1].ready)
	lobby._refresh()
	lobby._start.pressed.emit()
	_check(await _until(func() -> bool: return _simulation.is_online() and partner.simulation.tick() in range(20, 200)), "eine zweite Partie im selben Raum")
	partner.simulation.order_sell(1, partner.simulation.structures().filter(func(structure: Dictionary) -> bool: return structure.player == 1)[0].id)
	_check(await _until(func() -> bool: return hud.results.visible, 20.0), "sie endet mit der Auswertung")
	_check(hud.results._title.text == "Sieg" and not hud.waiting.visible, "gewonnen: %s" % hud.results._title.text)
	hud.results.closed.emit()
	hud.results.hide()
	_check(await _until(func() -> bool: return lobby.is_visible_in_tree() and partner.heard("reopened").size() == 2), "danach geht es zurück in den Raum")
	_check(FileAccess.file_exists(Saves.path_of(Saves.LAST)), "eine Aufzeichnung bleibt")
	partner.network.leave()
	_check(await _until(func() -> bool: return lobby.seats[1].person < 0), "wer geht, macht seinen Platz frei")
	hud.menu.quit_round_requested.emit()
	await process_frame
	_check(not online.is_open() and lobby.seats.size() == alone.size() and lobby.seats[1].who == alone[1].who, "allein gilt wieder die alte Aufstellung")
	partner.free()


## Dieselbe Runde als Gast: Der andere bestimmt, und wenn er verschwindet, geht es allein weiter.
func _test_guest() -> void:
	var hud: Hud = _main._hud
	var lobby: Lobby = hud.menu.lobby
	var online: Online = _main._online
	var cells := FileAccess.get_file_as_string(_write_map("fremd"))
	var partner := _partner()
	_check(partner.network.host(partner.simulation, "Anna", "").is_empty(), "jemand eröffnet eine Runde")
	await _until(func() -> bool: return partner.heard("welcome").size() == 1)
	var share := func(me: int, ready: bool) -> void:
		var seats := [
			{who = -1, person = 0, name = "Anna", faction = 0, team = 0, start = 0, color = 0, stance = -1, focus = -1, ready = false},
			{who = -1, person = me, name = "Du da", faction = 2, team = 0, start = 1, color = 1, stance = -1, focus = -1, ready = ready},
			{who = 1, person = -1, name = "", faction = 3, team = 0, start = 2, color = 2, stance = -1, focus = -1, ready = false}]
		partner.network.share(Online.Topic.LOBBY, JSON.stringify({seats = seats, rules = {truce = 1}}))
	partner.network.share(Online.Topic.MAP, cells)
	hud.show_menu("")
	hud.menu.open_page(hud.menu.online_page)
	online.player_name = "Bernd"
	var wire := Wire.new(partner.network.room().port)
	root.add_child(wire)
	hud.menu.online_page._address.text = "127.0.0.1:%d" % wire.port
	hud.menu.online_page._join.pressed.emit()
	_check(await _until(func() -> bool: return lobby.is_visible_in_tree() and partner.network.people().size() == 2), "über die Adresse geht es in den Raum")
	var me: int = online.network.me()
	share.call(me, false)
	_check(await _until(func() -> bool: return lobby.seats.size() == 3 and lobby._own_seat() == 1), "der Gast sieht die Aufstellung und seinen Platz")
	_check("Vier Ecken" in lobby._caption.text and not lobby._maps.visible and lobby.rules.locked, "samt der fremden Karte, aber ohne Auswahl")
	_check(lobby.rules.values.truce == 1, "und den Regeln")
	var nation := _seat_choice(lobby, 1, 1)
	nation.show_popup()
	lobby.seats[0].team = 3  # damit ankommt, was der Gastgeber gleich schickt
	share.call(me, false)
	_check(await _until(func() -> bool: return lobby.seats[0].team == 0) and is_instance_valid(nation) and nation.get_popup().visible, "seine offene Liste bleibt offen, wenn der Gastgeber etwas schickt")
	nation.item_selected.emit(5)
	_check(await _until(func() -> bool: return partner.heard("wish").any(func(notice: Dictionary) -> bool: return JSON.parse_string(notice.text).faction == 4)), "und was er darin wählt, kommt an")
	nation.get_popup().hide()
	lobby._start.pressed.emit()
	_check(await _until(func() -> bool: return partner.heard("wish").any(func(notice: Dictionary) -> bool: return JSON.parse_string(notice.text).ready)), "er meldet sich bereit")
	share.call(me, true)
	await _until(func() -> bool: return "warte" in lobby._start.text)
	var seats: Array[Dictionary] = Online.clean_seats([
		{faction = 0, start = 0, color = 0, computer = -1, person = 0, name = "Anna"},
		{faction = 2, start = 1, color = 1, computer = -1, person = me, name = "Bernd"},
		{faction = 3, start = 2, color = 2, computer = 1}])
	partner.network.share(Online.Topic.SEATS, JSON.stringify(seats))
	var problem := partner.network.start(partner.simulation, FileAccess.get_file_as_string("res://data/skirmish.ron"), cells, seats, {}, 5, PackedInt32Array([0, me, -1]))
	_check(problem.is_empty() and await _until(func() -> bool: return _simulation.is_online() and _simulation.tick() > 30), "der Gastgeber beginnt, und die Partie öffnet sich")
	_check(_main._own == 1 and _main._me == 1 and Sides.own == 1 and Sides.title(0) == "Anna", "er spielt den zweiten Platz")
	var tank := _with_role("main_battle_tank", 1)
	_commander.pick(tank)
	var from := tank.position
	_commander.order_to(Vector2(from.x + 25.0, from.z - 25.0))
	await _play_on(60)
	_check(tank.position.distance_to(from) > 5.0, "seine Einheiten hören auf ihn")
	await _press(KEY_BRACKETRIGHT)
	_check(online.network.standing().tempo == 100, "das Tempo bestimmt der Gastgeber")

	# Die Leitung reißt. Das Spiel verbindet sich von selbst wieder und holt auf.
	_check(online.can_return(), "der Ausweis für die Rückkehr liegt bereit")
	wire.cut()
	_check(await _until(func() -> bool: return hud.waiting.visible and "abgebrochen" in hud.waiting._text.text), "ein Abbruch wird gemeldet")
	_check(partner.network.people().size() == 2, "der Gastgeber hält den Platz frei")
	_check(await _until(func() -> bool: return online.lost_for < 0.0 and _simulation.is_online() and partner.simulation.tick() - _simulation.tick() < 15 and partner.network.standing().is_running), "die Verbindung kommt von selbst wieder")
	_check(await _play_on(30) and not hud.waiting.visible and _main._own == 1 and _main._running, "und die Partie geht weiter")
	_check(_with_role("main_battle_tank", 1) != null and _simulation.players()[1].computer < 0, "mit denselben Einheiten")

	# Der Gastgeber beendet die Runde. Die Partie muss damit nicht vorbei sein.
	var before := _simulation.tick()
	partner.network.leave()
	_check(await _until(func() -> bool: return not _simulation.is_online() and not online.is_open()), "ohne Gastgeber gibt es keine Runde mehr")
	_check(_main._running and _simulation.players()[0].computer >= 0 and _simulation.players()[1].computer < 0, "der Computer übernimmt für ihn, und es geht allein weiter")
	_check(await _play_on(30) and _simulation.tick() > before, "die Partie läuft")
	_check(not online.can_return(), "zurück gibt es kein Ziel mehr")
	online._target = {address = "127.0.0.1:9", key = PackedInt64Array([1, 2])}
	online.come_back()
	_check(await _until(func() -> bool: return "antwortet" in hud.menu.online_page._note.text) and online.can_return(), "scheitert die Rückkehr, bleibt sie möglich: %s" % hud.menu.online_page._note.text)
	online.join("K7Q X4M")
	_check(online._target == {code = "K7Q X4M"}, "sechs passende Zeichen sind ein Raumcode")
	online.join("192.168.1.20")
	_check(online._target == {address = "192.168.1.20:27027"}, "alles andere eine Adresse")
	online.leave()
	wire.free()
	partner.free()


## Über den Vermittlungsserver: Raumcode, Beitritt und ein Neustart des Servers mitten in der Partie
func _test_relay() -> void:
	var program := ProjectSettings.globalize_path("res://").path_join("../target/debug/rts-relay" + (".exe" if OS.has_feature("windows") else ""))
	_check(FileAccess.file_exists(program), "der Server ist gebaut")
	var address := "127.0.0.1:%d" % (27900 + OS.get_process_id() % 700)
	var hud: Hud = _main._hud
	var lobby: Lobby = hud.menu.lobby
	var online: Online = _main._online
	online.relay = address
	hud.show_menu("")
	lobby.list_maps(_write_map("runde"))
	hud.menu.open_page(hud.menu.online_page)
	hud.menu.online_page._internet.button_pressed = true
	hud.menu.online_page._open.pressed.emit()
	_check(await _until(func() -> bool: return "antwortet nicht" in lobby._room.text), "ohne Server bleibt die Runde im eigenen Netz")
	var server := OS.create_process(program, [address])
	_check(await _until(func() -> bool: return "Raumcode" in lobby._room.text and lobby._copy.visible, 20.0), "sobald er da ist, gibt es einen Raumcode")
	var code: String = online.network.room().code
	_check(Online.is_code(code), "den erkennt das Spiel als solchen: %s" % code)

	var partner := _partner()
	partner.network.enter(partner.simulation, address, "AAAAAA", "Bernd", PackedInt64Array())
	_check(await _until(func() -> bool: return partner.heard("ended").size() == 1), "ein falscher Code führt nirgendwohin: %s" % partner.notices[-1].get("text", "?"))
	partner.network.enter(partner.simulation, address, "%s %s" % [code.left(3).to_lower(), code.substr(3)], "Bernd", PackedInt64Array())
	_check(await _until(func() -> bool: return lobby.seats[1].name == "Bernd"), "mit dem richtigen geht es in den Raum, auch klein geschrieben")
	partner.network.wish(JSON.stringify({faction = 1, team = 0, start = 1, color = 1, ready = true}))
	await _until(func() -> bool: return lobby.seats[1].ready)
	lobby._start.pressed.emit()
	_check(await _until(func() -> bool: return _simulation.is_online() and partner.simulation.tick() > 60), "die Partie läuft über den Server")

	OS.kill(server)
	_check(await _until(func() -> bool: return partner.heard("ended").size() == 2 and hud.waiting.visible), "stürzt er ab, wartet die Partie")
	server = OS.create_process(program, [address])
	_check(await _until(func() -> bool: return online.network.room().state == "open", 30.0) and online.network.room().code == code, "nach dem Neustart gilt derselbe Code")
	var before := _simulation.tick()
	partner.network.enter(partner.simulation, address, code, "Bernd", partner.key)
	_check(await _until(func() -> bool: return _simulation.tick() > before + 30 and absi(partner.simulation.tick() - _simulation.tick()) < 20), "und es geht weiter, wo es stehen blieb")
	_check(_simulation.players()[1].computer < 0, "ohne dass ein Computer übernommen hätte")
	hud.menu.quit_round_requested.emit()
	_check(await _until(func() -> bool: return partner.heard("ended").size() == 3), "endet die Runde, erfährt es auch der Gast")
	partner.free()
	OS.kill(server)


## Angriffsdrohnen: Vorrat am Boden, Start, Bild aus der Kamera und Störung.
func _test_pilots() -> void:
	var original: String = _main._scenario
	_main._scenario = original.left(original.find("army:")) \
		+ "army: [(role: AttackDroneTeam, count: 1), (role: ReconDrone, count: 1), (role: Jammer, count: 1)])"
	for faction in 5:
		_main.start(faction, 3, -1)
		_advance(1)
		var crew := _with_role("attack_drone_team", 0) as SquadView
		_check(crew._spares.size() == 3 and crew.type.name.contains("(") and not _world.missile_model(crew.type.weapon_index).is_empty(), "%s hat drei Drohnen mit eigenem Modell" % crew.type.name)
	_main.start(0, 3, -1)
	_main._scenario = original
	_advance(80)
	var team := _with_role("attack_drone_team", 0) as SquadView
	_commander._select([team], false)
	await process_frame
	_check("3 Drohnen startklar" in _panel._details.text, "die Leiste zählt die Drohnen")
	_check(team._spares.all(func(spare: MeshInstance3D) -> bool: return spare.visible), "startklare liegen neben dem Trupp")
	var from := Vector2(team.position.x, team.position.z)
	var at := from + from.direction_to(_battlefield_middle()) * 100.0
	_simulation.order_bombard(0, PackedInt32Array([team.id]), at)
	for i in 60:
		_advance(1)
		if team.piloting:
			break
	_advance(4)
	var picture: DronePicture = _main._hud.drone_picture
	picture.player = 0
	picture.update(0.1)
	await process_frame
	_check(team.piloting and roundi(team.cargo * 3.0) == 2, "eine Drohne ist in der Luft")
	_check(picture.visible and picture._title.text.contains("Archer") and "Steuert" in _panel._details.text, "ihr Bild ist zu sehen, und die Leiste sagt es")
	_check(picture._camera.global_position.distance_to(team.global_position) > 3.0, "die Kamera fliegt mit")
	picture.enabled = false
	picture.update(0.1)
	_check(not picture.visible, "das Bild lässt sich abschalten")
	picture.enabled = true
	for i in 60:
		_advance(1)
		if not team.piloting:
			break
	picture.update(0.1)
	_check(not team.piloting and _world.effects.feeds.is_empty() and picture._distance.text == "KEIN SIGNAL", "nach dem Einschlag reißt das Bild ab")
	_simulation.order_stop(0, PackedInt32Array([team.id]))
	_test_roofs()


## Drohnen fliegen über Häuser hinweg, nicht hindurch, und Hubschrauber auch.
func _test_roofs() -> void:
	var before: String = _main.map
	_main.map = "kleinstadt"
	_main.start(0, 3, -1)
	_main.map = before
	var random := RandomNumberGenerator.new()
	random.seed = 7
	var houses: Array = _world.houses.values()
	var is_inside := func(at: Vector3) -> bool:
		return houses.any(func(house: House) -> bool:
			var size := Vector3(house.model.size.x - 1.4, house.model.height, house.model.size.y - 1.4)
			return AABB(Vector3(-size.x / 2.0, 0.0, -size.z / 2.0), size).has_point(house.global_transform.affine_inverse() * at))
	var crossed := 0
	var flights := 0
	var end := 0.0
	var steepest := 0.0
	while flights < 60:
		var house: House = houses[random.randi() % houses.size()]
		var goal := Vector2(house.position.x, house.position.z) + Vector2.from_angle(random.randf() * TAU) * random.randf_range(9.0, 30.0)
		var way := Vector2.from_angle(random.randf() * TAU)
		var length := random.randf_range(50.0, 130.0)
		if _world.skyline.at(goal, Skyline.TOUCH) or _world.skyline.at(goal - way * length, Skyline.TOUCH):
			continue
		flights += 1
		var last := NAN
		for step in int(length) + 1:
			var at := goal - way * (length - step)
			var place := _world.effects._strike_place(at, -way.angle(), step / length, length, MissileFactory.Course.DRONE)
			if is_inside.call(place.origin):
				crossed += 1
				break
			if not is_nan(last) and step > 12 and step < length - 12:
				steepest = maxf(steepest, absf(place.origin.y - last))
			last = place.origin.y
		end = maxf(end, _world.effects._strike_place(goal, -way.angle(), 1.0, length, MissileFactory.Course.DRONE).origin.y - _main._battlefield.ground(goal.x, goal.y).y)
	_check(crossed == 0, "keine von %d Drohnen fliegt durch ein Haus (%d)" % [flights, crossed])
	_check(end < 2.0 and steepest < 1.6, "sie treffen am Boden und steigen vorher ohne Sprung (%.1f m, %.1f je Meter)" % [end, steepest])
	var tower: House = houses.filter(func(house: House) -> bool: return house.model.height > 13.0)[0]
	var kind := _world.unit_types.find_custom(func(t: Dictionary) -> bool: return t.category == "attack_helicopter")
	var copter := _world.new_unit_view(kind, 0) as AircraftView
	copter.skyline = _world.skyline
	_world.add_child(copter)
	var hit := false
	for step in 240:
		var x := tower.position.x - 40.0 + step / 3.0
		copter.apply_pose(_main._battlefield.terrain, x, tower.position.z, 0.0, 0.0, 1.0 / 60.0)
		hit = hit or is_inside.call(copter.position + Vector3.DOWN * 1.5)
	_check(not hit, "ein Hubschrauber steigt über den Wohnblock")
	copter.free()



## Mitte der Karte in Metern
func _battlefield_middle() -> Vector2:
	return (_main.get_node("Battlefield") as Battlefield).size / 2.0


## Erste Einheit einer Rolle
## Zivile Gebäude: Trupps besetzen sie mit einem Rechtsklick, die Fahne wechselt, und sie bringen etwas.
## Flugzeuge: Jede Nation hat eigene Modelle. Sie starten vom Horst, werfen ihre Bomben und laden nach.
func _test_wings() -> void:
	for kind in _world.unit_types.size():
		var type := _world.unit_types[kind]
		if type.payload:
			var jet := _world.new_unit_view(kind, 0) as JetView
			# Zwei verbergen ihre Waffen im Rumpf.
			var hides: bool = type.id in ["f_35a", "j_20"]
			_check(jet != null and jet._stores.is_empty() == hides, "%s trägt seine Waffen %s" % [type.name, "im Schacht" if hides else "sichtbar"])
			_check(_world.missile_model(type.weapon_index).mesh != null, "%s hat ein Modell für %s" % [type.name, type.weapon])
			jet.free()

	var original: String = _main._scenario
	_main._scenario = original.replace("supplies: 8000", "supplies: 60000")
	_main.start(1, 3, -1)
	_main._scenario = original
	await process_frame
	var home := _structure("headquarters").position
	await _build("power_plant", home + Vector3(-8.0, 0.0, -4.0) * CELL)
	await _build("supply_centre", _free_spot("supply_centre", home))
	await _build("vehicle_factory", _free_spot("vehicle_factory", home))
	await _build("airbase", _free_spot("airbase", home))
	var base := _structure("airbase")
	_check(base != null and base.is_complete(), "der Fliegerhorst steht")
	if not base:
		return
	_choose(base)
	await process_frame
	_check("0 von 4 Stellplätzen" in _panel._details.text, "die Leiste nennt die Stellplätze")
	await _press(KEY_C)
	for i in 3:
		await _press(KEY_V)
	_advance(1)
	await process_frame
	_check(base.state.queue.size() == 4 and base.state.free_stands == 0, "vier Bestellungen belegen alle Plätze")
	_panel.show_selection([], base)
	_panel.update_actions(50000, func(_kind: int) -> bool: return true)
	_check(_panel._actions[0].button.disabled and "Stellplätze" in _panel._actions[0].button.tooltip_text, "mehr lässt sich nicht bestellen, und der Knopf sagt warum")
	for i in 120:
		_advance(5)
		if _own("payload").size() == 4:
			break
	var jets := _own("payload")
	_check(jets.size() == 4 and jets.all(func(v: VehicleView) -> bool: return (v as JetView).parked), "vier Flugzeuge stehen auf ihren Plätzen")
	_check(jets.all(func(v: VehicleView) -> bool: return v.position.y >= base.position.y), "und zwar auf dem Beton")
	var bomber := jets.filter(func(v: VehicleView) -> bool: return v.type.category == "strike_aircraft")[0] as JetView
	_commander._select([bomber], false)
	await process_frame
	_check("Startklar" in _panel._details.text, "die Leiste meldet Startklar")

	# Ein Panzer des Gegners rollt in Sicht, der Bomber bekommt ihn als Ziel.
	_simulation.viewer = 1
	_advance(1)
	var prey := _with_role("main_battle_tank", 1)
	var to := Vector2(base.position.x, base.position.z).lerp(Vector2(prey.position.x, prey.position.z), 0.35)
	_simulation.order_move(1, PackedInt32Array([prey.id]), to, false)
	_simulation.viewer = 0
	_advance(1)
	var id := bomber.id
	var seen := false
	for i in 300:
		_advance(1)
		if _world.vehicles.has(prey.id):
			seen = true
			break
	_check(seen, "der Panzer kommt in Sicht")
	# Angriffsmarsch, der auf einen Gegner zeigt, greift genau diesen an, wie es das Fadenkreuz verspricht.
	prey = _world.vehicles[prey.id]
	_commander._select([_world.vehicles[id]], false)
	_commander.camera.look_at_point(Vector3(prey.position.x, 0.0, prey.position.z), 0.0)
	await _press(KEY_F)
	var spot := _commander._screen_position(prey)
	_check(_commander._act_at(spot, false) == Commander.Act.ATTACK, "beim Angriffsmarsch steht über dem Gegner das Fadenkreuz")
	_check(_commander._act_at(spot + Vector2(140.0, 90.0), false) == Commander.Act.MARCH, "und über freiem Boden ein eigener Zeiger")
	await _click(spot, MOUSE_BUTTON_LEFT)
	_advance(6)
	var plan := _simulation.plans(0, PackedInt32Array([id]))
	_check(plan.size() == 4 and Vector2(plan[1], plan[2]).distance_to(Vector2(prey.position.x, prey.position.z)) < 3.0, "der Klick darauf verfolgt den Gegner, statt nur dorthin zu fliegen")
	_test_strike_alerts(prey)
	var highest := 0.0
	var least := 1.0
	var steepest := 0.0
	for i in 400:
		_advance(1)
		bomber = _world.vehicles[id]
		highest = maxf(highest, bomber.position.y - base.position.y)
		least = minf(least, bomber.cargo)
		steepest = maxf(steepest, absf(bomber._bank))
		if least < 1.0 and bomber.parked:
			break
	_check(highest > 15.0 and steepest > 0.2, "der Bomber steigt auf und legt sich in die Kurve")
	_check(least < 1.0, "er wirft ab")
	_check(bomber.parked, "und steht wieder auf seinem Platz")
	_commander._select([bomber], false)
	await process_frame
	_check("Wird beladen" in _panel._details.text, "die Leiste zeigt, dass er beladen wird")
	_advance(150)
	await process_frame
	_check(is_equal_approx(_world.vehicles[id].cargo, 1.0), "danach ist er wieder voll")

	_test_flight_levels()
	# Ein Rechtsklick auf den Horst holt Kreisende zurück.
	var fighter := _with_role("fighter", 0) as JetView
	_simulation.order_move(0, PackedInt32Array([fighter.id]), Vector2(home.x, home.z), false)
	_advance(60)
	_check(not fighter.parked, "der Jäger kreist")
	_commander._select([fighter], false)
	_commander.camera.look_at_point(Vector3(base.position.x, 0.0, base.position.z), 0.0)
	_commander._order_at(_commander.camera.camera.unproject_position(base.position + Vector3(0.0, 0.0, 10.0)), false)
	_advance(120)
	_check(fighter.parked, "ein Rechtsklick auf den Horst holt ihn zurück")

	await _press(KEY_T)
	_check(not _commander.selection().is_empty() and not _commander.selection().any(func(v: VehicleView) -> bool: return v is JetView), "T wählt das Heer ohne Flugzeuge")
	await _press(KEY_F7)
	_check(_commander.selection().size() == 4 and _commander.selection().all(func(v: VehicleView) -> bool: return v is JetView), "F7 wählt alle Flugzeuge")

	# Verkauft wird der Horst mit allem, was darauf steht.
	_check(base.state.refund > base.type.cost, "der Erlös zählt die Flugzeuge mit")
	_simulation.order_sell(0, base.id)
	_advance(4)
	_check(_own("payload").is_empty() and _structure("airbase") == null, "mit dem Horst gehen die Flugzeuge")

## Vor Schlägen warnt die Sirene nur, wen sie treffen können.
func _test_strike_alerts(foe: VehicleView) -> void:
	var hud: Hud = _main.get_node("Interface/Hud")
	var weapon := _world.weapon_types.find_custom(func(type: Dictionary) -> bool: return type.id == "gbu_54")
	var home := _structure("headquarters").position
	var hear := func(at: Vector3, player: int) -> Array:
		hud._notice.text = ""
		var before := _commander._warnings.size()
		_main._announce_strike({position = Vector2(at.x, at.z), weapon = weapon, player = player})
		return ["Beschuss" in hud._notice.text, _commander._warnings.size() > before]
	_check(hear.call(home, 1) == [true, true], "ein Schlag auf die eigene Basis löst Alarm aus")
	_check(hear.call(home + Vector3(26.0, 0.0, 0.0), 1) == [true, true], "einer dicht daneben auch")
	_check(hear.call(foe.position, 1) == [false, false], "ein Schlag anderswo geht einen nichts an")
	_check(hear.call(foe.position, 0) == [false, true], "der eigene wird ohne Alarm angekündigt")


## Kein Flugzeug springt von einem Bild zum nächsten in eine andere Höhe, auch nicht beim Durchstarten.
func _test_flight_levels() -> void:
	const FRAME := 1.0 / 60.0
	var jets := PackedInt32Array(_own("payload").map(func(v: VehicleView) -> int: return v.id))
	var out := Vector2(_structure("airbase").position.x, _structure("airbase").position.z).lerp(_battlefield_middle(), 0.6)
	var before := {}
	var worst := 0.0
	var highest := 0.0
	var landed := 0
	for step in 70 * 60:
		match step:
			0, 34 * 60: _simulation.order_move(0, jets, out, false)
			10 * 60, 35 * 60, 46 * 60: _simulation.order_retreat(0, jets)
		if step > 14 * 60 and step < 34 * 60 and step % 240 == 0:
			# Mitten im Anflug kommt ein neuer Auftrag, gleich danach geht es wieder heim.
			_simulation.order_move(0, jets, out, false)
		elif step > 14 * 60 and step < 34 * 60 and step % 240 == 40:
			_simulation.order_retreat(0, jets)
		_main._process(FRAME)
		for id in jets:
			var jet: JetView = _world.vehicles.get(id)
			if jet:
				if before.has(id):
					worst = maxf(worst, absf(jet.position.y - before[id]))
				before[id] = jet.position.y
				highest = maxf(highest, jet.lift)
	for id in jets:
		var jet: JetView = _world.vehicles.get(id)
		landed += int(jet != null and jet.parked and jet.lift < 0.01)
	_check(highest > 0.98 and landed == jets.size(), "alle erreichen ihre Flughöhe und stehen am Ende wieder auf dem Beton")
	_check(worst < 0.75, "in keinem Bild springt ein Flugzeug in der Höhe (höchstens %.2f m)" % worst)



## Heeresflugplatz: Hubschrauber und Kampfdrohnen landen dort, werden nur am Boden instand gesetzt und werfen nach
## der Forschung Täuschkörper ab.
func _test_pads() -> void:
	const FRAME := 1.0 / 60.0
	var original: String = _main._scenario
	_main._scenario = original.replace("supplies: 8000", "supplies: 60000").replace("army: [", "army: [(role: CombatDrone, count: 1), ")
	_main.start(1, 3, -1)
	_main._scenario = original
	await process_frame
	var home := _structure("headquarters").position
	await _build("power_plant", home + Vector3(-8.0, 0.0, -4.0) * CELL)
	await _build("supply_centre", _free_spot("supply_centre", home))
	await _build("vehicle_factory", _free_spot("vehicle_factory", home))
	await _build("airfield", _free_spot("airfield", home))
	var base := _structure("airfield")
	_check(base != null and base.is_complete(), "der Heeresflugplatz steht")
	if not base:
		return
	_choose(base)
	await process_frame
	_check("0 von 3 Landeplätzen" in _panel._details.text and "Repariert, wer hier landet" in _panel._details.text, "die Leiste nennt die Landeplätze")
	for kind in _world.unit_types.size():
		var type := _world.unit_types[kind]
		if type.category == "attack_helicopter" and type.faction == _main._factions[0]:
			_simulation.order_produce(0, base.id, kind)
	for i in 200:
		_advance(5)
		if _own("needs_pad").size() == 2:
			break
	var craft := _own("needs_pad")
	var fresh := _with_role("attack_helicopter", 0) as AircraftView
	_check(fresh.lift < 0.3 and _world._airfield_at(Vector2(fresh.position.x, fresh.position.z)) == base, "ein neuer Hubschrauber steht auf einem Landeplatz und startet dort")
	_simulation.order_land(0, PackedInt32Array(craft.map(func(v: VehicleView) -> int: return v.id)), base.id)
	_advance(120)
	craft = _own("needs_pad")
	_check(craft.size() == 2 and craft.all(func(v: VehicleView) -> bool: return (v as AircraftView).parked), "Hubschrauber und Drohne sind gelandet")
	_check(base.state.free_pads == 1, "ein Landeplatz bleibt frei")
	for view: AircraftView in craft:
		var foot := view.position.y - view._rest - base.position.y
		_check(absf(foot - 0.21) < 0.1, "%s steht auf dem Boden (%.2f m)" % [view.type.name, foot])
	_commander._select([craft[0]], false)
	await process_frame
	_check("Gelandet, startklar" in _panel._details.text, "die Leiste meldet, dass sie startklar ist")

	# Hinaus, zurück, unterwegs umentschieden: In keinem Bild springt die Höhe.
	var ids := PackedInt32Array(craft.map(func(v: VehicleView) -> int: return v.id))
	var out := Vector2(base.position.x, base.position.z).lerp(_battlefield_middle(), 0.3)
	var before := {}
	var worst := 0.0
	var highest := 0.0
	var spun := false
	for step in 60 * 60:
		match step:
			0, 24 * 60, 30 * 60: _simulation.order_move(0, ids, out, false)
			12 * 60, 27 * 60: _simulation.order_land(0, ids, base.id)
			33 * 60:
				_commander._select(_own("needs_pad"), false)
				_commander.camera.look_at_point(Vector3(base.position.x, 0.0, base.position.z), 0.0)
				var spot := _commander.camera.camera.unproject_position(base.position + base.transform.basis * Vector3(-6.0, 0.2, 9.0))
				_check(_commander._act_at(spot, false) == Commander.Act.ENTER, "der Mauszeiger zeigt das Landen an")
				_commander._order_at(spot, false)
		_main._process(FRAME)
		for id in ids:
			var view: AircraftView = _world.vehicles.get(id)
			if view:
				view._process(FRAME)
				if before.has(id):
					worst = maxf(worst, absf(view.position.y - before[id]))
				before[id] = view.position.y
				highest = maxf(highest, view.lift)
				spun = spun or view.is_turning() and view.lift > 0.5
	craft = _own("needs_pad")
	_check(highest > 0.98 and spun, "sie erreichen ihre Flughöhe mit laufenden Rotoren")
	_check(worst < 0.5, "in keinem Bild springt ihre Höhe (höchstens %.2f m)" % worst)
	_check(craft.size() == 2 and craft.all(func(v: VehicleView) -> bool: return (v as AircraftView).parked and (v as AircraftView).lift < 0.01), "ein Rechtsklick auf den Flugplatz lässt sie landen")
	_check(craft.all(func(v: VehicleView) -> bool: return not (v as AircraftView).is_turning()), "am Boden stehen die Rotoren still")
	var tank: Array[VehicleView] = [_with_role("main_battle_tank", 0)]
	var on_ground: bool = _commander._can_hit(tank, craft[0])
	(craft[0] as AircraftView).parked = false
	_check(on_ground and not _commander._can_hit(tank, craft[0]), "am Boden trifft sie auch ein Panzer, in der Luft nicht")
	(craft[0] as AircraftView).parked = true

	# Monteure laufen aus der Halle zum Hubschrauber.
	craft[0].mending = 60.0
	var team := Mechanics.new(base, craft[0], _main._battlefield.terrain, _world.skyline)
	_world.add_child(team)
	var arrived := false
	for i in 900:
		team.advance(1.0 / 30.0)
		if team.are_working():
			arrived = true
			craft[0].mending = 0.0
		if team.is_done():
			break
	_check(arrived and team.is_done(), "Monteure kommen zum Landeplatz und gehen wieder")
	team.free()

	# Forschung: volle Vorräte für alle, die Leiste zählt sie.
	_choose(base)
	await process_frame
	var study: int = _panel.project_types.find_custom(func(type: Dictionary) -> bool: return type.id == "countermeasures")
	_check(_simulation.flares_of(ids[0]) == Vector2i.ZERO, "ohne Forschung gibt es keine Täuschkörper")
	_simulation.order_develop(0, base.id, study)
	for i in 100:
		_advance(5)
		if _simulation.project_states(0)[study] == "done":
			break
	var helicopter := _with_role("attack_helicopter", 0) as AircraftView
	_check(_simulation.flares_of(helicopter.id) == Vector2i(3, 3), "nach der Forschung hat der Hubschrauber drei Salven")
	_commander._select([helicopter], false)
	await process_frame
	await process_frame
	_check("Täuschkörper: 3 von 3 Salven" in _panel._details.text, "die Leiste zählt die Täuschkörper")
	var fires := _world.effects._sources.size()
	_world.effects.decoys(helicopter)
	_check(_world.effects._sources.size() == fires + 8, "acht Fackeln fallen")

	# Der Ausbau wächst neben den Landeplätzen.
	_simulation.order_extend(0, base.id, 0)
	for i in 100:
		_advance(5)
		if base.has_annex():
			break
	_check(base.has_annex() and base._annex.visible, "der Hangar steht")
	_simulation.order_sell(0, base.id)
	_advance(120)
	_check(_own("needs_pad").size() == 2 and _own("needs_pad").all(func(v: VehicleView) -> bool: return not (v as AircraftView).parked), "wird der Flugplatz verkauft, steigen sie auf")


## Freier Platz für ein Gebäude in der Nähe
func _free_spot(id: String, home: Vector3) -> Vector3:
	var kind := _world.structure_types.find_custom(func(t: Dictionary) -> bool: return t.id == id)
	for ring in range(5, 30):
		for step in 16:
			var at := Vector2(home.x, home.z) + Vector2.from_angle(step * TAU / 16.0) * ring * CELL
			if _simulation.placement(0, kind, at, 0).problem.is_empty():
				return Vector3(at.x, 0.0, at.y)
	return home


## Tiere fliehen rechtzeitig, vor allem, was der Spieler sieht, und nur davor.
func _test_animals(maps: Array) -> void:
	for map: String in maps:
		_main.map = map
		_main.start(1, 3, -1)
		await process_frame
		var field: Battlefield = _main.get_node("Battlefield")
		var wild := field.wildlife
		var expected := {}
		for kind: String in field.look.animals:
			expected[kind] = true
		var found := {}
		for herd in wild.herds:
			found[herd.kind] = true
		_check(found == expected and wild.herds.all(func(h: Wildlife.Herd) -> bool: return not h.fleeing), "%s: %d Herden und Schwärme sind da und ruhig" % [map, wild.herds.size()])
		# Ein Fahrzeug jagt jeder Herde so schnell hinterher, wie das schnellste im Spiel fährt.
		var closest := INF
		var is_dry := true
		var fled := 0
		for herd in wild.herds:
			var hunter := herd.middle() + Vector2(60.0, 10.0)
			var before := herd.middle()
			var farthest := 0.0
			var way := PackedVector2Array()
			for i in 400:
				if i % 10 == 0:
					way = wild._grid.get_point_path(wild._open_cell(hunter), wild._open_cell(herd.middle()), true).slice(1)
				while way.size() > 1 and hunter.distance_to(way[0]) < 1.0:
					way.remove_at(0)
				hunter = hunter.move_toward(way[0] if way.size() > 1 else herd.middle(), 20.0 * 0.05)
				wild.advance(0.05, PackedVector2Array([hunter]))
				farthest = maxf(farthest, herd.middle().distance_to(before))
				for k in herd.at.size():
					if not herd.flies:
						closest = minf(closest, herd.at[k].distance_to(hunter))
						is_dry = is_dry and not field.is_wet(field.ground(herd.at[k].x, herd.at[k].y))
			fled += int(farthest > 40.0)
		# In Ruhe gelassen, bleiben sie irgendwann stehen oder landen.
		for i in 1200:
			wild.advance(0.05, PackedVector2Array())
		_check(fled == wild.herds.size(), "%s: alle laufen oder fliegen davon (%d von %d)" % [map, fled, wild.herds.size()])
		_check(closest > 2.5, "%s: kein Tier wird eingeholt (%.1f m)" % [map, closest])
		_check(is_dry, "%s: keins läuft ins Wasser" % map)
		_check(wild.herds.all(func(h: Wildlife.Herd) -> bool: return not h.fleeing and h.height[0] < 0.1), "%s: danach kommen alle zur Ruhe" % map)
	var wild: Wildlife = (_main.get_node("Battlefield") as Battlefield).wildlife
	var herd := wild.herds[0]
	_world.effects._blast(Vector3(herd.middle().x + 55.0, 0.0, herd.middle().y), 1.0)
	_check(herd.fleeing, "auch eine Explosion schreckt sie auf")


func _test_landmarks() -> void:
	var original: String = _main._scenario
	_main._scenario = original.left(original.find("army:")) + "army: [(role: Infantry, count: 2), (role: InfantryFightingVehicle, count: 1), (role: MainBattleTank, count: 4), (role: Engineer, count: 1)])"
	_main.map = "wadi"
	_main.start(1, 3, -1)
	_main._scenario = original
	await process_frame
	_check(_world.landmarks.size() == 4 and _world.landmarks.values().all(func(l: LandmarkView) -> bool: return l.player == -1), "vier zivile Gebäude gehören niemandem")
	var refinery: LandmarkView = _world.landmarks.values().filter(func(l: LandmarkView) -> bool: return l.type.id == "refinery")[0]
	_check(not refinery._flag.visible, "der Mast ist leer")
	var units := _own("infantry") + _own("seats")
	_commander._select(units, false)
	_commander.camera.look_at_point(refinery.position, 0.0)
	await process_frame
	await _click_at(refinery.position + Vector3.UP * 3.0, MOUSE_BUTTON_RIGHT)
	var steps := 0
	while refinery.state.claimer < 0 and steps < 900:
		_advance(5)
		steps += 5
	_check(refinery.state.claimer == 0 and refinery._flag.visible, "nach einem Rechtsklick besetzen die Trupps die Raffinerie (%d)" % steps)
	var low := refinery._flag.position.y
	_advance(65)
	_check(refinery.player == 0 and refinery._flag.position.y > low + 3.0, "die eigene Fahne ist gestiegen")
	_check(_main._hud._feed.get_children().any(func(line: Button) -> bool: return line.text == "Raffinerie besetzt"), "eine Meldung nennt sie")
	var before := _simulation.supplies(0)
	_advance(130)
	_check(_simulation.supplies(0) >= before + 100, "die Raffinerie liefert Nachschub (%d)" % (_simulation.supplies(0) - before))
	var book: Handbook = _main._hud.handbook
	book.open_structure(_world.structure_types.size(), 1, 3)
	var entries := book._list.get_children().slice(-_world.landmark_types.size())
	_check(entries.all(func(entry: HandbookEntry) -> bool: return entry._note == "Zivil"), "das Handbuch führt zivile Gebäude auf")
	book.close()
	await _test_ruin(refinery)


## Der Gegner zerstört die eigene Raffinerie. Sie brennt aus, Pioniere bauen sie wieder auf, dann holt er sie sich.
func _test_ruin(refinery: LandmarkView) -> void:
	var at := Vector2(refinery.position.x, refinery.position.z)
	var over := refinery.position + Vector3.UP * 2.0
	var roof := refinery.position.y + refinery.top().y
	_simulation.order_move(0, _commander._ids(_own("infantry") + _own("seats")), at - Vector2(70.0, 0.0), false)
	# Angreifen kann er sie erst, wenn er gesehen hat, wem sie gehört.
	var raiders := PackedInt32Array(_with_type(1, "main_battle_tank"))
	_simulation.order_move(1, raiders, at + Vector2(30.0, -30.0), false)
	_pass_until(func() -> bool: return Array(raiders).any(func(id: int) -> bool: return _world.vehicles.has(id) and _world.vehicles[id].position.distance_to(refinery.position) < 50.0), 3000)
	_simulation.order_attack(1, raiders, refinery.id)
	var steps := _pass_until(func() -> bool: return refinery.health < 0.55, 2400)
	_check(refinery.health < 0.55 and not refinery.wounds().is_empty(), "Treffer reißen Löcher in die Raffinerie (%d)" % steps)
	_check(_main._next_alarm > _simulation.tick(), "es gibt Alarm")
	_pass_until(refinery.is_ruin, 1200)
	_check(refinery.is_ruin() and refinery.player < 0 and not refinery._flag.visible, "danach liegt sie in Trümmern und gehört niemandem")
	_check(refinery._rubble.visible and refinery.position.y + refinery.top().y < roof and not _world.skyline.has(refinery.id), "es bleibt Schutt, über den man hinwegfliegt")
	_check(_main._hud._feed.get_children().any(func(line: Button) -> bool: return line.text == "Raffinerie zerstört"), "eine Meldung nennt den Verlust")
	_check(refinery.state.fire > 35.0, "sie brennt")
	var engineers := _own("builds")
	_commander._select(engineers, false)
	_commander.camera.look_at_point(refinery.position, 0.0)
	await process_frame
	_check(_act_over(over) == Commander.Act.DENY and "brennt" in _commander._work_problem(refinery), "solange es brennt, baut niemand etwas auf")
	_simulation.order_move(1, raiders, ENEMY_BASE, false)
	_pass_until(func() -> bool: return refinery.state.fire == 0.0, 1300)
	_check(_act_over(over) == Commander.Act.REPAIR, "danach zeigt der Zeiger den Schraubenschlüssel")
	_commander._select(_own("infantry"), false)
	_check(_act_over(over) == Commander.Act.MOVE, "Trupps können mit der Ruine nichts anfangen")
	_commander._select(engineers, false)
	var before := _simulation.supplies(0)
	await _click_at(over, MOUSE_BUTTON_RIGHT)
	_advance(1)
	_check(_simulation.supplies(0) == before - refinery.type.cost, "der Wiederaufbau kostet einmal (%d)" % (before - _simulation.supplies(0)))
	_pass_until(func() -> bool: return refinery.state.rebuilt > 0.5, 2400)
	_check(refinery._scaffold != null and refinery.mending > 0.0, "ringsum steht ein Gerüst, und es wird geschweißt")
	_pass_until(refinery.is_complete, 1200)
	_check(refinery.is_complete() and refinery.health == 1.0 and not refinery._rubble and not refinery._scaffold and refinery.player < 0, "dann steht sie wieder und gehört niemandem")

	# Niemand steht im Weg, wenn der Gegner sie sich holt.
	_simulation.order_move(0, _commander._ids(_own("infantry") + _own("seats") + _own("builds")), at - Vector2(130.0, 0.0), false)
	_advance(60)
	var squad := _with_type(1, "infantry")[0]
	_simulation.order_move(1, PackedInt32Array([squad]), _simulation.landmark_approach(refinery.id, Vector2(_world.battlefield.size.x, _world.battlefield.size.y)), false)
	_simulation.viewer = 1
	_pass_until(func() -> bool: return refinery.player == 1, 4200)
	_simulation.viewer = 0
	_advance(1)
	_check(refinery.player == -1, "davon weiß nur, wer es gesehen hat")
	_simulation.order_move(0, _commander._ids(_own("armed")), at - Vector2(60.0, 0.0), false)
	_pass_until(func() -> bool: return refinery.player == 1, 2400)
	await process_frame
	var tanks := _commander._filter(_commander._mine(), func(v: VehicleView) -> bool: return v.type.category == "main_battle_tank")
	_commander._select(tanks, false)
	_check(_act_over(over) == Commander.Act.ATTACK, "hält sie der Gegner, greifen Panzer sie an")
	_commander._select(tanks + _own("infantry"), false)
	_check(_act_over(over) == Commander.Act.CAPTURE, "sind Trupps dabei, besetzen die sie")
	_commander.prepare(Commander.Mission.ATTACK)
	_check(_act_over(over) == Commander.Act.ATTACK, "ein Angriffsmarsch darauf zerstört sie trotzdem")
	_commander.cancel()


func _act_over(at: Vector3) -> int:
	return _commander._act_at(_commander.camera.camera.unproject_position(at), false)


## Kennungen aller Einheiten dieser Rolle, auch der verborgenen
func _with_type(player: int, category: String) -> Array[int]:
	var ids: Array[int] = []
	_simulation.viewer = player
	_advance(1)
	for vehicle: VehicleView in _world.vehicles.values():
		if vehicle.player == player and vehicle.type.category == category:
			ids.append(vehicle.id)
	_simulation.viewer = 0
	_advance(1)
	return ids


## Lässt die Zeit laufen, bis `done` eintritt, höchstens `most` Ticks. Liefert, wie viele es waren.
func _pass_until(done: Callable, most: int) -> int:
	var steps := 0
	while not done.call() and steps < most:
		_advance(1)
		steps += 5
	return steps


## Güterzug: Er steht rechtzeitig am Bahnhof, entlädt, wartet vor Einheiten und fährt zurück.
func _test_train() -> void:
	_main.map = "kleinstadt"
	_main.start(1, 3, -1)
	await process_frame
	_check(_world.trains.size() == 2, "zu jedem Bahnhof führt ein Gleis vom Kartenrand (%d)" % _world.trains.size())
	var station: int = _world.trains.keys()[0]
	var train := _world.trains[station]
	_check(not train.locomotive.visible, "am Anfang ist kein Zug da")
	var full := train._cars[1].mesh
	while _world.landmarks[station].state.seconds > 1.0:
		_advance(1)
	_check(absf(train.way - train.stop()) < 0.2 and not train.is_moving(), "zur Lieferung steht er am Bahnsteig (%.1f von %.1f m)" % [train.way, train.stop()])
	_check(train._cars[1].mesh == full, "noch ist er beladen")
	_advance(20)
	_check(train._cars[1].mesh != full, "danach nicht mehr")
	_advance(130)
	_check(train.speed < -5.0, "er fährt rückwärts zurück")
	var field: Battlefield = _main.get_node("Battlefield")
	var tail := train._point(field, train.way - train._length - 30.0)
	for i in 60:
		train.advance(0.1, field, _world.effects.sounds, 90.0, 120.0, [tail] as Array[Vector3])
	_check(not train.is_moving() and train.way - train._length > 40.0, "vor einer Einheit auf den Gleisen hält er an")
	for i in 700:
		train.advance(0.1, field, _world.effects.sounds, 90.0, 120.0, [] as Array[Vector3])
	_check(train.way == 0.0 and not train.locomotive.visible, "ist sie weg, verlässt er die Karte")
	_main.map = "flusstal"


func _with_role(category: String, player: int) -> VehicleView:
	for vehicle: VehicleView in _world.vehicles.values():
		if vehicle.player == player and vehicle.type.category == category:
			return vehicle
	return null


func _test_victory() -> void:
	_check(not _enemy_base(), "die gegnerische Basis liegt im Nebel")
	await _press(KEY_T)
	_simulation.order_move(0, _commander._ids(_commander.selection()), ENEMY_BASE, true)
	var discovered := false
	for i in 30:
		_advance(50)
		await process_frame
		discovered = discovered or _enemy_base() != null
		if _simulation.winner() >= 0:
			break
	_check(discovered, "beim Anmarsch kommt sie in Sicht")
	_check(_simulation.winner() == 0, "die gegnerische Basis fällt")
	_check(_world.structures.values().all(func(v: StructureView) -> bool: return v.player == 0),
		"zerstörte Gebäude verschwinden")
	_check(_main._hud.results.visible, "am Ende erscheint die Auswertung")


func _test_opponent() -> void:
	var lobby: Lobby = _main._hud.menu.lobby
	_check(lobby._levels.size() == 6, "das Menü bietet sechs Schwierigkeitsgrade an")
	_check("+30 %" in lobby._levels[5] and "%" not in "".join(lobby._levels.slice(0, 5)), "nur der stärkste bekommt mehr Nachschub, und das steht dabei")
	lobby.seats[1].who = 3
	lobby._refresh()
	var ways: Array = lobby._table.get_children().filter(func(cell: Node) -> bool: return cell is MenuButton)
	_check(ways[0].disabled and ways[0].text == "–" and ways[1].text == "Zufällig", "die Spielweise eines Computers ist zunächst offen")
	var popup: PopupMenu = ways[1].get_popup()
	for item in popup.item_count:
		if popup.get_item_text(item) in ["Defensiv", "Drohnen"]:
			popup.index_pressed.emit(item)
	_check(ways[1].text == "Defensiv · Drohnen", "Haltung und Schwerpunkt lassen sich wählen: %s" % ways[1].text)
	lobby._start.pressed.emit()
	await process_frame
	var plan := _simulation.strategies(1)
	_check(_simulation.strategies(0).is_empty() and plan.size() == 1 and plan[0].stance == 2 and plan[0].focus == 4, "der Gegner hält sich daran")
	_check(_simulation.tick() < 30 and _simulation.winner() < 0, "eine neue Partie beginnt")
	_advance(360)
	_check(not _enemy_base(), "vom Aufbau des Gegners ist nichts zu sehen")
	_simulation.viewer = -1
	var buildings := _simulation.structures().filter(func(s: Dictionary) -> bool: return s.player == 1)
	_check(buildings.size() >= 3, "der Gegner baut eine Basis")
	_simulation.viewer = 0
	var notice: Label = _main.get_node("Interface/Hud/Notice")
	var warned := false
	for i in 60:
		_advance(50)
		await process_frame
		warned = warned or "angegriffen" in notice.text
		if _simulation.winner() >= 0:
			break
	_check(warned, "bei einem Angriff kommt eine Warnung")
	_check(_simulation.winner() == 1, "wer nichts tut, verliert")
	_check(_main._hud.results._title.text == "Niederlage", "die Auswertung meldet die Niederlage")
	_check(_enemy_base() != null and _simulation.fog().count(255) == _simulation.fog().size(),
		"nach dem Ende lichtet sich der Nebel")


## Alle Rollen beider Seiten treffen aufeinander, damit jedes Modell und jeder Effekt vorkommt.
func _test_arms() -> void:
	var original: String = _main._scenario
	var army := ""
	for role in ["MainBattleTank", "Artillery", "AirDefence", "Infantry", "AntiTankTeam", "AttackHelicopter", "ReconDrone"]:
		army += "(role: %s, count: 2)," % role
	_main._scenario = original.left(original.find("army:")) + "army: [%s])" % army
	for own in _simulation.faction_names().size():
		_main.start(own, (own + 2) % 5, -1)
		await process_frame
		_check(_world.vehicles.size() == 14 and _own("infantry").size() == 4 and _own("flies").size() == 4,
			"Fraktion %d stellt alle Waffengattungen auf" % own)
	_simulation.viewer = -1
	_advance(1)
	var fired := {}
	for round_index in 40:
		for player in 2:
			var ids := _simulation.unit_ids()
			var own := PackedInt32Array()
			for i in range(0, ids.size(), 4):
				if ids[i + 1] == player:
					own.append(ids[i])
			_simulation.order_move(player, own, Vector2(192, 128), true)
		for i in 60:
			_simulation.advance(1.0 / 30.0)
			for event: Dictionary in _simulation.take_events():
				if event.type == "fired":
					fired[event.weapon] = true
				_world.show_event(event)
			_world.sync(_simulation, 1.0 / 30.0)
			_world.effects.advance(1.0 / 30.0)
		await process_frame
	_check(fired.size() >= 10, "im Gefecht feuern alle Waffengattungen (%d Waffen)" % fired.size())
	_check(_world.vehicles.size() < 28, "es gibt Verluste (%d von 28 übrig)" % _world.vehicles.size())
	_main._scenario = original


## Die Ukraine entwickelt sich weiter und führt einen Schlag.
func _test_development() -> void:
	for own in _simulation.faction_names().size():
		_main.start(own, (own + 2) % 5, -1)
		await process_frame
		var shown: Development = _main.get_node("Interface/Hud").development
		var steps: Array = shown._cards.keys().map(func(step: int) -> Dictionary: return _simulation.upgrade_types()[step])
		_check(steps.size() == 9 and steps.all(func(of: Dictionary) -> bool: return shown.portraits.upgrade(of) != null),
			"die Wege der Fraktion %d haben Bilder" % own)
		_check(steps.all(func(of: Dictionary) -> bool: return of.strike < 0 or MissileFactory.has(_world.weapon_types[of.strike].id)),
			"ihre Schläge haben Modelle")
		_check(steps.all(func(of: Dictionary) -> bool: return not of.unlocks.is_empty() or of.strike >= 0 or of.improves >= 0),
			"jede ihrer Stufen bewirkt etwas")
	var original: String = _main._scenario
	_main._scenario = original.replace("supplies: 8000", "points: 260, supplies: 30000")
	_main.start(4, 3, -1)
	_main._scenario = original
	await process_frame
	var hud: Hud = _main.get_node("Interface/Hud")
	_check(hud.get_node("%Points").text == "260", "die Punkte stehen in der Kopfleiste")
	var window := hud.development
	var first: PackedInt32Array = window.paths.filter(func(p: Dictionary) -> bool: return p.id == "ua_usa")[0].steps
	_simulation.order_research(0, first[0])
	_advance(1)
	await process_frame
	_check(_simulation.upgrade_states(0)[first[1]] == "centre", "die zweite Stufe braucht ein Forschungszentrum")
	var home := _structure("headquarters").position
	await _build("supply_centre", home + Vector3(9.0, 0.0, 0.0) * CELL)
	await _build("power_plant", home + Vector3(-8.0, 0.0, -2.0) * CELL)
	await _build("vehicle_factory", home + Vector3(2.0, 0.0, -10.0) * CELL)
	await _build("research_centre", home + Vector3(-9.0, 0.0, 6.0) * CELL)
	var centre := _structure("research_centre")
	_check(centre and centre.is_complete(), "das Forschungszentrum steht")
	if not centre:
		return
	_choose(centre)
	await process_frame
	await _press(KEY_C)
	_check(window.visible, "C öffnet am Forschungszentrum die Entwicklung")
	await _press(KEY_R)
	_check(not window.visible, "R schließt sie")
	await _press(KEY_R)
	_check(window.visible and window._cards.size() == 9, "R öffnet die Entwicklung mit drei Wegen")
	_check(root.get_visible_rect().encloses(window.get_global_rect()), "das Fenster passt auf den Bildschirm")
	var own: PackedInt32Array = window.paths.filter(func(p: Dictionary) -> bool: return p.id == "ua_own")[0].steps
	var usa: PackedInt32Array = window.paths.filter(func(p: Dictionary) -> bool: return p.id == "ua_usa")[0].steps
	var europe: PackedInt32Array = window.paths.filter(func(p: Dictionary) -> bool: return p.id == "ua_europe")[0].steps
	_check(window._cards[europe[1]].disabled, "die zweite Stufe braucht zuerst die erste")
	for step: int in [own[0], usa[1]]:
		await _click(window._cards[step].get_global_rect().get_center(), MOUSE_BUTTON_LEFT)
		_advance(1)
		await process_frame
	var states := _simulation.upgrade_states(0)
	_check(states[own[0]] == "owned" and states[usa[1]] == "owned" and _simulation.points(0) == 10, "drei Stufen sind gekauft")
	_check(states[europe[1]] == "closed" and states[own[1]] == "points", "der andere Weg ist verschlossen")
	await _press(KEY_ESCAPE)
	_check(not window.visible and _main._running, "Esc schließt nur das Fenster")

	_check(hud._strike_buttons.size() == 1, "ein Knopf für die Drohnen erscheint")
	await _press(KEY_Y)
	_check(_commander.aiming >= 0, "seine Taste sucht ein Ziel")
	var target := _structure("headquarters").position + Vector3(20.0, 0.0, -20.0)
	await _click_at(target, MOUSE_BUTTON_LEFT)
	_check(_commander.aiming < 0, "ein Klick löst den Schlag aus")
	var flying := 0
	for i in 60:
		_advance(1)
		flying = maxi(flying, _world.effects._strikes.values().reduce(func(sum: int, kind: MultiMesh) -> int: return sum + kind.visible_instance_count, 0))
	await process_frame
	_check(flying == 2, "zwei Drohnen sind in der Luft zu sehen")
	_check(hud._strike_buttons.values()[0].disabled, "danach lädt er nach")


## Mit Fließband entstehen im Fahrzeugwerk zwei Fahrzeuge zugleich.
func _test_assembly_line() -> void:
	# Das Band braucht Strom, den liefert ein zweiter Block.
	var plant := _structure("power_plant")
	var made := _simulation.power(0).x
	_simulation.order_extend(0, plant.id, 0)
	for i in 100:
		if plant.has_annex():
			break
		_advance(3)
		await process_frame
	_check(_simulation.power(0).x > made and _simulation.is_powered(0), "ein zweiter Block liefert mehr Strom")
	var factory := _structure("vehicle_factory")
	_choose(factory)
	await process_frame
	_check(_panel._actions.size() == 9 and _panel._buttons.columns == 5, "das Fahrzeugwerk bietet zu seinen sieben Fahrzeugen zwei Ausbauten an")
	var line := _panel._actions[7]
	_check(line.button.title == "Fließband", "der erste ist das Fließband")
	line.button.pressed.emit()
	_advance(6)
	await process_frame
	_check(factory.planned_annex().get("id", "") == "assembly_line" and not factory.has_annex(), "ein Klick bestellt es")
	var movers := factory._movers.size()
	for i in 200:
		if factory.has_annex():
			break
		_advance(3)
		await process_frame
	_check(factory.has_annex() and _panel._actions.size() == 7, "danach ist der Platz belegt")
	_check(movers > factory._model.movers.size(), "seine Greifer bewegen sich")
	_check("zugleich" in _panel._details.text, "die Leiste nennt die Wirkung: %s" % _panel._details.text)
	for i in 3:
		_simulation.order_produce(0, factory.id, _own("heavy")[0].kind)
	_advance(10)
	await process_frame
	var progress: PackedFloat32Array = factory.state.progress
	_check(progress.size() == 2 and progress[0] > 0.0 and progress[1] > 0.0, "zwei Panzer entstehen zugleich: %s" % progress)
	for i in 3:
		_simulation.order_cancel(0, factory.id, 0)
	_advance(1)
	await process_frame



## Karten-Editor: malen, spiegeln, aufstellen, prüfen, speichern, ausprobieren.
func _test_editor() -> void:
	var menu: Menu = _main._hud.menu
	var editor := menu.editor
	var draft := editor.draft
	var canvas := editor.canvas
	menu.open("", false)
	menu.open_page(editor)
	await process_frame
	await process_frame
	_check(editor.is_visible_in_tree() and draft.size == Vector2i(104, 72), "der Editor beginnt mit einer leeren Karte")
	editor.check()
	_check(editor._test.disabled and editor._remarks.get_child_count() > 0, "ohne Startplätze lässt sie sich nicht testen")

	editor._choose("~")
	editor._brush_width.value = 3
	await _drag(canvas.get_global_rect().position + canvas.spot_of(Vector2i(30, 20)), canvas.get_global_rect().position + canvas.spot_of(Vector2i(40, 20)))
	_check(draft.symbol_at(Vector2i(35, 20)) == "~" and draft.symbol_at(Vector2i(104 - 36, 72 - 21)) == "~", "Ziehen malt Wasser und dreht es auf die andere Seite")
	editor._step(true)
	_check(draft.symbol_at(Vector2i(35, 20)) == "." and draft.can_redo(), "Rückgängig nimmt beides zurück")
	editor._step(false)

	editor._choose("1")
	await _click(canvas.get_global_rect().position + canvas.spot_of(Vector2i(14, 36)), MOUSE_BUTTON_LEFT)
	_check(draft.count("1") == 2, "ein Klick stellt zwei Startplätze auf")
	editor._choose("$")
	await _click(canvas.get_global_rect().position + canvas.spot_of(Vector2i(35, 20)), MOUSE_BUTTON_LEFT)
	_check(draft.count("$") == 2 and draft.symbol_at(Vector2i(35, 20)) == ".", "ein Lager im Wasser bekommt festen Boden")
	await _click(canvas.get_global_rect().position + canvas.spot_of(Vector2i(14, 38)), MOUSE_BUTTON_LEFT)
	_check(draft.count("$") == 2, "auf dem Startplatz ist kein Platz für ein Lager")
	draft.paint([Vector2i(35, 20)] as Array[Vector2i], "#")
	_check(draft.symbol_at(Vector2i(35, 20)) == ".", "unter das Lager lässt sich kein Fels malen")
	await _drag(canvas.get_global_rect().position + canvas.spot_of(Vector2i(35, 20)), canvas.get_global_rect().position + canvas.spot_of(Vector2i(35, 30)))
	_check(draft.object_at(Vector2i(35, 30)) >= 0 and draft.object_at(Vector2i(104 - 36, 72 - 31)) >= 0, "Lager lassen sich mitsamt Spiegelbild verschieben")
	for spot: Array in [["o", Vector2i(20, 12)], ["K", Vector2i(50, 20)], ["h", Vector2i(60, 10)], ["h", Vector2i(63, 10)]]:
		_check(draft.place(spot[0], spot[1]) == "", "%s findet Platz" % spot[0])
	editor.check()
	_check(not editor._test.disabled and editor._remarks.get_child_count() == 1 and canvas.marks.is_empty(), "die Prüfung ist zufrieden")
	_check(editor._table.get_child_count() == 15, "sie nennt die Wege beider Plätze")
	draft.remember()
	draft.mirror = MapDraft.Mirror.NONE
	for y in 72:
		draft.paint([Vector2i(41, y)] as Array[Vector2i], "~")
	editor.check()
	_check(editor._test.disabled and not canvas.marks.is_empty(), "ein Fluss ohne Brücke fällt ihr auf")
	editor._step(true)

	var before := Landscapes.all().size()
	draft.title = "Prüf Straße"
	var text := draft.write()
	_check(editor.save_map() and draft.file.get_file() == "pruef_strasse.txt", "Speichern legt eine Datei mit ihrem Namen an")
	_check(Landscapes.all().size() == before + 1 and menu.lobby._cards[-1].notes.name == "Prüf Straße", "sie steht bei den Gefechten zur Wahl")
	var copy := MapDraft.new()
	copy.sizes = draft.sizes
	_check(copy.read(text) and copy.write() == text, "gelesen und geschrieben ist sie dieselbe")
	var turning := MapDraft.new()
	turning.sizes = draft.sizes
	turning.clear(Vector2i(80, 80))
	turning.mirror = MapDraft.Mirror.TURN_FOUR
	turning.place("1", Vector2i(40, 12))
	_check(turning.place("$", Vector2i(20, 30)) == "" and turning.count("$") == 4, "vierfach gedreht entstehen vier Lager")
	var written := turning.write()
	_check(written.count("%") == 2 and written.count("$") == 2, "zwei davon stehen hochkant")
	_check(copy.read(written) and copy.write() == written and copy.objects.map(func(o: Dictionary) -> Rect2i: return o.area).all(func(area: Rect2i) -> bool:
		return turning.objects.any(func(o: Dictionary) -> bool: return o.area == area)), "und so liest er sie wieder")
	# Daten aus der Zeit, als das Spiel noch anders hieß
	var old := _folder.path_join("alt")
	var new := _folder.path_join("neu")
	for place: String in [old.path_join("karten"), new]:
		DirAccess.make_dir_recursive_absolute(place)
	for file: String in [old.path_join("gefecht.cfg"), old.path_join("karten/a.txt"), old.path_join("fremdes.txt"), new.path_join("gefecht.cfg")]:
		FileAccess.open(file, FileAccess.WRITE).store_string(file)
	_check(OldFolder.fetch(old, new) == 1 and FileAccess.file_exists(new.path_join("karten/a.txt")) and not FileAccess.file_exists(new.path_join("fremdes.txt")), "Daten aus dem alten Ordner kommen mit")
	_check(FileAccess.get_file_as_string(new.path_join("gefecht.cfg")).contains("neu") and FileAccess.file_exists(old.path_join("karten/a.txt")), "nichts wird überschrieben oder weggenommen")
	DirAccess.remove_absolute(new.path_join("karten/a.txt"))
	_check(OldFolder.fetch(old, new) == 0, "Gelöschtes kommt nicht wieder")
	for file: String in ["alt/karten/a.txt", "alt/karten", "alt/gefecht.cfg", "alt/fremdes.txt", "alt", "neu/karten", "neu/gefecht.cfg", "neu/uebernommen", "neu"]:
		DirAccess.remove_absolute(_folder.path_join(file))
	editor.import_map("res://project.godot")
	_check(draft.title == "Prüf Straße", "eine fremde Datei nimmt er nicht an")

	editor._measure.button_pressed = true
	editor._simulation.start_trials(_main._scenario, draft.write(), 2)
	for i in 1200:
		if _simulation.trials().played >= 2:
			break
		await create_timer(0.05).timeout
	editor._show_trials()
	_check(_simulation.trials().played == 2 and editor._result.get_child_count() == 3, "zwei Probepartien ergeben zwei Balken und ein Urteil")
	editor._measure.button_pressed = false

	editor._try(true)
	await process_frame
	_check(_main._running and _main._watching and _simulation.viewer == -1 and not _main._hud._idle.visible, "Ansehen zeigt das Gelände ohne Gegner")
	_check(_simulation.map_text() == draft.write(), "und zwar den Entwurf")
	_main._leave()
	_check(menu.visible and editor.is_visible_in_tree(), "danach geht es im Editor weiter")
	editor._try(false)
	await process_frame
	_check(_main._running and not _main._watching and _world.structures.size() == 1, "Testen beginnt ein Gefecht")
	_main._leave()
	for map: String in Landscapes.MAPS:
		var source := Landscapes.read(map)
		_check(copy.read(source) and _same_cells(source, copy.write()), "%s übersteht Lesen und Schreiben" % map)
	copy.clear(Vector2i(96, 96))
	for mirror: MapDraft.Mirror in range(1, 7):
		copy.mirror = mirror
		copy.clear(Vector2i(96, 96))
		_check(copy.place("1", Vector2i(20, 11)) == "", "Spiegelung %d stellt Startplätze auf" % mirror)
		_check(copy.count("1") == [1, 2, 2, 2, 4, 4, 8][mirror] and copy.read(copy.write()), "es sind so viele wie erwartet: %d" % copy.count("1"))
	draft.clear(Vector2i(104, 72))
	menu.go_back()


## Nur Reste unvollständiger Häuserblocks dürfen zu Boden werden.
func _same_cells(one: String, other: String) -> bool:
	var before := Landscapes.rows(one)
	var after := Landscapes.rows(other)
	for y in before.size():
		for x in before[y].length():
			if before[y][x] != after[y][x] and (before[y][x] not in "hH" or after[y][x] != "."):
				return false
	return before.size() == after.size()


## Forschung an der Kaserne, Nebelwand und eine Attrappe.
func _test_ruse() -> void:
	var original: String = _main._scenario
	_main._scenario = original.left(original.find("army:")).replace("supplies: 8000", "supplies: 30000") \
		+ "army: [(role: Engineer, count: 1), (role: MainBattleTank, count: 2), (role: Infantry, count: 1)])"
	_main.start(1, 3, -1)
	_main._scenario = original
	await process_frame
	var home := _structure("headquarters").position
	await _build("barracks", home + Vector3(9.0, 0.0, 0.0) * CELL)

	var barracks := _structure("barracks")
	_choose(barracks)
	await process_frame
	_check(_panel._projects.size() == 2, "die Kaserne bietet zwei Forschungen an")
	var first: int = _panel._projects.keys()[0]
	var button := _panel._projects[first]
	_check("MOBAST" in button.tooltip_text, "der Hinweis nennt das Gerät der eigenen Nation")
	var before := _simulation.supplies(0)
	await _press(KEY_F)
	_advance(3)
	await process_frame
	var price: int = _panel.project_types[first].cost
	_check(barracks.state.study == first and _simulation.supplies(0) == before - price, "F beginnt die erste und bezahlt sie")
	_check(button.progress > 0.0 and _panel._projects.values()[1].disabled, "ein Balken zeigt den Fortschritt, die zweite muss warten")
	button.pressed.emit()
	_advance(1)
	await process_frame
	_check(barracks.state.study == -1 and _simulation.supplies(0) == before, "ein weiterer Klick bricht ab, der Preis kommt zurück")
	button.pressed.emit()
	_advance(190)
	await process_frame
	_check(_simulation.project_states(0)[first] == "done" and button.lit and button.disabled, "danach ist sie erforscht")

	var tanks := _own("heavy")
	_commander._select(tanks, false)
	await process_frame
	_check(_panel._smoke and not _panel._smoke.disabled, "Panzer haben einen Knopf für die Nebelwand")
	await _press(KEY_N)
	_advance(1)
	await process_frame
	_check(tanks[0].smoked and _simulation.clouds().size() == 6, "N hüllt beide in Rauch")
	_check(_panel._smoke.disabled, "danach laden die Werfer nach")
	_advance(75)
	_check(_simulation.clouds().is_empty() and not tanks[0].smoked, "nach zwölf Sekunden ist der Rauch verzogen")

	var all := _world.vehicles.size()
	var kind := _world.structure_types.find_custom(func(t: Dictionary) -> bool: return t.id == "decoy_tank")
	_commander._select(_own("builds"), false)
	_commander.place(kind)
	await _click_at(home + Vector3(2.0, 0.0, -9.0) * CELL, MOUSE_BUTTON_LEFT)
	_advance(1)
	_check(_world.works.size() == 1, "die Attrappe beginnt als Baustelle")
	for i in 60:
		_advance(5)
		if _world.vehicles.size() > all:
			break
	_check(_world.vehicles.size() == all + 1 and _world.works.is_empty(), "danach steht dort ein Fahrzeug")
	var decoys := _world.vehicles.values().filter(func(v: VehicleView) -> bool: return v.is_decoy)
	_check(decoys.size() == 1 and decoys[0].kind == tanks[0].kind, "sie sieht aus wie der eigene Kampfpanzer")
	_check(decoys[0] not in _commander._mine(), "auswählen lässt sie sich nicht")
	_simulation.viewer = 1
	_world.show_event({type = "destroyed", id = decoys[0].id, position = Vector2.ZERO, is_decoy = true})
	_check(not _world.vehicles.has(decoys[0].id) and is_instance_valid(decoys[0]), "getroffen fällt sie in sich zusammen")
	_simulation.viewer = 0
	await process_frame


## Werkstatt und Lazarett: Anbau, Reichweite, Schweißlicht und genesene Soldaten.
func _test_care() -> void:
	var original: String = _main._scenario
	_main._scenario = original.left(original.find("army:")).replace("supplies: 8000", "supplies: 30000") \
		+ "army: [(role: Engineer, count: 1), (role: MainBattleTank, count: 2), (role: Infantry, count: 2)])"
	_main.start(1, 3, -1)
	_main._scenario = original
	await process_frame
	var home := _structure("headquarters").position
	await _build("supply_centre", home + Vector3(9.0, 0.0, 0.0) * CELL)
	await _build("power_plant", home + Vector3(-8.0, 0.0, -2.0) * CELL)
	await _build("vehicle_factory", home + Vector3(2.0, 0.0, -10.0) * CELL)
	await _build("barracks", home + Vector3(10.0, 0.0, -9.0) * CELL)
	await _build("workshop", home + Vector3(-9.0, 0.0, 6.0) * CELL)
	var barracks := _structure("barracks")
	var workshop := _structure("workshop")
	_check(barracks and barracks.is_complete() and workshop and workshop.is_complete(), "Kaserne und Werkstatt stehen")
	if not barracks or not workshop:
		return

	_choose(barracks)
	await process_frame
	_check(_panel._actions.size() == 6 and _panel._actions[4].cost > 0 and not barracks._annex, "die Kaserne bietet Lazarett und Übungsplatz an")
	_check("Nur ein Ausbau" in _panel._actions[5].hint and "Rang 1" in _panel._actions[5].hint, "der Hinweis sagt, was die Wahl bedeutet")
	var before := _simulation.supplies(0)
	await _press(KEY_G)
	_advance(6)
	await process_frame
	_check(before - _simulation.supplies(0) >= 700 - 400 and barracks.state.annex > 0.0 and barracks.state.annex < 1.0, "G baut es an")
	_check(_panel._actions.size() == 5 and _panel._actions[4].button.disabled and barracks._annex.visible, "es wächst auf dem Dach, der Übungsplatz steht nicht mehr zur Wahl")
	_advance(120)
	await process_frame
	_check(barracks.has_annex() and _panel._actions.size() == 4, "das Lazarett ist fertig")
	_check("Behandelt Trupps" in _panel._details.text, "die Leiste nennt seine Reichweite")
	_choose(workshop)
	await process_frame
	_check("Setzt Fahrzeuge" in _panel._details.text, "die der Werkstatt auch")
	await _test_assembly_line()

	# Erst kämpfen die Trupps und ziehen sich angeschlagen zurück, danach fechten es die Panzer aus.
	var sounds: Sounds = _main.get_node("Sounds")
	sounds._started.erase("weld")
	_commander.camera.look_at_point(workshop.position + Vector3(20.0, 0.0, 16.0), 0.0)
	var is_alive := func(v: Variant) -> bool: return is_instance_valid(v) and _world.vehicles.has(v.id)
	var seen := {}
	var factory := _structure("vehicle_factory")
	for i in 3:
		_simulation.order_produce(0, factory.id, _own("heavy")[0].kind)
	for on_foot: bool in [true, false]:
		var army := _own("armed")
		var group := army.filter(func(v: VehicleView) -> bool: return (v is SquadView) == on_foot)
		_simulation.order_move(0, _commander._ids(group), ENEMY_BASE, true)
		var strength := 0.0
		var quiet := 0
		for i in 3000:
			_advance(1)
			group = group.filter(is_alive)
			var now: float = group.reduce(func(sum: float, v: VehicleView) -> float: return sum + v.health, 0.0)
			quiet = quiet + 1 if is_equal_approx(now, strength) else 0
			strength = now
			if group.any(func(v: VehicleView) -> bool: return v.health < (0.75 if on_foot else 1.0)) and (on_foot or quiet > 60):
				break
		var gate := (barracks if on_foot else workshop).position + Vector3(20.0, 0.0, 16.0)
		_simulation.order_move(0, _commander._ids(group), Vector2(gate.x, gate.z), false)
		for i in 900:
			_advance(1)
			group = group.filter(is_alive)
			if group.any(func(v: VehicleView) -> bool: return v is not SquadView and v.mending > 0.0):
				seen["welded"] = true
			if not on_foot:
				seen["busy"] = seen.get("busy", false) or workshop.is_busy()
				seen["mechanics"] = seen.get("mechanics", false) or not _world.mechanics.is_empty()
			if group.any(func(v: VehicleView) -> bool: return v is SquadView and (v as SquadView)._soldiers.any(func(soldier: SquadView.Soldier) -> bool: return soldier.returning)):
				seen["returning"] = true
			if group.all(func(v: VehicleView) -> bool: return v.health >= 1.0):
				break
		_check(not group.is_empty() and group.all(func(v: VehicleView) -> bool: return v.health >= 1.0),
			"%s erholen sich ganz vom Gefecht" % ("Trupps" if on_foot else "Panzer"))
	_check(seen.has("returning"), "genesene Soldaten laufen vom Lazarett zu ihrem Trupp")
	_check(seen.has("welded"), "die Werkstatt setzt Fahrzeuge instand")
	_check(seen.get("busy", false) and seen.get("mechanics", false), "dabei wird in ihrer Halle gearbeitet, und Monteure laufen los")
	for i in 120:
		_advance(1)
	_check(_world.mechanics.is_empty() and not workshop.is_busy(), "danach gehen sie wieder hinein")
	_test_mechanics(workshop, _own("heavy")[0])
	_check(sounds._started.has("weld"), "dabei hört man es schweißen")


## Monteure finden um die Gebäude herum zu einem Fahrzeug hinter ihrer Halle, arbeiten dort und gehen zurück.
func _test_mechanics(workshop: StructureView, tank: VehicleView) -> void:
	var before := tank.transform
	tank.position = _main._battlefield.level(Vector2(workshop.position.x + 3.0, workshop.position.z - workshop.type.size.y / 2.0 - 7.0), Vector2.ONE)
	tank.mending = 60.0
	var team := Mechanics.new(workshop, tank, _main._battlefield.terrain, _world.skyline)
	_world.add_child(team)
	var is_inside := false
	var arrived := -1
	for i in 900:
		team.advance(1.0 / 30.0)
		for man in team._men:
			if man.task in [Mechanics.Task.WORK, Mechanics.Task.RETURN] and _world.skyline.at(man.place):
				is_inside = true
		if arrived < 0 and team._men.all(func(man: Mechanics.Mechanic) -> bool: return man.posture >= 1.0):
			arrived = i
			tank.mending = 0.0
		if team.is_done():
			break
	_check(arrived > 0 and not is_inside, "Monteure laufen um die Halle herum und knien nach %.0f Sekunden am Panzer" % (arrived / 30.0))
	_check(team.is_done(), "ist er heil, gehen sie zurück in die Halle")
	team.free()
	tank.transform = before


func _test_fog() -> void:
	_main.start(1, 3, -1)
	await process_frame
	var base := _structure("headquarters").position
	_check(_light_at(Vector2(base.x, base.z)) == 255 and _light_at(ENEMY_BASE) == 0,
		"nur die eigene Ecke ist zu sehen")
	var place := _simulation.placement(0, 1, ENEMY_BASE, 0)
	_check(place.problem == "Noch nicht erkundet", "im Unerkundeten lässt sich nicht bauen")

	var scouts := _own("armed").filter(func(v: VehicleView) -> bool: return not v.type.heavy)
	var scout := PackedInt32Array([scouts[0].id])
	_simulation.order_move(0, scout, ENEMY_BASE + Vector2(-72, 4), false)
	_advance(260)
	var enemies := func(v: VehicleView) -> bool: return v.player == 1
	_check(_world.vehicles.values().any(enemies), "ein Späher entdeckt gegnerische Fahrzeuge")
	_check(_enemy_base() and _enemy_base().state.visible, "er entdeckt auch die Basis")
	_simulation.order_move(0, scout, Vector2(base.x, base.z + 24.0), false)
	_advance(260)
	_check(not _world.vehicles.values().any(enemies), "ohne Späher verschwinden die Fahrzeuge")
	_check(_enemy_base() and not _enemy_base().state.visible, "an die Basis erinnert man sich")
	var light := _light_at(ENEMY_BASE)
	_check(light > 0 and light < 255, "erkundetes Gelände bleibt halb dunkel")


## Helligkeit im Nebel von 0 bis 255.
func _light_at(at: Vector2) -> int:
	var cell := Vector2i(at / CELL)
	return _simulation.fog()[cell.y * int(_main.get_node("Battlefield").size.x / CELL) + cell.x]


## Gebäude des Gegners, soweit es dem Spieler bekannt ist.
func _enemy_base() -> StructureView:
	for view: StructureView in _world.structures.values():
		if view.player == 1:
			return view
	return null


func _own(property: String) -> Array[VehicleView]:
	return _commander._filter(_commander._mine(), func(v: VehicleView) -> bool: return v.type[property])


func _structure(id: String) -> StructureView:
	for view: StructureView in _world.structures.values():
		if view.player == 0 and view.type.id == id:
			return view
	return null


## Schwenkt die Kamera zu einem Punkt und klickt darauf.
func _click_at(at: Vector3, button: MouseButton) -> void:
	_commander.camera.look_at_point(Vector3(at.x, 0.0, at.z), 0.0)
	await _click(_commander.camera.camera.unproject_position(at), button)


## Drückt die linke Maustaste an einem Punkt und lässt sie um `way` versetzt los.
func _drag_at(at: Vector3, way: Vector3) -> void:
	_commander.camera.look_at_point(Vector3(at.x, 0.0, at.z), 0.0)
	var view := _commander.camera.camera
	await _drag(view.unproject_position(at), view.unproject_position(at + way))


## Ein Schritt entspricht fünf Ticks, mehr holt die Brücke pro Bild nicht auf.
func _advance(steps: int) -> void:
	for i in steps:
		_main._process(5.0 / 30.0)


func _mouse(at: Vector2, button: MouseButton, pressed: bool, ctrl := false) -> void:
	# Wie bei einer echten Maus kommt sie erst dort an, dann folgt die Taste.
	var way := InputEventMouseMotion.new()
	way.position = at
	way.global_position = at
	root.push_input(way, true)
	var event := InputEventMouseButton.new()
	event.position = at
	event.global_position = at
	event.button_index = button
	event.pressed = pressed
	event.ctrl_pressed = ctrl
	root.push_input(event, true)
	await process_frame


func _click(at: Vector2, button: MouseButton, ctrl := false) -> void:
	await _mouse(at, button, true, ctrl)
	await _mouse(at, button, false, ctrl)


func _drag(from: Vector2, to: Vector2) -> void:
	await _mouse(from, MOUSE_BUTTON_LEFT, true)
	await _mouse(to, MOUSE_BUTTON_LEFT, false)


func _press(key: Key, ctrl := false) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.ctrl_pressed = ctrl
		event.physical_keycode = key
		event.pressed = pressed
		root.push_input(event)
		await process_frame


func _check(ok: bool, what: String) -> void:
	print("%s %s" % ["ok    " if ok else "FEHLER", what])
	_failures += int(not ok)


## Vier Startplätze in den Ecken eines leeren Felds, ohne viel Rechenzeit
func _write_map(title: String) -> String:
	var rows: Array[String] = []
	for y in 96:
		rows.append(".".repeat(96))
	for place: Array in [[12, 12, "1"], [83, 83, "2"], [83, 12, "3"], [12, 83, "4"], [22, 12, "$"], [73, 83, "$"], [73, 12, "$"], [22, 83, "$"]]:
		rows[place[1]] = rows[place[1]].substr(0, place[0]) + place[2] + rows[place[1]].substr(place[0] + 1)
	var path := _folder.path_join("%s.txt" % title)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string("!name Vier Ecken\n!landscape steppe\n!text Zum Testen\n%s\n" % "\n".join(rows))
	return path


## Vier Spieler in Teams: Aufstellung im Menü, Farben, Sicht, Freund und Feind, Geschenke, Ausscheiden.
func _test_skirmish() -> void:
	var map := _write_map("vier")
	var hud: Hud = _main._hud
	var lobby := hud.menu.lobby
	hud.menu.open_page(lobby)
	lobby.list_maps(map)
	await process_frame
	_check(lobby.is_visible_in_tree() and not hud.menu._home.is_visible_in_tree(), "das Gefecht hat eine eigene Seite")
	_check(root.get_visible_rect().encloses(lobby.get_global_rect()), "sie passt auf den Bildschirm")
	_check(lobby.seats.size() == 4 and lobby._table.get_child_count() == 6 * 5, "die Karte bietet vier Plätze")
	lobby._set_teams(func(i: int) -> int: return 1)
	_check(lobby._start.disabled, "ein einziges Team hat keinen Gegner")
	lobby._set_teams(func(i: int) -> int: return i % 2 + 1)
	_check(not lobby._start.disabled, "mit zwei Teams geht es los")
	lobby._split()
	var starts := lobby.seats.map(func(seat: Dictionary) -> int: return seat.start)
	_check(starts == [0, 1, 2, 3], "beide Teams beginnen nebeneinander und einander gegenüber: %s" % [starts])
	lobby.seats[3].who = Lobby.FREE
	lobby._take_start(0, 3)
	_check(lobby.seats[0].start == 3 and lobby.seats[3].start == 0, "wer den Platz eines anderen nimmt, tauscht mit ihm")
	lobby._next_color(0)
	_check(lobby.seats[0].color == 4, "die Farbe wechselt zur nächsten freien")
	for seat in lobby.seats.slice(1):
		seat.who = mini(seat.who, 2)
	lobby._start.pressed.emit()
	await process_frame
	_check(_main._running and _simulation.players().size() == 3, "ein freier Platz bleibt leer")
	_check(Sides.are_allied(0, 2) and not Sides.are_allied(0, 1), "Spieler eins und drei gehören zusammen")
	var bases := _world.structures.values()
	_check(bases.size() >= 2 and bases.all(func(v: StructureView) -> bool: return v.player in [0, 2]), "man sieht, was Verbündete sehen")
	var home: StructureView = bases.filter(func(v: StructureView) -> bool: return v.player == 0)[0]
	_check(home.position.x < 100.0 and home.position.z > 250.0, "die eigene Basis steht auf dem gewählten Platz")
	_check(Sides.color(0) == Sides.COLORS[4] and Sides.color(0) != Sides.color(2), "jeder hat seine Farbe")
	var friend: VehicleView = _world.vehicles.values().filter(func(v: VehicleView) -> bool: return v.player == 2)[0]
	_main._camera.jump_to(Vector2(friend.position.x, friend.position.z))
	_main._camera._process(5.0)
	await process_frame
	_commander._select(_own("builds"), false)
	var spot := _commander._screen_position(friend)
	_check(_commander._target_at(spot) == null, "auf Verbündete schießt niemand")
	_commander.mission = Commander.Mission.ESCORT
	_check(_commander._act_at(spot, false) == Commander.Act.ESCORT, "man kann sie aber begleiten")
	_commander.mission = Commander.Mission.NONE
	await _press(KEY_F10)
	await process_frame
	_check(hud.players.visible and hud.players._rows.get_child_count() == 4, "F10 zeigt, wer mitspielt")
	var before := [_simulation.supplies(0), _simulation.supplies(2)]
	hud.players.donation_requested.emit(2, 500)
	_advance(1)
	_check(_simulation.supplies(0) == before[0] - 500 and _simulation.supplies(2) > before[1] - 5000, "Nachschub lässt sich verschenken")
	_check("übergeben" in hud._notice.text, "eine Meldung bestätigt das")
	await _press(KEY_F10)
	# Noch einmal ohne Fahrzeuge: Wer dann seine Kommandozentrale verkauft, ist besiegt.
	var original: String = _main._scenario
	_main._scenario = original.left(original.find("army:")) + "army: [])"
	lobby._start.pressed.emit()
	_main._scenario = original
	_simulation.order_sell(0, _structure("headquarters").id)
	for i in 100:
		_advance(2)
		if _main._watching or not _main._running:
			break
	_check(_main._watching and _main._running, "wer ausscheidet, schaut seinen Verbündeten zu")
	_check(hud.watch.visible and _commander.player == _main.NOBODY, "er gibt keine Befehle mehr, bekommt aber eine Leiste")
	hud.watch.view_requested.emit(-1)
	_check(_simulation.viewer == -1 and not hud._status.visible, "er darf auch alles sehen")
	_advance(2)
	hud.watch.leave_requested.emit()
	_check(not _main._running and hud.menu.visible, "und kann jederzeit gehen")
	_check(Saves.list().any(func(notes: Dictionary) -> bool: return notes.file == Saves.LAST and notes.is_over), "die Partie bleibt als Aufzeichnung erhalten")

	# Nur Computer: Der Spieler schaut von Anfang an zu.
	lobby.seats[0].who = 0
	lobby._start.pressed.emit()
	_check(_main._watching and _simulation.viewer == -1 and _simulation.fog().count(255) == _simulation.fog().size(), "ohne eigenen Platz sieht man alles")
	_advance(20)
	_check(_simulation.tick() == 100, "die Partie läuft trotzdem")
	hud.watch.leave_requested.emit()
	var again := Lobby.new()
	again.fill(_simulation, lobby._pictures)
	_check(again.seats.size() == 4 and again.seats[0].start == 3 and again._card.map == map, "das Menü merkt sich die Aufstellung")
	# So sah die Datei aus, als es drei Stufen ohne Spielweise gab.
	var memory := ConfigFile.new()
	memory.load(Lobby.file)
	var older: Array = memory.get_value("gefecht", "plaetze")
	for seat: Dictionary in older:
		seat.erase("stance")
		seat.erase("focus")
	older[1].who = 1
	memory.set_value("gefecht", "plaetze", older)
	memory.erase_section_key("gefecht", "stufen")
	memory.save(Lobby.file)
	again.seats.clear()
	again.fill(_simulation, lobby._pictures)
	_check(again.seats[1].who == Lobby.MEDIUM and again.seats[1].stance == -1, "aus einer älteren Aufstellung bleibt „Mittel“ „Mittel“")
	again.free()


## Speichern, Laden, Schnellspeicher und Wiederholung
func _test_saves() -> void:
	var hud: Hud = _main._hud
	_main.match_seed = 3
	_main.start(1, 3, 2)
	_main._keeps = true
	var tank := _own("heavy")[0]
	_simulation.order_move(0, PackedInt32Array([tank.id]), Vector2(200, 150), true)
	_advance(120)
	hud.menu.save_requested.emit("Vor dem Angriff")
	var hash := _simulation.state_hash()
	var tick := _simulation.tick()
	_advance(60)
	await _press(KEY_F8)
	_check(not Saves.read_notes(Saves.QUICK).is_empty(), "F8 speichert schnell")
	_main._save(Saves.QUICK)
	var later := _simulation.state_hash()
	var end := _simulation.tick()
	var saves := Saves.list()
	_check(saves.size() == 2 and saves.any(func(notes: Dictionary) -> bool: return notes.title == "Vor dem Angriff"), "beide Spielstände stehen in der Liste")
	var file: String = saves.filter(func(notes: Dictionary) -> bool: return notes.title == "Vor dem Angriff")[0].file
	hud.menu.load_requested.emit(file)
	_check(_simulation.state_hash() == hash and _simulation.tick() == tick, "ein Spielstand bringt alles zurück")
	_check(_world.vehicles.has(tank.id) and not hud.menu.visible, "und zeigt es sofort")
	while _simulation.tick() < end:
		_simulation.advance(1.0 / 30.0)
	_check(_simulation.state_hash() == later, "danach geht es genauso weiter wie beim ersten Mal")
	_advance(20)
	await _press(KEY_F9)
	_check(_simulation.tick() - end in range(20), "F9 lädt den Schnellspeicher")
	await _press(KEY_ESCAPE)
	hud.menu._open_saves()
	_check(hud.menu.saves_page._rows.get_child_count() == 2 and hud.menu.saves_page._writer.visible, "während der Partie kann man im Menü speichern")
	await _press(KEY_ESCAPE)
	_check(hud.menu._home.visible, "Esc führt eine Seite zurück")
	await _press(KEY_ESCAPE)
	_check(_main._running, "und dann in die Partie")
	hud.menu.replay_requested.emit(Saves.QUICK)
	_check(_simulation.is_replay() and _simulation.tick() == 0 and hud.watch.visible, "die Wiederholung beginnt von vorn")
	hud.watch.speed = 8.0
	for i in 400:
		_main._process(1.0 / 60.0)
		if not _main._running:
			break
	_check(_simulation.state_hash() == later, "sie endet genau dort, wo gespeichert wurde")
	_check(hud.menu.visible, "danach geht es zurück zum Menü")
	var broken := FileAccess.open(Saves.path_of("kaputt"), FileAccess.WRITE)
	broken.store_var({title = "Kaputt"})
	broken.close()
	_check(Saves.list().size() == 2, "beschädigte Dateien fehlen in der Liste")
	_main._next_save = 0
	_main._load(Saves.QUICK)
	_main._next_save = 0
	_advance(1)
	_check(not Saves.read_notes(Saves.AUTO).is_empty(), "zwischendurch wird automatisch gespeichert")
	_main.match_seed = -1
