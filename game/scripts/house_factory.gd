# SPDX-License-Identifier: GPL-3.0-or-later
class_name HouseFactory
extends RefCounted
## Baut Wohnhäuser in der Art der Landschaft und die Wahrzeichen einer Stadt. Die Straßenseite liegt
## bei +z. Wie Gebäude der Spieler bekommen sie Löcher und stürzen ein, siehe `Breakage`.

## Grundstück eines Hauses in Metern
const LOT := 12.0

## Bauweise je Landschaft: `forms` sind Hausformen, `walls` und `roofs` Farben, `wall` und `roof` die
## Oberflächen mit ihrer Kachel in Metern.
const STYLES: Dictionary[String, Dictionary] = {
	"plaster": {
		forms = ["cottage", "cottage", "gabled", "gabled", "villa", "flats"],
		wall = ["plaster", 4.0], walls = [Color(0.86, 0.82, 0.72), Color(0.9, 0.89, 0.86), Color(0.8, 0.66, 0.42), Color(0.79, 0.62, 0.53), Color(0.64, 0.7, 0.6), Color(0.72, 0.76, 0.79)],
		roof = ["tiles", 2.6], roofs = [Color(0.62, 0.27, 0.17), Color(0.52, 0.23, 0.16), Color(0.24, 0.24, 0.26), Color(0.42, 0.26, 0.19)],
		trim = Color(0.88, 0.87, 0.84), shutter = Color(0.12, 0.24, 0.16),
	},
	"khata": {
		forms = ["khata", "khata", "veranda", "cottage"],
		wall = ["plaster", 4.0], walls = [Color(0.9, 0.9, 0.87), Color(0.86, 0.87, 0.82), Color(0.62, 0.74, 0.8), Color(0.84, 0.76, 0.56)],
		roof = ["cladding", 1.6], roofs = [Color(0.25, 0.36, 0.5), Color(0.42, 0.44, 0.44), Color(0.22, 0.38, 0.28), Color(0.46, 0.2, 0.15)],
		trim = Color(0.2, 0.42, 0.62), shutter = Color(0.2, 0.42, 0.62),
	},
	"adobe": {
		forms = ["adobe", "adobe", "tower", "courtyard"],
		wall = ["plaster", 3.4], walls = [Color(0.74, 0.6, 0.42), Color(0.8, 0.68, 0.5), Color(0.68, 0.52, 0.36), Color(0.84, 0.76, 0.62)],
		roof = ["desert", 3.0], roofs = [Color(0.72, 0.6, 0.44)],
		trim = Color(0.36, 0.24, 0.14), shutter = Color(0.12, 0.38, 0.5),
	},
	"timber": {
		forms = ["cabin", "cabin", "gabled", "shed"],
		wall = ["siding", 1.6], walls = [Color(0.5, 0.1, 0.07), Color(0.5, 0.1, 0.07), Color(0.76, 0.56, 0.16), Color(0.84, 0.84, 0.82), Color(0.2, 0.32, 0.42)],
		roof = ["tiles", 2.6], roofs = [Color(0.17, 0.17, 0.18), Color(0.28, 0.2, 0.17)],
		trim = Color(0.9, 0.9, 0.88), shutter = Color(0.9, 0.9, 0.88),
	},
}

static var _models: Dictionary[String, Dictionary] = {}
static var _paints: Dictionary[String, Material] = {}


## Modell mit `body`, `rubble`, `size` und `height`, bei Wahrzeichen auch `pad`, die Bodenplatte. `form` ist eine Hausform oder ein Wahrzeichen:
## "town_hall", "station", "petrol_station". `size` gilt nur für Wahrzeichen.
static func build(form: String, style: String, size := Vector2.ZERO) -> Dictionary:
	var key := "%s %s %s" % [form, style, size]
	if _models.has(key):
		return _models[key]
	var kit := MeshKit.new()
	var model := {size = Vector2(9.0, 7.6), height = 8.0}
	var materials := _materials(style)
	match form:
		"cottage": _cottage(kit, model, style == "khata")
		"gabled": _gabled(kit, model)
		"villa": _villa(kit, model)
		"flats": _flats(kit, model)
		"khata", "veranda": _khata(kit, model, form == "veranda")
		"adobe": _adobe(kit, model)
		"tower": _tower(kit, model)
		"courtyard": _courtyard(kit, model)
		"cabin": _cabin(kit, model)
		"shed": _shed(kit, model)
		"town_hall": _town_hall(kit, model, size)
		"station": _station(kit, model, size)
		"petrol_station": _petrol_station(kit, model, size)
	if size:
		var pad := MeshKit.new()
		pad.box(&"tar" if form == "petrol_station" else &"slab", Vector3(size.x - 0.6, 1.4, size.y - 0.6), Vector3.UP * -0.56, Vector3.ZERO, 0.05)
		model.pad = pad.finish(materials)
	model.body = kit.finish(materials)
	model.rubble = _rubble(model.size).finish(materials)
	_models[key] = model
	return model


## Anstrich `index` für Wände oder Dach. Er ersetzt das Material gleichen Namens.
static func paint(style: String, part: String, index: int) -> Material:
	var look := STYLES[style]
	var colors: Array = look[part + "s"]
	var key := "%s %s %d" % [style, part, index % colors.size()]
	if not _paints.has(key):
		_paints[key] = StructureFactory.surface(look[part][0], colors[index % colors.size()], look[part][1], 0.96 if part == "wall" else 0.8, 0.75)
	return _paints[key]


static func _materials(style: String) -> Dictionary[StringName, Material]:
	var look := STYLES[style]
	var materials := StructureFactory.materials(Color(0.45, 0.43, 0.36))
	materials[&"wall"] = paint(style, "wall", 0)
	materials[&"roof"] = paint(style, "roof", 0)
	materials[&"trim"] = StructureFactory.fitting(look.trim, 0.7)
	materials[&"shutter"] = StructureFactory.fitting(look.shutter, 0.7)
	materials[&"door"] = StructureFactory.surface("bark", Color(0.42, 0.27, 0.16), 1.2, 0.8, 0.4)
	materials[&"bricks"] = StructureFactory.surface("bricks", Color(0.86, 0.74, 0.68), 2.2, 0.0, 0.6)
	materials[&"stone"] = StructureFactory.surface("concrete", Color(0.7, 0.62, 0.48), 4.0, 0.9, 0.7)
	materials[&"copper"] = StructureFactory.surface("cladding", Color(0.3, 0.5, 0.42), 1.4, 0.95, 0.5)
	materials[&"panel"] = StructureFactory.fitting(Color(0.7, 0.7, 0.68), 0.5)
	materials[&"porcelain"] = StructureFactory.fitting(Color(0.92, 0.92, 0.9), 0.12)
	return materials


