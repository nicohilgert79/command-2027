# SPDX-License-Identifier: GPL-3.0-or-later
class_name Flora
extends RefCounted
## Bäume, Sträucher, Schilf, Sonnenblumen und Grasbüschel. Stämme und Äste sind Körper, Laub und
## Nadeln fotografierte Zweige auf Flächen. Von jeder Art gibt es mehrere Wuchsformen.

const FOLIAGE := preload("res://scripts/foliage.gdshader")

## Farbtöne je Art: Laub, abweichendes Laub, Rinde.
const TONES: Dictionary[String, Array] = {
	"spruce": [Color(0.5, 0.56, 0.42), Color(0.38, 0.5, 0.42), Color(0.62, 0.52, 0.45)],
	"pine": [Color(0.62, 0.66, 0.5), Color(0.5, 0.6, 0.52), Color(0.95, 0.68, 0.5)],
	"oak": [Color(0.5, 0.56, 0.36), Color(0.66, 0.62, 0.36), Color(0.7, 0.64, 0.58)],
	"birch": [Color(0.66, 0.7, 0.42), Color(0.82, 0.74, 0.38), Color(1.7, 1.7, 1.65)],
	"palm": [Color(0.95, 0.95, 0.7), Color(1.1, 0.95, 0.6), Color(0.95, 0.82, 0.68)],
	"shrub": [Color(0.8, 0.76, 0.5), Color(0.95, 0.8, 0.52), Color(0.7, 0.6, 0.5)],
	"bare": [Color.WHITE, Color.WHITE, Color(0.6, 0.56, 0.54)],
	"poplar": [Color(0.6, 0.66, 0.38), Color(0.74, 0.72, 0.36), Color(0.8, 0.77, 0.7)],
	"willow": [Color(0.9, 1.0, 0.62), Color(1.05, 1.05, 0.66), Color(0.62, 0.57, 0.5)],
	"fruit": [Color(0.62, 0.7, 0.42), Color(0.72, 0.76, 0.46), Color(0.66, 0.6, 0.56)],
	"acacia": [Color(0.66, 0.68, 0.4), Color(0.78, 0.74, 0.44), Color(0.74, 0.62, 0.5)],
	"thorn": [Color(1.15, 0.82, 0.56), Color(1.3, 0.9, 0.6), Color(0.86, 0.74, 0.62)],
	"hazel": [Color(0.56, 0.64, 0.38), Color(0.68, 0.68, 0.4), Color(0.62, 0.56, 0.5)],
	"hedge": [Color(0.46, 0.54, 0.34), Color(0.54, 0.6, 0.36), Color(0.6, 0.54, 0.48)],
	"dwarf_birch": [Color(1.0, 0.6, 0.3), Color(1.1, 0.78, 0.34), Color(0.66, 0.5, 0.46)],
	"fern": [Color(0.72, 0.86, 0.5), Color(0.9, 0.9, 0.52), Color.WHITE],
	"reed": [Color(0.8, 0.86, 0.5), Color(1.05, 0.95, 0.62), Color.WHITE],
	"bunchgrass": [Color(2.5, 1.45, 0.95), Color(2.1, 1.4, 0.9), Color.WHITE],
	"sunflower": [Color(0.66, 0.78, 0.42), Color(0.76, 0.84, 0.46), Color(0.72, 0.86, 0.44)],
	"stump": [Color.WHITE, Color.WHITE, Color(0.62, 0.55, 0.5)],
	"log": [Color.WHITE, Color.WHITE, Color(0.58, 0.52, 0.48)],
}
## Woraus das Laub besteht, sonst aus "leaves". Leer: ohne Laub.
const PICTURES: Dictionary[String, String] = {
	"spruce": "needles", "pine": "needles", "palm": "frond", "willow": "frond", "fern": "frond",
	"reed": "tuft", "bunchgrass": "tuft", "bare": "", "stump": "", "log": "",
}

var _random := RandomNumberGenerator.new()
var _wood: SurfaceTool
var _leaf: SurfaceTool
## Alles, was seine Farbe in den Ecken trägt: Früchte, Blüten und Schnittflächen.
var _plain: SurfaceTool


