# SPDX-License-Identifier: GPL-3.0-or-later
class_name SquadView
extends VehicleView
## Darstellung eines Trupps zu Fuß. Die Simulation kennt nur seine Mitte. Hier läuft jeder Soldat
## für sich an seinen Platz, geht im Gefecht in Deckung oder auf den Boden, lädt nach und gibt
## Handzeichen. Je nach Zustand stehen noch entsprechend viele. Die Glieder bewegt `soldier.gdshader`.

## So viel schneller als sein Trupp läuft höchstens, wer zurückliegt.
const CATCH_UP := 4.0
const FALL_SECONDS := 0.55
## So lange liegt ein Gefallener, bevor er im Boden versinkt.
const REST_SECONDS := 30.0
const SINK_SECONDS := 10.0
## So lange bleibt der Trupp nach dem letzten Schuss gefechtsbereit.
const ALERT_SECONDS := 4.0
## So lange bleiben alle liegen, wenn in der Nähe etwas eingeschlagen ist.
const PINNED_SECONDS := 3.5
## Erst wenn er so lange steht, sichert ein Trupp nach allen Seiten, und einige knien sich hin.
const WATCH_AFTER := 2.5
const SETTLE_AFTER := 7.0
## Drohnen am Boden sind so groß neben den Soldaten, im Flug größer, damit man sie erkennt.
const SPARE_SCALE := 0.55
## Werte je Soldat im Puffer des MultiMesh: zwölf für die Lage, vier für den Shader
const STRIDE := 16

## Handlungen, die Zahlen kennt auch der Shader.
enum Deed { NONE, KICK, RELOAD, HALT, ADVANCE, POINT }
const DEED_SECONDS: Array[float] = [0.0, 0.18, 2.6, 1.3, 1.7, 1.2]

## Haltung je Platz: 0 steht, 1 kniet, 2 liegt
const FIGHTING: Array[float] = [1.0, 2.0, 2.0, 1.0, 2.0, 1.0, 2.0]
const HIDING: Array[float] = [1.0, 2.0, 2.0, 1.0, 1.0, 2.0, 2.0]
const RESTING: Array[float] = [0.0, 1.0, 0.0, 0.0, 1.0, 0.0, 1.0]


## Ein Soldat auf der Karte
class Soldier:
	var role := ""
	var hold := SoldierFactory.Hold.RIFLE
	var place := Vector2.INF
	var goal := Vector2.INF
	var facing := 0.0
	## Schritte, siehe `soldier.gdshader`
	var phase := randf() * TAU
	var stride := 0.0
	## 0 steht, 1 kniet, 2 liegt
	var posture := 0.0
	## Wie weit die Waffe im Anschlag ist
	var raised := 0.0
	var deed := Deed.NONE
	## Fortschritt der Handlung bis 1, vorher negativ, wenn sie noch warten muss
	var progress := 0.0
	var shots := 0
	## Seit wann er liegt, 0 solange er lebt
	var fallen := 0.0
	## Wohin er gefallen ist und in welcher Haltung er liegt
	var fall := Vector2.ZERO
	var pose := 0
	## Noch auf dem Weg vom Lazarett zu seinem Trupp
	var returning := false
	## Platz in Deckung mit ihrer Höhe, 0 ohne
	var cover := Vector3.ZERO
	var jitter := Vector2(randf_range(-0.35, 0.35), randf_range(-0.35, 0.35))
	## Niemand ist genau gleich groß und breit.
	var size := Vector3.ONE
	## Seit dem letzten Bild anders
	var changed := true

	func begin(what: Deed, wait := 0.0) -> void:
		deed = what
		progress = -wait / DEED_SECONDS[what]


static var _materials: Dictionary[Vector2i, ShaderMaterial] = {}

