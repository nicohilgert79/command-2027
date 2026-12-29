# SPDX-License-Identifier: GPL-3.0-or-later
class_name Portraits
extends SubViewport
## Macht Bilder aller Einheiten und Gebäude für Knöpfe und Anzeigen. Jedes entsteht aus dem Modell
## im Spiel, sobald es das erste Mal gebraucht wird, höchstens eines je Bild.

const PICTURE := Vector2i(384, 288)
## Bilder von Stufen, die weder eine Einheit noch einen Schlag bringen: Modell der Munition oder
## des Bergepanzers nach Kennung der Stufe.
const EXHIBITS: Dictionary[String, String] = {
	"us_armour_1": "m829a4", "us_armour_3": "m88a2", "us_fires_1": "excalibur",
	"eu_armour_1": "dm63", "eu_armour_3": "bueffel", "eu_fires_1": "smart_155",
	"cn_armour_3": "cn_arv", "cn_fires_1": "ws_35",
	"ru_armour_3": "brem_1m", "ru_fires_1": "krasnopol",
}
## Blick von schräg vorne.
const FACING := -0.62
const PITCH := 0.32

var world: WorldView

var _pictures: Dictionary[Vector3i, ImageTexture] = {}
## Offene Aufträge: `picture` und `view`, eine Funktion, die das Modell aufstellt.
var _jobs: Array[Dictionary] = []
var _busy := false
var _flat: Terrain
var _camera := Camera3D.new()
var _ground := MeshInstance3D.new()


func _ready() -> void:
	size = PICTURE
	own_world_3d = true
	msaa_3d = Viewport.MSAA_4X
	render_target_update_mode = UPDATE_DISABLED
	var blank := Image.create_empty(2, 2, false, Image.FORMAT_RGB8)
	_flat = Terrain.new(blank, blank, Vector2(8, 8), 0.0, {seed = 0, relief = 0.0, horizon = 0.0, dunes = 0.0})

	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.36, 0.5, 0.66)
	sky_material.sky_horizon_color = Color(0.8, 0.84, 0.86)
	sky_material.ground_horizon_color = Color(0.6, 0.62, 0.6)
	sky_material.ground_bottom_color = Color(0.36, 0.36, 0.34)
	var environment := Environment.new()
	environment.sky = Sky.new()
	environment.sky.sky_material = sky_material
	environment.background_mode = Environment.BG_SKY
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_energy = 1.7
	environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	environment.tonemap_exposure = 1.45
	environment.adjustment_enabled = true
	environment.adjustment_contrast = 1.15
	environment.adjustment_saturation = 1.15
	environment.fog_enabled = true
	environment.fog_mode = Environment.FOG_MODE_DEPTH
	environment.fog_light_color = Color(0.76, 0.8, 0.82)
	environment.fog_depth_begin = 45.0
	environment.fog_depth_end = 200.0
	_camera.environment = environment
	_camera.fov = 26.0
	add_child(_camera)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, 28, 0)
	sun.light_color = Color(1.0, 0.94, 0.82)
	sun.light_energy = 2.6
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 200.0
	add_child(sun)
	var plane := PlaneMesh.new()
	plane.size = Vector2(900, 900)
	var soil := StandardMaterial3D.new()
	soil.albedo_color = Color(0.5, 0.53, 0.5)
	soil.albedo_texture = preload("res://assets/textures/concrete_c.webp")
	soil.uv1_scale = Vector3.ONE * 90.0
	soil.roughness = 1.0
	plane.material = soil
	_ground.mesh = plane
	add_child(_ground)


## Bild eines Einheitentyps in der Farbe des Spielers.
func unit(kind: int, player := 0) -> Texture2D:
	return _picture(Vector3i(0, kind, player + 100 * Sides.hue(player)), func() -> Node3D:
		var view := world.new_unit_view(kind, player)
		view.raise_rig()
		if view is JetView:
			(view as JetView).lift = 1.0
			view.cargo = 1.0
		view.apply_pose(_flat, 4.0, 4.0, FACING, FACING + 0.3)
		return view)


## Bild eines Gebäudetyps in der Bauweise des Spielers.
func structure(kind: int, player := 0) -> Texture2D:
	return _structure(Vector3i(1 + world.faction_of(player), kind, player + 100 * Sides.hue(player)), -1)


## Dasselbe Gebäude mit dem Ausbau `choice`.
func annex(kind: int, choice: int, player := 0) -> Texture2D:
	return _structure(Vector3i(101 + choice * 100 + world.faction_of(player), kind, player + 100 * Sides.hue(player)), choice)


## Bild eines zivilen Gebäudes
func landmark(kind: int) -> Texture2D:
	return _picture(Vector3i(-3, kind, 0), func() -> Node3D:
		var view := LandmarkView.new()
		view.type = world.landmark_types[kind]
		view.setup("plaster", 0.5)
		view.position = Vector3(4.0, 0.0, 4.0)
		return view)


## Bild eines Hauses in der Bauweise der Landschaft
func house(kind: int, form: String, style: String) -> Texture2D:
	return _picture(Vector3i(-4, kind, hash(form + style)), func() -> Node3D:
		var chance := RandomNumberGenerator.new()
		var size := Vector2(28.0, 16.0) if form in Town.LANDMARKS.values() else Vector2.ZERO
		var view := House.new(form, style, size, chance)
		view.position = Vector3(4.0, 0.0, 4.0)
		view.rotation.y = 0.5
		return view)


