# SPDX-License-Identifier: GPL-3.0-or-later
class_name Settings
extends RefCounted
## Einstellungen des Spielers. Sie liegen in `user://einstellungen.cfg`, die Tasten verwaltet `Keys`.

const FILE := "user://einstellungen.cfg"
const QUALITIES: Array[String] = ["Niedrig", "Mittel", "Hoch"]
const SHADOWS: Array[String] = ["Aus", "Niedrig", "Mittel", "Hoch"]
const EFFECTS: Array[String] = ["Aus", "Einfach", "Voll"]
const SMOOTHINGS: Array[String] = ["Aus", "Einfach", "2-fach", "4-fach"]
const GROWTHS: Array[String] = ["Wenig", "Mittel", "Dicht"]
## Was jede Voreinstellung aus `QUALITIES` an Einzelwerten bedeutet
const PRESETS: Array[Dictionary] = [
	{shadows = 1, effects = 0, smoothing = 1, growth = 0, weather = false},
	{shadows = 2, effects = 1, smoothing = 2, growth = 1, weather = true},
	{shadows = 3, effects = 2, smoothing = 3, growth = 2, weather = true},
]
const SCALES: Array[float] = [0.85, 1.0, 1.15, 1.3, 1.5]
## Bilder je Sekunde. Bei `SCREEN_RATE` gibt der Bildschirm den Takt vor.
const SCREEN_RATE := 0
const NO_LIMIT := -1
const FRAME_RATES: Array[int] = [SCREEN_RATE, 30, 60, 90, 120, 144, NO_LIMIT]

## Einzelwerte der Grafik, siehe `PRESETS`
var shadows := 3
var effects := 2
var smoothing := 3
var growth := 2
var weather := true
## Voreinstellung, der die Einzelwerte entsprechen, sonst -1
var quality: int:
	get: return PRESETS.find_custom(func(preset: Dictionary) -> bool:
		return preset.keys().all(func(part: String) -> bool: return get(part) == preset[part]))
	set(value):
		for part: String in PRESETS[value]:
			set(part, PRESETS[value][part])
var frame_rate := SCREEN_RATE
## 1 ist so hell wie vorgesehen.
var brightness := 1.0
var fullscreen := true
## Bildschirm, auf dem das Spiel läuft, -1: wo es sich öffnet
var screen := -1
## Kamera wandert, wenn die Maus am Bildschirmrand steht.
var edge_scroll := true
## Tempo der Kamera beim Verschieben und beim Zoomen
var scroll_speed := 1.0
var zoom_speed := 1.0
## Befehle gibt die linke Maustaste statt der rechten.
var left_orders := false
## Größe der Oberfläche.
var scale := 1.0
## Zeigt ein kleines Bild aus der Kamera, wenn ein eigener Trupp eine Drohne steuert.
var drone_picture := true
## Farben, die auch bei Farbenblindheit gut zu unterscheiden sind
var safe_colors := false
## Zeigt beim Start den Vorspann und hinter dem Menü ein Gefecht statt eines Standbilds.
var intro := true
var menu_battle := true
## Lautstärken von 0 bis 1: insgesamt und je Bereich
var volume := 0.8
var battle_volume := 1.0
var voice_volume := 1.0
var ambience_volume := 1.0
var music_volume := 1.0

## Welche Sprache unten im Bild mitzulesen ist
enum Subtitles { NONE, FOREIGN, ALL }
const SUBTITLES: Array[String] = ["Aus", "Nur Fremdsprachen", "Alles"]
var subtitles := Subtitles.FOREIGN
const SUBTITLE_SIZES: Dictionary[int, String] = {19: "Normal", 25: "Groß", 32: "Sehr groß"}
var subtitle_size := 19

## Über welchen Einheiten und Gebäuden der Lebensbalken steht. Ausgewählte haben ihn immer.
enum Bars { SELECTED, DAMAGED, ALWAYS }
const BARS: Array[String] = ["Nur bei Ausgewählten", "Bei Schäden", "Immer"]
var bars := Bars.DAMAGED

## Dämpft Gefecht und Umgebung, solange hinter dem Menü gekämpft wird. Wird nicht gespeichert.
var hush := 1.0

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
	if file.load(FILE) == OK and DisplayServer.get_name() != "headless":
		read(file)
	else:
		Keys.apply()


