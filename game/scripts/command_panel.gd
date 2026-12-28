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
signal extend_requested
signal development_requested
signal attack_move_requested
signal stop_requested
## Nur noch Einheiten dieses Typs auswählen.
signal narrow_requested(kind: int)

## Zwei Reihen wie auf der Tastatur, je nach Zahl der Knöpfe mit vier oder fünf Spalten
const ACTION_KEYS: Array = [[KEY_C, KEY_V, KEY_B, KEY_N, KEY_M], [KEY_G, KEY_H, KEY_J, KEY_K, KEY_L]]
const QUEUE_SIZE := Vector2(58, 44)
## Reiter im Baumenü: `group` in `RtsSimulation.structure_types` und Aufschrift.
const TABS: Dictionary[String, String] = {"economy": "Wirtschaft", "military": "Militär"}
## Wechselt zum anderen Reiter.
const TAB_KEY := KEY_N

var unit_types: Array[Dictionary] = []
var structure_types: Array[Dictionary] = []
## Aus `RtsSimulation.ranks`
var ranks: Array[Dictionary] = []
var portraits: Portraits
## Bei zu wenig Strom arbeiten die Gebäude langsamer.
var power_short := false

## Beschreibt, was gerade angezeigt wird. Ändert es sich nicht, bleiben die Knöpfe stehen.
var _shown := ""
## Je Knopf: `button`, `cost`, `requires` (Gebäudetyp oder -1), `hint` und `problem`, falls ihn sonst
## etwas sperrt.
var _actions: Array[Dictionary] = []
var _tab: String = TABS.keys()[0]
## Knopf eines Anbaus, der gerade entsteht.
var _annex: ActionButton
## Knöpfe der ausgewählten Typen, wenn es mehrere sind.
var _members: Dictionary[int, ActionButton] = {}

@onready var _portrait: TextureRect = %Portrait
@onready var _count: Label = %Count
@onready var _summary: Label = %Summary
@onready var _details: Label = %Details
@onready var _health: ProgressBar = %Health
@onready var _single: Control = %Single
@onready var _group: GridContainer = %Group
@onready var _buttons: GridContainer = %Actions
@onready var _tabs: HBoxContainer = %Tabs
@onready var _orders: VBoxContainer = %Orders
@onready var _queue: HBoxContainer = %Queue


## `plan` stammt bei einem Förderturm aus `RtsSimulation.pipeline_plan`, sonst ist er leer.
func show_selection(units: Array[VehicleView], structure: StructureView, plan := {}) -> void:
	visible = structure != null or not units.is_empty()
	if structure:
		_show_structure(structure, plan)
	elif units:
		_show_units(units)
	else:
		_shown = ""


## Sperrt, was zu teuer ist oder noch ein anderes Gebäude braucht.
func update_actions(supplies: int, has_structure: Callable) -> void:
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
	var rank := units[0].rank if units.size() == 1 else 0
	if _begin("%s %d %s" % [counts, rank, _tab]):
		_single.visible = counts.size() == 1
		_group.visible = counts.size() > 1
		if counts.size() == 1:
			var type := units[0].type
			var weapon := "%s, %d m" % [type.weapon, type.range] if type.armed else "unbewaffnet"
			var details := "%s\n%s" % [type.role, weapon]
			if rank > 0:
				details += "\n%s: %s" % [ranks[rank - 1].name, ", ".join(ranks[rank - 1].effects)]
			_introduce(portraits.unit(units[0].kind), type.name, details, units.size())
		else:
			for kind in counts:
				_add_member(kind, counts[kind])
		if units.any(func(v: VehicleView) -> bool: return v.type.armed):
			_add_order(preload("res://assets/icons/attack.svg"), KEY_F, "[b]Angriffsmarsch[/b]\nFährt los und greift unterwegs alles an.", attack_move_requested.emit)
		_add_order(preload("res://assets/icons/stop.svg"), KEY_X, "[b]Halt[/b]\nBricht den laufenden Befehl ab.", stop_requested.emit)
		if units.any(func(v: VehicleView) -> bool: return v.type.builds):
			_add_tabs()
			var offered := range(structure_types.size()).filter(func(kind: int) -> bool:
				return structure_types[kind].group == _tab and not structure_types[kind].is_pipeline)
			_buttons.columns = 3
			for kind: int in offered:
				var type := structure_types[kind]
				_add_action(type, portraits.structure(kind), Briefing.of_structure(type), type.requires, build_requested.emit.bind(kind))
	if counts.size() == 1:
		_health.value = healths.values()[0] / units.size()
	for kind in _members:
		_members[kind].health = healths[kind] / counts[kind]


