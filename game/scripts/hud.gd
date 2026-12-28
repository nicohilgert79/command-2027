# SPDX-License-Identifier: GPL-3.0-or-later
class_name Hud
extends Control
## Startmenü, Anzeige der Vorräte, Meldungen.

signal start_requested(own_faction: int, enemy_faction: int, difficulty: int, map: String)
signal pause_requested
signal idle_requested
signal jump_requested(at: Vector2)
signal settings_changed
## Ein Knopf für einen Schlag wurde gedrückt.
signal strike_requested(weapon: int)
## Die Auswertung wurde geschlossen.
signal results_closed
## Das Feldhandbuch soll aufgehen.
signal handbook_requested

## Tasten für Schläge, eine Reihe über den Tasten zum Bauen
const STRIKE_KEYS: Array[Key] = [KEY_Y, KEY_U, KEY_I, KEY_O]
const FEED_SECONDS := 7.0
const FEED_LINES := 6
const GOOD := Color(0.65, 0.88, 0.56)
const BAD := Color(1.0, 0.52, 0.42)

var settings: Settings
var _notice_tween: Tween
var _faction_group := ButtonGroup.new()
var _map_group := ButtonGroup.new()
## Einnahmen der letzten Minute: je Lieferung Spielzeit in Sekunden und Menge.
var _deliveries: Array[Vector2i] = []
## Knöpfe für Schläge nach Waffe.
var _strike_buttons: Dictionary[int, ActionButton] = {}
var _can_develop := false
var _ground_info := GroundInfo.new()
var results := Results.new()
var handbook := Handbook.new()

@onready var panel: CommandPanel = $Selection
@onready var minimap: Minimap = $Minimap
@onready var development: Development = $Development
@onready var _menu: Control = $Menu
@onready var _message: Label = %Message
@onready var _factions: HBoxContainer = %Factions
@onready var _maps: HBoxContainer = %Maps
@onready var _enemy: OptionButton = %EnemyFaction
@onready var _difficulty: OptionButton = %Difficulty
@onready var _start: Button = %Start
@onready var _resume: Button = %Resume
@onready var _supplies: Label = %Supplies
@onready var _income: Label = %Income
@onready var _power: Label = %Power
@onready var _load: ProgressBar = %Load
@onready var _units: Label = %Units
@onready var _clock: Label = %Clock
@onready var _idle: Button = %Idle
@onready var _points: Button = %Points
@onready var _strikes: VBoxContainer = %Strikes
@onready var _feed: VBoxContainer = %Feed
@onready var _notice: Label = $Notice


func _ready() -> void:
	add_child(results)
	results.closed.connect(results_closed.emit)
	add_child(handbook)
	add_child(_ground_info)
	move_child(_ground_info, minimap.get_index())
	# Die Höhe des Textes steht erst nach dem Umbruch fest.
	_ground_info.resized.connect(_place_ground_info)
	_start.pressed.connect(_request_start)
	_resume.pressed.connect(pause_requested.emit)
	(%Pause as Button).pressed.connect(pause_requested.emit)
	(%Quit as Button).pressed.connect(func() -> void: get_tree().quit())
	(%ShowHelp as Button).pressed.connect(handbook_requested.emit)
	(%ShowSettings as Button).toggled.connect(func(on: bool) -> void: (%Settings as Control).visible = on)
	_idle.pressed.connect(idle_requested.emit)
	_points.pressed.connect(toggle_development)
	_points.tooltip_text = "Punkte für zerstörte Gegner. Öffnet die Entwicklung  [%s]" % ActionButton.key_name(KEY_R)


## Zahl mit Punkt als Tausendertrennung.
static func format_number(value: int) -> String:
	var text := str(value)
	for at in range(text.length() - 3, 0, -3):
		text = text.insert(at, ".")
	return text


