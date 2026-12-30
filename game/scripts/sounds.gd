# SPDX-License-Identifier: GPL-3.0-or-later
class_name Sounds
extends Node3D
## Spielt alle Klänge ab. Was auf dem Schlachtfeld geschieht, kommt aus seiner Richtung und wird mit
## der Entfernung leiser. Die Dateien berechnet `art/sounds`.

const FOLDER := "res://assets/sounds/%s.wav"

## Klänge vom Schlachtfeld: Zahl der Fassungen `files`, Lautstärke in dB, Entfernung in Metern, in
## der sie noch voll klingen (`reach`), und wie viele gleichzeitig zu hören sind (`voices`). Was `carries`, hat
## für die Ferne eigene, dumpfe Fassungen und ist weiter zu hören.
const BATTLE: Dictionary[String, Dictionary] = {
	"cannon": {files = 3, volume = 0.0, reach = 31.0, voices = 6, carries = true},
	"howitzer": {files = 2, volume = 0.0, reach = 40.0, voices = 4, carries = true},
	"autocannon": {files = 3, volume = -7.0, reach = 23.0, voices = 7},
	"rifle": {files = 4, volume = -9.0, reach = 17.0, voices = 6},
	"launch": {files = 2, volume = -5.0, reach = 26.0, voices = 5},
	"explosion_small": {files = 3, volume = -4.0, reach = 28.0, voices = 6},
	"explosion_medium": {files = 3, volume = 0.0, reach = 39.0, voices = 6, carries = true},
	"explosion_large": {files = 2, volume = 3.0, reach = 65.0, voices = 4, carries = true},
	"flak": {files = 2, volume = -11.0, reach = 23.0, voices = 4},
	"ricochet": {files = 3, volume = -11.0, reach = 15.0, voices = 4},
	"dirt": {files = 2, volume = -12.0, reach = 15.0, voices = 4},
	"collapse": {files = 1, volume = 0.0, reach = 42.5, voices = 2},
	"crush": {files = 2, volume = -1.0, reach = 24.0, voices = 3},
	"glass": {files = 2, volume = -11.0, reach = 20.0, voices = 3},
	"alarm_dying": {files = 1, volume = -9.0, reach = 24.0, voices = 2},
	"horn": {files = 1, volume = -11.0, reach = 24.0, voices = 2},
	"splash": {files = 2, volume = -9.0, reach = 20.0, voices = 3},
	"bonk": {files = 1, volume = -6.0, reach = 22.0, voices = 2},
	"clank": {files = 2, volume = -8.0, reach = 20.0, voices = 3},
	"crunch": {files = 2, volume = -10.0, reach = 18.0, voices = 3},
	"timber": {files = 2, volume = -5.0, reach = 26.0, voices = 3},
	"saw": {files = 2, volume = -15.0, reach = 20.0, voices = 2},
	"zap": {files = 1, volume = -9.0, reach = 24.0, voices = 2},
	"bell": {files = 1, volume = -4.0, reach = 48.0, voices = 3},
	"weld": {files = 3, volume = -19.0, reach = 14.0, voices = 3},
	"jamming": {files = 1, volume = -12.0, reach = 34.0, voices = 2},
	"wings": {files = 2, volume = -13.0, reach = 24.0, voices = 2},
	"bomb": {files = 2, volume = -11.0, reach = 34.0, voices = 4},
	"smoke": {files = 2, volume = -5.0, reach = 28.0, voices = 3},
	"flares": {files = 2, volume = -7.0, reach = 30.0, voices = 3},
	"deflate": {files = 1, volume = -9.0, reach = 22.0, voices = 2},
	"train_horn": {files = 1, volume = -8.0, reach = 60.0, voices = 2},
}

## Töne der Oberfläche: Zahl der Fassungen, Lautstärke in dB und bei Meldungen eine Pause in Sekunden,
## vor der sie sich nicht wiederholen.
const SIGNALS: Dictionary[String, Dictionary] = {
	"click": {files = 1, volume = -14.0},
	"select": {files = 1, volume = -21.0},
	"order": {files = 3, volume = -21.0},
	"deny": {files = 1, volume = -22.0},
	"place": {files = 1, volume = -13.0},
	"done": {files = 1, volume = -17.0, pause = 1.0},
	"lost": {files = 1, volume = -16.0, pause = 2.5},
	"promoted": {files = 1, volume = -17.0, pause = 1.5},
	"alarm": {files = 1, volume = -13.0, pause = 2.0},
	"siren": {files = 1, volume = -10.0, pause = 2.0},
	"victory": {files = 1, volume = -11.0},
	"defeat": {files = 1, volume = -11.0},
}

