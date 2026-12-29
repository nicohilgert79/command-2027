# SPDX-License-Identifier: GPL-3.0-or-later
class_name Landscapes
extends RefCounted
## Karten und das Aussehen ihrer Landschaften. Kopfzeilen einer Karte beginnen mit `!` und nennen
## Name, Landschaft und Beschreibung, zum Beispiel `!landscape desert`.

## Buchstaben ziviler Gebäude auf der Karte, wie `symbol` in `landmarks.ron`
const LANDMARKS := "KFEB"
const SURFACE := preload("res://scripts/surface.gdshader")
## Die mitgelieferten Karten, nach der Zahl ihrer Startplätze geordnet. Die Raffinerie und
## alle für mehr als zwei zeichnet `art/maps.py`.
const MAPS: Array[String] = [
	"flusstal", "schwarzerde", "wadi", "eisfjord", "kleinstadt", "fischerdorf", "alpenpass", "raffinerie",
	"dreilaendereck", "dreibrunnen",
	"containerhafen", "huettenwerk", "gartenstadt", "oase", "polarstation", "talsperre", "autobahnkreuz", "schaerengarten",
	"gipfelring", "seenplatte", "bernsteinkueste", "salzwueste", "packeis", "rangierbahnhof",
	"kohlenrevier", "vorstadtring", "kornkammer", "grossstadt", "karawanenweg", "hochebene",
]

## Hier liegen die Karten des Spielers.
static var own_folder := "user://karten"