# Bauteile

## Mauern mit Sockel
static func _walls(kit: MeshKit, size: Vector3, at := Vector3.ZERO) -> void:
	kit.box(&"wall", size, at + Vector3.UP * size.y / 2.0, Vector3.ZERO, 0.03)
	kit.box(&"concrete", Vector3(size.x + 0.12, 1.5, size.z + 0.12), at + Vector3.UP * -0.3, Vector3.ZERO, 0.03)


## Satteldach mit Giebeln, der First läuft entlang x, mit `across` entlang z.
static func _roof(kit: MeshKit, size: Vector2, at: Vector3, rise: float, across := false, eaves := 0.45, gable := &"wall") -> void:
	var length := size.y if across else size.x
	var depth := size.x if across else size.y
	# In diesem System zeigt x quer zum First.
	kit.place(Transform3D(Basis(Vector3.UP, 0.0 if across else PI / 2.0), at))
	kit.side_profile(gable, [Vector2(-depth / 2.0, -0.05), Vector2(depth / 2.0, -0.05), Vector2(0.0, rise - 0.05)], length, 0.0, 0.02)
	var slope := Vector2(depth / 2.0, rise)
	var lean := atan2(rise, depth / 2.0)
	for side: float in [-1.0, 1.0]:
		var middle := Vector3(side * (depth / 4.0 + eaves * 0.5 * cos(lean)), rise / 2.0 - eaves * 0.5 * sin(lean) + 0.12, 0.0)
		kit.box(&"roof", Vector3(slope.length() + eaves, 0.16, length + 0.8), middle, Vector3(0.0, 0.0, -side * lean), 0.03)
		# Dachrinne
		kit.tube(&"metal", 0.07, length + 0.8, Vector3(side * (depth / 2.0 + eaves * cos(lean) + 0.03), -eaves * sin(lean) + 0.08, 0.0), Vector3.BACK, -1.0, 6)
		for end: float in [-1.0, 1.0]:
			kit.box(&"trim", Vector3(slope.length() + eaves, 0.22, 0.06), middle + Vector3(0.0, -0.02, end * (length / 2.0 + 0.42)), Vector3(0.0, 0.0, -side * lean), 0.01)
	kit.tube(&"roof", 0.13, length + 0.8, Vector3(0.0, rise + 0.16, 0.0), Vector3.BACK, -1.0, 8)
	kit.place()


static func _chimney(kit: MeshKit, at: Vector3, height := 1.7) -> void:
	kit.box(&"bricks", Vector3(0.7, height, 0.55), at + Vector3.UP * height / 2.0, Vector3.ZERO, 0.03)
	kit.box(&"concrete", Vector3(0.86, 0.12, 0.7), at + Vector3.UP * height, Vector3.ZERO, 0.02)
	kit.tube(&"dark", 0.14, 0.3, at + Vector3.UP * (height + 0.18), Vector3.UP, -1.0, 8)


## Fenster in einer Wand, die nach `turn` zeigt (0: Straße). `at` ist seine Mitte auf der Wand.
static func _window(kit: MeshKit, at: Vector3, turn: float, size := Vector2(1.05, 1.35), shutters := true) -> void:
	kit.place(Transform3D(Basis(Vector3.UP, turn), at))
	kit.box(&"trim", Vector3(size.x + 0.2, size.y + 0.2, 0.1), Vector3.ZERO, Vector3.ZERO, 0.01)
	kit.box(&"glass", Vector3(size.x, size.y, 0.05), Vector3(0.0, 0.0, 0.05), Vector3.ZERO, 0.005)
	kit.box(&"trim", Vector3(0.06, size.y, 0.03), Vector3(0.0, 0.0, 0.08), Vector3.ZERO, 0.005)
	kit.box(&"trim", Vector3(size.x, 0.05, 0.03), Vector3(0.0, size.y * 0.18, 0.08), Vector3.ZERO, 0.005)
	if shutters:
		for side: float in [-1.0, 1.0]:
			kit.box(&"shutter", Vector3(size.x * 0.46, size.y + 0.1, 0.06), Vector3(side * (size.x * 0.75 + 0.1), 0.0, 0.05), Vector3.ZERO, 0.01)
	kit.place()


## Reihe gleicher Fenster über eine Hauswand. `size` sind die Mauern, `skip` lässt eines aus.
static func _row(kit: MeshKit, size: Vector3, turn: float, count: int, height: float, shutters := true, skip := -1, at := Vector3.ZERO) -> void:
	var out := Vector3.BACK.rotated(Vector3.UP, turn)
	var along := Vector3.RIGHT.rotated(Vector3.UP, turn)
	var width := absf(along.x) * size.x + absf(along.z) * size.z
	var deep := absf(out.x) * size.x + absf(out.z) * size.z
	for i in count:
		if i != skip:
			_window(kit, at + out * (deep / 2.0 + 0.02) + along * width * ((i + 0.5) / count - 0.5) + Vector3.UP * height, turn, Vector2(1.05, 1.35), shutters)


## Haustür mit Stufen und Vordach
static func _door(kit: MeshKit, at: Vector3, canopy := true) -> void:
	kit.box(&"trim", Vector3(1.3, 2.3, 0.1), at + Vector3.UP * 1.45, Vector3.ZERO, 0.01)
	kit.box(&"door", Vector3(1.05, 2.1, 0.12), at + Vector3(0.0, 1.38, 0.03), Vector3.ZERO, 0.01)
	kit.box(&"glass", Vector3(0.5, 0.5, 0.05), at + Vector3(0.0, 1.95, 0.09), Vector3.ZERO, 0.005)
	for i in 2:
		kit.box(&"concrete", Vector3(1.7, 0.2, 0.9 - i * 0.4), at + Vector3(0.0, 0.1 + i * 0.18, 0.45 - i * 0.2), Vector3.ZERO, 0.02)
	if canopy:
		kit.box(&"roof", Vector3(2.0, 0.1, 1.1), at + Vector3(0.0, 2.85, 0.5), Vector3(0.28, 0.0, 0.0), 0.02)
		for side: float in [-1.0, 1.0]:
			kit.pipe(&"trim", 0.04, [at + Vector3(side * 0.85, 2.3, 0.0), at + Vector3(side * 0.85, 2.72, 0.85)], 5)