## `pictures` zeigt je Fraktion ein typisches Fahrzeug.
func set_choices(factions: PackedStringArray, pictures: Array[Texture2D], difficulties: PackedStringArray) -> void:
	for i in factions.size():
		var card := FactionCard.new(factions[i], Briefing.FACTIONS[i], pictures[i], _faction_group)
		_factions.add_child(card)
		_enemy.add_icon_item(Briefing.FACTIONS[i].flag, factions[i])
	_enemy.add_item("Zufällig")
	(_factions.get_child(1) as FactionCard).button_pressed = true
	_enemy.select(_enemy.item_count - 1)
	for difficulty in difficulties:
		_difficulty.add_item(difficulty)
	_difficulty.select(1)
	for map in Landscapes.MAPS:
		_maps.add_child(MapCard.new(Landscapes.read(map), _map_group))
	(_maps.get_child(0) as MapCard).button_pressed = true


func set_settings(value: Settings) -> void:
	settings = value
	var quality: OptionButton = %Quality
	for title in Settings.QUALITIES:
		quality.add_item(title)
	quality.select(settings.quality)
	quality.item_selected.connect(func(index: int) -> void: _change("quality", index))
	var scales: OptionButton = %Scale
	for step in Settings.SCALES:
		scales.add_item("%d %%" % roundi(step * 100))
		if is_equal_approx(step, settings.scale):
			scales.select(scales.item_count - 1)
	scales.item_selected.connect(func(index: int) -> void: _change("scale", Settings.SCALES[index]))
	var volume: HSlider = %Volume
	volume.value = settings.volume * 100.0
	volume.value_changed.connect(func(percent: float) -> void: _change("volume", percent / 100.0))
	var speed: HSlider = %ScrollSpeed
	speed.value = settings.scroll_speed * 100.0
	speed.value_changed.connect(func(percent: float) -> void: _change("scroll_speed", percent / 100.0))
	var fullscreen: CheckBox = %Fullscreen
	fullscreen.button_pressed = settings.fullscreen
	fullscreen.toggled.connect(func(on: bool) -> void: _change("fullscreen", on))
	var edge: CheckBox = %EdgeScroll
	edge.button_pressed = settings.edge_scroll
	edge.toggled.connect(func(on: bool) -> void: _change("edge_scroll", on))


func toggle_fullscreen() -> void:
	var fullscreen: CheckBox = %Fullscreen
	fullscreen.button_pressed = not fullscreen.button_pressed


func _change(key: String, value: Variant) -> void:
	settings.set(key, value)
	settings.save()
	settings_changed.emit()


func _request_start() -> void:
	var own := _faction_group.get_pressed_button().get_index()
	var enemy := _enemy.selected
	if enemy == _enemy.item_count - 1:
		enemy = randi() % (_enemy.item_count - 1)
	start_requested.emit(own, enemy, _difficulty.selected, Landscapes.MAPS[_map_group.get_pressed_button().get_index()])


## `can_resume` bietet an, die laufende Partie fortzusetzen.
func show_menu(message: String, can_resume := false) -> void:
	_message.text = message
	_resume.visible = can_resume
	_start.text = "Neues Gefecht" if can_resume else "Gefecht beginnen"
	_menu.show()


func hide_menu() -> void:
	_menu.hide()
	results.hide()


## Vergisst alles aus der vorigen Partie. `faction` ist die Fraktion des Spielers.
func reset(faction: int) -> void:
	_deliveries.clear()
	_strike_buttons.clear()
	_can_develop = false
	development.reset(faction)
	for button in _strikes.get_children():
		button.queue_free()
	for line in _feed.get_children():
		line.queue_free()


func show_supplies(amount: int) -> void:
	_supplies.text = format_number(amount)


func add_income(amount: int, seconds: int) -> void:
	_deliveries.append(Vector2i(seconds, amount))


func show_time(seconds: int) -> void:
	@warning_ignore("integer_division")
	_clock.text = "%d:%02d" % [seconds / 60, seconds % 60]
	while _deliveries and _deliveries[0].x < seconds - 60:
		_deliveries.pop_front()
	var income := 0
	for delivery in _deliveries:
		income += delivery.y
	_income.text = "+%s/min" % format_number(income) if income else ""


func show_units(count: int, idle: int) -> void:
	_units.text = str(count)
	_idle.visible = idle > 0
	_idle.text = str(idle)