func read(file: ConfigFile) -> void:
	# Bis Ende 2026 gab es nur die Voreinstellungen.
	quality = clampi(file.get_value("bild", "qualitaet", maxi(quality, 1)), 0, QUALITIES.size() - 1)
	shadows = clampi(file.get_value("bild", "schatten", shadows), 0, SHADOWS.size() - 1)
	effects = clampi(file.get_value("bild", "effekte", effects), 0, EFFECTS.size() - 1)
	smoothing = clampi(file.get_value("bild", "kanten", smoothing), 0, SMOOTHINGS.size() - 1)
	growth = clampi(file.get_value("bild", "bewuchs", growth), 0, GROWTHS.size() - 1)
	weather = file.get_value("bild", "wetter", weather)
	frame_rate = file.get_value("bild", "bildrate", frame_rate)
	if frame_rate not in FRAME_RATES:
		frame_rate = SCREEN_RATE
	brightness = clampf(file.get_value("bild", "helligkeit", brightness), 0.7, 1.4)
	fullscreen = file.get_value("bild", "vollbild", fullscreen)
	screen = file.get_value("bild", "bildschirm", screen)
	scale = clampf(file.get_value("bild", "groesse", scale), SCALES[0], SCALES[-1])
	drone_picture = file.get_value("bild", "drohnenkamera", drone_picture)
	intro = file.get_value("bild", "vorspann", intro)
	menu_battle = file.get_value("bild", "menuegefecht", menu_battle)
	edge_scroll = file.get_value("steuerung", "rand", edge_scroll)
	scroll_speed = clampf(file.get_value("steuerung", "tempo", scroll_speed), 0.5, 2.0)
	zoom_speed = clampf(file.get_value("steuerung", "zoom", zoom_speed), 0.5, 2.5)
	left_orders = file.get_value("steuerung", "links", left_orders)
	safe_colors = file.get_value("lesbarkeit", "farben", safe_colors)
	subtitle_size = file.get_value("lesbarkeit", "untertitelgroesse", subtitle_size)
	if not SUBTITLE_SIZES.has(subtitle_size):
		subtitle_size = SUBTITLE_SIZES.keys()[0]
	bars = clampi(file.get_value("lesbarkeit", "balken", bars), 0, BARS.size() - 1) as Bars
	volume = clampf(file.get_value("ton", "lautstaerke", volume), 0.0, 1.0)
	battle_volume = clampf(file.get_value("ton", "gefecht", battle_volume), 0.0, 1.0)
	voice_volume = clampf(file.get_value("ton", "sprache", voice_volume), 0.0, 1.0)
	ambience_volume = clampf(file.get_value("ton", "umgebung", ambience_volume), 0.0, 1.0)
	music_volume = clampf(file.get_value("ton", "musik", music_volume), 0.0, 1.0)
	subtitles = clampi(file.get_value("ton", "untertitel", subtitles), 0, SUBTITLES.size() - 1) as Subtitles
	Keys.read(file)


func save() -> void:
	if DisplayServer.get_name() != "headless":
		write().save(FILE)


func write() -> ConfigFile:
	var file := ConfigFile.new()
	file.set_value("bild", "schatten", shadows)
	file.set_value("bild", "effekte", effects)
	file.set_value("bild", "kanten", smoothing)
	file.set_value("bild", "bewuchs", growth)
	file.set_value("bild", "wetter", weather)
	file.set_value("bild", "bildrate", frame_rate)
	file.set_value("bild", "helligkeit", brightness)
	file.set_value("bild", "vollbild", fullscreen)
	file.set_value("bild", "bildschirm", screen)
	file.set_value("bild", "groesse", scale)
	file.set_value("bild", "drohnenkamera", drone_picture)
	file.set_value("bild", "vorspann", intro)
	file.set_value("bild", "menuegefecht", menu_battle)
	file.set_value("steuerung", "rand", edge_scroll)
	file.set_value("steuerung", "tempo", scroll_speed)
	file.set_value("steuerung", "zoom", zoom_speed)
	file.set_value("steuerung", "links", left_orders)
	file.set_value("lesbarkeit", "farben", safe_colors)
	file.set_value("lesbarkeit", "untertitelgroesse", subtitle_size)
	file.set_value("lesbarkeit", "balken", bars)
	file.set_value("ton", "lautstaerke", volume)
	file.set_value("ton", "gefecht", battle_volume)
	file.set_value("ton", "sprache", voice_volume)
	file.set_value("ton", "umgebung", ambience_volume)
	file.set_value("ton", "musik", music_volume)
	file.set_value("ton", "untertitel", subtitles)
	Keys.write(file)
	return file


