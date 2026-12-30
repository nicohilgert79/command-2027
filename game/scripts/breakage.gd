# SPDX-License-Identifier: GPL-3.0-or-later
class_name Breakage
extends RefCounted
## Schäden an einem Bauwerk: Löcher, Ruß und der Einsturz von oben her. Stellt an allen Teilen die
## Werte aus `damage.gdshaderinc` ein. Alle Orte zählen im System des Bauwerks.

## So viele Löcher kann der Shader zeigen.
const HOLES := 8
## Ab hier gibt es das erste Loch, danach je zehn Prozent Schaden ein weiteres.
const SOUND_HEALTH := 0.9
const COLLAPSE_SECONDS := 2.4
## So hoch bleiben die Mauern der Ruine im Mittel stehen.
const RUIN_HEIGHT := 0.9

static var _solids: Dictionary[Mesh, TriangleMesh] = {}

## Mitte und Radius
var holes: Array[Vector4] = []

var _parts: Array[MeshInstance3D] = []
## Bewegliche Teile zeigen nur Ruß, denn ihre Orte zählen von ihrem Drehpunkt aus.
var _loose: Array[MeshInstance3D] = []
var _size: Vector2
var _height: float
var _soot := 0.0
## Wo es zuletzt eingeschlagen hat, dort entsteht das nächste Loch.
var _struck: Array[Vector4] = []
## Nächstes Loch der Ruine, das ein Fahrzeug bricht.
var _next_gap := 0


func _init(body: MeshInstance3D, size: Vector2, height: float) -> void:
	_parts.append(body)
	_size = size
	_height = height


## Auch dieses Teil zeigt die Schäden.
func include(part: MeshInstance3D) -> void:
	_parts.append(part)


## Dieses Teil wird schwarz, bekommt aber keine Löcher.
func smudge(part: MeshInstance3D) -> void:
	_loose.append(part)


## Loch, das ein Einschlag bei `spot` reißt, mit Radius 0, wenn er vorbeigeht. `from_above`: Das
## Geschoss kommt von oben, sonst von der Seite, die am nächsten ist.
func hole_from(spot: Vector3, from_above: bool) -> Vector4:
	var half := _size / 2.0
	var from := Vector3(clampf(spot.x, -half.x * 0.8, half.x * 0.8), _height + 2.0, clampf(spot.z, -half.y * 0.8, half.y * 0.8))
	var way := Vector3.DOWN
	if not from_above:
		var rise := randf_range(1.4, clampf(_height * 0.5, 2.0, 4.8))
		if absf(spot.x) / half.x > absf(spot.z) / half.y:
			way = Vector3(-signf(spot.x), 0.0, randf_range(-0.15, 0.15))
		else:
			way = Vector3(randf_range(-0.15, 0.15), 0.0, -signf(spot.z))
		from = Vector3(spot.x, rise, spot.z) - way * (maxf(half.x, half.y) + 2.0)
	return _hole_at(from, way)


## Loch an einer zufälligen Stelle der Außenwand.
func hole_anywhere() -> Vector4:
	for attempt in 6:
		var way := Vector3.FORWARD.rotated(Vector3.UP, randf() * TAU)
		var target := Vector3(randf_range(-0.3, 0.3) * _size.x, randf_range(1.5, minf(_height * 0.6, 5.5)), randf_range(-0.3, 0.3) * _size.y)
		var hole := _hole_at(target - way * 40.0, way)
		if hole.w > 0.0:
			return hole
	return Vector4.ZERO


func _hole_at(from: Vector3, way: Vector3) -> Vector4:
	var mesh := _parts[0].mesh
	if not _solids.has(mesh):
		_solids[mesh] = mesh.generate_triangle_mesh()
	var hit: Dictionary = _solids[mesh].intersect_ray(from, way.normalized())
	if hit.is_empty():
		return Vector4.ZERO
	var at: Vector3 = hit.position
	return Vector4(at.x, at.y, at.z, randf_range(1.15, 1.9) * clampf(_size.x / 20.0, 0.6, 1.1))


## Merkt sich einen Einschlag bei `spot` als Stelle für das nächste Loch.
func strike(spot: Vector3, from_above: bool) -> void:
	var hole := hole_from(spot, from_above)
	if hole.w > 0.0:
		_struck.append(hole)
		if _struck.size() > 4:
			_struck.pop_front()


