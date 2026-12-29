# SPDX-License-Identifier: GPL-3.0-or-later
class_name Sides
extends RefCounted
## Wer in der laufenden Partie mitspielt: Farbe, Team und Name jedes Spielers.

## Die ersten acht sind die üblichen. Die zweiten acht unterscheiden sich auch bei Farbenblindheit, ihre
## Reihenfolge entspricht den ersten. Grundlage ist die Palette von Masataka Okabe und Kei Ito.
const COLORS: Array[Color] = [
	Color(0.2, 0.55, 1.0), Color(0.95, 0.25, 0.15), Color(0.25, 0.8, 0.3), Color(1.0, 0.8, 0.15),
	Color(0.72, 0.35, 0.95), Color(1.0, 0.52, 0.1), Color(0.2, 0.85, 0.85), Color(1.0, 0.55, 0.75),
	Color(0.0, 0.4, 0.85), Color(0.84, 0.32, 0.0), Color(0.0, 0.62, 0.45), Color(0.96, 0.9, 0.25),
	Color(0.45, 0.2, 0.55), Color(0.95, 0.62, 0.0), Color(0.4, 0.78, 1.0), Color(0.9, 0.6, 0.78),
]
const COLOR_NAMES: Array[String] = [
	"Blau", "Rot", "Grün", "Gelb", "Violett", "Orange", "Türkis", "Rosa",
	"Blau", "Zinnober", "Blaugrün", "Gelb", "Violett", "Orange", "Himmelblau", "Rosa",
]
## Gehört niemandem.
const NEUTRAL := Color(0.8, 0.75, 0.6)
## Mehr spielen nie mit, siehe `MOST_PLAYERS` in der Simulation.
const MOST := 8

## Je Spieler `faction`, `team`, `start`, `computer` (Stufe oder -1) und `color`, ein Index in
## den ersten acht `COLORS`. In einer gemeinsamen Partie auch `name`.
static var seats: Array[Dictionary] = []
## Wer davon an diesem Rechner sitzt, -1 beim Zuschauen
static var own := 0
## Der Spieler möchte Farben, die sich auch bei Farbenblindheit unterscheiden. Eine laufende Partie behält
## ihre, sonst passten Fahrzeuge und Übersicht nicht mehr zusammen.
static var wants_safe := false
static var _is_safe := false


static func begin(players: Array[Dictionary], me: int) -> void:
	seats = players
	own = me
	_is_safe = wants_safe


## Index der Farbe in `COLORS`
static func hue(player: int) -> int:
	var chosen: int = seats[player].get("color", player) if player < seats.size() else player
	return chosen + MOST * int(_is_safe)


## Farbe und Name für die Auswahl vor der Partie
static func swatch(chosen: int) -> Color:
	return COLORS[chosen + MOST * int(wants_safe)]


static func swatch_name(chosen: int) -> String:
	return COLOR_NAMES[chosen + MOST * int(wants_safe)]


## Gut oder schlecht, wo es allein die Farbe sagt
static func verdict(is_good: bool) -> Color:
	if wants_safe:
		return Color(0.35, 0.72, 1.0) if is_good else Color(1.0, 0.5, 0.05)
	return Color(0.45, 1.0, 0.5) if is_good else Color(1.0, 0.32, 0.26)


static func color(player: int) -> Color:
	return COLORS[hue(player)] if player >= 0 else NEUTRAL


## Halten die beiden zusammen? Das gilt auch für einen Spieler mit sich selbst, aber nie für niemanden.
static func are_allied(a: int, b: int) -> bool:
	if a < 0 or b < 0:
		return false
	return a == b or a < seats.size() and b < seats.size() and seats[a].team == seats[b].team


## Menschen heißen in einer gemeinsamen Partie, wie sie sich genannt haben.
static func title(player: int) -> String:
	if player == own:
		return "Du"
	var chosen: String = seats[player].get("name", "") if player >= 0 and player < seats.size() else ""
	return chosen if chosen else "Spieler %d" % (player + 1)


## Hält noch ein Mensch zu diesem Spieler, mit dem er reden könnte?
static func has_human_ally() -> bool:
	return range(seats.size()).any(func(other: int) -> bool: return other != own and seats[other].get("person", -1) >= 0 and are_allied(other, own))


## Alle Gegner dieses Spielers. Wer nur zuschaut, hat keine.
static func foes_of(player: int) -> Array[int]:
	var foes: Array[int] = []
	for other in seats.size():
		if player >= 0 and not are_allied(player, other):
			foes.append(other)
	return foes
