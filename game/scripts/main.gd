# SPDX-License-Identifier: GPL-3.0-or-later
extends Node3D
## Verbindet Simulation, Darstellung und Bedienung.

## Wer an diesem Rechner spielt, sitzt immer auf dem ersten Platz.
## Steht statt eines Spielers, wenn jemand nur zuschaut.
const NOBODY := 255
## Ticks zwischen zwei automatischen Spielständen
const AUTOSAVE_INTERVAL := 5 * 60 * 30
## So oft wird nachgesehen, wer noch lebt.
const ROLL_CALL := 10
## So weit in Metern neben dem Wirkungskreis eines Schlags wird noch gewarnt: Wer so nah ist, fährt vielleicht hinein.
const STRIKE_MARGIN := 15.0
## Ticks, bis die Warnung vor einem Angriff wiederholt wird.
const ALARM_PAUSE := 20 * 30
## So viele Ticks gilt ein Plan für eine Pipeline, danach wird neu gerechnet.
const PLAN_INTERVAL := 15
const TEMPOS: Array[float] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]
## So lange dürfen nach dem Ende durch den Gastgeber noch Züge laufen.
const CLOSING_TIME := 2.0
## So viele Sekunden vor dem Zeitlimit kommt eine Ansage.
const LAST_CALLS: Array[int] = [600, 300, 60]
## Lautstärke des Gefechts im Vorspann und hinter dem Menü
const INTRO_VOLUME := 0.55
const MENU_VOLUME := 0.45
## Hinter dem Menü liegt das Geschehen rechts von der Mitte, als Anteil des Kameraabstands.
const MENU_SHIFT := 0.17

const GREETING := "Baue eine Basis, sichere dir Nachschub und zerstöre alles, was dem Gegner gehört."
const RULE_FILES: Array[String] = ["units", "weapons", "damage", "structures", "upgrades", "terrain", "ranks", "landmarks", "houses", "projects"]

## Bei so viel Prozent Rest in den Lagern auf der eigenen Seite kommt eine Warnung, mit Text und Lagemeldung.
const STOCK_CALLS: Array[Array] = [
	[25, "Deine Lager gehen zur Neige. Öl, Abwurfzonen und fernere Lager bringen weiter Nachschub.", "depots_low"],
	[0, "Deine Lager sind leer. Nachschub bringen jetzt nur noch Öl, Abwurfzonen und fernere Lager.", "depots_empty"],
]

## Startwert für den Zufall und die Spielweise des Gegners, bei -1 jedes Mal ein anderer.
var match_seed := -1

var _simulation := RtsSimulation.new()
var _scenario := FileAccess.get_file_as_string("res://data/skirmish.ron")
var _running := false
var _next_alarm := 0
var _power_short := false
## So viele der Marken aus `STOCK_CALLS` sind schon unterschritten.
var _stock_calls := 0
## Schläge, die gerade nachladen
var _loading := {}
var _settings := Settings.new()
## Fraktion jedes Spielers der laufenden Partie
var _factions: Array[int] = []
## Karte der nächsten Partie, eine aus `Landscapes.all`.
var map := Landscapes.MAPS[0]
## Spieler, dessen Vorräte und Meldungen zu sehen sind, sonst `NOBODY`
var _me := 0
## Platz dieses Spielers in der Partie. In einer gemeinsamen Partie hat jeder einen anderen.
var _own := 0
## Gibt niemand mehr Befehle, weil das eine Wiederholung ist oder der Spieler nur zuschaut?
var _watching := false
## Die Partie kam aus dem Menü und wird deshalb gesichert.
var _keeps := false
var _next_save := 0
## Die Auswertung war schon zu sehen.
var _is_over := false
## Die Partie geht in die dauerhafte Bilanz ein, sobald sie entschieden ist.
var _counts := false
## Tick, zu dem die Wiederholung gerade vorspult, sonst -1, und wohin sie danach blickt
var _seek := -1
var _seek_at := Vector2.INF
## Gefecht hinter dem Hauptmenü und Vorspann
var _menu_battle := MenuBattle.new()
var _intro := Intro.new()
var _music := Music.new()

## Spieltempo der eigenen Partie. Beim Zuschauen gilt das der Leiste.
var _tempo := 1.0
## Es herrscht noch Frieden, und so viele Sekunden blieben bei der letzten Ansage bis zum Zeitlimit.
var _was_truce := false
var _announced_left := -1

## Zuletzt mit Tab gewählter Arbeiter.
var _last_idle := -1
## Plan für die Pipeline des Förderturms `_plan_for` und wann er entstand.
var _plan := {}
var _plan_for := -1
var _plan_tick := 0
## Das Feldhandbuch hat die Partie angehalten und setzt sie beim Schließen fort.
var _reading := false

## Runde mit anderen Menschen
var _online := Online.new()
## Sekunden, seit der Gastgeber die Partie beendet hat, während hier noch die letzten Züge laufen, sonst -1
var _closing := -1.0

@onready var _sounds: Sounds = $Sounds
@onready var _speech: Speech = $Speech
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
	_commander.acted.connect(_react)
	_speech.said.connect(func(text: String, seconds: float, is_foreign: bool) -> void:
		if _settings.subtitles == Settings.Subtitles.ALL or is_foreign and _settings.subtitles == Settings.Subtitles.FOREIGN:
			_hud.show_subtitle(text, seconds))
	_world.unit_types = _simulation.unit_types()
	_world.structure_types = _simulation.structure_types()
	_world.weapon_types = _simulation.weapon_types()
	_world.landmark_types = _simulation.landmark_types()
	_world.house_types = _simulation.house_types()

	_commander.camera = _camera
	_commander.world = _world
	_commander.simulation = _simulation
	_commander.ghost = $BuildGhost
	_commander.player = _me
	_hud.minimap.camera = _camera
	_hud.minimap.world = _world
	_hud.drone_picture.world = _world
	_hud.minimap.order_requested.connect(_commander.order_to)
	_connect_panel()
	_hud.pause_requested.connect(_toggle_pause)
	_hud.idle_requested.connect(_next_idle)
	_hud.jump_requested.connect(_jump)
	_world.woods_changed.connect(func() -> void: _hud.minimap.redraw(_battlefield.overview))
	_hud.strike_requested.connect(_commander.aim)
	_hud.handbook.closed.connect(_close_handbook)
	_connect_menu()
	_connect_online()
	_connect_menu_battle()
	_apply_settings()
	var plays_intro := _settings.intro and MenuBattle.is_allowed and not SelfCheck.is_wanted()
	if not plays_intro:
		_show_still()
	_hud.menu.lobby.fill(_simulation, _faction_pictures())
	_hud.menu.editor.fill(_simulation, _scenario, _world.structure_types, _world.landmark_types)
	_hud.show_menu(GREETING)
	if SelfCheck.is_wanted():
		MenuBattle.is_allowed = false
		SelfCheck.run(self)
	elif plays_intro:
		_play_intro()


