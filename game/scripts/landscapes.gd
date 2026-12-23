# SPDX-License-Identifier: GPL-3.0-or-later
class_name Landscapes
extends RefCounted
## Aussehen der Landschaften. Eine Karte nennt ihre Landschaft in der ersten Zeile, zum Beispiel
## `!temperate`.

const SURFACE := preload("res://scripts/surface.gdshader")

const LOOKS: Dictionary[String, Dictionary] = {
	"temperate": {
		name = "Mitteleuropa",
		# Bodenschichten: Grundfläche, Abwechslung, kahle Stellen, Ufer und Geröll, Waldboden
		layers = ["grass", "meadow", "soil", "gravel", "forest_floor"],
		tints = [Color(1.0, 0.96, 0.95), Color(0.78, 0.76, 0.66), Color(0.95, 0.95, 0.9), Color(1.1, 1.08, 1.0), Color(0.72, 0.76, 0.72)],
		rock = "rock", rock_tint = Color(1.25, 1.2, 1.1), rock_cover = Color(0.33, 0.36, 0.19, 0.45),
		relief = 1.5, horizon = 22.0, seed = 7, snow = 0.0,
		water_deep = Color(0.07, 0.12, 0.115), water_shallow = Color(0.2, 0.26, 0.2),
		trees = ["spruce", "spruce", "pine", "oak", "birch"], tree_count = 1500,
		grass_count = 1100, grass_fresh = Color(0.25, 0.31, 0.11), grass_withered = Color(0.42, 0.4, 0.19),
		mud = Color(0.36, 0.29, 0.2), dust = 0.7, overview = Color(0.33, 0.37, 0.19),
	},
}


static func look(id: String) -> Dictionary:
	return LOOKS.get(id, LOOKS["temperate"])


static func texture(material: String, kind: String) -> Texture2D:
	return load("res://assets/textures/%s_%s.webp" % [material, kind])


## Material aus einer fotografierten Oberfläche. `size` ist die Kachel in Metern, `cover` liegt auf
## allem, was nach oben zeigt, etwa Moos oder Schnee.
static func surface(picture: String, tint: Color, size: float, cover := Color(0, 0, 0, 0)) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = SURFACE
	material.set_shader_parameter("color_map", texture(picture, "c"))
	material.set_shader_parameter("normal_map", texture(picture, "n"))
	material.set_shader_parameter("noise_map", Battlefield.NOISE)
	material.set_shader_parameter("tint", tint)
	material.set_shader_parameter("size", size)
	material.set_shader_parameter("cover", cover)
	return material
