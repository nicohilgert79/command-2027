# SPDX-License-Identifier: GPL-3.0-or-later
class_name Battlefield
extends Node3D
## Baut die Landschaft aus der Textkarte, die auch die Simulation liest.

## Kantenlänge einer Zelle in Metern, wie `CELL_SIZE` im Simulationskern.
const CELL := 4.0
## So weit reicht die Landschaft über die Karte hinaus.
const MARGIN := 210.0
const WATER_LEVEL := -0.6
## So weit reicht das Meer.
const OFFING := 600.0
## Bildpunkte je Zelle für niedergefahrenes Gras.
const WORN := 4

const GROUND_SHADER := preload("res://scripts/ground.gdshader")
const WATER_SHADER := preload("res://scripts/water.gdshader")
const GRASS_SHADER := preload("res://scripts/grass.gdshader")
const NOISE := preload("res://assets/textures/noise.webp")

var size := Vector2.ZERO
## Farbe jeder Zelle für die Übersichtskarte.
var overview: Image
var terrain: Terrain
var look: Dictionary

var _random := RandomNumberGenerator.new()
## Wo kein Gras steht: Rot unter Gebäuden, Grün niedergefahren und verbrannt.
var _built: Image
## Gelände, in Rot das Wasser
var _mask: Image
var _built_texture: ImageTexture
var _built_changed := false
## Werte für alle Shader, die das Gelände kennen müssen.
var _shared: Dictionary[String, Variant] = {}

## Anteil der Grasbüschel, die gezeichnet werden.
var grass_share := 1.0:
	set(value):
		grass_share = value
		for tile: MultiMeshInstance3D in _grass:
			tile.multimesh.visible_instance_count = int(tile.multimesh.instance_count * value)

var forest: Forest
var props: Props
var wildlife: Wildlife
var town: Town
var backdrop: Backdrop
## Straßen, die über den Kartenrand hinausführen: Stelle am Rand, Richtung und halbe Breite in Metern
var exits: Array[Dictionary] = []
var harbour: Harbour
## Schneefall oder Sandschleier, je nach Landschaft auch `null`.
var weather: Weather
var show_weather := true:
	set(value):
		show_weather = value
		if weather:
			weather.visible = value

var _grass: Array[MultiMeshInstance3D] = []
## Große Felsen nach Zelle, siehe `solid_near`
var _rocks: Dictionary[Vector2i, Array] = {}


