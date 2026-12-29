# SPDX-License-Identifier: GPL-3.0-or-later
class_name MapCanvas
extends Control
## Zeichenfläche des Karten-Editors: die Karte von oben, ein Bildpunkt je Zelle, dazu alle Objekte. Links
## malt oder stellt auf, rechts räumt weg, die mittlere Taste verschiebt, das Mausrad zoomt.

## Warum etwas nicht ging
signal refused(reason: String)
## Eine Änderung ist abgeschlossen.
signal finished
signal hovered(cell: Vector2i)

enum Tool { BRUSH, LINE, AREA, FILL }

const FAR := 1.5
const NEAR := 32.0
const LABELS: Dictionary[String, String] = {"$": "Lager", "o": "Öl", "h": "Haus", "H": "Block", "R": "Rathaus", "T": "Tankstelle"}
const PAN_SPEED := 700.0

var draft: MapDraft
var symbol := "f"
var tool := Tool.BRUSH
## Durchmesser des Pinsels in Zellen
var width := 5
## Franst der Rand des Pinsels aus?
var is_rough := false
## Stellen, an denen die Prüfung etwas gefunden hat: `position` in Zellen und `is_fatal`
var marks: Array[Dictionary] = []
## Namen der zivilen Gebäude nach ihrem Zeichen
var labels: Dictionary[String, String] = LABELS.duplicate()

var _picture: Image
var _texture: ImageTexture
var _zoom := 6.0
## Bildpunkt der linken oberen Ecke der Karte
var _origin := Vector2.ZERO
var _is_fitted := false
var _button := MOUSE_BUTTON_NONE
var _from := Vector2i.ZERO
var _last := Vector2i.ZERO
var _cell := Vector2i(-1, -1)
## Objekt, das gerade verschoben wird: Zeichen und Abstand seiner Mitte vom Mauszeiger
var _carried := {}


func _init(value: MapDraft) -> void:
	draft = value
	clip_contents = true
	focus_mode = Control.FOCUS_CLICK
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	draft.repainted.connect(_repaint)
	resized.connect(func() -> void: _is_fitted = false)
	mouse_exited.connect(func() -> void:
		_cell = Vector2i(-1, -1)
		queue_redraw())


## Zeigt die ganze Karte.
func fit() -> void:
	_zoom = clampf(minf(size.x / draft.size.x, size.y / draft.size.y) * 0.97, FAR, NEAR)
	_origin = (size - Vector2(draft.size) * _zoom) / 2.0
	_is_fitted = true
	queue_redraw()


## Rückt eine Zelle in die Mitte.
func show_cell(cell: Vector2) -> void:
	_zoom = maxf(_zoom, 12.0)
	_origin = size / 2.0 - cell * _zoom
	queue_redraw()


## Mitte einer Zelle auf der Fläche, für Tests und Marken
func spot_of(cell: Vector2i) -> Vector2:
	return _origin + (Vector2(cell) + Vector2.ONE / 2.0) * _zoom


## Farbe des Bodens. Wasser ist blauer als auf der Übersicht im Spiel, sonst gliche es Straßen.
func tone(ground: String) -> Color:
	var color := Landscapes.tone(Landscapes.LOOKS[draft.landscape], ground)
	return color.lerp(Color(0.16, 0.42, 0.62), 0.6) if ground == "~" else color


func cell_under(at: Vector2) -> Vector2i:
	return Vector2i(((at - _origin) / _zoom).floor())


func _process(delta: float) -> void:
	var focus := get_viewport().gui_get_focus_owner()
	if not is_visible_in_tree() or focus is LineEdit or focus is TextEdit or Input.is_key_pressed(KEY_CTRL):
		return
	var way := Vector2(Input.get_axis("camera_right", "camera_left"), Input.get_axis("camera_down", "camera_up"))
	if way != Vector2.ZERO:
		_origin += way * PAN_SPEED * delta
		_hold()