static func _dish(kit: MeshKit, at: Vector3, turn := 0.4) -> void:
	kit.place(Transform3D(Basis(Vector3.UP, turn), at))
	kit.pipe(&"metal", 0.03, [Vector3.ZERO, Vector3(0.0, 0.5, 0.0)], 5)
	kit.tube(&"porcelain", 0.42, 0.06, Vector3(0.0, 0.62, 0.05), Vector3(0.0, 0.5, 1.0), 0.3, 12)
	kit.pipe(&"metal", 0.015, [Vector3(0.0, 0.5, 0.1), Vector3(0.0, 0.8, 0.5)], 4)
	kit.place()


# Mitteleuropa

static func _cottage(kit: MeshKit, model: Dictionary, low: bool) -> void:
	var size := Vector3(9.2, 3.1 if low else 5.4, 7.6)
	_walls(kit, size)
	_roof(kit, Vector2(size.x, size.z), Vector3.UP * size.y, 3.3)
	for story in 1 if low else 2:
		var height := 1.75 + story * 2.7
		_row(kit, size, 0.0, 4, height, true, 1 if story == 0 else -1)
		_row(kit, size, PI, 4, height)
		_row(kit, size, PI / 2.0, 2, height)
	for side: float in [-1.0, 1.0]:
		_window(kit, Vector3(side * (size.x / 2.0 + 0.02), size.y + 1.0, 0.0), side * PI / 2.0, Vector2(0.9, 1.1), false)
	_door(kit, Vector3(-size.x / 8.0, 0.0, size.z / 2.0))
	_chimney(kit, Vector3(2.4, size.y + 2.3, -0.9), 2.0)
	# Garage an der Seite
	kit.box(&"wall", Vector3(1.9, 2.5, 5.0), Vector3(-size.x / 2.0 - 0.9, 1.25, -0.6), Vector3.ZERO, 0.03)
	kit.box(&"concrete", Vector3(2.1, 0.16, 5.3), Vector3(-size.x / 2.0 - 0.9, 2.56, -0.6), Vector3.ZERO, 0.02)
	kit.box(&"shutter", Vector3(1.6, 2.0, 0.08), Vector3(-size.x / 2.0 - 0.9, 1.05, 1.93), Vector3.ZERO, 0.01)
	_dish(kit, Vector3(-3.4, size.y + 1.6, 2.0))
	model.size = Vector2(11.2, 7.8)
	model.height = size.y + 3.6


static func _gabled(kit: MeshKit, model: Dictionary) -> void:
	var size := Vector3(7.4, 5.2, 9.2)
	_walls(kit, size)
	_roof(kit, Vector2(size.x, size.z), Vector3.UP * size.y, 4.0, true)
	for story in 2:
		var height := 1.75 + story * 2.6
		_row(kit, size, 0.0, 3, height, true, 1 if story == 0 else -1)
		_row(kit, size, PI, 3, height)
		for side: float in [-1.0, 1.0]:
			_row(kit, size, side * PI / 2.0, 3, height)
	for side: float in [-1.0, 1.0]:
		_window(kit, Vector3(0.0, size.y + 1.2, side * (size.z / 2.0 + 0.02)), 0.0 if side > 0.0 else PI, Vector2(1.0, 1.2), false)
	_door(kit, Vector3(0.0, 0.0, size.z / 2.0))
	_chimney(kit, Vector3(-0.9, size.y + 2.8, -2.2), 2.1)
	# Holzstapel an der Hauswand
	for i in 14:
		kit.tube(&"wood", 0.16, 0.9, Vector3(size.x / 2.0 + 0.55, 0.18 + (i % 3) * 0.31, -2.6 + floorf(i / 3.0) * 0.34), Vector3.RIGHT, -1.0, 7)
	model.size = Vector2(8.6, 9.6)
	model.height = size.y + 4.3


static func _villa(kit: MeshKit, model: Dictionary) -> void:
	var size := Vector3(10.0, 5.6, 8.2)
	_walls(kit, size)
	# Walmdach
	var top := size.y
	kit.loft(&"roof", [
		[PackedVector2Array([Vector2(5.5, 0.0), Vector2(5.5, 4.6), Vector2(-5.5, 4.6), Vector2(-5.5, 0.0)]), top],
		[PackedVector2Array([Vector2(5.5, 0.0), Vector2(5.5, 4.6), Vector2(-5.5, 4.6), Vector2(-5.5, 0.0)]), top + 0.18],
		[PackedVector2Array([Vector2(2.2, 0.0), Vector2(2.2, 0.25), Vector2(-2.2, 0.25), Vector2(-2.2, 0.0)]), top + 3.2],
	])
	for story in 2:
		var height := 1.8 + story * 2.75
		_row(kit, size, 0.0, 4, height, false, 2 if story == 0 else -1)
		_row(kit, size, PI, 4, height, false)
		for side: float in [-1.0, 1.0]:
			_row(kit, size, side * PI / 2.0, 3, height, false)
	_door(kit, Vector3(size.x / 8.0, 0.0, size.z / 2.0), false)
	# Balkon über dem Eingang
	var balcony := Vector3(size.x / 8.0, 3.15, size.z / 2.0 + 0.75)
	kit.box(&"concrete", Vector3(3.4, 0.18, 1.6), balcony, Vector3.ZERO, 0.02)
	for x: float in [-1.55, 1.55]:
		kit.tube(&"stone", 0.13, 3.0, balcony + Vector3(x, -1.55, 0.6), Vector3.UP, -1.0, 10)
	for i in 12:
		kit.box(&"trim", Vector3(0.05, 0.85, 0.05), balcony + Vector3((i - 5.5) * 0.29, 0.5, 0.74), Vector3.ZERO, 0.005)
	kit.box(&"trim", Vector3(3.4, 0.07, 0.09), balcony + Vector3(0.0, 0.95, 0.74), Vector3.ZERO, 0.01)
	# Gaube
	kit.box(&"wall", Vector3(1.7, 1.3, 2.0), Vector3(-1.6, top + 1.25, 2.6), Vector3.ZERO, 0.02)
	kit.box(&"roof", Vector3(2.1, 0.12, 2.5), Vector3(-1.6, top + 1.95, 2.6), Vector3(0.12, 0.0, 0.0), 0.02)
	_window(kit, Vector3(-1.6, top + 1.25, 3.62), 0.0, Vector2(1.0, 0.85), false)
	_chimney(kit, Vector3(3.0, top + 1.2, -1.2), 2.4)
	model.size = Vector2(10.8, 9.0)
	model.height = size.y + 3.6