func build(map: String) -> void:
	for child in get_children():
		child.queue_free()
	_rocks.clear()
	_random.seed = hash(map)
	look = Landscapes.look(map)

	# Globale Werte rechnet Godot nicht in lineare Farben um.
	RenderingServer.global_shader_parameter_set("mud_color", (look.mud as Color).srgb_to_linear())
	RenderingServer.global_shader_parameter_set("camo_color", (look.camo as Color).srgb_to_linear())
	RenderingServer.global_shader_parameter_set("weather_cover", (look.cover as Color).srgb_to_linear())

	var rows := Landscapes.rows(map)
	var cells := Vector2i(rows[0].length(), rows.size())
	size = Vector2(cells) * CELL
	overview = Landscapes.overview(map)
	# Weich gefiltert entstehen daraus Ufer, Geröllränder und Waldsäume.
	var mask := Image.create(cells.x, cells.y, false, Image.FORMAT_RGBA8)
	mask.fill(Color(0, 0, 0, 0))
	var paths := Image.create(cells.x, cells.y, false, Image.FORMAT_RGBA8)
	paths.fill(Color(0, 0, 0, 0))
	var rocks: Array[Vector2i] = []
	var wooded: Array[Vector2i] = []
	for y in cells.y:
		for x in cells.x:
			match rows[y][x]:
				"~":
					mask.set_pixel(x, y, Color(1, 0, 0, 0))
				"#":
					mask.set_pixel(x, y, Color(0, 1, 0, 0))
					rocks.append(Vector2i(x, y))
				"^":
					mask.set_pixel(x, y, Color(0, 0, 1, 0))
				"f":
					mask.set_pixel(x, y, Color(0, 0, 0, 1))
					wooded.append(Vector2i(x, y))
				"=", "P":
					paths.set_pixel(x, y, Color(1, 0, 0, 0))
				":":
					paths.set_pixel(x, y, Color(0, 1, 0, 0))
	_open_roads(rows, paths)
	var plots := _plots(rows) if look.crop else ([] as Array[Rect2i])
	for plot in plots:
		for y in range(plot.position.y, plot.end.y):
			for x in range(plot.position.x, plot.end.x):
				paths.set_pixel(x, y, Color(0, 0, 1, 0))
	mask = _natural(mask, 3.6)
	_mask = mask
	# Straßen bekommen glatte Ränder.
	paths = _natural(_blurred(paths), 0.8)
	terrain = Terrain.new(mask, paths, size, MARGIN, look, exits)
	_built = Image.create(cells.x * WORN, cells.y * WORN, false, Image.FORMAT_RG8)
	_built_texture = ImageTexture.create_from_image(_built)
	_shared = {
		"map_size": size, "margin": MARGIN, "height_step": Terrain.STEP, "heights": terrain.texture,
		"mask": ImageTexture.create_from_image(mask), "paths": ImageTexture.create_from_image(paths),
		"built": _built_texture, "noise_map": NOISE, "fields": look.fields,
	}

	_add_ground()
	_add_water()
	# Die Häuser ebnen ihren Grund ein, bevor darauf etwas wächst.
	town = Town.new(self, rows, RtsSimulation.lots(map), hash(map))
	add_child(town)
	harbour = Harbour.new(self, rows, hash(map) + 1)
	add_child(harbour)
	backdrop = Backdrop.new(self, _is_free_beyond, hash(map) + 2)
	add_child(backdrop)
	_add_rocks(rocks)
	_add_trees(mask, cells, wooded)
	var kept := _kept_free(rows)
	for cell in town.served:
		for i in 9:
			@warning_ignore("integer_division")
			kept[cell + Vector2i(i % 3 - 1, i / 3 - 1)] = true
	for plot in plots:
		for y in range(plot.position.y, plot.end.y):
			for x in range(plot.position.x, plot.end.x):
				kept[Vector2i(x, y)] = true
	_add_plants(rows, wooded, plots, kept)
	props = Props.new(self, rows, kept, plots, _random.randi())
	add_child(props)
	wildlife = Wildlife.new(self, rows, _random.randi())
	add_child(wildlife)
	_add_grass()
	weather = null
	if look.weather:
		weather = Weather.new(look.weather)
		weather.visible = show_weather
		add_child(weather)


## Punkt auf dem Boden.
func ground(x: float, z: float) -> Vector3:
	return Vector3(x, terrain.at(x, z), z)


## Liegt die Stelle unter Wasser? Senken an Land können tiefer sein als `WATER_LEVEL`.
func is_wet(at: Vector3) -> bool:
	var spot := Vector2i(Vector2(at.x, at.z) / size * Vector2(_mask.get_size()))
	return at.y < WATER_LEVEL and Rect2i(Vector2i.ZERO, _mask.get_size()).has_point(spot) and _mask.get_pixelv(spot).r > 0.5


## Liegt die Stelle jenseits der Karte im Meer oder See?
func is_offshore(at: Vector2) -> bool:
	var extent := _mask.get_size()
	return _mask.get_pixelv(Vector2i(at / size * Vector2(extent)).clamp(Vector2i.ZERO, extent - Vector2i.ONE)).r > 0.05


## Führt dort jenseits der Karte eine Straße oder ein Gleis entlang? `spare` ist der Abstand, den es braucht.
func is_on_way(at: Vector2, spare := 0.0) -> bool:
	return town.is_on_line(at, spare) or exits.any(func(exit: Dictionary) -> bool: return _beside(exit, at) < 4.0 + spare)


## Abstand zum Rand einer Straße, die die Karte verlässt
static func _beside(exit: Dictionary, at: Vector2) -> float:
	var off := at - (exit.from as Vector2)
	return absf(off.cross(exit.way)) - exit.half if off.dot(exit.way) > 0.0 else INF