func _gui_input(event: InputEvent) -> void:
	var motion := event as InputEventMouseMotion
	if motion:
		if motion.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
			_origin += motion.relative
			_hold()
			return
		var cell := cell_under(motion.position)
		if cell == _cell:
			return
		_cell = cell
		hovered.emit(cell)
		if _button != MOUSE_BUTTON_NONE and _carried.is_empty() and _paints_along():
			_stroke(_last, cell)
			_last = cell
		queue_redraw()
		return
	var button := event as InputEventMouseButton
	if not button:
		return
	match button.button_index:
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
			if button.pressed:
				_zoom_at(button.position, 1.15 if button.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.15)
		MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT:
			grab_focus()
			var cell := cell_under(button.position)
			if button.pressed and _button == MOUSE_BUTTON_NONE:
				_begin(cell, button.button_index)
			elif not button.pressed and button.button_index == _button:
				_end(cell)
	accept_event()


func _begin(cell: Vector2i, button: MouseButton) -> void:
	var under := draft.object_at(cell)
	if button == MOUSE_BUTTON_RIGHT and under >= 0:
		draft.remember()
		draft.remove(under)
		finished.emit()
		return
	if button == MOUSE_BUTTON_LEFT and under >= 0:
		var object := draft.objects[under]
		_carried = {symbol = object.symbol, offset = MapDraft.centre_of(object.area) - cell, index = under}
	elif button == MOUSE_BUTTON_LEFT and symbol not in MapDraft.GROUND:
		draft.remember()
		var problem := draft.place(symbol, cell)
		if problem:
			draft.undo()
			refused.emit(problem)
		else:
			finished.emit()
		return
	_button = button
	_from = cell
	_last = cell
	if not _carried.is_empty():
		return
	draft.remember()
	if _paints_along():
		_stroke(cell, cell)


func _end(cell: Vector2i) -> void:
	var button := _button
	_button = MOUSE_BUTTON_NONE
	if not _carried.is_empty():
		var move := _carried
		_carried = {}
		if cell != _from:
			_move(move, cell)
		queue_redraw()
		return
	match _tool_now():
		Tool.LINE:
			_stroke(_from, cell, button)
		Tool.AREA:
			draft.paint(MapDraft.cells_of(_span(cell)), _ground_of(button))
		Tool.FILL:
			draft.paint(draft.patch_around(cell), _ground_of(button))
	finished.emit()
	queue_redraw()


func _move(move: Dictionary, cell: Vector2i) -> void:
	draft.remember()
	draft.remove(move.index)
	var problem := draft.place(move.symbol, cell + move.offset)
	if problem:
		draft.undo()
		refused.emit(problem)
	else:
		finished.emit()


## Mit Objekten im Pinsel räumt die rechte Taste trotzdem Boden weg.
func _tool_now() -> Tool:
	return tool if symbol in MapDraft.GROUND else Tool.BRUSH


func _paints_along() -> bool:
	return _tool_now() == Tool.BRUSH


func _ground_of(button: MouseButton) -> String:
	return "." if button == MOUSE_BUTTON_RIGHT or symbol not in MapDraft.GROUND else symbol


func _span(cell: Vector2i) -> Rect2i:
	var area := Rect2i(_from, Vector2i.ONE).merge(Rect2i(cell, Vector2i.ONE))
	return area.intersection(Rect2i(Vector2i.ZERO, draft.size))


## Zieht den Pinsel von einer Zelle zur anderen.
func _stroke(from: Vector2i, to: Vector2i, button := _button) -> void:
	draft.paint(_trail(from, to), _ground_of(button))


