# SPDX-License-Identifier: GPL-3.0-or-later
class_name Speech
extends Node
## Funksprüche der Einheiten in ihrer Landessprache und die Lagemeldungen auf Deutsch. Die Sätze stehen in
## `assets/voices/*.json`, gesprochen hat sie `art/voices.py`. Was keine Aufnahme hat, bleibt still: `answer` und
## `tell` liefern dann `false`, und der Aufrufer nimmt einen Ton.

## Ein Satz hat begonnen. `is_foreign`: Er ist nicht auf Deutsch, `text` ist seine Übersetzung.
signal said(text: String, seconds: float, is_foreign: bool)

const FOLDER := "res://assets/voices/"
## Je Fraktion die Satzliste
const BOOKS: Array[String] = ["usa", "europe", "china", "russia", "ukraine"]
const STAFF := "staff"
## Wer für welche Art Einheit spricht
const CREWS: Dictionary[String, String] = {
	"main_battle_tank": "armor", "infantry_fighting_vehicle": "armor", "scout_vehicle": "armor", "artillery": "armor", "air_defence": "armor",
	"infantry": "infantry", "anti_tank_team": "infantry",
	"engineer": "engineers", "supply_truck": "engineers",
	"attack_helicopter": "pilots", "fighter": "pilots", "strike_aircraft": "pilots",
	"drone_team": "drones", "attack_drone_team": "drones", "recon_drone": "drones", "combat_drone": "drones", "counter_battery_radar": "drones", "jammer": "drones",
}
## Mit so vielen eigenen Sätzen zu einem Anlass braucht ein Typ die allgemeinen nicht mehr.
const ENOUGH := 3
## Meldet sich eine Einheit von selbst, muss der Funk so lange frei gewesen sein.
const QUIET := 1.5
## Höchstens so oft meldet jemand Beschuss, sonst schrie im Gefecht dauernd einer.
const CRY_PAUSE := 14.0
## So schnell hintereinander bestätigt niemand zweimal dasselbe.
const REPEAT := 1.4
## Wer so oft kurz hintereinander angeklickt wird, verliert die Geduld.
const PATIENCE := 5
const PATIENCE_SECONDS := 2.5

## Dringlichkeit der Lagemeldungen, wie viele Sekunden sie höchstens warten und wie lange dieselbe danach schweigt
const NOW := {rank = 3, waits = 12.0, rests = 10.0}
const SOON := {rank = 2, waits = 8.0, rests = 8.0}
const LATER := {rank = 1, waits = 4.0, rests = 5.0}
const REPORTS: Dictionary[String, Dictionary] = {
	"start": SOON, "victory": NOW, "defeat": NOW, "beaten": NOW,
	"strike_incoming": NOW, "base_attacked": NOW, "power_short": NOW,
	"haulers_attacked": SOON, "plane_attacked": SOON, "pipeline_attacked": SOON, "building_lost": SOON, "capture_lost": SOON, "capture_ruined": SOON, "fire": SOON,
	"pipeline_off": SOON, "depots_low": SOON, "depots_empty": SOON, "strike_jammed": SOON, "drone_jammed": SOON, "strike_ready": SOON, "unit_lost": SOON,
	"enemy_captured": LATER, "captured": LATER, "power_back": LATER, "built": LATER, "annex_built": LATER, "researched": LATER,
	"developed": LATER, "pipeline_on": LATER, "donated": LATER, "strike_own": LATER, "no_site": LATER,
}
## Spricht die Lage, tritt der Funk zurück.
const HUSHED := -9.0

## Mit Lautstärke 0 ist die Sprache ganz aus, und es gibt wieder Töne.
var enabled := true

## Name der Liste → `{language, crews}`, leer, wenn es sie nicht gibt
var _books: Dictionary[String, Dictionary] = {}
## Je Auswahl an Sätzen die Reihenfolge, in der sie noch drankommen
var _decks: Dictionary[String, Array] = {}
var _radio := AudioStreamPlayer.new()
var _staff := AudioStreamPlayer.new()
var _queue: Array[Dictionary] = []
var _rank := 0
var _now := 0.0
## Wann zuletzt ein Funkspruch begann oder endete, welcher Anlass das war und je Meldung, bis wann sie schweigt
var _last_word := -INF
var _last_occasion := ""
var _last_start := -INF
var _last_cry := -INF
var _rests: Dictionary[String, float] = {}
## Kennung der Einheit, die gerade ungeduldig wird, und ihre Klicks
var _poked := -1
var _pokes := 0
var _last_poke := -INF


func _ready() -> void:
	for player: AudioStreamPlayer in [_radio, _staff]:
		player.bus = &"Voice"
		add_child(player)


func reset() -> void:
	_radio.stop()
	_staff.stop()
	_queue.clear()
	_rests.clear()
	_poked = -1
	_last_word = -INF
	_last_start = -INF
	_last_cry = -INF


func _process(delta: float) -> void:
	_now += delta
	if _radio.playing:
		_last_word = _now
	_radio.volume_db = move_toward(_radio.volume_db, HUSHED if _staff.playing else 0.0, delta * 60.0)
	if not _staff.playing:
		_rank = 0
		_next_report()


