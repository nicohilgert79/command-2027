# SPDX-License-Identifier: GPL-3.0-or-later
class_name Handbook
extends PanelContainer
## Feldhandbuch: Nachschlagen von Einheiten, Gebäuden, Gelände und Befehlen ohne Internet. Alle Zahlen
## stammen aus den Spieldaten.

signal closed

const SIZE := Vector2(1290, 800)
const LIST_WIDTH := 330.0
const PICTURE := Vector2(380, 285)
const CELL := Vector2(83, 36)
const MUTED := "#a9b5a6"
const GOOD := "#9fd08a"
const BAD := "#e59a7f"
const TABS: Array[String] = ["Einheiten", "Gebäude", "Gelände", "Befehle", "Wer schlägt wen"]
enum Tab { UNITS, STRUCTURES, GROUNDS, ORDERS, DUELS }
## Ab diesem Verhältnis der Zeiten gilt ein Duell als entschieden.
const CLEAR_WIN := 1.4
## Rollen, die in der Übersicht stehen, in dieser Reihenfolge
const FIGHTERS: Array[String] = ["main_battle_tank", "infantry_fighting_vehicle", "scout_vehicle", "artillery", "air_defence", "infantry", "anti_tank_team", "attack_drone_team", "attack_helicopter", "combat_drone"]
const TARGETS: Array[String] = ["engineer", "supply_truck", "drone_team", "recon_drone"]