func apply(window: Window, environment: Environment, sun: DirectionalLight3D, battlefield: Battlefield, camera: RtsCamera) -> void:
	window.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][smoothing]
	window.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if smoothing == 1 else Viewport.SCREEN_SPACE_AA_DISABLED
	environment.ssao_enabled = effects >= 1
	environment.ssil_enabled = effects >= 2
	environment.ssr_enabled = effects >= 2
	environment.adjustment_brightness = brightness
	camera.sun = sun
	sun.shadow_enabled = shadows > 0
	camera.shadow_range = [150.0, 150.0, 220.0, 260.0][shadows]
	RenderingServer.directional_shadow_atlas_set_size([2048, 2048, 4096, 4096][shadows], true)
	RenderingServer.directional_soft_shadow_filter_set_quality([
		RenderingServer.SHADOW_QUALITY_HARD, RenderingServer.SHADOW_QUALITY_HARD, RenderingServer.SHADOW_QUALITY_SOFT_LOW,
		RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM,
	][shadows])
	battlefield.grass_share = [0.35, 0.7, 1.0][growth]
	battlefield.show_weather = weather
	window.content_scale_factor = scale
	camera.edge_scroll = edge_scroll
	camera.scroll_speed = scroll_speed
	camera.zoom_speed = zoom_speed
	_set_level(&"Master", volume)
	muffle(hush)
	_set_level(&"Voice", voice_volume)
	_set_level(&"Music", music_volume)
	if DisplayServer.get_name() != "headless":
		Engine.max_fps = maxi(frame_rate, 0)
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED if frame_rate == NO_LIMIT else DisplayServer.VSYNC_ENABLED)
		_apply_mode(window)


func muffle(share: float) -> void:
	hush = share
	_set_level(&"Battle", battle_volume * hush)
	_set_level(&"Ambience", ambience_volume * hush)


static func _set_level(area: StringName, share: float) -> void:
	var bus := AudioServer.get_bus_index(area)
	if not _levels.has(area):
		_levels[area] = AudioServer.get_bus_volume_linear(bus)
	AudioServer.set_bus_mute(bus, share <= 0.0)
	# Das Ohr empfindet Lautstärke nicht linear.
	AudioServer.set_bus_volume_linear(bus, _levels[area] * share * share)


## Im gewöhnlichen Vollbild blendet macOS am Rand Menüleiste und Dock ein, genau dort, wo die Maus die Karte schiebt.
static func fullscreen_mode() -> Window.Mode:
	return Window.MODE_EXCLUSIVE_FULLSCREEN if OS.get_name() == "macOS" else Window.MODE_FULLSCREEN


## Das Spiel startet laut Projekteinstellung im Vollbild, damit kein Fenster aufblitzt.
func _apply_mode(window: Window) -> void:
	var is_fullscreen := window.mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]
	if screen >= 0 and screen < DisplayServer.get_screen_count() and window.current_screen != screen:
		# Im Vollbild lässt sich ein Fenster nicht überall verschieben.
		if is_fullscreen:
			window.mode = Window.MODE_WINDOWED
			is_fullscreen = false
		window.current_screen = screen
	if fullscreen and not is_fullscreen:
		window.mode = fullscreen_mode()
	elif is_fullscreen and not fullscreen:
		window.mode = Window.MODE_WINDOWED
		# Ohne eigene Größe bliebe das Fenster so groß wie der Bildschirm.
		var room := DisplayServer.screen_get_usable_rect(window.current_screen).size
		window.size = Vector2i(_project_size("width"), _project_size("height")).min(room * 9 / 10)
		window.move_to_center()


func _project_size(side: String) -> int:
	return ProjectSettings.get_setting("display/window/size/viewport_" + side)