func _connect_menu() -> void:
	var menu := _hud.menu
	menu.settings_page.fill(_settings)
	menu.settings_page.changed.connect(_apply_settings)
	menu.start_requested.connect(func(wanted: String, seats: Array[Dictionary], terms: Dictionary) -> void:
		map = wanted
		if _online.is_open():
			_begin_online(seats, terms)
			return
		begin(seats, terms)
		_keeps = _running
		_counts = _running and Sides.own >= 0)
	menu.test_requested.connect(_try_map)
	menu.resume_requested.connect(_toggle_pause)
	menu.save_requested.connect(func(title: String) -> void: _save(Saves.fresh_name(), title))
	menu.load_requested.connect(_load)
	menu.replay_requested.connect(func(file: String) -> void:
		if _load(file, false):
			_replay())
	menu.leave_requested.connect(_leave)
	menu.handbook_requested.connect(_open_handbook)
	_hud.players.donation_requested.connect(func(to: int, supplies: int) -> void: _simulation.order_donate(_own, to, supplies))
	_hud.watch.view_requested.connect(_watch)
	_hud.watch.leave_requested.connect(_leave)
	_hud.watch.seek_requested.connect(func(share: float) -> void: _seek_to(roundi(share * _simulation.last_tick())))
	_hud.results.closed.connect(func() -> void:
		if _online.is_open():
			_return_to_room()
		else:
			_hud.show_field(false)
			_hud.show_menu("Bereit für das nächste Gefecht?"))
	_hud.results.replay_requested.connect(_replay)
	_hud.results.moment_requested.connect(func(seconds: float, at: Vector2) -> void: _seek_to(roundi(seconds * 30.0), at))
	_hud.results.watch_requested.connect(func() -> void:
		_watch(-1)
		_set_running(true))


func _connect_menu_battle() -> void:
	_menu_battle.simulation = _simulation
	_menu_battle.world = _world
	_menu_battle.scenario = _scenario
	_menu_battle.director.camera = _camera
	_menu_battle.director.world = _world
	_menu_battle.director.battlefield = _battlefield
	add_child(_menu_battle)
	$Interface.add_child(_menu_battle.curtain)
	$Interface.move_child(_menu_battle.curtain, 0)
	_menu_battle.opened.connect(func(seats: Array[Dictionary]) -> void:
		_build(seats, -1)
		_hud.show_field(false)
		# Er verdunkelt alles jenseits der Karte, auch den Himmel.
		_fog.hide())
	add_child(_music)
	_intro.battle_view = _menu_battle
	$Interface.add_child(_intro)
	_intro.finished.connect(func() -> void:
		if _world.structures.is_empty():
			# Abgebrochen, bevor es etwas zu sehen gab
			if _settings.menu_battle:
				_menu_battle.curtain.color.a = 1.0
			else:
				_show_still()
		_hud.show()
		_hud.show_menu(GREETING))


## Stellt als Hintergrund für das Menü eine Partie auf, in der noch nichts geschieht.
func _show_still() -> void:
	start(1, 3, 1)
	_set_running(false)
	_hud.show_field(false)


func _play_intro() -> void:
	_set_running(false)
	_hud.hide()
	_settings.muffle(INTRO_VOLUME)
	_intro.begin()


## Steht das Hauptmenü da, ohne dass dahinter eine Partie wartet?
func _is_idle() -> bool:
	return _hud.menu.visible and not _hud.menu.can_resume and not _running and not _hud.results.visible


## Hinter dem Hauptmenü wird gekämpft. Im Editor nicht, der braucht die Rechenzeit selbst.
func _advance_menu_battle(delta: float) -> void:
	# Das Standbild ist ein angehaltenes Gefecht. Bei geschlossenem Vorhang läuft es weiter, bis etwas zu sehen ist.
	var is_still := not _settings.menu_battle and _menu_battle.curtain.color.a <= 0.0
	if is_still or not MenuBattle.is_allowed or _hud.menu.editor.is_visible_in_tree():
		_sounds.running = false
		return
	_menu_battle.is_held = not _hud.menu.is_home()
	_menu_battle.director.shift = MENU_SHIFT
	_settings.muffle(MENU_VOLUME)
	_sounds.running = _menu_battle.is_playing()
	_menu_battle.advance(delta)


func _connect_online() -> void:
	var menu := _hud.menu
	_online.simulation = _simulation
	_online.recall()
	add_child(_online)
	menu.online = _online
	menu.online_page.online = _online
	_hud.players.online = _online
	_hud.waiting.online = _online
	_online.entered.connect(func() -> void:
		menu.lobby.enter(_online)
		_hud.show_menu(GREETING)
		menu.open_page(menu.lobby))
	_online.ended.connect(_end_round)
	_online.people_changed.connect(menu.lobby.seat_people)
	_online.lobby_shared.connect(menu.lobby.follow)
	_online.map_shared.connect(menu.lobby.show_map)
	_online.wished.connect(menu.lobby.grant)
	_online.started.connect(_open_online)
	_online.reopened.connect(func() -> void: _closing = 0.0)
	_online.chatted.connect(_hear)
	_online.marked.connect(_show_mark)
	_commander.mark_requested.connect(_mark)
	_hud.minimap.mark_requested.connect(_mark)
	menu.lobby.chat.said.connect(_online.network.chat)
	_hud.chat.said.connect(_online.network.chat)
	# Wer schreibt, verschiebt mit den Buchstaben nicht die Kamera.
	_hud.chat.typing_changed.connect(func(is_typing: bool) -> void: _camera.enabled = _running and not is_typing)
	menu.hold_requested.connect(func() -> void:
		_online.network.pause(_online.network.standing().paused_by < 0)
		_toggle_pause())
	menu.reopen_requested.connect(_online.network.reopen)
	menu.quit_round_requested.connect(_quit_round)
	_hud.waiting.resume_requested.connect(_online.network.pause.bind(false))
	_hud.waiting.replace_requested.connect(_online.network.replace)
	_hud.waiting.alone_requested.connect(_play_alone)
	_hud.waiting.leave_requested.connect(_quit_round)


## Der Gastgeber beginnt, auch für alle anderen.
func _begin_online(seats: Array[Dictionary], terms: Dictionary) -> void:
	var problem := _online.start(_fill_scenario(terms), Landscapes.read(map), seats, terms, match_seed if match_seed >= 0 else randi())
	if problem:
		_hud.show_menu(problem)


## Baut auf, was der Gastgeber begonnen hat, oder den Stand, mit dem es nach einer Unterbrechung weitergeht.
func _open_online(seats: Array[Dictionary]) -> void:
	var problem := _simulation.open_online(_online.network)
	if problem or seats.size() != _simulation.players().size():
		_online.leave()
		_end_round(problem if problem else "Die Angaben des Gastgebers sind unvollständig.", false)
		return
	_keeps = false
	_closing = -1.0
	_open(seats, _online.network.player())
	_counts = Sides.own >= 0
	_online.network.loaded()