## Befehle nach Themen: Taste oder Maustaste und was geschieht. Statt einer Aktion aus `Keys` oder mehrerer
## steht dort die Beschriftung ihrer Taste, statt `{klick}` die Maustaste für Befehle.
const ORDERS: Array[Dictionary] = [
	{title = "Auswählen", lines = [
		["Linksklick, Rahmen", "Einheiten oder ein Gebäude auswählen, mit Umschalt dazu oder weg"],
		["Doppelklick", "Alle sichtbaren Einheiten dieses Typs"],
		[&"select_all", "Alle Kampfeinheiten außer Flugzeugen"],
		[&"select_wings", "Alle Flugzeuge"],
		[&"next_idle", "Nächster untätiger Arbeiter"],
		["Strg + 1 bis 9", "Auswahl als Gruppe merken"],
		["1 bis 9", "Gruppe wählen, zweimal kurz: hinspringen"],
	]},
	{title = "Führen", lines = [
		["{klick}", "Bewegen, angreifen, Nachschub holen, weiterbauen, reparieren – je nach Ziel. Der Mauszeiger zeigt vorher, was geschieht"],
		["Strg + Klick", "Beliebigen Punkt beschießen, etwa ein Waldstück, in dem du jemanden vermutest. Endet mit dem nächsten Befehl"],
		["Linie am Boden", "Schussfeld der gewählten Stellung, bei einer einzelnen Einheit mit gedrückter Strg-Taste. Häuser und Felsen halten Schüsse auf"],
		[&"order_attack_move", "Angriffsmarsch: unterwegs alles bekämpfen, was auftaucht. Ein Klick auf einen Gegner greift genau diesen an"],
		["Umschalt + {klick}", "Wegpunkt: erst dorthin, wenn alles andere erledigt ist. Geht auch auf Gegner und beim Angriffsmarsch"],
		[&"order_stop", "Halt: laufenden Befehl abbrechen und Wegpunkte vergessen"],
		[&"hold", "Position halten: Einheiten bleiben stehen, statt beschossenen Nachbarn zu helfen"],
		[&"hold_fire", "Feuer einstellen: nur noch auf Ziele schießen, die du anklickst"],
		[&"patrol", "Patrouille zwischen hier und dem angeklickten Ort, mit Umschalt über mehrere Punkte"],
		[&"escort", "Begleiten: danach die eigene Einheit anklicken, die Schutz braucht"],
		[&"smoke", "Nebelwand: Panzer und Schützenpanzer verschwinden für zwölf Sekunden im Rauch"],
		[&"retreat", "Rückzug zur nächsten Werkstatt, Trupps zum Lazarett, Flugzeuge auf ihren Horst"],
		["Flugzeuge auf ein Gebäude", "Sie laden auf dem Horst nach und fliegen es wieder an, bis es zerstört ist. Halt oder Rückzug beendet das"],
		["{klick} auf den Fliegerhorst", "Gewählte Flugzeuge kehren zurück und landen"],
		[&"tend", "Auto-Reparatur der gewählten Pioniere ein- und ausschalten"],
		["{klick} auf Krankenhaus, Funkturm, Raffinerie, Bahnhof", "Gewählte Trupps besetzen es. Das dauert zehn Sekunden, und kein Gegner darf danebenstehen"],
		["{klick} auf Haus, Bunker oder Schützenpanzer", "Gewählte Trupps besetzen es oder steigen ein"],
		[&"unload", "Aussteigen, wenn das Haus, der Bunker oder das Fahrzeug gewählt ist"],
	]},
	{title = "Bauen und bestellen", lines = [
		["Pionier wählen", "Unten ein Gebäude anklicken, dann den Platz. Umschalt: mehrere nacheinander"],
		[&"rotate", "Gebäude vor dem Absetzen drehen, oder mit gedrückter Maustaste ziehen"],
		["Graben, Panzersperre, Schneise", "Mit gedrückter Maustaste ziehen. Grün entsteht, rot geht nicht"],
		["Bauplatz im Wald", "Pioniere fällen zuerst die Bäume. Neben dem Mauszeiger steht, wie lange das dauert"],
		[[&"project_1", &"project_2"], "Forschung im gewählten Gebäude beginnen oder abbrechen"],
		["Umschalt + Klick", "Fünf Einheiten auf einmal bestellen"],
		["Rechtsklick auf das Bild", "Einen Auftrag streichen"],
		["{klick} ins Gelände", "Sammelpunkt des gewählten Werks"],
		[&"sell", "Gewähltes Gebäude verkaufen. Der erste Druck fragt nach, der zweite verkauft. Geht nicht unter Beschuss."],
	]},
	{title = "Entwicklung und Schläge", lines = [
		[&"development", "Entwicklung öffnen, bezahlt mit Punkten für zerstörte Gegner"],
		[[&"strike_1", &"strike_2", &"strike_3", &"strike_4"], "Schlag auslösen, danach das Ziel anklicken. Die Knöpfe dafür erscheinen rechts"],
	]},
	{title = "Mit anderen Menschen", lines = [
		["Enter", "Den Verbündeten schreiben, ohne menschliche Verbündete allen"],
		["Umschalt + Enter", "Allen schreiben"],
		["Alt + Klick", "Verbündeten eine Stelle zeigen, im Gelände oder auf der Übersichtskarte"],
		["Esc", "Menü. Die Partie läuft weiter, anhalten lässt sie sich dort für alle"],
	]},
	{title = "Kamera", lines = [
		[[&"camera_up", &"camera_left", &"camera_down", &"camera_right"], "Verschieben, ebenso mit den Pfeiltasten, am Bildschirmrand oder mit gedrückter mittlerer Maustaste"],
		[[&"camera_turn_left", &"camera_turn_right"], "Drehen"],
		["Mausrad", "Näher und weiter"],
		["Übersichtskarte", "Linksklick springt hin, Rechtsklick befiehlt"],
		[&"show_alarm", "Zum letzten Angriff springen"],
	]},
	{title = "Spiel", lines = [
		["Esc", "Pause und Menü"],
		[[&"quick_save", &"quick_load"], "Schnell speichern, diesen Stand laden"],
		[&"players", "Wer mitspielt. Hier schenkst du Verbündeten Nachschub"],
		[&"handbook", "Dieses Handbuch. Ist etwas ausgewählt, schlägt es dessen Seite auf."],
		[[&"slower", &"faster"], "Spieltempo senken und erhöhen"],
		["Zeitleiste der Auswertung", "Springt in die Wiederholung, kurz vor das Ereignis. In der Wiederholung springt der Balken unten vor und zurück"],
		["Alt + Enter", "Vollbild"],
	]},
]