## Eine Wuchsform der Art. `snow` von 0 bis 1 bedeckt die Zweige.
static func tree(kind: String, form: int, snow := 0.0) -> ArrayMesh:
	var flora := Flora.new()
	flora._random.seed = hash(kind) + form
	flora._wood = _surface()
	flora._leaf = _surface()
	flora._plain = _surface()
	match kind:
		"spruce": flora._spruce()
		"pine": flora._pine()
		"palm": flora._palm()
		"shrub": flora._shrub(11, 1.3, 0.5)
		"hazel": flora._shrub(26, 2.3, 0.62)
		"thorn": flora._thorn()
		"bare": flora._broadleaf(9.0, 3.4, false)
		"birch": flora._broadleaf(10.5, 2.3, true)
		"poplar": flora._poplar()
		"willow": flora._willow()
		"fruit": flora._fruit()
		"acacia": flora._acacia()
		"hedge": flora._hedge()
		"dwarf_birch": flora._dwarf_birch()
		"fern": flora._fern()
		"reed": flora._stalks(9, 1.15, 2.3)
		"bunchgrass": flora._stalks(6, 0.4, 0.95)
		"sunflower": flora._sunflower()
		"stump": flora._stump()
		"log": flora._log()
		_: flora._broadleaf(9.5, 3.8, true)
	var mesh := ArrayMesh.new()
	_add(mesh, flora._wood, bark(TONES[kind][2], snow))
	var picture: String = PICTURES.get(kind, "leaves")
	if picture:
		var material := ShaderMaterial.new()
		material.shader = FOLIAGE
		material.set_shader_parameter("leaves", load("res://assets/textures/%s.webp" % picture))
		material.set_shader_parameter("tint", TONES[kind][0])
		material.set_shader_parameter("other_tint", TONES[kind][1])
		material.set_shader_parameter("snow", snow)
		_add(mesh, flora._leaf, material)
	var colored := StandardMaterial3D.new()
	colored.vertex_color_use_as_albedo = true
	colored.vertex_color_is_srgb = true
	colored.roughness = 0.85
	_add(mesh, flora._plain, colored)
	return mesh


static func _surface() -> SurfaceTool:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	return tool


static func _add(mesh: ArrayMesh, tool: SurfaceTool, material: Material) -> void:
	var count := mesh.get_surface_count()
	tool.commit(mesh)
	if mesh.get_surface_count() > count:
		mesh.surface_set_material(count, material)


static func bark(tint: Color, snow := 0.0) -> ShaderMaterial:
	return Landscapes.surface("bark", tint, 1.6, Color(0.85, 0.88, 0.93, snow))


## Grasbüschel aus Flächen, die sich nach außen neigen, etwa einen Meter hoch. Von schräg oben
## gesehen decken sie mehr ab als senkrechte.
static func tuft() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 5:
		var side := Vector3.RIGHT.rotated(Vector3.UP, i * TAU / 5.0) * 0.62
		var out := Vector3.BACK.rotated(Vector3.UP, i * TAU / 5.0)
		var foot := out * 0.12
		var top := out * 0.62 + Vector3.UP * 0.82
		_quad(tool, foot - side, foot + side, top + side, top - side, Vector3.UP, Color.WHITE)
	return tool.commit()


## Viereck mit dem Bild von unten nach oben.
static func _quad(
	tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, color: Color,
	from := 0.0, to := 1.0
) -> void:
	var corners := [a, b, c, a, c, d]
	var uvs := [
		Vector2(0, 1.0 - from), Vector2(1, 1.0 - from), Vector2(1, 1.0 - to),
		Vector2(0, 1.0 - from), Vector2(1, 1.0 - to), Vector2(0, 1.0 - to),
	]
	for i in 6:
		tool.set_normal(normal)
		tool.set_color(color)
		tool.set_uv(uvs[i])
		tool.add_vertex(corners[i])