## Die Runde ist vorbei: beendet, ausgeschlossen, oder die Verbindung kam nicht wieder zustande.
func _end_round(text: String, was_playing: bool) -> void:
	_hud.menu.lobby.enter(null)
	_closing = -1.0
	if was_playing and not _is_over and _simulation.is_online():
		_play_alone()
		_hud.notify("%s Du spielst allein weiter." % text)
		return
	if _hud.results.visible:
		return
	if _running:
		_leave()
	_hud.show_menu(GREETING)
	_hud.menu.open_page(_hud.menu.online_page)
	_hud.menu.online_page.tell(text)


## Trennt sich von den anderen und spielt gegen und mit dem Computer weiter.
func _play_alone() -> void:
	_simulation.go_offline()
	_online.leave()
	_hud.menu.lobby.enter(null)
	_tempo = 1.0
	_keeps = true
	_next_save = _simulation.tick() + AUTOSAVE_INTERVAL
	_set_running(true)


func _quit_round() -> void:
	_online.leave()
	_hud.menu.lobby.enter(null)
	_closing = -1.0
	_leave()


## Nach der Partie treffen sich alle wieder im Raum.
func _return_to_room() -> void:
	if _online.is_host() and not _online.is_reopened:
		_online.network.reopen()
	_closing = -1.0
	_online.is_playing = false
	_set_running(false)
	_hud.show_field(false)
	_hud.show_menu(GREETING)
	_hud.menu.lobby.regroup()
	_hud.menu.open_page(_hud.menu.lobby)


func _hear(from: int, allies: bool, text: String) -> void:
	var player := _online.player_of(from) if _online.is_playing else -1
	var color := Sides.color(player) if player >= 0 else Menu.MUTED
	var who := _online.name_of(from)
	_hud.menu.lobby.chat.add(who, color, text, allies)
	if _online.is_playing:
		_hud.chat.add(who, color, text, allies)
	if from != _online.network.me():
		_sounds.signal_with("click")


func _mark(at: Vector2) -> void:
	if _online.is_playing:
		_online.network.mark(at)


func _show_mark(from: int, at: Vector2) -> void:
	var player := _online.player_of(from)
	if player < 0:
		return
	_hud.minimap.point_out(at, Sides.color(player))
	_commander.point_out(at, Sides.color(player), Sides.title(player) if player != _own else "")
	_sounds.signal_with("select" if player == _own else "promoted")


func _connect_panel() -> void:
	var panel := _hud.panel
	panel.unit_types = _world.unit_types
	panel.structure_types = _world.structure_types
	panel.ranks = _simulation.ranks()
	panel.project_types = _simulation.project_types()
	panel.project_requested.connect(func(project: int) -> void:
		_simulation.order_develop(_own, _commander.selected_structure().id, project))
	panel.project_cancelled.connect(func() -> void:
		_simulation.order_abandon(_own, _commander.selected_structure().id))
	panel.smoke_requested.connect(_commander.smoke)
	_hud.handbook.simulation = _simulation
	_hud.handbook.unit_types = _world.unit_types
	_hud.handbook.structure_types = _world.structure_types
	_hud.handbook.project_types = panel.project_types
	_hud.handbook.landmark_types = _world.landmark_types
	_hud.handbook.portraits = _portraits
	panel.portraits = _portraits
	panel.crews = _world.crews
	_portraits.world = _world
	_hud.development.paths = _simulation.paths()
	_hud.development.upgrades = _simulation.upgrade_types()
	_hud.development.weapon_types = _world.weapon_types
	_hud.development.portraits = _portraits
	_hud.development.research_requested.connect(func(upgrade: int) -> void: _simulation.order_research(_own, upgrade))
	panel.mission_requested.connect(_commander.prepare)
	panel.retreat_requested.connect(_commander.retreat)
	panel.stop_requested.connect(_commander.stop)
	panel.unload_requested.connect(_commander.unload)
	panel.alight_requested.connect(_commander.alight)
	panel.habit_requested.connect(_commander.set_habit)
	panel.narrow_requested.connect(_commander.narrow)
	panel.build_requested.connect(_commander.place)
	panel.produce_requested.connect(func(kind: int) -> void:
		_simulation.order_produce(_own, _commander.selected_structure().id, kind))
	panel.cancel_requested.connect(func(index: int) -> void:
		_simulation.order_cancel(_own, _commander.selected_structure().id, index))
	panel.pipeline_requested.connect(func() -> void:
		_simulation.order_pipeline(_own, _commander.selected_structure().id)
		_plan_tick = -PLAN_INTERVAL)
	panel.extend_requested.connect(func(annex: int) -> void:
		_simulation.order_extend(_own, _commander.selected_structure().id, annex))
	panel.development_requested.connect(_hud.toggle_development)
	panel.sell_requested.connect(func() -> void:
		_simulation.order_sell(_own, _commander.selected_structure().id))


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
	_hud.drone_picture.enabled = _settings.drone_picture
	_hud.set_subtitle_size(_settings.subtitle_size)
	_hud.handbook.left_orders = _settings.left_orders
	_hud.refresh_keys()
	_commander.left_orders = _settings.left_orders
	_commander.bars = _settings.bars
	Sides.wants_safe = _settings.safe_colors
	_speech.enabled = _settings.volume * _settings.voice_volume > 0.0
	_settings.apply(get_window(), ($Environment as WorldEnvironment).environment, $Sun, _battlefield, _camera)
	_hold_mouse()


## Im Vollbild verlässt die Maus während des Gefechts den Bildschirm nicht. Sonst rutschte sie am
## Rand auf einen zweiten Monitor, und die Kamera bliebe stehen.
func _hold_mouse() -> void:
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CONFINED if _running and _settings.fullscreen else Input.MOUSE_MODE_VISIBLE


## Kurzform für ein Gefecht zu zweit. `difficulty` zählt wie `RtsSimulation.difficulty_names`, bei -1
## bleibt der Gegner untätig.
func start(own_faction: int, enemy_faction: int, difficulty: int) -> void:
	begin([
		{faction = own_faction, team = 0, start = 0, computer = -1, color = 0},
		{faction = enemy_faction, team = 0, start = 1, computer = difficulty, color = 1},
	])


## Probiert eine Karte aus dem Editor aus: gegen lauter Computer oder nur zum Ansehen.
func _try_map(wanted: String, watches: bool) -> void:
	var before := map
	map = wanted
	var seats: Array[Dictionary] = []
	for place in Landscapes.starts(Landscapes.read(map)).size():
		seats.append({faction = (place + 1) % _simulation.faction_names().size(), team = 0, start = place, computer = -1 if watches or place == 0 else Lobby.MEDIUM, color = place})
	begin(seats, {}, watches)
	map = before
	if not _running:
		_hud.menu.editor.tell("Auf dieser Karte lässt sich keine Partie beginnen.", Hud.BAD)


