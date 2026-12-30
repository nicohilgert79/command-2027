# SPDX-License-Identifier: GPL-3.0-or-later
class_name MatchReport
extends RefCounted
## Alles, was nach einer Partie über sie zu sagen ist: Bilanz und Verlauf je Spieler, Auszeichnungen und die
## Augenblicke für die Zeitleiste. Ein Typ steht überall als `Vector2i(Art, Index)`, die Art wie
## `RtsSimulation.UNIT`.

## Mehr Auszeichnungen und Gefechte zeigt die Auswertung nicht.
const MOST_AWARDS := 6
const MOST_BATTLES := 8
## Für diese Rollen gibt es den Panzerknacker.
const ARMOUR: Array[String] = ["main_battle_tank", "infantry_fighting_vehicle", "scout_vehicle", "artillery", "air_defence"]

## Name der Fraktion je Spieler
var factions := PackedStringArray()
var titles := PackedStringArray()
## Wie `RtsSimulation.record` und `RtsSimulation.course`
var records: Array[Dictionary] = []
var courses: Array[Dictionary] = []
## Spielweisen der Computer als [Beginn in Sekunden, Name]
var plans: Array[Array] = []
var moments: Array[Dictionary] = []
var battles: Array[Dictionary] = []
var seconds := 0.0
var sources := PackedStringArray()
var expenses := PackedStringArray()

var unit_types: Array[Dictionary] = []
var structure_types: Array[Dictionary] = []
var weapon_types: Array[Dictionary] = []
var landmark_types: Array[Dictionary] = []
var upgrade_types: Array[Dictionary] = []


func _init(simulation: RtsSimulation) -> void:
	unit_types = simulation.unit_types()
	structure_types = simulation.structure_types()
	weapon_types = simulation.weapon_types()
	landmark_types = simulation.landmark_types()
	upgrade_types = simulation.upgrade_types()
	sources = simulation.source_names()
	expenses = simulation.expense_names()
	moments = simulation.moments()
	battles = simulation.battles(MOST_BATTLES)
	seconds = simulation.tick() / 30.0
	var players := simulation.players()
	for player in players.size():
		factions.append(simulation.faction_names()[players[player].faction])
		titles.append(Sides.title(player))
		records.append(simulation.record(player))
		courses.append(simulation.course(player))


func title_of(thing: Vector2i) -> String:
	match thing.x:
		RtsSimulation.UNIT:
			return unit_types[thing.y].name
		RtsSimulation.STRUCTURE:
			return structure_types[thing.y].name
	return weapon_types[thing.y].name


func cost_of(thing: Vector2i) -> int:
	match thing.x:
		RtsSimulation.UNIT:
			return unit_types[thing.y].cost
		RtsSimulation.STRUCTURE:
			return structure_types[thing.y].cost
	return 0


## `key` ist `built` oder `lost`.
func counts(player: int, key: String) -> Dictionary[Vector2i, int]:
	var flat: PackedInt32Array = records[player][key]
	var found: Dictionary[Vector2i, int] = {}
	for i in range(0, flat.size(), 3):
		found[Vector2i(flat[i], flat[i + 1])] = flat[i + 2]
	return found


## Was ein Spieler zerstört hat, als `by`, `foe`, `what` und `count`
func duels(player: int) -> Array[Dictionary]:
	var flat: PackedInt32Array = records[player].duels
	var found: Array[Dictionary] = []
	for i in range(0, flat.size(), 6):
		found.append({by = Vector2i(flat[i], flat[i + 1]), foe = flat[i + 2], what = Vector2i(flat[i + 3], flat[i + 4]), count = flat[i + 5]})
	return found


## Bilanz je Typ eines Spielers: `thing`, `built`, `lost`, `kills` und `worth`, der Wert des Zerstörten. Was am
## meisten zerstört hat, steht vorn.
func types(player: int) -> Array[Dictionary]:
	var rows: Dictionary[Vector2i, Dictionary] = {}
	var row := func(thing: Vector2i) -> Dictionary:
		return rows.get_or_add(thing, {thing = thing, built = 0, lost = 0, kills = 0, worth = 0})
	for key: String in ["built", "lost"]:
		var found := counts(player, key)
		for thing in found:
			row.call(thing)[key] = found[thing]
	for duel in duels(player):
		var entry: Dictionary = row.call(duel.by)
		entry.kills += duel.count
		entry.worth += duel.count * cost_of(duel.what)
	var sorted: Array[Dictionary] = []
	sorted.assign(rows.values())
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		for key: String in ["worth", "built", "lost"]:
			if a[key] != b[key]:
				return a[key] > b[key]
		return a.thing < b.thing)
	return sorted


## Was dieser Typ zerstört hat, als [Typ, Besitzer, Anzahl]
func victims_of(player: int, thing: Vector2i) -> Array[Array]:
	var found: Array[Array] = []
	for duel in duels(player):
		if duel.by == thing:
			found.append([duel.what, duel.foe, duel.count])
	return _by_count(found)


## Was diesen Typ zerstört hat, als [Typ, Besitzer, Anzahl]
func killers_of(player: int, thing: Vector2i) -> Array[Array]:
	var found: Array[Array] = []
	for other in records.size():
		for duel in duels(other):
			if duel.foe == player and duel.what == thing:
				found.append([duel.by, other, duel.count])
	return _by_count(found)


