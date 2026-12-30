# SPDX-License-Identifier: GPL-3.0-or-later
class_name Director
extends RefCounted
## Regie: führt die Kamera, wenn niemand spielt. Hinter dem Menü kreist sie langsam um das Geschehen, im Vorspann
## folgt sie festen Einstellungen.

enum Shot { ORBIT, GLIDE, TRACK, FLY, RISE }

## Je Einstellung: Abstand und Neigung am Anfang und am Ende, dazu die Drehung in Bogenmaß je Sekunde
const SHOTS: Dictionary[Shot, Dictionary] = {
	Shot.ORBIT: {away = [80.0, 66.0], pitch = [36.0, 30.0], turn = 0.022},
	Shot.GLIDE: {away = [96.0, 62.0], pitch = [17.0, 21.0], turn = 0.05},
	Shot.TRACK: {away = [27.0, 23.0], pitch = [11.0, 15.0], turn = 0.045},
	Shot.FLY: {away = [30.0, 26.0], pitch = [-3.0, 5.0], turn = 0.09},
	Shot.RISE: {away = [52.0, 118.0], pitch = [16.0, 36.0], turn = 0.06},
}
## Nur Treffer in diesem Umkreis ziehen den Blick an, solange dort etwas geschieht.
const NEAR := 85.0
## So viele Sekunden Ruhe, bis auch ein ferner Kampf den Blick bekommt
const PATIENCE := 6.0
## So hoch ist der höchste Funkturm.
const TOWER := 62.0

var camera: RtsCamera
var world: WorldView
var battlefield: Battlefield
## So viel weiter rechts als in der Mitte liegt das Motiv, als Anteil des Abstands.
var shift := 0.0

var _shot := Shot.ORBIT
var _seconds := 1.0
var _time := 0.0
## Wo gerade gekämpft wird, und worauf die Kamera blickt
var _aim := Vector2.ZERO
var _focus := Vector3.ZERO
var _facing := 0.0
var _subject: EntityView
var _quiet := 0.0
var _shift := 0.0


## Beginnt eine Einstellung mit einem Schnitt. `seconds` sagt, wie lange die Fahrt dauert.
func cut(shot: Shot, at: Vector2, seconds: float, subject: EntityView = null) -> void:
	_shot = shot
	_seconds = seconds
	_time = 0.0
	_quiet = 0.0
	_aim = at
	_subject = subject
	_focus = _target()
	_shift = shift
	var wanted := randf() * TAU
	var way := Vector3.ZERO
	if subject:
		# Schräg von vorn, damit man sieht, was da kommt
		var ahead := subject.global_basis.x
		wanted = atan2(ahead.x, ahead.z) + 0.6
		way = ahead * 6.0 * seconds
	_facing = _clear_facing(wanted, way)
	_film()


## Merkt sich, wo etwas geschieht.
func watch(event: Dictionary) -> void:
	if event.type not in ["impact", "destroyed"]:
		return
	var at: Vector2 = event.position
	if at.distance_to(_aim) < NEAR:
		_aim = _aim.lerp(at, 0.12 if event.type == "destroyed" else 0.04)
		_quiet = 0.0
	elif _quiet > PATIENCE:
		_aim = at
		_quiet = 0.0


func advance(delta: float) -> void:
	_time += delta
	_quiet += delta
	_focus = _focus.lerp(_target(), 1.0 - exp(-delta * (5.0 if _subject else 0.35)))
	_facing += SHOTS[_shot].turn * delta
	_shift = lerpf(_shift, shift, 1.0 - exp(-1.2 * delta))
	_film()


func _target() -> Vector3:
	if is_instance_valid(_subject):
		# Wird das Motiv zerstört, bleibt der Blick, wo es war.
		_aim = Vector2(_subject.global_position.x, _subject.global_position.z)
		return _subject.global_position + Vector3.UP * (0.6 if _subject.type.get("flies", false) else 1.4)
	return Vector3(_aim.x, battlefield.terrain.at(_aim.x, _aim.y) + 2.0, _aim.y)


func _film() -> void:
	var plan := SHOTS[_shot]
	var share := smoothstep(0.0, 1.0, clampf(_time / _seconds, 0.0, 1.0))
	var away: float = lerpf(plan.away[0], plan.away[1], share)
	var target := _focus
	if _shot == Shot.GLIDE:
		# Die Fahrt zieht seitlich am Motiv vorbei.
		target += Vector3(cos(_facing), 0.0, -sin(_facing)) * lerpf(-16.0, 16.0, share)
	camera.film(target, _facing, away, lerpf(plan.pitch[0], plan.pitch[1], share), away * _shift)