## Runder Ast, der von `from` nach `to` dünner wird.
func _limb(from: Vector3, to: Vector3, thick: float, thin: float, sides := 7) -> void:
	var turn := Basis(Quaternion(Vector3.UP, (to - from).normalized()))
	for i in sides:
		var a := turn * Vector3.RIGHT.rotated(Vector3.UP, i * TAU / sides)
		var b := turn * Vector3.RIGHT.rotated(Vector3.UP, (i + 1) * TAU / sides)
		var ring: Array[Array] = [
			[from + a * thick, a], [to + a * thin, a], [to + b * thin, b],
			[from + a * thick, a], [to + b * thin, b], [from + b * thick, b],
		]
		for corner in ring:
			_wood.set_normal(corner[1])
			_wood.set_color(Color.WHITE)
			_wood.add_vertex(corner[0])


## Zweig, der von `foot` in Richtung `way` wächst und sich nach unten biegt.
func _bough(foot: Vector3, way: Vector3, length: float, width: float, droop: float, light: float) -> void:
	var side := way.cross(Vector3.UP).normalized() * width / 2.0
	side = side.rotated(way.normalized(), _random.randf_range(-0.35, 0.35))
	var middle := foot + way * length * 0.5 + Vector3.DOWN * droop * 0.25
	var tip := foot + way * length + Vector3.DOWN * droop
	var normal := (Vector3.UP * 0.85 + Vector3(way.x, 0.0, way.z) * 0.6).normalized()
	_quad(_leaf, foot - side, foot + side, middle + side, middle - side, normal, Color(0.3, light * 0.65, 0), 0.0, 0.5)
	_quad(_leaf, middle - side, middle + side, tip + side, tip - side, normal, Color(0.8, light, 0), 0.5, 1.0)


func _spruce() -> void:
	var tall := _random.randf_range(10.5, 13.0)
	_limb(Vector3.ZERO, Vector3.UP * tall, 0.24, 0.03)
	var rings := 15
	for ring in rings:
		var share := ring / (rings - 1.0)
		var reach := lerpf(3.1, 0.5, pow(share, 0.85)) * _random.randf_range(0.88, 1.08)
		var count := 7 if share < 0.6 else 5
		for i in count:
			var turn := (i + _random.randf_range(-0.25, 0.25)) * TAU / count + ring * 1.3
			var way := Vector3(cos(turn), lerpf(-0.12, 0.45, share), sin(turn)).normalized()
			_bough(Vector3.UP * lerpf(1.0, tall - 0.55, share), way, reach, reach * 0.72, reach * 0.24, lerpf(0.7, 1.0, share))
	_bough(Vector3.UP * (tall - 0.9), Vector3(0.05, 1.0, 0.0).normalized(), 1.3, 0.6, 0.0, 1.0)


func _pine() -> void:
	var tall := _random.randf_range(10.0, 13.0)
	var lean := Vector3(_random.randf_range(-0.8, 0.8), tall, _random.randf_range(-0.8, 0.8))
	_limb(Vector3.ZERO, lean, 0.26, 0.07)
	for i in 34:
		var share := _random.randf_range(0.52, 1.0)
		var turn := i * 2.4
		var reach := lerpf(3.0, 1.3, absf(share - 0.72) / 0.28 * 0.8) * _random.randf_range(0.8, 1.1)
		var way := Vector3(cos(turn), _random.randf_range(0.05, 0.6), sin(turn)).normalized()
		var foot := lean * share
		if i % 3 == 0:
			_limb(foot, foot + way * reach * 0.6, 0.07, 0.02, 5)
		_bough(foot + way * reach * 0.15, way, reach, reach * 0.8, reach * 0.12, lerpf(0.65, 1.0, share))


