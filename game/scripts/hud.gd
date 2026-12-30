# SPDX-License-Identifier: GPL-3.0-or-later
class_name Hud
extends Control
## Anzeige der Vorräte, Meldungen und alles, was darüber aufgeht: Menü, Handbuch, Auswertung.

signal pause_requested
signal idle_requested
signal jump_requested(at: Vector2)
## Ein Knopf für einen Schlag wurde gedrückt.
signal strike_requested(weapon: int)

## Tasten für Schläge, eine Reihe über den Tasten zum Bauen
const STRIKE_KEYS: Array[StringName] = [&"strike_1", &"strike_2", &"strike_3", &"strike_4"]
const FEED_SECONDS := 7.0
const FEED_LINES := 6
const GOOD := Color(0.65, 0.88, 0.56)
const BAD := Color(1.0, 0.52, 0.42)
const CAUTION := Color(1.0, 0.82, 0.4)

var _notice_tween: Tween
var _subtitle_tween: Tween
var _subtitle := Label.new()
## Einnahmen der letzten Minute: je Lieferung Spielzeit in Sekunden und Menge.
var _deliveries: Array[Vector2i] = []
## Knöpfe für Schläge nach Waffe.
var _strike_buttons: Dictionary[int, ActionButton] = {}
var _can_develop := false
var _ground_info := GroundInfo.new()
var results := Results.new()
var handbook := Handbook.new()
var menu := Menu.new()
var players := PlayersPanel.new()
var watch := WatchBar.new()
var drone_picture := DronePicture.new()
var chat := Chat.new(true)
var waiting := WaitPanel.new()

@onready var panel: CommandPanel = $Selection
@onready var minimap: Minimap = $Minimap
@onready var development: Development = $Development
@onready var _status: Control = $Status
@onready var _players: Button = %Players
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
	add_child(players)
	add_child(watch)
	add_child(_ground_info)
	move_child(_ground_info, minimap.get_index())
	add_child(drone_picture)
	move_child(drone_picture, minimap.get_index())
	drone_picture.jump_requested.connect(jump_requested.emit)
	_add_subtitle()
	_add_chat()
	add_child(waiting)
	add_child(menu)
	add_child(results)
	add_child(handbook)
	# Die Höhe des Textes steht erst nach dem Umbruch fest.
	_ground_info.resized.connect(_place_ground_info)
	(%Pause as Button).pressed.connect(pause_requested.emit)
	_players.pressed.connect(toggle_players)
	_idle.pressed.connect(idle_requested.emit)
	_points.pressed.connect(toggle_development)
	refresh_keys()


func set_subtitle_size(points: int) -> void:
	_subtitle.add_theme_font_size_override("font_size", points)


## Schreibt überall die Tasten hin, die gerade gelten.
func refresh_keys() -> void:
	_points.tooltip_text = "Punkte für zerstörte Gegner. Öffnet die Entwicklung  [%s]" % Keys.label(&"development")
	_idle.tooltip_text = "Untätige Pioniere und Transporter  [%s]" % Keys.label(&"next_idle")
	_players.tooltip_text = "Wer mitspielt, und Nachschub für Verbündete  [%s]" % Keys.label(&"players")
	for i in _strike_buttons.size():
		if i < STRIKE_KEYS.size():
			_strike_buttons.values()[i].set_key(STRIKE_KEYS[i])
	panel.refresh_keys()


func _add_subtitle() -> void:
	_subtitle.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_subtitle.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_subtitle.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_subtitle.offset_bottom = -28.0
	_subtitle.offset_top = -28.0
	_subtitle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_subtitle.modulate.a = 0.0
	_subtitle.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.85))
	_subtitle.add_theme_constant_override("outline_size", 7)
	add_child(_subtitle)


## Unten links über der Leiste, wo sonst nichts steht
func _add_chat() -> void:
	chat.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	chat.grow_vertical = Control.GROW_DIRECTION_BEGIN
	chat.offset_left = 16.0
	chat.offset_right = 16.0 + 520.0
	chat.offset_bottom = -250.0
	chat.offset_top = -250.0
	add_child(chat)
	menu.visibility_changed.connect(func() -> void: chat.visible = not menu.visible)


## Zahl mit Punkt als Tausendertrennung.
static func format_number(value: int) -> String:
	var text := str(value)
	for at in range(text.length() - 3, 0, -3):
		text = text.insert(at, ".")
	return text