var _model := {}
var _soldiers: Array[Soldier] = []
var _crowd: MultiMeshInstance3D
var _buffer := PackedFloat32Array()
var _terrain: Terrain
## Letzter Treffer: Seine Wucht wirft um, wer dabei fällt. Ohne einen kippt jeder nach hinten.
var _blow := Vector2.ZERO
var _burst := Vector2.INF
var _alert := 0.0
var _pinned := 0.0
var _shooter := 0
## Richtung der Waffen
var _bearing := 0.0
var _heading := 0.0
## Kämpft er, bewegt er sich, und seit wann nicht mehr
var _engaged := false
var _moving := false
var _rest := 0.0
var _march := 0.0
var _pace := 0.0
var _before := Vector2.INF
## Wer als Nächster eine Deckung sucht, und wo der Gegner bei der Suche stand
var _seeker := 0
var _threat := Vector2.ZERO
## Ändert sich nichts mehr, wird auch nichts neu berechnet.
var _is_settled := false
var _waited := 0.0
## Die Plätze der Soldaten sind neu zu bestimmen, spätestens nach einer Sekunde.
var _is_stale := true
var _since_goals := 0.0
var _inputs := Vector4.INF
var _flags := 0
## Graben, in dem er steht, sonst leer
var _trench := PackedVector2Array()
## Ortschaften, deren Häusern die Soldaten ausweichen. Für die Regeln stehen sie einfach darin.
var town: Town
## Gräben, in denen sie hintereinander gehen
var trenches: TrenchNet
## Findet im Gefecht Bäume, Felsen und Mauern.
var cover: Cover
## Dächer, über denen ihre Drohne bleibt
var skyline: Skyline:
	set(value):
		skyline = value
		if _drone:
			_drone.skyline = value
## Von hier laufen genesene Soldaten herbei. Ohne Lazarett stehen sie auf, wo sie liegen.
var refuge := Vector2.INF
## Drohne, die über einem stehenden Drohnentrupp schwebt
var _drone: TeamDrone
## Startklare Angriffsdrohnen, die neben ihrem Trupp am Boden liegen
var _spares: Array[MeshInstance3D] = []


func setup(model: Dictionary) -> void:
	_model = model
	var key := Vector2i(type.faction, Sides.hue(player))
	if not _materials.has(key):
		_materials[key] = SquadFactory.material(type.faction, Sides.color(player))
	for i: int in model.roles.size():
		var soldier := Soldier.new()
		soldier.role = model.roles[i]
		soldier.hold = SoldierFactory.hold_of(soldier.role)
		var tall := randf_range(0.945, 1.05)
		var broad := tall * randf_range(0.96, 1.06)
		soldier.size = Vector3(broad, tall, broad) * SquadFactory.SCALE
		_soldiers.append(soldier)
	_buffer.resize(_soldiers.size() * STRIDE)
	_crowd = MultiMeshInstance3D.new()
	_crowd.multimesh = MultiMesh.new()
	_crowd.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_crowd.multimesh.use_custom_data = true
	_crowd.multimesh.mesh = model.mesh
	_crowd.multimesh.instance_count = _soldiers.size()
	_crowd.material_override = _materials[key]
	_crowd.set_instance_shader_parameter("holds", SoldierFactory.holds(model.roles))
	_crowd.set_instance_shader_parameter("seed", randf())
	_set_reach(11.0)
	add_child(_crowd)
	if model.has("drone"):
		_drone = TeamDrone.new()
		_drone.setup(model.drone, _part)
		add_child(_drone)
	if model.has("spares"):
		for i: int in type.drones:
			var spare := MeshInstance3D.new()
			spare.mesh = model.spares
			spare.scale = Vector3.ONE * SPARE_SCALE
			spare.visible = false
			add_child(spare)
			_spares.append(spare)
	_add_ring()


func _ready() -> void:
	pass


## Auf Bildern schwebt die Drohne dicht über dem Trupp, und alle zeigen, was sie können.
func raise_rig() -> void:
	set_up = true
	if _drone:
		_drone.pose(2.9)
	cargo = 1.0
	for i in _soldiers.size():
		_soldiers[i].raised = 1.0 if _model.has("gunner") or i % 3 != 0 else 0.0
		_soldiers[i].posture = 1.0 if i % 3 == 1 or _model.has("gunner") and i == 0 else 0.0
	_is_stale = true


func _process(_delta: float) -> void:
	set_process(false)


