# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## Verbindet Simulation, Darstellung und Bedienung.

const PLAYER := 0
## Ticks, bis die Warnung vor einem Angriff wiederholt wird.
const ALARM_PAUSE := 20 * 30
## So viele Ticks gilt ein Plan für eine Pipeline, danach wird neu gerechnet.
const PLAN_INTERVAL := 15

const RULE_FILES: Array[String] = ["units", "weapons", "damage", "structures", "upgrades", "terrain", "ranks", "landmarks", "houses"]

## Startwert für den Zufall und die Spielweise des Gegners, bei -1 jedes Mal ein anderer.
var match_seed := -1

var _simulation := RtsSimulation.new()
var _scenario := FileAccess.get_file_as_string("res://data/skirmish.ron")
var _running := false
var _next_alarm := 0
var _power_short := false
var _settings := Settings.new()
## Fraktion jedes Spielers der laufenden Partie
var _factions: Array[int] = []
## Karte der nächsten Partie, eine aus `Landscapes.MAPS`.
var map := Landscapes.MAPS[0]

## Zuletzt mit Tab gewählter Arbeiter.
var _last_idle := -1
## Plan für die Pipeline des Förderturms `_plan_for` und wann er entstand.
var _plan := {}
var _plan_for := -1
var _plan_tick := 0
## Das Feldhandbuch hat die Partie angehalten und setzt sie beim Schließen fort.
var _reading := false

@onready var _sounds: Sounds = $Sounds
@onready var _battlefield: Battlefield = $Battlefield
@onready var _world: WorldView = $World
@onready var _fog: Fog = $Fog
@onready var _camera: RtsCamera = $CameraRig
@onready var _commander: Commander = $Interface/Commander
@onready var _hud: Hud = $Interface/Hud
@onready var _portraits: Portraits = $Portraits


func _ready() -> void:
	var files := {}
	for file in RULE_FILES:
		files[file] = FileAccess.get_file_as_string("res://data/%s.ron" % file)
	var error := _simulation.load_rules(files)
	if error:
		_hud.show_menu(error)
		return
	_world.effects = $Effects
	_world.battlefield = _battlefield
	_world.effects.battlefield = _battlefield
	_world.effects.camera = _camera
	_world.effects.sounds = _sounds
	_sounds.camera = _camera
	_sounds.world = _world
	_commander.acted.connect(_sounds.signal_with)
	_world.unit_types = _simulation.unit_types()
	_world.structure_types = _simulation.structure_types()
	_world.weapon_types = _simulation.weapon_types()
	_world.landmark_types = _simulation.landmark_types()
	_world.house_types = _simulation.house_types()

	_commander.camera = _camera
	_commander.world = _world
	_commander.simulation = _simulation
	_commander.ghost = $BuildGhost
	_commander.player = PLAYER
	_hud.minimap.camera = _camera
	_hud.minimap.world = _world
	_hud.minimap.order_requested.connect(_commander.order_to)
	_connect_panel()
	_hud.start_requested.connect(func(own: int, enemy: int, difficulty: int, wanted: String) -> void:
		map = wanted
		start(own, enemy, difficulty))
	_hud.pause_requested.connect(_toggle_pause)
	_hud.idle_requested.connect(_next_idle)
	_hud.results_closed.connect(_hud.show_menu.bind("Bereit für das nächste Gefecht?"))
	_hud.jump_requested.connect(_jump)
	_hud.strike_requested.connect(_commander.aim)
	_hud.handbook_requested.connect(_open_handbook)
	_hud.handbook.closed.connect(_close_handbook)
	_hud.set_settings(_settings)
	_hud.settings_changed.connect(_apply_settings)
	_apply_settings()
	# Als Hintergrund für das Menü schon einmal eine Partie aufstellen
	start(1, 3, 1)
	_set_running(false)
	_hud.set_choices(_simulation.faction_names(), _faction_pictures(), _simulation.difficulty_names())
	_hud.show_menu("Baue eine Basis, sichere dir Nachschub und zerstöre alles, was dem Gegner gehört.")


