# SPDX-License-Identifier: GPL-3.0-or-later
class_name Settings
extends RefCounted
## Einstellungen des Spielers. Sie liegen in `user://einstellungen.cfg`.

const FILE := "user://einstellungen.cfg"
const QUALITIES: Array[String] = ["Niedrig", "Mittel", "Hoch"]
const SCALES: Array[float] = [0.85, 1.0, 1.15, 1.3, 1.5]

## Index in `QUALITIES`.
var quality := 2
var fullscreen := false
## Kamera wandert, wenn die Maus am Bildschirmrand steht.
var edge_scroll := true
## Größe der Oberfläche.
var scale := 1.0
## Lautstärke von 0 bis 1.
var volume := 0.8


func _init() -> void:
	# Eingebaute Grafik schafft die höchste Stufe selten flüssig.
	if RenderingServer.get_video_adapter_type() != RenderingDevice.DEVICE_TYPE_DISCRETE_GPU:
		quality = 1
	var file := ConfigFile.new()
	if file.load(FILE) == OK:
		quality = clampi(file.get_value("bild", "qualitaet", quality), 0, QUALITIES.size() - 1)
		fullscreen = file.get_value("bild", "vollbild", fullscreen)
		scale = clampf(file.get_value("bild", "groesse", scale), SCALES[0], SCALES[-1])
		edge_scroll = file.get_value("steuerung", "rand", edge_scroll)
		volume = clampf(file.get_value("ton", "lautstaerke", volume), 0.0, 1.0)


func save() -> void:
	var file := ConfigFile.new()
	file.set_value("bild", "qualitaet", quality)
	file.set_value("bild", "vollbild", fullscreen)
	file.set_value("bild", "groesse", scale)
	file.set_value("steuerung", "rand", edge_scroll)
	file.set_value("ton", "lautstaerke", volume)
	file.save(FILE)


func apply(window: Window, environment: Environment, sun: DirectionalLight3D, battlefield: Battlefield, camera: RtsCamera) -> void:
	window.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][quality]
	window.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if quality == 0 else Viewport.SCREEN_SPACE_AA_DISABLED
	environment.ssao_enabled = quality >= 1
	environment.ssil_enabled = quality >= 2
	environment.ssr_enabled = quality >= 2
	sun.directional_shadow_max_distance = [150.0, 220.0, 260.0][quality]
	RenderingServer.directional_shadow_atlas_set_size([2048, 4096, 4096][quality], true)
	RenderingServer.directional_soft_shadow_filter_set_quality([
		RenderingServer.SHADOW_QUALITY_HARD, RenderingServer.SHADOW_QUALITY_SOFT_LOW, RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM,
	][quality])
	battlefield.grass_share = [0.35, 0.7, 1.0][quality]
	battlefield.show_weather = quality >= 1
	window.content_scale_factor = scale
	camera.edge_scroll = edge_scroll
	AudioServer.set_bus_mute(0, volume <= 0.0)
	# Das Ohr empfindet Lautstärke nicht linear.
	AudioServer.set_bus_volume_linear(0, volume * volume)
	if DisplayServer.get_name() != "headless":
		var mode := Window.MODE_FULLSCREEN if fullscreen else Window.MODE_WINDOWED
		if window.mode != mode and (fullscreen or window.mode == Window.MODE_FULLSCREEN):
			window.mode = mode
