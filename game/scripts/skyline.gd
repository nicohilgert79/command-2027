# SPDX-License-Identifier: GPL-3.0-or-later
class_name Skyline
extends RefCounted
## Alles, was Dächer hat. Die Simulation kennt keine Höhen: Was fliegt, fliegt dort über Häuser hinweg. Hier
## steht, wie hoch es dafür im Bild sein muss.

## So steil geht es zu einem Dach hinauf und dahinter wieder hinunter.
const STEEP := 0.95
## Weiter reicht kein Gebäude.
const REACH := 32.0
## Was so nah an einer Wand liegt, gehört zum Haus.
const TOUCH := 0.7
## So viele Meter vorher beginnt der weiche Übergang zwischen zwei Höhen.
const BLEND := 3.0

## Nach Kennung: `here` rechnet in das System des Gebäudes um, dazu `half`, `top` als Höhe in der Welt und
## `cells`, wo es zu finden ist.
var _solids: Dictionary[int, Dictionary] = {}
var _cells: Dictionary[Vector2i, Array] = {}


func clear() -> void:
	_solids.clear()
	_cells.clear()


## Hier steht jetzt etwas, `size` in Metern und `height` hoch.
func raise(id: int, place: Transform3D, size: Vector2, height: float) -> void:
	lower(id)
	var turn := -place.basis.get_euler().y
	var solid := {here = Transform2D(turn, Vector2(place.origin.x, place.origin.z)).affine_inverse(), half = size / 2.0, top = place.origin.y + height, cells = []}
	var reach := minf(size.length() / 2.0 + height / STEEP, REACH)
	var from := _cell(Vector2(place.origin.x - reach, place.origin.z - reach))
	var to := _cell(Vector2(place.origin.x + reach, place.origin.z + reach))
	for y in range(from.y, to.y + 1):
		for x in range(from.x, to.x + 1):
			solid.cells.append(Vector2i(x, y))
			_cells.get_or_add(Vector2i(x, y), []).append(id)
	_solids[id] = solid


func has(id: int) -> bool:
	return _solids.has(id)


func lower(id: int) -> void:
	if not _solids.has(id):
		return
	for cell: Vector2i in _solids[id].cells:
		_cells[cell].erase(id)
		if _cells[cell].is_empty():
			_cells.erase(cell)
	_solids.erase(id)


## Kennung des Gebäudes, das hier steht, 0 für keines. `margin` macht jedes ringsum größer.
func at(place: Vector2, margin := 0.0) -> int:
	for id: int in _cells.get(_cell(place), []):
		if _gap(_solids[id], place) <= margin:
			return id
	return 0


## So hoch in der Welt muss hier fliegen, wer `margin` Meter Abstand zu den Dächern hält, `-INF` wenn nichts in
## der Nähe steht.
func over(place: Vector2, margin: float) -> float:
	var level := -INF
	for id: int in _cells.get(_cell(place), []):
		level = maxf(level, _solids[id].top + margin - STEEP * _gap(_solids[id], place))
	return level


## Dasselbe auf einem Weg von `from` nach `to`, deren Boden `ground` hoch liegt. Steht ein Haus dicht vor dem
## Anfang oder dem Ziel, geht es zwischen Wand und Boden steiler. Das Haus, auf das es zielt, zählt nicht mit, und
## wer in einem sitzt, startet von dessen Dach.
func along(place: Vector2, margin: float, from: Vector2, to: Vector2, ground: float) -> float:
	var level := -INF
	for id: int in _cells.get(_cell(place), []):
		var solid := _solids[id]
		var free := _gap(solid, to)
		if free <= TOUCH:
			continue
		# So nah an Anfang und Ziel, wie das Haus entfernt ist, kann es noch nicht im Weg sein.
		var near := 1.0 - place.distance_to(to) / free
		var begun := _gap(solid, from)
		if begun > TOUCH:
			near = maxf(near, 1.0 - place.distance_to(from) / begun)
		var height: float = solid.top + margin
		level = maxf(level, height - maxf(STEEP * _gap(solid, place), near * (height - ground + BLEND)))
	return level


## Größerer von beiden Werten mit weichem Übergang. Größer als beide wird er höchstens um `BLEND / 4`.
static func higher(a: float, b: float) -> float:
	if b == -INF:
		return a
	var blend := maxf(BLEND - absf(a - b), 0.0)
	return maxf(a, b) + blend * blend / (4.0 * BLEND)


static func _gap(solid: Dictionary, place: Vector2) -> float:
	return (((solid.here as Transform2D) * place).abs() - (solid.half as Vector2)).max(Vector2.ZERO).length()


static func _cell(place: Vector2) -> Vector2i:
	return Vector2i((place / Battlefield.CELL).floor())
