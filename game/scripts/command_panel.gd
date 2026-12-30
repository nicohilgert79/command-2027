# SPDX-License-Identifier: GPL-3.0-or-later
class_name CommandPanel
extends PanelContainer
## Zeigt die Auswahl und was man damit tun kann: Gebäude errichten, Einheiten bestellen, Aufträge
## streichen, verkaufen, Befehle geben.

signal build_requested(kind: int)
signal produce_requested(kind: int)
signal cancel_requested(index: int)
signal sell_requested
signal pipeline_requested
## `annex` ist ein Index in `annexes` des Gebäudetyps.
signal extend_requested(annex: int)
signal development_requested
## `project` ist ein Index in `project_types`.
signal project_requested(project: int)
signal project_cancelled
## Die ausgewählten Fahrzeuge sollen sich einnebeln.
signal smoke_requested
## Ein Befehl, für den danach ein Ziel anzuklicken ist.
signal mission_requested(mission: Commander.Mission)
signal stop_requested
signal retreat_requested
## Trupps sollen aus dem ausgewählten Fahrzeug oder Bunker aussteigen.
signal unload_requested
## Nur dieser Trupp soll aussteigen.
signal alight_requested(squad: int)
## Dauerbefehl an die Auswahl: `RtsSimulation.TENDS`, `HOLDS` oder `HOLDS_FIRE`
signal habit_requested(habit: int, on: bool)
## Nur noch Einheiten dieses Typs auswählen.
signal narrow_requested(kind: int)

## Zwei Reihen wie auf der Tastatur, je nach Zahl der Knöpfe mit vier oder fünf Spalten
const ACTION_KEYS: Array = [
	[&"build_1", &"build_2", &"build_3", &"build_4", &"build_5"],
	[&"build_6", &"build_7", &"build_8", &"build_9", &"build_10"],
]
## Breite für Knöpfe. Das Feld ist immer gleich breit, damit nichts verrutscht, während man klickt.
const WIDTH := 532.0
const ACTION_HEIGHT := 74.0
## Abstand zum unteren Bildschirmrand
const MARGIN := 16.0
const ORDER_SIZE := Vector2(56, 44)
const MEMBER_SIZE := Vector2(83, 62)
## So viele Aufträge fasst eine Warteschlange, `MAX_QUEUE` im Kern.
const QUEUE_SLOTS := 9
const QUEUE_SIZE := Vector2(55, 41)
## Reiter im Baumenü: `group` in `RtsSimulation.structure_types` und Aufschrift.
const TABS: Dictionary[String, String] = {"economy": "Wirtschaft", "military": "Militär", "fortification": "Stellungen"}
const PROJECT_HEIGHT := 50.0
const PROJECT_KEYS: Array[StringName] = [&"project_1", &"project_2"]
## Bilder der Forschungen nach `id`
const PROJECT_ICONS: Dictionary[String, Texture2D] = {
	"camouflage": preload("res://assets/icons/camouflage.svg"),
	"drone_cage": preload("res://assets/icons/drone_cage.svg"),
	"vests": preload("res://assets/icons/vests.svg"),
	"night_vision": preload("res://assets/icons/night_vision.svg"),
	"armoured_cab": preload("res://assets/icons/armoured_cab.svg"),
	"countermeasures": preload("res://assets/icons/countermeasures.svg"),
}

var unit_types: Array[Dictionary] = []
var structure_types: Array[Dictionary] = []
## Aus `RtsSimulation.project_types` und `project_states`
var project_types: Array[Dictionary] = []
var project_states: PackedStringArray = []
var faction := 0
## Aus `RtsSimulation.ranks`
var ranks: Array[Dictionary] = []
var portraits: Portraits
## Trupps an Bord, aus `WorldView.crews`
var crews: Dictionary[int, Array] = {}
## Täuschkörper der ausgewählten Einheiten, aus `RtsSimulation.flares_of`
var flares: Dictionary[int, Vector2i] = {}
## Dieser Befehl wartet gerade auf ein Ziel.
var mission := Commander.Mission.NONE
## Bei zu wenig Strom arbeiten die Gebäude langsamer.
var power_short := false
## Mit Notstrom arbeiten Stellungen und Werkstätten trotzdem.
var backed_up := true