func apply_pose(
	terrain: Terrain, x: float, z: float, hull_rotation: float, turret_rotation: float, delta := 0.0
) -> void:
	_terrain = terrain
	var here := Vector2(x, z)
	position = Vector3(x, terrain.at(x, z), z)
	if _drone:
		_drone.is_up = set_up and not aboard and not jammed
	for i in _spares.size():
		_lay_out(i, hull_rotation)
	if aboard:
		# Beim Aussteigen kommen alle aus derselben Tür.
		for soldier in _soldiers:
			soldier.place = here + soldier.jitter
		_before = here
		_is_stale = true
		return
	_bearing = turret_rotation
	_observe(here, hull_rotation, delta)
	var standing := maxi(ceili(health * _soldiers.size()), 1)
	_waited += delta
	var inputs := Vector4(x, z, hull_rotation, turret_rotation)
	var flags := standing | int(_engaged) << 8 | int(concealed) << 9 | int(set_up) << 10
	if inputs != _inputs or flags != _flags:
		_is_stale = true
	elif _is_settled and _waited < 1.0:
		return
	_inputs = inputs
	_flags = flags
	delta = _waited
	_waited = 0.0
	_is_settled = _rest > SETTLE_AFTER and not _engaged and _pinned == 0.0
	_since_goals += delta
	if _is_stale or _since_goals > 1.0:
		_trench = trenches.leg_at(here) if trenches else PackedVector2Array()
	if _engaged and not _moving and not _trench:
		_seek_cover(here)
	var is_stale := _is_stale or _since_goals > 1.0
	if is_stale:
		_since_goals = 0.0
	_is_stale = false
	var is_changed := is_stale
	for i in _soldiers.size():
		var soldier := _soldiers[i]
		if is_stale:
			soldier.goal = _goal(i, soldier, here, hull_rotation)
			soldier.changed = true
		if soldier.place == Vector2.INF:
			soldier.place = soldier.goal
			soldier.facing = hull_rotation
		if i >= standing:
			if soldier.fallen == 0.0:
				_knock_down(soldier)
			soldier.fallen += delta
			soldier.returning = false
			if soldier.fallen < FALL_SECONDS * 1.2 or soldier.fallen > REST_SECONDS and soldier.fallen < REST_SECONDS + SINK_SECONDS:
				soldier.changed = true
		elif soldier.fallen > 0.0:
			_stand_up(soldier)
		else:
			_act(i, soldier, delta)
			_walk(i, soldier, hull_rotation, delta)
		if soldier.changed:
			_write(i, soldier)
			soldier.changed = false
			is_changed = true
	if is_changed:
		_crowd.multimesh.buffer = _buffer
		_is_settled = false
	_blow = Vector2.ZERO
	_burst = Vector2.INF


## Was der Trupp als Ganzes tut, und welche Handzeichen sein Führer deshalb gibt.
func _observe(here: Vector2, hull_rotation: float, delta: float) -> void:
	if delta == 0.0:
		return
	var moved := here - _before if _before != Vector2.INF else Vector2.ZERO
	_before = here
	if moved.length() < 10.0:
		_pace = lerpf(_pace, moved.length() / delta, 1.0 - exp(-10.0 * delta))
	_alert = maxf(_alert - delta, 0.0)
	_pinned = maxf(_pinned - delta, 0.0)
	var was_engaged := _engaged
	# Wer steht und die Waffe dreht, zielt. Unterwegs hinkt sie nur der Richtung des Trupps hinterher.
	var is_aiming := absf(angle_difference(hull_rotation, _bearing)) > 0.06 and (_engaged or not _moving and is_equal_approx(hull_rotation, _heading))
	_heading = hull_rotation
	_engaged = _alert > 0.0 or is_aiming
	var was_moving := _moving
	_moving = _pace > (0.3 if _moving else 0.8)
	var leader := _soldiers[0]
	var can_signal := leader.role == "leader" and leader.deed == Deed.NONE and leader.fallen == 0.0 and leader.raised < 0.1
	if _moving:
		if not was_moving:
			_take_leave()
			if can_signal and not _engaged and _rest > WATCH_AFTER:
				leader.begin(Deed.ADVANCE)
			_march = 0.0
		_march += delta
		_rest = 0.0
	else:
		if was_moving and can_signal and not _engaged and _march > 2.0:
			leader.begin(Deed.HALT)
		_rest += delta
	if _engaged and not was_engaged:
		_seeker = 0
		if can_signal:
			leader.begin(Deed.POINT)
	elif was_engaged and not _engaged:
		_take_leave()
		_rest = 0.0
		# Nach dem Gefecht laden alle nach, die geschossen haben.
		for soldier in _soldiers:
			if soldier.shots > 1 and soldier.deed == Deed.NONE and soldier.hold == SoldierFactory.Hold.RIFLE:
				soldier.begin(Deed.RELOAD, randf_range(0.2, 2.5))


