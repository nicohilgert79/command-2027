# SPDX-License-Identifier: GPL-3.0-or-later
class_name MapEditor
extends VBoxContainer
## Karten-Editor: links die Werkzeuge, in der Mitte die Karte, rechts ihre Angaben und was die Prüfung sagt.
## Eine Karte ist eine einzelne Textdatei in `Landscapes.own_folder` und lässt sich so weitergeben.

## Eine Partie auf diesem Entwurf: `watches` zeigt nur das Gelände, sonst spielt man gegen den Computer.
signal test_requested(map: String, watches: bool)
## Die Liste der eigenen Karten hat sich geändert.
signal saved

const SIZE_NAMES: Array[String] = ["Klein, für zwei", "Mittel, für drei oder vier", "Groß, für vier bis sechs", "Riesig, für acht"]
const SIZES: Array[Vector2i] = [Vector2i(104, 72), Vector2i(136, 104), Vector2i(168, 136), Vector2i(192, 192)]
const LANDSCAPES: Dictionary[String, String] = {
	"temperate": "Mitteleuropa", "steppe": "Steppe", "desert": "Wüste", "arctic": "Nordland", "coast": "Küste", "alpine": "Hochgebirge",
	"industrial": "Industriegebiet", "suburb": "Vorstadt",
}
const GROUND_NAMES: Dictionary[String, String] = {
	".": "Boden", "f": "Wald", "^": "Hügel", "~": "Wasser", "#": "Fels", ":": "Schlamm", "=": "Straße", "P": "Parkplatz", "g": "Gleise",
}
## So heißt der weiche Boden anderswo.
const SOFT_NAMES: Dictionary[String, String] = {"desert": "Loser Sand", "arctic": "Tiefschnee", "coast": "Strand", "alpine": "Geröll", "industrial": "Schlacke"}
const OBJECT_NAMES: Dictionary[String, String] = {"1": "Startplatz", "$": "Lager", "o": "Ölfeld", "h": "Wohnhaus", "H": "Wohnblock", "R": "Rathaus", "T": "Tankstelle"}
const GROUND_HINTS: Dictionary[String, String] = {
	".": "Freies Feld, hier lässt sich bauen.", "f": "Tarnt und schützt, bremst Fahrzeuge. Bauen geht hier nicht.", "^": "Bringt Sicht und Reichweite.",
	"~": "Unpassierbar, außer für Fluggeräte.", "#": "Unpassierbar, außer für Fluggeräte.", ":": "Sand, Schnee oder Schlamm: bremst Räder stärker als Ketten.",
	"=": "Schneller voran. Zwei oder drei Zellen breit wirkt sie am besten.", "P": "Asphalt mit Stellplätzen für abgestellte Autos.",
	"g": "Schienen. Zwei Zellen breit bis zu einem Bahnhof fährt darauf ein Zug.",
}
const OBJECT_HINTS: Dictionary[String, String] = {
	"1": "Hier steht zu Beginn die Kommandozentrale. Zwei bis acht je Karte.", "$": "Nachschub für die Transporter. Zwei bis vier je Spieler sind üblich.",
	"o": "Nur hier entstehen Fördertürme.", "h": "Drei mal drei Zellen. Ketten brechen hindurch, ein Trupp passt hinein.",
	"H": "Drei mal drei Zellen. Hält auch Ketten auf, drei Trupps passen hinein.", "R": "Vier Trupps passen hinein.", "T": "Explodiert, wenn sie getroffen wird.",
}
const TOOL_NAMES: Array[String] = ["Pinsel", "Linie", "Rechteck", "Füllen"]
const TOOL_HINTS: Array[String] = ["Mit gedrückter Maustaste malen", "Von Punkt zu Punkt, gut für Straßen und Gleise", "Fläche aufziehen", "Eine zusammenhängende Fläche umfärben"]
## Probepartien je Startplatz. So viele braucht es, damit ein Unterschied nicht bloß Zufall ist.
const TRIALS_PER_PLACE := 20
## Sekunden nach der letzten Änderung, bis geprüft wird
const PAUSE := 0.35