## Beschreibt, was gerade angezeigt wird. Ändert es sich nicht, bleiben die Knöpfe stehen.
var _shown := ""
## Feste Angaben zur ausgewählten Einheit, darunter steht ihr Zustand.
var _facts := ""
## Ebenso für die Warteschlange
var _shown_queue := PackedInt32Array()
var _structure: StructureView
## Je Knopf: `button`, `cost`, `requires` (Gebäudetyp oder -1), `hint` und `problem`, falls ihn sonst
## etwas sperrt.
var _actions: Array[Dictionary] = []
var _tab: String = TABS.keys()[0]
## Knopf eines Ausbaus, der gerade entsteht.
var _annex: ActionButton
## Knöpfe der Forschungen
var _projects: Dictionary[int, ActionButton] = {}
var _smoke: ActionButton
## Knopf je Trupp an Bord, dahinter die freien Plätze
var _seats: HBoxContainer
var _crew: Dictionary[int, ActionButton] = {}
var _shown_crew := []
## Knöpfe der Dauerbefehle: `RtsSimulation.TENDS`, `HOLDS` und `HOLDS_FIRE`
var _habits: Dictionary[int, ActionButton] = {}
## Knöpfe der Befehle, die auf ein Ziel warten
var _missions: Dictionary[Commander.Mission, ActionButton] = {}
## Knöpfe der ausgewählten Typen, wenn es mehrere sind.
var _members: Dictionary[int, ActionButton] = {}

@onready var _portrait: TextureRect = %Portrait
@onready var _count: Label = %Count
@onready var _summary: Label = %Summary
@onready var _sell: SellButton = %Sell
@onready var _details: Label = %Details
@onready var _health: ProgressBar = %Health
@onready var _single: Control = %Single
@onready var _group: GridContainer = %Group
@onready var _buttons: GridContainer = %Actions
@onready var _tabs: HBoxContainer = %Tabs
@onready var _orders: HBoxContainer = %Orders
@onready var _queue: HBoxContainer = %Queue


func _ready() -> void:
	_sell.confirmed.connect(sell_requested.emit)
	_seats = HBoxContainer.new()
	_seats.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_seats.add_theme_constant_override("separation", 4)
	_single.add_sibling(_seats)
	minimum_size_changed.connect(_settle, CONNECT_DEFERRED)


## Schrumpft das Feld auf seinen Inhalt. Die Unterkante bleibt, wo sie ist.
func _settle() -> void:
	reset_size()
	position.y = get_parent_area_size().y - MARGIN - size.y


## `plan` stammt bei einem Förderturm aus `RtsSimulation.pipeline_plan`, sonst ist er leer.
func show_selection(units: Array[VehicleView], structure: StructureView, plan := {}, house: House = null) -> void:
	visible = structure != null or house != null or not units.is_empty()
	_structure = structure
	if structure:
		_show_structure(structure, plan)
	elif house:
		_show_house(house)
	elif units:
		_show_units(units)
	else:
		_shown = ""
		_projects.clear()


## Sperrt, was zu teuer ist oder noch ein anderes Gebäude braucht.
func update_actions(supplies: int, has_structure: Callable) -> void:
	_update_projects(supplies)
	for action in _actions:
		if action.button == _annex:
			_annex.disabled = true
			continue
		var missing: bool = action.requires >= 0 and not has_structure.call(action.requires)
		action.button.update(missing or action.problem, action.cost <= supplies)
		var hint: String = action.hint
		if action.problem:
			hint += "\n\n[color=#ff8a70]%s[/color]" % action.problem
		elif missing:
			hint += "\n\n[color=#ff8a70]Zuerst nötig: %s[/color]" % structure_types[action.requires].name
		elif action.cost > supplies:
			hint += "\n\n[color=#ff8a70]Zu wenig Nachschub[/color]"
		if action.button.tooltip_text != hint:
			action.button.tooltip_text = hint