func _broadleaf(tall: float, spread: float, dressed: bool) -> void:
	tall *= _random.randf_range(0.85, 1.12)
	var fork := tall * 0.32
	_limb(Vector3.ZERO, Vector3.UP * fork, spread * 0.09, spread * 0.065)
	_limb(Vector3.UP * fork, Vector3.UP * tall * 0.85, spread * 0.065, 0.04)
	var crowns: Array[Vector3] = [Vector3.UP * tall * 0.8]
	var arms := 6
	for i in arms:
		var turn := i * TAU / arms + _random.randf_range(-0.3, 0.3)
		var rise := _random.randf_range(0.42, 0.72)
		var out := Vector3(cos(turn), 0.0, sin(turn)) * spread * _random.randf_range(0.5, 0.68)
		var end := out + Vector3.UP * tall * rise
		var start := Vector3.UP * tall * (rise - 0.16)
		_limb(start, end, spread * 0.04, 0.03, 5)
		crowns.append(end)
		for j in 0 if dressed else 5:
			var twig := start.lerp(end, _random.randf_range(0.35, 1.0))
			var off := Vector3(_random.randf_range(-1, 1), _random.randf_range(0.2, 1.1), _random.randf_range(-1, 1))
			_limb(twig, twig + off * spread * 0.3, 0.035, 0.01, 4)
	if not dressed:
		return
	for crown in crowns:
		_crown(crown, spread * _random.randf_range(0.44, 0.56), Vector3(1.0, 0.82, 1.0), tall, 15)


## Laubballen: Flächen, die wie Schuppen auf einer gestauchten Kugel liegen. `tall` ist die Höhe des
## ganzen Baums, unten ist es dunkler.
func _crown(crown: Vector3, radius: float, squash: Vector3, tall: float, count: int) -> void:
	var middle := Vector3.UP * tall * 0.6
	for i in count:
		var out := Vector3(_random.randfn(), _random.randfn() * 0.9 + 0.15, _random.randfn()).normalized()
		var at := crown + out * radius * _random.randf_range(0.55, 1.0) * squash
		var across := out.cross(Vector3(_random.randfn(), _random.randfn(), _random.randfn())).normalized()
		var along := out.cross(across)
		across = (across + out * _random.randf_range(-0.45, 0.45)).normalized() * radius * 0.78
		along = (along + out * _random.randf_range(-0.45, 0.45)).normalized() * radius * 0.78
		across.y *= squash.y
		along.y *= squash.y
		var normal := (at - middle).normalized().lerp(out, 0.4).normalized()
		var light := clampf(0.55 + (at.y - middle.y) / tall * 1.1 + out.y * 0.15, 0.35, 1.0)
		_quad(_leaf, at - across - along, at + across - along, at + across + along, at - across + along,
			normal, Color(0.7, light, 0))


func _palm() -> void:
	var tall := _random.randf_range(7.0, 10.0)
	var lean := Vector3(_random.randf_range(-1.2, 1.2), tall, _random.randf_range(-1.2, 1.2))
	var bend := Vector3(lean.x * 0.3, tall * 0.5, lean.z * 0.3)
	_limb(Vector3.ZERO, bend, 0.28, 0.2)
	_limb(bend, lean, 0.2, 0.17)
	for i in 22:
		var turn := i * 2.4
		var rise := lerpf(1.1, -0.35, i / 21.0)
		var way := Vector3(cos(turn), rise, sin(turn)).normalized()
		_bough(lean, way, _random.randf_range(3.0, 3.7), 1.7, _random.randf_range(1.0, 1.8), lerpf(1.0, 0.6, i / 21.0))


## Busch aus `count` Trieben von höchstens `reach` Metern, `leaf` ist die halbe Breite des Laubs daran.
func _shrub(count: int, reach: float, leaf: float) -> void:
	for i in count:
		var turn := i * 2.4
		var out := Vector3(cos(turn), _random.randf_range(0.5, 1.4), sin(turn)).normalized()
		var end := out * _random.randf_range(0.5, 1.0) * reach
		_limb(Vector3.ZERO, end, 0.035, 0.012, 4)
		var across := out.cross(Vector3.UP).normalized() * leaf
		var along := out.cross(across).normalized() * leaf
		_quad(_leaf, end - across - along, end + across - along, end + across + along, end - across + along,
			out, Color(0.5, clampf(0.55 + end.y / reach * 0.6, 0.5, 1.0), 0))