## Befehle gibt die linke Maustaste.
var left_orders := false
var simulation: RtsSimulation
var portraits: Portraits
var unit_types: Array[Dictionary] = []
var structure_types: Array[Dictionary] = []
var project_types: Array[Dictionary] = []
var landmark_types: Array[Dictionary] = []

var _tab := Tab.UNITS
var _faction := 0
## Fraktion, gegen die verglichen wird
var _rival := 3
## Je Reiter der zuletzt aufgeschlagene Eintrag
var _chosen: Dictionary[int, int] = {}
var _tab_buttons: Array[Button] = []
var _faction_choice := OptionButton.new()
var _list := VBoxContainer.new()
var _list_side := VBoxContainer.new()
var _page := VBoxContainer.new()
var _scroll := ScrollContainer.new()


func _init() -> void:
	custom_minimum_size = SIZE
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	var lines := VBoxContainer.new()
	lines.add_theme_constant_override("separation", 12)
	add_child(lines)
	lines.add_child(_header())
	var halves := HBoxContainer.new()
	halves.size_flags_vertical = Control.SIZE_EXPAND_FILL
	halves.add_theme_constant_override("separation", 18)
	lines.add_child(halves)
	_list_side.custom_minimum_size.x = LIST_WIDTH
	_list_side.add_child(_faction_choice)
	_faction_choice.focus_mode = Control.FOCUS_NONE
	_faction_choice.item_selected.connect(func(index: int) -> void:
		_choose_faction(index))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)
	_list_side.add_child(scroll)
	halves.add_child(_list_side)
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page.add_theme_constant_override("separation", 12)
	_scroll.add_child(_page)
	halves.add_child(_scroll)
	hide()


func _header() -> Control:
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	var title := Label.new()
	title.text = "Feldhandbuch"
	title.add_theme_font_override("font", ActionButton.BOLD)
	title.add_theme_font_size_override("font_size", 28)
	title.custom_minimum_size.x = LIST_WIDTH + 12.0
	header.add_child(title)
	var group := ButtonGroup.new()
	for tab in TABS.size():
		var button := Button.new()
		button.text = TABS[tab]
		button.toggle_mode = true
		button.button_group = group
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(130, 38)
		button.pressed.connect(func() -> void: _turn_to(tab))
		header.add_child(button)
		_tab_buttons.append(button)
	var space := Control.new()
	space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(space)
	var close_button := Button.new()
	close_button.text = "Schließen  [Esc]"
	close_button.focus_mode = Control.FOCUS_NONE
	close_button.pressed.connect(close)
	header.add_child(close_button)
	return header


## `faction` ist die Fraktion des Spielers, `rival` die seines Gegners.
func open(faction: int, rival: int) -> void:
	_faction = faction
	_rival = rival
	if _faction_choice.item_count == 0:
		var names := simulation.faction_names()
		for i in names.size():
			_faction_choice.add_icon_item(Briefing.FACTIONS[i].flag, names[i])
			_faction_choice.add_theme_constant_override("icon_max_width", 26)
	show()
	_turn_to(_tab)


## Schlägt die Seite einer Einheit auf.
func open_unit(kind: int, rival: int) -> void:
	_tab = Tab.UNITS
	_chosen[_tab] = kind
	open(unit_types[kind].faction, rival)


func open_structure(kind: int, faction: int, rival: int) -> void:
	_tab = Tab.STRUCTURES
	_chosen[_tab] = kind
	open(faction, rival)


func close() -> void:
	hide()
	closed.emit()


func _choose_faction(faction: int) -> void:
	# Beim Wechsel bleibt es bei derselben Rolle.
	if _tab == Tab.UNITS and _chosen.has(_tab):
		_chosen[_tab] = _counterpart(_chosen[_tab], faction)
	_faction = faction
	_turn_to(_tab)


