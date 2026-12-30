# SPDX-License-Identifier: GPL-3.0-or-later
class_name WorldView
extends Node3D
## Zeigt den Zustand der Simulation: legt Fahrzeuge, Gebäude und Lager an, bewegt und entfernt
## sie und spielt die Effekte zu den Ereignissen ab.

## Irgendwo ist Wald gerodet worden.
signal woods_changed

var effects: Effects
var battlefield: Battlefield
var unit_types: Array[Dictionary] = []
var structure_types: Array[Dictionary] = []
var landmark_types: Array[Dictionary] = []
var house_types: Array[Dictionary] = []
var weapon_types: Array[Dictionary] = []

## Alles, was der Spieler sieht, nach Kennung. Fremde Gebäude und Lager bleiben auch im Nebel
## stehen, wie sie zuletzt aussahen.
var vehicles: Dictionary[int, VehicleView] = {}
var structures: Dictionary[int, StructureView] = {}
var depots: Dictionary[int, DepotView] = {}
## Zivile Gebäude
var landmarks: Dictionary[int, LandmarkView] = {}
## Häuser der Ortschaften
var houses: Dictionary[int, House] = {}
## Güterzüge nach der Kennung ihres Bahnhofs
var trains: Dictionary[int, TrainView] = {}
var pipes: Dictionary[int, PipeView] = {}
## Gräben, Panzersperren und Minenfelder
var works: Dictionary[int, WorkView] = {}
var trenches := TrenchNet.new()
## Wo Soldaten im Gefecht Deckung finden
var cover: Cover
## So viele Fahrzeuge betreuen die Monteure einer Werkstatt gleichzeitig.
const MOST_TEAMS := 4
## Monteure nach der Kennung ihres Fahrzeugs
var mechanics: Dictionary[int, Mechanics] = {}
## Dächer von allem, was der Spieler kennt
var skyline := Skyline.new()
## Eigene Trupps in Fahrzeugen und Bunkern, je Träger
var crews: Dictionary[int, Array] = {}
## Zerstörte Gebäude, das älteste zuerst.
var ruins: Array[StructureView] = []
## Bekannte Ölfelder nach ihrem Ort.
var oil_fields: Dictionary[Vector2, OilFieldView] = {}

## Mehr Ruinen bleiben nicht liegen.
const MOST_RUINS := 24

var _factions: Array[int] = []
var _vehicle_models: Dictionary[int, Dictionary] = {}
var _missile_models: Dictionary[int, Dictionary] = {}
## Nach Gebäudetyp und Fraktion.
var _structure_models: Dictionary[Vector2i, Dictionary] = {}
## Diese Befestigungen brauchen ein neues Modell, je Bild kommt eine dran.
var _unbuilt: Array[WorkView] = []
## Zuletzt gezeigter Stand aus `RtsSimulation.houses`
var _houses_before := PackedInt32Array()
## Gerodete Zellen, die schon zu sehen sind
var _felled: Dictionary[Vector2i, bool] = {}


## `factions` ist die Fraktion jedes Spielers.
func reset(factions: Array[int]) -> void:
	_factions = factions
	for child in get_children():
		child.queue_free()
	vehicles.clear()
	structures.clear()
	depots.clear()
	landmarks.clear()
	houses.clear()
	_houses_before.clear()
	_felled.clear()
	trains.clear()
	pipes.clear()
	works.clear()
	_unbuilt.clear()
	trenches.legs = []
	cover = Cover.new(battlefield)
	skyline.clear()
	mechanics.clear()
	effects.skyline = skyline
	crews.clear()
	ruins.clear()
	oil_fields.clear()


## Baut alle Modelle der beteiligten Fraktionen auf Vorrat, sonst ruckelt es beim ersten Auftritt.
func prepare_models() -> void:
	for kind in unit_types.size():
		if unit_types[kind].faction in _factions:
			unit_model(kind)
	for kind in structure_types.size():
		for player in _factions.size():
			structure_model(kind, player)
	for weapon in weapon_types.size():
		missile_model(weapon)