## Bodenschichten `layers`: Grundfläche, Abwechslung, kahle Stellen, Ufer und Geröll, Waldboden,
## Straße, weicher Boden. `sizes` ist die Kachel jeder Schicht in Metern.
##
## Bewuchs nach Arten aus `Flora`, mehrfach genannte sind häufiger: `trees` bilden Wälder,
## `undergrowth` wächst darunter, `bank` am Wasser, `open` verstreut auf freiem Feld in `open_share` der
## Zellen, `avenue` in Reihen an Straßen. `crop` steht auf bestellten Feldern.
##
## `houses` ist die Bauweise aus `HouseFactory.STYLES`, `garden` wächst zwischen den Häusern.
##
## Kleinkram aus `PropFactory` mit seiner Zahl: `roadside` steht an Straßen, `meadow` auf freiem Feld,
## `poles` sind Stromleitungen. `animals` nennt Herden und Schwärme aus `Wildlife`.
##
## Nicht jede Landschaft hat: `peaks`, die Höhe der Berge rund um die Karte, und `snow_line`, ab wann darauf
## Schnee liegt. `swell` ist der Seegang, das Wasser reicht dort bis zum Horizont. `shore` ist Kleinkram am
## Strand, `lawn` der in den Gärten. `yard` steht statt Autos auf Parkplätzen, und `backdrop` nennt Bauten aus
## `Backdrop` jenseits des Kartenrands.
const LOOKS: Dictionary[String, Dictionary] = {
	"temperate": {
		layers = ["grass", "meadow", "soil", "gravel", "forest_floor", "road", "soil"],
		tints = [Color(1.0, 0.96, 0.95), Color(0.78, 0.76, 0.66), Color(0.95, 0.95, 0.9), Color(1.1, 1.08, 1.0), Color(0.72, 0.76, 0.72), Color(0.86, 0.84, 0.8), Color(0.62, 0.56, 0.5)],
		sizes = [4.5, 6.5, 5.5, 4.5, 4.5, 5.0, 5.0],
		rock = "rock", rock_tint = Color(1.25, 1.2, 1.1), rock_cover = Color(0.33, 0.36, 0.19, 0.45),
		relief = 1.5, horizon = 22.0, seed = 7, snow = 0.0, dunes = 0.0, fields = 0.0, wetness = 0.7,
		water_deep = Color(0.07, 0.12, 0.115), water_shallow = Color(0.2, 0.26, 0.2), floes = 0.0,
		trees = ["spruce", "spruce", "pine", "oak", "birch"], tree_count = 1500,
		undergrowth = ["fern", "fern", "hazel", "stump", "log"], bank = ["reed", "reed", "reed", "reed", "reed", "reed", "reed", "reed", "reed", "willow"],
		open = ["hazel", "hedge", "fruit", "oak", "birch", "hazel"], open_share = 0.022, avenue = "fruit", crop = "",
		houses = "plaster", garden = ["fruit", "hedge", "hazel", "fruit"], overview_town = Color(0.52, 0.3, 0.23),
		roadside = {"car": 13, "toilet": 3, "hydrant": 3}, meadow = {"bale": 5, "toilet": 2, "barrel": 2}, poles = true,
		animals = {"deer": 3, "crow": 3},
		grass_count = 1100, grass_fresh = Color(0.25, 0.31, 0.11), grass_withered = Color(0.42, 0.4, 0.19), grass_height = 1.0,
		mud = Color(0.36, 0.29, 0.2), dust = 0.7,
		camo = Color(0, 0, 0, 0), cover = Color(0, 0, 0, 0), weather = "",
		overview = Color(0.33, 0.37, 0.19), overview_forest = Color(0.16, 0.24, 0.12), overview_hill = Color(0.45, 0.47, 0.28),
		overview_road = Color(0.55, 0.54, 0.5), overview_soft = Color(0.35, 0.28, 0.19), overview_rock = Color(0.5, 0.48, 0.45),
		sky_top = Color(0.2, 0.36, 0.62), sky_horizon = Color(0.68, 0.74, 0.79), sky_ground = Color(0.17, 0.16, 0.13),
		sun = Color(1, 0.94, 0.84), sun_energy = 2.1, sun_angle = Vector3(-48, -38, 0), ambient = 1.25,
		haze = Color(0.66, 0.72, 0.78), haze_density = 0.0006,
	},
	"steppe": {
		layers = ["meadow", "grass", "soil", "gravel", "forest_floor", "road", "soil"],
		tints = [Color(0.95, 0.88, 0.68), Color(1.05, 0.95, 0.8), Color(0.62, 0.56, 0.5), Color(1.0, 0.96, 0.88), Color(0.74, 0.74, 0.66), Color(0.8, 0.77, 0.7), Color(0.4, 0.36, 0.33)],
		sizes = [6.5, 4.5, 5.5, 4.5, 4.5, 5.0, 5.0],
		rock = "rock", rock_tint = Color(1.2, 1.14, 1.0), rock_cover = Color(0.4, 0.37, 0.2, 0.35),
		relief = 1.1, horizon = 7.0, seed = 19, snow = 0.0, dunes = 0.0, fields = 1.0, wetness = 0.9,
		water_deep = Color(0.08, 0.11, 0.1), water_shallow = Color(0.22, 0.23, 0.16), floes = 0.0,
		trees = ["oak", "poplar", "birch", "oak"], tree_count = 700,
		undergrowth = ["hazel", "shrub", "stump"], bank = ["reed", "reed", "reed", "reed", "reed", "reed", "reed", "reed", "reed", "willow"],
		open = ["shrub", "hazel", "shrub", "fruit", "hedge"], open_share = 0.016, avenue = "poplar", crop = "sunflower",
		houses = "khata", garden = ["fruit", "fruit", "hedge", "shrub"], overview_town = Color(0.36, 0.42, 0.5),
		roadside = {"car": 11, "toilet": 2, "hydrant": 2}, meadow = {"bale": 9, "toilet": 2, "barrel": 2}, poles = true,
		animals = {"deer": 2, "crow": 4},
		grass_count = 1200, grass_fresh = Color(0.37, 0.37, 0.15), grass_withered = Color(0.56, 0.47, 0.21), grass_height = 1.25,
		mud = Color(0.2, 0.165, 0.125), dust = 1.0,
		camo = Color(0, 0, 0, 0), cover = Color(0, 0, 0, 0), weather = "",
		overview = Color(0.46, 0.43, 0.21), overview_forest = Color(0.2, 0.27, 0.12), overview_hill = Color(0.56, 0.53, 0.32),
		overview_road = Color(0.62, 0.6, 0.55), overview_soft = Color(0.22, 0.18, 0.14), overview_rock = Color(0.52, 0.49, 0.44),
		sky_top = Color(0.17, 0.35, 0.66), sky_horizon = Color(0.78, 0.78, 0.74), sky_ground = Color(0.2, 0.18, 0.13),
		sun = Color(1, 0.9, 0.74), sun_energy = 2.2, sun_angle = Vector3(-41, -52, 0), ambient = 1.2,
		haze = Color(0.76, 0.75, 0.7), haze_density = 0.0009,
	},
	"desert": {
		layers = ["sand", "desert", "desert_gravel", "desert_gravel", "meadow", "road", "dunes"],
		tints = [Color(1.02, 0.95, 0.84), Color(1.0, 0.92, 0.8), Color(1.05, 0.92, 0.78), Color(1.05, 0.93, 0.8), Color(0.62, 0.74, 0.5), Color(1.25, 1.1, 0.88), Color(1.0, 0.9, 0.74)],
		sizes = [5.5, 6.0, 5.0, 4.5, 6.0, 5.0, 9.0],
		rock = "desert_rock", rock_tint = Color(1.9, 1.55, 1.2), rock_cover = Color(0.62, 0.5, 0.33, 0.6),
		relief = 1.9, horizon = 30.0, seed = 31, snow = 0.0, dunes = 1.0, fields = 0.0, wetness = 0.0,
		water_deep = Color(0.05, 0.16, 0.16), water_shallow = Color(0.2, 0.34, 0.27), floes = 0.0,
		trees = ["palm", "palm", "palm", "acacia"], tree_count = 220,
		undergrowth = ["shrub", "bunchgrass", "bunchgrass"], bank = ["reed", "reed", "reed", "palm"],
		open = ["thorn", "bunchgrass", "thorn", "bunchgrass", "bunchgrass", "acacia"], open_share = 0.075, avenue = "", crop = "",
		houses = "adobe", garden = ["palm", "shrub", "palm", "thorn"], overview_town = Color(0.6, 0.42, 0.28),
		roadside = {"car": 10, "melon_stand": 4, "toilet": 2}, meadow = {"barrel": 7, "toilet": 2}, poles = true,
		animals = {"camel": 3, "crow": 2},
		grass_count = 0, grass_fresh = Color(0.36, 0.36, 0.18), grass_withered = Color(0.5, 0.43, 0.25), grass_height = 1.3,
		mud = Color(0.6, 0.48, 0.32), dust = 1.7,
		camo = Color(0.6, 0.5, 0.35, 0.82), cover = Color(0.66, 0.54, 0.36, 0.45), weather = "sand",
		overview = Color(0.68, 0.57, 0.39), overview_forest = Color(0.3, 0.36, 0.17), overview_hill = Color(0.78, 0.67, 0.49),
		overview_road = Color(0.5, 0.45, 0.38), overview_soft = Color(0.82, 0.71, 0.48), overview_rock = Color(0.45, 0.35, 0.27),
		sky_top = Color(0.22, 0.42, 0.7), sky_horizon = Color(0.86, 0.8, 0.68), sky_ground = Color(0.4, 0.33, 0.23),
		sun = Color(1, 0.93, 0.8), sun_energy = 2.3, sun_angle = Vector3(-58, -30, 0), ambient = 1.0,
		haze = Color(0.86, 0.76, 0.6), haze_density = 0.0016,
	},
	"arctic": {
		layers = ["snow", "snow_patchy", "snow_soil", "snow_soil", "snow_patchy", "snow_soil", "snow"],
		tints = [Color(0.94, 0.94, 0.94), Color(1.0, 1.0, 1.02), Color(0.95, 0.96, 1.0), Color(0.8, 0.83, 0.88), Color(0.82, 0.83, 0.86), Color(0.62, 0.62, 0.63), Color(0.95, 0.96, 0.98)],
		sizes = [6.0, 7.0, 5.5, 4.5, 5.0, 4.0, 8.0],
		rock = "ice_rock", rock_tint = Color(1.15, 1.17, 1.2), rock_cover = Color(0.8, 0.85, 0.92, 0.95),
		relief = 1.7, horizon = 46.0, seed = 43, snow = 0.72, dunes = 0.35, fields = 0.0, wetness = 0.0,
		water_deep = Color(0.02, 0.055, 0.075), water_shallow = Color(0.09, 0.16, 0.19), floes = 0.62,
		trees = ["spruce", "spruce", "spruce", "pine", "bare"], tree_count = 1300,
		undergrowth = ["log", "stump", "dwarf_birch"], bank = [],
		open = ["dwarf_birch", "dwarf_birch", "dwarf_birch", "spruce", "bare", "log"], open_share = 0.032, avenue = "", crop = "",
		houses = "timber", garden = ["dwarf_birch", "spruce", "bare"], overview_town = Color(0.5, 0.2, 0.17),
		roadside = {"car": 8, "snowman": 3, "toilet": 2}, meadow = {"snowman": 7, "barrel": 5, "toilet": 1}, poles = true,
		animals = {"reindeer": 3, "gull": 2},
		grass_count = 0, grass_fresh = Color(0.5, 0.45, 0.33), grass_withered = Color(0.56, 0.5, 0.38), grass_height = 0.8,
		mud = Color(0.53, 0.55, 0.59), dust = 0.9,
		camo = Color(0.76, 0.79, 0.82, 0.88), cover = Color(0.82, 0.86, 0.92, 0.85), weather = "snow",
		overview = Color(0.78, 0.82, 0.87), overview_forest = Color(0.33, 0.41, 0.4), overview_hill = Color(0.9, 0.93, 0.96),
		overview_road = Color(0.47, 0.47, 0.48), overview_soft = Color(0.68, 0.75, 0.84), overview_rock = Color(0.38, 0.41, 0.45),
		sky_top = Color(0.3, 0.42, 0.58), sky_horizon = Color(0.78, 0.82, 0.86), sky_ground = Color(0.5, 0.54, 0.6),
		sun = Color(1, 0.9, 0.78), sun_energy = 2.0, sun_angle = Vector3(-31, -46, 0), ambient = 0.95,
		haze = Color(0.76, 0.81, 0.87), haze_density = 0.0017,
	},
	"coast": {
		layers = ["grass", "meadow", "sand", "sand", "forest_floor", "road", "sand"],
		tints = [Color(0.96, 1.02, 0.86), Color(0.8, 0.82, 0.66), Color(1.02, 1.0, 0.94), Color(1.1, 1.08, 1.02), Color(0.76, 0.78, 0.7), Color(0.9, 0.89, 0.87), Color(1.12, 1.1, 1.04)],
		sizes = [4.5, 6.5, 5.5, 5.5, 4.5, 5.0, 5.5],
		rock = "rock", rock_tint = Color(1.3, 1.28, 1.24), rock_cover = Color(0.36, 0.4, 0.26, 0.3),
		relief = 1.2, horizon = 9.0, seed = 57, snow = 0.0, dunes = 0.25, fields = 0.0, wetness = 0.25,
		water_deep = Color(0.03, 0.12, 0.17), water_shallow = Color(0.17, 0.33, 0.33), floes = 0.0, swell = 1.0,
		trees = ["pine", "pine", "birch", "oak"], tree_count = 800,
		undergrowth = ["fern", "hazel", "bunchgrass", "log"], bank = [],
		open = ["bunchgrass", "bunchgrass", "hazel", "bunchgrass", "shrub", "pine"], open_share = 0.03, avenue = "birch", crop = "",
		houses = "brick", garden = ["hedge", "hazel", "fruit", "hedge"], overview_town = Color(0.5, 0.24, 0.18),
		roadside = {"car": 10, "hydrant": 3, "bench": 5, "toilet": 2}, meadow = {"bale": 4, "barrel": 3}, poles = true,
		shore = {"beach_chair": 26}, yard = "container", backdrop = {"wind_turbine": 9},
		animals = {"gull": 5, "sheep": 3},
		grass_count = 1000, grass_fresh = Color(0.27, 0.34, 0.15), grass_withered = Color(0.5, 0.48, 0.28), grass_height = 1.1,
		mud = Color(0.5, 0.43, 0.31), dust = 0.8,
		camo = Color(0, 0, 0, 0), cover = Color(0, 0, 0, 0), weather = "",
		overview = Color(0.36, 0.42, 0.24), overview_forest = Color(0.17, 0.26, 0.15), overview_hill = Color(0.5, 0.53, 0.34),
		overview_road = Color(0.57, 0.57, 0.55), overview_soft = Color(0.78, 0.71, 0.53), overview_rock = Color(0.46, 0.46, 0.45),
		sky_top = Color(0.18, 0.4, 0.7), sky_horizon = Color(0.74, 0.82, 0.88), sky_ground = Color(0.1, 0.17, 0.2),
		sun = Color(1, 0.96, 0.89), sun_energy = 2.25, sun_angle = Vector3(-46, -34, 0), ambient = 1.25,
		haze = Color(0.72, 0.8, 0.86), haze_density = 0.0009,
	},
	"alpine": {
		layers = ["meadow", "grass", "gravel", "gravel", "forest_floor", "road", "gravel"],
		tints = [Color(0.68, 0.82, 0.52), Color(0.98, 1.06, 0.92), Color(1.25, 1.3, 1.42), Color(1.4, 1.46, 1.58), Color(0.7, 0.7, 0.68), Color(0.84, 0.84, 0.84), Color(1.5, 1.55, 1.68)],
		sizes = [6.5, 4.5, 5.5, 4.5, 4.5, 5.0, 6.5],
		rock = "rock", rock_tint = Color(1.34, 1.35, 1.38), rock_cover = Color(0.86, 0.9, 0.95, 0.4),
		relief = 2.0, horizon = 26.0, peaks = 74.0, snow_line = 40.0, seed = 71, snow = 0.0, dunes = 0.0, fields = 0.0, wetness = 0.1,
		water_deep = Color(0.03, 0.15, 0.17), water_shallow = Color(0.2, 0.4, 0.4), floes = 0.0,
		trees = ["spruce", "spruce", "spruce", "pine"], tree_count = 1700,
		undergrowth = ["fern", "fern", "stump", "log"], bank = ["dwarf_birch", "willow", "reed", "reed"],
		open = ["spruce", "dwarf_birch", "hazel", "spruce", "stump", "log"], open_share = 0.022, avenue = "", crop = "",
		houses = "chalet", garden = ["fruit", "spruce", "hazel"], overview_town = Color(0.4, 0.27, 0.17),
		roadside = {"car": 9, "signpost": 7, "bench": 6, "hydrant": 2}, meadow = {"bale": 6, "log_pile": 7, "bench": 3, "toilet": 1}, poles = true,
		animals = {"chamois": 4, "crow": 2},
		grass_count = 1000, grass_fresh = Color(0.24, 0.35, 0.12), grass_withered = Color(0.44, 0.46, 0.2), grass_height = 0.8,
		mud = Color(0.4, 0.36, 0.3), dust = 0.7,
		camo = Color(0, 0, 0, 0), cover = Color(0, 0, 0, 0), weather = "",
		overview = Color(0.33, 0.43, 0.2), overview_forest = Color(0.12, 0.22, 0.14), overview_hill = Color(0.52, 0.57, 0.4),
		overview_road = Color(0.56, 0.56, 0.56), overview_soft = Color(0.6, 0.6, 0.6), overview_rock = Color(0.74, 0.76, 0.8),
		sky_top = Color(0.1, 0.27, 0.6), sky_horizon = Color(0.64, 0.76, 0.88), sky_ground = Color(0.2, 0.22, 0.22),
		sun = Color(1, 0.96, 0.9), sun_energy = 2.35, sun_angle = Vector3(-50, -46, 0), ambient = 1.15,
		haze = Color(0.66, 0.76, 0.87), haze_density = 0.0009,
	},
	"industrial": {
		layers = ["meadow", "gravel", "soil", "gravel", "forest_floor", "road", "soil"],
		tints = [Color(0.68, 0.76, 0.6), Color(1.12, 1.16, 1.22), Color(0.72, 0.72, 0.74), Color(1.0, 1.02, 1.06), Color(0.66, 0.68, 0.64), Color(0.82, 0.82, 0.82), Color(0.3, 0.29, 0.29)],
		sizes = [6.5, 4.0, 5.5, 4.5, 4.5, 5.0, 5.0],
		rock = "rock", rock_tint = Color(0.95, 0.88, 0.82), rock_cover = Color(0.3, 0.3, 0.22, 0.25),
		relief = 0.8, horizon = 8.0, seed = 83, snow = 0.0, dunes = 0.0, fields = 0.0, wetness = 1.0,
		water_deep = Color(0.045, 0.07, 0.065), water_shallow = Color(0.15, 0.17, 0.12), floes = 0.0,
		trees = ["birch", "birch", "poplar", "bare", "oak"], tree_count = 650,
		undergrowth = ["hazel", "shrub", "stump"], bank = ["reed", "reed", "reed", "reed", "willow"],
		open = ["birch", "shrub", "hazel", "shrub", "bare"], open_share = 0.016, avenue = "poplar", crop = "",
		houses = "works", garden = ["shrub", "birch", "hazel"], overview_town = Color(0.45, 0.4, 0.37),
		roadside = {"car": 12, "lorry": 8, "hydrant": 5, "container": 6}, meadow = {"barrel": 8, "container": 9, "cable_drum": 8, "toilet": 2}, poles = true,
		yard = "container", backdrop = {"cooling_tower": 3, "smokestack": 5, "wind_turbine": 2},
		animals = {"crow": 5},
		grass_count = 650, grass_fresh = Color(0.29, 0.31, 0.17), grass_withered = Color(0.45, 0.41, 0.26), grass_height = 1.1,
		mud = Color(0.2, 0.18, 0.165), dust = 1.0,
		camo = Color(0, 0, 0, 0), cover = Color(0, 0, 0, 0), weather = "",
		overview = Color(0.37, 0.37, 0.3), overview_forest = Color(0.2, 0.25, 0.15), overview_hill = Color(0.46, 0.45, 0.39),
		overview_road = Color(0.6, 0.6, 0.59), overview_soft = Color(0.17, 0.16, 0.15), overview_rock = Color(0.42, 0.38, 0.35),
		sky_top = Color(0.35, 0.42, 0.5), sky_horizon = Color(0.74, 0.72, 0.66), sky_ground = Color(0.17, 0.16, 0.15),
		sun = Color(1, 0.93, 0.82), sun_energy = 2.3, sun_angle = Vector3(-43, -50, 0), ambient = 1.5,
		haze = Color(0.76, 0.76, 0.74), haze_density = 0.0008,
	},
	"suburb": {
		layers = ["grass", "meadow", "soil", "gravel", "forest_floor", "road", "soil"],
		tints = [Color(0.88, 1.12, 0.9), Color(0.64, 0.74, 0.52), Color(0.9, 0.88, 0.82), Color(1.15, 1.14, 1.1), Color(0.74, 0.76, 0.7), Color(0.92, 0.91, 0.9), Color(0.66, 0.6, 0.52)],
		sizes = [4.0, 6.5, 5.5, 4.5, 4.5, 5.0, 5.0],
		rock = "rock", rock_tint = Color(1.25, 1.22, 1.16), rock_cover = Color(0.34, 0.4, 0.2, 0.4),
		relief = 1.0, horizon = 11.0, seed = 97, snow = 0.0, dunes = 0.0, fields = 0.0, wetness = 0.5,
		water_deep = Color(0.05, 0.12, 0.13), water_shallow = Color(0.2, 0.3, 0.26), floes = 0.0,
		trees = ["oak", "birch", "oak", "spruce"], tree_count = 900,
		undergrowth = ["hazel", "fern", "hazel", "stump"], bank = ["reed", "reed", "reed", "reed", "reed", "willow"],
		open = ["oak", "birch", "hazel", "fruit", "hedge"], open_share = 0.016, avenue = "oak", crop = "",
		houses = "suburb", garden = ["hedge", "hedge", "fruit", "hazel", "hedge"], overview_town = Color(0.58, 0.46, 0.4),
		roadside = {"car": 24, "hydrant": 6, "bench": 8, "bin": 12}, meadow = {"bench": 5, "playground": 5, "toilet": 1, "trolley": 2}, poles = true,
		lawn = {"trampoline": 14, "pool": 12, "barbecue": 14, "bin": 12}, backdrop = {"tower_block": 14, "water_tower": 1},
		animals = {"crow": 3, "deer": 1},
		grass_count = 850, grass_fresh = Color(0.2, 0.33, 0.1), grass_withered = Color(0.36, 0.42, 0.17), grass_height = 0.6,
		mud = Color(0.36, 0.3, 0.21), dust = 0.7,
		camo = Color(0, 0, 0, 0), cover = Color(0, 0, 0, 0), weather = "",
		overview = Color(0.31, 0.42, 0.19), overview_forest = Color(0.15, 0.25, 0.12), overview_hill = Color(0.42, 0.51, 0.29),
		overview_road = Color(0.6, 0.6, 0.58), overview_soft = Color(0.38, 0.31, 0.21), overview_rock = Color(0.5, 0.49, 0.46),
		sky_top = Color(0.16, 0.36, 0.66), sky_horizon = Color(0.7, 0.79, 0.86), sky_ground = Color(0.16, 0.17, 0.13),
		sun = Color(1, 0.96, 0.87), sun_energy = 2.2, sun_angle = Vector3(-52, -40, 0), ambient = 1.25,
		haze = Color(0.68, 0.76, 0.82), haze_density = 0.0007,
	},
}