## Sperriges Gestrüpp mit wenigen Blättern
func _thorn() -> void:
	for i in 15:
		var turn := i * 2.4
		var out := Vector3(cos(turn), _random.randf_range(0.35, 1.3), sin(turn)).normalized()
		var elbow := out * _random.randf_range(0.5, 0.9)
		_limb(Vector3.ZERO, elbow, 0.045, 0.02, 4)
		for j in 3:
			var twig := elbow + Vector3(_random.randf_range(-0.6, 0.6), _random.randf_range(-0.05, 0.6), _random.randf_range(-0.6, 0.6))
			_limb(elbow, twig, 0.018, 0.006, 3)
			if j == 0:
				var across := out.cross(Vector3.UP).normalized() * 0.3
				var along := out.cross(across).normalized() * 0.3
				_quad(_leaf, twig - across - along, twig + across - along, twig + across + along, twig - across + along, out, Color(0.4, 0.85, 0))


## Säulenpappel: hoch und schmal, wie sie in Reihen an Straßen und Feldern steht
func _poplar() -> void:
	var tall := _random.randf_range(12.5, 15.5)
	_limb(Vector3.ZERO, Vector3.UP * tall, 0.26, 0.03)
	for i in 64:
		var share := lerpf(0.09, 1.0, i / 63.0)
		var width := 1.75 * pow(sin(PI * clampf(share * 0.8 + 0.16, 0.0, 1.0)), 0.9) * _random.randf_range(0.7, 1.15)
		var turn := i * 2.4
		var out := Vector3(cos(turn), 0.0, sin(turn))
		var at := Vector3.UP * tall * share * 0.97 + out * width * 0.6
		var across := out.cross(Vector3.UP).normalized() * (0.35 + width * 0.5)
		var along := (Vector3.UP + out * _random.randf_range(-0.5, 0.15)).normalized() * 1.15
		_quad(_leaf, at - across - along, at + across - along, at + across + along, at - across + along,
			(out + Vector3.UP * 0.35).normalized(), Color(0.55, clampf(0.55 + share * 0.45, 0.0, 1.0), 0))


## Trauerweide: Von einer flachen Kuppel hängen lange Ruten fast bis zum Boden.
func _willow() -> void:
	var tall := _random.randf_range(6.4, 7.8)
	var fork := tall * 0.34
	_limb(Vector3.ZERO, Vector3.UP * fork, 0.46, 0.34)
	for i in 6:
		var turn := i * TAU / 6.0 + _random.randf_range(-0.3, 0.3)
		_limb(Vector3.UP * fork * 0.92, Vector3(cos(turn) * 1.9, tall * 0.82, sin(turn) * 1.9), 0.17, 0.05, 5)
	for i in 74:
		var turn := i * 2.4
		var reach := sqrt(i / 74.0) * 2.7
		var foot := Vector3(cos(turn) * reach, tall * (0.98 - reach * reach * 0.026), sin(turn) * reach)
		var way := Vector3(cos(turn), 0.12, sin(turn)).normalized()
		var length := _random.randf_range(1.5, 2.1)
		_bough(foot, way, length, 1.5, minf(_random.randf_range(2.6, 4.6), foot.y - 0.5), clampf(1.0 - reach * 0.13, 0.5, 1.0))


## Kleiner Obstbaum mit roten Äpfeln
func _fruit() -> void:
	var tall := _random.randf_range(3.9, 4.7)
	_limb(Vector3.ZERO, Vector3(0.1, tall * 0.36, 0.0), 0.15, 0.12)
	for i in 5:
		var turn := i * TAU / 5.0 + _random.randf_range(-0.3, 0.3)
		var end := Vector3(cos(turn) * 1.05, tall * _random.randf_range(0.55, 0.78), sin(turn) * 1.05)
		_limb(Vector3(0.1, tall * 0.34, 0.0), end, 0.075, 0.03, 5)
		_crown(end, 0.92, Vector3(1.0, 0.85, 1.0), tall, 10)
	_crown(Vector3.UP * tall * 0.84, 0.95, Vector3(1.0, 0.8, 1.0), tall, 10)
	for i in 26:
		var out := Vector3(_random.randfn(), _random.randfn() * 0.7 + 0.1, _random.randfn()).normalized()
		_knob(Vector3.UP * tall * 0.68 + out * Vector3(1.85, 1.35, 1.85), 0.085, Color(0.62, 0.07, 0.04).lerp(Color(0.72, 0.5, 0.1), _random.randf() * 0.6))