## `delta` ist die Zeit seit dem letzten Aufruf, 0 beim Aufstellen.
func sync(simulation: RtsSimulation, delta := 0.0) -> void:
	_sync_vehicles(simulation.unit_ids(), simulation.unit_poses(), delta)
	_sync_clearings(simulation.clearings(), delta == 0.0)
	_sync_structures(simulation.structures())
	_sync_depots(simulation.depots())
	_sync_landmarks(simulation.landmarks())
	_sync_houses(simulation.houses())
	_sync_pipes(simulation.pipes())
	_sync_works(simulation.works(), delta)
	_sync_crews(simulation.crews())
	_sync_workplaces(simulation.workplaces(), delta)
	_sync_oil_fields(simulation.oil_fields())
	effects.show_shells(simulation.projectiles(), weapon_types, _missile_models, _air_height, delta)
	var grounded: Array[Vector3] = []
	var seen := PackedVector2Array()
	for vehicle: VehicleView in vehicles.values():
		if not vehicle.aboard:
			seen.append(Vector2(vehicle.position.x, vehicle.position.z))
		if not vehicle.type.flies:
			grounded.append(vehicle.position)
	battlefield.forest.reveal(grounded, delta)
	if delta > 0.0:
		effects.show_clouds(simulation.clouds(), delta)
		for station in trains:
			var landmark := landmarks[station]
			# Zu einer Ruine fährt niemand.
			var due: float = landmark.type.every / 2.0 if landmark.is_ruin() else landmark.state.seconds
			trains[station].advance(delta, battlefield, effects.sounds, due, landmark.type.every, grounded)
			var locomotive := trains[station].locomotive.position
			seen.append(Vector2(locomotive.x, locomotive.z))
		battlefield.wildlife.advance(delta, seen)
		for structure: StructureView in structures.values():
			if structure.state.visible:
				effects.smoulder(structure, delta)
				effects.fabricate(structure, delta)
				structure.mending = maxf(structure.mending - delta, 0.0)
				structure.serving = maxf(structure.serving - delta, 0.0)
				if structure.mending > 0.0:
					effects.patch(structure, delta)
		for landmark: LandmarkView in landmarks.values():
			landmark.mending = maxf(landmark.mending - delta, 0.0)
			if landmark.state.visible:
				effects.smoulder(landmark, delta)
				if landmark.state.fire > 0.0:
					effects.blaze(landmark, delta)
				if landmark.mending > 0.0:
					effects.patch(landmark, delta)
		_cross_ruins()
		for id: int in mechanics.keys():
			mechanics[id].advance(delta)
			if mechanics[id].is_done():
				mechanics[id].queue_free()
				mechanics.erase(id)


func show_event(event: Dictionary) -> void:
	match event.type:
		"fired":
			# Schütze und Geschoss können im selben Bild schon wieder verschwunden sein.
			if structures.has(event.carrier):
				var way := Vector3(cos(event.rotation), 0.0, -sin(event.rotation))
				effects.muzzle_flash(structures[event.carrier].embrasure(way), way, weapon_types[event.weapon])
			elif houses.has(event.carrier):
				var way := Vector3(cos(event.rotation), 0.0, -sin(event.rotation))
				effects.muzzle_flash(houses[event.carrier].embrasure(way), way, weapon_types[event.weapon])
			elif vehicles.has(event.shooter):
				var shooter := vehicles[event.shooter]
				shooter.recoil()
				effects.muzzle_flash(shooter.muzzle_position(), shooter.muzzle_direction(), weapon_types[event.weapon])
			elif structures.has(event.shooter):
				var post := structures[event.shooter]
				effects.muzzle_flash(post.muzzle_position(), post.muzzle_direction(), weapon_types[event.weapon])
		"impact":
			_show_impact(event)
		"intercepted":
			effects.intercept(_on_ground(event.position), event.airborne, missile_model(event.weapon))
		"jammed":
			effects.jam(_on_ground(event.position) + Vector3.UP * 12.0)
		"destroyed":
			if vehicles.has(event.id):
				if event.is_decoy:
					vehicles[event.id].deflate(effects)
				else:
					vehicles[event.id].perish(effects)
				vehicles.erase(event.id)
			elif structures.has(event.id):
				_remove_structure(structures[event.id], true)
			elif pipes.has(event.id):
				effects.explosion(pipes[event.id].position, "fuel")
				pipes[event.id].queue_free()
				pipes.erase(event.id)
			elif works.has(event.id):
				effects.crumble(works[event.id].position)
		"smoked":
			if vehicles.has(event.unit):
				var hidden := vehicles[event.unit]
				effects.launch_smoke(hidden.position, hidden.muzzle_direction())
		"flared":
			if vehicles.get(event.unit) is AircraftView:
				effects.decoys(vehicles[event.unit] as AircraftView)
		"delivered":
			var source := deliverer(event.by)
			if source:
				var height := 4.0 if source is VehicleView else 9.0
				effects.float_text(source.position + Vector3.UP * height, "+%s" % Hud.format_number(event.supplies),
					Sides.color(source.player).lightened(0.4))
		"dropped":
			var plane: VehicleView = vehicles.get(event.unit)
			var zone: StructureView = structures.get(event.structure)
			if plane and zone:
				var way := (zone.position - plane.position) * Vector3(1.0, 0.0, 1.0)
				add_child(SupplyDrop.new(plane.position - Vector3.UP * 1.5, way.normalized() * 30.0, zone.position, event.seconds))