## Hier liegt der Entwurf, damit nichts verloren geht. Bildskripte und Tests benutzen eine eigene Datei.
static var draft_file := "user://entwurf.txt"

var draft := MapDraft.new()
var canvas := MapCanvas.new(draft)

var _simulation: RtsSimulation
var _scenario := ""
var _brushes: Dictionary[String, Button] = {}
var _tools: Array[Button] = []
var _brush_width := HSlider.new()
var _width_label := Menu.note("")
var _rough := CheckBox.new()
var _mirror := OptionButton.new()
var _name := LineEdit.new()
var _landscape := OptionButton.new()
var _text := LineEdit.new()
var _extent := Menu.note("")
var _open := MenuButton.new()
var _undo := Button.new()
var _redo := Button.new()
var _save := Button.new()
var _delete := Button.new()
var _view := Button.new()
var _test := Button.new()
var _status := Menu.note("")
var _remarks := VBoxContainer.new()
var _table := GridContainer.new()
var _measure := Button.new()
var _result := VBoxContainer.new()
var _fresh := PanelContainer.new()
var _wait := -1.0
var _files: Array[String] = []
## Stand der Datei, um Ungespeichertes zu erkennen
var _saved_text := ""


func _init() -> void:
	add_theme_constant_override("separation", 8)
	_add_bar()
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 10)
	add_child(row)
	_add_tools(row)
	row.add_child(canvas)
	_add_facts(row)
	_add_fresh()
	canvas.finished.connect(_change)
	canvas.refused.connect(func(reason: String) -> void: tell(reason, Hud.CAUTION))
	canvas.hovered.connect(_describe)
	draft.renamed.connect(_show_facts)
	visibility_changed.connect(_on_shown)


## Verbindet den Editor mit den Spieldaten und holt den letzten Entwurf zurück.
func fill(simulation: RtsSimulation, scenario: String, structures: Array[Dictionary], landmarks: Array[Dictionary]) -> void:
	_simulation = simulation
	_scenario = scenario
	var cells := func(metres: Vector2) -> Vector2i: return Vector2i((metres / Battlefield.CELL).round())
	for type in structures:
		if type.id == "headquarters":
			draft.sizes["1"] = cells.call(type.size)
	for type in landmarks:
		draft.sizes[type.symbol] = cells.call(type.size)
		canvas.labels[type.symbol] = type.name
	_add_objects(landmarks)
	if not draft.read(FileAccess.get_file_as_string(draft_file) if FileAccess.file_exists(draft_file) else ""):
		_start_fresh(SIZES[0], "temperate")
	_choose("f")
	_pick_tool(MapCanvas.Tool.BRUSH)


## Meldung in der Zeile über der Karte
func tell(message: String, tone := Menu.MUTED) -> void:
	_status.text = message
	_status.add_theme_color_override("font_color", tone)


## Öffnet eine Karte. Mitgelieferte werden dabei zu einer Kopie.
func open_map(map: String) -> void:
	draft.remember()
	var is_own := map.contains("/")
	if not draft.read(Landscapes.read(map)):
		draft.undo()
		tell("Diese Karte lässt sich nicht lesen.", Hud.BAD)
		return
	draft.file = map if is_own else ""
	if not is_own:
		draft.title += " (Kopie)"
	_saved_text = draft.write() if is_own else ""
	draft.renamed.emit()
	canvas.fit()
	_change()
	tell("Geöffnet." if is_own else "Kopie einer mitgelieferten Karte. Speichern legt eine eigene Datei an.")


