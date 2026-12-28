# SPDX-License-Identifier: GPL-3.0-or-later
class_name SupplyDrop
extends Node3D
## Kisten, die an Fallschirmen aus einem Transportflugzeug zur Abwurfzone sinken. Dort liegen sie
## noch kurz, bis sie weggeräumt sind.

const CANOPY_RADIUS := 2.6
const LINES := 4.2
const LYING_SECONDS := 7.0
## So viel später als die vorige geht jede Kiste von Bord.
const DELAY := 0.28

static var _canopy: ArrayMesh
static var _cords: ArrayMesh

var _from: Vector3
var _seconds: float
var _age := 0.0
## Je Last `node`, `canopy`, `target` und ihr Versatz `delay`.
var _loads: Array[Dictionary] = []


## Die Kisten verlassen das Flugzeug bei `from`, fliegen mit `velocity` noch ein Stück mit und landen
## nach `seconds` rund um `target`.
func _init(from: Vector3, velocity: Vector3, target: Vector3, seconds: float) -> void:
	_from = from
	_seconds = seconds
	for i in 5:
		var node := Node3D.new()
		var crate := MeshInstance3D.new()
		crate.mesh = StructureFactory.crate()
		crate.scale = Vector3.ONE * 1.35
		node.add_child(crate)
		var canopy := Node3D.new()
		for mesh: ArrayMesh in [_canopy_mesh(), _cord_mesh()]:
			var part := MeshInstance3D.new()
			part.mesh = mesh
			canopy.add_child(part)
		canopy.position.y = 1.4
		node.add_child(canopy)
		node.position = from
		node.visible = false
		add_child(node)
		var spread := Vector3.RIGHT.rotated(Vector3.UP, i * 2.4) * (1.2 + i * 1.1)
		_loads.append({node = node, canopy = canopy, target = target + spread + Vector3.UP * 0.25, delay = i * DELAY, start = velocity * i * DELAY, sway = randf() * TAU})


func _process(delta: float) -> void:
	_age += delta
	for item in _loads:
		var node: Node3D = item.node
		var canopy: Node3D = item.canopy
		var share: float = clampf((_age - item.delay) / (_seconds - item.delay), 0.0, 1.0)
		node.visible = _age >= item.delay
		# Erst nimmt sie der Fahrtwind mit, dann sinkt sie fast senkrecht.
		var start: Vector3 = _from + item.start
		var at := start.lerp(item.target, 1.0 - pow(1.0 - share, 2.4))
		at.y = lerpf(start.y, item.target.y, share)
		node.position = at
		var opened := smoothstep(0.03, 0.16, share)
		var swing := (1.0 - share) * 0.16
		node.rotation = Vector3(sin(_age * 1.7 + item.sway) * swing, item.sway, cos(_age * 1.3 + item.sway) * swing)
		if share < 1.0:
			canopy.scale = Vector3(lerpf(0.15, 1.0, opened), lerpf(0.4, 1.0, opened), lerpf(0.15, 1.0, opened))
		else:
			# Am Boden fällt der Schirm in sich zusammen.
			canopy.scale = canopy.scale.lerp(Vector3(1.1, 0.02, 1.1), 1.0 - exp(-3.0 * delta))
			canopy.rotation.z = lerpf(canopy.rotation.z, 0.5, 1.0 - exp(-2.0 * delta))
	if _age > _seconds + LYING_SECONDS:
		position.y -= delta * 1.2
	if _age > _seconds + LYING_SECONDS + 2.5:
		queue_free()


## Halbe Kugel aus abwechselnd hellen und dunklen Bahnen.
static func _canopy_mesh() -> ArrayMesh:
	if _canopy:
		return _canopy
	const GORES := 16
	const RINGS := 6
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var point := func(ring: int, gore: int) -> Vector3:
		var rise := lerpf(0.06, 1.75, ring / float(RINGS))
		var turn := gore * TAU / GORES
		return Vector3(cos(turn) * sin(rise), cos(rise) * 0.72, sin(turn) * sin(rise)) * CANOPY_RADIUS + Vector3.UP * LINES
	for ring in RINGS:
		for gore in GORES:
			tool.set_color(Color(0.62, 0.6, 0.5) if gore % 2 else Color(0.42, 0.44, 0.33))
			for corner: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 0), Vector2i(1, 1), Vector2i(0, 1)]:
				var at: Vector3 = point.call(ring + corner.x, gore + corner.y)
				tool.set_normal((at - Vector3.UP * LINES * 0.85).normalized())
				tool.add_vertex(at)
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.roughness = 0.95
	# Die Sonne scheint durch den Stoff.
	material.backlight_enabled = true
	material.backlight = Color(0.3, 0.3, 0.24)
	_canopy = tool.commit()
	_canopy.surface_set_material(0, material)
	return _canopy


static func _cord_mesh() -> ArrayMesh:
	if _cords:
		return _cords
	var kit := MeshKit.new()
	for i in 8:
		var turn := i * TAU / 8.0
		kit.pipe(&"cord", 0.025, [Vector3(cos(turn) * 0.3, 0.0, sin(turn) * 0.3), Vector3(cos(turn) * CANOPY_RADIUS * 0.97, LINES - 0.3, sin(turn) * CANOPY_RADIUS * 0.97)], 4)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.5, 0.49, 0.42)
	_cords = kit.finish({&"cord": material})
	return _cords
