# SPDX-License-Identifier: GPL-3.0-or-later
class_name ActionButton
extends Button
## Knopf mit Bild, Namen, Preis und Taste. Zeigt auch, was fehlt, wie viele Aufträge laufen und
## wie weit der erste ist.

signal right_pressed

const SIZE := Vector2(118, 88)
const LOCK := preload("res://assets/icons/lock.svg")
const BOLD := preload("res://assets/fonts/BarlowSemiCondensed-Bold.ttf")

var title := ""
var cost := 0
## Bild, das die ganze Fläche füllt, oder ein Symbol in der Mitte.
var picture: Texture2D
var symbol: Texture2D
## Ein Gebäude fehlt noch.
var locked := false
var affordable := true
var count := 0:
	set(value):
		if value != count:
			count = value
			queue_redraw()
## Fortschritt des laufenden Auftrags, 0: keiner.
var progress := 0.0:
	set(value):
		if value != progress:
			progress = value
			queue_redraw()
## Großer Text in der Mitte, etwa die Restzeit bis zum nächsten Schlag.
var note := "":
	set(value):
		if value != note:
			note = value
			queue_redraw()
## Der Befehl dieses Knopfs wartet auf ein Ziel.
var active := false:
	set(value):
		if value != active:
			active = value
			queue_redraw()
## Dieser Dauerbefehl ist eingeschaltet.
var lit := false:
	set(value):
		if value != lit:
			lit = value
			queue_redraw()
## Zustand von 0 bis 1 als Balken am unteren Rand, -1: keiner.
var health := -1.0:
	set(value):
		if value != health:
			health = value
			queue_redraw()

var _key_text := ""


func _init(at_size := SIZE) -> void:
	custom_minimum_size = at_size
	focus_mode = Control.FOCUS_NONE
	clip_contents = true


func _ready() -> void:
	if picture:
		picture.changed.connect(queue_redraw)


## Taste, die denselben Befehl auslöst.
func set_key(key: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	shortcut = Shortcut.new()
	shortcut.events = [event]
	shortcut_in_tooltip = false
	_key_text = "Entf" if key == KEY_DELETE else key_name(key)


## Beschriftung einer Taste auf der Tastatur des Spielers. Befehle hängen an der Lage der Taste.
static func key_name(key: Key) -> String:
	# Ohne Fenster, etwa bei den Tests, gibt es keine Tastatur.
	var label := KEY_NONE if DisplayServer.get_name() == "headless" else DisplayServer.keyboard_get_keycode_from_physical(key)
	return OS.get_keycode_string(label if label else key)


## Sperrt den Knopf, wenn ein Gebäude fehlt oder der Nachschub nicht reicht.
func update(is_locked: bool, is_affordable: bool) -> void:
	disabled = is_locked or not is_affordable
	if is_locked != locked or is_affordable != affordable:
		locked = is_locked
		affordable = is_affordable
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button and button.pressed and button.button_index == MOUSE_BUTTON_RIGHT:
		right_pressed.emit()
		accept_event()


## Hinweise dürfen BBCode enthalten.
func _make_custom_tooltip(for_text: String) -> Object:
	return make_tooltip(for_text)


static func make_tooltip(for_text: String) -> RichTextLabel:
	var label := RichTextLabel.new()
	label.bbcode_enabled = true
	label.fit_content = true
	label.custom_minimum_size.x = 330.0
	label.text = for_text
	return label


func _draw() -> void:
	var area := Rect2(Vector2.ZERO, size).grow(-2.0)
	var is_active := is_hovered() and not disabled
	if picture:
		var tone := Color(0.42, 0.44, 0.44) if disabled else (Color.WHITE if is_active else Color(0.88, 0.88, 0.88))
		draw_texture_rect(picture, area, false, tone)
	elif symbol:
		if lit:
			draw_rect(area, Color(0.27, 0.47, 0.22))
		var side := minf(area.size.x, area.size.y) * 0.56
		# Über der Beschriftung, falls es eine gibt
		var middle := area.get_center() - Vector2(0.0, 10.0 if title else 0.0)
		draw_texture_rect(symbol, Rect2(middle - Vector2.ONE * side / 2.0, Vector2.ONE * side), false,
			Color(0.5, 0.53, 0.5) if disabled else Color(0.9, 0.95, 0.88))
	if progress > 0.0:
		# Was noch fehlt, liegt im Schatten.
		var done := area.size.x * progress
		draw_rect(Rect2(area.position + Vector2(done, 0.0), Vector2(area.size.x - done, area.size.y)), Color(0, 0, 0, 0.55))
		draw_rect(Rect2(area.position + Vector2(0.0, area.size.y - 4.0), Vector2(done, 4.0)), Color(0.98, 0.78, 0.3))
	if title:
		var band := Rect2(area.position.x, area.end.y - 21.0, area.size.x, 21.0)
		draw_rect(band, Color(0.03, 0.04, 0.04, 0.72))
		# Lange Namen werden kleiner gesetzt, statt abgeschnitten zu werden.
		var font_size := 13
		while font_size > 9 and BOLD.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > band.size.x - 4.0:
			font_size -= 1
		_write(title, Vector2(band.position.x + 2.0, band.end.y - 6.0), font_size, Color(0.93, 0.96, 0.92) if not disabled else Color(0.66, 0.69, 0.66),
			HORIZONTAL_ALIGNMENT_CENTER, band.size.x - 4.0)
	if cost > 0:
		var text := Hud.format_number(cost)
		var width := BOLD.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + 9.0
		draw_rect(Rect2(area.end.x - width, area.position.y, width, 18.0), Color(0.03, 0.04, 0.04, 0.72))
		_write(text, Vector2(area.end.x - width + 4.5, area.position.y + 14.0), 14, Color(1.0, 0.86, 0.45) if affordable else Color(1.0, 0.45, 0.35))
	if _key_text:
		var width := BOLD.get_string_size(_key_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 9.0
		draw_rect(Rect2(area.position, Vector2(width, 18.0)), Color(0.03, 0.04, 0.04, 0.72))
		_write(_key_text, area.position + Vector2(4.5, 13.5), 13, Color(0.78, 0.9, 0.74))
	if locked:
		draw_texture_rect(LOCK, Rect2(area.get_center() - Vector2(13, 20), Vector2(26, 26)), false, Color(0.95, 0.95, 0.95, 0.85))
	if count > 0:
		_write(str(count), area.position + Vector2(5.0, 40.0), 24, Color.WHITE)
	if note:
		_write(note, Vector2(area.position.x, area.get_center().y + (2.0 if title else 8.0)), 21, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, area.size.x)
	if health >= 0.0:
		var bar := Rect2(area.position + Vector2(0.0, area.size.y - 4.0), Vector2(area.size.x, 4.0))
		draw_rect(bar, Color(0, 0, 0, 0.7))
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * health, 4.0)), Commander.health_color(health))
	if active:
		draw_rect(area.grow(1.0), Color(1.0, 0.5, 0.3), false, 3.0)
	elif is_active:
		draw_rect(area.grow(1.0), Color(0.75, 1.0, 0.7, 0.9), false, 2.0)


func _write(text: String, at: Vector2, font_size: int, color: Color, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	draw_string_outline(BOLD, at, text, align, width, font_size, 4, Color(0, 0, 0, 0.75))
	draw_string(BOLD, at, text, align, width, font_size, color)