## Fahrzeug oder Gebäude, das Nachschub eingebracht hat, `null` wenn es nicht zu sehen ist.
func deliverer(id: int) -> EntityView:
	if vehicles.has(id):
		return vehicles[id]
	return landmarks[id] if landmarks.has(id) else structures.get(id)


func unit_model(kind: int) -> Dictionary:
	if not _vehicle_models.has(kind):
		var type := unit_types[kind]
		if type.infantry:
			_vehicle_models[kind] = SquadFactory.build(type.id, type.category, type.faction, weapon_types[type.weapon_index].id if type.armed else "")
		elif type.category == "cargo_plane":
			_vehicle_models[kind] = TransportFactory.build(type.id, type.faction)
		elif type.payload > 0:
			_vehicle_models[kind] = JetFactory.build(type.id, type.faction, weapon_types[type.weapon_index].id)
		elif type.flies:
			_vehicle_models[kind] = AircraftFactory.build(type.id, type.faction)
		else:
			_vehicle_models[kind] = VehicleFactory.build(type.id, type.faction)
	return _vehicle_models[kind]


## Modell des Geschosses eines Schlags, bei allen anderen Waffen leer.
func missile_model(weapon: int) -> Dictionary:
	if not MissileFactory.has(weapon_types[weapon].id):
		return {}
	if not _missile_models.has(weapon):
		_missile_models[weapon] = MissileFactory.build(weapon_types[weapon].id)
	return _missile_models[weapon]


func structure_model(kind: int, player: int) -> Dictionary:
	var key := Vector2i(kind, _factions[player])
	if not _structure_models.has(key):
		var type := structure_types[kind]
		_structure_models[key] = StructureFactory.build(type.id, type.size, key.y, _weapon_carrier(type, key.y))
	return _structure_models[key]


## Einheit, deren Waffe auf einem bewaffneten Gebäude steht, sonst leer.
func _weapon_carrier(type: Dictionary, faction: int) -> String:
	for unit in unit_types:
		if type.armed and unit.faction == faction and unit.role == type.armament and unit.unlocked_by < 0:
			return unit.id
	return ""


func _show_impact(event: Dictionary) -> void:
	var weapon := weapon_types[event.weapon]
	var at := _on_ground(event.position)
	_knock_squads(event, weapon)
	if event.airborne:
		var target: VehicleView = vehicles.get(event.hit)
		at.y += _air_height(event.position)
		effects.air_burst(target.position if target else at, weapon, target != null)
	elif weapon.splash > 0.0 or weapon.is_mine:
		effects.detonate(at, maxf(weapon.splash, 4.0))
		for landmark: LandmarkView in landmarks.values():
			if landmark.covers(at, weapon.splash * 0.5):
				landmark.strike(at, true)
		if structures.has(event.hit):
			structures[event.hit].strike(at, true)
	else:
		var target := ""
		if structures.has(event.hit) or pipes.has(event.hit) or works.has(event.hit):
			target = "structure"
			if structures.has(event.hit) and weapon.kind != "small_arms":
				structures[event.hit].strike(at, weapon.ballistic)
		elif event.hit > 0:
			target = "squad" if vehicles.has(event.hit) and vehicles[event.hit] is SquadView else "unit"
		elif battlefield.town.house_at(at):
			target = "structure"
			if weapon.kind != "small_arms":
				battlefield.town.blast(at, 2.6)
		elif event.wall:
			target = "structure"
			for landmark: LandmarkView in landmarks.values():
				if landmark.covers(at) and weapon.kind != "small_arms":
					landmark.strike(at, weapon.ballistic)
		effects.impact(at, target, weapon)