## Schreibt die Karte in den eigenen Ordner. Neue bekommen eine Datei mit ihrem Namen.
func save_map() -> bool:
	draft.title = draft.title.strip_edges()
	if draft.title.is_empty():
		tell("Gib der Karte zuerst einen Namen.", Hud.CAUTION)
		_name.grab_focus()
		return false
	if draft.count("1") < 2:
		tell("Die Karte braucht mindestens zwei Startplätze.", Hud.CAUTION)
		return false
	DirAccess.make_dir_recursive_absolute(Landscapes.own_folder)
	if draft.file.is_empty():
		draft.file = _free_file(draft.title)
	var is_new := not FileAccess.file_exists(draft.file)
	if not _write(draft.file):
		tell("Speichern hat nicht geklappt.", Hud.BAD)
		return false
	_saved_text = draft.write()
	_mark_unsaved()
	_show_facts()
	saved.emit()
	tell("Gespeichert als %s. Im Menü „Gefecht“ steht sie jetzt bei den Karten." % draft.file.get_file() if is_new else "Gespeichert.", Hud.GOOD)
	return true


## Holt eine Kartendatei von anderswo in den eigenen Ordner und öffnet sie.
func import_map(path: String) -> void:
	var text := FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) and FileAccess.get_size(path) < 1 << 20 else ""
	if not Landscapes.is_sound(text):
		tell("%s ist keine Karte für dieses Spiel." % path.get_file(), Hud.BAD)
		return
	DirAccess.make_dir_recursive_absolute(Landscapes.own_folder)
	var target := _free_file(path.get_file().get_basename())
	var out := FileAccess.open(target, FileAccess.WRITE)
	if not out or not out.store_string(text):
		tell("Die Datei ließ sich nicht kopieren.", Hud.BAD)
		return
	out.close()
	saved.emit()
	open_map(target)


func _process(delta: float) -> void:
	if _wait > 0.0:
		_wait -= delta
		if _wait <= 0.0:
			check()
	if _measure.button_pressed:
		_show_trials()


func _shortcut_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if not is_visible_in_tree() or not key or not key.pressed or _fresh.visible:
		return
	var focus := get_viewport().gui_get_focus_owner()
	var is_typing := focus is LineEdit
	if key.is_command_or_control_pressed():
		match key.keycode:
			KEY_Z when not is_typing:
				if key.shift_pressed: _step(false)
				else: _step(true)
			KEY_Y when not is_typing: _step(false)
			KEY_S: save_map()
			_: return
	elif is_typing:
		return
	elif key.keycode in [KEY_PLUS, KEY_KP_ADD]:
		_brush_width.value += 1
	elif key.keycode in [KEY_MINUS, KEY_KP_SUBTRACT]:
		_brush_width.value -= 1
	elif key.keycode >= KEY_1 and key.keycode <= KEY_4:
		_pick_tool(key.keycode - KEY_1)
	else:
		return
	get_viewport().set_input_as_handled()


## Prüft den Entwurf sofort und zeigt, was dabei herauskommt.
func check() -> void:
	_wait = -1.0
	var result := _simulation.survey(_scenario, draft.write())
	for line in _remarks.get_children():
		_remarks.remove_child(line)
		line.queue_free()
	canvas.marks.clear()
	var is_playable := true
	for remark: Dictionary in result.remarks:
		is_playable = is_playable and not remark.is_fatal
		var line := Button.new()
		line.text = remark.text
		line.flat = true
		line.alignment = HORIZONTAL_ALIGNMENT_LEFT
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		line.focus_mode = Control.FOCUS_NONE
		line.add_theme_font_size_override("font_size", 14)
		line.add_theme_color_override("font_color", Hud.BAD if remark.is_fatal else Hud.CAUTION)
		if remark.position != null:
			var spot: Vector2 = remark.position / Battlefield.CELL
			canvas.marks.append({position = spot, is_fatal = remark.is_fatal})
			line.tooltip_text = "Ein Klick zeigt die Stelle."
			line.pressed.connect(canvas.show_cell.bind(spot))
		_remarks.add_child(line)
	if result.remarks.is_empty():
		var line := Menu.note("Alles ist erreichbar, und kein Startplatz ist im Nachteil.", 14)
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		line.add_theme_color_override("font_color", Hud.GOOD)
		_remarks.add_child(line)
	for button: Button in [_view, _test, _measure]:
		button.disabled = not is_playable
	_list_prospects(result.prospects)
	canvas.queue_redraw()