func _connect_panel() -> void:
	var panel := _hud.panel
	panel.unit_types = _world.unit_types
	panel.structure_types = _world.structure_types
	panel.ranks = _simulation.ranks()
	_hud.handbook.simulation = _simulation
	_hud.handbook.unit_types = _world.unit_types
	_hud.handbook.structure_types = _world.structure_types
	_hud.handbook.landmark_types = _world.landmark_types
	_hud.handbook.portraits = _portraits
	panel.portraits = _portraits
	panel.crews = _world.crews
	_portraits.world = _world
	_hud.development.paths = _simulation.paths()
	_hud.development.upgrades = _simulation.upgrade_types()
	_hud.development.weapon_types = _world.weapon_types
	_hud.development.portraits = _portraits
	_hud.development.research_requested.connect(func(upgrade: int) -> void: _simulation.order_research(PLAYER, upgrade))
	panel.mission_requested.connect(_commander.prepare)
	panel.retreat_requested.connect(_commander.retreat)
	panel.stop_requested.connect(_commander.stop)
	panel.unload_requested.connect(_commander.unload)
	panel.habit_requested.connect(_commander.set_habit)
	panel.narrow_requested.connect(_commander.narrow)
	panel.build_requested.connect(_commander.place)
	panel.produce_requested.connect(func(kind: int) -> void:
		_simulation.order_produce(PLAYER, _commander.selected_structure().id, kind))
	panel.cancel_requested.connect(func(index: int) -> void:
		_simulation.order_cancel(PLAYER, _commander.selected_structure().id, index))
	panel.pipeline_requested.connect(func() -> void:
		_simulation.order_pipeline(PLAYER, _commander.selected_structure().id)
		_plan_tick = -PLAN_INTERVAL)
	panel.extend_requested.connect(func(annex: int) -> void:
		_simulation.order_extend(PLAYER, _commander.selected_structure().id, annex))
	panel.development_requested.connect(_hud.toggle_development)
	panel.sell_requested.connect(func() -> void:
		_simulation.order_sell(PLAYER, _commander.selected_structure().id))


## Je Fraktion ein Bild ihres Kampfpanzers.
func _faction_pictures() -> Array[Texture2D]:
	var pictures: Array[Texture2D] = []
	for faction in _simulation.faction_names().size():
		for kind in _world.unit_types.size():
			var type := _world.unit_types[kind]
			if type.faction == faction and type.category == "main_battle_tank" and type.unlocked_by < 0:
				pictures.append(_portraits.unit(kind))
	return pictures


func _apply_settings() -> void:
	_settings.apply(get_window(), ($Environment as WorldEnvironment).environment, $Sun, _battlefield, _camera)
	_hold_mouse()


## Im Vollbild verlässt die Maus während des Gefechts den Bildschirm nicht. Sonst rutschte sie am
## Rand auf einen zweiten Monitor, und die Kamera bliebe stehen.
func _hold_mouse() -> void:
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CONFINED if _running and _settings.fullscreen else Input.MOUSE_MODE_VISIBLE


## `difficulty` zählt wie `RtsSimulation.difficulty_names`, bei -1 bleibt der Gegner untätig.
func start(own_faction: int, enemy_faction: int, difficulty: int) -> void:
	_simulation.viewer = PLAYER
	var cells := Landscapes.read(map)
	var error := _simulation.start(_scenario, cells, [own_faction, enemy_faction], difficulty, match_seed if match_seed >= 0 else randi())
	if error:
		_hud.show_menu(error)
		return
	_factions = [own_faction, enemy_faction]
	_world.reset(_factions)
	_world.prepare_models()
	_commander.reset()
	_hud.reset(own_faction)
	_next_alarm = 0
	_battlefield.build(cells)
	Landscapes.light(_battlefield.look, ($Environment as WorldEnvironment).environment, $Sun)
	_world.effects.reset()
	_sounds.reset(Landscapes.about(cells).landscape)
	_camera.terrain = _battlefield.terrain
	_fog.reset(_battlefield.size, _simulation.fog())
	_hud.minimap.reset(_battlefield.overview, _battlefield.size, _fog.light_map)
	_world.sync(_simulation)

	_camera.bounds = Rect2(Vector2.ZERO, _battlefield.size)
	for structure: StructureView in _world.structures.values():
		if structure.player == PLAYER:
			# Etwas unterhalb der Mitte, dort stehen die Fahrzeuge vor dem Tor
			_camera.look_at_point(structure.position + Vector3(0.0, 0.0, 14.0), 0.0)
	_set_running(true)
	_update_interface()