## Beginnt eine Partie auf der Karte `map`. `seats` ist wie in `Lobby.resolve` aufgebaut, `terms` wie in
## `MatchRules.resolve`. Was dort fehlt, ist wie üblich. Sitzt auf dem ersten Platz ein Computer oder gilt
## `watches`, schaut der Spieler zu.
func begin(seats: Array[Dictionary], terms := {}, watches := false) -> void:
	_tempo = terms.get("tempo", 100) / 100.0
	var error := _simulation.start(_fill_scenario(terms), Landscapes.read(map), seats, terms, match_seed if match_seed >= 0 else randi())
	if error:
		_hud.show_menu(error)
		return
	_keeps = false
	_open(seats, _own if seats[0].computer < 0 and not watches else -1)


## Das Szenario mit dem gewählten Nachschub zu Beginn
func _fill_scenario(terms: Dictionary) -> String:
	if not terms.has("supplies"):
		return _scenario
	return RegEx.create_from_string("\\bsupplies: *\\d+").sub(_scenario, "supplies: %d" % terms.supplies)


## Baut alles für die Partie auf, die gerade in der Simulation liegt. `own` ist der Platz des Spielers oder
## -1, wenn er zuschaut.
func _open(seats: Array[Dictionary], own: int) -> void:
	_menu_battle.stop()
	_menu_battle.has_match = true
	_camera.stop_filming()
	_settings.muffle(1.0)
	_build(seats, own)
	_fog.show()
	_hud.show_field(true)
	_hud.show_stores(_me != NOBODY)
	if _watching:
		_hud.watch.open(_simulation.is_replay(), _faction_titles(), own)
	_set_running(true)
	_update_interface()


## Stellt die Welt so dar, wie sie in der Simulation gerade ist, und blickt auf die Basis des Spielers.
func _build(seats: Array[Dictionary], own: int) -> void:
	Sides.begin(seats, own)
	var players := _simulation.players()
	_factions.clear()
	for player in players.size():
		seats[player].team = players[player].team
		_factions.append(players[player].faction)
	_watching = own < 0 or _simulation.is_replay()
	_me = own if own >= 0 else NOBODY
	_own = maxi(own, 0)
	_is_over = false
	_counts = false
	_seek = -1
	_simulation.look_as(own)
	var cells := _simulation.map_text()
	_world.reset(_factions)
	_world.prepare_models()
	_commander.reset()
	_commander.player = NOBODY if _watching else _me
	_hud.reset(_factions[maxi(own, 0)])
	_next_alarm = 0
	_was_truce = _simulation.truce_left() > 0.0
	_announced_left = -1
	_stock_calls = _count_stock_calls(_simulation.home_stock(_me))
	_next_save = _simulation.tick() + AUTOSAVE_INTERVAL
	_battlefield.build(cells)
	Landscapes.light(_battlefield.look, ($Environment as WorldEnvironment).environment, $Sun)
	_world.effects.reset()
	_sounds.reset(Landscapes.about(cells).landscape)
	_speech.reset()
	_loading.clear()
	_camera.terrain = _battlefield.terrain
	_fog.reset(_battlefield.size, _simulation.fog())
	_hud.minimap.reset(_battlefield.overview, _battlefield.size, _fog.light_map)
	_world.sync(_simulation)

	_camera.bounds = Rect2(Vector2.ZERO, _battlefield.size)
	var home: Vector2 = players[maxi(own, 0)].start
	for structure: StructureView in _world.structures.values():
		if structure.player == maxi(own, 0):
			home = Vector2(structure.position.x, structure.position.z)
			break
	# Etwas unterhalb der Mitte, dort stehen die Fahrzeuge vor dem Tor
	_camera.look_at_point(Vector3(home.x, 0.0, home.y + 14.0), 0.0)


func _faction_titles() -> PackedStringArray:
	var names := _simulation.faction_names()
	return PackedStringArray(_factions.map(func(faction: int) -> String: return names[faction]))


## Zeigt von jetzt an die Sicht dieses Spielers, bei -1 die ganze Karte. Befehle gibt es dann keine mehr.
func _watch(player: int) -> void:
	_watching = true
	_me = player if player >= 0 else NOBODY
	_simulation.look_as(player)
	_commander.reset()
	_commander.player = NOBODY
	_hud.show_stores(player >= 0)
	if not _hud.watch.visible:
		_hud.watch.open(false, _faction_titles(), player, _online.is_playing)
	_world.sync(_simulation)
	_fog.show_light(_simulation.fog())


func _save(file: String, title := "") -> bool:
	var landscape := Landscapes.about(_simulation.map_text())
	var is_saved := Saves.write(file, _simulation, {
		title = title if title else "%s, %s" % [landscape.name, Briefing.clock(_seconds())],
		map = landscape.name, seconds = _seconds(), seats = Sides.seats, own = Sides.own, tempo = _tempo, is_over = _is_over or _simulation.is_replay(),
	})
	if not is_saved:
		_hud.notify("Speichern hat nicht geklappt.")
	return is_saved


## Mit `opens` false wird der Stand nur in die Simulation geladen, zum Beispiel für eine Wiederholung.
func _load(file: String, opens := true) -> bool:
	var notes := Saves.read_notes(file)
	var error := "Den Spielstand gibt es nicht mehr."
	if notes:
		error = _simulation.load(Saves.read_state(file))
	if not error and notes.seats.size() != _simulation.players().size():
		error = "Der Spielstand ist beschädigt."
	if error:
		_hud.show_menu(error)
		return false
	var seats: Array[Dictionary] = []
	seats.assign(notes.seats)
	Sides.begin(seats, clampi(notes.own, -1, seats.size() - 1))
	_tempo = clampf(notes.get("tempo", 1.0), TEMPOS[0], TEMPOS[-1])
	if opens:
		_open(seats, Sides.own)
		_keeps = true
		_counts = Sides.own >= 0
	return true


## Zeigt die Partie, die gerade geladen ist, noch einmal von vorn.
func _replay() -> void:
	var error := _simulation.replay()
	if error:
		_hud.show_menu(error)
		return
	_keeps = false
	_open(Sides.seats, Sides.own)


## Springt in der Wiederholung zu diesem Tick. Aus einer beendeten Partie wird dabei eine Wiederholung. Bis die
## Simulation dort ist, bleibt das alte Bild stehen, siehe `_catch_up`.
func _seek_to(tick: int, at := Vector2.INF) -> void:
	var error := _simulation.jump(tick)
	if error:
		_hud.show_menu(error)
		return
	_keeps = false
	_is_over = false
	_set_running(false)
	_seek = tick
	_seek_at = at
	if not _hud.watch.visible:
		_hud.watch.open(true, _faction_titles(), Sides.own)
	_hud.watch.show_seeking(true)


func _catch_up() -> void:
	var is_there := _simulation.catch_up(_seek, 30)
	_hud.watch.show_progress(_simulation.tick(), _simulation.last_tick())
	if not is_there:
		return
	var at := _seek_at
	var view := _hud.watch.view()
	var speed := _hud.watch.speed
	var before := _camera.global_transform
	_open(Sides.seats, Sides.own)
	_watch(view)
	_hud.watch.go_on(view, speed)
	_hud.watch.show_progress(_simulation.tick(), _simulation.last_tick())
	_camera.look_at_point(before.origin, before.basis.get_euler().y)
	if at != Vector2.INF:
		_camera.jump_to(at)


