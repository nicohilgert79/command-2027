# SPDX-License-Identifier: GPL-3.0-or-later
class_name VehicleView
extends EntityView
## Darstellung einer Einheit, hier eines Fahrzeugs. Die Lage gibt allein die Simulation vor.
## Trupps und Fluggeräte sind abgeleitete Klassen.

## So lange bleibt ein Wrack liegen.
const WRECK_SECONDS := 25.0
## So lange brauchen Mast und Antenne zum Ausfahren.
const RIG_SECONDS := 1.8

## Flächen, deren Shader selbst Ruß zeigt.
const SOOTY: Array[StringName] = [&"paint", &"shade", &"light", &"track"]

## Ladung von 0 bis 1, sichtbar an den Kisten auf der Pritsche.
var cargo := 0.0:
	set(value):
		if value != cargo:
			cargo = value
			for i in _crates.size():
				_crates[i].visible = i < roundi(value * _crates.size())

## Steht getarnt, der Gegner sieht sie nur aus der Nähe.
var concealed := false
## So viele Sekunden lang gilt sie noch als in Instandsetzung oder Behandlung.
var mending := 0.0
## Bessert als Pionier von selbst Gebäude aus.
var tends := false
## Verlässt ihren Platz nur auf Befehl.
var holds := false
## Schießt nur auf ausdrücklichen Befehl.
var holds_fire := false
## Steht lange genug, dass Mast, Antenne oder Drohne im Einsatz sind.
var set_up := false
## Ein gegnerischer Störsender unterbricht die Verbindung zur Drohne.
var jammed := false
## Haubitze des Gegners, die nur durch das Artillerieradar bekannt ist.
var located := false
## Aus einem Werk mit Panzerungswerkstatt
var plated := false
## Sitzt in einem Fahrzeug oder Bunker und ist draußen nicht zu sehen.
var aboard := false:
	set(value):
		aboard = value
		visible = not value
		if value:
			selected = false
## Rang, 0 ohne Rang.
var rank := 0

## Geschwindigkeit in m/s, geglättet, und Beschleunigung in m/s².
var speed := 0.0
var pull := 0.0
## Zurückgelegter Weg, damit sich die Ketten drehen.
var travel := 0.0

## Aus dem Modell: Auspuffrohre, Abstand und Breite der Spuren.
var exhausts: Array = []
var exhaust_up := false
var gauge := 0.0
var track_width := 0.0
var tracked := true

## Merkposten für `Effects.drive`.
var breath := randf()
var fume := 0.0
var since_mark := 0.0
var last_mark := Vector3.INF

## Pioniere und Transporter haben keinen Turm.
var _turret: Node3D
var _gun_mesh: MeshInstance3D
var _muzzle: Vector3
## Richtung des Rohrs im System des Turms.
var _aim := Vector3.RIGHT
## Raketen starten senkrecht, der Turm dreht sich nicht.
var _fixed := false
var _crates: Array[MeshInstance3D] = []
var _hull: MeshInstance3D
var _soot := 0.0
## Rückstoß, klingt von 1 auf 0 ab.
var _recoil := 0.0
## Mast oder Antenne aus `ReconFactory.build` und wie weit sie ausgefahren sind, 0 bis 1
var _rig: MeshInstance3D
var _rig_shape := {}
var _raised := 0.0


## Ist dieser Dauerbefehl eingeschaltet: `RtsSimulation.TENDS`, `HOLDS` oder `HOLDS_FIRE`?
func has_habit(habit: int) -> bool:
	match habit:
		RtsSimulation.TENDS:
			return tends
		RtsSimulation.HOLDS:
			return holds
		_:
			return holds_fire


## `model` stammt aus `VehicleFactory.build`, `player` und `type` müssen gesetzt sein.
func setup(model: Dictionary) -> void:
	_hull = _part(model.hull)
	add_child(_hull)
	exhausts = model.get("exhaust", [])
	exhaust_up = model.get("exhaust_up", false)
	gauge = model.get("gauge", 0.0)
	track_width = model.get("track", 0.0)
	tracked = model.get("tracked", true)
	if model.has("turret"):
		_turret = Node3D.new()
		_turret.position = model.mount
		add_child(_turret)
		_gun_mesh = _part(model.turret)
		_turret.add_child(_gun_mesh)
		_muzzle = model.muzzle
		_aim = model.get("aim", Vector3.RIGHT)
		_fixed = model.get("fixed", false)
	if model.has("rig"):
		_rig_shape = model.rig
		_rig = _part(_rig_shape.mesh)
		(_turret if _rig_shape.get("on_turret", false) else self as Node3D).add_child(_rig)
		_show_rig()
	for at: Vector3 in model.get("crates", []):
		var crate := MeshInstance3D.new()
		crate.mesh = StructureFactory.crate()
		crate.position = at
		crate.visible = false
		add_child(crate)
		_crates.append(crate)
	_add_ring()


func _add_ring() -> void:
	var ring := TorusMesh.new()
	ring.inner_radius = type.radius + 0.75
	ring.outer_radius = type.radius + 1.0
	ring.rings = 48
	ring.ring_segments = 4
	_add_marker(ring)
	_marker.scale.y = 0.3


func _ready() -> void:
	set_process(_turret != null or _rig != null)


func _process(delta: float) -> void:
	if _gun_mesh:
		_recoil = move_toward(_recoil, 0.0, delta * 3.0)
		_gun_mesh.position = _aim * -0.3 * _recoil * _recoil
	if _rig:
		_raised = move_toward(_raised, 1.0 if set_up else 0.0, delta / RIG_SECONDS)
		_show_rig()