func _counterpart(kind: int, faction: int) -> int:
	for other in unit_types.size():
		if unit_types[other].faction == faction and unit_types[other].category == unit_types[kind].category:
			return other
	return _of_faction(faction)[0]


func _of_faction(faction: int) -> Array:
	return range(unit_types.size()).filter(func(kind: int) -> bool: return unit_types[kind].faction == faction)


func _turn_to(tab: Tab) -> void:
	_tab = tab
	_tab_buttons[tab].button_pressed = true
	_faction_choice.select(_faction)
	_faction_choice.visible = tab == Tab.UNITS or tab == Tab.GROUNDS
	_list_side.visible = tab in [Tab.UNITS, Tab.STRUCTURES, Tab.GROUNDS]
	_empty(_list)
	var entries: Array = []
	match tab:
		Tab.UNITS:
			entries = _of_faction(_faction)
			for kind: int in entries:
				_add_entry(kind, unit_types[kind].name, unit_types[kind].role, portraits.unit(kind))
		Tab.STRUCTURES:
			# Hinter den eigenen Gebäuden stehen die zivilen.
			entries = range(structure_types.size() + landmark_types.size())
			for kind: int in entries:
				if kind < structure_types.size():
					var type := structure_types[kind]
					_add_entry(kind, type.name, CommandPanel.TABS[type.group] if type.form != "pipeline" else "Wirtschaft", portraits.structure(kind))
				else:
					var landmark := kind - structure_types.size()
					_add_entry(kind, landmark_types[landmark].name, "Zivil", portraits.landmark(landmark))
		Tab.GROUNDS:
			var grounds := simulation.grounds()
			entries = range(grounds.size())
			for i: int in entries:
				_add_entry(i, grounds[i].name, "", null)
	if entries and not entries.has(_chosen.get(tab, -1)):
		_chosen[tab] = entries[0]
	_show_page()


func _add_entry(index: int, title: String, note: String, picture: Texture2D) -> void:
	var button := HandbookEntry.new(title, note, picture)
	button.pressed.connect(func() -> void:
		_chosen[_tab] = index
		_show_page())
	button.set_meta("index", index)
	_list.add_child(button)


func _show_page() -> void:
	_empty(_page)
	_scroll.scroll_vertical = 0
	for entry: HandbookEntry in _list.get_children():
		entry.chosen = entry.get_meta("index") == _chosen.get(_tab, -1)
	match _tab:
		Tab.UNITS:
			_show_unit(_chosen[_tab])
		Tab.STRUCTURES:
			if _chosen[_tab] < structure_types.size():
				_show_structure(_chosen[_tab])
			else:
				_show_landmark(_chosen[_tab] - structure_types.size())
		Tab.GROUNDS:
			_show_ground(_chosen[_tab])
		Tab.ORDERS:
			_show_orders()
		Tab.DUELS:
			_show_duels()


