# SPDX-License-Identifier: GPL-3.0-or-later
class_name Hud
extends Control
## Menü und Anzeige der ausgewählten Einheiten.

signal start_requested(own_faction: int, enemy_faction: int)

@onready var _menu: Control = $Menu
@onready var _message: Label = %Message
@onready var _own: OptionButton = %OwnFaction
@onready var _enemy: OptionButton = %EnemyFaction
@onready var _start: Button = %Start
@onready var _panel: Control = $Selection
@onready var _summary: Label = %Summary
@onready var _details: Label = %Details


func _ready() -> void:
	_start.pressed.connect(func() -> void: start_requested.emit(_own.selected, _enemy.selected))


func set_factions(names: PackedStringArray) -> void:
	for faction in names:
		_own.add_item(faction)
		_enemy.add_item(faction)
	_own.select(1)
	_enemy.select(3)


func show_menu(message: String) -> void:
	_message.text = message
	_menu.show()


func hide_menu() -> void:
	_menu.hide()


## `counts` ordnet jedem ausgewählten Typ seine Anzahl zu.
func show_selection(types: Array[Dictionary], counts: Dictionary[int, int]) -> void:
	_panel.visible = not counts.is_empty()
	var lines := PackedStringArray()
	for kind in counts:
		lines.append("%d × %s" % [counts[kind], types[kind].name])
	_summary.text = "\n".join(lines)
	_details.visible = counts.size() == 1
	if counts.size() == 1:
		var type := types[counts.keys()[0]]
		_details.text = "%s · %s\nVorbild: %s" % [type.role, type.weapon, type.armament]