## Alle verlassen ihre Deckung.
func _take_leave() -> void:
	_is_stale = true
	for soldier in _soldiers:
		soldier.cover = Vector3.ZERO
	_seeker = 0


## In jedem Bild sucht nur einer, das genügt und kostet kaum etwas.
func _seek_cover(here: Vector2) -> void:
	var threat := Vector2.from_angle(-_bearing)
	if threat.dot(_threat) < 0.6:
		_threat = threat
		_take_leave()
	if not cover or _seeker >= _soldiers.size() or _rest < 0.4:
		return
	var soldier := _soldiers[_seeker]
	_seeker += 1
	if soldier.fallen > 0.0 or soldier.returning:
		return
	var taken := PackedVector2Array()
	for other in _soldiers:
		if other != soldier and other.fallen == 0.0:
			taken.append(Vector2(other.cover.x, other.cover.y) if other.cover.z > 0.0 else other.place)
	var found := cover.find(soldier.place, _threat, taken)
	if found.z > 0.0 and here.distance_to(Vector2(found.x, found.y)) < 8.0:
		soldier.cover = found
		soldier.goal = Vector2(found.x, found.y)


func _goal(i: int, soldier: Soldier, here: Vector2, hull_rotation: float) -> Vector2:
	if _trench:
		return trenches.place(here, _trench, i, _soldiers.size())
	if soldier.cover.z > 0.0:
		return Vector2(soldier.cover.x, soldier.cover.y)
	var slots: Array[Vector2] = _model.slots
	if _moving and not _engaged and _model.has("column"):
		slots = _model.column
	var goal := here + (slots[i] + soldier.jitter).rotated(-hull_rotation)
	return town.outside(goal) if town else goal


## Legt eine startklare Drohne neben den Trupp, solange er steht.
func _lay_out(i: int, turn: float) -> void:
	var spare := _spares[i]
	spare.visible = set_up and not aboard and i < roundi(cargo * _spares.size())
	if spare.visible:
		var at := Vector2(-0.3 + 1.15 * i, 1.9 - 0.25 * (i % 2)).rotated(-turn)
		var ground := _terrain.at(position.x + at.x, position.z + at.y) + 0.17
		spare.position = Vector3(at.x, ground - position.y, at.y)
		spare.rotation.y = turn + 0.2 * (i - 1)


## Eine Kugel traf in Richtung `way`, oder am Ort `burst` ist etwas explodiert.
func hit_from(way: Vector2, burst := Vector2.INF) -> void:
	_blow = way
	_burst = burst
	_alert = maxf(_alert, 1.5)
	_is_settled = false
	if burst != Vector2.INF:
		_pinned = PINNED_SECONDS


