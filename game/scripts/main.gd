# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## Verbindet Simulation, Darstellung und Bedienung.

const PLAYER := 0
## Ticks, bis die Warnung vor einem Angriff wiederholt wird.
const ALARM_PAUSE := 20 * 30

## Startwert für den Zufall und die Spielweise des Gegners, bei -1 jedes Mal ein anderer.
var match_seed := -1

var _simulation := RtsSimulation.new()
var _scenario := FileAccess.get_file_as_string("res://data/skirmish.ron")
var _running := false
var _next_alarm := 0
var _power_short := false

@onready var _battlefield: Battlefield = $Battlefield
@onready var _world: WorldView = $World
@onready var _fog: Fog = $Fog
@onready var _camera: RtsCamera = $CameraRig
@onready var _commander: Commander = $Interface/Commander
@onready var _hud: Hud = $Interface/Hud


func _ready() -> void:
	var error := _simulation.load_rules(
		FileAccess.get_file_as_string("res://data/units.ron"),
		FileAccess.get_file_as_string("res://data/weapons.ron"),
		FileAccess.get_file_as_string("res://data/damage.ron"),
		FileAccess.get_file_as_string("res://data/structures.ron")
	)
	if error:
		_hud.show_menu(error)
		return
	_world.effects = $Effects
	_world.battlefield = _battlefield
	_world.effects.battlefield = _battlefield
	_world.effects.camera = _camera
	_world.unit_types = _simulation.unit_types()
	_world.structure_types = _simulation.structure_types()
	_world.weapon_types = _simulation.weapon_types()

	_commander.camera = _camera
	_commander.world = _world
	_commander.simulation = _simulation
	_commander.ghost = $BuildGhost
	_commander.player = PLAYER
	_hud.minimap.camera = _camera
	_hud.minimap.world = _world
	_hud.minimap.order_requested.connect(_commander.order_to)
	_connect_panel()
	_hud.set_choices(_simulation.faction_names(), _simulation.difficulty_names())
	_hud.start_requested.connect(start)
	# Als Hintergrund für das Menü schon einmal eine Partie aufstellen
	start(1, 3, 1)
	_set_running(false)
	_hud.show_menu("Baue eine Basis, sichere dir Nachschub und zerstöre alles, was dem Gegner gehört. Er beginnt in der Ecke gegenüber.")


func _connect_panel() -> void:
	var panel := _hud.panel
	panel.unit_types = _world.unit_types
	panel.structure_types = _world.structure_types
	panel.build_requested.connect(_commander.place)
	panel.produce_requested.connect(func(kind: int) -> void:
		_simulation.order_produce(PLAYER, _commander.selected_structure().id, kind))
	panel.cancel_requested.connect(func(index: int) -> void:
		_simulation.order_cancel(PLAYER, _commander.selected_structure().id, index))
	panel.sell_requested.connect(func() -> void:
		_simulation.order_sell(PLAYER, _commander.selected_structure().id))


## `difficulty` zählt wie `RtsSimulation.difficulty_names`, bei -1 bleibt der Gegner untätig.
func start(own_faction: int, enemy_faction: int, difficulty: int) -> void:
	_simulation.viewer = PLAYER
	var map := FileAccess.get_file_as_string("res://data/maps/%s.txt" % _simulation.map_name(_scenario))
	var error := _simulation.start(_scenario, map, [own_faction, enemy_faction], difficulty, match_seed if match_seed >= 0 else randi())
	if error:
		_hud.show_menu(error)
		return
	_world.reset([own_faction, enemy_faction])
	_world.prepare_models()
	_commander.reset()
	_next_alarm = 0
	_battlefield.build(map)
	_world.effects.reset()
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
	for event: Dictionary in _simulation.take_events():
		_world.show_event(event)
		match event.type:
			"completed":
				_announce(event.structure)
			"impact":
				_warn(event.hit)
	_world.sync(_simulation, delta)
	_world.effects.advance(delta)
	_fog.show_light(_simulation.fog())
	_update_interface()

	var winner := _simulation.winner()
	if winner >= 0:
		_set_running(false)
		_reveal()
		_hud.show_menu("Sieg! Der Gegner hat nichts mehr." if winner == PLAYER else "Niederlage. Du hast alles verloren.")


## Am Ende lichtet sich der Nebel, und man sieht, was der Gegner hatte.
func _reveal() -> void:
	_simulation.viewer = -1
	_world.sync(_simulation)
	_fog.show_light(_simulation.fog())


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("show_alarm") and _running and _hud.minimap.last_alarm() != null:
		var at: Vector2 = _hud.minimap.last_alarm()
		_camera.position = Vector3(at.x, 0.0, at.y)
	if event.is_action_pressed("menu") and not _world.structure_types.is_empty() and _simulation.winner() < 0:
		_set_running(not _running)
		if not _running:
			_hud.show_menu("Pause. Esc setzt das Gefecht fort.")


func _set_running(value: bool) -> void:
	_running = value
	_camera.enabled = value
	_commander.enabled = value
	if value:
		_hud.hide_menu()
	else:
		_hud.panel.hide()


func _update_interface() -> void:
	var supplies := _simulation.supplies(PLAYER)
	_hud.show_supplies(supplies)
	var power := _simulation.power(PLAYER)
	_hud.show_power(power)
	if power.x < power.y and not _power_short:
		_hud.notify("Strommangel! Deine Werke arbeiten langsamer, Flugabwehrstellungen schweigen.")
	_power_short = power.x < power.y
	_hud.panel.show_selection(_commander.selection(), _commander.selected_structure())
	_hud.panel.update_actions(supplies, func(kind: int) -> bool: return _world.has_structure(PLAYER, kind))


func _announce(id: int) -> void:
	var structure: StructureView = _world.structures.get(id)
	if structure and structure.player == PLAYER:
		_hud.notify("%s fertiggestellt" % structure.type.name)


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
	if target:
		_hud.notify(text)
		_hud.minimap.alarm(Vector2(target.position.x, target.position.z))
		_next_alarm = _simulation.tick() + ALARM_PAUSE