static func _flats(kit: MeshKit, model: Dictionary) -> void:
	var size := Vector3(10.8, 8.6, 9.0)
	_walls(kit, size)
	_roof(kit, Vector2(size.x, size.z), Vector3.UP * size.y, 2.4, false, 0.3)
	for story in 3:
		var height := 1.8 + story * 2.75
		_row(kit, size, 0.0, 5, height, false, 2)
		_row(kit, size, PI, 5, height, false)
		for side: float in [-1.0, 1.0]:
			_row(kit, size, side * PI / 2.0, 2, height, false)
		if story:
			for x: float in [-3.3, 3.3]:
				kit.box(&"concrete", Vector3(2.9, 0.16, 1.2), Vector3(x, height - 1.05, size.z / 2.0 + 0.6), Vector3.ZERO, 0.02)
				kit.box(&"shutter", Vector3(2.9, 0.85, 0.06), Vector3(x, height - 0.55, size.z / 2.0 + 1.17), Vector3.ZERO, 0.01)
				kit.box([&"red", &"cloth", &"team"][(story + int(x > 0.0)) % 2], Vector3(0.9, 0.6, 0.02), Vector3(x + 0.7, height - 0.5, size.z / 2.0 + 1.24), Vector3.ZERO, 0.003)
	# Treppenhaus
	kit.box(&"glass", Vector3(1.3, 6.6, 0.08), Vector3(0.0, 5.0, size.z / 2.0 + 0.02), Vector3.ZERO, 0.01)
	_door(kit, Vector3(0.0, 0.0, size.z / 2.0))
	_chimney(kit, Vector3(-2.6, size.y + 1.4, -0.7), 1.7)
	_chimney(kit, Vector3(2.6, size.y + 1.4, -0.7), 1.7)
	for i in 3:
		_dish(kit, Vector3(-4.6 + i * 3.6, size.y + 0.75, 3.2), 0.3 + i * 0.2)
	model.size = Vector2(11.2, 9.4)
	model.height = size.y + 2.8


# Steppe

static func _khata(kit: MeshKit, model: Dictionary, veranda: bool) -> void:
	var size := Vector3(9.6, 3.0, 6.4)
	_walls(kit, size, Vector3(0.0, 0.0, -0.6))
	_roof(kit, Vector2(size.x, size.z), Vector3(0.0, size.y, -0.6), 2.7)
	var back := Vector3(0.0, 0.0, -0.6)
	_row(kit, size, 0.0, 4, 1.75, true, 2, back)
	_row(kit, size, PI, 3, 1.75, true, -1, back)
	_row(kit, size, PI / 2.0, 2, 1.75, true, -1, back)
	_door(kit, Vector3(size.x / 8.0, 0.0, size.z / 2.0 - 0.6), not veranda)
	_chimney(kit, Vector3(-1.8, size.y + 1.8, -1.2), 1.8)
	if veranda:
		var front := size.z / 2.0 - 0.6
		kit.box(&"wood", Vector3(size.x * 0.7, 0.2, 2.2), Vector3(0.0, 0.3, front + 1.1), Vector3.ZERO, 0.02)
		kit.box(&"roof", Vector3(size.x * 0.74, 0.1, 2.7), Vector3(0.0, 2.75, front + 1.2), Vector3(0.2, 0.0, 0.0), 0.02)
		for i in 5:
			kit.box(&"trim", Vector3(0.12, 2.3, 0.12), Vector3((i / 4.0 - 0.5) * size.x * 0.68, 1.45, front + 2.1), Vector3.ZERO, 0.01)
			if i < 4 and i != 2:
				kit.box(&"trim", Vector3(size.x * 0.17, 0.08, 0.06), Vector3(((i + 0.5) / 4.0 - 0.5) * size.x * 0.68, 1.15, front + 2.1), Vector3.ZERO, 0.01)
				for j in 5:
					kit.box(&"trim", Vector3(0.05, 0.8, 0.04), Vector3(((i + (j + 0.5) / 5.0) / 4.0 - 0.5) * size.x * 0.68, 0.75, front + 2.1), Vector3.ZERO, 0.005)
	else:
		# Ziehbrunnen im Hof
		var well := Vector3(3.4, 0.0, 4.4)
		kit.tube(&"stone", 0.7, 0.9, well + Vector3.UP * 0.45, Vector3.UP, -1.0, 12)
		kit.tube(&"dark", 0.55, 0.05, well + Vector3.UP * 0.9, Vector3.UP, -1.0, 12)
		for side: float in [-1.0, 1.0]:
			kit.box(&"wood", Vector3(0.12, 1.9, 0.12), well + Vector3(side * 0.72, 0.95, 0.0), Vector3.ZERO, 0.01)
			kit.box(&"roof", Vector3(2.0, 0.07, 0.95), well + Vector3(0.0, 2.05, side * 0.38), Vector3(side * 0.6, 0.0, 0.0), 0.01)
		kit.tube(&"wood", 0.1, 1.5, well + Vector3.UP * 1.4, Vector3.RIGHT, -1.0, 8)
	# Bretterzaun zur Straße
	for i in 26:
		if i not in [16, 17, 18]:
			kit.box(&"trim", Vector3(0.24, 1.1, 0.05), Vector3((i - 12.5) * 0.42, 0.55, 5.6), Vector3.ZERO, 0.01)
	kit.box(&"wood", Vector3(6.6, 0.08, 0.05), Vector3(-2.1, 0.8, 5.54), Vector3.ZERO, 0.005)
	kit.box(&"wood", Vector3(2.8, 0.08, 0.05), Vector3(4.0, 0.8, 5.54), Vector3.ZERO, 0.005)
	model.size = Vector2(10.2, 9.2 if veranda else 7.6)
	model.height = size.y + 3.0


# Wüste

## Flachdach mit Brüstung
static func _terrace(kit: MeshKit, size: Vector3, at := Vector3.ZERO) -> void:
	_walls(kit, size, at)
	kit.box(&"roof", Vector3(size.x - 0.4, 0.1, size.z - 0.4), at + Vector3.UP * (size.y + 0.03), Vector3.ZERO, 0.01)
	for side: float in [-1.0, 1.0]:
		kit.box(&"wall", Vector3(size.x, 0.8, 0.26), at + Vector3(0.0, size.y + 0.35, side * (size.z / 2.0 - 0.13)), Vector3.ZERO, 0.05)
		kit.box(&"wall", Vector3(0.26, 0.8, size.z), at + Vector3(side * (size.x / 2.0 - 0.13), size.y + 0.35, 0.0), Vector3.ZERO, 0.05)
	# Balkenköpfe
	for i in int(size.x / 1.1):
		kit.tube(&"wood", 0.1, 0.5, at + Vector3((i + 0.5) * 1.1 - size.x / 2.0, size.y - 0.35, size.z / 2.0 + 0.15), Vector3.BACK, -1.0, 6)