func _show_unit(kind: int) -> void:
	var type := unit_types[kind]
	var notes: Dictionary = Briefing.ROLES[type.category]
	var facts: Array[Array] = [["Preis", Hud.format_number(type.cost)], ["Bauzeit", "%d s" % type.seconds], ["Trefferpunkte", Hud.format_number(type.hit_points)],
		["Tempo", "%d m/s" % roundi(type.speed)], ["Sichtweite", "%d m" % type.sight if type.blind_sight <= 0.0 else "%d m, ohne Drohne %d m" % [roundi(type.sight), roundi(type.blind_sight)]]]
	if type.radar > 0.0:
		facts.append(["Ortet bis", "%d m" % roundi(type.radar)])
	if type.jamming > 0.0:
		facts.append(["Stört bis", "%d m" % roundi(type.jamming)])
	if type.armed:
		facts.append(["Waffe", type.weapon])
		facts.append(["Reichweite", "%d m" % roundi(type.range) if type.min_range <= 0.0 else "%d bis %d m" % [roundi(type.min_range), roundi(type.range)]])
	if type.payload:
		facts.append(["Schuss je Einsatz", str(type.payload)])
		facts.append(["Beladen", "%d s auf dem Fliegerhorst" % type.rearm_seconds])
		facts.append(["In der Luft", "bis zu %d s" % type.air_seconds])
	if type.drones:
		facts.append(["Drohnen", str(type.drones)])
		facts.append(["Neue Drohne", "alle %d s im Stand" % type.assembly_seconds])
	if type.seats:
		facts.append(["Nimmt mit", "einen Trupp" if type.seats == 1 else "%d Trupps" % type.seats])
	if type.unlocked_by >= 0:
		facts.append(["Verfügbar nach", simulation.upgrade_types()[type.unlocked_by].name])
	_introduce(portraits.unit(kind), type.name, type.role, facts)
	_write("[color=%s]%s[/color] %s\n[color=%s]%s[/color] %s" % [GOOD, "Stark gegen:" if type.armed else "Aufgabe:", notes.good,
		BAD, "Vorsicht vor:" if type.armed else "Schwäche:", notes.bad])
	if notes.has("more"):
		_write(notes.more)
	var rivals := _of_faction(_rival)
	var rival_name: String = simulation.faction_names()[_rival]
	if type.armed:
		_write(_ranking("Zerstört am schnellsten (%s)" % rival_name, rivals, func(other: int) -> float: return simulation.seconds_to_destroy(kind, other)))
	_write(_ranking("Wird am schnellsten zerstört von (%s)" % rival_name, rivals, func(other: int) -> float: return simulation.seconds_to_destroy(other, kind)))
	_write("[color=%s]Vorbild: %s\nBeleg: %s[/color]" % [MUTED, type.armament, type.source])


## Die vier kürzesten Zeiten
func _ranking(title: String, kinds: Array, seconds: Callable) -> String:
	var hits: Array = kinds.filter(func(kind: int) -> bool: return seconds.call(kind) >= 0.0)
	hits.sort_custom(func(a: int, b: int) -> bool: return seconds.call(a) < seconds.call(b))
	var lines := hits.slice(0, 4).map(func(kind: int) -> String:
		return "%s in %s" % [unit_types[kind].name, _duration(seconds.call(kind))])
	return "[b]%s[/b]\n%s" % [title, " · ".join(lines) if lines else "niemandem" if title.begins_with("Wird") else "nichts"]


static func _duration(seconds: float) -> String:
	return "%d s" % maxi(roundi(seconds), 1) if seconds < 100.0 else "%d min" % maxi(roundi(seconds / 60.0), 2)


func _show_structure(kind: int) -> void:
	var type := structure_types[kind]
	var per := " je Stück" if type.is_line else ""
	var facts: Array[Array] = [["Preis", Hud.format_number(type.cost) + per if type.cost else "nichts"], ["Bauzeit", Briefing.build_time(type)]]
	if type.stands:
		facts.append(["Stellplätze", str(type.stands)])
	if type.pads:
		facts.append(["Landeplätze", str(type.pads)])
	if type.garrison:
		facts.append(["Platz für", "einen Trupp" if type.garrison == 1 else "%d Trupps" % type.garrison])
	if type.mine_count:
		facts.append(["Minen", "%d (%s)" % [type.mine_count, " / ".join(type.mines)]])
	if type.power:
		facts.append(["Strom", "erzeugt %d" % type.power if type.power > 0 else "braucht %d" % -type.power])
	if type.requires >= 0:
		facts.append(["Zuerst nötig", structure_types[type.requires].name])
	if type.limit:
		facts.append(["Höchstens", str(type.limit)])
	if type.income:
		facts.append(["Ertrag", "%s je min, mit Pipeline %s" % [Hud.format_number(type.income), Hud.format_number(type.piped_income)]])
	if type.airdrop:
		facts.append(["Ertrag", "%s alle %s min" % [Hud.format_number(type.airdrop), Briefing.clock(type.airdrop_seconds)]])
	_introduce(portraits.structure(kind), type.name, CommandPanel.TABS.get(type.group, "") if type.form != "pipeline" else "Wirtschaft", facts)
	_write(Briefing.STRUCTURES[type.id])
	if type.annexes:
		_write("[b]Ausbauten[/b]\nPlatz ist für einen davon, die Wahl gilt für immer.")
	for annex: Dictionary in type.annexes:
		_write(Briefing.of_annex(annex).replace("[/b]", "[/b]  %s Nachschub" % Hud.format_number(annex.cost)))
	var projects := project_types.filter(func(project: Dictionary) -> bool: return kind in project.structures)
	if projects:
		_write("[b]Forschung[/b]\nKostet Nachschub, läuft neben der Produktion und gilt danach für alle Einheiten, auch für die schon gebauten.")
	for project: Dictionary in projects:
		if project.gear[_faction].name:
			_write(Briefing.of_project(project, _faction).replace("[/b]", "[/b]  %s Nachschub" % Hud.format_number(project.cost)))
		else:
			_write("[b]%s[/b]\n%s\n[color=%s]Diese Nation hat dafür kein belegtes Gerät.[/color]" % [project.name, project.text, MUTED])