## `power` ist der erzeugte und der verbrauchte Strom.
func show_power(power: Vector2i) -> void:
	var is_short := power.x < power.y
	_power.text = "%d / %d" % [power.x, power.y]
	_power.modulate = BAD if is_short else Color.WHITE
	_load.value = power.y / maxf(power.x, 1.0)
	_load.modulate = BAD if is_short else Color.WHITE


func toggle_development() -> void:
	development.visible = not development.visible


## `states` stammt aus `RtsSimulation.upgrade_states`.
func show_development(points: int, states: PackedStringArray) -> void:
	_points.text = format_number(points)
	var can_develop := states.has("available")
	if can_develop != _can_develop:
		_can_develop = can_develop
		_points.modulate = Color(1.25, 1.2, 1.0) if can_develop else Color(0.82, 0.82, 0.82)
		if can_develop:
			notify("Neue Entwicklung möglich  [%s]" % ActionButton.key_name(KEY_R))
	if development.visible:
		development.update(points, states)


## `strikes` stammt aus `RtsSimulation.strikes`, `aiming` ist die Waffe, für die gerade ein Ziel
## gesucht wird.
func show_strikes(strikes: Array[Dictionary], weapons: Array[Dictionary], aiming: int) -> void:
	for strike in strikes:
		var weapon := weapons[strike.weapon]
		if not _strike_buttons.has(strike.weapon):
			var fresh := ActionButton.new(Vector2(112, 84))
			fresh.picture = panel.portraits.missile(strike.weapon)
			fresh.title = weapon.name
			fresh.tooltip_text = "[b]%s[/b]\n%s\n\nKlicke danach auf das Ziel." % [weapon.name, Briefing.of_strike(weapon)]
			if _strike_buttons.size() < STRIKE_KEYS.size():
				fresh.set_key(STRIKE_KEYS[_strike_buttons.size()])
			fresh.pressed.connect(strike_requested.emit.bind(strike.weapon))
			_strikes.add_child(fresh)
			_strike_buttons[strike.weapon] = fresh
		var button := _strike_buttons[strike.weapon]
		var left := ceili(strike.seconds)
		button.update(false, left == 0)
		button.progress = 1.0 - strike.seconds / weapon.seconds if left else 0.0
		@warning_ignore("integer_division")
		button.note = "%d:%02d" % [left / 60, left % 60] if left else ""
		button.active = strike.weapon == aiming


## Hinweis zum Boden unter der Maus, über der Übersichtskarte.
func show_ground(ground: Dictionary, who: String) -> void:
	_ground_info.show_ground(ground, who)
	_place_ground_info()


func _place_ground_info() -> void:
	_ground_info.position = Vector2(minimap.get_rect().end.x - _ground_info.size.x, minimap.position.y - _ground_info.size.y - 8.0)


## Kurze Meldung in der Mitte, für alles, was sofort wichtig ist.
func notify(text: String) -> void:
	_notice.text = text
	_notice.modulate.a = 1.0
	if _notice_tween:
		_notice_tween.kill()
	_notice_tween = create_tween()
	_notice_tween.tween_interval(2.5)
	_notice_tween.tween_property(_notice, "modulate:a", 0.0, 0.8)


## Zeile links oben. Ein Klick darauf springt dorthin, wo es passiert ist.
func report(symbol: Texture2D, text: String, at: Vector2, color := GOOD) -> void:
	var line := Button.new()
	line.icon = symbol
	line.text = text
	line.alignment = HORIZONTAL_ALIGNMENT_LEFT
	line.focus_mode = Control.FOCUS_NONE
	line.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	line.add_theme_constant_override("icon_max_width", 18)
	line.add_theme_font_size_override("font_size", 15)
	line.add_theme_color_override("icon_normal_color", color)
	line.pressed.connect(jump_requested.emit.bind(at))
	_feed.add_child(line)
	if _feed.get_child_count() > FEED_LINES:
		_feed.get_child(0).free()
	var tween := line.create_tween()
	tween.tween_interval(FEED_SECONDS)
	tween.tween_property(line, "modulate:a", 0.0, 1.0)
	tween.tween_callback(line.queue_free)