## Findet die Straßen, die den Kartenrand queren, und kennzeichnet sie in `paths`. Was am Rand
## entlangführt, endet dort.
func _open_roads(rows: PackedStringArray, paths: Image) -> void:
	const WIDEST := 4
	exits.clear()
	var extent := Vector2i(rows[0].length(), rows.size())
	for way: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		var along := Vector2i(absi(way.y), absi(way.x))
		var corner := (extent - Vector2i.ONE) * way.max(Vector2i.ZERO)
		var run: Array[Vector2i] = []
		for i in extent[along.max_axis_index()] + 1:
			var cell := corner + along * i
			if cell.x < extent.x and cell.y < extent.y and rows[cell.y][cell.x] == "=" and rows[cell.y - way.y][cell.x - way.x] == "=":
				run.append(cell)
				continue
			if not run.is_empty() and run.size() <= WIDEST:
				for piece in run:
					paths.set_pixelv(piece, Color(1, 0, 0, 1))
					paths.set_pixelv(piece - way, Color(1, 0, 0, 1))
				var middle := (Vector2(run[0] + run[-1]) + Vector2.ONE + Vector2(way)) * CELL / 2.0
				exits.append({from = middle, way = Vector2(way), half = run.size() * CELL / 2.0})
			run.clear()


## Darf dort eine Kulisse stehen? Windräder gibt es auch auf See, aber nicht auf halbem Weg.
func _is_free_beyond(at: Vector2, floats: bool, reach: float) -> bool:
	if is_on_way(at, reach):
		return false
	var wet := 0
	for side: Vector2 in [Vector2.ZERO, Vector2(24, 0), Vector2(-24, 0), Vector2(0, 24), Vector2(0, -24)]:
		wet += int(is_offshore(at + side))
	return wet == 0 or floats and wet == 5


## Bereitet den Bauplatz eines Gebäudes vor und liefert die Stelle, an der es steht. Bei `is_wooded` müssen
## Pioniere dort erst roden, danach ist `clear_site` an der Reihe.
func level(centre: Vector2, extent: Vector2, is_wooded := false) -> Vector3:
	var area := Rect2i(((centre - extent / 2.0) * WORN / CELL).round(), (extent * WORN / CELL).round())
	_built.fill_rect(area, Color(1, 1, 0))
	_built_changed = true
	forest.clear(centre, extent + Vector2.ONE * 1.5, is_wooded)
	props.clear(centre, extent + Vector2.ONE * 3.0)
	town.clear(centre, extent + Vector2.ONE * 3.0)
	wildlife.block(centre, extent)
	var height := terrain.flatten(centre, extent)
	town.settle(centre, extent)
	forest.settle(centre, extent + Vector2.ONE * 12.0, terrain)
	return Vector3(centre.x, height, centre.y)


## Die letzten Bäume sind gefallen, jetzt kommen die Stümpfe heraus.
func clear_site(centre: Vector2, extent: Vector2) -> void:
	forest.clear(centre, extent + Vector2.ONE * 1.5)


## In diesen Zellen haben Pioniere den Wald gerodet. Auf der Übersichtskarte ist er dann auch weg.
func fell(cell: Vector2i, at_once: bool) -> int:
	overview.set_pixelv(cell, look.overview)
	return forest.fell(cell, at_once)


## Dasselbe für ein Haus, bevor es Bewuchs gibt.
func prepare(centre: Vector2, extent: Vector2) -> Vector3:
	_built.fill_rect(Rect2i(((centre - extent / 2.0) * WORN / CELL).round(), (extent * WORN / CELL).round()), Color(1, 1, 0))
	_built_changed = true
	return Vector3(centre.x, terrain.flatten(centre, extent), centre.y)


## Mittelt jeden Bildpunkt mit seinen acht Nachbarn.
func _blurred(picture: Image) -> Image:
	var result := picture.duplicate() as Image
	var last := picture.get_size() - Vector2i.ONE
	for y in picture.get_height():
		for x in picture.get_width():
			var sum := Color(0, 0, 0, 0)
			for j in range(-1, 2):
				for i in range(-1, 2):
					var at := Vector2i(x + i, y + j).clamp(Vector2i.ZERO, last)
					sum += picture.get_pixelv(at) * (2 - absi(i)) * (2 - absi(j)) / 16.0
			result.set_pixel(x, y, sum)
	return result