func _show_landmark(kind: int) -> void:
	var type := landmark_types[kind]
	var facts: Array[Array] = [["Sichtweite", "%d m" % type.sight]]
	if type.hit_points:
		facts.push_front(["Trefferpunkte", Hud.format_number(type.hit_points)])
		facts.append(["Wiederaufbau", "%s Nachschub, %d s" % [Hud.format_number(type.cost), type.build_seconds]])
	if type.air_watch > 0.0:
		facts.append(["Zeigt Fluggeräte bis", "%d m" % roundi(type.air_watch)])
	if type.care_radius > 0.0:
		facts.append(["Hilft im Umkreis von", "%d m" % roundi(type.care_radius)])
	if type.supplies:
		facts.append(["Ertrag", Briefing.of_landmark(type)])
	_introduce(portraits.landmark(kind), type.name, "Zivil", facts)
	_write(Briefing.LANDMARKS[type.id].text)
	_write("Steht auf manchen Karten und gehört zu Beginn niemandem. Ein Trupp, der zehn Sekunden ungestört danebensteht, besetzt es. Es bleibt deins, auch wenn er weiterzieht, bis ein gegnerischer Trupp dasselbe tut. Die Fahne am Mast zeigt, wer es hält.")
	if not type.hit_points:
		_write("Zerstören kann es niemand.")
		return
	_write("Von selbst schießt niemand darauf. Hält es der Gegner, lässt es sich mit einem Rechtsklick zerstören, und sind Trupps dabei, mit einem Angriffsmarsch darauf. Eine Ruine bringt nichts und lässt sich nicht besetzen. Pioniere jeder Seite können sie wieder aufbauen, danach gehört sie niemandem, bis ein Trupp sie besetzt. Schäden bessern sie kostenlos aus.")
	if type.fire_seconds:
		_write("Zerstört brennt sie %d Sekunden lang und beschädigt alles, was näher als %d Meter danebensteht. Erst danach lässt sie sich wieder aufbauen." % [type.fire_seconds, roundi(type.fire_radius)])


func _show_ground(index: int) -> void:
	var ground := simulation.grounds()[index]
	_write_title(ground.name)
	_write(ground.text)
	var text := "[table=2]"
	for kind: int in _of_faction(_faction):
		var type := unit_types[kind]
		if type.flies or type.unlocked_by >= 0:
			continue
		var footing := simulation.ground_for(index, kind)
		var effects := PackedStringArray()
		if footing.conceals:
			effects.append("[color=%s]getarnt[/color]" % GOOD)
		for name: String in footing.effects:
			var value: int = footing.effects[name]
			effects.append("[color=%s]%s%d %%[/color] %s" % [GOOD if value > 0 else BAD, "+" if value > 0 else "−", absi(value), name])
		text += "[cell padding=0,3,24,3][b]%s[/b]  [color=%s]%s[/color][/cell][cell padding=0,3,0,3]%s[/cell]" % [type.name, MUTED, type.role, " · ".join(effects) if effects else "–"]
	_write(text + "[/table]")
	_write("[color=%s]Fluggeräte kümmert der Boden nicht. Schutz senkt den Schaden der Treffer.[/color]" % MUTED)