## Alle Karten: die mitgelieferten mit ihrem Namen, danach die eigenen mit ihrem Pfad.
static func all() -> Array[String]:
	var maps := MAPS.duplicate()
	if DirAccess.dir_exists_absolute(own_folder):
		for file in DirAccess.get_files_at(own_folder):
			if file.ends_with(".txt") and is_sound(read(own_folder.path_join(file))):
				maps.append(own_folder.path_join(file))
	return maps


## Taugt der Text als Karte? Eigene Karten kommen auch aus fremder Hand.
static func is_sound(map: String) -> bool:
	if not LOOKS.has(about(map).landscape):
		return false
	var lines := rows(map)
	return not lines.is_empty() and lines.size() <= MapDraft.LARGEST and lines[0].length() <= MapDraft.LARGEST and RtsSimulation.starts(map).size() >= 2


## Inhalt der Kartendatei.
static func read(map: String) -> String:
	return FileAccess.get_file_as_string(map if map.contains("/") else "res://data/maps/%s.txt" % map)


## Zellen der Startplätze, nach ihrer Nummer geordnet
static func starts(map: String) -> Array[Vector2i]:
	var found: Dictionary[int, Vector2i] = {}
	var lines := rows(map)
	for y in lines.size():
		for number in range(1, 10):
			var x := lines[y].find(str(number))
			if x >= 0:
				found[number] = Vector2i(x, y)
	var numbers := found.keys()
	numbers.sort()
	var places: Array[Vector2i] = []
	for number: int in numbers:
		places.append(found[number])
	return places