func _add_bar() -> void:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 6)
	add_child(bar)
	_add_button(bar, Button.new(), "Neu", "Leere Karte anlegen", func() -> void: _fresh.show())
	_open.flat = false
	_open.text = "Öffnen"
	_open.tooltip_text = "Eigene Karte öffnen oder eine mitgelieferte als Vorlage nehmen"
	_open.focus_mode = Control.FOCUS_NONE
	_open.about_to_popup.connect(_list_files)
	_open.get_popup().id_pressed.connect(_on_file_chosen)
	bar.add_child(_open)
	_add_button(bar, _save, "Speichern", "Strg+S", save_map)
	_add_button(bar, Button.new(), "Kopie", "Unter neuem Namen weiterarbeiten", func() -> void:
		draft.file = ""
		_name.text += " 2"
		draft.title = _name.text
		save_map())
	_add_button(bar, _delete, "Löschen", "Datei dieser Karte löschen. Der Entwurf bleibt hier stehen.", _on_delete)
	bar.add_child(VSeparator.new())
	_add_button(bar, _undo, "Rückgängig", "Strg+Z", _step.bind(true))
	_add_button(bar, _redo, "Wiederholen", "Strg+Y", _step.bind(false))
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.clip_text = true
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bar.add_child(_status)
	_add_button(bar, _view, "Ansehen", "Das Gelände im Spiel ansehen, ohne Gegner", _try.bind(true))
	_add_button(bar, _test, "Testen", "Gegen den Computer auf „Mittel“ spielen, du beginnst auf Platz 1", _try.bind(false))
	_test.add_theme_color_override("font_color", Color(0.75, 1.0, 0.7))


func _add_button(to: Control, button: Button, title: String, hint: String, action: Callable) -> void:
	button.text = title
	button.tooltip_text = hint
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(action)
	to.add_child(button)


func _add_tools(row: Control) -> void:
	var column := _column(row, 246)
	column.add_child(Menu.heading("Gelände", 17))
	var grid := _grid(column, 2)
	for symbol: String in GROUND_NAMES:
		_add_brush(grid, symbol, GROUND_NAMES[symbol], GROUND_HINTS[symbol])
	var tools := _grid(column, 2)
	var group := ButtonGroup.new()
	for i in TOOL_NAMES.size():
		var button := Button.new()
		button.text = TOOL_NAMES[i]
		button.tooltip_text = "%s  [%d]" % [TOOL_HINTS[i], i + 1]
		button.toggle_mode = true
		button.button_group = group
		button.focus_mode = Control.FOCUS_NONE
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", 15)
		button.pressed.connect(_pick_tool.bind(i))
		tools.add_child(button)
		_tools.append(button)
	column.add_child(_width_label)
	_brush_width.min_value = 1
	_brush_width.max_value = 24
	_brush_width.focus_mode = Control.FOCUS_NONE
	_brush_width.tooltip_text = "Auch mit Plus und Minus"
	_brush_width.value = canvas.width
	_brush_width.value_changed.connect(_set_width)
	_set_width(canvas.width)
	column.add_child(_brush_width)
	_rough.text = "Rand ausfransen"
	_rough.tooltip_text = "Wälder, Hügel und Ufer wirken so natürlicher."
	_rough.focus_mode = Control.FOCUS_NONE
	_rough.toggled.connect(func(on: bool) -> void: canvas.is_rough = on)
	column.add_child(_rough)
	column.add_child(Menu.heading("Spiegeln", 17))
	for title in MapDraft.MIRROR_NAMES:
		_mirror.add_item(title)
	_mirror.select(draft.mirror)
	_mirror.focus_mode = Control.FOCUS_NONE
	_mirror.tooltip_text = "Was du malst und aufstellst, entsteht auf allen Seiten zugleich. Vierfach gedreht und acht Teile gehen nur auf quadratischen Karten."
	_mirror.item_selected.connect(func(index: int) -> void:
		draft.mirror = index as MapDraft.Mirror
		canvas.queue_redraw())
	column.add_child(_mirror)
	column.add_child(Menu.heading("Aufstellen", 17))
	var objects := _grid(column, 2)
	objects.name = "Objects"