func _show_units(units: Array[VehicleView]) -> void:
	var counts: Dictionary[int, int] = {}
	var healths: Dictionary[int, float] = {}
	for vehicle in units:
		counts[vehicle.kind] = counts.get(vehicle.kind, 0) + 1
		healths[vehicle.kind] = healths.get(vehicle.kind, 0.0) + vehicle.health
	var engineers := units.filter(func(v: VehicleView) -> bool: return v.type.builds)
	var fighters := units.filter(func(v: VehicleView) -> bool: return v.type.armed)
	var rank := units[0].rank if units.size() == 1 else 0
	var carriers := units.filter(func(v: VehicleView) -> bool: return crews.has(v.id))
	var seats: int = units[0].type.seats if units.size() == 1 else 0
	if _begin("%s %d %s %s" % [counts, rank, _tab, carriers]):
		_single.visible = counts.size() == 1
		_group.visible = counts.size() > 1
		if counts.size() == 1:
			var type := units[0].type
			var weapon := "%s, %d m" % [type.weapon, type.range] if type.armed else "unbewaffnet"
			var details := "%s\n%s" % [type.role, weapon]
			if seats:
				details += "\nAn Bord: %d von %d" % [_crew_of(units[0].id).size(), seats]
			for ability in Briefing.of_gear(type):
				details += "\n" + ability
			if rank > 0:
				details += "\n%s: %s" % [ranks[rank - 1].name, ", ".join(ranks[rank - 1].effects)]
			_facts = details
			_introduce(portraits.unit(units[0].kind), type.name, details, units.size())
		else:
			for kind in counts:
				_add_member(kind, counts[kind])
		_add_orders(not fighters.is_empty(), not engineers.is_empty())
		if units.any(func(v: VehicleView) -> bool: return v.type.has_smoke):
			# Bei Pionieren in der Auswahl gehört die Taste einem Gebäude.
			_smoke = _add_order(preload("res://assets/icons/smoke.svg"), &"smoke" if engineers.is_empty() else &"", "", smoke_requested.emit)
		if carriers:
			_add_unload()
		if engineers:
			_add_tabs()
			var offered := range(structure_types.size()).filter(func(kind: int) -> bool:
				return structure_types[kind].group == _tab and structure_types[kind].form != "pipeline")
			_set_columns(offered.size())
			for kind: int in offered:
				var type := structure_types[kind]
				_add_action(type, portraits.structure(kind), Briefing.of_structure(type), type.requires, build_requested.emit.bind(kind))
	_show_crew(units[0].id, seats)
	for habit in _habits:
		var addressed := engineers if habit == RtsSimulation.TENDS else fighters
		_habits[habit].lit = addressed.all(func(v: VehicleView) -> bool: return v.has_habit(habit))
	if _smoke:
		var is_ready := units.any(func(v: VehicleView) -> bool: return v.smoke_ready)
		_smoke.disabled = not is_ready
		_smoke.tooltip_text = "[b]Nebelwand[/b]\nIm Rauch sind Fahrzeuge zwölf Sekunden lang nur aus der Nähe zu sehen, und Lenkwaffen fliegen meistens vorbei. Sie sehen dabei selbst nicht weit. Neue Nebelkörper brauchen %d Sekunden.%s" % [
			RtsSimulation.SMOKE_RELOAD_SECONDS, "" if is_ready else "\n\n[color=#ff8a70]Die Werfer werden noch geladen[/color]"]
	for waiting in _missions:
		_missions[waiting].active = waiting == mission
	if counts.size() == 1:
		_health.value = healths.values()[0] / units.size()
		var state := _condition(units)
		_details.text = _facts + ("\n" + state if state else "")
	for kind in _members:
		_members[kind].health = healths[kind] / counts[kind]


## Was Aufklärer mit ihrem Gerät gerade tun
func _condition(units: Array[VehicleView]) -> String:
	var type := units[0].type
	if type.payload or type.needs_pad:
		return "\n".join(PackedStringArray([_describe_sortie(units) if type.payload else _describe_landing(units), _describe_flares(units)])).strip_edges()
	if type.drones:
		return _describe_drones(units)
	if units.any(func(v: VehicleView) -> bool: return v.jammed):
		return "Gestört: Die Drohne sieht nichts"
	if units.size() == 1 and units[0].plated:
		return "Zusatzpanzerung ab Werk"
	if not type.sets_up:
		return ""
	if units.all(func(v: VehicleView) -> bool: return v.set_up):
		return "Im Einsatz" if not type.lies_low else "Steht getarnt"
	return "Baut auf, sobald er steht" if not type.lies_low else "Tarnt sich, sobald er steht"


## Wie viele Drohnen die ausgewählten Trupps noch haben und ob gerade eine unterwegs ist
func _describe_drones(units: Array[VehicleView]) -> String:
	var count: int = units[0].type.drones
	var ready := 0
	for team in units:
		ready += roundi(team.cargo * count)
	var state := "Eine Drohne startklar" if ready == 1 else "%d Drohnen startklar" % ready if ready else "Baut die nächste Drohne, sobald er steht"
	if units.any(func(v: VehicleView) -> bool: return v.piloting):
		return "Steuert eine Drohne · " + state
	return state