static func _water_tank(kit: MeshKit, at: Vector3) -> void:
	for x: float in [-0.5, 0.5]:
		kit.box(&"metal", Vector3(0.1, 0.5, 1.0), at + Vector3(x, 0.25, 0.0), Vector3.ZERO, 0.01)
	kit.tube(&"porcelain", 0.62, 1.2, at + Vector3.UP * 1.1, Vector3.UP, -1.0, 14)
	kit.tube(&"porcelain", 0.6, 0.25, at + Vector3.UP * 1.82, Vector3.UP, 0.2, 14)


## Wäscheleine auf dem Dach
static func _laundry(kit: MeshKit, from: Vector3, to: Vector3) -> void:
	for at: Vector3 in [from, to]:
		kit.box(&"wood", Vector3(0.08, 1.8, 0.08), at + Vector3.UP * 0.9, Vector3.ZERO, 0.01)
	kit.pipe(&"trim", 0.015, [from + Vector3.UP * 1.7, to + Vector3.UP * 1.7], 4)
	var way := (to - from) / 6.0
	for i in 5:
		var at := from + way * (i + 1.0) + Vector3.UP * (1.3 - (i % 2) * 0.12)
		kit.box([&"red", &"porcelain", &"shutter", &"cloth", &"porcelain"][i], Vector3(0.02, 0.75 + (i % 2) * 0.24, 0.62) if absf(way.z) > absf(way.x) else Vector3(0.62, 0.75 + (i % 2) * 0.24, 0.02), at, Vector3.ZERO, 0.003)


static func _adobe(kit: MeshKit, model: Dictionary) -> void:
	var size := Vector3(9.4, 3.5, 8.0)
	_terrace(kit, size)
	_terrace(kit, Vector3(4.2, 2.8, 4.0), Vector3(-2.4, size.y, -1.8))
	_row(kit, size, 0.0, 4, 1.95, true, 2)
	_row(kit, size, PI, 3, 1.95, false)
	for side: float in [-1.0, 1.0]:
		_row(kit, size, side * PI / 2.0, 2, 1.95, false)
	_window(kit, Vector3(-2.4, size.y + 1.5, 0.22), 0.0, Vector2(0.9, 1.1))
	_door(kit, Vector3(size.x / 8.0, 0.0, size.z / 2.0), false)
	# Markise aus Stoff
	kit.box(&"cloth", Vector3(3.6, 0.05, 1.8), Vector3(size.x / 8.0, 2.95, size.z / 2.0 + 0.85), Vector3(0.22, 0.0, 0.0), 0.01)
	for x: float in [-1.7, 1.7]:
		kit.tube(&"wood", 0.06, 2.7, Vector3(size.x / 8.0 + x, 1.35, size.z / 2.0 + 1.65), Vector3.UP, -1.0, 6)
	_water_tank(kit, Vector3(3.4, size.y, -2.8))
	_laundry(kit, Vector3(0.6, size.y, 1.0), Vector3(4.0, size.y, 1.0))
	_dish(kit, Vector3(-4.0, size.y + 0.7, 3.5))
	StructureFactory.air_unit(kit, Vector3(1.4, size.y + 0.1, -2.6), Vector3(1.0, 0.7, 0.8))
	model.size = Vector2(9.8, 9.6)
	model.height = size.y + 4.0


static func _tower(kit: MeshKit, model: Dictionary) -> void:
	var size := Vector3(7.4, 7.0, 7.4)
	_terrace(kit, size)
	_terrace(kit, Vector3(3.0, 2.4, 3.0), Vector3(-1.9, size.y, -1.9))
	for story in 2:
		_row(kit, size, 0.0, 3, 1.95 + story * 3.1, story == 1, 1 if story == 0 else -1)
		for turn: float in [PI / 2.0, -PI / 2.0, PI]:
			_row(kit, size, turn, 2, 1.95 + story * 3.1, false)
	_door(kit, Vector3(0.0, 0.0, size.z / 2.0), false)
	# Außentreppe
	for i in 11:
		kit.box(&"wall", Vector3(1.1, 0.34 * (i + 1), 0.5), Vector3(size.x / 2.0 + 0.55, 0.17 * (i + 1), 2.6 - i * 0.5), Vector3.ZERO, 0.02)
	_water_tank(kit, Vector3(2.2, size.y, -2.2))
	_dish(kit, Vector3(2.8, size.y + 0.7, 2.9))
	_laundry(kit, Vector3(-3.0, size.y, 1.6), Vector3(1.4, size.y, 1.6))
	model.size = Vector2(8.6, 8.0)
	model.height = size.y + 3.4


static func _courtyard(kit: MeshKit, model: Dictionary) -> void:
	var wing := Vector3(10.6, 3.3, 4.2)
	_terrace(kit, wing, Vector3(0.0, 0.0, -3.0))
	_terrace(kit, Vector3(3.6, 3.0, 5.6), Vector3(-3.5, 0.0, 1.9))
	_row(kit, wing, 0.0, 5, 1.9, true, 2, Vector3(1.6, 0.0, -3.0))
	_row(kit, Vector3(3.6, 3.0, 5.6), 0.0, 1, 1.8, true, -1, Vector3(-3.5, 0.0, 1.9))
	_door(kit, Vector3(1.6, 0.0, -0.9), false)
	# Hofmauer mit Tor
	kit.box(&"wall", Vector3(0.3, 2.0, 5.6), Vector3(5.1, 1.0, 1.9), Vector3.ZERO, 0.06)
	for x: float in [-0.7, 4.1]:
		kit.box(&"wall", Vector3(2.0, 2.0, 0.3), Vector3(x, 1.0, 4.6), Vector3.ZERO, 0.06)
	kit.box(&"shutter", Vector3(2.6, 1.8, 0.1), Vector3(1.7, 0.95, 4.5), Vector3.ZERO, 0.02)
	_water_tank(kit, Vector3(4.2, wing.y, -3.6))
	_dish(kit, Vector3(-4.6, 3.7, 4.2))
	_laundry(kit, Vector3(-3.4, wing.y, -4.2), Vector3(1.0, wing.y, -4.2))
	model.size = Vector2(10.8, 10.0)
	model.height = 5.0


# Norden

static func _corner_boards(kit: MeshKit, size: Vector3, at := Vector3.ZERO) -> void:
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			kit.box(&"trim", Vector3(0.24, size.y, 0.24), at + Vector3(x * (size.x / 2.0 - 0.06), size.y / 2.0, z * (size.z / 2.0 - 0.06)), Vector3.ZERO, 0.01)