## Schirmakazie: schräger Stamm, darüber flache Etagen
func _acacia() -> void:
	var tall := _random.randf_range(4.6, 6.2)
	var lean := Vector3(_random.randf_range(-0.7, 0.7), tall * 0.45, _random.randf_range(-0.7, 0.7))
	_limb(Vector3.ZERO, lean, 0.2, 0.15)
	for i in 7:
		var turn := i * TAU / 7.0 + _random.randf_range(-0.3, 0.3)
		var out := _random.randf_range(1.2, 2.5)
		var end := lean + Vector3(cos(turn) * out, tall * _random.randf_range(0.42, 0.56), sin(turn) * out)
		_limb(lean, end, 0.085, 0.025, 5)
		_crown(end, 1.25, Vector3(1.0, 0.26, 1.0), tall, 8)


## Stück einer Hecke, gut vier Meter lang
func _hedge() -> void:
	for i in 6:
		var at := Vector3((i - 2.5) * 0.76, 0.68, _random.randf_range(-0.12, 0.12))
		_limb(at * Vector3(1, 0, 1), at, 0.04, 0.02, 4)
		_crown(at, _random.randf_range(0.6, 0.72), Vector3(1.0, 1.0, 0.85), 1.6, 9)


func _dwarf_birch() -> void:
	for i in 4:
		var at := Vector3(_random.randf_range(-0.7, 0.7), _random.randf_range(0.3, 0.55), _random.randf_range(-0.7, 0.7))
		_limb(Vector3.ZERO, at, 0.03, 0.015, 4)
		_crown(at, _random.randf_range(0.38, 0.52), Vector3(1.0, 0.75, 1.0), 1.0, 7)


func _fern() -> void:
	for i in 9:
		var turn := i * 2.4
		_bough(Vector3.ZERO, Vector3(cos(turn), 0.75, sin(turn)).normalized(), _random.randf_range(0.8, 1.2), 0.55, 0.3, 0.9)


## Halme in Büscheln: Schilf oder Steppengras von `height` Metern, verteilt auf `reach` Meter
func _stalks(count: int, reach: float, height: float) -> void:
	for i in count:
		var turn := i * 2.4
		var foot := Vector3(cos(turn), 0.0, sin(turn)) * sqrt(i / float(count)) * reach
		var side := Vector3.RIGHT.rotated(Vector3.UP, _random.randf() * PI) * height * 0.36
		var lean := Vector3(_random.randf_range(-0.2, 0.2), 1.0, _random.randf_range(-0.2, 0.2)) * height * _random.randf_range(0.8, 1.05)
		_quad(_leaf, foot - side, foot + side, foot + side * 1.1 + lean, foot - side * 1.1 + lean,
			(Vector3.UP + lean.cross(side).normalized() * 0.4).normalized(), Color(0.0, 0.75, 0), 0.0, 0.5)
		_quad(_leaf, foot - side * 1.1 + lean * 0.5, foot + side * 1.1 + lean * 0.5, foot + side * 1.15 + lean, foot - side * 1.15 + lean,
			Vector3.UP, Color(0.7, 1.0, 0), 0.5, 1.0)