func toggle_fullscreen() -> void:
	var fullscreen := menu.settings_page.fullscreen
	fullscreen.button_pressed = not fullscreen.button_pressed


## `can_resume` bietet an, die laufende Partie fortzusetzen.
func show_menu(message: String, can_resume := false) -> void:
	menu.open(message, can_resume)


func hide_menu() -> void:
	menu.hide()
	results.hide()


## Karte, Vorräte und Meldungen gehören zu einer Partie. Hinter dem Hauptmenü stören sie nur.
func show_field(on: bool) -> void:
	minimap.visible = on
	_feed.visible = on
	_notice.visible = on
	if not on:
		show_stores(false)
		for part: Control in [panel, development, players, watch, _ground_info, drone_picture]:
			part.hide()


## Vergisst alles aus der vorigen Partie. `faction` ist die Fraktion des Spielers.
func reset(faction: int) -> void:
	_deliveries.clear()
	_strike_buttons.clear()
	_can_develop = false
	development.reset(faction)
	players.hide()
	watch.hide()
	chat.clear()
	drone_picture.forget()
	_players.visible = Sides.seats.size() > 2
	for button in _strikes.get_children():
		button.queue_free()
	for line in _feed.get_children():
		line.queue_free()


func show_supplies(amount: int) -> void:
	_supplies.text = format_number(amount)


func add_income(amount: int, seconds: int) -> void:
	_deliveries.append(Vector2i(seconds, amount))


## Spielzeit, im Frieden stattdessen, wie lange er noch dauert, und mit Zeitlimit, wie viel Zeit noch bleibt.
## `truce` ist ohne Frieden 0 und `left` ohne Limit -1.
func show_time(seconds: int, truce: int, left: int) -> void:
	_clock.text = Briefing.clock(seconds)
	_clock.tooltip_text = "Spielzeit"
	var color := Color.WHITE
	if truce > 0:
		_clock.text = "Frieden %s" % Briefing.clock(truce)
		_clock.tooltip_text = "So lange schießt noch niemand. Gespielt sind %s Minuten." % Briefing.clock(seconds)
		color = GOOD
	elif left >= 0:
		_clock.text = "noch %s" % Briefing.clock(left)
		_clock.tooltip_text = "Danach siegt, wessen Team Gegner im höheren Wert zerstört hat. Gespielt sind %s Minuten." % Briefing.clock(seconds)
		color = BAD if left < 60 else CAUTION
	_clock.add_theme_color_override("font_color", color)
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
	players.hide()


func toggle_players() -> void:
	players.visible = not players.visible
	development.hide()


## Vorräte, Schläge und Entwicklung gehören zu einem Spieler. Wer alles sieht, braucht sie nicht.
func show_stores(on: bool) -> void:
	_status.visible = on
	_strikes.visible = on
	_idle.visible = _idle.visible and on


## `states` stammt aus `RtsSimulation.upgrade_states`.
func show_development(points: int, states: PackedStringArray) -> void:
	_points.text = format_number(points)
	var can_develop := states.has("available")
	if can_develop != _can_develop:
		_can_develop = can_develop
		_points.modulate = Color(1.25, 1.2, 1.0) if can_develop else Color(0.82, 0.82, 0.82)
		if can_develop:
			notify("Neue Entwicklung möglich  [%s]" % Keys.label(&"development"))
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


## Das Bild einer Drohne liegt darüber, damit beides Platz hat.
func show_drone(player: int, delta: float) -> void:
	drone_picture.player = player
	drone_picture.update(delta)
	if drone_picture.visible:
		var below := _ground_info.position.y if _ground_info.visible else minimap.position.y
		drone_picture.size = drone_picture.get_combined_minimum_size()
		drone_picture.position = Vector2(minimap.get_rect().end.x, below - 8.0) - drone_picture.size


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


## Was gerade gesprochen wird, zum Mitlesen
func show_subtitle(text: String, seconds: float) -> void:
	_subtitle.text = "„%s“" % text
	_subtitle.modulate.a = 1.0
	if _subtitle_tween:
		_subtitle_tween.kill()
	_subtitle_tween = create_tween()
	_subtitle_tween.tween_interval(maxf(seconds, 1.2) + 0.6)
	_subtitle_tween.tween_property(_subtitle, "modulate:a", 0.0, 0.3)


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