func _process(delta: float) -> void:
	if not _running:
		if _simulation.winner() >= 0:
			_world.effects.advance(delta)
		return
	_simulation.advance(delta)
	# Zuerst die Ereignisse: Was zerstört wurde, fehlt danach im Zustand.
	var produced: Array[int] = []
	for event: Dictionary in _simulation.take_events():
		match event.type:
			"completed":
				_announce(event.structure)
			"extended":
				_announce(event.structure, true)
			"impact":
				_warn(event.hit)
				if _world.missile_model(event.weapon):
					_commander.landed(event.position)
			"destroyed":
				_mourn(event.id)
			"produced":
				produced.append(event.unit)
			"promoted":
				_promote(event)
			"researched":
				_celebrate(event.upgrade)
			"strike":
				_announce_strike(event)
			"jammed":
				_report_jamming(event)
			"delivered":
				var source := _world.deliverer(event.by)
				if source and source.player == PLAYER:
					_hud.add_income(event.supplies, _seconds())
			"occupied":
				_report_landmark(event)
			"pipeline":
				_report_pipeline(event)
		_world.show_event(event)
	_world.sync(_simulation, delta)
	for id in produced:
		if _world.vehicles.has(id):
			_sounds.signal_with("done")
			_report(preload("res://assets/icons/done.svg"), "%s bereit", _world.vehicles[id])
	_world.effects.advance(delta)
	_fog.show_light(_simulation.fog())
	_update_interface()

	var winner := _simulation.winner()
	if winner >= 0:
		_set_running(false)
		_reveal()
		_show_results(winner == PLAYER)


func _show_results(won: bool) -> void:
	var names := PackedStringArray()
	var records: Array[Dictionary] = []
	var histories: Array[PackedFloat32Array] = []
	for player in 2:
		names.append(_simulation.faction_names()[_factions[player]])
		records.append(_simulation.record(player))
		histories.append(_simulation.history(player))
	if names[0] == names[1]:
		names[1] += " (Gegner)"
	var best := ""
	var own := records[PLAYER]
	if own.best_kind >= 0:
		best = "Erfolgreichste Einheit: %s, zerstörte Gegner im Wert von %s Nachschub" % [_world.unit_types[own.best_kind].name, Hud.format_number(own.best_worth)]
	_sounds.signal_with("victory" if won else "defeat")
	_hud.results.show_results(won, _seconds(), names, records, histories, best)


func _promote(event: Dictionary) -> void:
	if _world.vehicles.has(event.unit):
		var rank: Dictionary = _hud.panel.ranks[event.rank - 1]
		_report(UpgradeCard.STAR, "%%s: %s" % rank.name, _world.vehicles[event.unit])
		_sounds.signal_with("promoted")


## Am Ende lichtet sich der Nebel, und man sieht, was der Gegner hatte.
func _reveal() -> void:
	_simulation.viewer = -1
	_world.sync(_simulation)
	_fog.show_light(_simulation.fog())


## Noch vor der Oberfläche, sonst drückte Alt+Enter im Menü auch den ausgewählten Knopf.
func _input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_fullscreen", false, true):
		_hud.toggle_fullscreen()
		get_viewport().set_input_as_handled()


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("handbook"):
		if _hud.handbook.visible:
			_hud.handbook.close()
		else:
			_open_handbook()
	if _hud.handbook.visible:
		if event.is_action_pressed("menu"):
			_hud.handbook.close()
		return
	if event.is_action_pressed("show_alarm") and _running and _hud.minimap.last_alarm() != null:
		_jump(_hud.minimap.last_alarm())
	if event.is_action_pressed("next_idle") and _running:
		_next_idle()
		get_viewport().set_input_as_handled()
	if event.is_action_pressed("development") and _running:
		_hud.toggle_development()
	if event.is_action_pressed("menu"):
		if _running and _hud.development.visible:
			_hud.development.hide()
		else:
			_toggle_pause()


func _toggle_pause() -> void:
	if not _world.structure_types.is_empty() and _simulation.winner() < 0:
		_set_running(not _running)
		if not _running:
			_hud.show_menu("Pause. Esc setzt das Gefecht fort.", true)


## Schlägt nach, was ausgewählt ist, und hält so lange das Gefecht an.
func _open_handbook() -> void:
	if _world.structure_types.is_empty():
		return
	var units := _commander.selection()
	var structure := _commander.selected_structure()
	_reading = _running
	if _running:
		_set_running(false)
	if structure:
		_hud.handbook.open_structure(structure.kind, _factions[PLAYER], _factions[1])
	elif units:
		_hud.handbook.open_unit(units[0].kind, _factions[1])
	else:
		_hud.handbook.open(_factions[PLAYER], _factions[1])