## Eine der `units` antwortet auf die Auswahl oder einen Befehl. Liefert, ob etwas zu hören ist.
func answer(occasion: String, units: Array) -> bool:
	if not enabled or units.is_empty():
		return false
	var speaker := _speaker(units)
	if occasion == "select":
		occasion = _patience(speaker)
	elif occasion == _last_occasion and _now - _last_start < REPEAT:
		return false
	return _say(occasion, speaker)


## `unit` meldet sich ungefragt, wenn gerade niemand sonst spricht.
func call_in(occasion: String, unit: VehicleView) -> bool:
	if not enabled or _staff.playing or _radio.playing or _now - _last_word < QUIET:
		return false
	if occasion == "hit":
		if _now - _last_cry < CRY_PAUSE:
			return false
		_last_cry = _now
	return _say(occasion, unit)


## Lagemeldung aus `REPORTS`. Dringendes verdrängt Unwichtiges, der Rest wartet kurz.
func tell(report: String) -> bool:
	if not enabled:
		return false
	var importance := REPORTS[report]
	if _now < _rests.get(report, -INF):
		return true
	var pick := _pick(STAFF, STAFF, report, "")
	if pick.is_empty():
		return false
	_rests[report] = _now + importance.rests
	if importance.rank == NOW.rank and _rank < NOW.rank:
		_staff.stop()
	_queue.append({pick = pick, rank = importance.rank, until = _now + importance.waits})
	if not _staff.playing:
		_next_report()
	return true


func _next_report() -> void:
	_queue = _queue.filter(func(entry: Dictionary) -> bool: return entry.until >= _now)
	if _queue.is_empty():
		return
	var next := _queue[0]
	for entry in _queue:
		if entry.rank > next.rank:
			next = entry
	_queue.erase(next)
	_rank = next.rank
	_play(_staff, next.pick)


## In einer gemischten Auswahl spricht, wovon am meisten dabei ist, sonst das Teuerste.
func _speaker(units: Array) -> VehicleView:
	var counts := {}
	for unit: VehicleView in units:
		counts[unit.kind] = counts.get(unit.kind, 0) + 1
	var best: VehicleView = units[0]
	for unit: VehicleView in units:
		if counts[unit.kind] > counts[best.kind] or counts[unit.kind] == counts[best.kind] and unit.type.cost > best.type.cost:
			best = unit
	return best


func _patience(unit: VehicleView) -> String:
	_pokes = _pokes + 1 if unit.id == _poked and _now - _last_poke < PATIENCE_SECONDS else 1
	_poked = unit.id
	_last_poke = _now
	return "annoyed" if _pokes > PATIENCE else "select"


func _say(occasion: String, unit: VehicleView) -> bool:
	var pick := _pick(BOOKS[unit.type.faction], CREWS.get(unit.type.category, ""), occasion, unit.type.id)
	if pick.is_empty():
		return false
	_last_occasion = occasion
	_last_start = _now
	_last_word = _now
	_play(_radio, pick)
	return true


func _play(player: AudioStreamPlayer, pick: Dictionary) -> void:
	player.stream = load(pick.file)
	player.play()
	said.emit(pick.text, player.stream.get_length(), pick.is_foreign)


## Nächster Satz zu einem Anlass: `file`, `text` und `is_foreign`, leer, wenn es keinen gibt. Sätze eigens für den
## Typ `unit` wechseln sich mit denen für alle ab. Dreimal dasselbe hintereinander gibt es so nie.
func _pick(book: String, crew: String, occasion: String, unit: String) -> Dictionary:
	var crews: Dictionary = _book(book).get("crews", {})
	if not crews.has(crew):
		return {}
	var pools: Array[Array] = []
	for owner: Array in [[unit + "_", crews[crew].units.get(unit, {})], ["", crews[crew].lines]]:
		var lines: Array = owner[1].get(occasion, [])
		if lines:
			pools.append([owner[0], lines])
	if pools.is_empty():
		return {}
	# Meldet sich ein Neuer, nennt er seinen Namen. Und wer genug eigene Sätze hat, bleibt dabei.
	var pool: Array = pools[0] if occasion == "ready" or pools[0][1].size() >= ENOUGH else pools.pick_random()
	var title := "%s/%s/%s%s" % [book, crew, pool[0], occasion]
	var deck: Array = _decks.get_or_add(title, [])
	if deck.size() <= 1:
		var fresh := range(pool[1].size())
		fresh.shuffle()
		if deck and fresh.size() > 1:
			fresh.erase(deck[0])
		_decks[title] = deck + fresh if deck else fresh
		deck = _decks[title]
	var index: int = deck.pop_front()
	var file := "%s%s_%d.ogg" % [FOLDER, title, index + 1]
	if not ResourceLoader.exists(file):
		return {}
	var line: Variant = pool[1][index]
	return {file = file, text = line[1] if line is Array else line, is_foreign = line is Array}


## Wie viele Arten von Sätzen liegen für ein Land vor?
func count(title: String) -> int:
	return _book(title).size()


func _book(title: String) -> Dictionary:
	if not _books.has(title):
		var path := FOLDER + title + ".json"
		var content: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
		_books[title] = content if content is Dictionary else {}
	return _books[title]