## Kopfzeilen: `name`, `landscape` und `text`.
static func about(map: String) -> Dictionary[String, String]:
	var notes: Dictionary[String, String] = {"name": "", "landscape": "temperate", "text": ""}
	for line in map.split("\n"):
		if line.begins_with("!"):
			notes[line.get_slice(" ", 0).substr(1)] = line.substr(line.find(" ") + 1)
	return notes


## Zeilen mit den Zellen.
static func rows(map: String) -> PackedStringArray:
	var result := PackedStringArray()
	for line in map.split("\n", false):
		if not line.begins_with("!"):
			result.append(line)
	return result


## Richtung zu einer Nachbarzelle mit diesem Zeichen, sonst (0, 0)
static func beside(cells: PackedStringArray, cell: Vector2i, symbol: String) -> Vector2i:
	for side: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		var at := cell + side
		if at.y >= 0 and at.y < cells.size() and at.x >= 0 and at.x < cells[0].length() and cells[at.y][at.x] == symbol:
			return side
	return Vector2i.ZERO


static func look(map: String) -> Dictionary:
	return LOOKS[about(map).landscape]


## Übersichtskarte mit einem Bildpunkt je Zelle.
static func overview(map: String) -> Image:
	var colors := look(map)
	var lines := rows(map)
	var tones: Dictionary[String, Color] = {}
	var picture := Image.create(lines[0].length(), lines.size(), false, Image.FORMAT_RGB8)
	for y in picture.get_height():
		for x in picture.get_width():
			var symbol := lines[y][x]
			if not tones.has(symbol):
				tones[symbol] = tone(colors, symbol)
			picture.set_pixel(x, y, tones[symbol])
	return picture