func _trail(from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	var cells: Dictionary[Vector2i, bool] = {}
	var steps := maxi(absi(to.x - from.x), absi(to.y - from.y))
	for i in steps + 1:
		var middle := Vector2i(Vector2(from).lerp(Vector2(to), float(i) / maxi(steps, 1)).round())
		for cell in _dab(middle):
			cells[cell] = true
	var result: Array[Vector2i] = []
	result.assign(cells.keys())
	return result


## Zellen unter dem Pinsel. Breiten bis drei sind eckig, damit Straßen gerade werden.
func _dab(middle: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var corner := middle - Vector2i.ONE * ((width - 1) / 2)
	var radius := width / 2.0
	for y in width:
		for x in width:
			var off := Vector2(x + 0.5 - radius, y + 0.5 - radius).length()
			var cell := corner + Vector2i(x, y)
			# Der Zufall hängt an der Zelle, sonst flimmerte der Rand beim Ziehen.
			var limit := radius * (1.0 - 0.45 * fposmod(sin(cell.x * 12.99 + cell.y * 78.2) * 43758.5, 1.0)) if is_rough else radius
			if width <= 3 or off <= limit:
				cells.append(cell)
	return cells


func _zoom_at(at: Vector2, factor: float) -> void:
	var before := _zoom
	_zoom = clampf(_zoom * factor, FAR, NEAR)
	_origin = at - (at - _origin) * (_zoom / before)
	_hold()


## Ein Stück der Karte bleibt immer zu sehen.
func _hold() -> void:
	var extent := Vector2(draft.size) * _zoom
	_origin = _origin.clamp(Vector2.ONE * 60.0 - extent, size - Vector2.ONE * 60.0)
	queue_redraw()


func _repaint(cells: Array[Vector2i]) -> void:
	if cells.is_empty() or not _picture or _picture.get_size() != draft.size:
		if not _picture or _picture.get_size() != draft.size:
			_picture = Image.create(draft.size.x, draft.size.y, false, Image.FORMAT_RGB8)
			_texture = ImageTexture.create_from_image(_picture)
			_is_fitted = false
		cells = MapDraft.cells_of(Rect2i(Vector2i.ZERO, draft.size))
	var tones: Dictionary[String, Color] = {}
	for ground in MapDraft.GROUND:
		tones[ground] = tone(ground)
	for cell in cells:
		# Ein leichtes Muster, damit auch große Flächen Maß geben
		var shade := 0.05 if (cell.x / 4 + cell.y / 4) % 2 else 0.0
		_picture.set_pixelv(cell, tones[draft.symbol_at(cell)].lightened(shade))
	_texture.update(_picture)
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.03, 0.04, 0.04, 0.9))
	if not _texture:
		_repaint([])
	if not _is_fitted:
		fit()
	draw_texture_rect(_texture, Rect2(_origin, Vector2(draft.size) * _zoom), false)
	if _zoom >= 14.0:
		_draw_grid()
	for i in draft.objects.size():
		if _carried.is_empty() or i != _carried.index:
			_draw_object(draft.objects[i].symbol, draft.objects[i].area, draft.number_of(i))
	_draw_mirror()
	for mark in marks:
		var at := _origin + (mark.position as Vector2) * _zoom
		draw_arc(at, maxf(_zoom * 5.0, 14.0), 0.0, TAU, 40, Hud.BAD if mark.is_fatal else Hud.CAUTION, 2.5, true)
	_draw_brush()


func _draw_grid() -> void:
	var first := cell_under(Vector2.ZERO).clamp(Vector2i.ZERO, draft.size)
	var last := (cell_under(size) + Vector2i.ONE).clamp(Vector2i.ZERO, draft.size)
	var ink := Color(0, 0, 0, 0.14)
	for x in range(first.x, last.x + 1):
		draw_line(_origin + Vector2(x, first.y) * _zoom, _origin + Vector2(x, last.y) * _zoom, ink)
	for y in range(first.y, last.y + 1):
		draw_line(_origin + Vector2(first.x, y) * _zoom, _origin + Vector2(last.x, y) * _zoom, ink)