## Bestimmt, wohin der Soldat fällt: vom Einschlag weg, eine Explosion wirft ihn auch ein Stück. Die
## Seite, mit der er aufkommt, folgt aus seiner Blickrichtung.
func _knock_down(soldier: Soldier) -> void:
	var facing := Vector2.from_angle(-soldier.facing)
	soldier.deed = Deed.NONE
	soldier.fallen = 0.001
	if soldier.posture > 1.3:
		# Wer schon liegt, bleibt liegen. Gedreht wird um die Füße, die sind hinter ihm.
		soldier.pose = 2 + randi() % 2
		soldier.fall = facing * 0.05
		soldier.place -= facing * 1.3
		soldier.fallen = FALL_SECONDS
		soldier.posture = 0.0
		return
	var way := -facing
	if _burst != Vector2.INF and _burst.distance_to(soldier.place) > 0.2:
		way = _burst.direction_to(soldier.place)
	elif _blow:
		way = _blow.normalized()
	way = way.rotated(randf_range(-0.45, 0.45))
	var ahead := facing.dot(way)
	var turned := 0.0
	if ahead < -0.55:
		soldier.pose = randi() % 2
		turned = PI
	elif ahead > 0.45:
		soldier.pose = 2 + randi() % 2
	else:
		soldier.pose = 4
		turned = PI / 2.0 if facing.cross(way) < 0.0 else -PI / 2.0
	soldier.fall = way * (randf_range(0.5, 1.6) if _burst != Vector2.INF else 0.2)
	soldier.facing = -way.angle() + turned
	# Wer kniet, hat es nicht so weit.
	soldier.fallen += FALL_SECONDS * 0.4 * soldier.posture
	soldier.posture = 0.0


func _stand_up(soldier: Soldier) -> void:
	soldier.changed = true
	soldier.fallen = 0.0
	soldier.shots = 0
	soldier.raised = 0.0
	soldier.posture = 0.0
	if refuge != Vector2.INF:
		soldier.place = refuge + soldier.jitter * 6.0
		soldier.returning = true
		_set_reach(refuge.distance_to(soldier.goal) + 12.0)


## Hände und Haltung
func _act(i: int, soldier: Soldier, delta: float) -> void:
	if soldier.deed != Deed.NONE:
		soldier.changed = true
		soldier.progress += delta / DEED_SECONDS[soldier.deed]
		if soldier.progress >= 1.0:
			if soldier.deed == Deed.RELOAD:
				soldier.shots = 0
			soldier.deed = Deed.NONE
	elif soldier.shots >= _magazine(i, soldier):
		soldier.begin(Deed.RELOAD, 0.3)
	var wanted := 0.0
	if soldier.hold == SoldierFactory.Hold.PAD:
		wanted = 1.0 if set_up else 0.0
	elif _engaged:
		wanted = 0.5 if soldier.stride > 0.3 else 1.0
	elif soldier.deed == Deed.RELOAD and soldier.progress > 0.0:
		wanted = 1.0
	if soldier.raised != wanted:
		soldier.raised = move_toward(soldier.raised, wanted, delta * 3.5)
		soldier.changed = true


## So oft schießt er, bis er nachladen muss.
func _magazine(i: int, soldier: Soldier) -> int:
	match soldier.role:
		"launcher": return 1
		"pilot", "fpv": return 1 << 30
		"gunner": return 12
	return 4 + i % 3


func _wanted_posture(i: int, soldier: Soldier) -> float:
	if _pinned > 0.0:
		return 2.0 if soldier.hold != SoldierFactory.Hold.TUBE else 1.0
	if _model.has("gunner") and (_engaged or set_up):
		return 1.0 if i != _soldiers.size() - 1 or i == 1 and _drone else 2.0
	if _engaged:
		if _rest < 0.9:
			return 0.0
		if soldier.cover.z >= 1.5:
			return 0.0 if i % 3 == 0 and soldier.deed != Deed.RELOAD else 1.0
		if soldier.cover.z > 0.0:
			return 1.0
		return FIGHTING[i]
	if _rest < WATCH_AFTER:
		return 0.0
	if concealed:
		return HIDING[i]
	return RESTING[i] if _rest > SETTLE_AFTER - 1.0 else 0.0