## Mast und Antenne fahren im Stand aus und schwenken dann hin und her.
func _show_rig() -> void:
	var share := smoothstep(0.0, 1.0, _raised)
	_rig.position = _rig_shape.at + Vector3.UP * _rig_shape.lift * share
	var turn: float = sin(Time.get_ticks_msec() * 0.0005 + get_instance_id() % 7) * _rig_shape.get("sweep", 0.0)
	_rig.rotation = Vector3(0.0, turn * smoothstep(0.8, 1.0, _raised), _rig_shape.get("fold", 0.0) * (1.0 - share))


## Sofort ausgefahren, etwa für Bilder.
func raise_rig() -> void:
	set_up = true
	_raised = 1.0


## Übernimmt die Werte aus `RtsSimulation.unit_poses`. Der Turm dreht sich in der Simulation
## unabhängig von der Wanne, hier hängt er an ihr.
func apply_pose(
	terrain: Terrain, x: float, z: float, hull_rotation: float, turret_rotation: float, delta := 0.0
) -> void:
	var way := Vector2(x - position.x, z - position.z)
	if delta > 0.0 and way.length() < 10.0:
		travel += way.dot(Vector2(cos(hull_rotation), -sin(hull_rotation)))
		_hull.set_instance_shader_parameter("travel", fposmod(travel, 1000.0))
		var before := speed
		speed = lerpf(speed, way.length() / delta, 1.0 - exp(-8.0 * delta))
		pull = lerpf(pull, maxf(speed - before, 0.0) / delta, 1.0 - exp(-5.0 * delta))
	# Die Lage auf dem Boden ergibt sich aus vier Punkten unter den Ecken der Wanne. Über einen Graben
	# fährt sie einfach hinweg.
	var ahead: Vector3 = Vector3(cos(hull_rotation), 0.0, -sin(hull_rotation)) * type.radius * 0.8
	var aside: Vector3 = Vector3(-ahead.z, 0.0, ahead.x) * 0.45
	var front := terrain.natural(x + ahead.x, z + ahead.z)
	var back := terrain.natural(x - ahead.x, z - ahead.z)
	var right := terrain.natural(x + aside.x, z + aside.z)
	var left := terrain.natural(x - aside.x, z - aside.z)
	var forward: Vector3 = (ahead * 2.0 + Vector3.UP * (front - back)).normalized()
	var side: Vector3 = (aside * 2.0 + Vector3.UP * (right - left)).normalized()
	var up := side.cross(forward).normalized()
	transform = Transform3D(Basis(forward, up, forward.cross(up)), Vector3(x, (front + back + left + right) / 4.0, z))
	if _turret and not _fixed:
		_turret.rotation.y = turret_rotation - hull_rotation


## Beschädigte Fahrzeuge verrußen.
func show_damage() -> void:
	var soot := snappedf(clampf(1.0 - health * 1.15, 0.0, 1.0) * 0.6, 0.05)
	if soot != _soot:
		_soot = soot
		_set_soot(soot)


func _set_soot(soot: float) -> void:
	for part in [_hull, _gun_mesh, _rig]:
		if part:
			part.set_instance_shader_parameter("soot", soot)


func recoil() -> void:
	_recoil = 1.0


func muzzle_direction() -> Vector3:
	return _turret.global_basis * _aim


func muzzle_position() -> Vector3:
	return _turret.global_transform * _muzzle


## Abgase, Staub und Spuren seit dem letzten Bild.
func leave_traces(effects: Effects, delta: float) -> void:
	effects.drive(self, delta)


## Zerstörung mit allem, was man davon sieht. Danach räumt sich die Einheit selbst weg.
func perish(effects: Effects) -> void:
	# Kampfpanzer verlieren oft durch ihre Munition den Turm, Transporter brennen aus.
	var kind := "vehicle"
	if type.heavy and randf() < 0.45:
		kind = "ammo"
	elif type.hauls:
		kind = "fuel"
	effects.explosion(position, kind)
	make_wreck(kind == "ammo")
	effects.burn(self, Vector3(-0.5, 1.4, 0.0), 2.0, WRECK_SECONDS * 0.45, WRECK_SECONDS * 0.5)
	var tween := create_tween()
	tween.tween_interval(WRECK_SECONDS)
	tween.tween_property(self, "position:y", position.y - 3.5, 4.0)
	tween.tween_callback(queue_free)


## Ausgebranntes Fahrzeug, das nach der Zerstörung liegen bleibt. `tossed`: Der Turm fliegt weg.
func make_wreck(tossed: bool) -> void:
	_marker.free()
	set_process(false)
	_burn(self, SOOTY)
	_set_soot(1.0)
	if not _turret:
		return
	if not tossed:
		_turret.rotation += Vector3(randf_range(-0.12, 0.12), randf_range(-0.6, 0.6), randf_range(-0.12, 0.12))
		return
	var from := _turret.position
	var landing := Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, 1.0)).normalized() * randf_range(3.5, 7.0)
	landing.y = 0.7
	var peak := randf_range(7.0, 13.0)
	var spin := Vector3(randf_range(-1.0, 1.0), randf_range(-0.6, 0.6), randf_range(-1.0, 1.0)) * TAU
	var resting := Vector3(randf_range(-0.3, 0.3) + (PI if randf() < 0.5 else 0.0), randf() * TAU, randf_range(-0.3, 0.3))
	var fly := func(share: float) -> void:
		_turret.position = from.lerp(landing, share) + Vector3.UP * peak * 4.0 * share * (1.0 - share)
		_turret.rotation = (spin * share).lerp(resting, smoothstep(0.7, 1.0, share))
	create_tween().tween_method(fly, 0.0, 1.0, 1.9)
