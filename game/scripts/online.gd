# SPDX-License-Identifier: GPL-3.0-or-later
class_name Online
extends Node
## Die Runde mit anderen Menschen: spricht über `RtsNetwork` mit dem Gastgeber und meldet, was ankommt. Bricht
## die Verbindung mitten in der Partie ab, versucht sie es von selbst wieder.

## Man gehört dazu, als Gastgeber oder als Gast.
signal entered
## Die Runde ist für diesen Spieler vorbei. `is_lost`: mitten in der Partie, sie ließe sich allein weiterspielen.
signal ended(text: String, is_lost: bool)
signal people_changed
## Der Gastgeber teilt die Aufstellung mit, wie in `Lobby.describe`.
signal lobby_shared(state: Dictionary)
signal map_shared(cells: String)
signal wished(from: int, wish: Dictionary)
## Die Partie ist aufzubauen, `seats` sind die Plätze dafür.
signal started(seats: Array[Dictionary])
signal reopened
signal chatted(from: int, allies: bool, text: String)
signal marked(from: int, at: Vector2)

## Vermittelt Partien über das Internet. Eine andere Adresse steht in `file` unter „vermittlung“.
const RELAY := "www.retroduell.de:27027"
const DEFAULT_PORT := 27027
enum Topic { LOBBY, MAP, SEATS }
## So oft versucht es die Verbindung erneut, und so lange nach dem Abbruch, in Sekunden. Danach hat der Computer
## längst übernommen, zurück kann man trotzdem noch.
const RETRY_PAUSE := 3.0
const RETRY_TIME := 90.0

## Name, letzte Adresse und letzte Partie. Tests benutzen eine eigene Datei.
static var file := "user://mehrspieler.cfg"

var network := RtsNetwork.new()
var simulation: RtsSimulation
var player_name := "Spieler"
var relay := RELAY
var last_address := ""
## Auch über das Internet erreichbar, sobald dieser Spieler eine Runde eröffnet
var wants_relay := false
## Läuft eine Partie? Sie rechnet dann auch weiter, wenn das Menü offen ist.
var is_playing := false
## Der Gastgeber hat die Partie beendet, alle treffen sich im Raum.
var is_reopened := false
## Sekunden, seit die Verbindung weg ist, sonst -1
var lost_for := -1.0

## Wohin die Verbindung geht: `address` oder `code`, und der Ausweis `key` für die Rückkehr
var _target := {}
var _seats: Array[Dictionary] = []
var _retry := 0.0
var _has_entered := false


func _init() -> void:
	name = "Online"
	process_mode = Node.PROCESS_MODE_ALWAYS


func recall() -> void:
	var memory := ConfigFile.new()
	memory.load(file)
	player_name = _text(memory.get_value("mehrspieler", "name", player_name), 20)
	last_address = _text(memory.get_value("mehrspieler", "adresse", ""), 80)
	relay = _text(memory.get_value("mehrspieler", "vermittlung", RELAY), 80)
	wants_relay = memory.get_value("mehrspieler", "internet", false) == true
	var target: Variant = memory.get_value("mehrspieler", "partie", {})
	_target = target if target is Dictionary else {}


func remember() -> void:
	var memory := ConfigFile.new()
	memory.set_value("mehrspieler", "name", player_name)
	memory.set_value("mehrspieler", "adresse", last_address)
	memory.set_value("mehrspieler", "vermittlung", relay)
	memory.set_value("mehrspieler", "internet", wants_relay)
	memory.set_value("mehrspieler", "partie", _target)
	memory.save(file)


static func _text(value: Variant, longest: int) -> String:
	return str(value).strip_edges().left(longest)


func is_open() -> bool:
	return _has_entered or lost_for >= 0.0


func is_host() -> bool:
	return network.is_host()


## Eröffnet eine Runde. Liefert, was schiefging.
func open() -> String:
	leave()
	var problem := network.host(simulation, player_name, relay if wants_relay else "")
	remember()
	return problem


## Tritt bei. `where` ist eine Adresse oder ein Raumcode.
func join(where: String) -> void:
	leave()
	last_address = where.strip_edges()
	_target = {code = where} if is_code(where) else {address = _with_port(where.strip_edges())}
	remember()
	_knock()


## Ein Raumcode hat sechs Zeichen, darin darf man Leerzeichen und Striche setzen.
static func is_code(text: String) -> bool:
	return RegEx.create_from_string("^[2-9A-HJKMNP-Za-hjkmnp-z]{6}$").search(text.replace(" ", "").replace("-", "")) != null


static func _with_port(address: String) -> String:
	return address if address.contains(":") else "%s:%d" % [address, DEFAULT_PORT]


## Gibt es eine Partie, in die man nach einem Absturz zurückkehren könnte?
func can_return() -> bool:
	return _target.has("key")


func come_back() -> void:
	var target := _target
	leave()
	_target = target
	remember()
	_knock()


func _knock() -> void:
	var key: PackedInt64Array = _target.get("key", PackedInt64Array())
	if _target.has("code"):
		network.enter(simulation, relay, _target.code, player_name, key)
	else:
		network.join(simulation, _target.get("address", ""), player_name, key)


## Verlässt die Runde für immer. Als Gastgeber beendet man sie damit für alle.
func leave() -> void:
	network.leave()
	_forget()