func _walk(i: int, soldier: Soldier, hull_rotation: float, delta: float) -> void:
	var way := soldier.goal - soldier.place
	var far := way.length()
	# Kleine Abweichungen gleicht niemand aus, sonst trippeln alle auf der Stelle.
	var walking := far > (0.15 if soldier.stride > 0.1 else 0.5)
	if walking or soldier.stride > 0.0:
		_stride_along(soldier, way, far, walking, delta)
	var wanted := hull_rotation
	if soldier.stride > 0.15 and walking:
		wanted = -way.angle()
	elif _engaged:
		wanted = _bearing
	elif _rest > WATCH_AFTER and not _trench and not _model.has("gunner"):
		# Rundumsicherung: Jeder schaut nach außen.
		wanted = hull_rotation - (_model.slots[i] as Vector2).angle() * 0.85
	if absf(angle_difference(soldier.facing, wanted)) > 0.001:
		soldier.facing = rotate_toward(soldier.facing, wanted, delta * (8.0 - 2.8 * soldier.posture))
		soldier.changed = true
	var posture := 0.0 if walking or _trench or soldier.returning else _wanted_posture(i, soldier)
	if soldier.posture != posture:
		soldier.posture = move_toward(soldier.posture, posture, delta * 2.4)
		soldier.changed = true


## Ein Stück des Wegs `way` zu seinem Platz, der `far` Meter lang ist. Ohne `walking` kommt er zum Stehen.
func _stride_along(soldier: Soldier, way: Vector2, far: float, walking: bool, delta: float) -> void:
	soldier.changed = true
	var step := way.limit_length((_pace + 0.8 + minf(far * 2.0, CATCH_UP)) * delta * (1.0 - 0.5 * minf(soldier.posture, 1.9)))
	if soldier.returning:
		if far < 1.5:
			soldier.returning = false
			if not _soldiers.any(func(other: Soldier) -> bool: return other.returning):
				_set_reach(11.0)
	elif far > 14.0:
		step = way
	elif not walking:
		step = Vector2.ZERO
	soldier.place += step
	if town and step:
		soldier.place = town.outside(soldier.place)
	var pace := step.length() / maxf(delta, 0.001)
	# Je weiter der Schritt, desto weniger davon. So bleibt der Fuß am Boden stehen.
	var reach := 0.36 * smoothstep(0.0, 0.3, soldier.stride) + 0.24 * smoothstep(0.4, 1.0, soldier.stride)
	soldier.phase = fposmod(soldier.phase + step.length() / (maxf(reach, 0.22) * 1.06), TAU)
	soldier.stride = move_toward(soldier.stride, clampf(pace / 5.0, 0.0, 1.0), delta * 4.0)


## So weit um die Mitte des Trupps herum sind Soldaten zu zeichnen.
func _set_reach(reach: float) -> void:
	_crowd.multimesh.custom_aabb = AABB(Vector3(-reach, -4.0 - reach * 0.2, -reach), Vector3(reach * 2.0, 9.0 + reach * 0.4, reach * 2.0))


func _write(i: int, soldier: Soldier) -> void:
	if soldier.fallen > 0.0:
		_write_fallen(i, soldier)
		return
	var at := soldier.place
	var turn := Basis(Vector3.UP, soldier.facing)
	if soldier.posture > 1.0:
		# Wer liegt, liegt auf dem Hang.
		var ahead := Vector2.from_angle(-soldier.facing)
		var rise := _terrain.at(at.x + ahead.x * 0.8, at.y + ahead.y * 0.8) - _terrain.at(at.x - ahead.x * 1.1, at.y - ahead.y * 1.1)
		turn *= Basis(Vector3.BACK, atan2(rise, 1.9) * (soldier.posture - 1.0))
	var hands := soldier.raised
	if soldier.deed != Deed.NONE and soldier.progress >= 0.0:
		# Der Rückstoß lässt nach, alles andere schreitet voran.
		hands = soldier.deed + clampf(1.0 - soldier.progress if soldier.deed == Deed.KICK else soldier.progress, 0.001, 0.999)
	_store(i, turn * Basis.from_scale(soldier.size), Vector3(at.x, _terrain.at(at.x, at.y), at.y), Color(soldier.phase, soldier.stride, soldier.posture, hands))