## Macht aus den Zellen runde, um bis zu `rough` Bildpunkte verbogene Umrisse. Vier Bildpunkte je
## Zelle.
func _natural(cells: Image, rough: float) -> Image:
	var fine := cells.duplicate() as Image
	fine.resize(cells.get_width() * 2, cells.get_height() * 2, Image.INTERPOLATE_NEAREST)
	var extent := fine.get_size()
	for way: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN]:
		var source := fine.duplicate() as Image
		for y in extent.y:
			for x in extent.x:
				var at := Vector2i(x, y)
				var before := source.get_pixelv((at - way).max(Vector2i.ZERO))
				var after := source.get_pixelv((at + way).min(extent - Vector2i.ONE))
				var here := source.get_pixelv(at)
				if before != here or after != here:
					fine.set_pixelv(at, (before + here + after) / 3.0)
	fine.resize(extent.x * 2, extent.y * 2, Image.INTERPOLATE_CUBIC)
	extent = fine.get_size()
	var noise := FastNoiseLite.new()
	noise.seed = _random.randi()
	noise.frequency = 0.11
	var result := fine.duplicate() as Image
	for y in extent.y:
		for x in extent.x:
			var bend := Vector2(noise.get_noise_2d(x, y), noise.get_noise_2d(x + 500.0, y)) * rough
			var from := Vector2i((Vector2(x, y) + bend).round()).clamp(Vector2i.ZERO, extent - Vector2i.ONE)
			if from.x != x or from.y != y:
				result.set_pixel(x, y, fine.get_pixelv(from))
	return result


## Drückt das Gras im Umkreis nieder. Bei `bare` wächst in der Mitte keins mehr.
func trample(at: Vector3, radius: float, bare := false) -> void:
	var middle := Vector2(at.x, at.z) * WORN / CELL
	var reach := radius * WORN / CELL
	for y in range(floori(middle.y - reach), ceili(middle.y + reach) + 1):
		for x in range(floori(middle.x - reach), ceili(middle.x + reach) + 1):
			if Rect2i(Vector2i.ZERO, _built.get_size()).has_point(Vector2i(x, y)):
				var close := clampf(1.3 - Vector2(x + 0.5, y + 0.5).distance_to(middle) / reach, 0.0, 1.0)
				var before := _built.get_pixel(x, y)
				if close > before.g:
					_built.set_pixel(x, y, Color(maxf(before.r, float(bare and close > 0.55)), close, 0.0))
					_built_changed = true


## Räumt einen Streifen von `width` Metern frei. Bei `bare` wächst dort auch kein Gras mehr.
func clear_strip(from: Vector2, to: Vector2, width: float, bare := false) -> void:
	var steps := maxi(ceili(from.distance_to(to) / 2.0), 1)
	for i in steps + 1:
		var at := from.lerp(to, float(i) / steps)
		forest.clear(at, Vector2.ONE * width)
		props.clear(at, Vector2.ONE * width)
		trample(Vector3(at.x, 0.0, at.y), width / 2.0, bare)


func _process(_delta: float) -> void:
	if _built_changed and Engine.get_process_frames() % 12 == 0:
		_built_texture.update(_built)
		_built_changed = false


## Material, dessen Shader über `terrain.gdshaderinc` das Gelände kennt.
func shaded(shader: Shader) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
	for key: String in _shared:
		material.set_shader_parameter(key, _shared[key])
	return material


func _add_ground() -> void:
	var material := shaded(GROUND_SHADER)
	material.set_shader_parameter("colors", Landscapes.stack(look.layers, "c"))
	material.set_shader_parameter("normals", Landscapes.stack(look.layers, "n"))
	material.set_shader_parameter("tints", PackedColorArray(look.tints))
	material.set_shader_parameter("sizes", PackedFloat32Array(look.sizes))
	material.set_shader_parameter("wetness", look.wetness)
	material.set_shader_parameter("snow_line", look.get("snow_line", 1000.0))
	_add_plane("Boden", size + Vector2.ONE * MARGIN * 2.0, 0.0, Terrain.STEP, material)