## Ob die ausgewählten Hubschrauber oder Drohnen am Boden stehen und dort versorgt werden
func _describe_landing(units: Array[VehicleView]) -> String:
	var landed := units.filter(func(v: VehicleView) -> bool: return (v as AircraftView).parked)
	if units.size() > 1:
		return "%d von %d gelandet" % [landed.size(), units.size()] if landed else ""
	if not landed:
		return "" if units[0].health >= 1.0 else "Instandsetzung nur auf dem Heeresflugplatz"
	if units[0].health >= 1.0:
		return "Gelandet, startklar"
	return "Gelandet, Strommangel: Die Arbeit ruht" if not backed_up else "Gelandet, wird instand gesetzt"


## Vorrat an Täuschkörpern, leer ohne die Forschung
func _describe_flares(units: Array[VehicleView]) -> String:
	var sum := Vector2i.ZERO
	for unit in units:
		sum += flares.get(unit.id, Vector2i.ZERO)
	return "Täuschkörper: %d von %d Salven" % [sum.x, sum.y] if sum.y else ""


## Wo die ausgewählten Flugzeuge sind und wie viel sie noch unter den Flügeln haben
func _describe_sortie(units: Array[VehicleView]) -> String:
	var payload: int = units[0].type.payload
	if units.size() > 1:
		var ready := units.filter(func(v: VehicleView) -> bool: return (v as JetView).parked and v.cargo >= 1.0).size()
		var aloft := units.filter(func(v: VehicleView) -> bool: return not (v as JetView).parked).size()
		return "%d startklar, %d in der Luft" % [ready, aloft]
	var shots := roundi(units[0].cargo * payload)
	if not (units[0] as JetView).parked:
		return "In der Luft, %d von %d Schuss" % [shots, payload] if shots else "Leer geschossen, fliegt heim"
	return "Startklar, %d Schuss" % payload if shots == payload else "Wird beladen, %d von %d Schuss" % [shots, payload]


func _show_structure(structure: StructureView, plan: Dictionary) -> void:
	var complete := structure.is_complete()
	var annexes: Array = structure.type.annexes if complete else []
	var chosen: int = structure.state.annex_choice
	var products: PackedInt32Array = structure.state.products
	if _begin("%d %s %s %s %s %s %s" % [structure.id, complete, products, plan, chosen, structure.has_annex(), crews.has(structure.id)] + str(_offered_projects(structure))):
		_single.show()
		_group.hide()
		_introduce(portraits.structure(structure.kind), structure.type.name, "", 1)
		_sell.show()
		_sell.reset()
		# Zur Wahl stehen alle, bis einer bestellt ist. Der bleibt zu sehen, solange er wächst.
		var offered := range(annexes.size()).filter(func(i: int) -> bool: return chosen < 0 or i == chosen)
		if structure.has_annex():
			offered.clear()
		# Auch ohne sie bleibt jeder Knopf an seinem Platz und behält seine Taste.
		_set_columns(products.size() + structure.type.annexes.size())
		for kind in products:
			var type := unit_types[kind]
			var hint := Briefing.of_unit(type) + "\n\n[color=#a9b5a6]Umschalt: fünf bestellen · Rechtsklick: einen streichen[/color]"
			var button := _add_action(type, portraits.unit(kind), hint, -1, _produce.bind(kind))
			button.right_pressed.connect(func() -> void:
				var last := (_structure.state.queue as PackedInt32Array).rfind(kind)
				if last >= 0:
					cancel_requested.emit(last))
		if plan and not plan.is_complete:
			_add_pipeline(plan)
		for i: int in offered:
			var annex: Dictionary = annexes[i]
			var hint := Briefing.of_annex(annex)
			if chosen < 0:
				hint += "\n\n[color=#ffd58a]Nur ein Ausbau je Gebäude, die Wahl gilt für immer.[/color]"
			var button := _add_action({name = annex.name, cost = annex.cost if chosen < 0 else 0}, portraits.annex(structure.kind, i), hint, -1, extend_requested.emit.bind(i))
			_annex = button if chosen >= 0 else null
		for i: int in _offered_projects(structure):
			_add_project(i)
		if complete and structure.type.is_research_centre:
			_add_order(UpgradeCard.STAR, &"build_1", "[b]Entwicklung[/b]\nÖffnet die Entwicklungswege.", development_requested.emit)
		if crews.has(structure.id):
			_add_unload()
		_queue.visible = not products.is_empty()
	if structure.type.stands:
		# Bestellte Flugzeuge belegen ihren Platz schon.
		for i in products.size():
			_actions[i].problem = "" if structure.state.free_stands else "Alle Stellplätze sind belegt"
	_show_queue(structure)
	_show_crew(structure.id, structure.type.garrison if complete else 0)
	_sell.update(structure.state.refund, structure.state.alarm, complete)
	_details.text = _status(structure)
	_health.value = structure.health
	if _annex:
		_annex.progress = maxf(structure.state.annex, 0.001)
	for i in _projects:
		_projects[i].progress = maxf(structure.state.study_progress, 0.001) if structure.state.study == i else 0.0


