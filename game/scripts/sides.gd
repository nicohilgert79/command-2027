# SPDX-License-Identifier: GPL-3.0-or-later
class_name Sides
extends RefCounted
## Wer in der laufenden Partie mitspielt: Farbe, Team und Name jedes Spielers.

const COLORS: Array[Color] = [
	Color(0.2, 0.55, 1.0), Color(0.95, 0.25, 0.15), Color(0.25, 0.8, 0.3), Color(1.0, 0.8, 0.15),
	Color(0.72, 0.35, 0.95), Color(1.0, 0.52, 0.1), Color(0.2, 0.85, 0.85), Color(1.0, 0.55, 0.75),
]
const COLOR_NAMES: Array[String] = ["Blau", "Rot", "Grün", "Gelb", "Violett", "Orange", "Türkis", "Rosa"]
## Gehört niemandem.
const NEUTRAL := Color(0.8, 0.75, 0.6)
## Mehr spielen nie mit, siehe `MOST_PLAYERS` in der Simulation.
const MOST := 8

## Je Spieler `faction`, `team`, `start`, `computer` (Stufe oder -1) und `color`, ein Index in `COLORS`
static var seats: Array[Dictionary] = []
## Wer davon an diesem Rechner sitzt, -1 beim Zuschauen
static var own := 0


static func hue(player: int) -> int:
	return seats[player].get("color", player) if player < seats.size() else player


static func color(player: int) -> Color:
	return COLORS[hue(player)] if player >= 0 else NEUTRAL


## Halten die beiden zusammen? Das gilt auch für einen Spieler mit sich selbst, aber nie für niemanden.
static func are_allied(a: int, b: int) -> bool:
	if a < 0 or b < 0:
		return false
	return a == b or a < seats.size() and b < seats.size() and seats[a].team == seats[b].team


static func title(player: int) -> String:
	return "Du" if player == own else "Spieler %d" % (player + 1)


## Alle Gegner dieses Spielers. Wer nur zuschaut, hat keine.
static func foes_of(player: int) -> Array[int]:
	var foes: Array[int] = []
	for other in seats.size():
		if player >= 0 and not are_allied(player, other):
			foes.append(other)
	return foes
