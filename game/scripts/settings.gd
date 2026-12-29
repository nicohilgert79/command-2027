# SPDX-License-Identifier: GPL-3.0-or-later
class_name Settings
extends RefCounted
## Einstellungen des Spielers. Sie liegen in `user://einstellungen.cfg`.

const FILE := "user://einstellungen.cfg"
const QUALITIES: Array[String] = ["Niedrig", "Mittel", "Hoch"]
const SCALES: Array[float] = [0.85, 1.0, 1.15, 1.3, 1.5]

## Index in `QUALITIES`.
var quality := 2
var fullscreen := true
## Kamera wandert, wenn die Maus am Bildschirmrand steht.
var edge_scroll := true
## Tempo der Kamera beim Verschieben.
var scroll_speed := 1.0
## Größe der Oberfläche.
var scale := 1.0
## Zeigt ein kleines Bild aus der Kamera, wenn ein eigener Trupp eine Drohne steuert.
var drone_picture := true
## Lautstärken von 0 bis 1: insgesamt und je Bereich
var volume := 0.8
var battle_volume := 1.0
var voice_volume := 1.0
var ambience_volume := 1.0

## Welche Sprache unten im Bild mitzulesen ist
enum Subtitles { NONE, FOREIGN, ALL }
const SUBTITLES: Array[String] = ["Aus", "Nur Fremdsprachen", "Alles"]
var subtitles := Subtitles.FOREIGN

## Grundlautstärke je Bereich, wie sie in `default_bus_layout.tres` abgestimmt ist
static var _levels: Dictionary[StringName, float] = {}


func _init() -> void:
	# Tests lassen die Daten des Spielers in Ruhe.
	if DisplayServer.get_name() != "headless":
		OldFolder.fetch()
	# Eingebaute Grafik schafft die höchste Stufe selten flüssig.
	if RenderingServer.get_video_adapter_type() != RenderingDevice.DEVICE_TYPE_DISCRETE_GPU:
		quality = 1
	var file := ConfigFile.new()
	if file.load(FILE) == OK:
		quality = clampi(file.get_value("bild", "qualitaet", quality), 0, QUALITIES.size() - 1)
		fullscreen = file.get_value("bild", "vollbild", fullscreen)
		scale = clampf(file.get_value("bild", "groesse", scale), SCALES[0], SCALES[-1])
		drone_picture = file.get_value("bild", "drohnenkamera", drone_picture)
		edge_scroll = file.get_value("steuerung", "rand", edge_scroll)
		scroll_speed = clampf(file.get_value("steuerung", "tempo", scroll_speed), 0.5, 2.0)
		volume = clampf(file.get_value("ton", "lautstaerke", volume), 0.0, 1.0)
		battle_volume = clampf(file.get_value("ton", "gefecht", battle_volume), 0.0, 1.0)
		voice_volume = clampf(file.get_value("ton", "sprache", voice_volume), 0.0, 1.0)
		ambience_volume = clampf(file.get_value("ton", "umgebung", ambience_volume), 0.0, 1.0)
		subtitles = clampi(file.get_value("ton", "untertitel", subtitles), 0, SUBTITLES.size() - 1) as Subtitles


func save() -> void:
	var file := ConfigFile.new()
	file.set_value("bild", "qualitaet", quality)
	file.set_value("bild", "vollbild", fullscreen)
	file.set_value("bild", "groesse", scale)
	file.set_value("bild", "drohnenkamera", drone_picture)
	file.set_value("steuerung", "rand", edge_scroll)
	file.set_value("steuerung", "tempo", scroll_speed)
	file.set_value("ton", "lautstaerke", volume)
	file.set_value("ton", "gefecht", battle_volume)
	file.set_value("ton", "sprache", voice_volume)
	file.set_value("ton", "umgebung", ambience_volume)
	file.set_value("ton", "untertitel", subtitles)
	file.save(FILE)


func apply(window: Window, environment: Environment, sun: DirectionalLight3D, battlefield: Battlefield, camera: RtsCamera) -> void:
	window.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][quality]
	window.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if quality == 0 else Viewport.SCREEN_SPACE_AA_DISABLED
	environment.ssao_enabled = quality >= 1
	environment.ssil_enabled = quality >= 2
	environment.ssr_enabled = quality >= 2
	camera.sun = sun
	camera.shadow_range = [150.0, 220.0, 260.0][quality]
	RenderingServer.directional_shadow_atlas_set_size([2048, 4096, 4096][quality], true)
	RenderingServer.directional_soft_shadow_filter_set_quality([
		RenderingServer.SHADOW_QUALITY_HARD, RenderingServer.SHADOW_QUALITY_SOFT_LOW, RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM,
	][quality])
	battlefield.grass_share = [0.35, 0.7, 1.0][quality]
	battlefield.show_weather = quality >= 1
	window.content_scale_factor = scale
	camera.edge_scroll = edge_scroll
	camera.scroll_speed = scroll_speed
	_set_level(&"Master", volume)
	_set_level(&"Battle", battle_volume)
	_set_level(&"Voice", voice_volume)
	_set_level(&"Ambience", ambience_volume)
	if DisplayServer.get_name() != "headless":
		_apply_mode(window)


static func _set_level(area: StringName, share: float) -> void:
	var bus := AudioServer.get_bus_index(area)
	if not _levels.has(area):
		_levels[area] = AudioServer.get_bus_volume_linear(bus)
	AudioServer.set_bus_mute(bus, share <= 0.0)
	# Das Ohr empfindet Lautstärke nicht linear.
	AudioServer.set_bus_volume_linear(bus, _levels[area] * share * share)


## Das Spiel startet laut Projekteinstellung im Vollbild, damit kein Fenster aufblitzt.
func _apply_mode(window: Window) -> void:
	var is_fullscreen := window.mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]
	if fullscreen and not is_fullscreen:
		window.mode = Window.MODE_FULLSCREEN
	elif is_fullscreen and not fullscreen:
		window.mode = Window.MODE_WINDOWED
		# Ohne eigene Größe bliebe das Fenster so groß wie der Bildschirm.
		var room := DisplayServer.screen_get_usable_rect(window.current_screen).size
		window.size = Vector2i(_project_size("width"), _project_size("height")).min(room * 9 / 10)
		window.move_to_center()


func _project_size(side: String) -> int:
	return ProjectSettings.get_setting("display/window/size/viewport_" + side)