## Alle Blüten schauen nach Osten, wie auf dem Feld.
func _sunflower() -> void:
	var tall := _random.randf_range(1.35, 1.75)
	var top := Vector3(0.12, tall, 0.0)
	_limb(Vector3.ZERO, top, 0.028, 0.02, 3)
	for i in 4:
		var turn := i * 2.4
		_bough_leaf(Vector3.UP * tall * (0.3 + i * 0.12), Vector3(cos(turn), 0.25, sin(turn)).normalized(), 0.36)
	var face := Vector3(0.55, 0.8, 0.22).normalized()
	var side := face.cross(Vector3.RIGHT).normalized()
	var rise := face.cross(side).normalized()
	var petals := 11
	for i in petals:
		var a := i * TAU / petals
		var b := (i + 1) * TAU / petals
		var middle := (a + b) / 2.0
		var ring := func(turn: float, radius: float) -> Vector3: return top + (side * cos(turn) + rise * sin(turn)) * radius
		_facet(ring.call(a - 0.12, 0.15), ring.call(middle, 0.4) - face * 0.04, ring.call(b + 0.12, 0.15), face, Color(1.0, 0.72, 0.04))
		_facet(top + face * 0.03, ring.call(a, 0.17) + face * 0.02, ring.call(b, 0.17) + face * 0.02, face, Color(0.2, 0.11, 0.04))


func _bough_leaf(foot: Vector3, way: Vector3, length: float) -> void:
	var side := way.cross(Vector3.UP).normalized() * length * 0.5
	_quad(_leaf, foot - side, foot + side, foot + way * length + side, foot + way * length - side, Vector3.UP, Color(0.2, 0.85, 0), 0.25, 0.75)


func _stump() -> void:
	var height := _random.randf_range(0.45, 0.8)
	_limb(Vector3.DOWN * 0.2, Vector3.UP * height, 0.42, 0.33, 9)
	_disc(Vector3.UP * height, Vector3.UP, 0.33, 9)
	for i in 4:
		var turn := i * TAU / 4.0 + _random.randf_range(-0.4, 0.4)
		_limb(Vector3.UP * 0.22, Vector3(cos(turn) * 0.8, -0.1, sin(turn) * 0.8), 0.14, 0.05, 5)


## Umgestürzter Stamm mit Aststummeln
func _log() -> void:
	var length := _random.randf_range(4.0, 6.5)
	var from := Vector3(-length / 2.0, 0.42, 0.0)
	var to := Vector3(length / 2.0, 0.34, _random.randf_range(-0.5, 0.5))
	_limb(from, to, 0.34, 0.2, 9)
	_disc(from, from - to, 0.34, 9)
	_disc(to, to - from, 0.2, 9)
	for i in 6:
		var at := from.lerp(to, _random.randf_range(0.3, 0.95))
		_limb(at, at + Vector3(_random.randf_range(0.0, 0.6), _random.randf_range(0.1, 0.9), _random.randf_range(-0.9, 0.9)), 0.06, 0.02, 4)


## Schnittfläche quer zum Stamm
func _disc(at: Vector3, axis: Vector3, radius: float, sides: int) -> void:
	var turn := Basis(Quaternion(Vector3.UP, axis.normalized()))
	for i in sides:
		var a := turn * Vector3.RIGHT.rotated(Vector3.UP, i * TAU / sides) * radius
		var b := turn * Vector3.RIGHT.rotated(Vector3.UP, (i + 1) * TAU / sides) * radius
		_facet(at, at + a, at + b, axis.normalized(), Color(0.62, 0.48, 0.3))


## Kleine Frucht aus acht Dreiecken
func _knob(at: Vector3, radius: float, color: Color) -> void:
	for i in 8:
		var way := Vector3(1 if i & 1 else -1, 1 if i & 2 else -1, 1 if i & 4 else -1)
		_facet(at + Vector3(way.x, 0, 0) * radius, at + Vector3(0, way.y, 0) * radius, at + Vector3(0, 0, way.z) * radius, way.normalized(), color)


func _facet(a: Vector3, b: Vector3, c: Vector3, normal: Vector3, color: Color) -> void:
	# Godot zeigt Dreiecke im Uhrzeigersinn.
	var corners := [a, b, c] if (c - a).cross(b - a).dot(normal) >= 0.0 else [a, c, b]
	for corner: Vector3 in corners:
		_plain.set_normal(normal)
		_plain.set_color(color)
		_plain.add_vertex(corner)