static func _cabin(kit: MeshKit, model: Dictionary) -> void:
	var size := Vector3(8.6, 3.4, 7.0)
	_walls(kit, size)
	_corner_boards(kit, size)
	_roof(kit, Vector2(size.x, size.z), Vector3.UP * size.y, 4.0, false, 0.6)
	_row(kit, size, 0.0, 4, 1.9, false, 1)
	_row(kit, size, PI, 3, 1.9, false)
	for side: float in [-1.0, 1.0]:
		_row(kit, size, side * PI / 2.0, 2, 1.9, false)
		_window(kit, Vector3(side * (size.x / 2.0 + 0.02), size.y + 1.3, 0.0), side * PI / 2.0, Vector2(1.0, 1.2), false)
	_door(kit, Vector3(-size.x / 8.0, 0.0, size.z / 2.0))
	_chimney(kit, Vector3(1.6, size.y + 2.9, -0.8), 2.2)
	# Vorbau aus Holz mit Geländer
	kit.box(&"wood", Vector3(4.4, 0.16, 1.8), Vector3(1.9, 0.36, size.z / 2.0 + 0.9), Vector3.ZERO, 0.02)
	for i in 8:
		kit.box(&"trim", Vector3(0.07, 0.8, 0.07), Vector3(-0.2 + i * 0.6, 0.85, size.z / 2.0 + 1.75), Vector3.ZERO, 0.005)
	kit.box(&"trim", Vector3(4.4, 0.08, 0.1), Vector3(1.9, 1.27, size.z / 2.0 + 1.75), Vector3.ZERO, 0.01)
	# Schlitten an der Wand
	kit.box(&"wood", Vector3(0.1, 1.4, 0.5), Vector3(-size.x / 2.0 - 0.12, 0.8, 1.9), Vector3(0.0, 0.0, 0.12), 0.01)
	model.size = Vector2(9.2, 8.6)
	model.height = size.y + 4.4


static func _shed(kit: MeshKit, model: Dictionary) -> void:
	var size := Vector3(6.2, 3.2, 9.0)
	_walls(kit, size)
	_corner_boards(kit, size)
	_roof(kit, Vector2(size.x, size.z), Vector3.UP * size.y, 3.0, true, 0.5)
	for side: float in [-1.0, 1.0]:
		kit.box(&"trim", Vector3(1.75, 2.8, 0.08), Vector3(side * 0.9, 1.5, size.z / 2.0 + 0.02), Vector3.ZERO, 0.01)
		kit.box(&"door", Vector3(1.55, 2.6, 0.1), Vector3(side * 0.9, 1.45, size.z / 2.0 + 0.05), Vector3.ZERO, 0.01)
		kit.box(&"trim", Vector3(1.9, 0.14, 0.04), Vector3(side * 0.9, 1.45, size.z / 2.0 + 0.11), Vector3(0.0, 0.0, side * 1.0), 0.005)
		_row(kit, size, side * PI / 2.0, 2, 1.9, false)
	# Trockengestell für Fisch
	for z: float in [-3.0, 0.0, 3.0]:
		for lean: float in [-1.0, 1.0]:
			kit.pipe(&"wood", 0.06, [Vector3(4.6 + lean * 0.7, 0.0, z), Vector3(4.6 - lean * 0.1, 2.5, z)], 5)
	kit.pipe(&"wood", 0.05, [Vector3(4.6, 2.35, -3.4), Vector3(4.6, 2.35, 3.4)], 5)
	for i in 16:
		kit.box(&"cloth", Vector3(0.05, 0.6, 0.16), Vector3(4.6, 2.0, -3.1 + i * 0.41), Vector3(0.0, i * 0.7, 0.0), 0.01)
	model.size = Vector2(7.0, 9.4)
	model.height = size.y + 3.4


# Wahrzeichen

## Rathaus mit Uhrturm. Die Zeiger setzt `Houses` ein.
static func _town_hall(kit: MeshKit, model: Dictionary, area: Vector2) -> void:
	var size := Vector3(area.x - 3.4, 8.2, area.y - 5.0)
	var back := Vector3(0.0, 0.0, -1.2)
	kit.box(&"stone", size, back + Vector3.UP * size.y / 2.0, Vector3.ZERO, 0.04)
	for y: float in [0.6, 4.4, size.y - 0.1]:
		kit.box(&"concrete", Vector3(size.x + 0.3, 0.3, size.z + 0.3), back + Vector3.UP * y, Vector3.ZERO, 0.04)
	_roof(kit, Vector2(size.x, size.z), back + Vector3.UP * size.y, 3.6, false, 0.35, &"stone")
	for story in 2:
		_row(kit, size, 0.0, 9, 2.6 + story * 3.7, false, 4, back)
		_row(kit, size, PI, 9, 2.6 + story * 3.7, false, -1, back)
		for side: float in [-1.0, 1.0]:
			_row(kit, size, side * PI / 2.0, 3, 2.6 + story * 3.7, false, -1, back)
	# Turm
	var front := back.z + size.z / 2.0
	var tower := Vector3(4.6, 15.5, 4.2)
	var foot := Vector3(0.0, 0.0, front - 0.8)
	kit.box(&"stone", tower, foot + Vector3.UP * tower.y / 2.0, Vector3.ZERO, 0.05)
	for y: float in [8.6, tower.y]:
		kit.box(&"concrete", Vector3(tower.x + 0.5, 0.36, tower.z + 0.5), foot + Vector3.UP * y, Vector3.ZERO, 0.05)
	kit.tube(&"copper", 3.5, 5.4, foot + Vector3.UP * (tower.y + 2.8), Vector3.UP, 0.12, 4)
	kit.tube(&"copper", 0.06, 1.8, foot + Vector3.UP * (tower.y + 6.2), Vector3.UP, 0.03, 6)
	kit.ball(&"copper", Vector3.ONE * 0.26, foot + Vector3.UP * (tower.y + 5.7), 10)
	var clock := foot + Vector3(0.0, 13.0, tower.z / 2.0 + 0.06)
	kit.tube(&"concrete", 1.62, 0.16, clock, Vector3.BACK, -1.0, 28)
	kit.tube(&"porcelain", 1.42, 0.2, clock, Vector3.BACK, -1.0, 28)
	for i in 12:
		var turn := i * TAU / 12.0
		kit.box(&"dark", Vector3(0.1, 0.32 if i % 3 == 0 else 0.18, 0.03), clock + Vector3(sin(turn) * 1.18, cos(turn) * 1.18, 0.11), Vector3(0.0, 0.0, -turn), 0.004)
	# Schallfenster
	for y in 4:
		kit.box(&"dark", Vector3(1.7, 0.16, 0.08), foot + Vector3(0.0, 9.6 + y * 0.42, tower.z / 2.0 + 0.02), Vector3(0.5, 0.0, 0.0), 0.01)
	# Portal mit Säulen und Freitreppe
	for x: float in [-1.8, 1.8]:
		kit.tube(&"stone", 0.3, 4.0, Vector3(x, 2.3, front + 2.5), Vector3.UP, 0.25, 12)
	kit.box(&"concrete", Vector3(5.2, 0.5, 2.6), Vector3(0.0, 4.5, front + 2.0), Vector3.ZERO, 0.04)
	kit.box(&"door", Vector3(2.2, 3.2, 0.14), Vector3(0.0, 2.0, front + 1.32), Vector3.ZERO, 0.02)
	for i in 3:
		kit.box(&"stone", Vector3(6.4 - i * 0.6, 0.2, 2.8 - i * 0.7), Vector3(0.0, 0.2 + i * 0.18, front + 2.6 - i * 0.35), Vector3.ZERO, 0.02)
	# Banner zwischen den Fenstern
	for i: int in [1, 2, 6, 7]:
		kit.box(&"red" if i % 2 else &"cloth", Vector3(0.8, 3.2, 0.05), Vector3((i + (1.0 if i < 4 else 0.0)) / 9.0 - 0.5, 0.0, 0.0) * size.x + Vector3(0.0, 6.2, front + 0.16), Vector3.ZERO, 0.01)
	model.size = Vector2(area.x - 2.4, area.y - 3.0)
	model.height = 21.0
	model.clock = clock + Vector3.BACK * 0.14