func _add_water() -> void:
	var material := shaded(WATER_SHADER)
	material.set_shader_parameter("deep", look.water_deep)
	material.set_shader_parameter("shallow", look.water_shallow)
	material.set_shader_parameter("floes", look.floes)
	var swell: float = look.get("swell", 0.0)
	material.set_shader_parameter("swell", swell)
	var plane := _add_plane("Wasser", size + Vector2.ONE * (OFFING if swell > 0.0 else MARGIN) * 2.0, WATER_LEVEL, 60.0, material)
	plane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _add_plane(
	title: String, extent: Vector2, height: float, step: float, material: ShaderMaterial
) -> MeshInstance3D:
	var plane := PlaneMesh.new()
	plane.size = extent
	plane.subdivide_width = int(extent.x / step) - 1
	plane.subdivide_depth = int(extent.y / step) - 1
	var instance := MeshInstance3D.new()
	instance.name = title
	instance.mesh = plane
	instance.material_override = material
	instance.position = Vector3(size.x / 2.0, height, size.y / 2.0)
	# Der Shader hebt die Punkte an, davon weiß der Umriss der Ebene nichts.
	instance.custom_aabb = AABB(Vector3(-extent.x / 2.0, -5.0, -extent.y / 2.0), Vector3(extent.x, 60.0, extent.y))
	add_child(instance)
	return instance


## Felsen und Bäume im Umkreis, je Stück Ort, Höhe als y und Radius als w
func solid_near(at: Vector3, radius: float) -> Array[Vector4]:
	var found := forest.trunks_near(at, radius)
	var reach := ceili(radius / CELL)
	var middle := Vector2i(floori(at.x / CELL), floori(at.z / CELL))
	for y in range(-reach, reach + 1):
		for x in range(-reach, reach + 1):
			for rock: Vector4 in _rocks.get(middle + Vector2i(x, y), []):
				found.append(rock)
	return found


func _add_rocks(cells: Array[Vector2i]) -> void:
	var material := Landscapes.surface(look.rock, look.rock_tint, 3.2, look.rock_cover)
	material.set_shader_parameter("bump", 1.4)
	var large_forms: Array[Mesh] = []
	var small_forms: Array[Mesh] = []
	for form in 5:
		large_forms.append(_boulder(form, 34, material))
		small_forms.append(_boulder(form + 5, 12, material))
	var taken: Dictionary[Vector2i, bool] = {}
	for cell in cells:
		taken[cell] = true
	var places: Array[Transform3D] = []
	var pebbles: Array[Transform3D] = []
	for cell in cells:
		# In der Mitte einer Felsgruppe liegen die größten Brocken.
		var inside := 0
		for side: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			inside += int(taken.has(cell + side))
		for i in 7:
			var at := (Vector2(cell) + Vector2(_random.randf(), _random.randf())) * CELL
			var large := i == 0 and inside >= 2
			var width := _random.randf_range(2.2, 3.4) * (1.0 + inside * 0.1) if large else _random.randf_range(0.25, 1.4)
			var stretch := Vector3(width, width * _random.randf_range(0.65, 1.15), width * _random.randf_range(0.75, 1.2))
			var turned := Basis(Vector3.UP, _random.randf() * TAU) * Basis.from_scale(stretch)
			(places if large else pebbles).append(Transform3D(turned, ground(at.x, at.y) + Vector3.UP * stretch.y * 0.15))
			if large:
				_rocks.get_or_add(cell, []).append(Vector4(at.x, stretch.y * 1.05, at.y, maxf(stretch.x, stretch.z) * 0.8))
	_scatter("Felsen", large_forms, places)
	_scatter("Steine", small_forms, pebbles)