## Die Warteschlange hat immer gleich viele Plätze, auch leere.
func _show_queue(structure: StructureView) -> void:
	if not _queue.visible:
		return
	var queue: PackedInt32Array = structure.state.queue
	if queue != _shown_queue or _queue.get_child_count() == 0:
		_shown_queue = queue
		_clear(_queue)
		for i in QUEUE_SLOTS:
			if i < queue.size():
				_add_queued(unit_types[queue[i]], queue[i], i)
			else:
				_queue.add_child(_empty_slot(QUEUE_SIZE))
		for i in (structure.state.products as PackedInt32Array).size():
			_actions[i].button.count = Array(queue).count(structure.state.products[i])
	# Mit Fließband entstehen die ersten beiden zugleich.
	var progress: PackedFloat32Array = structure.state.progress
	for i in progress.size():
		if i == 0 or progress[i] > 0.0:
			(_queue.get_child(i) as ActionButton).progress = maxf(progress[i], 0.001)


## Haus, in dem eigene Trupps sitzen
func _show_house(house: House) -> void:
	if _begin("Haus %d" % house.id):
		_single.show()
		_group.hide()
		_introduce(portraits.house(house.kind, house.form, house.style), house.type.name, "", 1)
		_add_unload()
	_show_crew(house.id, house.type.garrison)
	_details.text = "Besetzt: %d von %d\nDie Mauern schützen, bis sie einstürzen." % [_crew_of(house.id).size(), house.type.garrison]
	_health.value = house.health


## Was das Gebäude gerade leistet.
func _status(structure: StructureView) -> String:
	if structure.is_wooded():
		var trees: int = structure.state.trees
		return "Pioniere roden, noch %s" % ("1 Waldfeld" if trees == 1 else "%d Waldfelder" % trees)
	if not structure.is_complete():
		return "Im Bau"
	var type := structure.type
	var lines := PackedStringArray()
	if type.income:
		var connected: bool = structure.state.connected
		lines.append("Fördert %s/min" % Hud.format_number(type.piped_income if connected else type.income))
		lines.append("Pipeline in Betrieb" if connected else "Mit Pipeline: %s/min" % Hud.format_number(type.piped_income))
	if type.airdrop:
		lines.append("%s Nachschub je Flug" % Hud.format_number(type.airdrop))
		lines.append("Nächster Flug in %s" % Briefing.clock(ceili((1.0 - structure.state.waited) * type.airdrop_seconds)))
	if type.is_research_centre:
		lines.append("Gibt die Stufen 2 und 3 der Entwicklung frei")
	if type.stands:
		lines.append("%d von %d Stellplätzen belegt" % [type.stands - structure.state.free_stands, type.stands])
		lines.append("Belädt, betankt und repariert Flugzeuge" if not power_short else "Strommangel: Niemand wird beladen")
	if type.pads:
		lines.append("%d von %d Landeplätzen belegt" % [type.pads - structure.state.free_pads, type.pads])
	if type.garrison:
		var manned := _crew_of(structure.id).size()
		lines.append("Besetzt: %d von %d" % [manned, type.garrison] if manned else "Unbesetzt. Rechtsklick mit einem Trupp besetzt ihn.")
	var care := structure.care()
	if type.pads:
		lines.append("Repariert, wer hier landet" if backed_up else "Strommangel: Die Arbeit ruht")
	if care:
		lines.append(Briefing.of_care(care))
	if structure.has_annex() and not care:
		lines.append("%s: %s" % [structure.planned_annex().name, ", ".join(Briefing.of_perks(structure.planned_annex()))])
	if not backed_up and care:
		lines.append("Strommangel: Die Arbeit ruht")
	elif power_short and (type.income or type.airdrop):
		lines.append("Strommangel bremst die Arbeit")
	else:
		var power: int = structure.state.power
		if power:
			lines.append("%s %d Strom" % ["Erzeugt" if power > 0 else "Braucht", absi(power)])
	return "\n".join(lines)