## Merkt sich bei getroffenen Trupps, woher der Schlag kam. Wer dabei fällt, fällt davon weg.
func _knock_squads(event: Dictionary, weapon: Dictionary) -> void:
	var is_blast: bool = weapon.splash > 0.0 or weapon.is_mine
	if not is_blast:
		if vehicles.get(event.hit) is SquadView:
			(vehicles[event.hit] as SquadView).hit_from(event.way)
		return
	for vehicle: VehicleView in vehicles.values():
		if vehicle is SquadView and Vector2(vehicle.position.x, vehicle.position.z).distance_to(event.position) < weapon.splash + 6.0:
			(vehicle as SquadView).hit_from(event.way, event.position)


## Höhe des Fluggeräts, das an diesem Ort fliegt.
func _air_height(at: Vector2) -> float:
	var height := AircraftView.ALTITUDE
	var nearest := 16.0
	var ground := battlefield.ground(at.x, at.y).y
	for vehicle: VehicleView in vehicles.values():
		if vehicle is AircraftView:
			var distance := at.distance_to(Vector2(vehicle.position.x, vehicle.position.z))
			if distance < nearest:
				nearest = distance
				height = vehicle.position.y - ground
	return height


## Hat der Spieler ein fertiges Gebäude dieses Typs?
func has_structure(player: int, kind: int) -> bool:
	return structures.values().any(func(view: StructureView) -> bool:
		return view.player == player and view.kind == kind and view.is_complete())


func _sync_vehicles(ids: PackedInt32Array, poses: PackedFloat32Array, delta: float) -> void:
	var gone := vehicles.duplicate()
	@warning_ignore("integer_division")
	for i in ids.size() / 4:
		var id := ids[i * 4]
		if not vehicles.has(id):
			vehicles[id] = new_unit_view(ids[i * 4 + 2], ids[i * 4 + 1])
			vehicles[id].id = id
			if vehicles[id] is SquadView:
				(vehicles[id] as SquadView).town = battlefield.town
				(vehicles[id] as SquadView).trenches = trenches
				(vehicles[id] as SquadView).cover = cover
				(vehicles[id] as SquadView).skyline = skyline
			if vehicles[id] is AircraftView:
				(vehicles[id] as AircraftView).skyline = skyline
			add_child(vehicles[id])
		var vehicle := vehicles[id]
		var at := i * 8
		var flags := int(poses[at + 6])
		var is_aboard := flags & RtsSimulation.ABOARD != 0
		if vehicle.aboard != is_aboard:
			vehicle.aboard = is_aboard
		if vehicle is AircraftView and vehicle is not TransportView:
			var craft := vehicle as AircraftView
			craft.parked = flags & RtsSimulation.PARKED != 0
			craft.climb(poses[at + 7], delta)
			if craft.lift < 0.3:
				_set_on_apron(craft, Vector2(poses[at], poses[at + 1]))
			else:
				craft.apron = NAN
		vehicle.apply_pose(battlefield.terrain, poses[at], poses[at + 1], poses[at + 2], poses[at + 3], delta)
		vehicle.mending = maxf(vehicle.mending - delta, 0.0)
		if poses[at + 4] > vehicle.health and delta > 0.0:
			_mend(vehicle)
		vehicle.health = poses[at + 4]
		vehicle.cargo = poses[at + 5]
		vehicle.concealed = flags & RtsSimulation.HIDDEN != 0
		vehicle.tends = flags & RtsSimulation.TENDS != 0
		vehicle.holds = flags & RtsSimulation.HOLDS != 0
		vehicle.holds_fire = flags & RtsSimulation.HOLDS_FIRE != 0
		vehicle.set_up = flags & RtsSimulation.SET_UP != 0
		vehicle.jammed = flags & RtsSimulation.JAMMED != 0
		vehicle.located = flags & RtsSimulation.LOCATED != 0
		vehicle.plated = flags & RtsSimulation.PLATED != 0
		vehicle.is_decoy = flags & RtsSimulation.DECOY != 0
		vehicle.smoked = flags & RtsSimulation.SMOKED != 0
		vehicle.smoke_ready = flags & RtsSimulation.SMOKE_READY != 0
		vehicle.piloting = flags & RtsSimulation.PILOTING != 0
		vehicle.rank = ids[i * 4 + 3]
		vehicle.show_damage()
		if delta > 0.0 and not is_aboard:
			vehicle.leave_traces(effects, delta)
		gone.erase(id)
	# Zerstörte hat das Ereignis schon entfernt, die übrigen sind im Nebel verschwunden.
	for id: int in gone:
		vehicles[id].queue_free()
		vehicles.erase(id)