func _add_trees(mask: Image, cells: Vector2i, wooded: Array[Vector2i]) -> void:
	var places: Array[Transform3D] = []
	var area := Rect2(Vector2.ZERO, size).grow(5.0)
	var density := FastNoiseLite.new()
	density.seed = _random.randi()
	density.frequency = 0.02
	for attempt in 14000:
		if places.size() >= look.tree_count:
			break
		var at := Vector2(
			_random.randf_range(-MARGIN, size.x + MARGIN), _random.randf_range(-MARGIN, size.y + MARGIN)
		)
		if area.has_point(at) or is_on_way(at) or backdrop.covers(at) or density.get_noise_2dv(at) < _random.randf_range(-0.2, 0.25):
			continue
		if is_offshore(at):
			continue
		if terrain.at(at.x, at.y) > look.get("snow_line", 1000.0) - 14.0:
			continue
		places.append(_tree_place(at, _random.randf_range(0.72, 1.25)))
	var meshes := _plant_meshes(look.trees, 3)
	forest = Forest.new(cells, wooded)
	forest.dress(meshes, size)
	add_child(forest)
	_scatter("Wald", meshes, places)
	# Auf der Karte stehen kleinere Bäume, damit man sieht, was darunter fährt.
	places.clear()
	for cell in wooded:
		for i in 2 if _random.randf() < 0.3 else 1:
			var at := (Vector2(cell) + Vector2(_random.randf(), _random.randf())) * CELL
			places.append(_tree_place(at, _random.randf_range(0.5, 0.85)))
	_scatter("Hain", meshes, places, forest.add)


func _tree_place(at: Vector2, growth: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, _random.randf() * TAU).scaled(Vector3.ONE * growth), ground(at.x, at.y) - Vector3.UP * 0.2)


## Je Art `forms` Wuchsformen. Mehrfach genannte Arten kommen auch mehrfach vor und sind so häufiger.
func _plant_meshes(kinds: Array, forms: int) -> Array[Mesh]:
	var meshes: Array[Mesh] = []
	for i in kinds.size():
		for form in forms:
			var known := kinds.find(kinds[i])
			meshes.append(meshes[known * forms + form] if known < i else Flora.tree(kinds[i], form, look.snow))
	return meshes


## Felder für `look.crop`: Rechtecke auf freiem Boden, abseits von allem, was man braucht.
func _plots(rows: PackedStringArray) -> Array[Rect2i]:
	const EXTENT := Vector2i(9, 7)
	var spots: Array[Vector2i] = []
	var kept := _kept_free(rows)
	for y in range(2, rows.size() - EXTENT.y - 2, 2):
		for x in range(2, rows[0].length() - EXTENT.x - 2, 2):
			var free := true
			for i in EXTENT.x * EXTENT.y:
				@warning_ignore("integer_division")
				var cell := Vector2i(x + i % EXTENT.x, y + i / EXTENT.x)
				if rows[cell.y][cell.x] != "." or kept.has(cell):
					free = false
					break
			if free:
				spots.append(Vector2i(x, y))
	var plots: Array[Rect2i] = []
	while plots.size() < 6 and not spots.is_empty():
		var plot := Rect2i(spots[_random.randi() % spots.size()], EXTENT)
		plots.append(plot)
		spots = spots.filter(func(spot: Vector2i) -> bool: return not plot.grow(12).intersects(Rect2i(spot, EXTENT)))
	return plots


## Zellen rund um Startplätze, Lager, Ölfelder und zivile Gebäude. Dort wächst außerhalb der Wälder nichts.
func _kept_free(rows: PackedStringArray) -> Dictionary[Vector2i, bool]:
	var kept: Dictionary[Vector2i, bool] = {}
	for y in rows.size():
		for x in rows[y].length():
			var radius: int = 9 if rows[y][x] in "12345678" else {"$": 4, "%": 4, "o": 4, "K": 6, "F": 5, "E": 7, "B": 7}.get(rows[y][x], 0)
			for j in range(-radius, radius + 1) if radius else []:
				for i in range(-radius, radius + 1):
					if i * i + j * j <= radius * radius:
						kept[Vector2i(x + i, y + j)] = true
	return kept