func _forget() -> void:
	is_playing = false
	is_reopened = false
	_has_entered = false
	lost_for = -1.0
	if _target:
		_target = {}
		remember()


func _process(delta: float) -> void:
	if network.is_open():
		for notice: Dictionary in network.poll():
			_take(notice)
	if lost_for >= 0.0:
		lost_for += delta
		_retry -= delta
		if lost_for > RETRY_TIME:
			_give_up("Die Verbindung kam nicht wieder zustande.")
		elif _retry <= 0.0 and not network.is_open():
			_retry = RETRY_PAUSE
			_knock()


func _give_up(text: String) -> void:
	var was_playing := is_playing
	network.leave()
	is_playing = false
	is_reopened = false
	_has_entered = false
	lost_for = -1.0
	ended.emit(text, was_playing)


func _take(notice: Dictionary) -> void:
	match notice.type:
		"welcome":
			var is_back := lost_for >= 0.0
			lost_for = -1.0
			_has_entered = true
			if not is_back:
				entered.emit()
		"people":
			people_changed.emit()
		"shared":
			_take_shared(notice.topic, notice.text)
		"wish":
			var wish: Variant = JSON.parse_string(notice.text)
			if wish is Dictionary:
				wished.emit(notice.from, wish)
		"start", "resume":
			is_playing = true
			is_reopened = false
			if not is_host():
				_target.key = network.key()
				remember()
			started.emit(_seats)
		"reopened":
			is_reopened = true
			_target.erase("key")
			remember()
			reopened.emit()
		"chat":
			chatted.emit(notice.from, notice.allies, notice.text)
		"mark":
			marked.emit(notice.from, notice.at)
		"ended":
			if notice.is_lost and (is_playing and not is_reopened or lost_for >= 0.0):
				# Gleich noch einmal versuchen, der Platz bleibt eine Weile frei.
				network.leave()
				if lost_for < 0.0:
					lost_for = 0.0
					_retry = 1.0
			else:
				_give_up(notice.text)
				# Kam nur keine Verbindung zustande, darf man es später noch einmal versuchen.
				if not notice.is_lost:
					_forget()


func _take_shared(topic: int, text: String) -> void:
	if is_host():
		return
	if topic == Topic.MAP:
		map_shared.emit(text)
		return
	var content: Variant = JSON.parse_string(text)
	if topic == Topic.LOBBY and content is Dictionary:
		lobby_shared.emit(content)
	elif topic == Topic.SEATS and content is Array:
		_seats = clean_seats(content)


func share_lobby(state: Dictionary) -> void:
	network.share(Topic.LOBBY, JSON.stringify(state))


func share_map(cells: String, title: String, places: int) -> void:
	network.share(Topic.MAP, cells)
	network.announce(title, places)


## Beginnt die Partie für alle. `seats` kommt aus `Lobby.resolve`, `person` nennt dort den Menschen auf dem Platz.
func start(scenario: String, cells: String, seats: Array[Dictionary], terms: Dictionary, chance: int) -> String:
	_seats = seats
	network.share(Topic.SEATS, JSON.stringify(seats))
	var people := PackedInt32Array(seats.map(func(seat: Dictionary) -> int: return seat.person))
	var problem := network.start(simulation, scenario, cells, seats, terms, chance, people)
	if not problem:
		network.set_tempo(terms.tempo)
	return problem


## Bringt Plätze in Form, die über das Netz kamen: Zahlen sind dort alle gebrochen, und drinstehen kann alles.
static func clean_seats(wanted: Array) -> Array[Dictionary]:
	var seats: Array[Dictionary] = []
	for seat: Variant in wanted.slice(0, Sides.MOST):
		if not seat is Dictionary:
			seat = {}
		var clean := {name = _text(seat.get("name", ""), 24), ready = seat.get("ready") == true}
		for bounds: Array in [["who", Lobby.FREE, 9, Lobby.FREE], ["computer", -1, 9, -1], ["stance", -1, 9, -1], ["focus", -1, 9, -1], ["faction", -1, 4, -1], ["team", 0, 4, 0], ["start", -1, 7, -1], ["color", 0, 7, seats.size()], ["person", -1, 1 << 30, -1]]:
			var value: Variant = seat.get(bounds[0])
			clean[bounds[0]] = clampi(int(value), bounds[1], bounds[2]) if value is float or value is int else bounds[3]
		seats.append(clean)
	return seats


## Name dessen mit dieser Kennung, leer für niemanden
func name_of(person: int) -> String:
	for other: Dictionary in network.people():
		if other.id == person:
			return other.name
	return ""


## Spieler in der laufenden Partie, für den dieser Mensch spielt, sonst -1
func player_of(person: int) -> int:
	return network.seats(Sides.seats.size()).find(person) if person >= 0 else -1


## Adressen dieses Rechners im eigenen Netz, die übliche zuerst. Hinter 172.16 bis 172.31 stecken meist
## virtuelle Karten.
static func addresses() -> PackedStringArray:
	var sorted := PackedStringArray()
	for kind: String in ["192\\.168", "10", "172\\.(1[6-9]|2\\d|3[01])", "169\\.254"]:
		var pattern := RegEx.create_from_string("^%s\\.[\\d.]+$" % kind)
		for address in IP.get_local_addresses():
			if pattern.search(address):
				sorted.append(address)
	return sorted