## Pioniere, die gerade bauen oder ausbessern, bewegen Arm und Schild und wühlen den Boden auf.
func _sync_workplaces(pairs: PackedInt32Array, delta: float) -> void:
	var busy: Dictionary[int, Vector3] = {}
	var felling: Dictionary[int, bool] = {}
	for i in range(0, pairs.size(), 2):
		var site: EntityView = structures.get(pairs[i + 1], pipes.get(pairs[i + 1], works.get(pairs[i + 1], landmarks.get(pairs[i + 1]))))
		if site:
			busy[pairs[i]] = site.position
			if (site is StructureView or site is WorkView) and site.is_wooded():
				felling[pairs[i]] = true
	for vehicle: VehicleView in vehicles.values():
		vehicle.workplace = busy.get(vehicle.id, Vector3.INF)
		if delta > 0.0 and vehicle.workplace != Vector3.INF:
			effects.toil(vehicle, delta, felling.has(vehicle.id))


## Sagt einer tief fliegenden Maschine, ob sie über der Platte eines Flugplatzes ist, wie hoch die liegt und über
## welchem Platz sie steht.
func _set_on_apron(craft: AircraftView, at: Vector2) -> void:
	craft.apron = NAN
	var structure := _airfield_at(at)
	if structure:
		craft.apron = structure.position.y + (0.21 if structure.type.pads else 0.15)
		craft.bay = roundi((structure.transform.affine_inverse() * Vector3(at.x, 0.0, at.y)).x / BuildingParts.PADS[-1].x) + 1


## Fliegerhorst oder Heeresflugplatz, auf dessen Fläche dieser Ort liegt, sonst `null`
func _airfield_at(at: Vector2) -> StructureView:
	for structure: StructureView in structures.values():
		if structure.type.stands > 0 or structure.type.pads > 0:
			var gap := (Vector2(structure.position.x, structure.position.z) - at).abs()
			var half: Vector2 = structure.state.size / 2.0
			if gap.x < half.x and gap.y < half.y:
				return structure
	return null


## Eine Einheit gewinnt Trefferpunkte zurück, das geschieht einmal in der Sekunde.
func _mend(vehicle: VehicleView) -> void:
	vehicle.mending = 1.5
	if vehicle is SquadView:
		(vehicle as SquadView).refuge = _hospital_near(vehicle)
	elif not vehicle is JetView:
		effects.weld(vehicle)
		var workshop := _airfield_at(Vector2(vehicle.position.x, vehicle.position.z)) if vehicle.type.flies else _workshop_near(vehicle)
		if workshop:
			workshop.serving = 1.5
			if not mechanics.has(vehicle.id) and mechanics.values().filter(func(m: Mechanics) -> bool: return m.station == workshop).size() < MOST_TEAMS:
				mechanics[vehicle.id] = Mechanics.new(workshop, vehicle, battlefield.terrain, skyline)
				add_child(mechanics[vehicle.id])


## Nächste Werkstatt, die dieses Fahrzeug gerade instand setzt, sonst `null`: Bergepanzer kommen ohne aus.
func _workshop_near(vehicle: VehicleView) -> StructureView:
	var best: StructureView = null
	var nearest := INF
	for structure: StructureView in structures.values():
		if not structure.blackout and Sides.are_allied(structure.player, vehicle.player) and structure.care().get("care_patients", "") == "vehicles":
			var distance := structure.position.distance_to(vehicle.position)
			if distance < minf(structure.care().care_radius + structure.type.size.length() / 2.0, nearest):
				nearest = distance
				best = structure
	return best