## Zurück ins Hauptmenü. Die Aufzeichnung bleibt als letzte Partie erhalten.
func _leave() -> void:
	_seek = -1
	_keep_record()
	_is_over = true
	_set_running(false)
	_hud.show_field(false)
	_hud.show_menu(GREETING)


func _keep_record() -> void:
	if _keeps and not _simulation.is_replay():
		_keeps = false
		_is_over = true
		_save(Saves.LAST)
		Saves.erase(Saves.AUTO)


func _process(delta: float) -> void:
	var is_shared := _simulation.is_online() and not _is_over
	# Wer lange an einer Karte baut, möchte dabei keine Schleife hören.
	_music.is_wanted = _intro.visible or (_is_idle() and not is_shared and not _hud.menu.editor.is_visible_in_tree())
	_hud.waiting.update(is_shared and not _hud.menu.visible)
	if _closing >= 0.0:
		_closing += delta
		if is_shared and _closing > CLOSING_TIME:
			_is_over = true
			_return_to_room()
			_hud.menu.lobby.chat.add("", Color.WHITE, "Der Gastgeber hat die Partie beendet.")
			return
	if _seek >= 0:
		_catch_up()
		return
	if _intro.visible:
		_sounds.running = true
		_intro.advance(delta)
		return
	if _is_idle() and not is_shared:
		_advance_menu_battle(delta)
		return
	# Mit anderen Menschen geht die Partie auch weiter, während jemand im Menü blättert.
	if not _running and not is_shared:
		if _simulation.winner() >= 0:
			_world.effects.advance(delta)
		return
	if is_shared:
		_simulation.advance(delta)
		_tempo = _online.network.standing().get("tempo", 100) / 100.0
		delta *= _tempo
	else:
		delta *= _hud.watch.speed if _watching else _tempo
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
				_mourn(event.id, event.is_decoy)
			"produced":
				produced.append(event.unit)
			"promoted":
				_promote(event)
			"researched":
				_celebrate(event.upgrade)
			"developed":
				_report_project(event.project)
			"donated":
				_report_donation(event)
			"strike":
				_announce_strike(event)
			"jammed":
				_report_jamming(event)
			"delivered":
				var source := _world.deliverer(event.by)
				if source and source.player == _me:
					_hud.add_income(event.supplies, _seconds())
			"occupied":
				_report_landmark(event)
			"razed":
				_report_ruin(event)
			"restored":
				_report_rebuilt(event)
			"pipeline":
				_report_pipeline(event)
		_world.show_event(event)
	_world.sync(_simulation, delta)
	for landmark: LandmarkView in _world.landmarks.values():
		if landmark.is_struck and landmark.player == _me and _me != NOBODY:
			_sound_alarm("Dein besetztes Gebäude wird beschossen: %s" % landmark.type.name, "", landmark)
	_hud.show_drone(_me, delta)
	for id in produced:
		if _world.vehicles.has(id):
			if not _speech.call_in("ready", _world.vehicles[id]):
				_sounds.signal_with("done")
			_report(preload("res://assets/icons/done.svg"), "%s bereit", _world.vehicles[id])
	_world.effects.advance(delta)
	_fog.show_light(_simulation.fog())
	if _running:
		_update_interface()

	if _keeps and _simulation.tick() >= _next_save:
		_next_save = _simulation.tick() + AUTOSAVE_INTERVAL
		_save(Saves.AUTO)
	_check_outcome()


## Ist die Partie entschieden, für alle oder wenigstens für den Spieler?
func _check_outcome() -> void:
	var winner := _simulation.winner()
	if _simulation.is_replay():
		_hud.watch.show_progress(_simulation.tick(), _simulation.last_tick())
		if _simulation.tick() < _simulation.last_tick():
			return
		if winner < 0:
			_set_running(false)
			_hud.watch.hide()
			_hud.show_menu("Hier endet die Aufzeichnung.")
			return
	if winner >= 0:
		_set_running(false)
		_hud.hide_menu()
		_is_over = true
		_keeps = _keeps or _simulation.is_online()
		_keep_record()
		_reveal()
		_show_results(winner, false)
		return
	if _watching or _simulation.tick() % ROLL_CALL > 0:
		return
	var players := _simulation.players()
	if players[_own].is_alive:
		return
	if range(players.size()).any(func(p: int) -> bool: return players[p].is_alive and Sides.are_allied(p, _own)):
		_watch(_own)
		_hud.notify("Deine Truppen sind geschlagen. Deine Verbündeten kämpfen weiter.")
		_tell("beaten", "lost")
	elif _online.is_playing:
		# Die anderen brauchen diesen Rechner noch nicht zu vertreten, er rechnet einfach weiter mit.
		_watch(-1)
		_hud.notify("Deine Truppen sind geschlagen. Du siehst den anderen zu.")
		_tell("beaten", "lost")
	else:
		_set_running(false)
		_show_results(-1, true)


## `winner` ist -1, wenn nur der Spieler ausgeschieden ist und andere weiterkämpfen.
func _show_results(winner: int, can_watch: bool) -> void:
	_hud.watch.hide()
	var report := MatchReport.new(_simulation)
	for player in _factions.size():
		report.plans.append(_plans(player))
	var clock := Briefing.clock(_seconds())
	if Sides.own < 0:
		var team := range(_factions.size()).filter(func(player: int) -> bool: return Sides.are_allied(player, winner))
		var heroes := PackedStringArray(team.map(func(player: int) -> String: return "%s (%s)" % [Sides.title(player), report.factions[player]]))
		_sounds.signal_with("victory")
		_hud.results.show_results("Entschieden", Hud.GOOD, "Nach %s Minuten hat gesiegt: %s." % [clock, ", ".join(heroes)], report, "", "", can_watch)
		return
	var own := report.records[_own]
	var best := ""
	if own.best_kind >= 0:
		best = "Erfolgreichste Einheit: %s, zerstörte Gegner im Wert von %s Nachschub" % [_world.unit_types[own.best_kind].name, Hud.format_number(own.best_worth)]
	var won := winner >= 0 and Sides.are_allied(winner, _own)
	var career := ""
	if _counts and not _simulation.is_replay():
		_counts = false
		career = Career.new().note(report, _own, won, _name_foes(), Landscapes.about(_simulation.map_text()).name, _simulation.fingerprint())
	_sounds.signal_with("victory" if won else "defeat")
	_speech.tell("victory" if won else "defeat")
	_hud.results.show_results("Sieg" if won else "Niederlage", Hud.GOOD if won else Hud.BAD, _explain_outcome(won, clock), report, best, career, can_watch)


## Wogegen der Spieler antrat, für die Bilanz: andere Menschen oder der stärkste Computer
func _name_foes() -> String:
	var hardest := -1
	for foe in Sides.foes_of(_own):
		var computer: int = Sides.seats[foe].get("computer", -1)
		if computer < 0 and _simulation.strategies(foe).is_empty():
			return "Menschen"
		hardest = maxi(hardest, computer)
	return "Computer, %s" % _simulation.difficulty_names()[maxi(hardest, 0)]