func _structure(key: Vector3i, choice: int) -> Texture2D:
	return _picture(key, func() -> Node3D:
		var view := world.new_structure_view(key.y, key.z % 100)
		view.apply({health = 1.0, built = 1.0, annex = 1.0 if choice >= 0 else -1.0, annex_choice = choice, gun = 0.5, visible = true, queue = PackedInt32Array()})
		view.position = Vector3(4.0, 0.0, 4.0)
		view.rotation.y = 0.5
		return view)


## Bild des Geschosses, mit dem ein Schlag geführt wird.
func missile(weapon: int) -> Texture2D:
	return _picture(Vector3i(-1, weapon, 0), func() -> Node3D: return _exhibit(world.missile_model(weapon).mesh, true))


## Bild einer Stufe aus `RtsSimulation.upgrade_types`: das Geschoss, die freigegebene Einheit, das
## Ausstellungsstück oder die Einheit, die besser wird.
func upgrade(of: Dictionary) -> Texture2D:
	if of.strike >= 0:
		return missile(of.strike)
	if not of.unlocks.is_empty():
		return unit(of.unlocks[0])
	if not EXHIBITS.has(of.id):
		return unit(of.improves)
	var id := EXHIBITS[of.id]
	return _picture(Vector3i(-2, hash(id), 0), func() -> Node3D:
		if MissileFactory.has(id):
			return _exhibit(MissileFactory.build(id).mesh, true)
		return _exhibit(VehicleFactory.build(id, world.unit_types[of.improves].faction).hull, false))


## Ein einzelnes Modell, bei `aloft` in der Luft.
func _exhibit(mesh: Mesh, aloft: bool) -> Node3D:
	var view := MeshInstance3D.new()
	view.mesh = mesh
	view.rotation = Vector3(0.0, FACING, 0.12 if aloft else 0.0)
	view.position = Vector3(4.0, 0.0, 4.0)
	view.set_meta("aloft", aloft)
	return view


func _picture(key: Vector3i, view: Callable) -> Texture2D:
	if not _pictures.has(key):
		var blank := Image.create_empty(PICTURE.x, PICTURE.y, true, Image.FORMAT_RGBA8)
		_pictures[key] = ImageTexture.create_from_image(blank)
		_jobs.append({picture = _pictures[key], view = view})
		# Ohne Grafik, etwa bei den Tests, bleiben die Bilder leer.
		if not _busy and DisplayServer.get_name() != "headless":
			_work()
	return _pictures[key]


func _work() -> void:
	_busy = true
	while not _jobs.is_empty():
		var job: Dictionary = _jobs.pop_front()
		var view: Node3D = job.view.call()
		add_child(view)
		_aim_at(view)
		render_target_update_mode = UPDATE_ONCE
		await RenderingServer.frame_post_draw
		var image := get_texture().get_image()
		view.free()
		if image:
			image.convert(Image.FORMAT_RGBA8)
			image.generate_mipmaps()
			(job.picture as ImageTexture).set_image(image)
	_busy = false


## Stellt die Kamera so, dass das Modell das Bild füllt.
func _aim_at(view: Node3D) -> void:
	var bounds := AABB()
	for mesh: VisualInstance3D in [view] if view is VisualInstance3D else view.find_children("*", "VisualInstance3D", true, false):
		if mesh.visible and not mesh is MultiMeshInstance3D and not view is SquadView:
			var box := mesh.global_transform * mesh.get_aabb()
			bounds = box if bounds.size == Vector3.ZERO else bounds.merge(box)
	if bounds.size == Vector3.ZERO:
		# Trupps bestehen nur aus MultiMeshes, deren Grenzen zu großzügig sind.
		var height := 3.5 if view is SquadView and view.type.category == "drone_team" else 2.1
		bounds = AABB(view.position + Vector3(-1.9, 0.0, -1.9), Vector3(3.8, height, 3.8))
	var flies: bool = view is AircraftView or view.get_meta("aloft", false)
	_ground.visible = not flies
	var pitch := 0.12 if flies else PITCH
	if view is StructureView and view.type.form == "trench":
		# Sonst verdeckt der Erdwall, was darin ist.
		pitch = 0.85
	var middle := bounds.get_center()
	var back := Vector3(0.0, sin(pitch), cos(pitch))
	# Lange Rohre und Rotoren dürfen angeschnitten sein.
	# Einzelne Geschosse sind ganz zu sehen, von breiten Drohnen vor allem der Rumpf.
	var cut := 0.84
	if view.get_meta("aloft", false):
		cut = 1.12
	elif flies:
		cut = 0.55 if view.is_drone else 0.75
	var width := minf(bounds.size.x, bounds.size.z * 1.5 + 2.0) * cut
	var half := deg_to_rad(_camera.fov / 2.0)
	var distance := maxf(width / 2.0 / (tan(half) * PICTURE.x / PICTURE.y), bounds.size.y * 0.72 / tan(half))
	_camera.position = middle + back * (distance + bounds.size.z * 0.3)
	_camera.look_at(middle)