func _by_count(found: Array[Array]) -> Array[Array]:
	found.sort_custom(func(a: Array, b: Array) -> bool: return a[2] > b[2] if a[2] != b[2] else a[0] < b[0])
	return found


func income(player: int) -> int:
	return Array(records[player].income).reduce(func(sum: int, value: int) -> int: return sum + value, 0)


## Die Auszeichnungen dieser Partie: `title`, `icon`, `player` und `text`. Zuerst bekommt möglichst jeder eine,
## dann zählt, wie deutlich der Vorsprung war.
func awards() -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var downed := func(fits: Callable) -> Callable:
		return func(player: int) -> float:
			return duels(player).reduce(func(sum: float, duel: Dictionary) -> float: return sum + (duel.count if fits.call(duel) else 0), 0.0)
	var unit := func(thing: Vector2i) -> Dictionary: return unit_types[thing.y] if thing.x == RtsSimulation.UNIT else {}
	_award(found, "Panzerknacker", "attack", "%d gepanzerte Fahrzeuge zerstört", 4, downed.call(func(duel: Dictionary) -> bool:
		return unit.call(duel.what).get("category", "") in ARMOUR))
	_award(found, "Lufthoheit", "countermeasures", "%d Ziele aus der Luft geholt", 3, downed.call(func(duel: Dictionary) -> bool:
		return unit.call(duel.what).get("flies", false)))
	_award(found, "Drohnenkrieger", "squad_attack_drone_team", "%d Gegner mit Drohnen ausgeschaltet", 4, downed.call(func(duel: Dictionary) -> bool:
		return "drone" in unit.call(duel.by).get("category", "")))
	_award(found, "Abrisskommando", "lost", "%d Gebäude und Anlagen zerstört", 3, func(player: int) -> float: return records[player].structures_destroyed)
	_award(found, "Fernschlag", "located", "%s Nachschub Schaden mit Artillerie und Schlägen", 3000, func(player: int) -> float:
		return duels(player).reduce(func(sum: float, duel: Dictionary) -> float:
			var is_far: bool = duel.by.x == RtsSimulation.STRIKE or unit.call(duel.by).get("category", "") == "artillery"
			return sum + (duel.count * cost_of(duel.what) if is_far else 0), 0.0))
	_award(found, "Baumeister", "work", "%d Gebäude und Anlagen errichtet", 6, func(player: int) -> float:
		var built := counts(player, "built")
		return built.keys().reduce(func(sum: float, thing: Vector2i) -> float: return sum + (built[thing] if thing.x == RtsSimulation.STRUCTURE else 0), 0.0))
	_award(found, "Nachschubmeister", "supplies", "%s Nachschub eingenommen", 5000, func(player: int) -> float: return income(player))
	_award(found, "Rüstungsschmiede", "units", "%d Einheiten aufgestellt", 10, func(player: int) -> float: return records[player].produced)
	_award(found, "Eroberer", "rally", "%d zivile Gebäude besetzt", 2, func(player: int) -> float:
		return moments.filter(func(moment: Dictionary) -> bool: return moment.type == "captured" and moment.player == player).size())
	_award(found, "Kühler Kopf", "vests", "%.1f-mal so viel zerstört wie verloren", 1.2, func(player: int) -> float:
		return float(records[player].worth) / maxf(records[player].lost_worth, 1000.0) if records[player].worth >= 3000 else 0.0)
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.lead > b.lead)
	var honoured := {}
	var first: Array[Dictionary] = []
	var rest: Array[Dictionary] = []
	for award in found:
		(rest if honoured.has(award.player) else first).append(award)
		honoured[award.player] = true
	first.append_array(rest)
	return first.slice(0, MOST_AWARDS)


## Der Beste bekommt die Auszeichnung, wenn er mindestens `least` erreicht und keiner gleichauf liegt.
func _award(found: Array[Dictionary], title: String, icon: String, text: String, least: float, value: Callable) -> void:
	var values := range(records.size()).map(value)
	var best: float = values.max()
	if best < least or values.count(best) > 1:
		return
	var player := values.find(best)
	values.remove_at(player)
	var second: float = values.max() if values else 0.0
	found.append({
		title = title, icon = load("res://assets/icons/%s.svg" % icon), player = player, lead = best / maxf(second, least / 2.0),
		# Im Deutschen trennt ein Komma die Nachkommastellen.
		text = text % Hud.format_number(int(best)) if "%s" in text else (text % best).replace(".", ","),
	})


## Ein Satz zu einem Eintrag aus `moments`
func describe(moment: Dictionary) -> String:
	match moment.type:
		"built":
			return "Erstes Gebäude dieser Art: %s" % structure_types[moment.kind].name
		"fallen":
			return "%s verloren" % structure_types[moment.kind].name
		"captured":
			return "%s besetzt" % landmark_types[moment.kind].name
		"razed":
			return "%s zerstört" % landmark_types[moment.kind].name
		"researched":
			return "Entwicklung: %s" % upgrade_types[moment.kind].name
		"strike":
			return "Erster Schlag: %s" % weapon_types[moment.kind].name
	return "Geschlagen"