## Farbe eines Zeichens auf der Übersicht. `colors` ist einer der Einträge aus `LOOKS`.
static func tone(colors: Dictionary, symbol: String) -> Color:
	match symbol:
		"~": return (colors.water_shallow as Color).lightened(0.12)
		"#": return colors.overview_rock
		"f": return colors.overview_forest
		"^": return colors.overview_hill
		"=": return colors.overview_road
		":": return colors.overview_soft
		"h": return colors.overview_town
		"H": return (colors.overview_town as Color).lightened(0.12)
		"R", "T": return (colors.overview_town as Color).lightened(0.25)
		"P": return (colors.overview_road as Color).lightened(0.15)
		"g": return (colors.overview_road as Color).darkened(0.45)
	return colors.overview


## Himmel, Licht und Dunst.
static func light(look: Dictionary, environment: Environment, sun: DirectionalLight3D) -> void:
	var sky := environment.sky.sky_material as ProceduralSkyMaterial
	sky.sky_top_color = look.sky_top
	sky.sky_horizon_color = look.sky_horizon
	sky.ground_bottom_color = look.sky_ground
	sky.ground_horizon_color = (look.sky_horizon as Color).darkened(0.15)
	environment.ambient_light_energy = look.ambient
	environment.fog_light_color = look.haze
	environment.fog_density = look.haze_density
	sun.light_color = look.sun
	sun.light_energy = look.sun_energy
	sun.rotation_degrees = look.sun_angle


static func texture(material: String, kind: String) -> Texture2D:
	return load("res://assets/textures/%s_%s.webp" % [material, kind])


## Alle Bodenschichten in einer Textur, so genügen dem Shader zwei statt vierzehn.
static func stack(materials: Array, kind: String) -> Texture2DArray:
	var pictures: Array[Image] = []
	for material: String in materials:
		var picture := texture(material, kind).get_image()
		if picture == null or picture.is_empty():
			return null  # ohne Grafik gibt es keine Bilder
		pictures.append(picture)
	var result := Texture2DArray.new()
	result.create_from_images(pictures)
	return result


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