## Ruß und Löcher passend zum Zustand. Wird repariert, schließen sie sich wieder.
func show(health: float) -> void:
	blacken(snappedf(clampf(0.95 - health, 0.0, 1.0) * 0.72, 0.03))
	var due := clampi(ceili((SOUND_HEALTH - health) * 10.0), 0, HOLES)
	while holes.size() > due:
		mend()
	while holes.size() < due:
		# Ohne beobachteten Treffer, etwa aus dem Nebel, irgendwo
		open(_struck.pop_back() if _struck else hole_anywhere())


func open(hole: Vector4) -> void:
	_apply("hole_%d" % holes.size(), hole)
	holes.append(hole)


## Schließt das letzte Loch.
func mend() -> void:
	holes.pop_back()
	_apply("hole_%d" % holes.size(), Vector4.ZERO)


## Ruß von 0 bis 1
func blacken(soot: float) -> void:
	if soot != _soot:
		_soot = soot
		_apply(&"soot", soot)


func _apply(property: StringName, value: Variant) -> void:
	for part in _parts:
		part.set_instance_shader_parameter(property, value)
	if property == &"soot":
		for part in _loose:
			part.set_instance_shader_parameter(property, value)


## Offene Löcher in der Welt
func wounds() -> Array[Vector3]:
	var result: Array[Vector3] = []
	for hole in holes:
		if hole.w > 0.0:
			result.append(_parts[0].to_global(Vector3(hole.x, hole.y, hole.z)))
	return result


## Lässt das erste Teil von oben her einstürzen, während `rubble` aus dem Boden wächst.
func collapse(tween: Tween, rubble: MeshInstance3D) -> void:
	include(rubble)
	rubble.position.y = -2.2
	_soot = 0.75
	_apply(&"soot", _soot)
	rubble.set_instance_shader_parameter(&"soot", 0.3)
	var body := _parts[0]
	var fall := func(height: float) -> void: body.set_instance_shader_parameter(&"cut", height)
	tween.tween_method(fall, _height + 1.0, RUIN_HEIGHT, COLLAPSE_SECONDS).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tween.tween_property(rubble, "position:y", 0.0, COLLAPSE_SECONDS * 0.6).set_delay(COLLAPSE_SECONDS * 0.4)


## Liegt sofort in Trümmern, ohne dass jemand den Einsturz sieht.
func level(rubble: MeshInstance3D) -> void:
	include(rubble)
	_soot = 0.75
	_apply(&"soot", _soot)
	rubble.set_instance_shader_parameter(&"soot", 0.3)
	_parts[0].set_instance_shader_parameter(&"cut", RUIN_HEIGHT)


## Aus der Ruine wächst das Bauwerk wieder heraus, bis `share` 1 erreicht. Der Schutt verschwindet dabei, und ist
## es fertig, sieht es aus wie neu.
func regrow(share: float, rubble: MeshInstance3D) -> void:
	while holes:
		mend()
	var is_done := share >= 1.0
	blacken(0.0 if is_done else snappedf(0.75 * (1.0 - share), 0.03))
	# Die Kante der Mauern ist um bis zu drei Meter ungleich.
	_parts[0].set_instance_shader_parameter(&"cut", 1000.0 if is_done else lerpf(RUIN_HEIGHT, _height + 3.0, share))
	rubble.position.y = -2.2 * share
	if is_done:
		_parts.erase(rubble)


## Ein Fahrzeug bricht bei `spot` durch die Mauern. Liefert, ob dort noch etwas stand.
func break_through(spot: Vector3) -> bool:
	if absf(spot.x) > _size.x / 2.0 or absf(spot.z) > _size.y / 2.0:
		return false
	for hole in holes:
		if Vector2(hole.x - spot.x, hole.z - spot.z).length() < 1.6:
			return false
	while holes.size() < HOLES:
		holes.append(Vector4.ZERO)
	holes[_next_gap] = Vector4(spot.x, 1.2, spot.z, 2.7)
	_apply("hole_%d" % _next_gap, holes[_next_gap])
	_next_gap = (_next_gap + 1) % HOLES
	return true