func _add_objects(landmarks: Array[Dictionary]) -> void:
	var grid: GridContainer = find_child("Objects", true, false)
	for symbol: String in OBJECT_NAMES:
		_add_brush(grid, symbol, OBJECT_NAMES[symbol], OBJECT_HINTS[symbol])
	for type in landmarks:
		_add_brush(grid, type.symbol, type.name, "Ziviles Gebäude, das Trupps besetzen können.")


func _add_brush(grid: Control, symbol: String, title: String, hint: String) -> void:
	var button := Button.new()
	button.text = title
	button.tooltip_text = hint if symbol in MapDraft.GROUND else "%s\n%s\nLinks aufstellen oder verschieben, rechts wegnehmen." % [title, hint]
	button.toggle_mode = true
	button.clip_text = true
	button.focus_mode = Control.FOCUS_NONE
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.custom_minimum_size = Vector2(96, 30)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", 14)
	button.add_theme_constant_override("h_separation", 5)
	button.pressed.connect(_choose.bind(symbol))
	grid.add_child(button)
	_brushes[symbol] = button


func _add_facts(row: Control) -> void:
	var column := _column(row, 262)
	column.add_child(Menu.heading("Karte", 17))
	_name.placeholder_text = "Name"
	_name.max_length = 40
	_name.text_changed.connect(func(value: String) -> void:
		draft.title = value
		_mark_unsaved())
	column.add_child(_name)
	for id: String in LANDSCAPES:
		_landscape.add_item(LANDSCAPES[id])
		_landscape.set_item_metadata(-1, id)
	_landscape.focus_mode = Control.FOCUS_NONE
	_landscape.item_selected.connect(func(index: int) -> void:
		draft.remember()
		draft.landscape = _landscape.get_item_metadata(index)
		draft.renamed.emit()
		canvas._repaint([])
		_change())
	column.add_child(_landscape)
	_text.placeholder_text = "Kurze Beschreibung"
	_text.max_length = 160
	_text.text_changed.connect(func(value: String) -> void:
		draft.text = value
		_mark_unsaved())
	column.add_child(_text)
	var line := HBoxContainer.new()
	column.add_child(line)
	_extent.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(_extent)
	for step: int in [-8, 8]:
		_add_button(line, Button.new(), "–" if step < 0 else "+", "Ringsum vier Zellen weniger" if step < 0 else "Ringsum vier Zellen mehr", func() -> void:
			draft.remember()
			draft.resize(draft.size + Vector2i.ONE * step)
			_change())
	column.add_child(HSeparator.new())
	column.add_child(Menu.heading("Prüfung", 17))
	column.add_child(_remarks)
	_table.add_theme_constant_override("h_separation", 9)
	column.add_child(_table)
	column.add_child(HSeparator.new())
	_measure.toggle_mode = true
	_measure.text = "Fairness messen"
	_measure.tooltip_text = "Lässt im Hintergrund Computer gegeneinander spielen, alle mit derselben Nation, und zählt, von welchem Platz sie gewinnen."
	_measure.focus_mode = Control.FOCUS_NONE
	_measure.toggled.connect(_on_measure)
	column.add_child(_measure)
	column.add_child(_result)


