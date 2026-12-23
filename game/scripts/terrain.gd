# SPDX-License-Identifier: GPL-3.0-or-later
class_name Terrain
extends RefCounted
## Höhen der Landschaft. Die Simulation rechnet eben, das Relief gibt es nur in der Darstellung.

## Abstand der Stützpunkte in Metern.
const STEP := 2.0
## So tief liegt das Flussbett unter dem Ufer.
const RIVER_DEPTH := 1.9

var heights := PackedFloat32Array()
## Zahl der Stützpunkte in beiden Richtungen.
var points := Vector2i.ZERO
var texture: ImageTexture

var _margin: float


## `mask` zeigt die Karte von oben: Rot Wasser, Grün Fels, Blau Hügel. `size` ist die Karte in
## Metern, `margin` der Rand darum herum. `paths` zeigt in Grün weichen Boden.
func _init(mask: Image, paths: Image, size: Vector2, margin: float, look: Dictionary) -> void:
	_margin = margin
	points = Vector2i((size + Vector2.ONE * margin * 2.0) / STEP) + Vector2i.ONE
	var wide := _noise(look.seed, 1.0 / 95.0)
	var fine := _noise(look.seed + 1, 1.0 / 17.0)
	var far := _noise(look.seed + 2, 1.0 / 70.0)
	# Stark verkleinert: So wirkt ein Ufer schon einige Meter vorher auf das Gelände.
	var wide_mask := mask.duplicate() as Image
	wide_mask.resize(ceili(size.x / 10.0), ceili(size.y / 10.0), Image.INTERPOLATE_LANCZOS)
	var broad_mask := wide_mask.duplicate() as Image
	broad_mask.resize(ceili(size.x / 20.0), ceili(size.y / 20.0), Image.INTERPOLATE_LANCZOS)
	heights.resize(points.x * points.y)
	for y in points.y:
		for x in points.x:
			var at := Vector2(x, y) * STEP - Vector2.ONE * margin
			var close := _sample(mask, at / size)
			var soft := _sample(wide_mask, at / size)
			var height: float = wide.get_noise_2dv(at) * look.relief + fine.get_noise_2dv(at) * look.relief * 0.16
			# Am Ufer laufen alle Wellen aus, damit das Wasser überall gleich hoch steht.
			height *= 1.0 - smoothstep(0.0, 0.35, soft.r)
			height += smoothstep(0.0, 1.0, _sample(broad_mask, at / size).b) * 9.0 + soft.g * 1.3
			if look.dunes > 0.0:
				# Kämme quer zum Wind, auf losem Sand hoch, sonst nur angedeutet
				var ridge := 1.0 - absf(sin((at.x * 0.8 + at.y * 0.35) * 0.15 + wide.get_noise_2dv(at) * 2.6))
				var loose := 1.0 if Rect2(Vector2.ZERO, size).grow(8.0).has_point(at) == false else _sample(paths, at / size).g
				height += ridge * ridge * look.dunes * lerpf(0.3, 3.4, loose) * (1.0 - smoothstep(0.0, 0.3, soft.r))
			height -= smoothstep(0.25, 0.95, close.r) * RIVER_DEPTH
			var outside := maxf(maxf(-at.x, at.x - size.x), maxf(-at.y, at.y - size.y))
			if outside > 20.0:
				# Rund um die Karte steigt das Land an, im Fluss bleibt es unten.
				var rise := smoothstep(20.0, margin, outside) * (0.55 + far.get_noise_2dv(at))
				height += maxf(rise, 0.0) * look.horizon * (1.0 - smoothstep(0.0, 0.3, soft.r))
			heights[y * points.x + x] = height
	texture = ImageTexture.create_from_image(_image())


## Höhe an einer Stelle der Karte in Metern.
func at(x: float, z: float) -> float:
	var gx := clampf((x + _margin) / STEP, 0.0, points.x - 1.001)
	var gz := clampf((z + _margin) / STEP, 0.0, points.y - 1.001)
	var column := int(gx)
	var row := int(gz)
	var index := row * points.x + column
	var share := gx - column
	var top := lerpf(heights[index], heights[index + 1], share)
	var bottom := lerpf(heights[index + points.x], heights[index + points.x + 1], share)
	return lerpf(top, bottom, gz - row)


## Ebnet den Boden unter einem Gebäude ein und liefert dessen Höhe.
func flatten(centre: Vector2, size: Vector2) -> float:
	var level := at(centre.x, centre.y)
	var half := size / 2.0 + Vector2.ONE * 1.5
	const SLOPE := 7.0
	var from := _index(centre - half - Vector2.ONE * SLOPE)
	var to := _index(centre + half + Vector2.ONE * SLOPE)
	for y in range(from.y, to.y + 1):
		for x in range(from.x, to.x + 1):
			var place := Vector2(x, y) * STEP - Vector2.ONE * _margin
			var beside := ((place - centre).abs() - half).max(Vector2.ZERO).length()
			var index := y * points.x + x
			heights[index] = lerpf(level, heights[index], smoothstep(0.0, SLOPE, beside))
	texture.update(_image())
	return level


func _index(place: Vector2) -> Vector2i:
	return Vector2i((place + Vector2.ONE * _margin) / STEP).clamp(Vector2i.ZERO, points - Vector2i.ONE)


func _image() -> Image:
	return Image.create_from_data(points.x, points.y, false, Image.FORMAT_RF, heights.to_byte_array())


func _noise(noise_seed: int, frequency: float) -> FastNoiseLite:
	var noise := FastNoiseLite.new()
	noise.seed = noise_seed
	noise.frequency = frequency
	return noise


## Wert der Maske an einer Stelle der Karte. Jenseits des Rands setzt sich fort, was dort liegt.
static func _sample(mask: Image, share: Vector2) -> Color:
	var extent := mask.get_size() - Vector2i.ONE
	var at := (share * Vector2(mask.get_size()) - Vector2.ONE * 0.5).clamp(Vector2.ZERO, Vector2(extent))
	var low := Vector2i(at)
	var high := (low + Vector2i.ONE).min(extent)
	var part := at - Vector2(low)
	var top := mask.get_pixelv(low).lerp(mask.get_pixel(high.x, low.y), part.x)
	var bottom := mask.get_pixel(low.x, high.y).lerp(mask.get_pixelv(high), part.x)
	return top.lerp(bottom, part.y)