## Warum die Partie für den Spieler so ausging
func _explain_outcome(won: bool, clock: String) -> String:
	var foes := Sides.foes_of(_own)
	var us := "Ihr habt" if foes.size() < _factions.size() - 1 else "Du hast"
	var them := "Der Gegner hat" if foes.size() == 1 else "Die Gegner haben"
	var players := _simulation.players()
	var is_undecided: bool = players[_own].is_alive and foes.any(func(foe: int) -> bool: return players[foe].is_alive)
	if is_undecided:
		var best := foes.map(func(foe: int) -> int: return _simulation.score(foe)).max() as int
		return "Die Zeit ist um. %s Gegner im Wert von %s Nachschub zerstört, %s %s." % [
			us, Hud.format_number(_simulation.score(_own)), "der Gegner" if foes.size() == 1 else "das beste andere Team", Hud.format_number(best)]
	var loss := "keine Kommandozentrale mehr" if _simulation.terms().goal == 1 else "nichts mehr" if won else "alles verloren"
	return "%s nach %s Minuten %s." % [them if won else us, clock, loss]


## Spielweisen eines Computers, der Reihe nach als [Beginn in Sekunden, Name]
func _plans(player: int) -> Array:
	var stances := _simulation.stance_names()
	var focuses := _simulation.focus_names()
	return _simulation.strategies(player).map(func(plan: Dictionary) -> Array:
		return [plan.seconds, "%s, %s" % [stances[plan.stance], focuses[plan.focus]]])


## Antwort auf Auswahl und Befehle: möglichst gesprochen, sonst als Ton. Ablehnen und Bauen hört man immer auch.
func _react(tone: String, occasion: String, units: Array) -> void:
	var is_spoken := false
	if occasion in Speech.REPORTS:
		is_spoken = _speech.tell(occasion)
	elif occasion:
		is_spoken = _speech.answer(occasion, units)
	if not is_spoken or tone in ["deny", "place"]:
		_sounds.signal_with(tone)


## Lagemeldung, ohne Aufnahme als Ton
func _tell(report: String, tone: String) -> void:
	if not _speech.tell(report):
		_sounds.signal_with(tone)


## Meldet, sobald ein Schlag nachgeladen ist.
func _watch_strikes(strikes: Array[Dictionary]) -> void:
	for strike in strikes:
		if strike.seconds > 0.0:
			_loading[strike.weapon] = true
		elif _loading.erase(strike.weapon):
			_speech.tell("strike_ready")


func _promote(event: Dictionary) -> void:
	if _world.vehicles.has(event.unit):
		var rank: Dictionary = _hud.panel.ranks[event.rank - 1]
		_report(UpgradeCard.STAR, "%%s: %s" % rank.name, _world.vehicles[event.unit])
		_speech.call_in("promoted", _world.vehicles[event.unit])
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
	var key := event as InputEventKey
	if key.pressed and not key.echo and key.physical_keycode in [KEY_ENTER, KEY_KP_ENTER] and not key.alt_pressed and _running and _online.is_playing:
		_hud.chat.write(not key.shift_pressed and Sides.has_human_ally())
		get_viewport().set_input_as_handled()
		return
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
	# Beim Bauen dreht dieselbe Taste das Gebäude.
	if event.is_action_pressed("development") and _running and _commander.placing < 0:
		_hud.toggle_development()
	if event.is_action_pressed("players") and _running:
		_hud.toggle_players()
	if event.is_action_pressed("faster") and _running:
		_change_tempo(1)
	if event.is_action_pressed("slower") and _running:
		_change_tempo(-1)
	if event.is_action_pressed("quick_save") and _running and not _simulation.is_replay() and not _is_shared():
		if _save(Saves.QUICK):
			_hud.notify("Gespeichert. %s kehrt hierher zurück." % Keys.label(&"quick_load"))
	if event.is_action_pressed("quick_load") and not _online.is_open() and not Saves.read_notes(Saves.QUICK).is_empty():
		_load(Saves.QUICK)
	if event.is_action_pressed("menu"):
		if _hud.menu.visible and _hud.menu.go_back():
			return
		if _running and (_hud.development.visible or _hud.players.visible):
			_hud.development.hide()
			_hud.players.hide()
		else:
			_toggle_pause()


## Meldet, dass etwas mit anderen zusammen nicht geht.
func _is_shared() -> bool:
	if _online.is_playing:
		_hud.notify("In einer gemeinsamen Partie geht das nicht.")
	return _online.is_playing


func _change_tempo(step: int) -> void:
	if _online.is_playing and not _online.is_host():
		_hud.notify("Das Tempo bestimmt der Gastgeber.")
		return
	if _watching and not _online.is_playing:
		return
	var next := TEMPOS.find(_tempo) + step
	if next >= 0 and next < TEMPOS.size():
		_tempo = TEMPOS[next]
		if _online.is_playing:
			_online.network.set_tempo(roundi(_tempo * 100.0))
	_hud.notify("Spieltempo %d %%" % roundi(_tempo * 100.0))


## Sagt an, wenn der Frieden endet oder die Zeit knapp wird.
func _watch_clock() -> void:
	var is_truce := _simulation.truce_left() > 0.0
	if _was_truce and not is_truce:
		_hud.notify("Der Frieden ist vorbei. Ab jetzt wird geschossen.")
		_sounds.signal_with("alarm")
	_was_truce = is_truce
	var left := ceili(_simulation.time_left())
	for mark: int in LAST_CALLS:
		if left == mark and _announced_left != mark:
			_announced_left = mark
			_hud.notify("Noch %s bis zum Ende." % ("eine Minute" if mark == 60 else "%d Minuten" % (mark / 60)))
			_sounds.signal_with("alarm")


func _watch_stock(stock: int) -> void:
	var calls := _count_stock_calls(stock)
	if calls > _stock_calls and not _watching:
		_hud.notify(STOCK_CALLS[calls - 1][1])
		_tell(STOCK_CALLS[calls - 1][2], "lost")
	_stock_calls = calls


func _count_stock_calls(stock: int) -> int:
	return STOCK_CALLS.filter(func(call_: Array) -> bool: return stock >= 0 and stock <= call_[0]).size()


func _toggle_pause() -> void:
	if _seek < 0 and not _world.structure_types.is_empty() and not _is_over and not _hud.results.visible and (_running or _hud.menu.can_resume):
		_set_running(not _running)
		if not _running:
			_hud.chat.stop()
			_hud.show_menu("Die Partie läuft weiter. Esc kehrt zurück." if _online.is_playing else "Pause. Esc setzt fort.", true)


## Schlägt nach, was ausgewählt ist, und hält so lange das Gefecht an.
func _open_handbook() -> void:
	if _world.structure_types.is_empty():
		return
	var units := _commander.selection()
	var structure := _commander.selected_structure()
	_reading = _running
	if _running:
		_set_running(false)
	var foes := Sides.foes_of(_own)
	var enemy := _factions[foes[0] if foes else 1]
	if structure:
		_hud.handbook.open_structure(structure.kind, _factions[_own], enemy)
	elif units:
		_hud.handbook.open_unit(units[0].kind, enemy)
	else:
		_hud.handbook.open(_factions[_own], enemy)