## Vor dem Tor des nächsten eigenen Lazaretts, `Vector2.INF` ohne eines.
func _hospital_near(squad: VehicleView) -> Vector2:
	var best := Vector2.INF
	for structure: StructureView in structures.values():
		if structure.player == squad.player and structure.care().get("care_patients", "") == "squads":
			var gate: Vector3 = structure.global_position + structure.global_basis.z * structure.type.size.y / 2.0
			var at := Vector2(gate.x, gate.z)
			var from := Vector2(squad.position.x, squad.position.z)
			if best == Vector2.INF or at.distance_to(from) < best.distance_to(from):
				best = at
	return best


## Neue Darstellung einer Einheit. Einfügen muss sie, wer sie haben will.
func new_unit_view(kind: int, player: int) -> VehicleView:
	var type := unit_types[kind]
	var vehicle: VehicleView
	if type.infantry:
		vehicle = SquadView.new()
	elif type.category == "cargo_plane":
		vehicle = TransportView.new()
	elif type.payload > 0:
		vehicle = JetView.new()
	elif type.flies:
		vehicle = AircraftView.new()
	else:
		vehicle = VehicleView.new()
	vehicle.player = player
	vehicle.kind = kind
	vehicle.type = type
	vehicle.setup(unit_model(kind))
	return vehicle


func new_structure_view(kind: int, player: int) -> StructureView:
	var view := StructureView.new()
	view.player = player
	view.kind = kind
	view.type = structure_types[kind]
	view.faction = faction_of(player)
	view.setup(structure_model(kind, player))
	return view


func faction_of(player: int) -> int:
	return _factions[player]


func _sync_structures(states: Array[Dictionary]) -> void:
	var gone := structures.duplicate()
	for state in states:
		if not structures.has(state.id):
			var view := new_structure_view(state.kind, state.player)
			view.id = state.id
			view.position = battlefield.level(state.position, state.size, state.trees > 0)
			view.rotation.y = state.rotation
			view.dress(battlefield.look)
			add_child(view)
			structures[state.id] = view
			skyline.raise(state.id, Transform3D(Basis.IDENTITY, view.position), state.size, view.height())
			_clear_ruins(view.position, state.size)
			_dig_again(state.position, state.size)
			for pipe: Vector3 in structure_model(state.kind, state.player).smoke:
				effects.chimney(view.body(), pipe)
		var known := structures[state.id]
		var had_annex := known.has_annex()
		var was_wooded := known.is_wooded()
		known.apply(state)
		if was_wooded and not known.is_wooded():
			battlefield.clear_site(state.position, state.size)
		if known.has_annex() and not had_annex:
			for pipe in known.annex_smoke():
				effects.chimney(known.body(), pipe)
		gone.erase(state.id)
	# Zerstörte hat das Ereignis schon entfernt, hier bleiben nur verkaufte übrig und solche, die
	# es schon länger nicht mehr gab.
	for view: StructureView in gone.values():
		if view.state.visible:
			_remove_structure(view, false)
		else:
			structures.erase(view.id)
			skyline.lower(view.id)
			view.queue_free()


## Bei Strommangel gehen in den Gebäuden des Spielers die Lichter aus.
func show_blackout(player: int, is_dark: bool) -> void:
	for view: StructureView in structures.values():
		if view.player == player and view.blackout != is_dark:
			view.blackout = is_dark


func _remove_structure(view: StructureView, destroyed: bool) -> void:
	structures.erase(view.id)
	skyline.lower(view.id)
	if view.type.garrison:
		var at := Vector2(view.position.x, view.position.z)
		_rebuild_trenches(at - view.state.size / 2.0, at + view.state.size / 2.0)
	if not destroyed:
		view.dismantle()
		return
	effects.collapse(view)
	view.collapse()
	ruins.append(view)
	if ruins.size() > MOST_RUINS:
		ruins.pop_front().sink()


## Wo neu gebaut wird, verschwindet der Schutt.
func _clear_ruins(at: Vector3, size: Vector2) -> void:
	for ruin: StructureView in ruins.duplicate():
		var gap: Vector2 = (ruin.state.size + size) / 2.0
		if absf(ruin.position.x - at.x) < gap.x and absf(ruin.position.z - at.z) < gap.y:
			ruins.erase(ruin)
			ruin.sink()


