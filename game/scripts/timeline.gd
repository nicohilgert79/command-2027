# SPDX-License-Identifier: GPL-3.0-or-later
class_name Timeline
extends Control
## Zeitleiste einer Partie: oben die größten Gefechte, darunter je Spieler, was er wann tat. Ein Klick springt
## in die Wiederholung.

## `at` ist `Vector2.INF`, wenn dort nichts Besonderes geschah.
signal picked(seconds: float, at: Vector2)

const MUTED := Color(0.7, 0.75, 0.69)
const QUIET := Color(1, 1, 1, 0.13)
const BATTLE := Color(0.7, 0.73, 0.68)
const LEFT := 124.0
const RIGHT := 14.0
const BATTLES := 32.0
const LANE := 17.0
const AXIS := 22.0
## So viele Pixel darf die Maus danebenliegen.
const REACH := 11.0
## Die Wiederholung beginnt so viele Sekunden vor dem Ereignis.
const LEAD := 6.0
## Zeichen und Bedeutung für die Legende
const LEGEND: Array[Array] = [["battle", "Gefecht"], ["built", "Erstes Gebäude"], ["researched", "Entwicklung"], ["captured", "Besetzt"], ["razed", "Zerstört"], ["strike", "Erster Schlag"], ["fallen", "Zentrale verloren"], ["beaten", "Geschlagen"]]

var _report: MatchReport
## Je Zeichen `at`, `seconds`, `position`, `text`
var _spots: Array[Dictionary] = []
var _hovered := {}


func _init() -> void:
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	mouse_exited.connect(func() -> void:
		_hovered = {}
		queue_redraw())
	resized.connect(_place)


func show_report(report: MatchReport) -> void:
	_report = report
	custom_minimum_size.y = BATTLES + LANE * report.titles.size() + AXIS
	_hovered = {}
	_place()


func _x(seconds: float) -> float:
	return LEFT + (size.x - LEFT - RIGHT) * clampf(seconds / maxf(_report.seconds, 1.0), 0.0, 1.0)


func _lane(player: int) -> float:
	return BATTLES + LANE * (player + 0.5)


func _place() -> void:
	_spots.clear()
	if not _report:
		return
	for battle in _report.battles:
		var losses := PackedStringArray()
		for player in _report.titles.size():
			if battle.lost[player] > 0:
				losses.append("%s verliert %s" % [_report.titles[player], Hud.format_number(battle.lost[player])])
		_spots.append({
			at = Vector2((_x(battle.begin) + _x(battle.end)) / 2.0, BATTLES / 2.0), seconds = battle.begin, position = battle.position,
			text = "Gefecht: " + ", ".join(losses), reach = maxf((_x(battle.end) - _x(battle.begin)) / 2.0, REACH),
		})
	for moment in _report.moments:
		_spots.append({
			at = Vector2(_x(moment.seconds), _lane(moment.player)), seconds = moment.seconds, position = moment.position,
			text = "%s: %s" % [_report.titles[moment.player], _report.describe(moment)], reach = REACH,
		})
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if not _report:
		return
	if event is InputEventMouseMotion:
		var near := {}
		var least := 1.0
		for spot in _spots:
			var off: Vector2 = (event.position - spot.at).abs()
			var share: float = maxf(off.x / spot.reach, off.y / (BATTLES / 2.0 if spot.at.y < BATTLES else LANE / 2.0 + 1.0))
			if share < least or share == least and near.is_empty():
				near = spot
				least = share
		_hovered = near
		queue_redraw()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _hovered:
			picked.emit(maxf(_hovered.seconds - LEAD, 0.0), _hovered.position)
		elif event.position.x >= LEFT - REACH:
			picked.emit(clampf((event.position.x - LEFT) / (size.x - LEFT - RIGHT), 0.0, 1.0) * _report.seconds, Vector2.INF)


