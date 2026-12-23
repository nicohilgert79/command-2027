# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## Verbindet Simulation, Darstellung und Bedienung.

const PLAYER := 0
const TEAM_COLORS: Array[Color] = [Color(0.2, 0.55, 1.0), Color(0.95, 0.25, 0.15)]
const WRECK_SECONDS := 25.0

var _simulation := RtsSimulation.new()
var _scenario := FileAccess.get_file_as_string("res://data/skirmish.ron")
var _types: Array[Dictionary] = []
var _models: Dictionary[int, Dictionary] = {}
var _vehicles: Dictionary[int, VehicleView] = {}
var _running := false

@onready var _battlefield: Battlefield = $Battlefield
@onready var _units: Node3D = $Units
@onready var _effects: Effects = $Effects
@onready var _camera: RtsCamera = $CameraRig
@onready var _commander: Commander = $Interface/Commander
@onready var _hud: Hud = $Interface/Hud


func _ready() -> void:
	var error := _simulation.load_rules(
		FileAccess.get_file_as_string("res://data/units.ron"),
		FileAccess.get_file_as_string("res://data/weapons.ron"),
		FileAccess.get_file_as_string("res://data/damage.ron")
	)
	if error:
		_hud.show_menu(error)
		return
	_types = _simulation.unit_types()

	_commander.camera = _camera
	_commander.vehicles = _vehicles
	_commander.player = PLAYER
	_commander.move_ordered.connect(_on_move_ordered)
	_commander.attack_ordered.connect(_on_attack_ordered)
	_commander.stop_ordered.connect(func() -> void: _simulation.order_stop(PLAYER, _selected_ids()))
	_commander.selection_changed.connect(_update_selection)
	_hud.set_factions(_simulation.faction_names())
	_hud.start_requested.connect(start)
	# Als Hintergrund für das Menü schon einmal eine Partie aufstellen
	start(1, 3)
	_set_running(false)
	_hud.show_menu("Wähle zwei Fraktionen und beginne das Gefecht.")


func start(own_faction: int, enemy_faction: int) -> void:
	var map := FileAccess.get_file_as_string("res://data/maps/%s.txt" % _simulation.map_name(_scenario))
	var error := _simulation.start(_scenario, map, [own_faction, enemy_faction])
	if error:
		_hud.show_menu(error)
		return
	for child in _units.get_children():
		child.queue_free()
	_vehicles.clear()
	_commander.reset()
	_battlefield.build(map)
	_sync_units()

	var centre := Vector3.ZERO
	var own := _vehicles.values().filter(func(v: VehicleView) -> bool: return v.player == PLAYER)
	for vehicle: VehicleView in own:
		centre += vehicle.position / own.size()
	_camera.bounds = Rect2(Vector2.ZERO, _battlefield.size)
	# Blick vom eigenen Startpunkt schräg in Richtung Kartenmitte
	_camera.look_at_point(centre, 0.0)
	_update_selection()
	_set_running(true)


func _process(delta: float) -> void:
	if not _running:
		return
	_simulation.advance(delta)
	# Zuerst die Ereignisse: Wer zerstört wurde, fehlt danach in den Einheiten.
	for event: Dictionary in _simulation.take_events():
		_show_event(event)
	_sync_units()
	_effects.show_shells(_simulation.projectiles())

	var winner := _simulation.winner()
	if winner >= 0:
		_set_running(false)
		_hud.show_menu("Sieg! Das Gefecht ist gewonnen." if winner == PLAYER else "Niederlage. Alle Einheiten verloren.")


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("menu") and not _vehicles.is_empty() and _simulation.winner() < 0:
		_set_running(not _running)
		if not _running:
			_hud.show_menu("Pause. Esc setzt das Gefecht fort.")


func _set_running(value: bool) -> void:
	_running = value
	_camera.enabled = value
	_commander.enabled = value
	if value:
		_hud.hide_menu()


func _sync_units() -> void:
	var ids := _simulation.unit_ids()
	var poses := _simulation.unit_poses()
	@warning_ignore("integer_division")
	for i in ids.size() / 3:
		var id := ids[i * 3]
		if not _vehicles.has(id):
			_vehicles[id] = _create_vehicle(id, ids[i * 3 + 1], ids[i * 3 + 2])
		var vehicle := _vehicles[id]
		var at := Vector3(poses[i * 5], 0.0, poses[i * 5 + 1])
		vehicle.apply_pose(at, poses[i * 5 + 2], poses[i * 5 + 3])
		vehicle.health = poses[i * 5 + 4]


func _create_vehicle(id: int, player: int, kind: int) -> VehicleView:
	var type := _types[kind]
	if not _models.has(kind):
		_models[kind] = VehicleFactory.build(type.id, type.faction)
	var vehicle := VehicleView.new()
	vehicle.id = id
	vehicle.player = player
	vehicle.kind = kind
	vehicle.setup(_models[kind], type.radius, TEAM_COLORS[player])
	_units.add_child(vehicle)
	return vehicle


func _show_event(event: Dictionary) -> void:
	match event.type:
		"fired":
			# Schütze und Geschoss können im selben Bild schon wieder verschwunden sein.
			var shooter: VehicleView = _vehicles.get(event.unit)
			if shooter:
				shooter.recoil()
				_effects.muzzle_flash(shooter.muzzle_position(), _is_heavy(shooter.kind))
		"impact":
			var at := Vector3(event.position.x, 0.0, event.position.y)
			_effects.impact(at, event.hit, event.weapon in _heavy_weapons())
		"destroyed":
			var victim: VehicleView = _vehicles.get(event.unit)
			if victim:
				_vehicles.erase(event.unit)
				_leave_wreck(victim)
				if victim.selected:
					_update_selection()


func _leave_wreck(vehicle: VehicleView) -> void:
	_effects.explosion(vehicle.position)
	vehicle.make_wreck()
	_effects.add_smoke(vehicle)
	var tween := vehicle.create_tween()
	tween.tween_interval(WRECK_SECONDS)
	tween.tween_property(vehicle, "position:y", -3.5, 4.0)
	tween.tween_callback(vehicle.queue_free)


func _is_heavy(kind: int) -> bool:
	return _types[kind].role == "Kampfpanzer"


func _heavy_weapons() -> Array[int]:
	var result: Array[int] = []
	for type in _types:
		if type.role == "Kampfpanzer":
			result.append(type.weapon_index)
	return result


func _selected_ids() -> PackedInt32Array:
	var ids := PackedInt32Array()
	for vehicle in _commander.selection():
		ids.append(vehicle.id)
	return ids


func _update_selection() -> void:
	var counts: Dictionary[int, int] = {}
	for vehicle in _commander.selection():
		counts[vehicle.kind] = counts.get(vehicle.kind, 0) + 1
	_hud.show_selection(_types, counts)


func _on_move_ordered(to: Vector3, attack: bool) -> void:
	_simulation.order_move(PLAYER, _selected_ids(), Vector2(to.x, to.z), attack)


func _on_attack_ordered(target: VehicleView) -> void:
	_simulation.order_attack(PLAYER, _selected_ids(), target.id)