func _show_orders() -> void:
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 34)
	_page.add_child(columns)
	var sides: Array[VBoxContainer] = []
	for i in 2:
		var side := VBoxContainer.new()
		side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		side.add_theme_constant_override("separation", 16)
		columns.add_child(side)
		sides.append(side)
	var lengths := [0, 0]
	for topic in ORDERS:
		var side := 0 if lengths[0] <= lengths[1] else 1
		lengths[side] += topic.lines.size() + 2
		var text := "[font_size=20][b]%s[/b][/font_size]\n[table=2]" % topic.title
		for line: Array in topic.lines:
			var key: String = line[0] if line[0] is String else " ".join(line[0].map(Keys.label)) if line[0] is Array else Keys.label(line[0])
			key = key.replace("{klick}", "Linksklick" if left_orders else "Rechtsklick")
			text += "[cell padding=0,3,18,3][color=#ffd76b]%s[/color][/cell][cell padding=0,3,0,3]%s[/cell]" % [key, line[1]]
		sides[side].add_child(_text(text + "[/table]"))


func _show_duels() -> void:
	var names := simulation.faction_names()
	var choice := HBoxContainer.new()
	choice.add_theme_constant_override("separation", 10)
	_page.add_child(choice)
	for side in 2:
		var label := Label.new()
		label.text = ["Zeile greift an:", "      Spalte ist das Ziel:"][side]
		choice.add_child(label)
		var option := OptionButton.new()
		option.focus_mode = Control.FOCUS_NONE
		for i in names.size():
			option.add_item(names[i])
		option.select([_faction, _rival][side])
		option.item_selected.connect(func(index: int) -> void:
			if side == 0:
				_faction = index
			else:
				_rival = index
			_show_page())
		choice.add_child(option)
	var grid := GridContainer.new()
	var attackers := _with_roles(_faction, FIGHTERS)
	var targets := _with_roles(_rival, FIGHTERS + TARGETS)
	grid.columns = targets.size() + 1
	grid.add_theme_constant_override("h_separation", 3)
	grid.add_theme_constant_override("v_separation", 3)
	_page.add_child(grid)
	var corner := Control.new()
	corner.custom_minimum_size = Vector2(184, 0)
	grid.add_child(corner)
	for target: int in targets:
		grid.add_child(_heading(target))
	for attacker: int in attackers:
		var title := Label.new()
		title.text = unit_types[attacker].name
		title.tooltip_text = unit_types[attacker].role
		title.mouse_filter = Control.MOUSE_FILTER_PASS
		title.custom_minimum_size = Vector2(184, CELL.y)
		title.clip_text = true
		title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		title.size_flags_vertical = Control.SIZE_FILL
		title.add_theme_font_size_override("font_size", 15)
		grid.add_child(title)
		for target: int in targets:
			grid.add_child(_duel(attacker, target))
	_write("Sekunden, die der Angreifer für ein unversehrtes Ziel braucht. [color=%s]Grün[/color]: Er ist deutlich schneller als umgekehrt oder bleibt unbehelligt. [color=%s]Rot[/color]: Das Ziel ist deutlich schneller. Leer: Seine Waffe erreicht das Ziel nicht." % [GOOD, BAD])
	_write("[color=%s]Gerechnet wird eins gegen eins, jeder Schuss trifft. Im Gefecht zählen auch Reichweite, Preis, Gelände und wer den anderen zuerst sieht: Eine Haubitze gewinnt aus 150 m, was sie aus der Nähe verliert. Jagdflugzeuge und Jagdbomber stehen nicht in der Übersicht, denn sie kämpfen in einzelnen Anflügen.[/color]" % MUTED)