func _draw() -> void:
	if not _report:
		return
	var bottom := BATTLES + LANE * _report.titles.size()
	var minutes := _report.seconds / 60.0
	for minute in range(0, floori(minutes) + 1, CourseChart.stride(minutes, 14.0)):
		var x := _x(minute * 60.0)
		draw_line(Vector2(x, 2.0), Vector2(x, bottom), Color(1, 1, 1, 0.06), 1.0)
		CourseChart.write(self, Vector2(x, bottom + 16.0), "%d min" % minute, MUTED, 12, 0.5)
	CourseChart.write(self, Vector2(0.0, BATTLES - 8.0), "Größte Gefechte", MUTED, 13)
	draw_line(Vector2(LEFT, BATTLES - 2.0), Vector2(size.x - RIGHT, BATTLES - 2.0), QUIET, 1.0)
	var worths := _report.battles.map(func(battle: Dictionary) -> int: return Array(battle.lost).reduce(func(sum: int, lost: int) -> int: return sum + lost, 0))
	for i in worths.size():
		var battle := _report.battles[i]
		var height := maxf((BATTLES - 6.0) * worths[i] / worths.max(), 5.0)
		var left := _x(battle.begin)
		var block := Rect2(left, BATTLES - 2.0 - height, maxf(_x(battle.end) - left, 5.0), height)
		# Der Rand trennt Gefechte, die gleichzeitig an verschiedenen Orten tobten.
		draw_rect(block.grow_individual(1.5, 1.5, 1.5, 0.0), CourseChart.SURFACE)
		draw_rect(block, BATTLE)
	for player in _report.titles.size():
		var y := _lane(player)
		var fallen := _report.moments.filter(func(moment: Dictionary) -> bool: return moment.type == "beaten" and moment.player == player)
		draw_rect(Rect2(0.0, y - 5.0, 10.0, 10.0), Sides.color(player))
		CourseChart.write(self, Vector2(16.0, y + 5.0), _report.titles[player], Color.WHITE, 13)
		draw_line(Vector2(LEFT, y), Vector2(_x(fallen[0].seconds) if fallen else size.x - RIGHT, y), QUIET, 1.0)
	for moment in _report.moments:
		draw_sign(self, moment.type, Vector2(_x(moment.seconds), _lane(moment.player)), Sides.color(moment.player))
	if _hovered:
		_draw_hint()


## Zeichen eines Ereignisses. Jede Art hat ihre eigene Form, die Farbe sagt nur, wem es gehört.
static func draw_sign(canvas: Control, type: String, at: Vector2, color: Color) -> void:
	match type:
		"battle":
			canvas.draw_rect(Rect2(at - Vector2(3.0, 6.0), Vector2(6.0, 12.0)), BATTLE)
		"built":
			canvas.draw_rect(Rect2(at - Vector2(3.5, 3.5), Vector2(7.0, 7.0)), color)
		"researched":
			canvas.draw_colored_polygon(PackedVector2Array([at + Vector2(0, -5.5), at + Vector2(5.5, 0), at + Vector2(0, 5.5), at + Vector2(-5.5, 0)]), color)
		"captured":
			canvas.draw_circle(at, 4.5, color, false, 2.2, true)
		"razed":
			canvas.draw_circle(at, 4.5, color, false, 2.2, true)
			canvas.draw_line(at + Vector2(-6.0, 6.0), at + Vector2(6.0, -6.0), color, 2.2, true)
		"strike":
			canvas.draw_colored_polygon(PackedVector2Array([at + Vector2(-6.0, -5.0), at + Vector2(6.0, -5.0), at + Vector2(0, 6.0)]), color)
		_:
			var reach := 5.0 if type == "fallen" else 6.5
			for end: Vector2 in [Vector2(reach, reach), Vector2(reach, -reach)]:
				canvas.draw_line(at - end, at + end, color, 2.4, true)
			if type == "beaten":
				canvas.draw_line(at + Vector2(0, -8.0), at + Vector2(0, 8.0), color, 2.4, true)


func _draw_hint() -> void:
	draw_circle(_hovered.at, 9.0, Color.WHITE, false, 1.5, true)
	var text := "%s  %s" % [Briefing.clock(int(_hovered.seconds)), _hovered.text]
	var width := get_theme_default_font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + 20.0
	var box := Rect2(clampf(_hovered.at.x - width / 2.0, 0.0, maxf(size.x - width, 0.0)), _hovered.at.y - 40.0, width, 26.0)
	draw_rect(box, Color(0.1, 0.13, 0.12, 0.98))
	draw_rect(box, Color(1, 1, 1, 0.2), false, 1.0)
	CourseChart.write(self, box.position + Vector2(10.0, 18.0), text, Color.WHITE, 14)
