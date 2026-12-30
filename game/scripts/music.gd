# SPDX-License-Identifier: GPL-3.0-or-later
class_name Music
extends AudioStreamPlayer
## Titelmusik: beginnt mit dem Vorspann, läuft im Hauptmenü weiter und blendet aus, sobald eine Partie beginnt.
## Fehlt die Datei, bleibt es still.

const THEME := "res://assets/music/theme.ogg"
## Sekunden zum Ein- und Ausblenden
const FADE_IN := 1.5
const FADE_OUT := 2.5

## Soll sie gerade zu hören sein?
var is_wanted := false

var _level := 0.0


func _init() -> void:
	bus = &"Music"
	if ResourceLoader.exists(THEME):
		var theme: AudioStreamOggVorbis = load(THEME)
		theme.loop = true
		stream = theme


func _process(delta: float) -> void:
	_level = move_toward(_level, float(is_wanted), delta / (FADE_IN if is_wanted else FADE_OUT))
	# Das Ohr empfindet Lautstärke nicht linear.
	volume_linear = _level * _level
	if is_wanted and stream and not playing:
		play()
	elif _level <= 0.0 and playing:
		# Beim nächsten Mal beginnt sie von vorn.
		stop()