## Forschungen, die dieses Gebäude der Nation des Spielers anbietet
func _offered_projects(structure: StructureView) -> Array:
	if not structure.is_complete():
		return []
	return range(project_types.size()).filter(func(i: int) -> bool:
		return structure.kind in project_types[i].structures and i < project_states.size() and project_states[i] != "foreign")


func _add_project(index: int) -> void:
	var type := project_types[index]
	var button := ActionButton.new(Vector2(150.0, PROJECT_HEIGHT))
	button.symbol = PROJECT_ICONS[type.id]
	button.title = type.name
	button.set_key(PROJECT_KEYS[_projects.size()])
	button.pressed.connect(func() -> void:
		if _structure.state.study == index:
			project_cancelled.emit()
		else:
			project_requested.emit(index))
	button.right_pressed.connect(func() -> void:
		if _structure.state.study == index:
			project_cancelled.emit())
	_orders.add_child(button)
	_projects[index] = button


## Welche Forschung gerade möglich ist, und warum eine andere nicht.
func _update_projects(supplies: int) -> void:
	for index in _projects:
		var type := project_types[index]
		var button := _projects[index]
		var hint := Briefing.of_project(type, faction)
		var problem := ""
		var is_mine: bool = _structure.state.study == index
		var is_done := project_states[index] == "done"
		if is_done:
			hint += "\n\n[color=#9fd08a]Erforscht[/color]"
		elif is_mine:
			hint += "\n\n[color=#a9b5a6]Klick bricht ab, der Preis kommt zurück.[/color]"
		elif project_states[index] == "running":
			problem = "Läuft schon in einem anderen Gebäude"
		elif _structure.state.study >= 0:
			problem = "Hier wird schon geforscht"
		elif type.cost > supplies:
			problem = "Zu wenig Nachschub"
		if problem:
			hint += "\n\n[color=#ff8a70]%s[/color]" % problem
		button.lit = is_done
		button.cost = 0 if is_done or is_mine else type.cost
		button.update(false, type.cost <= supplies or is_done or is_mine)
		button.disabled = is_done or not problem.is_empty()
		if button.tooltip_text != hint:
			button.tooltip_text = hint


## Knopf, der einen Förderturm anschließt oder seine Pipeline flickt.
func _add_pipeline(plan: Dictionary) -> void:
	var kind := structure_types.find_custom(func(type: Dictionary) -> bool: return type.form == "pipeline")
	var title := "Pipeline verlegen"
	var about := "Führt zum nächsten Nachschubzentrum. Ein Pionier verlegt sie Stück für Stück. Der Gegner kann sie unterbrechen."
	if plan.is_repair and plan.cost:
		title = "Pipeline flicken"
		about = "Ersetzt, was fehlt, und schickt einen Pionier hin."
	elif plan.is_repair:
		title = "Pionier schicken"
		about = "Schickt einen Pionier zu den Stücken, die noch nicht fertig oder beschädigt sind."
	var hint := "[b]%s[/b]\n%s" % [title, about]
	_add_action({name = title, cost = plan.cost}, portraits.structure(kind), hint, -1, pipeline_requested.emit)
	_actions[-1].problem = plan.problem


## Wer in diesem Fahrzeug oder Bunker sitzt
func _crew_of(carrier: int) -> Array:
	return crews.get(carrier, [])