func _column(row: Control, width: float) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.x = width
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	row.add_child(scroll)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 6)
	scroll.add_child(column)
	return column


func _grid(to: Control, columns: int) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = columns
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	to.add_child(grid)
	return grid


## Fenster für eine leere Karte
func _add_fresh() -> void:
	_fresh.top_level = true
	_fresh.hide()
	add_child(_fresh)
	var lines := VBoxContainer.new()
	lines.add_theme_constant_override("separation", 10)
	_fresh.add_child(lines)
	lines.add_child(Menu.heading("Neue Karte", 22))
	var kind := OptionButton.new()
	for id: String in LANDSCAPES:
		kind.add_item(LANDSCAPES[id])
	kind.focus_mode = Control.FOCUS_NONE
	lines.add_child(kind)
	for i in SIZES.size():
		_add_button(lines, Button.new(), "%s  (%d × %d Zellen)" % [SIZE_NAMES[i], SIZES[i].x, SIZES[i].y], "", func() -> void:
			_fresh.hide()
			draft.remember()
			_start_fresh(SIZES[i], LANDSCAPES.keys()[kind.selected])
			tell("Leere Karte. Rückgängig holt die vorige zurück."))
	_add_button(lines, Button.new(), "Abbrechen", "", _fresh.hide)
	_fresh.visibility_changed.connect(func() -> void:
		if _fresh.visible:
			_fresh.reset_size()
			_fresh.global_position = (get_viewport_rect().size - _fresh.size) / 2.0)


func _start_fresh(extent: Vector2i, kind: String) -> void:
	draft.landscape = kind
	draft.title = "Neue Karte"
	draft.text = ""
	draft.file = ""
	_saved_text = ""
	draft.clear(extent)
	canvas.fit()
	_change()


## Nach jeder abgeschlossenen Änderung
func _change() -> void:
	_wait = PAUSE
	_measure.button_pressed = false
	for line in _result.get_children():
		line.queue_free()
	_undo.disabled = not draft.can_undo()
	_redo.disabled = not draft.can_redo()
	if is_visible_in_tree():
		_write(draft_file)
	_mark_unsaved()


func _mark_unsaved() -> void:
	_save.text = "Speichern" if draft.write() == _saved_text else "Speichern •"


func _write(file: String) -> bool:
	var out := FileAccess.open(file, FileAccess.WRITE)
	return out != null and out.store_string(draft.write())


func _step(is_back: bool) -> void:
	if is_back:
		draft.undo()
	else:
		draft.redo()
	_change()


func _choose(symbol: String) -> void:
	canvas.symbol = symbol
	for other in _brushes:
		_brushes[other].button_pressed = other == symbol
	for button in _tools:
		button.disabled = symbol not in MapDraft.GROUND
	canvas.queue_redraw()


func _set_width(value: float) -> void:
	canvas.width = int(value)
	_width_label.text = "Breite: %d Zellen, %d m" % [value, value * Battlefield.CELL]


func _pick_tool(tool: int) -> void:
	canvas.tool = tool as MapCanvas.Tool
	_tools[tool].button_pressed = true
	canvas.queue_redraw()


func _describe(cell: Vector2i) -> void:
	if not draft.has(cell):
		tell("")
		return
	var index := draft.object_at(cell)
	var what := _brushes[draft.symbol_at(cell)].text
	if index >= 0:
		var symbol: String = draft.objects[index].symbol
		what = "Startplatz %d" % draft.number_of(index) if symbol == "1" else _brushes[symbol].text
	tell("%s  ·  Zelle %d, %d" % [what, cell.x + 1, cell.y + 1])