## Richtung nahe der gewünschten, in der weder Wald noch Mauern vor der Kamera stehen, auch dann nicht, wenn das
## Motiv unterwegs die Strecke `way` zurücklegt
func _clear_facing(wanted: float, way := Vector3.ZERO) -> float:
	var plan := SHOTS[_shot]
	var best := wanted
	var least := INF
	for i in 16:
		var turn := ceilf(i / 2.0) * (1 if i % 2 else -1) * TAU / 16.0
		var blocked := absf(turn) * 0.6
		for later: float in [0.0, 0.35, 0.7, 1.0]:
			var side: float = wanted + turn + plan.turn * _seconds * later
			var pitch := deg_to_rad(lerpf(plan.pitch[0], plan.pitch[1], later))
			for share: float in [1.0, 0.75, 0.5, 0.3]:
				var away: float = lerpf(plan.away[0], plan.away[1], later) * share
				var at := _focus + way * later + Vector3(sin(side), 0.0, cos(side)) * away * cos(pitch)
				at.y = _focus.y + away * sin(pitch)
				blocked += _obstacles(at) * share
		if blocked < least:
			least = blocked
			best = wanted + turn
	return best


## Wie sehr es an diesem Punkt in der Luft stört: 0 heißt freie Sicht.
func _obstacles(at: Vector3) -> float:
	var ground := battlefield.terrain.at(at.x, at.z)
	if not camera.bounds.has_point(Vector2(at.x, at.z)):
		return 1.0
	if at.y < ground + 9.0 and battlefield.forest.is_wooded(at):
		return 3.0
	# Felsen: Höhe als y, Radius als w
	for rock in battlefield.solid_near(at, 4.0):
		if at.y < ground + rock.y + 1.5 and Vector2(rock.x - at.x, rock.z - at.z).length() < rock.w + 2.5:
			return 4.0
	for house: House in world.houses.values():
		if at.y < ground + 14.0 and house.covers(at, 5.0):
			return 4.0
	for structure: StructureView in world.structures.values():
		var gap := structure.position - at
		if at.y < structure.position.y + structure.height() + 3.0 and Vector2(gap.x, gap.z).length() < maxf(structure.type.size.x, structure.type.size.y) * 0.6 + 6.0:
			return 4.0
	for landmark: LandmarkView in world.landmarks.values():
		var gap := landmark.position - at
		if at.y < ground + TOWER and Vector2(gap.x, gap.z).length() < maxf(landmark.type.size.x, landmark.type.size.y) * 0.6 + 6.0:
			return 4.0
	return 0.0


## Das eindrucksvollste Fahrzeug für eine Nahaufnahme: Es fährt frei, ist schwer und nicht weit vom Geschehen.
func find_vehicle(near: Vector2) -> VehicleView:
	return _find(near, func(vehicle: VehicleView) -> float:
		if vehicle.type.flies or vehicle.type.infantry or vehicle.aboard:
			return -INF
		var weight: float = {"main_battle_tank": 60.0, "infantry_fighting_vehicle": 35.0, "artillery": 30.0, "air_defence": 20.0}.get(vehicle.type.category, 0.0)
		# Es soll fahren, und zwar draußen: Zwischen Gebäuden sieht man es kaum.
		for structure: StructureView in world.structures.values():
			if structure.position.distance_to(vehicle.position) < 36.0:
				weight -= 90.0
				break
		# Im Gedränge schieben sich Panzer aneinander vorbei, das sieht nach Stau aus.
		weight -= 30.0 * mini(count_near(vehicle, 13.0), 4)
		return weight + minf(vehicle.speed, 8.0) * 14.0 - (30.0 if battlefield.forest.is_wooded(vehicle.position) else 0.0))


## So viele andere Fahrzeuge am Boden sind näher als `radius`.
func count_near(vehicle: VehicleView, radius: float) -> int:
	var count := 0
	for other: VehicleView in world.vehicles.values():
		var is_car: bool = not other.type.flies and not other.type.infantry and not other.aboard
		if other != vehicle and is_car and other.position.distance_to(vehicle.position) < radius:
			count += 1
	return count


## Ein Luftfahrzeug, das gerade fliegt, am liebsten ein Jet oder Kampfhubschrauber
func find_aircraft(near: Vector2) -> VehicleView:
	return _find(near, func(vehicle: VehicleView) -> float:
		if not vehicle.type.flies or (vehicle is AircraftView and vehicle.parked) or vehicle.position.y < battlefield.terrain.at(vehicle.position.x, vehicle.position.z) + 6.0:
			return -INF
		return {"attack_helicopter": 90.0, "transport_helicopter": 60.0}.get(vehicle.type.category, 70.0 if vehicle is JetView else 0.0))


func _find(near: Vector2, worth: Callable) -> VehicleView:
	var best: VehicleView = null
	var most := -INF
	for vehicle: VehicleView in world.vehicles.values():
		var value: float = worth.call(vehicle) - 0.25 * Vector2(vehicle.position.x, vehicle.position.z).distance_to(near)
		if value > most:
			best = vehicle
			most = value
	return best