func _close_handbook() -> void:
	if _reading:
		_reading = false
		_set_running(true)


func _jump(at: Vector2) -> void:
	_camera.jump_to(at)


## Wählt reihum Pioniere und Transporter aus, die nichts zu tun haben.
func _next_idle() -> void:
	var ids := Array(_simulation.idle_workers(PLAYER)).filter(func(id: int) -> bool: return _world.vehicles.has(id))
	if ids.is_empty():
		return
	var later := ids.filter(func(id: int) -> bool: return id > _last_idle)
	_last_idle = later[0] if later else ids[0]
	var worker := _world.vehicles[_last_idle]
	_commander.pick(worker)
	_jump(Vector2(worker.position.x, worker.position.z))


func _seconds() -> int:
	@warning_ignore("integer_division")
	return _simulation.tick() / 30


func _set_running(value: bool) -> void:
	_running = value
	_sounds.running = value
	_camera.enabled = value
	_hold_mouse()
	_commander.enabled = value
	if value:
		_hud.hide_menu()
	else:
		_hud.panel.hide()
		_hud.development.hide()


func _update_interface() -> void:
	_camera.covered = maxf(_hud.panel.size.y if _hud.panel.visible else 0.0, _hud.minimap.size.y) + 16.0
	var supplies := _simulation.supplies(PLAYER)
	_hud.show_supplies(supplies)
	_hud.show_time(_seconds())
	_hud.show_units(_commander.unit_count(), _simulation.idle_workers(PLAYER).size())
	var power := _simulation.power(PLAYER)
	_hud.show_power(power)
	var is_powered := _simulation.is_powered(PLAYER)
	if power.x < power.y and not _power_short:
		_hud.notify("Strommangel! Deine Werke arbeiten langsamer, %s." % ("Stellungen und Werkstätten laufen mit Notstrom" if is_powered else "Flugabwehr und Werkstätten ruhen"))
		_sounds.signal_with("lost")
	_power_short = power.x < power.y
	_hud.panel.power_short = _power_short
	_hud.panel.backed_up = is_powered
	_world.show_blackout(PLAYER, not is_powered)
	_hud.show_development(_simulation.points(PLAYER), _simulation.upgrade_states(PLAYER))
	_hud.show_strikes(_simulation.strikes(PLAYER), _world.weapon_types, _commander.aiming)
	var structure := _commander.selected_structure()
	_hud.panel.mission = _commander.mission
	_hud.panel.show_selection(_commander.selection(), structure, _pipeline_plan(structure), _commander.selected_house())
	_show_ground()
	_hud.panel.update_actions(supplies, func(kind: int) -> bool: return _world.has_structure(PLAYER, kind))


## Was es kostet, den gewählten Förderturm anzuschließen. Die Suche nach dem Weg lohnt nicht in jedem
## Bild.
func _pipeline_plan(structure: StructureView) -> Dictionary:
	if not structure or not structure.type.income or not structure.is_complete():
		_plan = {}
		return _plan
	if _plan.is_empty() or _plan_for != structure.id or _simulation.tick() - _plan_tick >= PLAN_INTERVAL:
		_plan = _simulation.pipeline_plan(PLAYER, structure.id)
		_plan_for = structure.id
		_plan_tick = _simulation.tick()
	return _plan


func _report_pipeline(event: Dictionary) -> void:
	var well: StructureView = _world.structures.get(event.structure)
	if not well:
		return
	var at := Vector2(well.position.x, well.position.z)
	if event.connected:
		_hud.report(preload("res://assets/icons/done.svg"), "Pipeline in Betrieb", at)
		_sounds.signal_with("done")
	else:
		_hud.report(preload("res://assets/icons/alert.svg"), "Pipeline unterbrochen", at, Hud.BAD)
		_sounds.signal_with("lost")


func _report_landmark(event: Dictionary) -> void:
	var landmark: LandmarkView = _world.landmarks.get(event.landmark)
	if not landmark:
		return
	var at := Vector2(landmark.position.x, landmark.position.z)
	if event.player == PLAYER:
		_hud.report(preload("res://assets/icons/done.svg"), "%s besetzt" % landmark.type.name, at)
		_sounds.signal_with("done")
	elif event.previous == PLAYER:
		_hud.report(preload("res://assets/icons/lost.svg"), "%s verloren" % landmark.type.name, at, Hud.BAD)
		_sounds.signal_with("lost")
	else:
		_hud.report(preload("res://assets/icons/alert.svg"), "Der Gegner hat etwas besetzt: %s" % landmark.type.name, at, Hud.BAD)