## Ein Knopf je Trupp an Bord mit seinem Zustand, dahinter die freien Plätze. Ohne Plätze bleibt die Reihe weg.
func _show_crew(carrier: int, seats: int) -> void:
	var crew := _crew_of(carrier)
	var wanted := [carrier, seats] + crew.map(func(squad: VehicleView) -> int: return squad.id)
	if wanted != _shown_crew:
		_shown_crew = wanted
		_clear(_seats)
		_crew.clear()
		_seats.visible = seats > 0
		for squad: VehicleView in crew:
			var button := ActionButton.new(MEMBER_SIZE)
			button.picture = portraits.unit(squad.kind)
			button.pressed.connect(alight_requested.emit.bind(squad.id))
			_seats.add_child(button)
			_crew[squad.id] = button
		for i in seats - crew.size():
			_seats.add_child(_empty_slot(MEMBER_SIZE))
		_settle.call_deferred()
	for squad: VehicleView in crew:
		_crew[squad.id].health = squad.health
		_crew[squad.id].tooltip_text = "[b]%s[/b]\nZustand %d %%\nKlick: Nur dieser Trupp steigt aus" % [squad.type.name, ceili(squad.health * 100.0)]


func _empty_slot(area: Vector2) -> Panel:
	var slot := Panel.new()
	slot.custom_minimum_size = area
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color(1.0, 1.0, 1.0, 0.03)
	frame.border_color = Color(0.75, 0.88, 0.72, 0.28)
	frame.set_border_width_all(1)
	slot.add_theme_stylebox_override("panel", frame)
	return slot


func _add_unload() -> void:
	_add_order(preload("res://assets/icons/unload.svg"), &"unload", "[b]Aussteigen[/b]\nAlle steigen aus und bleiben in der Nähe. Ein Klick auf einen Trupp schickt nur diesen hinaus.", unload_requested.emit)


func _produce(kind: int) -> void:
	for i in 5 if Input.is_key_pressed(KEY_SHIFT) else 1:
		produce_requested.emit(kind)


## Räumt für eine neue Anzeige auf. Liefert `false`, wenn schon das Richtige zu sehen ist.
func _begin(description: String) -> bool:
	if description == _shown:
		return false
	_shown = description
	_annex = null
	_smoke = null
	_projects.clear()
	_habits.clear()
	_missions.clear()
	_sell.hide()
	_tabs.hide()
	_queue.hide()
	_actions.clear()
	_members.clear()
	for row: Control in [_tabs, _buttons, _queue, _orders, _group]:
		_clear(row)
	_settle.call_deferred()
	return true


func _clear(row: Control) -> void:
	for child in row.get_children():
		row.remove_child(child)
		child.queue_free()


## Reiter über dem Baumenü.
func _add_tabs() -> void:
	_tabs.show()
	for group in TABS:
		var tab := Button.new()
		tab.text = TABS[group]
		tab.toggle_mode = true
		tab.button_pressed = group == _tab
		tab.focus_mode = Control.FOCUS_NONE
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.add_theme_font_override("font", ActionButton.BOLD)
		tab.add_theme_font_size_override("font_size", 15)
		tab.pressed.connect(show_tab.bind(group))
		if group == TABS.keys()[(TABS.keys().find(_tab) + 1) % TABS.size()]:
			tab.shortcut = Keys.shortcut(&"next_tab")
			tab.shortcut_in_tooltip = false
			tab.text += "  [%s]" % Keys.label(&"next_tab")
		_tabs.add_child(tab)


## Die Tasten liegen jetzt woanders.
func refresh_keys() -> void:
	_sell.refresh_key()
	_shown = ""


func show_tab(group: String) -> void:
	_tab = group
	# Auch ein Klick auf den offenen Reiter baut die Knöpfe neu auf, sonst wirkte er wie losgelassen.
	_shown = ""


func _set_columns(count: int) -> void:
	_buttons.columns = 4 if count <= 8 else 5
	_buttons.visible = count > 0


func _introduce(picture: Texture2D, title: String, details: String, count: int) -> void:
	_portrait.texture = picture
	_summary.text = title
	_details.text = details
	_count.text = "×%d" % count
	_count.visible = count > 1


func _add_action(type: Dictionary, picture: Texture2D, hint: String, requires: int, pressed: Callable) -> ActionButton:
	_buttons.show()
	var gaps := _buttons.get_theme_constant("h_separation") * (_buttons.columns - 1)
	var button := ActionButton.new(Vector2(floorf((WIDTH - gaps) / _buttons.columns), ACTION_HEIGHT))
	button.picture = picture
	button.title = type.name
	button.cost = type.cost
	button.pressed.connect(pressed)
	@warning_ignore("integer_division")
	var row := _actions.size() / _buttons.columns
	if row < ACTION_KEYS.size():
		button.set_key(ACTION_KEYS[row][_actions.size() % _buttons.columns])
	_buttons.add_child(button)
	_actions.append({button = button, cost = type.cost, requires = requires, hint = hint, problem = ""})
	return button


