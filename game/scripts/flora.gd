# SPDX-License-Identifier: GPL-3.0-or-later
class_name Flora
extends RefCounted
## Bäume, Sträucher und Grasbüschel. Stämme und Äste sind Körper, Laub und Nadeln fotografierte
## Zweige auf Flächen. Von jeder Art gibt es mehrere Wuchsformen.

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
}

var _random := RandomNumberGenerator.new()
var _wood: SurfaceTool
var _leaf: SurfaceTool


## Eine Wuchsform der Art. `snow` von 0 bis 1 bedeckt die Zweige.
static func tree(kind: String, form: int, snow := 0.0) -> ArrayMesh:
	var flora := Flora.new()
	flora._random.seed = hash(kind) + form
	flora._wood = SurfaceTool.new()
	flora._wood.begin(Mesh.PRIMITIVE_TRIANGLES)
	flora._leaf = SurfaceTool.new()
	flora._leaf.begin(Mesh.PRIMITIVE_TRIANGLES)
	var picture := "leaves"
	match kind:
		"spruce":
			picture = "needles"
			flora._spruce()
		"pine":
			picture = "needles"
			flora._pine()
		"palm":
			picture = "frond"
			flora._palm()
		"shrub":
			flora._shrub()
		"bare":
			flora._broadleaf(9.0, 3.4, false)
		"birch":
			flora._broadleaf(10.5, 2.3, true)
		_:
			flora._broadleaf(9.5, 3.8, true)
	var mesh := flora._wood.commit()
	mesh.surface_set_material(0, bark(TONES[kind][2], snow))
	if kind != "bare":
		flora._leaf.commit(mesh)
		var material := ShaderMaterial.new()
		material.shader = FOLIAGE
		material.set_shader_parameter("leaves", load("res://assets/textures/%s.webp" % picture))
		material.set_shader_parameter("tint", TONES[kind][0])
		material.set_shader_parameter("other_tint", TONES[kind][1])
		material.set_shader_parameter("snow", snow)
		mesh.surface_set_material(1, material)
	return mesh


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
	var middle := Vector3.UP * tall * 0.6
	for crown in crowns:
		var radius := spread * _random.randf_range(0.44, 0.56)
		for i in 15:
			var out := Vector3(_random.randfn(), _random.randfn() * 0.9 + 0.15, _random.randfn()).normalized()
			var at := crown + out * radius * _random.randf_range(0.55, 1.0) * Vector3(1.0, 0.82, 1.0)
			var across := out.cross(Vector3(_random.randfn(), _random.randfn(), _random.randfn())).normalized()
			var along := out.cross(across)
			# Die Flächen liegen wie Schuppen auf der Krone, leicht verkippt.
			across = (across + out * _random.randf_range(-0.45, 0.45)).normalized() * radius * 0.78
			along = (along + out * _random.randf_range(-0.45, 0.45)).normalized() * radius * 0.78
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


func _shrub() -> void:
	for i in 11:
		var turn := i * 2.4
		var out := Vector3(cos(turn), _random.randf_range(0.5, 1.4), sin(turn)).normalized()
		var end := out * _random.randf_range(0.7, 1.3)
		_limb(Vector3.ZERO, end, 0.035, 0.012, 4)
		var across := out.cross(Vector3.UP).normalized() * 0.5
		var along := out.cross(across).normalized() * 0.5
		_quad(_leaf, end - across - along, end + across - along, end + across + along, end - across + along,
			out, Color(0.5, 0.9, 0))
