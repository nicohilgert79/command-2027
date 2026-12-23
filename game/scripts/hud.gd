# SPDX-License-Identifier: GPL-3.0-or-later
class_name Hud
extends Control
## Menü, Nachschubanzeige und kurze Meldungen.

signal start_requested(own_faction: int, enemy_faction: int, difficulty: int)

var _notice_tween: Tween

@onready var panel: CommandPanel = $Selection
@onready var minimap: Minimap = $Minimap
@onready var _menu: Control = $Menu
@onready var _message: Label = %Message
@onready var _own: OptionButton = %OwnFaction
@onready var _enemy: OptionButton = %EnemyFaction
@onready var _difficulty: OptionButton = %Difficulty
@onready var _start: Button = %Start
@onready var _supplies: Label = %Supplies
@onready var _power: Label = %Power
@onready var _notice: Label = $Notice


func _ready() -> void:
	_start.pressed.connect(func() -> void:
		start_requested.emit(_own.selected, _enemy.selected, _difficulty.selected))


## Zahl mit Punkt als Tausendertrennung.
static func format_number(value: int) -> String:
	var text := str(value)
	for at in range(text.length() - 3, 0, -3):
		text = text.insert(at, ".")
	return text


func set_choices(factions: PackedStringArray, difficulties: PackedStringArray) -> void:
	for faction in factions:
		_own.add_item(faction)
		_enemy.add_item(faction)
	_own.select(1)
	_enemy.select(3)
	for difficulty in difficulties:
		_difficulty.add_item(difficulty)
	_difficulty.select(1)


func show_menu(message: String) -> void:
	_message.text = message
	_menu.show()


func hide_menu() -> void:
	_menu.hide()


func show_supplies(amount: int) -> void:
	_supplies.text = format_number(amount)


## `power` ist der erzeugte und der verbrauchte Strom.
func show_power(power: Vector2i) -> void:
	_power.text = "%d / %d" % [power.x, power.y]
	_power.modulate = Color(1.0, 0.45, 0.35) if power.x < power.y else Color.WHITE


func notify(text: String) -> void:
	_notice.text = text
	_notice.modulate.a = 1.0
	if _notice_tween:
		_notice_tween.kill()
	_notice_tween = create_tween()
	_notice_tween.tween_interval(2.5)
	_notice_tween.tween_property(_notice, "modulate:a", 0.0, 0.8)