## Bahnhof aus Backstein. Der Bahnsteig liegt hinten.
static func _station(kit: MeshKit, model: Dictionary, area: Vector2) -> void:
	var hall := Vector3(13.0, 7.4, 7.6)
	var wing := Vector3((area.x - hall.x) / 2.0 - 1.2, 4.4, 6.2)
	# Der Bahnsteig liegt höher als der Vorplatz.
	kit.box(&"slab", Vector3(area.x - 0.2, 1.4, 5.0), Vector3(0.0, -0.35, -area.y / 2.0 + 2.6), Vector3.ZERO, 0.05)
	kit.box(&"bricks", hall, Vector3(0.0, hall.y / 2.0, 0.6), Vector3.ZERO, 0.04)
	_roof(kit, Vector2(hall.x, hall.z), Vector3(0.0, hall.y, 0.6), 3.4, true, 0.45, &"bricks")
	for side: float in [-1.0, 1.0]:
		var at := Vector3(side * (hall.x + wing.x) / 2.0, 0.0, 0.6)
		kit.box(&"bricks", wing, at + Vector3.UP * wing.y / 2.0, Vector3.ZERO, 0.04)
		_roof(kit, Vector2(wing.x, wing.z), at + Vector3.UP * wing.y, 2.0, false, 0.45, &"bricks")
		_row(kit, wing, 0.0, 6, 2.2, false, -1, at)
		_row(kit, wing, PI, 6, 2.2, false, -1, at)
	var front := 0.6 + hall.z / 2.0
	# Hohes Bogenfenster aus drei Streben, darüber die Uhr
	for x: float in [-1.0, 0.0, 1.0]:
		kit.box(&"concrete", Vector3(2.7, 4.6 if x == 0.0 else 3.8, 0.12), Vector3(x * 3.6, 2.7 if x == 0.0 else 2.3, front), Vector3.ZERO, 0.02)
		kit.box(&"glass", Vector3(2.3, 4.2 if x == 0.0 else 3.4, 0.08), Vector3(x * 3.6, 2.6 if x == 0.0 else 2.2, front + 0.06), Vector3.ZERO, 0.01)
	var clock := Vector3(0.0, hall.y + 0.7, front + 0.08)
	kit.tube(&"concrete", 1.02, 0.14, clock, Vector3.BACK, -1.0, 24)
	kit.tube(&"porcelain", 0.88, 0.18, clock, Vector3.BACK, -1.0, 24)
	for i in 12:
		var turn := i * TAU / 12.0
		kit.box(&"dark", Vector3(0.07, 0.2, 0.03), clock + Vector3(sin(turn) * 0.72, cos(turn) * 0.72, 0.1), Vector3(0.0, 0.0, -turn), 0.004)
	# Bahnsteigdach
	var rear := 0.6 - hall.z / 2.0
	kit.box(&"roof", Vector3(area.x - 1.0, 0.14, 3.4), Vector3(0.0, 3.7, rear - 1.6), Vector3(-0.08, 0.0, 0.0), 0.02)
	for i in 8:
		var x := (i / 7.0 - 0.5) * (area.x - 3.0)
		kit.tube(&"shutter", 0.11, 3.4, Vector3(x, 1.9, rear - 2.5), Vector3.UP, -1.0, 8)
		if i % 2:
			kit.box(&"wood", Vector3(1.8, 0.1, 0.5), Vector3(x, 0.85, rear - 0.9), Vector3.ZERO, 0.02)
			for leg: float in [-0.7, 0.7]:
				kit.box(&"metal", Vector3(0.08, 0.5, 0.4), Vector3(x + leg, 0.6, rear - 0.9), Vector3.ZERO, 0.01)
	kit.box(&"stripe", Vector3(area.x - 0.4, 0.03, 0.22), Vector3(0.0, 0.37, -area.y / 2.0 + 0.6), Vector3.ZERO, 0.005)
	model.size = Vector2(area.x - 2.0, 9.0)
	model.height = hall.y + 3.6
	model.clock = clock + Vector3.BACK * 0.13
	model.hand = 0.62