## Je Rolle die erste Einheit der Fraktion, die es ohne Entwicklung gibt.
func _with_roles(faction: int, roles: Array[String]) -> Array:
	var result := []
	for role in roles:
		var kinds := _of_faction(faction).filter(func(kind: int) -> bool: return unit_types[kind].category == role)
		kinds.sort_custom(func(a: int, b: int) -> bool: return unit_types[a].unlocked_by < unit_types[b].unlocked_by)
		result.append_array(kinds.slice(0, 1))
	return result


func _heading(kind: int) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	var picture := TextureRect.new()
	picture.texture = portraits.unit(kind)
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.custom_minimum_size = Vector2(CELL.x, CELL.x * 0.75)
	box.add_child(picture)
	var title := Label.new()
	title.text = unit_types[kind].name
	title.clip_text = true
	title.custom_minimum_size.x = CELL.x
	title.add_theme_font_size_override("font_size", 12)
	title.tooltip_text = "%s, %s" % [unit_types[kind].name, unit_types[kind].role]
	title.mouse_filter = Control.MOUSE_FILTER_PASS
	box.add_child(title)
	return box


func _duel(attacker: int, target: int) -> Control:
	var seconds := simulation.seconds_to_destroy(attacker, target)
	var back := simulation.seconds_to_destroy(target, attacker)
	var cell := Label.new()
	cell.custom_minimum_size = CELL
	cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cell.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cell.mouse_filter = Control.MOUSE_FILTER_PASS
	var box := StyleBoxFlat.new()
	box.bg_color = Color(1, 1, 1, 0.05)
	if seconds >= 0.0:
		cell.text = _duration(seconds)
		cell.tooltip_text = "%s zerstört %s in %s, umgekehrt %s." % [unit_types[attacker].name, unit_types[target].name, _duration(seconds),
			"dauert es %s" % _duration(back) if back >= 0.0 else "geht es nicht"]
		# Zeiten nahe null unterscheiden sich nur auf dem Papier.
		var ratio := (back + 1.0) / (seconds + 1.0) if back >= 0.0 else INF
		if ratio >= CLEAR_WIN:
			box.bg_color = Color(0.2, 0.42, 0.18)
		elif ratio <= 1.0 / CLEAR_WIN:
			box.bg_color = Color(0.48, 0.18, 0.13)
		else:
			box.bg_color = Color(0.36, 0.34, 0.18)
	cell.add_theme_stylebox_override("normal", box)
	return cell


## Kopf einer Seite: Bild und daneben die Eckdaten.
func _introduce(picture: Texture2D, title: String, note: String, facts: Array[Array]) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	_page.add_child(row)
	var image := TextureRect.new()
	image.texture = picture
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.custom_minimum_size = PICTURE
	image.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(image)
	var text := "[font_size=28][b]%s[/b][/font_size]\n[color=%s]%s[/color]\n[font_size=8] [/font_size]\n[table=2]" % [title, MUTED, note]
	for fact in facts:
		text += "[cell padding=0,2,20,2][color=%s]%s[/color][/cell][cell padding=0,2,0,2]%s[/cell]" % [MUTED, fact[0], fact[1]]
	row.add_child(_text(text + "[/table]"))


func _write_title(text: String) -> void:
	_write("[font_size=28][b]%s[/b][/font_size]" % text)


func _write(text: String) -> void:
	_page.add_child(_text(text))


func _text(text: String) -> RichTextLabel:
	var label := RichTextLabel.new()
	label.bbcode_enabled = true
	label.fit_content = true
	label.scroll_active = false
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	label.add_theme_font_override("bold_font", ActionButton.BOLD)
	label.add_theme_font_size_override("normal_font_size", 16)
	label.add_theme_font_size_override("bold_font_size", 17)
	label.text = text
	return label


func _empty(box: Container) -> void:
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()
