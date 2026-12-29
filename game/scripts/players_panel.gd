# SPDX-License-Identifier: GPL-3.0-or-later
class_name PlayersPanel
extends PanelContainer
## Wer mitspielt, wer zu wem hält und wer noch lebt. Verbündeten kann man hier Nachschub schenken.

signal donation_requested(to: int, supplies: int)

## Runde mit anderen Menschen oder null
var online: Online

const GIFTS: Array[int] = [500, 2000]

var _rows := VBoxContainer.new()
var _shown := ""


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	offset_top = 124.0
	offset_bottom = 124.0
	_rows.add_theme_constant_override("separation", 6)
	add_child(_rows)
	hide()


## `players` stammt aus `RtsSimulation.players`, `names` nennt die Fraktionen und `supplies` ist der eigene
## Nachschub.
func update(players: Array[Dictionary], names: PackedStringArray, levels: PackedStringArray, supplies: int) -> void:
	var state := str(players.map(func(player: Dictionary) -> Array: return [player.is_alive, player.computer]), _links(), Sides.own, GIFTS.map(func(gift: int) -> bool: return supplies >= gift))
	if state == _shown and _rows.get_child_count() == players.size() + 1:
		return
	_shown = state
	for row in _rows.get_children():
		_rows.remove_child(row)
		row.queue_free()
	_rows.add_child(Menu.heading("Spieler", 20))
	# Teams stehen beieinander, das eigene zuerst.
	var order := range(players.size())
	order.sort_custom(func(a: int, b: int) -> bool:
		var team_a: int = -1 if Sides.are_allied(a, Sides.own) else players[a].team
		var team_b: int = -1 if Sides.are_allied(b, Sides.own) else players[b].team
		return [team_a, a] < [team_b, b])
	for player: int in order:
		_rows.add_child(_row(player, players, names, levels, supplies))


## Zustand der Verbindung je Spieler, leer ohne Menschen am anderen Ende
func _links() -> PackedStringArray:
	var links := PackedStringArray()
	links.resize(Sides.seats.size())
	if online and online.is_playing:
		for person: Dictionary in online.network.people():
			var player := online.player_of(person.id)
			if player >= 0 and player != Sides.own:
				# Auf zehn Millisekunden genau, sonst baute sich die Liste ständig neu auf.
				links[player] = "%d ms" % maxi(snappedi(person.delay, 10), 10) if person.is_here else "getrennt"
	return links


func _row(player: int, players: Array[Dictionary], names: PackedStringArray, levels: PackedStringArray, supplies: int) -> Control:
	var state := players[player]
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 10)
	line.modulate.a = 1.0 if state.is_alive else 0.45
	var mark := ColorRect.new()
	mark.color = Sides.color(player)
	mark.custom_minimum_size = Vector2(12, 26)
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(mark)
	var flag := TextureRect.new()
	flag.texture = Briefing.FACTIONS[state.faction].flag
	flag.custom_minimum_size = Vector2(33, 22)
	flag.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	flag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(flag)
	var title := Label.new()
	title.text = "%s · %s" % [Sides.title(player), names[state.faction]]
	title.custom_minimum_size.x = 190
	line.add_child(title)
	var is_ally := player != Sides.own and Sides.are_allied(player, Sides.own)
	var kind := "besiegt"
	if state.is_alive:
		kind = "Computer, %s" % levels[state.computer] if state.computer >= 0 else _links()[player]
	var note := Menu.note(kind)
	note.custom_minimum_size.x = 172
	line.add_child(note)
	var relation := Menu.note("Verbündet" if is_ally else ("" if player == Sides.own else ("Gegner" if Sides.own >= 0 else "Team %d" % (state.team + 1))))
	relation.add_theme_color_override("font_color", Hud.GOOD if is_ally else Hud.BAD if Sides.own >= 0 else Menu.MUTED)
	relation.custom_minimum_size.x = 80
	line.add_child(relation)
	if is_ally and state.is_alive:
		for gift in GIFTS:
			var button := Button.new()
			button.text = "+%s" % Hud.format_number(gift)
			button.icon = preload("res://assets/icons/supplies.svg")
			button.add_theme_constant_override("icon_max_width", 18)
			button.tooltip_text = "Schenkt %s Nachschub." % Hud.format_number(gift)
			button.focus_mode = Control.FOCUS_NONE
			button.disabled = supplies < gift
			button.pressed.connect(donation_requested.emit.bind(player, gift))
			line.add_child(button)
	return line