## Dauerklänge: Lautstärke, Reichweite und wie viele der nächsten Quellen zu hören sind.
const LOOPS: Dictionary[String, Dictionary] = {
	"engine": {volume = -27.0, reach = 26.0, voices = 6},
	"tracks": {volume = -27.0, reach = 24.0, voices = 4},
	"rotor": {volume = -23.0, reach = 40.0, voices = 4},
	"drone": {volume = -32.0, reach = 34.0, voices = 4},
	"plane": {volume = -17.0, reach = 55.0, voices = 2},
	"jet": {volume = -17.0, reach = 48.0, voices = 4},
	"pump": {volume = -27.0, reach = 20.0, voices = 3},
	"train": {volume = -20.0, reach = 38.0, voices = 2},
	"fire": {volume = -23.0, reach = 24.0, voices = 4},
	"car_alarm": {volume = -25.0, reach = 26.0, voices = 2},
	"water": {volume = -25.0, reach = 20.0, voices = 2},
}

## Ab dem Wievielfachen von `reach` die ferne Fassung klingt, um wie viel dB sie angehoben wird und wie weit
## sie trägt
const FAR_FROM := 2.8
const FAR_GAIN := 8.0
const FAR_REACH := 11.0
const NEAR_REACH := 7.0
const SIGNAL_VOICES := 6
## Derselbe Klang beginnt frühestens nach dieser Zeit noch einmal, sonst wird aus einer Salve Lärm.
const PAUSE := 0.035
## So oft wird neu verteilt, welche Dauerklänge zu hören sind.
const SHARE_OUT := 0.15
## Leiser als das hört man nichts mehr.
const SILENCE := -60.0

var camera: RtsCamera
var world: WorldView
## Im Menü schweigen Motoren und Feuer.
var running := false

var _streams: Dictionary[String, AudioStream] = {}
## Je Klang aus `BATTLE` seine Stimmen. So verdrängt kein Gewehrfeuer eine Kanone.
var _voices: Dictionary[String, Array] = {}
var _signals: Array[AudioStreamPlayer] = []
var _started: Dictionary[String, float] = {}
var _now := 0.0
var _next_share := 0.0
## Je Dauerklang die Stimmen und welchen Knoten sie gerade begleiten. Gemerkt ist nur dessen
## Kennung, denn er kann jederzeit verschwinden.
var _loops: Dictionary[String, Array] = {}
var _sources: Dictionary[AudioStreamPlayer3D, int] = {}
## Je Dauerklang, der von selbst endet: Kennungen der Quellen und bis wann sie klingen, etwa bei
## brennenden Wracks.
var _lasting: Dictionary[String, Dictionary] = {"fire": {}, "car_alarm": {}, "water": {}}
var _ambience := AudioStreamPlayer.new()
var _listener := AudioListener3D.new()


func _enter_tree() -> void:
	# Steht in der Szene vor der Oberfläche und bekommt so alle ihre Knöpfe mit.
	get_tree().node_added.connect(_watch_button)


func _exit_tree() -> void:
	get_tree().node_added.disconnect(_watch_button)


func _ready() -> void:
	for kinds: Dictionary in [BATTLE, SIGNALS]:
		for title: String in kinds:
			for file in _files(title, kinds[title].files):
				_streams[file] = load(FOLDER % file)
			for file in _files(title + "_far", kinds[title].files) if kinds[title].get("carries", false) else []:
				_streams[file] = load(FOLDER % file)
	for title in BATTLE:
		_voices[title] = range(BATTLE[title].voices).map(func(_i: int) -> AudioStreamPlayer3D: return _voice())
	for i in SIGNAL_VOICES:
		var player := AudioStreamPlayer.new()
		player.bus = &"Interface"
		add_child(player)
		_signals.append(player)
	for title in LOOPS:
		_loops[title] = []
		for i: int in LOOPS[title].voices:
			var voice := _voice()
			voice.stream = load(FOLDER % title)
			voice.unit_size = LOOPS[title].reach
			voice.volume_db = SILENCE
			_loops[title].append(voice)
	_ambience.bus = &"Ambience"
	add_child(_ambience)
	add_child(_listener)
	_listener.make_current()