func _close_handbook() -> void:
	if _reading:
		_reading = false
		_set_running(true)


func _jump(at: Vector2) -> void:
	_camera.jump_to(at)


## Wählt reihum Pioniere und Transporter aus, die nichts zu tun haben.
func _next_idle() -> void:
	var ids := Array(_simulation.idle_workers(_me)).filter(func(id: int) -> bool: return _world.vehicles.has(id))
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
		if _simulation.tick() == 0 and not _watching:
			_speech.tell("start")
	else:
		_hud.panel.hide()
		_hud.development.hide()
		_hud.players.hide()


func _update_interface() -> void:
	_camera.covered = maxf(_hud.panel.size.y if _hud.panel.visible else 0.0, _hud.minimap.size.y) + 16.0
	if _hud.players.visible:
		_hud.players.update(_simulation.players(), _simulation.faction_names(), _simulation.difficulty_names(), _simulation.supplies(_own) if not _watching else 0)
	if _me == NOBODY:
		_hud.panel.show_selection(_commander.selection(), null, {}, null)
		_show_ground()
		return
	var supplies := _simulation.supplies(_me)
	_hud.show_supplies(supplies)
	_hud.show_time(_seconds(), ceili(_simulation.truce_left()), ceili(_simulation.time_left()))
	_watch_clock()
	_watch_stock(_simulation.home_stock(_me))
	_hud.show_units(_commander.unit_count(_me), 0 if _watching else _simulation.idle_workers(_me).size())
	var power := _simulation.power(_me)
	_hud.show_power(power)
	var is_powered := _simulation.is_powered(_me)
	if power.x < power.y and not _power_short:
		_hud.notify("Strommangel! Deine Werke arbeiten langsamer, %s." % ("Stellungen und Werkstätten laufen mit Notstrom" if is_powered else "Flugabwehr und Werkstätten ruhen"))
		_tell("power_short", "lost")
	elif power.x >= power.y and _power_short:
		_speech.tell("power_back")
	_power_short = power.x < power.y
	_hud.panel.power_short = _power_short
	_hud.panel.backed_up = is_powered
	_world.show_blackout(_me, not is_powered)
	_hud.show_development(_simulation.points(_me), _simulation.upgrade_states(_me))
	var strikes := _simulation.strikes(_me)
	_hud.show_strikes(strikes, _world.weapon_types, _commander.aiming)
	_watch_strikes(strikes)
	var structure := _commander.selected_structure()
	_hud.panel.mission = _commander.mission
	_hud.panel.project_states = _simulation.project_states(_me)
	_hud.panel.faction = _factions[_me]
	_hud.panel.flares.clear()
	for vehicle in _commander.selection():
		if vehicle.type.flies:
			_hud.panel.flares[vehicle.id] = _simulation.flares_of(vehicle.id)
	_hud.panel.show_selection(_commander.selection(), structure, _pipeline_plan(structure), _commander.selected_house())
	_show_ground()
	_hud.panel.update_actions(supplies, func(kind: int) -> bool: return _world.has_structure(_me, kind))


## Was es kostet, den gewählten Förderturm anzuschließen. Die Suche nach dem Weg lohnt nicht in jedem
## Bild.
func _pipeline_plan(structure: StructureView) -> Dictionary:
	if not structure or not structure.type.income or not structure.is_complete():
		_plan = {}
		return _plan
	if _plan.is_empty() or _plan_for != structure.id or _simulation.tick() - _plan_tick >= PLAN_INTERVAL:
		_plan = _simulation.pipeline_plan(_me, structure.id)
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
		_tell("pipeline_on", "done")
	else:
		_hud.report(preload("res://assets/icons/alert.svg"), "Pipeline unterbrochen", at, Hud.BAD)
		_tell("pipeline_off", "lost")


func _report_landmark(event: Dictionary) -> void:
	var landmark: LandmarkView = _world.landmarks.get(event.landmark)
	if not landmark:
		return
	var at := Vector2(landmark.position.x, landmark.position.z)
	if event.player == _me:
		_hud.report(preload("res://assets/icons/done.svg"), "%s besetzt" % landmark.type.name, at)
		_tell("captured", "done")
	elif event.previous == _me:
		_hud.report(preload("res://assets/icons/lost.svg"), "%s verloren" % landmark.type.name, at, Hud.BAD)
		_tell("capture_lost", "lost")
	elif Sides.are_allied(event.player, _me):
		_hud.report(preload("res://assets/icons/done.svg"), "Verbündete haben etwas besetzt: %s" % landmark.type.name, at)
	elif _me == NOBODY:
		_hud.report(preload("res://assets/icons/done.svg"), "%s hat besetzt: %s" % [Sides.title(event.player), landmark.type.name], at)
	else:
		_hud.report(preload("res://assets/icons/alert.svg"), "Der Gegner hat etwas besetzt: %s" % landmark.type.name, at, Hud.BAD)
		_speech.tell("enemy_captured")


## Meldet ein zerstörtes ziviles Gebäude. Brennt es, warnt die Lage, wer eigene Leute danebenstehen hat.
func _report_ruin(event: Dictionary) -> void:
	var landmark: LandmarkView = _world.landmarks.get(event.landmark)
	if not landmark:
		return
	var at := Vector2(landmark.position.x, landmark.position.z)
	var title: String = landmark.type.name
	if event.previous == _me and _me != NOBODY:
		_hud.report(preload("res://assets/icons/lost.svg"), "%s zerstört" % title, at, Hud.BAD)
		_tell("capture_ruined", "lost")
	elif event.previous >= 0 and Sides.are_allied(event.previous, _me):
		_hud.report(preload("res://assets/icons/lost.svg"), "Verbündete haben etwas verloren: %s" % title, at, Hud.BAD)
	else:
		_hud.report(preload("res://assets/icons/attack.svg"), "%s zerstört" % title, at)
	if landmark.type.fire_seconds and _me != NOBODY:
		var near := func(view: EntityView) -> bool: return view.player == _me and landmark.covers(view.position, landmark.type.fire_radius + 4.0)
		if _world.vehicles.values().any(near) or _world.structures.values().any(near):
			_hud.notify("Achtung, die %s brennt! Zieh deine Leute dort ab." % title)
			_speech.tell("fire")


func _report_rebuilt(event: Dictionary) -> void:
	var landmark: LandmarkView = _world.landmarks.get(event.landmark)
	if not landmark:
		return
	_hud.report(preload("res://assets/icons/work.svg"), "%s wieder aufgebaut" % landmark.type.name, Vector2(landmark.position.x, landmark.position.z))
	if event.player == _me:
		_tell("built", "done")


