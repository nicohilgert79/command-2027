# SPDX-License-Identifier: GPL-3.0-or-later
class_name CourseChart
extends Control
## Eine Größe aller Spieler über die Spielzeit, je Spieler eine Linie. Unter der Maus stehen die Werte.

const MUTED := Color(0.7, 0.75, 0.69)
const SURFACE := Color(0.045, 0.058, 0.056)
const LEFT := 66.0
const TOP := 12.0
const BOTTOM := 26.0
const RIGHT := 96.0
const STEPS: Array[float] = [100.0, 200.0, 500.0, 1000.0, 2000.0, 5000.0, 10000.0, 20000.0, 50000.0, 100000.0, 200000.0, 500000.0]

var _names := PackedStringArray()
var _series: Array[PackedFloat32Array] = []
var _step := 1.0
var _top := 1.0


func _init() -> void:
	custom_minimum_size = Vector2(560, 200)
	mouse_entered.connect(queue_redraw)
	mouse_exited.connect(queue_redraw)


## Die Werte liegen `RtsSimulation.HISTORY_SECONDS` auseinander.
func show_series(names: PackedStringArray, series: Array[PackedFloat32Array]) -> void:
	_names = names
	_series = series
	var most := 1.0
	for values in series:
		for value in values:
			most = maxf(most, value)
	# Runde Schritte: höchstens fünf Linien
	_step = STEPS[-1]
	for step in STEPS:
		if most / step <= 5.0:
			_step = step
			break
	_top = ceilf(most / _step) * _step
	queue_redraw()


## So viele Minuten liegen zwischen zwei Beschriftungen einer Zeitachse.
static func stride(minutes: float, most := 10.0) -> int:
	var step := 1
	while minutes / step > most:
		step *= 2
	return step


## Text in einem Bild. `share` ist der Anteil seiner Breite, der links von `at` liegt.
static func write(canvas: Control, at: Vector2, text: String, color: Color, font_size: int, share := 0.0) -> void:
	var font := canvas.get_theme_default_font()
	at.x -= font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x * share
	canvas.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		queue_redraw()


func _area() -> Rect2:
	return Rect2(LEFT, TOP, size.x - LEFT - RIGHT, size.y - TOP - BOTTOM)


func _point(area: Rect2, index: int, value: float, count: int) -> Vector2:
	return Vector2(area.position.x + area.size.x * index / maxf(count - 1, 1.0), area.end.y - area.size.y * value / _top)


func _draw() -> void:
	var area := _area()
	var value := 0.0
	while value <= _top:
		var y := _point(area, 0, value, 2).y
		draw_line(Vector2(area.position.x, y), Vector2(area.end.x, y), Color(1, 1, 1, 0.16 if value == 0.0 else 0.07), 1.0)
		write(self, Vector2(area.position.x - 8.0, y + 5.0), Hud.format_number(int(value)), MUTED, 12, 1.0)
		value += _step
	var count := _series[0].size() if _series else 0
	if count < 2:
		return
	var minutes := (count - 1) * RtsSimulation.HISTORY_SECONDS / 60.0
	for minute in range(0, floori(minutes) + 1, stride(minutes)):
		write(self, Vector2(area.position.x + area.size.x * minute / minutes, area.end.y + 18.0), "%d min" % minute, MUTED, 12, 0.5)
	var ends := PackedFloat32Array()
	for player in _series.size():
		var line := PackedVector2Array()
		for i in count:
			line.append(_point(area, i, _series[player][i], count))
		draw_polyline(line, Sides.color(player), 2.0, true)
		ends.append(line[-1].y)
	# Die Namen stehen am Ende der Linien und weichen einander aus.
	var order := range(ends.size())
	order.sort_custom(func(a: int, b: int) -> bool: return ends[a] < ends[b])
	var gap := minf(16.0, area.size.y / maxf(order.size() - 1, 1.0))
	for i in range(1, order.size()):
		ends[order[i]] = maxf(ends[order[i]], ends[order[i - 1]] + gap)
	for i in range(order.size() - 1, -1, -1):
		var lowest := area.end.y if i == order.size() - 1 else ends[order[i + 1]] - gap
		ends[order[i]] = minf(ends[order[i]], lowest)
	for player in _series.size():
		draw_circle(Vector2(area.end.x + 10.0, ends[player]), 4.0, Sides.color(player), true, -1.0, true)
		write(self, Vector2(area.end.x + 18.0, ends[player] + 5.0), _names[player], Color.WHITE, 13)
	_draw_reading(area, count)


## Werte unter der Maus
func _draw_reading(area: Rect2, count: int) -> void:
	var at := get_local_mouse_position()
	if not area.grow(6.0).has_point(at):
		return
	var index := clampi(roundi((at.x - area.position.x) / area.size.x * (count - 1)), 0, count - 1)
	var x := _point(area, index, 0.0, count).x
	draw_line(Vector2(x, area.position.y), Vector2(x, area.end.y), Color(1, 1, 1, 0.35), 1.0)
	var lines := [Briefing.clock(int(index * RtsSimulation.HISTORY_SECONDS))]
	for player in _series.size():
		var spot := _point(area, index, _series[player][index], count)
		draw_circle(spot, 6.0, SURFACE, true, -1.0, true)
		draw_circle(spot, 4.0, Sides.color(player), true, -1.0, true)
		lines.append("%s  %s" % [Hud.format_number(roundi(_series[player][index])), _names[player]])
	var box := Rect2(x + 12.0, area.position.y + 4.0, 160.0, 8.0 + 17.0 * lines.size())
	if box.end.x > area.end.x:
		box.position.x = x - 12.0 - box.size.x
	draw_rect(box, Color(0.1, 0.13, 0.12, 0.96))
	for i in lines.size():
		write(self, box.position + Vector2(24.0 if i > 0 else 10.0, 17.0 + i * 17.0), lines[i], Color.WHITE if i > 0 else MUTED, 13)
		if i > 0:
			draw_circle(box.position + Vector2(14.0, 12.5 + i * 17.0), 4.0, Sides.color(i - 1), true, -1.0, true)