## Beginnt eine Partie in der Landschaft `landscape`.
func reset(landscape: String) -> void:
	for sources: Dictionary in _lasting.values():
		sources.clear()
	_sources.clear()
	silence()
	_ambience.stream = load(FOLDER % ("ambience_" + landscape))
	_ambience.play()


func silence() -> void:
	for voices: Array in _voices.values() + _loops.values():
		for voice: AudioStreamPlayer3D in voices:
			voice.stop()
	_ambience.stop()


## Klang aus `BATTLE` an einem Ort. `size` macht ihn größer und tiefer oder kleiner und heller.
func play(title: String, at: Vector3, size := 1.0) -> void:
	var kind := BATTLE[title]
	if _now - _started.get(title, -INF) < PAUSE:
		return
	var distance := _listener.global_position.distance_to(at)
	var is_far: bool = kind.get("carries", false) and distance > kind.reach * FAR_FROM
	if distance > kind.reach * (FAR_REACH if is_far else NEAR_REACH):
		return
	var voice := _free_voice(title)
	_started[title] = _now
	voice.stream = _streams[_files(title + "_far" if is_far else title, kind.files).pick_random()]
	voice.unit_size = kind.reach
	voice.volume_db = kind.volume + (FAR_GAIN if is_far else 0.0) + linear_to_db(clampf(size, 0.3, 2.0)) * 0.7 + randf_range(-1.5, 0.5)
	voice.pitch_scale = randf_range(0.93, 1.07) / pow(clampf(size, 0.5, 2.0), 0.2)
	voice.global_position = at
	voice.play()


## Ton aus `SIGNALS`, überall gleich laut.
func signal_with(title: String) -> void:
	var kind := SIGNALS[title]
	if _now - _started.get(title, -INF) < kind.get("pause", PAUSE):
		return
	_started[title] = _now
	var player := _signals[0]
	for candidate in _signals:
		if not candidate.playing:
			player = candidate
			break
	player.stream = _streams[_files(title, kind.files).pick_random()]
	player.volume_db = kind.volume
	player.play()


## An `node` brennt es noch so viele Sekunden.
func burn(node: Node3D, seconds: float) -> void:
	last("fire", node, seconds)


## Der Dauerklang `title` begleitet `node` noch so viele Sekunden.
func last(title: String, node: Node3D, seconds: float) -> void:
	_lasting[title][node.get_instance_id()] = _now + seconds


func hush(title: String, node: Node3D) -> void:
	_lasting[title].erase(node.get_instance_id())


func _process(delta: float) -> void:
	_now += delta
	_listener.global_transform = _ear()
	_next_share -= delta
	if _next_share <= 0.0:
		_next_share = SHARE_OUT
		_share_out()
	for title in LOOPS:
		for voice: AudioStreamPlayer3D in _loops[title]:
			_follow(title, voice, delta)


## Man hört von einem Punkt zwischen Kamera und Boden: So wird beim Heranzoomen alles lauter, und
## links im Bild ist auch links im Ohr. Weit herausgezoomt bleibt der Punkt tiefer, sonst hörte man
## vom Gefecht nichts mehr.
func _ear() -> Transform3D:
	if not camera:
		return Transform3D.IDENTITY
	var eye := camera.camera.global_transform
	return Transform3D(eye.basis, camera.global_position.lerp(eye.origin, minf(0.45, 70.0 / camera.distance())))