func _report_donation(event: Dictionary) -> void:
	var amount := Hud.format_number(event.supplies)
	if event.to == _me:
		_hud.notify("%s schenkt dir %s Nachschub." % [Sides.title(event.from), amount])
		_tell("donated", "done")
	elif event.from == _me:
		_hud.notify("%s Nachschub an %s übergeben." % [amount, Sides.title(event.to)])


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
	_speech.tell("developed")
	for structure: StructureView in _world.structures.values():
		if structure.player == _me:
			_hud.report(UpgradeCard.STAR, "%s entwickelt" % upgrade.name, Vector2(structure.position.x, structure.position.z), UpgradeCard.GOLD)
			return


func _report_project(index: int) -> void:
	var project := _hud.panel.project_types[index]
	_tell("researched", "done")
	for structure: StructureView in _world.structures.values():
		if structure.player == _me and structure.kind in project.structures:
			_hud.report(CommandPanel.PROJECT_ICONS[project.id], "%s erforscht" % project.name, Vector2(structure.position.x, structure.position.z))
			return


## Wem gehört, was in diesem Umkreis steht oder fährt?
func _players_near(at: Vector2, radius: float) -> Array[int]:
	var near: Array[int] = []
	var views: Array = _world.vehicles.values() + _world.structures.values() + _world.pipes.values() + _world.works.values()
	views.append_array(_world.houses.values() + _world.landmarks.values())
	for view: EntityView in views:
		if view.player < 0 or near.has(view.player):
			continue
		var size: Vector2 = view.state.size if view is StructureView else Vector2.ZERO
		if at.distance_to(Vector2(view.position.x, view.position.z)) <= radius + size.length() / 2.0:
			near.append(view.player)
	return near


## Kündigt einen Schlag an, der diesen Spieler etwas angeht: den eigenen, den eines Verbündeten und jeden, der
## eigene Leute oder die eines Verbündeten treffen kann.
func _announce_strike(event: Dictionary) -> void:
	var weapon := _world.weapon_types[event.weapon]
	var own: bool = event.player == _me
	var friendly: bool = own or Sides.are_allied(event.player, _me)
	var near := _players_near(event.position, _commander.reach_of(event.weapon) + STRIKE_MARGIN)
	var is_mine := near.has(_me)
	if _me != NOBODY and not friendly and not is_mine and not near.any(func(p: int) -> bool: return Sides.are_allied(p, _me)):
		return
	_commander.warn(event.position, event.weapon, friendly)
	if _me == NOBODY or friendly and not own:
		_hud.report(preload("res://assets/icons/attack.svg"), "%s: %s unterwegs" % [Sides.title(event.player), weapon.name], event.position)
	elif own:
		_hud.report(preload("res://assets/icons/attack.svg"), "%s unterwegs" % weapon.name, event.position)
		_speech.tell("strike_own")
	elif not is_mine:
		_hud.report(preload("res://assets/icons/alert.svg"), "Beschuss bei Verbündeten: %s" % weapon.name, event.position)
	else:
		_hud.notify("Achtung, Beschuss: %s!" % weapon.name)
		_sounds.signal_with("siren")
		_speech.tell("strike_incoming")
		_hud.minimap.alarm(event.position)
		_hud.report(preload("res://assets/icons/alert.svg"), "Beschuss: %s" % weapon.name, event.position, Hud.BAD)


func _report_jamming(event: Dictionary) -> void:
	var own: bool = event.player == _me
	if _me == NOBODY or not own and Sides.are_allied(event.player, _me):
		return
	var is_strike := not _world.unit_types.any(func(type: Dictionary) -> bool: return type.weapon_index == event.weapon)
	_hud.report(preload("res://assets/icons/jammed.svg"), ("%s ist gestört" % ("Dein Drohnenschlag" if is_strike else "Deine Drohne")) if own else "Drohne abgelenkt", event.position, Hud.BAD if own else Hud.GOOD)
	if own:
		_speech.tell("strike_jammed" if is_strike else "drone_jammed")


## Meldet ein fertiges Gebäude oder seinen Ausbau.
func _announce(id: int, is_annex := false) -> void:
	var structure: StructureView = _world.structures.get(id)
	if structure and structure.player == _me:
		var title: String = structure.planned_annex().name if is_annex else structure.type.name
		_hud.report(preload("res://assets/icons/done.svg"), "%s fertiggestellt" % title, Vector2(structure.position.x, structure.position.z))
		_tell("annex_built" if is_annex else "built", "done")


## Meldet den Verlust eigener Einheiten und Gebäude.
func _mourn(id: int, is_decoy := false) -> void:
	var lost: EntityView = _world.vehicles.get(id)
	if not lost:
		lost = _world.structures.get(id)
	if lost and lost.player == _me and is_decoy:
		_hud.report(preload("res://assets/icons/decoy.svg"), "Attrappe zerstört", Vector2(lost.position.x, lost.position.z))
	elif lost and lost.player == _me:
		_report(preload("res://assets/icons/lost.svg"), "%s verloren", lost, Hud.BAD)
		_tell("unit_lost" if lost is VehicleView else "building_lost", "lost")


func _report(symbol: Texture2D, text: String, view: EntityView, color := Hud.GOOD) -> void:
	_hud.report(symbol, text % view.type.name, Vector2(view.position.x, view.position.z), color)


## Meldet Treffer auf eigene Gebäude und Transporter, die man vielleicht gerade nicht im Blick hat.
func _warn(hit: int) -> void:
	var own: VehicleView = _world.vehicles.get(hit)
	if own and own.player == _me and own.type.armed and not own.is_decoy and not own.aboard:
		_speech.call_in("hit", own)
	var text := ""
	var report := ""
	var target: EntityView = null
	if _world.structures.has(hit) and _world.structures[hit].player == _me:
		target = _world.structures[hit]
		text = "Deine Basis wird angegriffen!"
		report = "base_attacked"
	elif _world.vehicles.has(hit) and _world.vehicles[hit].player == _me and _world.vehicles[hit].type.hauls:
		target = _world.vehicles[hit]
		text = "Deine Transporter werden angegriffen!"
		report = "haulers_attacked"
	elif _world.vehicles.has(hit) and _world.vehicles[hit].player == _me and _world.vehicles[hit] is TransportView:
		target = _world.vehicles[hit]
		text = "Dein Transportflugzeug wird beschossen!"
		report = "plane_attacked"
	elif _world.pipes.has(hit) and _world.pipes[hit].player == _me:
		target = _world.pipes[hit]
		text = "Deine Pipeline wird angegriffen!"
		report = "pipeline_attacked"
	if target:
		_sound_alarm(text, report, target)


## Schlägt Alarm, aber nicht dauernd. `report` ist die Meldung der Lage oder leer.
func _sound_alarm(text: String, report: String, target: EntityView) -> void:
	if _simulation.tick() < _next_alarm:
		return
	_hud.notify(text)
	_sounds.signal_with("alarm")
	if report:
		_speech.tell(report)
	_hud.minimap.alarm(Vector2(target.position.x, target.position.z))
	_next_alarm = _simulation.tick() + ALARM_PAUSE
