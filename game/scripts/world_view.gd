# SPDX-License-Identifier: GPL-3.0-or-later
class_name WorldView
extends Node3D
## Zeigt den Zustand der Simulation: legt Fahrzeuge, Gebäude und Lager an, bewegt und entfernt
## sie und spielt die Effekte zu den Ereignissen ab.

const WRECK_SECONDS := 25.0

var effects: Effects
var battlefield: Battlefield
var unit_types: Array[Dictionary] = []
var structure_types: Array[Dictionary] = []

## Alles, was der Spieler sieht, nach Kennung. Fremde Gebäude und Lager bleiben auch im Nebel
## stehen, wie sie zuletzt aussahen.
var vehicles: Dictionary[int, VehicleView] = {}
var structures: Dictionary[int, StructureView] = {}
var depots: Dictionary[int, DepotView] = {}

var _factions: Array[int] = []
var _vehicle_models: Dictionary[int, Dictionary] = {}
## Nach Gebäudetyp und Fraktion.
var _structure_models: Dictionary[Vector2i, Dictionary] = {}


## `factions` ist die Fraktion jedes Spielers.
func reset(factions: Array[int]) -> void:
	_factions = factions
	for child in get_children():
		child.queue_free()
	vehicles.clear()
	structures.clear()
	depots.clear()


## `delta` ist die Zeit seit dem letzten Aufruf, 0 beim Aufstellen.
func sync(simulation: RtsSimulation, delta := 0.0) -> void:
	_sync_vehicles(simulation.unit_ids(), simulation.unit_poses(), delta)
	_sync_structures(simulation.structures())
	_sync_depots(simulation.depots())
	effects.show_shells(simulation.projectiles())


func show_event(event: Dictionary) -> void:
	match event.type:
		"fired":
			# Schütze und Geschoss können im selben Bild schon wieder verschwunden sein.
			var shooter: VehicleView = vehicles.get(event.unit)
			if shooter:
				shooter.recoil()
				effects.muzzle_flash(shooter.muzzle_position(), shooter.muzzle_direction(), shooter.type.heavy)
		"impact":
			var target := "structure" if structures.has(event.hit) else ("unit" if event.hit > 0 else "")
			effects.impact(_on_ground(event.position), target, _is_heavy_weapon(event.weapon))
		"destroyed":
			if vehicles.has(event.id):
				_leave_wreck(vehicles[event.id])
			elif structures.has(event.id):
				_remove_structure(structures[event.id], true)
		"delivered":
			var truck: VehicleView = vehicles.get(event.unit)
			if truck:
				effects.float_text(truck.position + Vector3.UP * 4.0, "+%d" % event.supplies,
					EntityView.TEAM_COLORS[truck.player].lightened(0.4))


func structure_model(kind: int, player: int) -> Dictionary:
	var key := Vector2i(kind, _factions[player])
	if not _structure_models.has(key):
		var type := structure_types[kind]
		_structure_models[key] = StructureFactory.build(type.id, type.size, key.y)
	return _structure_models[key]


## Hat der Spieler ein fertiges Gebäude dieses Typs?
func has_structure(player: int, kind: int) -> bool:
	return structures.values().any(func(view: StructureView) -> bool:
		return view.player == player and view.kind == kind and view.is_complete())


func _sync_vehicles(ids: PackedInt32Array, poses: PackedFloat32Array, delta: float) -> void:
	var gone := vehicles.duplicate()
	@warning_ignore("integer_division")
	for i in ids.size() / 3:
		var id := ids[i * 3]
		if not vehicles.has(id):
			vehicles[id] = _create_vehicle(id, ids[i * 3 + 1], ids[i * 3 + 2])
		var vehicle := vehicles[id]
		var at := i * 6
		vehicle.apply_pose(battlefield.terrain, poses[at], poses[at + 1], poses[at + 2], poses[at + 3], delta)
		vehicle.health = poses[at + 4]
		vehicle.cargo = poses[at + 5]
		vehicle.show_damage()
		if delta > 0.0:
			effects.drive(vehicle, delta)
		gone.erase(id)
	# Zerstörte hat das Ereignis schon entfernt, die übrigen sind im Nebel verschwunden.
	for id: int in gone:
		vehicles[id].queue_free()
		vehicles.erase(id)


func _create_vehicle(id: int, player: int, kind: int) -> VehicleView:
	var vehicle := VehicleView.new()
	vehicle.id = id
	vehicle.player = player
	vehicle.kind = kind
	vehicle.type = unit_types[kind]
	if not _vehicle_models.has(kind):
		_vehicle_models[kind] = VehicleFactory.build(vehicle.type.id, vehicle.type.faction)
	vehicle.setup(_vehicle_models[kind])
	add_child(vehicle)
	return vehicle


func _sync_structures(states: Array[Dictionary]) -> void:
	var gone := structures.duplicate()
	for state in states:
		if not structures.has(state.id):
			var view := StructureView.new()
			view.id = state.id
			view.player = state.player
			view.kind = state.kind
			view.type = structure_types[state.kind]
			view.setup(structure_model(state.kind, state.player))
			view.position = battlefield.level(state.position, state.size)
			add_child(view)
			structures[state.id] = view
			for pipe: Vector3 in structure_model(state.kind, state.player).smoke:
				effects.chimney(view.body(), pipe)
		structures[state.id].apply(state)
		gone.erase(state.id)
	# Zerstörte hat das Ereignis schon entfernt, hier bleiben nur verkaufte übrig und solche, die
	# es schon länger nicht mehr gab.
	for view: StructureView in gone.values():
		if view.state.visible:
			_remove_structure(view, false)
		else:
			structures.erase(view.id)
			view.queue_free()


func _remove_structure(view: StructureView, destroyed: bool) -> void:
	structures.erase(view.id)
	if destroyed:
		effects.collapse(view.position, view.state.size)
	view.collapse(destroyed)


func _sync_depots(states: Array[Dictionary]) -> void:
	var gone := depots.duplicate()
	for state in states:
		if not depots.has(state.id):
			var view := DepotView.new()
			view.id = state.id
			view.setup(state)
			view.position = battlefield.level(state.position, state.size)
			add_child(view)
			depots[state.id] = view
		depots[state.id].apply(state)
		gone.erase(state.id)
	for id: int in gone:
		depots[id].queue_free()
		depots.erase(id)


func _leave_wreck(vehicle: VehicleView) -> void:
	vehicles.erase(vehicle.id)
	# Kampfpanzer verlieren oft durch ihre Munition den Turm, Transporter brennen aus.
	var kind := "vehicle"
	if vehicle.type.heavy and randf() < 0.45:
		kind = "ammo"
	elif vehicle.type.hauls:
		kind = "fuel"
	effects.explosion(vehicle.position, kind)
	vehicle.make_wreck(kind == "ammo")
	effects.burn(vehicle, Vector3(-0.5, 1.4, 0.0), 2.0, WRECK_SECONDS * 0.45, WRECK_SECONDS * 0.5)
	var tween := vehicle.create_tween()
	tween.tween_interval(WRECK_SECONDS)
	tween.tween_property(vehicle, "position:y", vehicle.position.y - 3.5, 4.0)
	tween.tween_callback(vehicle.queue_free)


func _is_heavy_weapon(weapon: int) -> bool:
	return unit_types.any(func(type: Dictionary) -> bool:
		return type.heavy and type.weapon_index == weapon)


func _on_ground(at: Vector2) -> Vector3:
	return battlefield.ground(at.x, at.y)