## Gibt die nächsten Quellen den Stimmen der Dauerklänge. Wer schon eine hat, behält sie.
func _share_out() -> void:
	var wanted: Dictionary[String, Array] = {}
	for title in LOOPS:
		wanted[title] = []
	for vehicle: VehicleView in world.vehicles.values() if running else []:
		if vehicle is TransportView:
			wanted["plane"].append(vehicle)
		elif vehicle is JetView:
			if not (vehicle as JetView).parked:
				wanted["jet"].append(vehicle)
		elif vehicle is AircraftView:
			if (vehicle as AircraftView).is_turning():
				wanted["drone" if (vehicle as AircraftView).is_drone else "rotor"].append(vehicle)
		elif not vehicle is SquadView:
			wanted["engine"].append(vehicle)
			if vehicle.tracked and vehicle.speed > 1.0:
				wanted["tracks"].append(vehicle)
	for feed: Dictionary in world.effects.feeds.values() if running else []:
		wanted["drone"].append(feed.node)
	for structure: StructureView in world.structures.values() if running else []:
		if structure.is_pumping():
			wanted["pump"].append(structure)
	for train: TrainView in world.trains.values() if running else []:
		if train.is_moving():
			wanted["train"].append(train.locomotive)
	for title in _lasting:
		var sources := _lasting[title]
		for id: int in sources.keys():
			if not is_instance_id_valid(id) or sources[id] < _now:
				sources.erase(id)
			elif running:
				wanted[title].append(instance_from_id(id))
	var ear := _listener.global_position
	for title in LOOPS:
		var voices := _loops[title]
		var nodes := wanted[title].filter(func(node: Node3D) -> bool:
			return node.global_position.distance_to(ear) < LOOPS[title].reach * 6.0)
		nodes.sort_custom(func(a: Node3D, b: Node3D) -> bool:
			return a.global_position.distance_squared_to(ear) < b.global_position.distance_squared_to(ear))
		nodes.resize(mini(nodes.size(), voices.size()))
		var free: Array[AudioStreamPlayer3D] = []
		for voice: AudioStreamPlayer3D in voices:
			var node := _source(voice)
			if node in nodes:
				nodes.erase(node)
			else:
				_sources.erase(voice)
				# Erst wenn der alte Klang verstummt ist, kommt der nächste.
				if not voice.playing:
					free.append(voice)
		for voice in free:
			if nodes.is_empty():
				break
			var node: Node3D = nodes.pop_front()
			_sources[voice] = node.get_instance_id()
			voice.volume_db = SILENCE
			voice.global_position = node.global_position
			voice.play(randf() * voice.stream.get_length())


func _follow(title: String, voice: AudioStreamPlayer3D, delta: float) -> void:
	var node := _source(voice)
	var wanted := SILENCE
	if node:
		voice.global_position = node.global_position
		wanted = LOOPS[title].volume
		if node is VehicleView:
			var vehicle := node as VehicleView
			var pace := clampf(vehicle.speed / 14.0, 0.0, 1.2)
			match title:
				"engine":
					# Leichte Fahrzeuge klingen heller, beim Anfahren dreht der Motor hoch.
					var load_share := clampf(vehicle.pull / 6.0, 0.0, 1.0)
					var tone := (0.78 if vehicle.type.heavy else 0.98) + pace * 0.42 + load_share * 0.18
					voice.pitch_scale = lerpf(voice.pitch_scale, tone, 1.0 - exp(-5.0 * delta))
					wanted += pace * 6.0 + load_share * 3.0
				"tracks":
					voice.pitch_scale = 0.6 + pace * 0.7
					wanted += linear_to_db(clampf(pace * 1.4, 0.05, 1.0))
				"rotor", "drone":
					voice.pitch_scale = 0.97 + pace * 0.09
		elif title == "train":
			voice.pitch_scale = 0.55 + 0.45 * (node.get_meta("pace") as float)
	elif not voice.playing:
		return
	voice.volume_db = move_toward(voice.volume_db, wanted, delta * (130.0 if wanted > SILENCE else 90.0))
	if voice.volume_db <= SILENCE and wanted <= SILENCE:
		voice.stop()


## Was diese Stimme begleitet, `null` wenn es das nicht mehr gibt.
func _source(voice: AudioStreamPlayer3D) -> Node3D:
	var id: int = _sources.get(voice, 0)
	return instance_from_id(id) as Node3D if is_instance_id_valid(id) else null


## Namen aller Fassungen eines Klangs. Gibt es nur eine, trägt sie keine Nummer.
static func _files(title: String, count: int) -> Array:
	if count == 1:
		return [title]
	return range(1, count + 1).map(func(i: int) -> String: return "%s_%d" % [title, i])


## Freie Stimme eines Klangs. Sind alle beschäftigt, weicht die älteste.
func _free_voice(title: String) -> AudioStreamPlayer3D:
	var oldest: AudioStreamPlayer3D = null
	for voice: AudioStreamPlayer3D in _voices[title]:
		if not voice.playing:
			return voice
		if not oldest or voice.get_playback_position() > oldest.get_playback_position():
			oldest = voice
	return oldest


func _voice() -> AudioStreamPlayer3D:
	var voice := AudioStreamPlayer3D.new()
	voice.bus = &"Battle"
	voice.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	voice.max_db = 6.0
	voice.panning_strength = 0.75
	# Aus der Ferne klingt alles dumpfer.
	voice.attenuation_filter_cutoff_hz = 5200.0
	voice.attenuation_filter_db = -18.0
	add_child(voice)
	return voice


func _watch_button(node: Node) -> void:
	if node is BaseButton:
		(node as BaseButton).pressed.connect(signal_with.bind("click"))