## Achsen der Spiegelung
func _draw_mirror() -> void:
	if draft.mirror == MapDraft.Mirror.NONE:
		return
	var ink := Color(1, 1, 1, 0.3)
	var extent := Vector2(draft.size) * _zoom
	var middle := _origin + extent / 2.0
	if draft.mirror in [MapDraft.Mirror.LEFT_RIGHT, MapDraft.Mirror.FOUR, MapDraft.Mirror.EIGHT]:
		draw_dashed_line(Vector2(middle.x, _origin.y), Vector2(middle.x, _origin.y + extent.y), ink, 1.0, 8.0)
	if draft.mirror in [MapDraft.Mirror.TOP_BOTTOM, MapDraft.Mirror.FOUR, MapDraft.Mirror.EIGHT]:
		draw_dashed_line(Vector2(_origin.x, middle.y), Vector2(_origin.x + extent.x, middle.y), ink, 1.0, 8.0)
	if draft.mirror in [MapDraft.Mirror.TURN, MapDraft.Mirror.TURN_FOUR]:
		draw_arc(middle, 14.0, 0.4, TAU - 0.4, 24, ink, 2.0, true)


func _draw_object(what: String, cells: Rect2i, number: int, veil := Color.WHITE) -> void:
	var area := Rect2(_origin + Vector2(cells.position) * _zoom, Vector2(cells.size) * _zoom)
	var fill := LandmarkView.NEUTRAL
	match what:
		"1": fill = MapSketch.FREE
		"$": fill = MapSketch.DEPOT
		"o": fill = Minimap.OIL_COLOR
		"h", "H", "R", "T": fill = tone(what)
	draw_rect(area.grow(-0.5), Color(fill, 0.92) * veil)
	draw_rect(area.grow(-0.5), Color(0, 0, 0, 0.75) * veil, false, 1.0)
	var label := str(number) if what == "1" else labels.get(what, what) as String
	var side := clampi(int(minf(area.size.x / maxi(label.length(), 2) * 1.6, area.size.y * 0.7)), 0, 26 if what == "1" else 16)
	if side < 8:
		return
	var font := ActionButton.BOLD
	var extent := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, side)
	var ink := Color(0.95, 0.96, 0.93) if fill.get_luminance() < 0.4 else Color(0.03, 0.04, 0.04)
	draw_string(font, area.get_center() + Vector2(-extent.x / 2.0, side * 0.36), label, HORIZONTAL_ALIGNMENT_LEFT, -1, side, ink * veil)


## Was ein Klick gerade bewirken würde, samt Spiegelbildern
func _draw_brush() -> void:
	if not draft.has(_cell):
		return
	var veil := Color(1, 1, 1, 0.75)
	if not _carried.is_empty() or symbol not in MapDraft.GROUND and _button == MOUSE_BUTTON_NONE and draft.object_at(_cell) < 0:
		var what: String = _carried.symbol if _carried else symbol
		var at: Vector2i = _cell + (_carried.offset if _carried else Vector2i.ZERO)
		for image in draft.images(draft._inside(draft.area_at(what, at), what), what):
			_draw_object(what, image, 0 if what != "1" else draft.count("1") + (0 if _carried else 1), veil)
		return
	if draft.object_at(_cell) >= 0 and _button == MOUSE_BUTTON_NONE:
		for image in draft.images(draft.objects[draft.object_at(_cell)].area, draft.objects[draft.object_at(_cell)].symbol):
			draw_rect(Rect2(_origin + Vector2(image.position) * _zoom, Vector2(image.size) * _zoom).grow(2.0), veil, false, 2.0)
		return
	var cells: Array[Vector2i] = []
	match _tool_now():
		Tool.AREA when _button != MOUSE_BUTTON_NONE:
			for image in draft.images(_span(_cell)):
				draw_rect(Rect2(_origin + Vector2(image.position) * _zoom, Vector2(image.size) * _zoom), veil, false, 2.0)
			return
		Tool.LINE when _button != MOUSE_BUTTON_NONE:
			cells = _trail(_from, _cell)
		Tool.FILL, Tool.AREA:
			cells = [_cell]
		_:
			cells = _dab(_cell)
	var paint := tone(_ground_of(_button)).lightened(0.25)
	for cell in cells:
		for image in draft.images(Rect2i(cell, Vector2i.ONE)):
			draw_rect(Rect2(_origin + Vector2(image.position) * _zoom, Vector2.ONE * _zoom), Color(paint, 0.7 if image.position == cell else 0.4))