## Kippt starr um und winkelt dabei die Glieder an, das macht der Shader.
func _write_fallen(i: int, soldier: Soldier) -> void:
	var share := minf(soldier.fallen / FALL_SECONDS, 1.0)
	var fallen := share * share
	var way := soldier.fall.normalized()
	var at := soldier.place + soldier.fall * share
	var ground := _terrain.at(at.x, at.y)
	# Er liegt auf dem Hang, nicht darin.
	var slope := atan2(_terrain.at(at.x + way.x * 1.8, at.y + way.y * 1.8) - ground, 1.8)
	var axis := Vector3.UP.cross(Vector3(way.x, 0.0, way.y))
	var turn := Basis(axis, fallen * (PI / 2.0 - slope)) * Basis(Vector3.UP, soldier.facing)
	var hop := sin(share * PI) * soldier.fall.length() * 0.4
	var sunk := clampf(soldier.fallen - REST_SECONDS, 0.0, SINK_SECONDS) * 0.1
	var rise := (0.24 if soldier.pose == 4 else 0.19) * fallen + hop - sunk
	_store(i, turn * Basis.from_scale(soldier.size), Vector3(at.x, ground + rise, at.y), Color(0.0, -maxf(fallen, 0.001), soldier.pose, 0.0))


func _store(i: int, turn: Basis, at: Vector3, values: Color) -> void:
	var from := i * STRIDE
	at -= position
	for row in 3:
		_buffer[from + row * 4] = turn.x[row]
		_buffer[from + row * 4 + 1] = turn.y[row]
		_buffer[from + row * 4 + 2] = turn.z[row]
		_buffer[from + row * 4 + 3] = at[row]
	_buffer[from + 12] = values.r
	_buffer[from + 13] = values.g
	_buffer[from + 14] = values.b
	_buffer[from + 15] = values.a


func recoil() -> void:
	_alert = ALERT_SECONDS
	_is_settled = false
	_shooter = 0 if _model.has("gunner") else _next_shooter()
	var soldier := _soldiers[_shooter]
	soldier.shots += 1
	if soldier.stride < 0.3:
		soldier.facing = _bearing
	if soldier.hold != SoldierFactory.Hold.PAD:
		soldier.raised = 1.0
		soldier.begin(Deed.KICK)


## Reihum schießt, wer steht und nicht gerade nachlädt.
func _next_shooter() -> int:
	var standing := maxi(ceili(health * _soldiers.size()), 1)
	for step in range(1, standing + 1):
		var next := (_shooter + step) % standing
		if _soldiers[next].deed != Deed.RELOAD and not _soldiers[next].returning:
			return next
	return (_shooter + 1) % standing


func muzzle_direction() -> Vector3:
	return Vector3(cos(_bearing), 0.0, -sin(_bearing))


func muzzle_position() -> Vector3:
	var soldier := _soldiers[_shooter]
	var at := soldier.place
	var from: Vector3
	if _model.has("launch"):
		from = _model.launch
	else:
		var grips: PackedVector3Array = SoldierFactory.GRIPS[soldier.hold]
		var low := int(minf(soldier.posture, 1.0))
		from = grips[low].lerp(grips[low + 1], soldier.posture - low) + SoldierFactory.muzzle(soldier.role)
	return Vector3(at.x, _terrain.at(at.x, at.y), at.y) + (from * soldier.size).rotated(Vector3.UP, _bearing)


## Zu Fuß entstehen weder Abgase noch Spuren.
func leave_traces(_effects: Effects, _delta: float) -> void:
	pass


func show_damage() -> void:
	pass


func perish(_effects: Effects) -> void:
	_marker.free()
	health = 0.0
	if _drone:
		_drone.crash()
	for spare in _spares:
		spare.hide()
	var fall := func(time: float) -> void:
		for i in _soldiers.size():
			var since := time - i * 0.08
			if _soldiers[i].fallen == 0.0 and since > 0.0:
				_knock_down(_soldiers[i])
			if _soldiers[i].fallen > 0.0:
				_soldiers[i].fallen = maxf(_soldiers[i].fallen, since)
			_write(i, _soldiers[i])
		_crowd.multimesh.buffer = _buffer
	var tween := create_tween()
	tween.tween_method(fall, 0.01, 1.5, 1.5)
	tween.tween_interval(REST_SECONDS)
	tween.tween_property(self, "position:y", position.y - 0.8, 6.0)
	tween.tween_callback(queue_free)