func _show_structure(structure: StructureView, plan: Dictionary) -> void:
	var queue: PackedInt32Array = structure.state.queue
	var complete := structure.is_complete()
	var annex: Dictionary = structure.type.annex
	var extending: bool = structure.state.annex >= 0.0 and structure.state.annex < 1.0
	if _begin("%d %s %s %s %s %s" % [structure.id, complete, queue, plan, extending, structure.has_annex()]):
		_single.show()
		_group.hide()
		_introduce(portraits.structure(structure.kind), structure.type.name, "", 1)
		var offers_annex := complete and not annex.is_empty() and not structure.has_annex()
		_set_columns(structure.state.products.size() + int(offers_annex))
		for kind: int in structure.state.products:
			var type := unit_types[kind]
			var hint := Briefing.of_unit(type) + "\n\n[color=#a9b5a6]Umschalt: fünf bestellen · Rechtsklick: einen streichen[/color]"
			var button := _add_action(type, portraits.unit(kind), hint, -1, _produce.bind(kind))
			button.count = Array(queue).count(kind)
			button.right_pressed.connect(func() -> void:
				if queue.has(kind):
					cancel_requested.emit(queue.rfind(kind)))
		if plan and not plan.is_complete:
			_add_pipeline(plan)
		if offers_annex:
			var button := _add_action({name = annex.name, cost = 0 if extending else annex.cost}, portraits.annex(structure.kind), Briefing.of_annex(annex), -1, extend_requested.emit)
			_annex = button if extending else null
		if complete and structure.type.is_research_centre:
			_add_order(UpgradeCard.STAR, KEY_C, "[b]Entwicklung[/b]\nÖffnet die Entwicklungswege.", development_requested.emit)
		_add_order(preload("res://assets/icons/sell.svg"), KEY_DELETE,
			"[b]%s[/b]\n%s" % (["Verkaufen", "Bringt die Hälfte des Preises."] if complete else ["Bau abbrechen", "Bringt den vollen Preis zurück."]),
			sell_requested.emit)
		for i in queue.size():
			_add_queued(unit_types[queue[i]], queue[i], i)
	_details.text = _status(structure)
	_health.value = structure.health
	if _annex:
		_annex.progress = maxf(structure.state.annex, 0.001)
	if _queue.get_child_count() > 0:
		(_queue.get_child(0) as ActionButton).progress = maxf(structure.state.progress, 0.001)


## Was das Gebäude gerade leistet.
func _status(structure: StructureView) -> String:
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
	var care := structure.care()
	if care:
		lines.append(Briefing.of_care(care))
	if power_short and care:
		lines.append("Strommangel: Die Arbeit ruht")
	elif power_short and (type.income or type.airdrop):
		lines.append("Strommangel bremst die Arbeit")
	else:
		var power: int = type.power + (type.annex.power if structure.state.annex >= 0.0 else 0)
		if power:
			lines.append("%s %d Strom" % ["Erzeugt" if power > 0 else "Braucht", absi(power)])
	return "\n".join(lines)


## Knopf, der einen Förderturm anschließt oder seine Pipeline flickt.
func _add_pipeline(plan: Dictionary) -> void:
	var kind := structure_types.find_custom(func(type: Dictionary) -> bool: return type.is_pipeline)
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


func _produce(kind: int) -> void:
	for i in 5 if Input.is_key_pressed(KEY_SHIFT) else 1:
		produce_requested.emit(kind)


## Räumt für eine neue Anzeige auf. Liefert `false`, wenn schon das Richtige zu sehen ist.
func _begin(description: String) -> bool:
	if description == _shown:
		return false
	_shown = description
	_annex = null
	_tabs.hide()
	_actions.clear()
	_members.clear()
	for child in _tabs.get_children() + _buttons.get_children() + _queue.get_children() + _orders.get_children() + _group.get_children():
		child.get_parent().remove_child(child)
		child.queue_free()
	# Damit das Feld wieder auf seinen Inhalt schrumpft
	reset_size.call_deferred()
	return true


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
		if group != _tab:
			var event := InputEventKey.new()
			event.physical_keycode = TAB_KEY
			tab.shortcut = Shortcut.new()
			tab.shortcut.events = [event]
			tab.shortcut_in_tooltip = false
			tab.text += "  [%s]" % ActionButton.key_name(TAB_KEY)
		_tabs.add_child(tab)


func show_tab(group: String) -> void:
	_tab = group
	# Auch ein Klick auf den offenen Reiter baut die Knöpfe neu auf, sonst wirkte er wie losgelassen.
	_shown = ""


func _set_columns(count: int) -> void:
	_buttons.columns = 4 if count <= 8 else 5


func _introduce(picture: Texture2D, title: String, details: String, count: int) -> void:
	_portrait.texture = picture
	_summary.text = title
	_details.text = details
	_count.text = "×%d" % count
	_count.visible = count > 1


func _add_action(type: Dictionary, picture: Texture2D, hint: String, requires: int, pressed: Callable) -> ActionButton:
	var button := ActionButton.new()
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


func _add_order(symbol: Texture2D, key: Key, hint: String, pressed: Callable) -> void:
	var button := ActionButton.new(Vector2(54, 54))
	button.symbol = symbol
	button.tooltip_text = hint
	button.pressed.connect(pressed)
	button.set_key(key)
	_orders.add_child(button)


func _add_member(kind: int, count: int) -> void:
	var button := ActionButton.new(Vector2(96, 72))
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