## Unterholz, Ufer, verstreute Bäume und Büsche, Baumreihen und Felder.
func _add_plants(rows: PackedStringArray, wooded: Array[Vector2i], plots: Array[Rect2i], kept: Dictionary[Vector2i, bool]) -> void:
	var anywhere := func(cell: Vector2i) -> Vector2: return (Vector2(cell) + Vector2(_random.randf(), _random.randf())) * CELL
	var under: Array[Transform3D] = []
	for cell in wooded:
		if _random.randf() < 0.55:
			var at: Vector2 = anywhere.call(cell)
			under.append(_tree_place(at, _random.randf_range(0.75, 1.15)))
	var bank: Array[Transform3D] = []
	var open: Array[Transform3D] = []
	var avenue: Array[Transform3D] = []
	for y in rows.size():
		for x in rows[y].length():
			var cell := Vector2i(x, y)
			if rows[y][x] == "~":
				if look.bank and Landscapes.beside(rows, cell, "~") and _random.randf() < 0.75:
					# Nur an der Seite zum Ufer
					for symbol: String in [".", "f", "^"]:
						var shore := Landscapes.beside(rows, cell, symbol)
						if shore:
							for i in 3:
								var at := (Vector2(cell) + Vector2.ONE * 0.5 + Vector2(shore) * _random.randf_range(0.35, 0.75)
									+ Vector2(shore.y, shore.x) * _random.randf_range(-0.5, 0.5)) * CELL
								bank.append(_tree_place(at, _random.randf_range(0.75, 1.1)))
							break
				continue
			if rows[y][x] not in [".", "^"] or kept.has(cell):
				continue
			var road := Landscapes.beside(rows, cell, "=")
			if road:
				if look.avenue and rows[y][x] == "." and (x + y) % 3 == 0 and _random.randf() < 0.7:
					avenue.append(_tree_place((Vector2(cell) + Vector2.ONE * 0.5 - Vector2(road) * 0.28) * CELL, _random.randf_range(0.7, 0.95)))
			elif _random.randf() < look.open_share:
				var at: Vector2 = anywhere.call(cell)
				open.append(_tree_place(at, _random.randf_range(0.65, 1.0)))
	var garden: Array[Transform3D] = []
	for at in town.gardens:
		if _random.randf() < 0.6:
			garden.append(_tree_place(at, _random.randf_range(0.6, 0.95)))
	_plant("Garten", look.garden, 2, garden)
	_plant("Unterholz", look.undergrowth, 2, under)
	_plant("Ufer", look.bank, 2, bank)
	_plant("Streuwuchs", look.open, 2, open)
	if look.avenue:
		_plant("Allee", [look.avenue], 3, avenue)
	if look.crop:
		var rowed: Array[Transform3D] = []
		for plot in plots:
			var area := Rect2(Vector2(plot.position) * CELL, Vector2(plot.size) * CELL).grow(-1.2)
			for row in int(area.size.y / 1.05):
				for i in int(area.size.x / 0.8):
					var at := area.position + Vector2(i * 0.8 + _random.randf_range(-0.15, 0.15), row * 1.05 + _random.randf_range(-0.1, 0.1))
					rowed.append(Transform3D(Basis(Vector3.UP, _random.randf_range(-0.3, 0.3)).scaled(Vector3.ONE * _random.randf_range(0.85, 1.15)), ground(at.x, at.y)))
		_plant("Feld", [look.crop], 3, rowed)


func _plant(title: String, kinds: Array, forms: int, places: Array[Transform3D]) -> void:
	if kinds.is_empty():
		return
	var meshes := _plant_meshes(kinds, forms)
	forest.dress(meshes, size)
	_scatter(title, meshes, places, forest.add)