## Fahrzeuge brechen durch Mauerreste und Schutt.
func _cross_ruins() -> void:
	for ruin in ruins:
		var reach: float = ruin.state.size.length() / 2.0
		for vehicle: VehicleView in vehicles.values():
			if not vehicle.type.flies and not vehicle.type.infantry and vehicle.position.distance_squared_to(ruin.position) < reach * reach:
				if ruin.break_through(vehicle.position):
					effects.crumble(vehicle.position)


## Wo der Spieler neue Rodungen sieht, fallen die Bäume. Bei `at_once` sind sie schon weg.
func _sync_clearings(cells: PackedVector2Array, at_once: bool) -> void:
	if cells.size() == _felled.size():
		return
	for at in cells:
		var cell := Vector2i(at)
		if _felled.has(cell):
			continue
		_felled[cell] = true
		if battlefield.fell(cell, at_once) and not at_once:
			effects.timber(battlefield.ground((cell.x + 0.5) * Battlefield.CELL, (cell.y + 0.5) * Battlefield.CELL))
	woods_changed.emit()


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


func _sync_landmarks(states: Array[Dictionary]) -> void:
	for state in states:
		if not landmarks.has(state.id):
			var view := LandmarkView.new()
			view.id = state.id
			view.kind = state.kind
			view.type = landmark_types[state.kind]
			view.position = battlefield.level(state.position, state.size)
			view.setup(battlefield.look.houses, battlefield.town.front_of(state.position, state.size))
			add_child(view)
			landmarks[state.id] = view
			for pipe in view.smoke():
				effects.chimney(view, pipe)
			if view.flare() != Vector3.INF:
				effects.flare(view, view.flare())
			var line := battlefield.town.line_to(state.position) if view.type.every >= 60 else {}
			if line:
				_send_train(state.id, line)
		var landmark := landmarks[state.id]
		if landmark.apply(state):
			effects.wreck(landmark)
		if landmark.is_ruin():
			skyline.lower(landmark.id)
		elif not skyline.has(landmark.id):
			skyline.raise(landmark.id, Transform3D(Basis.IDENTITY, landmark.position), state.size, landmark.top().y - landmark.position.y - 2.0)


## Häuser ändern sich selten, dann ist nichts zu tun.
func _sync_houses(states: PackedInt32Array) -> void:
	if states == _houses_before:
		return
	var town := battlefield.town
	town.apply(states, house_types, _houses_before.is_empty())
	_houses_before = states
	if houses.is_empty():
		for house in town.houses:
			houses[house.id] = house
			skyline.raise(house.id, house.global_transform, house.model.size, house.model.height)
	for house in town.houses:
		if house.is_fallen:
			skyline.lower(house.id)


func _send_train(station: int, line: Dictionary) -> void:
	var train := TrainView.new()
	train.setup(battlefield, line)
	add_child(train)
	trains[station] = train
	effects.chimney(train.locomotive, Vector3(1.6, PropFactory.RAIL + 4.1, 0.0))


func _sync_pipes(states: Array[Dictionary]) -> void:
	var gone := pipes.duplicate()
	for state in states:
		if not pipes.has(state.id):
			var view := PipeView.new()
			view.id = state.id
			view.player = state.player
			view.kind = state.kind
			view.type = structure_types[state.kind]
			view.setup(state, battlefield.terrain)
			add_child(view)
			pipes[state.id] = view
			battlefield.trample(view.position, 3.0)
		pipes[state.id].apply(state)
		gone.erase(state.id)
	for id: int in gone:
		pipes[id].queue_free()
		pipes.erase(id)


func _sync_works(states: Array[Dictionary], delta: float) -> void:
	var gone := works.duplicate()
	var has_dug := false
	for state in states:
		if not works.has(state.id):
			var view := WorkView.new()
			view.id = state.id
			view.player = state.player
			view.kind = state.kind
			view.type = structure_types[state.kind]
			view.setup(state, battlefield, _factions[state.player])
			add_child(view)
			works[state.id] = view
		var work := works[state.id]
		if work.apply(state):
			if work.is_trench():
				has_dug = true
				_rebuild_trenches(work.from, work.to)
			else:
				_rebuild(work)
		gone.erase(state.id)
	for work: WorkView in gone.values():
		works.erase(work.id)
		_unbuilt.erase(work)
		if work.is_trench() and work.is_complete():
			has_dug = true
			battlefield.terrain.fill(work.from, work.to)
			_rebuild_trenches(work.from, work.to)
		work.queue_free()
	if has_dug:
		_dig()
	# Beim Aufstellen alle auf einmal, später eine je Bild, damit nichts ruckelt
	while not _unbuilt.is_empty():
		var work: WorkView = _unbuilt.pop_front()
		work.rebuild(_legs_near(work), _bunkers_near(work))
		if delta > 0.0:
			break