## Zeigt die Angaben des Entwurfs in den Feldern.
func _show_facts() -> void:
	if _name.text != draft.title:
		_name.text = draft.title
	if _text.text != draft.text:
		_text.text = draft.text
	_landscape.select(LANDSCAPES.keys().find(draft.landscape))
	_extent.text = "%d × %d Zellen, %d × %d m" % [draft.size.x, draft.size.y, draft.size.x * Battlefield.CELL, draft.size.y * Battlefield.CELL]
	_extent.add_theme_font_size_override("font_size", 14)
	_delete.disabled = draft.file.is_empty()
	for i in MapDraft.MIRROR_NAMES.size():
		_mirror.set_item_disabled(i, not draft.allows(i as MapDraft.Mirror))
	if not draft.allows(draft.mirror):
		draft.mirror = MapDraft.Mirror.TURN
	_mirror.select(draft.mirror)
	_brushes[":"].text = SOFT_NAMES.get(draft.landscape, GROUND_NAMES[":"])
	for symbol in _brushes:
		if symbol in MapDraft.GROUND or symbol in MapDraft.HOUSES:
			_brushes[symbol].icon = _swatch(canvas.tone(symbol))
		else:
			_brushes[symbol].icon = _swatch({"1": MapSketch.FREE, "$": MapSketch.DEPOT, "o": Minimap.OIL_COLOR}.get(symbol, LandmarkView.NEUTRAL))


static func _swatch(color: Color) -> Texture2D:
	var picture := Image.create(14, 14, false, Image.FORMAT_RGB8)
	picture.fill(color.darkened(0.5))
	picture.fill_rect(Rect2i(1, 1, 12, 12), color)
	return ImageTexture.create_from_image(picture)


## Wege jedes Startplatzes in Metern, damit man sieht, wer es wie weit hat
func _list_prospects(prospects: Array) -> void:
	for cell in _table.get_children():
		_table.remove_child(cell)
		cell.queue_free()
	if prospects.is_empty():
		return
	const COLUMNS: Array[Array] = [["Platz", ""], ["Lager", "depot"], ["Öl", "oil"], ["Zivil", "landmark"], ["Gegner", "enemy"]]
	_table.columns = COLUMNS.size()
	for column in COLUMNS:
		var head := Menu.note(column[0], 13)
		head.tooltip_text = "Fahrweg in Metern" if column[1] else ""
		head.mouse_filter = Control.MOUSE_FILTER_PASS
		_table.add_child(head)
	for i in prospects.size():
		for column in COLUMNS:
			var way: int = prospects[i][column[1]] if column[1] else i + 1
			var cell := Menu.note(str(way) if way >= 0 else "–", 14)
			cell.add_theme_color_override("font_color", Color.WHITE)
			_table.add_child(cell)


func _on_measure(on: bool) -> void:
	_measure.text = "Messung abbrechen" if on else "Fairness messen"
	if not on:
		_simulation.stop_trials()
		return
	var problem := _simulation.start_trials(_scenario, draft.write(), draft.count("1") * TRIALS_PER_PLACE)
	if problem:
		_measure.button_pressed = false
		tell(problem, Hud.BAD)
		return
	_show_trials()


func _show_trials() -> void:
	var state := _simulation.trials()
	if state.is_empty():
		return
	for line in _result.get_children():
		_result.remove_child(line)
		line.queue_free()
	var decided: int = state.played - state.undecided
	for place: int in state.wins.size():
		var line := HBoxContainer.new()
		var title := Menu.note("Platz %d" % (place + 1), 14)
		title.custom_minimum_size.x = 54
		line.add_child(title)
		var bar := ProgressBar.new()
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.custom_minimum_size.y = 14
		bar.add_theme_font_size_override("font_size", 11)
		bar.value = 100.0 * state.wins[place] / maxi(decided, 1)
		line.add_child(bar)
		_result.add_child(line)
	var verdict := "%d von %d Partien" % [state.played, state.total]
	var tone := Menu.MUTED
	if state.error:
		verdict = state.error
		tone = Hud.BAD
	elif state.played >= state.total:
		verdict += ", fair soweit messbar." if not state.is_lopsided else ". Der Unterschied ist größer als der Zufall."
		tone = Hud.CAUTION if state.is_lopsided else Hud.GOOD
		if state.undecided:
			verdict += " %d blieben offen." % state.undecided
	var note := Menu.note(verdict, 14)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_color_override("font_color", tone)
	_result.add_child(note)
	if state.error or state.played >= state.total:
		_measure.set_pressed_no_signal(false)
		_measure.text = "Fairness messen"