func _add_grass() -> void:
	_grass.clear()
	if look.grass_count == 0:
		return
	var material := shaded(GRASS_SHADER)
	material.set_shader_parameter("blades", preload("res://assets/textures/tuft.webp"))
	material.set_shader_parameter("fresh", look.grass_fresh)
	material.set_shader_parameter("withered", look.grass_withered)
	var mesh := Flora.tuft()
	mesh.surface_set_material(0, material)
	const TILE := 32.0
	for y in range(-1, ceili(size.y / TILE) + 1):
		for x in range(-1, ceili(size.x / TILE) + 1):
			var multimesh := MultiMesh.new()
			multimesh.transform_format = MultiMesh.TRANSFORM_3D
			multimesh.use_custom_data = true
			multimesh.mesh = mesh
			multimesh.instance_count = look.grass_count
			for i in multimesh.instance_count:
				var at := Vector3(_random.randf(), 0.0, _random.randf()) * TILE
				var growth := Vector3.ONE * _random.randf_range(0.28, 0.62)
				growth.y *= _random.randf_range(0.6, 1.0) * look.grass_height
				multimesh.set_instance_transform(i, Transform3D(Basis(Vector3.UP, _random.randf() * TAU).scaled(growth), at))
				multimesh.set_instance_custom_data(i, Color(_random.randf(), 0, 0))
			var instance := MultiMeshInstance3D.new()
			instance.name = "Gras %d %d" % [x, y]
			instance.multimesh = multimesh
			instance.position = Vector3(x, 0.0, y) * TILE
			instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			instance.custom_aabb = AABB(Vector3(-1.0, -4.0, -1.0), Vector3(TILE + 2.0, 20.0, TILE + 2.0))
			instance.visibility_range_end = 190.0
			multimesh.visible_instance_count = int(multimesh.instance_count * grass_share)
			add_child(instance)
			_grass.append(instance)


## Verteilt die Plätze auf die Formen und fasst sie in Kacheln zusammen, damit nicht immer alles
## gezeichnet wird. `note` erfährt von jedem Platz, wo er gelandet ist.
func _scatter(title: String, meshes: Array[Mesh], places: Array[Transform3D], note := Callable()) -> void:
	const TILE := 96.0
	var groups: Dictionary[Vector3i, Array] = {}
	for place in places:
		# Gleiche Formen kommen in denselben Zeichenaufruf.
		var form := meshes.find(meshes[_random.randi() % meshes.size()])
		var key := Vector3i(floori(place.origin.x / TILE), floori(place.origin.z / TILE), form)
		if not groups.has(key):
			groups[key] = []
		groups[key].append(place)
	for key: Vector3i in groups:
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.mesh = meshes[key.z]
		multimesh.instance_count = groups[key].size()
		for i in multimesh.instance_count:
			multimesh.set_instance_transform(i, groups[key][i])
			if note.is_valid():
				note.call(multimesh, i, groups[key][i])
		var instance := MultiMeshInstance3D.new()
		instance.name = "%s %d %d %d" % [title, key.x, key.y, key.z]
		instance.multimesh = multimesh
		add_child(instance)


## Findling: eine Kugel, von der ebene Stücke abgeschlagen sind und die Rauschen aufraut.
func _boulder(form: int, sides: int, material: Material) -> ArrayMesh:
	var sphere := SphereMesh.new()
	sphere.radial_segments = sides
	@warning_ignore("integer_division")
	sphere.rings = sides / 2
	sphere.radius = 1.0
	sphere.height = 2.0
	var arrays := sphere.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var noise := FastNoiseLite.new()
	noise.seed = form
	noise.frequency = 0.8
	noise.fractal_octaves = 4
	var random := RandomNumberGenerator.new()
	random.seed = form
	var cuts: Array[Plane] = []
	for i in 16:
		var normal := Vector3(random.randfn(), random.randfn(), random.randfn()).normalized()
		cuts.append(Plane(normal, random.randf_range(0.62, 0.9)))
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_smooth_group(0)
	for index: int in arrays[Mesh.ARRAY_INDEX]:
		var vertex := vertices[index].snapped(Vector3.ONE * 0.0001)
		var rough := 1.0 + noise.get_noise_3dv(vertex) * 0.3 - absf(noise.get_noise_3dv(vertex * 3.1)) * 0.22
		for cut in cuts:
			vertex -= cut.normal * maxf(cut.distance_to(vertex), 0.0)
		tool.add_vertex(vertex * rough)
	tool.generate_normals()
	var mesh := tool.commit()
	mesh.surface_set_material(0, material)
	return mesh