func _rebuild(work: WorkView) -> void:
	if work not in _unbuilt:
		_unbuilt.append(work)


## Alle fertigen Gräben in der Nähe einer Linie bekommen ein neues Modell, weil sich ändert, wo ihre
## Wände offen sind.
func _rebuild_trenches(from: Vector2, to: Vector2) -> void:
	var area := Rect2(from, Vector2.ZERO).expand(to).grow(6.0)
	for work: WorkView in works.values():
		if work.is_trench() and work.is_complete() and area.intersects(Rect2(work.from, Vector2.ZERO).expand(work.to).grow(0.5)):
			_rebuild(work)


func _legs_near(work: WorkView) -> Array[PackedVector2Array]:
	var legs: Array[PackedVector2Array] = []
	if not work.is_trench():
		return legs
	var area := Rect2(work.from, Vector2.ZERO).expand(work.to).grow(6.0)
	for other: WorkView in works.values():
		if other != work and other.is_trench() and other.is_complete() and area.intersects(Rect2(other.from, Vector2.ZERO).expand(other.to).grow(0.5)):
			legs.append(PackedVector2Array([other.from, other.to]))
	return legs


func _bunkers_near(work: WorkView) -> Array[Rect2]:
	var bunkers: Array[Rect2] = []
	var area := Rect2(work.from, Vector2.ZERO).expand(work.to).grow(Battlefield.CELL)
	for structure: StructureView in structures.values():
		if structure.type.garrison:
			# Bunker sind quadratisch, die Drehung ist einerlei.
			var size: Vector2 = structure.type.size
			var ground := Rect2(Vector2(structure.position.x, structure.position.z) - size / 2.0, size)
			if area.intersects(ground):
				bunkers.append(ground)
	return bunkers


## Hebt alle fertigen Gräben aus. Wo keiner mehr ist, muss der Boden schon wieder eben sein.
func _dig() -> void:
	var legs: Array[PackedVector2Array] = []
	for work: WorkView in works.values():
		if work.is_trench() and work.is_complete():
			legs.append(PackedVector2Array([work.from, work.to]))
			battlefield.terrain.dig(work.from, work.to)
			for link in work.links_to(_bunkers_near(work)):
				battlefield.terrain.dig(link[0], link[1])
	trenches.legs = legs
	battlefield.terrain.publish()


## Ein neues Gebäude ebnet den Boden ein, auch über Gräben in seiner Nähe.
func _dig_again(at: Vector2, size: Vector2) -> void:
	if trenches.legs:
		_rebuild_trenches(at - size / 2.0 - Vector2.ONE * 4.0, at + size / 2.0 + Vector2.ONE * 4.0)
		_dig()


## Je Trupp stehen die Kennungen seines Fahrzeugs oder Bunkers und seine eigene in der Liste.
func _sync_crews(pairs: PackedInt32Array) -> void:
	crews.clear()
	@warning_ignore("integer_division")
	for i in pairs.size() / 2:
		if vehicles.has(pairs[i * 2 + 1]):
			crews.get_or_add(pairs[i * 2], []).append(vehicles[pairs[i * 2 + 1]])


func _sync_oil_fields(known: PackedVector2Array) -> void:
	for at in known:
		if not oil_fields.has(at):
			oil_fields[at] = OilFieldView.new(at, battlefield)
			add_child(oil_fields[at])
		var place := oil_fields[at].position
		oil_fields[at].show_wellhead(not structures.values().any(func(view: StructureView) -> bool:
			return view.type.income > 0 and view.position.distance_to(place) < 6.0))


func _on_ground(at: Vector2) -> Vector3:
	return battlefield.ground(at.x, at.y)