func _list_files() -> void:
	var popup := _open.get_popup()
	popup.clear()
	_files.clear()
	for map in Landscapes.all():
		if map.contains("/"):
			_list_file(popup, map)
	if popup.item_count > 0:
		popup.add_separator()
	popup.add_item("Datei importieren …", 1000)
	popup.add_item("Ordner mit den Karten zeigen", 1001)
	popup.add_separator("Mitgelieferte als Vorlage")
	for map in Landscapes.MAPS:
		_list_file(popup, map)


func _list_file(popup: PopupMenu, map: String) -> void:
	popup.add_item(Landscapes.about(Landscapes.read(map)).name, _files.size())
	_files.append(map)


func _on_file_chosen(id: int) -> void:
	match id:
		1000:
			var dialog := FileDialog.new()
			dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
			dialog.access = FileDialog.ACCESS_FILESYSTEM
			dialog.use_native_dialog = true
			dialog.filters = PackedStringArray(["*.txt ; Karten"])
			dialog.file_selected.connect(import_map)
			dialog.visibility_changed.connect(func() -> void:
				if not dialog.visible:
					dialog.queue_free())
			add_child(dialog)
			dialog.popup_centered_ratio(0.6)
		1001:
			DirAccess.make_dir_recursive_absolute(Landscapes.own_folder)
			OS.shell_open(ProjectSettings.globalize_path(Landscapes.own_folder))
		_:
			open_map(_files[id])


## Löscht erst beim zweiten Klick.
func _on_delete() -> void:
	if _delete.text != "Wirklich?":
		_delete.text = "Wirklich?"
		get_tree().create_timer(3.0).timeout.connect(func() -> void: _delete.text = "Löschen")
		return
	_delete.text = "Löschen"
	DirAccess.remove_absolute(draft.file)
	draft.file = ""
	_saved_text = ""
	_mark_unsaved()
	_show_facts()
	saved.emit()
	tell("Die Datei ist gelöscht, der Entwurf steht noch hier.")


## Freier Dateiname zu einem Titel, nur mit Zeichen, die jedes System mag
static func _free_file(title: String) -> String:
	var stem := title.to_lower().replace("ä", "ae").replace("ö", "oe").replace("ü", "ue").replace("ß", "ss")
	stem = RegEx.create_from_string("[^a-z0-9]+").sub(stem, "_", true).lstrip("_").rstrip("_")
	if stem.is_empty():
		stem = "karte"
	var file := Landscapes.own_folder.path_join(stem + ".txt")
	var number := 2
	while FileAccess.file_exists(file):
		file = Landscapes.own_folder.path_join("%s_%d.txt" % [stem, number])
		number += 1
	return file


func _try(watches: bool) -> void:
	check()
	if _test.disabled:
		tell("Behebe zuerst, was rechts rot steht.", Hud.CAUTION)
		return
	_measure.button_pressed = false
	if _write(draft_file):
		test_requested.emit(draft_file, watches)


func _on_shown() -> void:
	if not is_inside_tree():
		return
	var is_open := is_visible_in_tree()
	set_process(is_open)
	if is_open and not get_window().files_dropped.is_connected(_on_files_dropped):
		get_window().files_dropped.connect(_on_files_dropped)
	elif not is_open and _simulation:
		_measure.button_pressed = false
		_fresh.hide()
		if get_window().files_dropped.is_connected(_on_files_dropped):
			get_window().files_dropped.disconnect(_on_files_dropped)


func _on_files_dropped(files: PackedStringArray) -> void:
	import_map(files[0])