## Tankstelle mit Dach über den Zapfsäulen, Laden und Preistafel. Die Preise setzt `Houses` ein.
static func _petrol_station(kit: MeshKit, model: Dictionary, area: Vector2) -> void:
	var shop := Vector3(area.x * 0.62, 3.7, 6.0)
	var back := -area.y / 2.0 + 3.8
	kit.box(&"panel", shop, Vector3(-area.x * 0.12, shop.y / 2.0, back), Vector3.ZERO, 0.04)
	StructureFactory.flat_roof(kit, Vector3(-area.x * 0.12, shop.y, back), Vector2(shop.x, shop.z))
	kit.box(&"glass", Vector3(shop.x * 0.86, 2.2, 0.08), Vector3(-area.x * 0.12, 1.5, back + 3.02), Vector3.ZERO, 0.01)
	for i in 7:
		kit.box(&"trim", Vector3(0.1, 2.3, 0.12), Vector3(-area.x * 0.12 + (i / 6.0 - 0.5) * shop.x * 0.86, 1.5, back + 3.05), Vector3.ZERO, 0.01)
	kit.box(&"stripe", Vector3(shop.x + 0.06, 0.5, shop.z + 0.08), Vector3(-area.x * 0.12, 3.15, back), Vector3.ZERO, 0.01)
	kit.box(&"dark", Vector3(1.0, 2.1, 0.06), Vector3(-area.x * 0.3, 1.1, back - 3.02), Vector3.ZERO, 0.01)
	StructureFactory.air_unit(kit, Vector3(-area.x * 0.28, shop.y + 0.15, back))
	# Dach über den Zapfsäulen
	var middle := Vector3(-area.x * 0.06, 0.0, area.y * 0.17)
	var cover := Vector3(area.x * 0.66, 0.8, 8.4)
	kit.box(&"panel", cover, middle + Vector3.UP * 5.2, Vector3.ZERO, 0.05)
	kit.box(&"stripe", Vector3(cover.x + 0.1, 0.4, cover.z + 0.1), middle + Vector3.UP * 5.2, Vector3.ZERO, 0.03)
	kit.box(&"lamp", Vector3(cover.x * 0.8, 0.05, 0.5), middle + Vector3.UP * 4.78, Vector3.ZERO, 0.01)
	var pumps := PackedVector3Array()
	for x: float in [-0.27, 0.27]:
		var isle := middle + Vector3(x * cover.x, 0.0, 0.0)
		kit.box(&"concrete", Vector3(1.4, 0.22, 6.4), isle + Vector3.UP * 0.2, Vector3.ZERO, 0.05)
		for z: float in [-1.0, 1.0]:
			kit.tube(&"steel", 0.18, 4.8, isle + Vector3(0.0, 2.4, z * 2.9), Vector3.UP, -1.0, 10)
			var pump := isle + Vector3(0.0, 0.3, z * 1.4)
			pumps.append(pump)
			kit.box(&"red", Vector3(0.62, 1.7, 1.0), pump + Vector3.UP * 0.85, Vector3.ZERO, 0.04)
			for side: float in [-1.0, 1.0]:
				kit.box(&"dark", Vector3(0.04, 0.45, 0.7), pump + Vector3(side * 0.32, 1.3, 0.0), Vector3.ZERO, 0.01)
				kit.pipe(&"rubber", 0.035, [pump + Vector3(side * 0.34, 1.0, 0.4), pump + Vector3(side * 0.6, 0.4, 0.5), pump + Vector3(side * 0.36, 0.8, 0.62)], 5)
	# Preistafel an der Straße
	var board := Vector3(area.x / 2.0 - 1.8, 0.0, area.y / 2.0 - 1.6)
	for x: float in [-0.7, 0.7]:
		kit.box(&"steel", Vector3(0.14, 6.4, 0.14), board + Vector3(x, 3.2, 0.0), Vector3.ZERO, 0.01)
	kit.box(&"dark", Vector3(2.3, 2.7, 0.24), board + Vector3.UP * 4.9, Vector3.ZERO, 0.02)
	kit.box(&"stripe", Vector3(2.3, 0.8, 0.26), board + Vector3.UP * 6.6, Vector3.ZERO, 0.02)
	# Reifenluft und Eistruhe
	kit.box(&"red", Vector3(0.5, 1.3, 0.4), Vector3(area.x * 0.36, 0.75, back + 3.6), Vector3.ZERO, 0.03)
	kit.box(&"trim", Vector3(1.6, 1.0, 0.8), Vector3(-area.x * 0.36, 0.6, back + 3.6), Vector3.ZERO, 0.04)
	model.size = Vector2(area.x - 4.0, area.y - 4.0)
	model.height = 6.8
	model.pumps = pumps
	model.board = board + Vector3(0.0, 4.9, 0.14)


## Schutt eines Hauses. Zwischen den Trümmern steht noch ein Klo.
static func _rubble(size: Vector2) -> MeshKit:
	var kit := MeshKit.new()
	var random := RandomNumberGenerator.new()
	random.seed = hash(size)
	for i in int(size.x * size.y * 0.55):
		var share := Vector2(random.randf_range(-1.0, 1.0), random.randf_range(-1.0, 1.0))
		var pile := maxf(1.0 - share.length_squared() * 0.5, 0.0) * 1.0
		var at := Vector3(share.x * size.x * 0.46, 0.1 + pile * random.randf(), share.y * size.y * 0.46)
		var spin := Vector3(random.randf_range(-0.6, 0.6), random.randf() * TAU, random.randf_range(-0.6, 0.6))
		match i % 7:
			0:
				kit.box(&"roof", Vector3(random.randf_range(1.0, 2.6), 0.14, random.randf_range(0.8, 1.8)), at + Vector3.UP * 0.25, spin, 0.02)
			1:
				kit.box(&"wood", Vector3(random.randf_range(2.0, 4.2), 0.16, 0.18), at + Vector3.UP * 0.35, spin, 0.01)
			2:
				kit.box(&"wall", Vector3(random.randf_range(0.8, 2.0), 0.28, random.randf_range(0.7, 1.5)), at + Vector3.UP * 0.1, spin, 0.03)
			_:
				var chunk := random.randf_range(0.25, 0.7)
				kit.box([&"bricks", &"wall", &"bricks", &"concrete"][i % 4], Vector3(chunk * 1.3, chunk * 0.6, chunk), at, spin, 0.05)
	var closet := Vector3(size.x * 0.24, 0.9, -size.y * 0.2)
	kit.pipe(&"metal", 0.09, [closet + Vector3(0.0, -1.0, -0.34), closet + Vector3(0.0, 0.7, -0.34)], 8)
	kit.box(&"wall", Vector3(1.2, 1.7, 0.2), closet + Vector3(0.0, 0.0, -0.55), Vector3(-0.05, 0.0, 0.03), 0.03)
	kit.box(&"concrete", Vector3(1.5, 0.2, 1.4), closet + Vector3(0.0, -0.1, 0.0), Vector3.ZERO, 0.04)
	kit.tube(&"porcelain", 0.17, 0.42, closet + Vector3(0.0, 0.2, 0.05), Vector3.UP, 0.27, 12)
	kit.tube(&"porcelain", 0.3, 0.08, closet + Vector3(0.0, 0.44, 0.07), Vector3.UP, -1.0, 14)
	kit.tube(&"red", 0.29, 0.05, closet + Vector3(0.0, 0.75, -0.2), Vector3(0.0, 0.25, 1.0), -1.0, 14)
	kit.box(&"porcelain", Vector3(0.5, 0.42, 0.22), closet + Vector3(0.0, 0.8, -0.32), Vector3.ZERO, 0.03)
	return kit