func _add_order(symbol: Texture2D, key: StringName, hint: String, pressed: Callable) -> ActionButton:
	var button := ActionButton.new(ORDER_SIZE)
	button.symbol = symbol
	button.tooltip_text = hint
	button.pressed.connect(pressed)
	if key:
		button.set_key(key)
	_orders.add_child(button)
	return button


## Alle Befehle an Einheiten. Kampfeinheiten und Pioniere haben eigene.
func _add_orders(armed: bool, builds: bool) -> void:
	if armed:
		_add_mission(Commander.Mission.ATTACK, preload("res://assets/icons/attack.svg"), &"order_attack_move",
			"[b]Angriffsmarsch[/b]\nFährt los und greift unterwegs alles an.")
	_add_order(preload("res://assets/icons/stop.svg"), &"order_stop", "[b]Halt[/b]\nBricht den laufenden Befehl ab und vergisst alle Wegpunkte.", stop_requested.emit)
	if armed:
		_add_habit(RtsSimulation.HOLDS, preload("res://assets/icons/hold.svg"), &"hold",
			"[b]Position halten[/b]\nBleibt auf ihrem Platz, auch wenn nebenan geschossen wird. Ohne diesen Befehl eilt sie Nachbarn zu Hilfe und kehrt danach zurück. Flugzeuge auf dem Horst starten damit nicht mehr von selbst.")
		_add_habit(RtsSimulation.HOLDS_FIRE, preload("res://assets/icons/hold_fire.svg"), &"hold_fire",
			"[b]Feuer einstellen[/b]\nSchießt nur noch auf Ziele, die du anklickst. So bleibt sie im Wald unentdeckt.")
	_add_mission(Commander.Mission.PATROL, preload("res://assets/icons/patrol.svg"), &"patrol",
		"[b]Patrouille[/b]\nPendelt zwischen hier und dem angeklickten Ort und bekämpft unterwegs alles. Mit Umschalt kommen weitere Punkte dazu. Flugzeuge kreisen dort und fliegen nach jedem Beladen wieder hin.")
	_add_mission(Commander.Mission.ESCORT, preload("res://assets/icons/escort.svg"), &"escort",
		"[b]Begleiten[/b]\nBleibt bei der angeklickten eigenen Einheit und verteidigt sie.")
	_add_order(preload("res://assets/icons/retreat.svg"), &"retreat",
		"[b]Rückzug[/b]\nFährt ohne anzuhalten zur nächsten Werkstatt, Trupps zum Lazarett. Gibt es keines, geht es zur Kommandozentrale. Flugzeuge kehren auf ihren Fliegerhorst zurück.", retreat_requested.emit)
	if builds:
		_add_habit(RtsSimulation.TENDS, preload("res://assets/icons/work.svg"), &"tend",
			"[b]Auto-Reparatur[/b]\nWer nichts zu tun hat, bessert beschädigte Gebäude im Umkreis von 90 m aus und kehrt dann zurück. Beschossene Gebäude warten, bis es zehn Sekunden ruhig ist.")


func _add_habit(habit: int, symbol: Texture2D, key: StringName, hint: String) -> void:
	_habits[habit] = _add_order(symbol, key, hint, func() -> void: habit_requested.emit(habit, not _habits[habit].lit))


func _add_mission(waiting: Commander.Mission, symbol: Texture2D, key: StringName, hint: String) -> void:
	_missions[waiting] = _add_order(symbol, key, hint, mission_requested.emit.bind(waiting))


func _add_member(kind: int, count: int) -> void:
	var button := ActionButton.new(MEMBER_SIZE)
	button.picture = portraits.unit(kind)
	button.count = count
	button.tooltip_text = "[b]%s[/b]\nKlick: nur diese auswählen" % unit_types[kind].name
	button.pressed.connect(narrow_requested.emit.bind(kind))
	_group.add_child(button)
	_members[kind] = button


func _add_queued(type: Dictionary, kind: int, index: int) -> void:
	var button := ActionButton.new(QUEUE_SIZE)
	button.picture = portraits.unit(kind)
	button.tooltip_text = "[b]%s[/b]\nKlick streicht den Auftrag" % type.name
	button.pressed.connect(cancel_requested.emit.bind(index))
	_queue.add_child(button)