func _show_ground() -> void:
	var at := _commander.pointed_at()
	var kind := _commander.grounded_kind()
	# Wer nur Fluggeräte führt, muss auf den Boden nicht achten.
	if at == Vector2.INF or kind < 0 and not _commander.selection().is_empty():
		_hud.show_ground({}, "")
	else:
		_hud.show_ground(_simulation.ground_at(at, kind), _world.unit_types[kind].name if kind >= 0 else "")


func _celebrate(index: int) -> void:
	var upgrade := _hud.development.upgrades[index]
	_hud.notify("Entwickelt: %s" % upgrade.name)
	_sounds.signal_with("promoted")
	for structure: StructureView in _world.structures.values():
		if structure.player == PLAYER:
			_hud.report(UpgradeCard.STAR, "%s entwickelt" % upgrade.name, Vector2(structure.position.x, structure.position.z), UpgradeCard.GOLD)
			return


## Vor Schlägen werden beide Seiten gewarnt.
func _announce_strike(event: Dictionary) -> void:
	var weapon := _world.weapon_types[event.weapon]
	var own: bool = event.player == PLAYER
	_commander.warn(event.position, event.weapon, own)
	if own:
		_hud.report(preload("res://assets/icons/attack.svg"), "%s unterwegs" % weapon.name, event.position)
	else:
		_hud.notify("Achtung, Beschuss: %s!" % weapon.name)
		_sounds.signal_with("siren")
		_hud.minimap.alarm(event.position)
		_hud.report(preload("res://assets/icons/alert.svg"), "Beschuss: %s" % weapon.name, event.position, Hud.BAD)


func _report_jamming(event: Dictionary) -> void:
	var own: bool = event.player == PLAYER
	_hud.report(preload("res://assets/icons/jammed.svg"), "Dein Drohnenschlag ist gestört" if own else "Drohne abgelenkt", event.position, Hud.BAD if own else Hud.GOOD)


## Meldet ein fertiges Gebäude oder seinen Ausbau.
func _announce(id: int, is_annex := false) -> void:
	var structure: StructureView = _world.structures.get(id)
	if structure and structure.player == PLAYER:
		var title: String = structure.planned_annex().name if is_annex else structure.type.name
		_hud.report(preload("res://assets/icons/done.svg"), "%s fertiggestellt" % title, Vector2(structure.position.x, structure.position.z))
		_sounds.signal_with("done")


## Meldet den Verlust eigener Einheiten und Gebäude.
func _mourn(id: int) -> void:
	var lost: EntityView = _world.vehicles.get(id)
	if not lost:
		lost = _world.structures.get(id)
	if lost and lost.player == PLAYER:
		_report(preload("res://assets/icons/lost.svg"), "%s verloren", lost, Hud.BAD)
		_sounds.signal_with("lost")


func _report(symbol: Texture2D, text: String, view: EntityView, color := Hud.GOOD) -> void:
	_hud.report(symbol, text % view.type.name, Vector2(view.position.x, view.position.z), color)


## Meldet Treffer auf eigene Gebäude und Transporter, die man vielleicht gerade nicht im Blick hat.
func _warn(hit: int) -> void:
	if _simulation.tick() < _next_alarm:
		return
	var text := ""
	var target: EntityView = null
	if _world.structures.has(hit) and _world.structures[hit].player == PLAYER:
		target = _world.structures[hit]
		text = "Deine Basis wird angegriffen!"
	elif _world.vehicles.has(hit) and _world.vehicles[hit].player == PLAYER and _world.vehicles[hit].type.hauls:
		target = _world.vehicles[hit]
		text = "Deine Transporter werden angegriffen!"
	elif _world.vehicles.has(hit) and _world.vehicles[hit].player == PLAYER and _world.vehicles[hit] is TransportView:
		target = _world.vehicles[hit]
		text = "Dein Transportflugzeug wird beschossen!"
	elif _world.pipes.has(hit) and _world.pipes[hit].player == PLAYER:
		target = _world.pipes[hit]
		text = "Deine Pipeline wird angegriffen!"
	if target:
		_hud.notify(text)
		_sounds.signal_with("alarm")
		_hud.minimap.alarm(Vector2(target.position.x, target.position.z))
		_next_alarm = _simulation.tick() + ALARM_PAUSE
