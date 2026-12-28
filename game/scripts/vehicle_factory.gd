# SPDX-License-Identifier: GPL-3.0-or-later
class_name VehicleFactory
extends RefCounted
## Baut die Fahrzeuge aus Körpern. Maße, Umrisse und Anbauten sind den Vorbildern nachempfunden,
## damit man die Typen an der Silhouette erkennt.

const PAINT_SHADER := preload("res://scripts/paint.gdshader")
const TRACK_SHADER := preload("res://scripts/track.gdshader")

## Anstrich je Fraktion, in der Reihenfolge von `Faction` im Simulationskern. `pattern` wie im
## Lackshader: 0 einfarbig, 1 Flecken, 2 Pixel.
const PAINT: Array[Dictionary] = [
	{base = Color(0.6, 0.51, 0.37), second = Color(0.6, 0.51, 0.37), third = Color(0.6, 0.51, 0.37), pattern = 0},
	{base = Color(0.29, 0.34, 0.23), second = Color(0.33, 0.25, 0.18), third = Color(0.1, 0.105, 0.1), pattern = 1},
	{base = Color(0.42, 0.42, 0.27), second = Color(0.27, 0.32, 0.18), third = Color(0.6, 0.55, 0.38), pattern = 2},
	{base = Color(0.29, 0.33, 0.22), second = Color(0.46, 0.41, 0.27), third = Color(0.17, 0.2, 0.14), pattern = 1},
	{base = Color(0.32, 0.36, 0.25), second = Color(0.2, 0.245, 0.17), third = Color(0.47, 0.46, 0.35), pattern = 2},
]

## Kettenfahrzeuge. `size` ist Länge, Höhe der Wanne und Breite in Metern. `turret` sind Lagen
## von unten nach oben, jede die rechte Hälfte der Draufsicht von vorne nach hinten mit Höhe.
## Die übrigen Angaben schalten Anbauten ein.
const TRACKED: Dictionary[String, Dictionary] = {
	"m1a2_sepv3": {
		size = Vector3(7.9, 1.45, 3.66), wheels = 7, wheel = 0.32, skirt = "panels", turret_x = 0.2,
		turret = [
			[[Vector2(2.1, 0.0), Vector2(2.1, 0.5), Vector2(1.3, 1.7), Vector2(-1.3, 1.8), Vector2(-3.1, 1.58), Vector2(-3.1, 0.0)], 0.05],
			[[Vector2(2.35, 0.0), Vector2(2.35, 0.55), Vector2(1.45, 1.75), Vector2(-1.3, 1.82), Vector2(-3.15, 1.6), Vector2(-3.15, 0.0)], 0.3],
			[[Vector2(1.5, 0.0), Vector2(1.5, 0.55), Vector2(0.85, 1.42), Vector2(-1.3, 1.52), Vector2(-3.05, 1.36), Vector2(-3.05, 0.0)], 0.86],
		],
		gun = 5.0, calibre = 0.12, smoke = [0.6, 6], rack = 0.75, sight = [0.5, 0.75], panorama = [0.35, -0.85],
		station = [-0.7, 0.5], launchers = [-1.0, 1.78], grille = "rear",
	},
	"leopard_2a7v": {
		size = Vector3(7.7, 1.5, 3.75), wheels = 7, wheel = 0.35, skirt = "heavy", turret_x = 0.1,
		turret = [
			[[Vector2(1.7, 0.0), Vector2(1.7, 0.5), Vector2(1.0, 1.45), Vector2(-1.4, 1.5), Vector2(-3.1, 1.35), Vector2(-3.1, 0.0)], 0.04],
			[[Vector2(3.0, 0.0), Vector2(2.95, 0.42), Vector2(1.35, 1.62), Vector2(-1.4, 1.58), Vector2(-3.2, 1.38), Vector2(-3.2, 0.0)], 0.42],
			[[Vector2(1.1, 0.0), Vector2(1.05, 0.5), Vector2(0.6, 1.32), Vector2(-1.4, 1.42), Vector2(-3.1, 1.24), Vector2(-3.1, 0.0)], 0.94],
		],
		gun = 5.9, calibre = 0.12, smoke = [-1.0, 8], rack = 0.45, sight = [0.35, 0.7], panorama = [-0.35, 0.35],
		station = [-0.9, -0.65], grille = "round",
	},
	"type_99a": {
		size = Vector3(7.6, 1.35, 3.5), wheels = 6, wheel = 0.35, skirt = "era", turret_x = 0.2,
		turret = [
			[[Vector2(1.5, 0.0), Vector2(1.4, 0.55), Vector2(0.6, 1.48), Vector2(-1.0, 1.5), Vector2(-2.4, 1.1), Vector2(-2.4, 0.0)], 0.04],
			[[Vector2(2.75, 0.0), Vector2(2.55, 0.5), Vector2(1.2, 1.66), Vector2(-1.0, 1.6), Vector2(-2.5, 1.15), Vector2(-2.5, 0.0)], 0.34],
			[[Vector2(0.95, 0.0), Vector2(0.95, 0.5), Vector2(0.45, 1.22), Vector2(-0.9, 1.3), Vector2(-2.4, 1.0), Vector2(-2.4, 0.0)], 0.84],
		],
		gun = 5.4, calibre = 0.125, smoke = [-1.2, 5], rack = 0.85, sight = [0.4, 0.6], panorama = [-0.2, 0.55],
		dazzler = [-0.55, -0.6], machine_gun = [-0.5, -0.1], drums = true, grille = "rear",
	},
	"t_90m": {
		size = Vector3(6.9, 1.25, 3.78), wheels = 6, wheel = 0.375, skirt = "era", turret_x = 0.3,
		turret = [
			[[Vector2(1.3, 0.0), Vector2(1.2, 0.7), Vector2(0.5, 1.45), Vector2(-0.8, 1.45), Vector2(-1.7, 1.15), Vector2(-2.5, 1.1), Vector2(-2.5, 0.0)], 0.03],
			[[Vector2(2.05, 0.0), Vector2(1.85, 0.7), Vector2(0.85, 1.72), Vector2(-0.8, 1.62), Vector2(-1.7, 1.25), Vector2(-2.6, 1.15), Vector2(-2.6, 0.0)], 0.3],
			[[Vector2(0.75, 0.0), Vector2(0.75, 0.6), Vector2(0.3, 1.1), Vector2(-0.7, 1.15), Vector2(-1.6, 1.0), Vector2(-2.5, 0.98), Vector2(-2.5, 0.0)], 0.76],
		],
		gun = 5.4, calibre = 0.125, smoke = [-0.4, 6], era = true, sight = [0.3, 0.62], panorama = [-0.45, 0.42],
		station = [-0.55, 0.42], drums = true, log = true, grille = "rear",
	},
	"m2a4": {
		size = Vector3(6.55, 1.95, 3.6), wheels = 6, wheel = 0.3, skirt = "panels", turret_x = 0.1,
		turret = [
			[[Vector2(1.25, 0.0), Vector2(1.15, 0.6), Vector2(0.4, 1.2), Vector2(-1.2, 1.15), Vector2(-1.5, 0.0)], 0.03],
			[[Vector2(1.3, 0.0), Vector2(1.2, 0.62), Vector2(0.4, 1.22), Vector2(-1.25, 1.15), Vector2(-1.5, 0.0)], 0.25],
			[[Vector2(0.7, 0.0), Vector2(0.7, 0.55), Vector2(0.2, 0.95), Vector2(-1.1, 0.92), Vector2(-1.3, 0.0)], 0.78],
		],
		gun = 2.6, calibre = 0.05, smoke = [0.55, 4], sight = [0.2, 0.55], panorama = [-0.35, -0.3],
		missile_box = -1.3, grille = "side", ramp = true,
	},
	"puma": {
		size = Vector3(7.6, 2.05, 3.9), wheels = 5, wheel = 0.34, skirt = "heavy", turret_x = 0.3,
		turret = [
			[[Vector2(1.0, 0.0), Vector2(0.9, 0.55), Vector2(0.1, 0.95), Vector2(-1.4, 0.9), Vector2(-1.6, 0.0)], 0.03],
			[[Vector2(1.35, 0.0), Vector2(1.2, 0.5), Vector2(0.15, 1.0), Vector2(-1.45, 0.92), Vector2(-1.65, 0.0)], 0.28],
			[[Vector2(0.45, 0.0), Vector2(0.45, 0.4), Vector2(0.0, 0.68), Vector2(-1.25, 0.66), Vector2(-1.4, 0.0)], 0.75],
		],
		gun = 3.0, calibre = 0.06, smoke = [-0.8, 4], sight = [0.1, 0.4], panorama = [-0.7, 0.1],
		missile_box = -1.12, grille = "side", ramp = true,
	},
	"zbd_04a": {
		size = Vector3(7.2, 1.7, 3.2), wheels = 6, wheel = 0.31, skirt = "panels", turret_x = -0.1,
		turret = [
			[[Vector2(1.4, 0.0), Vector2(1.2, 0.6), Vector2(0.3, 1.18), Vector2(-1.1, 1.1), Vector2(-1.5, 0.0)], 0.03],
			[[Vector2(1.45, 0.0), Vector2(1.25, 0.62), Vector2(0.3, 1.2), Vector2(-1.15, 1.12), Vector2(-1.55, 0.0)], 0.2],
			[[Vector2(0.65, 0.0), Vector2(0.6, 0.45), Vector2(0.1, 0.8), Vector2(-0.9, 0.78), Vector2(-1.2, 0.0)], 0.68],
		],
		gun = 3.0, calibre = 0.1, twin = true, smoke = [-0.1, 3], sight = [0.1, 0.45], panorama = [-0.4, 0.35],
		grille = "side", ramp = true,
	},
	"bmp_3": {
		size = Vector3(7.1, 1.6, 3.2), wheels = 6, wheel = 0.31, skirt = "none", turret_x = 0.6,
		turret = [
			[[Vector2(1.2, 0.0), Vector2(1.0, 0.68), Vector2(0.3, 1.18), Vector2(-0.7, 1.12), Vector2(-1.25, 0.0)], 0.03],
			[[Vector2(1.2, 0.0), Vector2(1.0, 0.68), Vector2(0.3, 1.18), Vector2(-0.7, 1.12), Vector2(-1.25, 0.0)], 0.12],
			[[Vector2(0.62, 0.0), Vector2(0.55, 0.42), Vector2(0.12, 0.74), Vector2(-0.55, 0.72), Vector2(-0.85, 0.0)], 0.62],
		],
		gun = 3.2, calibre = 0.1, twin = true, smoke = [0.2, 3], sight = [0.0, 0.4], searchlight = [0.35, -0.7],
		grille = "rear", bow_guns = true,
	},
	"t_64bv": {
		size = Vector3(6.55, 1.2, 3.45), wheels = 6, wheel = 0.29, skirt = "panels", turret_x = 0.25,
		turret = [
			[[Vector2(1.25, 0.0), Vector2(1.1, 0.75), Vector2(0.4, 1.3), Vector2(-0.8, 1.3), Vector2(-1.5, 0.85), Vector2(-1.75, 0.0)], 0.03],
			[[Vector2(1.5, 0.0), Vector2(1.3, 0.85), Vector2(0.5, 1.45), Vector2(-0.8, 1.4), Vector2(-1.55, 0.95), Vector2(-1.85, 0.0)], 0.3],
			[[Vector2(0.7, 0.0), Vector2(0.65, 0.5), Vector2(0.2, 0.95), Vector2(-0.6, 0.98), Vector2(-1.1, 0.65), Vector2(-1.3, 0.0)], 0.8],
		],
		gun = 5.1, calibre = 0.125, smoke = [0.1, 4], bricks = true, sight = [0.2, 0.5], searchlight = [1.0, -0.55],
		machine_gun = [-0.5, 0.42], drums = true, log = true, cage = 2.3, grille = "rear",
	},
	"bmpt": {
		size = Vector3(7.0, 1.4, 3.75), wheels = 6, wheel = 0.375, skirt = "era", turret_x = -0.1,
		turret = [
			[[Vector2(1.35, 0.0), Vector2(1.25, 0.6), Vector2(0.6, 1.15), Vector2(-1.2, 1.15), Vector2(-1.7, 0.8), Vector2(-1.7, 0.0)], 0.03],
			[[Vector2(1.6, 0.0), Vector2(1.4, 0.7), Vector2(0.7, 1.25), Vector2(-1.25, 1.25), Vector2(-1.8, 0.85), Vector2(-1.8, 0.0)], 0.28],
			[[Vector2(0.75, 0.0), Vector2(0.7, 0.45), Vector2(0.3, 0.8), Vector2(-1.1, 0.8), Vector2(-1.5, 0.55), Vector2(-1.5, 0.0)], 1.0],
		],
		gun = 3.6, calibre = 0.05, twin = true, smoke = [0.35, 6], sight = [0.15, 0.55], panorama = [-0.7, -0.3],
		missile_box = [-1.55, 1.55], bricks = true, log = true, grille = "rear",
	},
	"bmp_2": {
		size = Vector3(6.75, 1.45, 3.15), wheels = 6, wheel = 0.3, skirt = "none", turret_x = -0.1,
		turret = [
			[[Vector2(1.05, 0.0), Vector2(0.95, 0.5), Vector2(0.45, 1.0), Vector2(-0.7, 1.02), Vector2(-1.15, 0.55), Vector2(-1.25, 0.0)], 0.03],
			[[Vector2(1.05, 0.0), Vector2(0.95, 0.5), Vector2(0.45, 1.0), Vector2(-0.7, 1.02), Vector2(-1.15, 0.55), Vector2(-1.25, 0.0)], 0.1],
			[[Vector2(0.55, 0.0), Vector2(0.5, 0.4), Vector2(0.2, 0.72), Vector2(-0.55, 0.75), Vector2(-0.85, 0.4), Vector2(-0.95, 0.0)], 0.5],
		],
		gun = 2.7, calibre = 0.045, smoke = [0.1, 3], sight = [0.1, 0.42], searchlight = [0.25, -0.55], tube = -0.05,
		grille = "side", ramp = true,
	},
	"cv9040c": {
		size = Vector3(6.6, 1.8, 3.15), wheels = 7, wheel = 0.3, skirt = "panels", turret_x = -0.2,
		turret = [
			[[Vector2(1.5, 0.0), Vector2(1.3, 0.75), Vector2(0.4, 1.2), Vector2(-1.4, 1.2), Vector2(-1.7, 0.0)], 0.03],
			[[Vector2(1.75, 0.0), Vector2(1.5, 0.8), Vector2(0.5, 1.3), Vector2(-1.45, 1.28), Vector2(-1.8, 0.0)], 0.26],
			[[Vector2(0.8, 0.0), Vector2(0.75, 0.55), Vector2(0.3, 0.98), Vector2(-1.3, 1.0), Vector2(-1.6, 0.0)], 0.74],
		],
		gun = 3.4, calibre = 0.075, smoke = [0.2, 6], sight = [0.3, 0.5], panorama = [-0.45, -0.35], rack = 0.4,
		machine_gun = [-0.75, 0.5], grille = "side", ramp = true,
	},
	"2s3": {
		size = Vector3(7.0, 1.6, 3.25), wheels = 6, wheel = 0.33, skirt = "none", turret_x = -0.9,
		turret = [
			[[Vector2(1.6, 0.0), Vector2(1.45, 0.8), Vector2(0.9, 1.35), Vector2(-1.4, 1.35), Vector2(-1.95, 0.9), Vector2(-2.1, 0.0)], 0.03],
			[[Vector2(1.75, 0.0), Vector2(1.6, 0.85), Vector2(1.0, 1.42), Vector2(-1.45, 1.42), Vector2(-2.05, 0.95), Vector2(-2.2, 0.0)], 0.35],
			[[Vector2(1.0, 0.0), Vector2(0.9, 0.7), Vector2(0.55, 1.15), Vector2(-1.35, 1.2), Vector2(-1.8, 0.8), Vector2(-1.95, 0.0)], 1.15],
		],
		gun = 5.6, calibre = 0.152, raise = 0.2, brake = true, sight = [0.35, 0.7], searchlight = [0.75, 0.35],
		machine_gun = [-0.4, -0.55], grille = "side",
	},
	# Panzerhaubitzen: großer Turm weit hinten, das Rohr leicht angehoben (`raise`)
	"m109a7": {
		size = Vector3(6.6, 1.85, 3.5), wheels = 7, wheel = 0.3, skirt = "none", turret_x = -1.0,
		turret = [
			[[Vector2(1.5, 0.0), Vector2(1.4, 0.9), Vector2(0.9, 1.5), Vector2(-1.6, 1.5), Vector2(-2.1, 1.3), Vector2(-2.1, 0.0)], 0.03],
			[[Vector2(1.95, 0.0), Vector2(1.8, 0.95), Vector2(1.1, 1.58), Vector2(-1.7, 1.58), Vector2(-2.25, 1.35), Vector2(-2.25, 0.0)], 0.32],
			[[Vector2(1.0, 0.0), Vector2(0.95, 0.8), Vector2(0.65, 1.3), Vector2(-1.6, 1.36), Vector2(-2.15, 1.2), Vector2(-2.15, 0.0)], 1.22],
		],
		gun = 6.3, calibre = 0.155, raise = 0.17, brake = true, smoke = [0.5, 4], rack = 0.55, sight = [0.3, 0.75],
		machine_gun = [-0.35, -0.68], grille = "side", ramp = true,
	},
	"pzh_2000": {
		size = Vector3(7.9, 1.65, 3.55), wheels = 7, wheel = 0.35, skirt = "panels", turret_x = -1.35,
		turret = [
			[[Vector2(1.9, 0.0), Vector2(1.8, 0.9), Vector2(1.4, 1.42), Vector2(-2.3, 1.45), Vector2(-2.6, 1.3), Vector2(-2.6, 0.0)], 0.03],
			[[Vector2(2.35, 0.0), Vector2(2.2, 0.95), Vector2(1.6, 1.52), Vector2(-2.35, 1.56), Vector2(-2.7, 1.4), Vector2(-2.7, 0.0)], 0.35],
			[[Vector2(1.25, 0.0), Vector2(1.2, 0.8), Vector2(0.9, 1.3), Vector2(-2.3, 1.4), Vector2(-2.6, 1.28), Vector2(-2.6, 0.0)], 1.45],
		],
		gun = 8.6, calibre = 0.155, raise = 0.14, brake = true, smoke = [0.9, 8], sight = [0.45, 0.8], panorama = [-0.4, -0.5],
		machine_gun = [-1.0, 0.72], grille = "side",
	},
	"plz_05": {
		size = Vector3(7.4, 1.55, 3.4), wheels = 6, wheel = 0.36, skirt = "panels", turret_x = -0.8,
		turret = [
			[[Vector2(1.6, 0.0), Vector2(1.5, 0.8), Vector2(1.0, 1.35), Vector2(-1.9, 1.4), Vector2(-2.3, 1.2), Vector2(-2.3, 0.0)], 0.03],
			[[Vector2(2.0, 0.0), Vector2(1.85, 0.85), Vector2(1.2, 1.45), Vector2(-2.0, 1.48), Vector2(-2.4, 1.25), Vector2(-2.4, 0.0)], 0.34],
			[[Vector2(1.2, 0.0), Vector2(1.15, 0.7), Vector2(0.75, 1.22), Vector2(-1.9, 1.3), Vector2(-2.3, 1.12), Vector2(-2.3, 0.0)], 1.25],
		],
		gun = 7.9, calibre = 0.155, raise = 0.15, brake = true, smoke = [0.6, 6], rack = 0.4, sight = [0.4, 0.65], panorama = [-0.3, 0.6],
		machine_gun = [-0.5, -0.62], grille = "rear",
	},
	"2s19m2": {
		size = Vector3(7.1, 1.5, 3.55), wheels = 6, wheel = 0.375, skirt = "none", turret_x = -0.6,
		turret = [
			[[Vector2(1.5, 0.0), Vector2(1.45, 1.0), Vector2(1.2, 1.5), Vector2(-1.9, 1.55), Vector2(-2.3, 1.5), Vector2(-2.3, 0.0)], 0.03],
			[[Vector2(1.75, 0.0), Vector2(1.7, 1.05), Vector2(1.35, 1.6), Vector2(-2.0, 1.64), Vector2(-2.45, 1.55), Vector2(-2.45, 0.0)], 0.4],
			[[Vector2(1.35, 0.0), Vector2(1.3, 0.95), Vector2(1.05, 1.45), Vector2(-1.9, 1.52), Vector2(-2.35, 1.45), Vector2(-2.35, 0.0)], 1.4],
		],
		gun = 7.1, calibre = 0.152, raise = 0.17, brake = true, smoke = [0.9, 3], sight = [0.6, 0.95], searchlight = [0.7, -0.6],
		machine_gun = [-0.4, -0.72], log = true, grille = "rear",
	},
	# Flugabwehr auf Ketten, der Turm kommt aus `AirDefenceFactory`
	"pgz_09": {size = Vector3(6.9, 1.5, 3.35), wheels = 6, wheel = 0.35, skirt = "none", turret_x = -0.2, grille = "rear"},
	# Pionierfahrzeuge: Aufbau auf der Wanne statt eines Turms, vorne ein Räumschild
	"m9_ace": {
		size = Vector3(6.0, 1.75, 3.2), wheels = 4, wheel = 0.36, skirt = "none", blade = 1.35, grille = "rear",
		cabin = Vector3(1.5, 0.75, 1.2), cabin_at = Vector2(-1.5, -0.7),
	},
	"dachs": {
		size = Vector3(7.0, 1.5, 3.6), wheels = 7, wheel = 0.33, skirt = "none", blade = 1.15, arm = true, grille = "round",
		cabin = Vector3(3.3, 0.95, 2.0), cabin_at = Vector2(0.3, -0.6),
	},
	"gcz_110": {
		size = Vector3(6.9, 1.4, 3.5), wheels = 6, wheel = 0.34, skirt = "panels", blade = 1.1, arm = true, grille = "rear",
		cabin = Vector3(2.6, 1.05, 2.3), cabin_at = Vector2(0.9, -0.4),
	},
	"imr_3m": {
		size = Vector3(6.8, 1.3, 3.7), wheels = 6, wheel = 0.375, skirt = "panels", blade = 1.25, arm = true, grille = "rear",
		cabin = Vector3(1.8, 1.2, 1.9), cabin_at = Vector2(1.2, -0.7),
	},
	# Bergepanzer, nur für die Bilder in der Entwicklung
	"m88a2": {
		size = Vector3(8.2, 1.55, 3.45), wheels = 6, wheel = 0.33, skirt = "panels", blade = 0.95, crane = 0.0, grille = "rear",
		cabin = Vector3(4.2, 1.3, 2.9), cabin_at = Vector2(1.0, 0.0),
	},
	"bueffel": {
		size = Vector3(7.8, 1.5, 3.55), wheels = 7, wheel = 0.35, skirt = "heavy", blade = 0.9, crane = 1.25, grille = "round",
		cabin = Vector3(3.6, 1.2, 1.9), cabin_at = Vector2(1.1, -0.65),
	},
	"cn_arv": {
		size = Vector3(7.2, 1.35, 3.3), wheels = 6, wheel = 0.32, skirt = "panels", blade = 0.85, crane = 1.1, grille = "rear",
		cabin = Vector3(3.0, 1.15, 1.9), cabin_at = Vector2(1.1, -0.5),
	},
	"brem_1m": {
		size = Vector3(7.0, 1.25, 3.6), wheels = 6, wheel = 0.375, skirt = "era", blade = 0.9, crane = -1.2, drums = true, grille = "rear",
		cabin = Vector3(2.6, 0.95, 2.0), cabin_at = Vector2(1.0, 0.55),
	},
	"imr_2": {
		size = Vector3(6.8, 1.2, 3.55), wheels = 6, wheel = 0.375, skirt = "none", blade = 1.35, arm = true, drums = true, grille = "rear",
		cabin = Vector3(1.5, 1.05, 1.5), cabin_at = Vector2(1.45, -0.75),
	},
}

## Gerät, das die Ukraine von anderen bekommt: Modell mit den Anbauten der dort gefahrenen
## Ausführung. Über den Türmen tragen die Panzer Käfige gegen Drohnen.
const VARIANTS: Dictionary[String, Dictionary] = {
	"ua_bradley": {of = "m2a4", bricks = true},
	"ua_abrams": {of = "m1a2_sepv3", without = ["launchers", "station", "panorama"], machine_gun = [-0.6, 0.5], bricks = true, cage = 2.7},
	"ua_m109a6": {of = "m109a7"},
	"ua_leopard": {of = "leopard_2a7v", without = ["station"], machine_gun = [-0.7, -0.6], skirt = "panels", cage = 2.6},
	"ua_pzh_2000": {of = "pzh_2000"},
	"ua_iris_t": {of = "iris_t_slm"},
}

## Lastwagen: `cab` ist Länge und Höhe des Fahrerhauses, `slope` die Neigung der Scheibe, `axles`
## die Achsen als Anteil der halben Länge.
const WHEELED: Dictionary[String, Dictionary] = {
	"hemtt_a4": {length = 9.0, width = 2.5, cab = Vector2(1.9, 1.75), slope = 0.75, axles = [0.7, 0.34, -0.4, -0.74]},
	"hx2": {length = 8.8, width = 2.55, cab = Vector2(2.0, 2.15), slope = 0.15, axles = [0.72, 0.36, -0.42, -0.76]},
	"sx2306": {length = 8.8, width = 2.55, cab = Vector2(2.2, 2.0), slope = 0.4, axles = [0.72, 0.36, -0.42, -0.76]},
	"kamaz_6350": {length = 8.6, width = 2.5, cab = Vector2(1.9, 1.9), slope = 0.25, axles = [0.74, 0.36, -0.42, -0.76]},
	# Haubenwagen mit drei Achsen
	"kraz_6322": {length = 8.9, width = 2.6, cab = Vector2(1.55, 1.95), slope = 0.12, hood = 1.6, axles = [0.72, -0.4, -0.72]},
}


## Modell eines Typs: `hull` als Mesh. Bewaffnete Fahrzeuge haben zusätzlich `turret`, `mount`
## als Drehpunkt des Turms und `muzzle` als Mündung im System des Turms, Transporter haben
## `crates` mit den Plätzen der Kisten. `exhaust` sind die Auspuffrohre, `gauge` und `track` Abstand
## und Breite der Spuren. `aim` ist die Richtung des Rohrs im System des Turms, bei `fixed` steht
## dieser still, weil die Raketen senkrecht starten. Das Rohr einer Kanone ist als `barrel` ein eigenes
## Mesh und läuft beim Schuss um `kick` Meter zurück. Pioniere haben ein Räumschild `blade` und meist
## einen Baggerarm `arm`, siehe [method _engineer_gear].
static func build(id: String, faction: int) -> Dictionary:
	var materials := paints(faction)
	var variant: Dictionary = VARIANTS.get(id, {})
	id = variant.get("of", id)
	if AirDefenceFactory.WHEELED.has(id):
		return AirDefenceFactory.build(id, materials)
	if ReconFactory.has(id):
		return ReconFactory.build(id, materials)
	if WHEELED.has(id):
		return _truck(WHEELED[id], materials)
	var shape := TRACKED[id].merged(variant, true)
	for part: String in variant.get("without", []):
		shape.erase(part)
	var size: Vector3 = shape.size
	var kit := MeshKit.new()
	hull(kit, shape)
	var model := {
		exhaust = exhaust(kit, shape),
		gauge = size.z * 0.83,
		track = size.z * 0.15,
	}
	if shape.has("blade"):
		model.merge(_engineer_gear(kit, shape, materials))
	model.hull = kit.finish(materials)
	if shape.has("turret"):
		model.merge(turret(shape, materials))
	elif AirDefenceFactory.TURRETS.has(id):
		model.mount = Vector3(shape.turret_x, size.y, 0.0)
		model.merge(AirDefenceFactory.turret(id, materials))
	return model


## `paint` ersetzt den Anstrich der Fraktion, etwa für Fluggeräte.
static func paints(faction: int, paint := {}) -> Dictionary[StringName, Material]:
	if paint.is_empty():
		paint = PAINT[faction]
	return {
		&"paint": _paint(paint, 1.0),
		&"shade": _paint(paint, 0.72),
		&"light": _paint(paint, 1.16),
		&"track": _track(),
		&"rubber": _plain(Color(0.045, 0.045, 0.045), 0.9),
		&"dark": _plain(Color(0.025, 0.025, 0.025), 1.0),
		&"metal": _plain(Color(0.15, 0.155, 0.155), 0.45, 0.7),
		&"cloth": _plain(Color(0.24, 0.23, 0.17), 1.0),
		&"wood": _plain(Color(0.3, 0.21, 0.13), 0.95),
		&"glass": _plain(Color(0.03, 0.055, 0.07), 0.06, 0.4),
		&"lamp": _plain(Color(0.75, 0.75, 0.7), 0.15, 0.2),
		&"red": _plain(Color(0.45, 0.03, 0.02), 0.3),
		&"team": _plain(Color.WHITE, 0.6),
	}


static func _paint(paint: Dictionary, shade: float) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = PAINT_SHADER
	for key: String in ["base", "second", "third"]:
		var color: Color = paint[key] * shade
		material.set_shader_parameter(key, color)
	material.set_shader_parameter("pattern", paint.pattern)
	material.set_shader_parameter("noise_map", Battlefield.NOISE)
	material.set_shader_parameter("detail_map", Landscapes.texture("scratched", "n"))
	return material


static func _track() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = TRACK_SHADER
	material.set_shader_parameter("noise_map", Battlefield.NOISE)
	return material


static func _plain(color: Color, roughness: float, metallic := 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	material.metallic = metallic
	return material


static func hull(kit: MeshKit, shape: Dictionary) -> void:
	var size: Vector3 = shape.size
	var front := size.x / 2.0
	var track := size.z * 0.15
	var side := (size.z - track) / 2.0 - 0.06
	var wheel: float = shape.wheel
	# Oberkante der Kette, darüber liegt die Abdeckung
	var guard := minf(1.05, size.y * 0.7)
	# Wanne zwischen den Ketten mit schräger Front
	kit.side_profile(&"paint", [
		Vector2(-front * 0.97, 0.62), Vector2(-front * 0.9, 0.45), Vector2(front * 0.78, 0.45),
		Vector2(front * 0.99, 0.9), Vector2(front * 0.93, 1.02), Vector2(front * 0.5, size.y), Vector2(-front * 0.99, size.y),
	], size.z - track * 2.0 - 0.16)
	for flank: float in [-1.0, 1.0]:
		_running_gear(kit, front, guard, wheel, shape.wheels, side * flank, track, flank)
		# Kasten über der Kette
		var over := size.z / 2.0 - track / 2.0 - 0.02
		kit.side_profile(&"paint", [
			Vector2(-front, guard), Vector2(front * 0.95, guard), Vector2(front * 0.93, guard + 0.07),
			Vector2(front * 0.52, size.y * 0.985), Vector2(-front, size.y * 0.985),
		], track + 0.06, over * flank)
		_skirt(kit, shape, guard, flank)
		# Scheinwerfer im Schutzbügel, Abschlepphaken, Rückleuchte, Schmutzfänger
		var lamp := Vector3(front * 0.86, guard + 0.2, (size.z / 2.0 - track * 0.6) * flank)
		kit.box(&"shade", Vector3(0.16, 0.2, 0.3), lamp)
		kit.box(&"lamp", Vector3(0.03, 0.12, 0.2), lamp + Vector3(0.085, 0.0, 0.0), Vector3.ZERO, 0.01)
		kit.pipe(&"metal", 0.015, [lamp + Vector3(0.0, -0.1, 0.19), lamp + Vector3(0.16, 0.14, 0.19),
			lamp + Vector3(0.16, 0.14, -0.19), lamp + Vector3(0.0, -0.1, -0.19)], 4)
		for end: float in [front * 0.95, -front * 0.98]:
			kit.tube(&"metal", 0.075, 0.07, Vector3(end, 0.72, size.z * 0.21 * flank), Vector3.BACK, 0.075, 8)
		kit.box(&"red", Vector3(0.03, 0.09, 0.16), Vector3(-front - 0.01, size.y * 0.86, size.z * 0.42 * flank), Vector3.ZERO, 0.01)
		kit.box(&"rubber", Vector3(0.03, 0.42, track), Vector3(-front + 0.0, guard - 0.2, over * flank), Vector3(0, 0, -0.12), 0.005)
		# Werkzeug und Staukästen auf der Kettenabdeckung
		var shelf := Vector3(0.0, size.y * 0.985, over * flank)
		if not shape.has("blade"):
			kit.box(&"shade", Vector3(size.x * 0.13, 0.16, track * 0.85), shelf + Vector3(-front * 0.42, 0.08, 0.0))
			kit.box(&"paint", Vector3(size.x * 0.1, 0.13, track * 0.8), shelf + Vector3(-front * 0.12, 0.065, 0.0))
		kit.pipe(&"wood", 0.02, [shelf + Vector3(front * 0.08, 0.05, 0.1), shelf + Vector3(front * 0.36, 0.05, 0.1)], 5)
		kit.box(&"metal", Vector3(0.22, 0.03, 0.17), shelf + Vector3(front * 0.4, 0.04, 0.1), Vector3.ZERO, 0.008)
	_deck(kit, shape)


static func _running_gear(
	kit: MeshKit, front: float, guard: float, wheel: float, count: int, z: float, width: float, flank: float
) -> void:
	var idler := Vector2(front * 0.82, guard * 0.6)
	var sprocket := Vector2(-front * 0.84, guard * 0.6)
	var reach := 0.3
	var outline := PackedVector2Array()
	var first := front * 0.64
	var last := -front * 0.66
	# Unten flach auf dem Boden, an den Enden um die Umlenkrollen, oben mit leichtem Durchhang
	outline.append_array([Vector2(last, 0.0), Vector2(first, 0.0), Vector2(first + wheel * 0.55, 0.07)])
	for i in 6:
		var turn := lerpf(-0.95, PI / 2.0, i / 5.0)
		outline.append(idler + Vector2(cos(turn), sin(turn)) * reach)
	for i in 3:
		var share := (i + 1) / 4.0
		outline.append(Vector2(lerpf(idler.x, sprocket.x, share), idler.y + reach - sin(share * PI) * 0.05))
	for i in 6:
		var turn := lerpf(PI / 2.0, PI + 0.95, i / 5.0)
		outline.append(sprocket + Vector2(cos(turn), sin(turn)) * reach)
	outline.append(Vector2(last - wheel * 0.55, 0.07))
	kit.belt(&"track", outline, width, z)

	var outer := z + flank * width * 0.1
	for i in count:
		var at := Vector3(lerpf(last, first, i / (count - 1.0)), wheel + 0.09, outer)
		kit.tube(&"rubber", wheel, width * 0.62, at, Vector3.BACK, wheel, 20)
		kit.tube(&"shade", wheel * 0.8, 0.03, at + Vector3.BACK * flank * width * 0.31, Vector3.BACK * flank, wheel * 0.74, 20)
		kit.tube(&"paint", wheel * 0.36, 0.08, at + Vector3.BACK * flank * width * 0.34, Vector3.BACK * flank, wheel * 0.26, 10)
		for bolt in 6:
			var turn := bolt * TAU / 6.0
			kit.tube(&"metal", 0.022, 0.03, at + Vector3(cos(turn) * wheel * 0.55, sin(turn) * wheel * 0.55, flank * width * 0.33), Vector3.BACK, 0.022, 5)
	for end: Vector2 in [idler, sprocket]:
		var at := Vector3(end.x, end.y, outer)
		kit.tube(&"shade", reach - 0.1, width * 0.7, at, Vector3.BACK, -1.0, 16)
		kit.tube(&"metal", reach * 0.4, width * 0.78, at, Vector3.BACK, -1.0, 10)
	for i in 3:
		kit.tube(&"rubber", 0.1, width * 0.5, Vector3(lerpf(last, first, (i + 0.7) / 3.4), idler.y + reach - 0.2, z), Vector3.BACK, -1.0, 10)


static func _skirt(kit: MeshKit, shape: Dictionary, guard: float, flank: float) -> void:
	var size: Vector3 = shape.size
	var front := size.x / 2.0
	var z := size.z / 2.0 * flank
	match shape.skirt:
		"panels":
			for i in 6:
				var x := lerpf(front * 0.72, -front * 0.62, i / 5.0)
				kit.box(&"paint", Vector3(size.x * 0.111, guard * 0.5, 0.05), Vector3(x, guard * 0.8, z), Vector3(0.0, 0.0, 0.0), 0.015)
				kit.box(&"metal", Vector3(0.06, 0.05, 0.03), Vector3(x + size.x * 0.03, guard * 1.0, z + 0.04 * flank), Vector3.ZERO, 0.005)
		"heavy":
			for i in 7:
				var x := lerpf(front * 0.76, -front * 0.72, i / 6.0)
				var thick := 0.14 if i < 4 else 0.06
				kit.box(&"paint", Vector3(size.x * 0.103, guard * (0.62 if i < 4 else 0.52), thick),
					Vector3(x, guard * (0.75 if i < 4 else 0.8), z + flank * thick * 0.3), Vector3.ZERO, 0.03)
		"era":
			for i in 8:
				var x := lerpf(front * 0.76, -front * 0.66, i / 7.0)
				kit.box(&"rubber", Vector3(size.x * 0.095, guard * 0.45, 0.03), Vector3(x, guard * 0.66, z), Vector3.ZERO, 0.005)
				if i < 6:
					for row in 2:
						kit.box(&"light" if (i + row) % 3 else &"paint", Vector3(size.x * 0.088, guard * 0.25, 0.12),
							Vector3(x, guard * (0.72 + row * 0.27), z + flank * 0.05), Vector3.ZERO, 0.02)


static func _deck(kit: MeshKit, shape: Dictionary) -> void:
	var size: Vector3 = shape.size
	var front := size.x / 2.0
	var top := size.y
	# Fahrerluke mit Winkelspiegeln
	var hatch := Vector3(front * 0.4, top + 0.03, size.z * 0.12)
	kit.tube(&"paint", 0.33, 0.07, hatch, Vector3.UP, 0.3, 16)
	for i in 3:
		kit.box(&"glass", Vector3(0.05, 0.08, 0.16), hatch + Vector3(0.36, 0.03, (i - 1) * 0.2), Vector3(0, -(i - 1) * 0.5, 0), 0.01)
	# Motorabdeckung mit Lüftungsgittern
	var rear := -front * 0.74
	match shape.grille:
		"rear":
			kit.box(&"shade", Vector3(size.x * 0.2, 0.05, size.z * 0.56), Vector3(rear, top + 0.02, 0.0))
			for i in 9:
				kit.box(&"dark", Vector3(0.05, 0.03, size.z * 0.5), Vector3(rear - size.x * 0.085 + i * size.x * 0.021, top + 0.05, 0.0), Vector3.ZERO, 0.005)
			kit.box(&"dark", Vector3(0.05, 0.3, size.z * 0.44), Vector3(-front * 0.98, top - 0.3, 0.0), Vector3.ZERO, 0.01)
			for i in 6:
				kit.box(&"metal", Vector3(0.07, 0.025, size.z * 0.44), Vector3(-front * 0.985, top - 0.43 + i * 0.052, 0.0), Vector3.ZERO, 0.005)
		"round":
			for z: float in [-size.z * 0.2, size.z * 0.2]:
				kit.tube(&"shade", 0.5, 0.06, Vector3(rear, top + 0.03, z), Vector3.UP, 0.48, 20)
				kit.tube(&"dark", 0.42, 0.02, Vector3(rear, top + 0.065, z), Vector3.UP, 0.42, 20)
				for i in 5:
					kit.box(&"metal", Vector3(0.8 - absf(i - 2.0) * 0.12, 0.015, 0.025), Vector3(rear, top + 0.08, z + (i - 2) * 0.15), Vector3.ZERO, 0.004)
			for i in 8:
				kit.box(&"dark", Vector3(0.05, 0.22, 0.17), Vector3(-front * 0.98, top - 0.25, (i - 3.5) * size.z * 0.07), Vector3.ZERO, 0.01)
		"side":
			var at := Vector3(front * 0.42, top + 0.02, -size.z * 0.2)
			kit.box(&"shade", Vector3(size.x * 0.17, 0.05, size.z * 0.28), at)
			for i in 7:
				kit.box(&"dark", Vector3(0.06, 0.03, size.z * 0.25), at + Vector3((i - 3) * size.x * 0.022, 0.03, 0.0), Vector3.ZERO, 0.005)
	if shape.get("ramp", false):
		# Heckrampe und Luken über dem Kampfraum
		kit.box(&"shade", Vector3(0.08, size.y * 0.52, size.z * 0.5), Vector3(-front * 0.99, size.y * 0.62, 0.0))
		kit.box(&"paint", Vector3(0.06, size.y * 0.32, size.z * 0.2), Vector3(-front * 1.0 - 0.02, size.y * 0.62, size.z * 0.08))
		kit.box(&"paint", Vector3(size.x * 0.16, 0.06, size.z * 0.42), Vector3(-front * 0.7, top + 0.03, 0.0))
	if shape.get("drums", false):
		for z: float in [-size.z * 0.19, size.z * 0.19]:
			kit.tube(&"paint", 0.29, 1.05, Vector3(-front - 0.2, top - 0.05, z), Vector3.BACK, -1.0, 16)
			for band: float in [-0.35, 0.35]:
				kit.tube(&"metal", 0.3, 0.05, Vector3(-front - 0.2, top - 0.05, z + band), Vector3.BACK, -1.0, 16)
	if shape.get("log", false):
		kit.tube(&"wood", 0.13, size.z * 0.72, Vector3(-front - 0.16, top - 0.55, 0.0), Vector3.BACK, 0.12, 9)
	if shape.get("bow_guns", false):
		for z: float in [-size.z * 0.36, size.z * 0.36]:
			kit.tube(&"metal", 0.025, 0.5, Vector3(front * 0.78, top - 0.42, z), Vector3(1, 0.05, 0), 0.02, 6)
	# Schleppseile auf der Front
	var nose := Vector3(front * 0.86, 1.16, 0.0)
	kit.pipe(&"metal", 0.022, [nose + Vector3(0, 0, -size.z * 0.27), nose + Vector3(-0.35, 0.09, -size.z * 0.1),
		nose + Vector3(-0.35, 0.09, size.z * 0.1), nose + Vector3(0, 0, size.z * 0.27)], 5)
	# Erkennungsstreifen des Spielers
	kit.box(&"team", Vector3(0.22, 0.02, size.z * 0.5), Vector3(-front * 0.5, top + 0.045, 0.0), Vector3.ZERO, 0.005)


## Auspuffrohre. Liefert Austrittsstelle und Richtung der Abgase.
static func exhaust(kit: MeshKit, shape: Dictionary) -> Array[Vector3]:
	var size: Vector3 = shape.size
	var front := size.x / 2.0
	match shape.grille:
		"round":
			return [Vector3(-front, size.y - 0.25, -size.z * 0.18), Vector3(-front, size.y - 0.25, size.z * 0.18)]
		"side":
			var at := Vector3(front * 0.25, size.y - 0.18, -size.z / 2.0 - 0.02)
			kit.box(&"metal", Vector3(0.5, 0.2, 0.1), at)
			kit.box(&"dark", Vector3(0.42, 0.13, 0.03), at + Vector3(0, 0, -0.045), Vector3.ZERO, 0.005)
			return [at + Vector3(0, 0, -0.1)]
	if shape.skirt == "era":
		# Russische und chinesische Panzer blasen seitlich links aus.
		var at := Vector3(-front * 0.62, size.y - 0.1, -size.z / 2.0 - 0.04)
		kit.box(&"metal", Vector3(0.7, 0.2, 0.14), at)
		kit.box(&"dark", Vector3(0.6, 0.12, 0.03), at + Vector3(0, 0, -0.065), Vector3.ZERO, 0.005)
		return [at + Vector3(0, 0, -0.1)]
	return [Vector3(-front - 0.05, size.y - 0.3, 0.0)]


static func _gun_height(shape: Dictionary) -> float:
	var layers: Array = shape.turret
	return layers[-1][1] * 0.52


## Hebt das Rohr einer Haubitze um seinen Drehpunkt in der Blende an.
static func _raised(shape: Dictionary) -> Transform3D:
	var layers: Array = shape.turret
	var pivot := Vector3(layers[1][0][0].x * 0.6, _gun_height(shape), 0.0)
	return Transform3D(Basis(Vector3.BACK, shape.get("raise", 0.0)), pivot) * Transform3D(Basis.IDENTITY, -pivot)


## Turm eines Kettenfahrzeugs: `turret`, `barrel`, `kick`, `mount`, `muzzle` und `aim` wie in
## [method build].
static func turret(shape: Dictionary, materials: Dictionary[StringName, Material]) -> Dictionary:
	var raised := _raised(shape)
	var calibre: float = shape.calibre
	return {
		turret = _turret(shape).finish(materials), mount = Vector3(shape.turret_x, shape.size.y, 0.0),
		barrel = _barrel(shape).finish(materials), kick = 0.95 if calibre > 0.14 else 0.55 if calibre > 0.11 else calibre * 2.4,
		muzzle = raised * Vector3(shape.gun, _gun_height(shape), 0.0), aim = raised.basis.x,
	}


## Rohr mit Wärmeschutz, Rauchabsauger und Mündung. Es steckt weit genug im Turm, um beim Schuss
## zurückzulaufen.
static func _barrel(shape: Dictionary) -> MeshKit:
	var kit := MeshKit.new()
	kit.mud_height = 0.0
	var gun: float = shape.gun
	var calibre: float = shape.calibre
	var nose: float = shape.turret[1][0][0].x
	var line := _gun_height(shape)
	var start := nose * 0.6
	kit.place(_raised(shape))
	kit.tube(&"paint", calibre * 1.05, gun - start, Vector3((gun + start) / 2.0, line, 0.0), Vector3.RIGHT, calibre * 0.85, 14)
	if calibre > 0.11:
		for i in 4:
			var x := lerpf(nose + 0.5, gun - 0.45, i / 3.0)
			kit.tube(&"shade", calibre * 1.13, 0.05, Vector3(x, line, 0.0), Vector3.RIGHT, -1.0, 14)
		kit.tube(&"paint", calibre * 1.6, 0.6, Vector3(lerpf(nose, gun, 0.45), line, 0.0), Vector3.RIGHT, calibre * 1.55, 14)
		kit.box(&"metal", Vector3(0.12, 0.07, 0.06), Vector3(gun - 0.08, line + calibre, 0.0), Vector3.ZERO, 0.01)
	else:
		kit.tube(&"metal", calibre * 1.5, calibre * 4.0, Vector3(gun - calibre * 2.0, line, 0.0), Vector3.RIGHT, -1.0, 10)
	if shape.get("brake", false):
		# Mündungsbremse mit seitlichen Schlitzen
		for x: float in [0.12, 0.42]:
			kit.box(&"metal", Vector3(0.2, calibre * 2.5, calibre * 3.4), Vector3(gun - x, line, 0.0), Vector3.ZERO, 0.03)
		kit.tube(&"metal", calibre * 1.15, 0.62, Vector3(gun - 0.27, line, 0.0), Vector3.RIGHT, -1.0, 14)
	kit.tube(&"dark", calibre * 0.6, 0.02, Vector3(gun + 0.005, line, 0.0), Vector3.RIGHT, -1.0, 12)
	if shape.get("twin", false):
		kit.tube(&"metal", 0.045, gun - start - 0.2, Vector3((gun + start) / 2.0 - 0.1, line, 0.2), Vector3.RIGHT, 0.035, 8)
		for i in 3:
			kit.box(&"metal", Vector3(0.06, 0.1, 0.3), Vector3(lerpf(nose + 0.4, gun - 0.5, i / 2.0), line, 0.1), Vector3.ZERO, 0.01)
	return kit


static func _turret(shape: Dictionary) -> MeshKit:
	var kit := MeshKit.new()
	kit.mud_height = 0.0
	var layers: Array = shape.turret
	var height: float = layers[-1][1]
	var belly: Array = layers[1][0]
	var roof: Array = layers[-1][0]
	var nose: float = belly[0].x
	var back: float = belly[-1].x
	var width := 0.0
	for point: Vector2 in belly:
		width = maxf(width, point.y)
	var roof_width := 0.0
	for point: Vector2 in roof:
		roof_width = maxf(roof_width, point.y)

	var lofted := []
	for layer: Array in layers:
		lofted.append([PackedVector2Array(layer[0]), layer[1]])
	kit.loft(&"paint", lofted)
	kit.tube(&"shade", minf(width * 0.85, 1.25), 0.08, Vector3(0.0, 0.0, 0.0), Vector3.UP, -1.0, 24)

	# Die Blende sitzt fest am Turm.
	var line := _gun_height(shape)
	kit.place(_raised(shape))
	kit.box(&"shade", Vector3(0.75, height * 0.52, minf(width * 0.42, 0.72)), Vector3(nose * 0.9, line, 0.0), Vector3.ZERO, 0.06)
	kit.tube(&"metal", 0.03, 0.5, Vector3(nose + 0.15, line + 0.04, 0.3), Vector3.RIGHT, 0.025, 8)
	kit.place()

	# Luken mit Winkelspiegeln
	for hatch: Vector3 in [Vector3(-0.55, height, roof_width * 0.45), Vector3(-0.6, height, -roof_width * 0.48)]:
		kit.tube(&"shade", 0.36, 0.1, hatch + Vector3.UP * 0.04, Vector3.UP, 0.34, 18)
		kit.tube(&"paint", 0.27, 0.06, hatch + Vector3.UP * 0.11, Vector3.UP, 0.24, 18)
		for i in 6:
			var turn := i * TAU / 6.0 + 0.3
			kit.box(&"glass", Vector3(0.05, 0.07, 0.13), hatch + Vector3(cos(turn) * 0.34, 0.1, sin(turn) * 0.34), Vector3(0, -turn, 0), 0.01)
	_optics(kit, shape, height)
	_smoke_launchers(kit, shape, height, width)
	if shape.has("rack"):
		# Staukorb am Heck mit Gepäck
		var depth: float = shape.rack
		for level: float in [0.2, 0.45, 0.7]:
			var y := height * level + 0.05
			kit.pipe(&"metal", 0.018, [Vector3(back + 0.1, y, -width * 0.8), Vector3(back - depth, y, -width * 0.72),
				Vector3(back - depth, y, width * 0.72), Vector3(back + 0.1, y, width * 0.8)], 5)
		for z: float in [-0.72, -0.24, 0.24, 0.72]:
			kit.pipe(&"metal", 0.016, [Vector3(back - depth, height * 0.2, z * width), Vector3(back - depth, height * 0.75, z * width)], 4)
		kit.box(&"cloth", Vector3(depth * 0.7, 0.34, width * 0.5), Vector3(back - depth * 0.5, height * 0.4, -width * 0.38), Vector3(0, 0.06, 0), 0.08)
		kit.box(&"shade", Vector3(depth * 0.7, 0.42, width * 0.42), Vector3(back - depth * 0.5, height * 0.44, width * 0.1), Vector3.ZERO, 0.03)
		kit.tube(&"cloth", 0.15, width * 0.45, Vector3(back - depth * 0.5, height * 0.42, width * 0.52), Vector3.BACK, -1.0, 10)
	if shape.get("era", false):
		# Reaktivpanzerung als Keile rund um die Front, Kettenvorhang am Heck
		for flank: float in [-1.0, 1.0]:
			var low := [_corner(belly[1], layers[1][1], flank), _corner(belly[2], layers[1][1], flank)]
			var high := [_corner(roof[1], height, flank), _corner(roof[2], height, flank)]
			var along: Vector3 = (low[1] - low[0]).normalized()
			var out := along.cross((high[0] - low[0]).normalized()).normalized() * -flank
			for i in 4:
				for row in 2:
					var foot: Vector3 = low[0].lerp(low[1], (i + 0.5) / 4.0)
					var top: Vector3 = high[0].lerp(high[1], (i + 0.5) / 4.0)
					kit.place(Transform3D(Basis(along, out, along.cross(out)), foot.lerp(top, 0.24 + row * 0.44) + out * 0.05))
					kit.box(&"light" if (i + row) % 2 else &"paint",
						Vector3(low[0].distance_to(low[1]) / 4.0 - 0.04, 0.14, foot.distance_to(top) * 0.4), Vector3.ZERO, Vector3.ZERO, 0.03)
			kit.place()
			for i in 3:
				kit.box(&"paint", Vector3(0.42, 0.3, 0.12), Vector3(0.35 - i * 0.46, height * 0.5, (width + 0.02) * flank), Vector3(0.25 * flank, 0, 0), 0.02)
		for i in 15:
			var z := lerpf(-1.05, 1.05, i / 14.0)
			kit.box(&"metal", Vector3(0.02, 0.4, 0.02), Vector3(back - 0.04, -0.08, z), Vector3.ZERO, 0.004)
	if shape.has("launchers"):
		# Abstandsaktives Schutzsystem an den Turmseiten
		var at: Array = shape.launchers
		for flank: float in [-1.0, 1.0]:
			kit.box(&"paint", Vector3(0.95, 0.42, 0.34), Vector3(at[0], height * 0.62, (at[1] + 0.02) * flank), Vector3.ZERO, 0.04)
			kit.box(&"dark", Vector3(0.03, 0.26, 0.2), Vector3(at[0] + 0.48, height * 0.62, (at[1] + 0.02) * flank), Vector3.ZERO, 0.01)
			kit.box(&"shade", Vector3(0.06, 0.4, 0.44), Vector3(at[0] + 0.95, height * 0.66, (at[1] - 0.08) * flank), Vector3(0, -0.6 * flank, 0), 0.02)
	if shape.has("missile_box"):
		for z: float in shape.missile_box if shape.missile_box is Array else [shape.missile_box]:
			kit.box(&"paint", Vector3(1.35, 0.44, 0.4), Vector3(-0.1, height * 0.72, z), Vector3(0, 0, 0.04), 0.03)
			for offset: float in [-0.095, 0.095]:
				kit.tube(&"dark", 0.075, 0.03, Vector3(0.58, height * 0.74, z + offset), Vector3.RIGHT, -1.0, 12)
			kit.box(&"metal", Vector3(0.3, 0.12, 0.3), Vector3(-0.1, height * 0.5, z * 0.86))
	if shape.has("tube"):
		# Startrohr der Lenkrakete auf dem Turmdach
		var at := Vector3(0.0, height + 0.34, shape.tube)
		kit.tube(&"shade", 0.09, 0.3, at + Vector3.DOWN * 0.18, Vector3.UP, 0.05, 10)
		kit.tube(&"light", 0.1, 1.25, at, Vector3.RIGHT, -1.0, 14)
		kit.tube(&"dark", 0.085, 0.03, at + Vector3(0.63, 0.0, 0.0), Vector3.RIGHT, -1.0, 12)
	if shape.get("bricks", false):
		_bricks(kit, layers, height)
	if shape.has("cage"):
		_cage(kit, shape, height, width)
	for z: float in [-width * 0.62, width * 0.62]:
		kit.tube(&"metal", 0.035, 0.14, Vector3(back * 0.8, height + 0.05, z), Vector3.UP, 0.025, 8)
		kit.tube(&"dark", 0.011, 2.1, Vector3(back * 0.8 - 0.12, height + 1.1, z), Vector3(-0.12, 1.0, 0.0), 0.005, 4)
	kit.box(&"team", Vector3(0.2, 0.02, roof_width * 1.1), Vector3(back * 0.6, height + 0.012, 0.0), Vector3.ZERO, 0.005)
	return kit


## Kleine Kacheln Reaktivpanzerung in zwei Reihen auf der Turmfront.
static func _bricks(kit: MeshKit, layers: Array, height: float) -> void:
	var belly: Array = layers[1][0]
	var roof: Array = layers[-1][0]
	for flank: float in [-1.0, 1.0]:
		for part: Vector2i in [Vector2i(0, 3), Vector2i(1, 4)]:
			var from := part.x
			var low := [_corner(belly[from], layers[1][1], flank), _corner(belly[from + 1], layers[1][1], flank)]
			var high := [_corner(roof[from], height, flank), _corner(roof[from + 1], height, flank)]
			var along: Vector3 = (low[1] - low[0]).normalized()
			var out := along.cross((high[0] - low[0]).normalized()).normalized() * -flank
			for i in part.y:
				for row in 2:
					var share := (i + 0.5) / part.y
					# Neben der Kanone bleibt Platz für die Blende.
					if from == 0 and i == 0:
						continue
					var foot: Vector3 = low[0].lerp(low[1], share)
					var top: Vector3 = high[0].lerp(high[1], share)
					kit.place(Transform3D(Basis(along, out, along.cross(out)), foot.lerp(top, 0.25 + row * 0.42) + out * 0.06))
					kit.box(&"light" if (i + row) % 2 else &"paint",
						Vector3(low[0].distance_to(low[1]) / part.y - 0.05, 0.11, foot.distance_to(top) * 0.36), Vector3.ZERO, Vector3.ZERO, 0.02)
	kit.place()


## Gitterdach auf Stützen, an dem Drohnen vor dem Turm zünden. `shape.cage` ist die Länge.
static func _cage(kit: MeshKit, shape: Dictionary, height: float, width: float) -> void:
	var half: float = shape.cage / 2.0
	var side := width * 0.92
	var top := height + 1.12
	var middle := -0.45
	for flank: float in [-1.0, 1.0]:
		for x: float in [-half * 0.8, half * 0.8]:
			kit.pipe(&"metal", 0.025, [Vector3(middle + x * 0.8, height * 0.8, side * 0.8 * flank), Vector3(middle + x, top, side * flank)], 5)
	kit.pipe(&"metal", 0.03, [Vector3(middle - half, top, -side), Vector3(middle + half, top, -side), Vector3(middle + half, top, side),
		Vector3(middle - half, top, side), Vector3(middle - half, top, -side)], 5)
	for i in 9:
		var z := lerpf(-side, side, (i + 1) / 10.0)
		kit.box(&"metal", Vector3(half * 2.0, 0.016, 0.02), Vector3(middle, top, z), Vector3.ZERO, 0.003)
	for i in 7:
		var x := lerpf(-half, half, (i + 1) / 8.0)
		kit.box(&"metal", Vector3(0.02, 0.016, side * 2.0), Vector3(middle + x, top + 0.01, 0.0), Vector3.ZERO, 0.003)
	# Ein Stück Tarnnetz darüber
	kit.box(&"cloth", Vector3(half * 0.8, 0.02, side * 0.9), Vector3(middle - half * 0.5, top + 0.03, side * 0.4), Vector3(0.0, 0.1, 0.02), 0.004)


static func _corner(point: Vector2, height: float, flank: float) -> Vector3:
	return Vector3(point.x, height, point.y * flank)


static func _optics(kit: MeshKit, shape: Dictionary, height: float) -> void:
	if shape.has("sight"):
		var at := Vector3(shape.sight[0], height + 0.12, shape.sight[1])
		kit.box(&"paint", Vector3(0.55, 0.34, 0.46), at, Vector3.ZERO, 0.04)
		kit.box(&"glass", Vector3(0.03, 0.18, 0.16), at + Vector3(0.275, 0.02, -0.1), Vector3.ZERO, 0.005)
		kit.box(&"glass", Vector3(0.03, 0.14, 0.12), at + Vector3(0.275, 0.02, 0.11), Vector3.ZERO, 0.005)
	if shape.has("panorama"):
		var at := Vector3(shape.panorama[0], height, shape.panorama[1])
		kit.tube(&"shade", 0.19, 0.16, at + Vector3.UP * 0.08, Vector3.UP, 0.17, 14)
		kit.tube(&"paint", 0.16, 0.34, at + Vector3.UP * 0.33, Vector3.UP, 0.15, 14)
		kit.box(&"glass", Vector3(0.03, 0.18, 0.17), at + Vector3(0.15, 0.35, 0.0), Vector3.ZERO, 0.005)
	if shape.has("dazzler"):
		var at := Vector3(shape.dazzler[0], height, shape.dazzler[1])
		kit.box(&"paint", Vector3(0.4, 0.42, 0.42), at + Vector3.UP * 0.26, Vector3.ZERO, 0.06)
		kit.tube(&"glass", 0.13, 0.03, at + Vector3(0.21, 0.28, 0.0), Vector3.RIGHT, -1.0, 16)
	if shape.has("searchlight"):
		var at := Vector3(shape.searchlight[0], height + 0.05, shape.searchlight[1])
		kit.tube(&"shade", 0.16, 0.2, at, Vector3.RIGHT, 0.18, 14)
		kit.tube(&"lamp", 0.15, 0.02, at + Vector3.RIGHT * 0.105, Vector3.RIGHT, -1.0, 14)
	if shape.has("station"):
		# Ferngesteuerte Waffenstation
		var at := Vector3(shape.station[0], height, shape.station[1])
		kit.tube(&"shade", 0.17, 0.2, at + Vector3.UP * 0.2, Vector3.UP, 0.14, 12)
		kit.box(&"paint", Vector3(0.4, 0.26, 0.16), at + Vector3(0.0, 0.42, 0.16), Vector3.ZERO, 0.03)
		kit.box(&"glass", Vector3(0.03, 0.14, 0.11), at + Vector3(0.2, 0.44, 0.16), Vector3.ZERO, 0.005)
		kit.box(&"shade", Vector3(0.3, 0.24, 0.2), at + Vector3(-0.05, 0.4, -0.2), Vector3.ZERO, 0.03)
		heavy_machine_gun(kit, at + Vector3(0.1, 0.44, 0.0))
	if shape.has("machine_gun"):
		var at := Vector3(shape.machine_gun[0], height, shape.machine_gun[1])
		kit.tube(&"metal", 0.05, 0.3, at + Vector3.UP * 0.2, Vector3.UP, 0.04, 8)
		heavy_machine_gun(kit, at + Vector3(0.1, 0.38, 0.0))


static func heavy_machine_gun(kit: MeshKit, at: Vector3) -> void:
	kit.box(&"metal", Vector3(0.62, 0.11, 0.09), at, Vector3.ZERO, 0.015)
	kit.tube(&"metal", 0.022, 0.95, at + Vector3(0.78, 0.01, 0.0), Vector3.RIGHT, 0.017, 7)
	kit.tube(&"metal", 0.034, 0.12, at + Vector3(1.24, 0.01, 0.0), Vector3.RIGHT, -1.0, 7)


static func _smoke_launchers(kit: MeshKit, shape: Dictionary, height: float, width: float) -> void:
	if not shape.has("smoke"):
		return
	var x: float = shape.smoke[0]
	var count: int = shape.smoke[1]
	for flank: float in [-1.0, 1.0]:
		var base := Vector3(x, height * 0.55, (width + 0.04) * flank)
		kit.box(&"shade", Vector3(0.12, 0.2, 0.08), base, Vector3.ZERO, 0.01)
		for i in count:
			@warning_ignore("integer_division")
			var column := i % ((count + 1) / 2)
			@warning_ignore("integer_division")
			var row := i / ((count + 1) / 2)
			var way := Vector3(1.0, 0.55, (0.35 + column * 0.25) * flank).normalized()
			kit.tube(&"metal", 0.042, 0.24, base + Vector3(column * -0.11 + 0.12, row * 0.1, 0.05 * flank) + way * 0.06, way, -1.0, 8)


## Aufbau eines Pionierfahrzeugs. Liefert die beweglichen Teile: `blade` mit `mesh` und Drehachse
## `hinge`, `arm` mit den Meshes `upper` und `fore`, ihren Längen und dem Drehkranz `base`. Beide
## Meshes des Arms zeigen gestreckt nach vorne.
static func _engineer_gear(kit: MeshKit, shape: Dictionary, materials: Dictionary[StringName, Material]) -> Dictionary:
	var size: Vector3 = shape.size
	var front := size.x / 2.0
	var cabin: Vector3 = shape.cabin
	var at := Vector3(shape.cabin_at.x, size.y + cabin.y / 2.0, shape.cabin_at.y)
	var back := at.x - cabin.x / 2.0
	kit.side_profile(&"paint", [
		Vector2(back, size.y), Vector2(at.x + cabin.x / 2.0, size.y),
		Vector2(at.x + cabin.x * 0.5 - 0.22, size.y + cabin.y), Vector2(back + 0.08, size.y + cabin.y),
	], cabin.z, at.z, 0.05)
	kit.box(&"glass", Vector3(0.05, cabin.y * 0.38, cabin.z * 0.72),
		at + Vector3(cabin.x / 2.0 - 0.12, cabin.y * 0.12, 0.0), Vector3(0, 0, atan2(0.22, cabin.y)), 0.01)
	for flank: float in [-1.0, 1.0]:
		for i in 2:
			kit.box(&"glass", Vector3(cabin.x * 0.24, cabin.y * 0.3, 0.03),
				at + Vector3(cabin.x * (0.18 - i * 0.36), cabin.y * 0.15, (cabin.z / 2.0 + 0.005) * flank), Vector3.ZERO, 0.01)
	kit.tube(&"shade", 0.34, 0.14, at + Vector3(-cabin.x * 0.15, cabin.y / 2.0 + 0.05, 0.0), Vector3.UP, 0.32, 16)
	var gun := at + Vector3(0.1, cabin.y / 2.0 + 0.34, 0.0)
	kit.tube(&"metal", 0.04, 0.24, gun + Vector3.DOWN * 0.14, Vector3.UP, -1.0, 6)
	heavy_machine_gun(kit, gun)
	kit.tube(&"lamp", 0.09, 0.1, at + Vector3(cabin.x * 0.3, cabin.y / 2.0 + 0.1, cabin.z * 0.32), Vector3.RIGHT, -1.0, 12)
	kit.tube(&"dark", 0.011, 2.0, at + Vector3(-cabin.x * 0.4, cabin.y / 2.0 + 1.0, -cabin.z * 0.4), Vector3(-0.1, 1, 0), 0.005, 4)
	kit.box(&"team", Vector3(cabin.x * 0.35, 0.02, cabin.z * 0.35),
		at + Vector3(cabin.x * 0.12, cabin.y / 2.0 + 0.012, cabin.z * 0.25), Vector3.ZERO, 0.005)
	var gear := {blade = {mesh = _blade(shape).finish(materials), hinge = Vector3(front * 0.8, 0.62, 0.0)}}
	if shape.has("crane"):
		_crane(kit, shape)
	if shape.get("arm", false):
		var base := Vector3(front * 0.42, size.y, size.z * 0.3)
		kit.tube(&"shade", 0.42, 0.4, base + Vector3.UP * 0.2, Vector3.UP, 0.38, 18)
		gear.arm = {
			base = base + Vector3.UP * 0.4, upper_length = 2.1, fore_length = 2.4,
			upper = _bone(2.1, 0.32, false).finish(materials), fore = _bone(2.4, 0.25, true).finish(materials),
		}
	return gear


## Gewölbtes Räumschild an zwei Armen mit Hydraulikzylindern
static func _blade(shape: Dictionary) -> MeshKit:
	var kit := MeshKit.new()
	var size: Vector3 = shape.size
	var front := size.x / 2.0
	var height: float = shape.blade
	for i in 4:
		var share := (i + 0.5) / 4.0
		kit.box(&"light", Vector3(0.09, height / 3.8, size.z + 0.5),
			Vector3(front + 0.78 - sin(share * PI) * 0.12, 0.16 + height * share, 0.0), Vector3(0, 0, (share - 0.5) * -0.75), 0.015)
	kit.box(&"metal", Vector3(0.14, 0.16, size.z + 0.54), Vector3(front + 0.84, 0.16, 0.0), Vector3(0, 0, 0.35), 0.02)
	for flank: float in [-1.0, 1.0]:
		var z := size.z * 0.3 * flank
		kit.box(&"shade", Vector3(1.35, 0.22, 0.22), Vector3(front + 0.12, 0.6, z))
		kit.tube(&"paint", 0.075, 0.8, Vector3(front * 0.95, 1.12, z), Vector3(1.0, -0.5, 0.0), -1.0, 10)
		kit.tube(&"metal", 0.045, 0.9, Vector3(front * 0.95 + 0.45, 0.9, z), Vector3(1.0, -0.5, 0.0), -1.0, 10)
	return kit


## Glied eines Baggerarms entlang x mit Hydraulikzylinder und Gelenk, am letzten sitzt der Löffel.
static func _bone(length: float, thick: float, has_bucket: bool) -> MeshKit:
	var kit := MeshKit.new()
	kit.mud_height = 0.0
	kit.box(&"light", Vector3(length + 0.15, thick, 0.24), Vector3(length / 2.0, 0.0, 0.0), Vector3.ZERO, 0.03)
	kit.tube(&"metal", 0.05, length * 0.62, Vector3(length * 0.5, 0.3, 0.0), Vector3.RIGHT, -1.0, 8)
	kit.tube(&"metal", 0.12, 0.34, Vector3(length, 0.0, 0.0), Vector3.BACK, -1.0, 12)
	if has_bucket:
		kit.box(&"metal", Vector3(0.65, 0.5, 0.85), Vector3(length + 0.1, -0.3, 0.0), Vector3(0.0, 0.0, -0.5), 0.05)
		for i in 5:
			kit.box(&"metal", Vector3(0.22, 0.05, 0.07), Vector3(length + 0.3, -0.62, (i - 2) * 0.19), Vector3(0, 0, -1.9), 0.01)
	return kit


## Kranausleger, zur Fahrt nach hinten gelegt, dazu Schleppstange und Seilwinde.
static func _crane(kit: MeshKit, shape: Dictionary) -> void:
	var size: Vector3 = shape.size
	var top: float = size.y + shape.cabin.y
	var side: float = shape.crane
	var pivot := Vector3(size.x * 0.33, top * 0.94 if side == 0.0 else size.y + 0.75, side)
	var tip := pivot + Vector3(-size.x * 0.68, 0.55, 0.0)
	var way := tip - pivot
	kit.tube(&"shade", 0.36, pivot.y - size.y + 0.15, Vector3(pivot.x, (pivot.y + size.y) / 2.0, side), Vector3.UP, 0.3, 18)
	for offset: float in [-0.95, 0.95] if side == 0.0 else [0.0]:
		kit.box(&"light", Vector3(way.length(), 0.3, 0.26), (pivot + tip) / 2.0 + Vector3(0.0, 0.0, offset * 0.6), Vector3(0.0, -0.13 * offset, atan2(way.y, way.x)), 0.03)
	kit.tube(&"metal", 0.09, way.length() * 0.4, pivot + way * 0.25 + Vector3.DOWN * 0.28, way, -1.0, 12)
	kit.tube(&"metal", 0.17, 0.3, tip, Vector3.BACK, -1.0, 14)
	kit.tube(&"dark", 0.018, 0.75, tip + Vector3.DOWN * 0.4, Vector3.UP, -1.0, 6)
	kit.box(&"metal", Vector3(0.18, 0.26, 0.14), tip + Vector3.DOWN * 0.85, Vector3.ZERO, 0.04)
	kit.tube(&"metal", 0.05, size.x * 0.5, Vector3(-size.x * 0.12, size.y + 0.1, -size.z * 0.4), Vector3.RIGHT, -1.0, 8)


## Fahrgestell mit Rädern und Fahrerhaus. Liefert die Rückwand des Fahrerhauses.
static func truck_chassis(kit: MeshKit, shape: Dictionary) -> float:
	var front: float = shape.length / 2.0
	var width: float = shape.width
	var cab: Vector2 = shape.cab
	for z: float in [-0.42, 0.42]:
		kit.box(&"metal", Vector3(shape.length - 0.4, 0.24, 0.1), Vector3(-0.1, 0.98, z))
	for axle: float in shape.axles:
		kit.tube(&"metal", 0.09, width - 0.5, Vector3(front * axle, 0.6, 0.0), Vector3.BACK, -1.0, 8)
		for flank: float in [-1.0, 1.0]:
			wheel(kit, Vector3(front * axle, 0.6, flank * (width / 2.0 - 0.21)), 0.6, 0.4, flank)
			kit.box(&"shade", Vector3(1.3, 0.05, 0.46), Vector3(front * axle, 1.27, flank * (width / 2.0 - 0.23)), Vector3.ZERO, 0.01)
	# Bei Haubenwagen steht das Fahrerhaus hinter dem Motor.
	var hood: float = shape.get("hood", 0.0)
	var face := front - hood
	var rear := face - cab.x
	var roof := 0.85 + cab.y
	var glass := 0.85 + cab.y * 0.47
	if hood > 0.0:
		kit.side_profile(&"paint", [Vector2(rear, 0.95), Vector2(face + 0.03, 0.95), Vector2(face + 0.03, glass), Vector2(face - shape.slope, roof), Vector2(rear, roof)], width * 0.94, 0.0, 0.07)
		kit.side_profile(&"paint", [Vector2(face - 0.1, 0.95), Vector2(front, 0.95), Vector2(front, glass - 0.12), Vector2(face - 0.1, glass + 0.06)], width * 0.56, 0.0, 0.1)
		for flank: float in [-1.0, 1.0]:
			# Kotflügel mit Trittbrett
			kit.side_profile(&"paint", [Vector2(face - 0.2, 0.95), Vector2(face + 0.05, 1.32), Vector2(front - 0.25, 1.32), Vector2(front, 1.12), Vector2(front, 0.95), Vector2(front - 0.2, 1.2), Vector2(face + 0.12, 1.2)], width * 0.24, width * 0.37 * flank, 0.03)
			for i in 5:
				kit.box(&"dark", Vector3(0.05, 0.24, 0.02), Vector3(face + 0.45 + i * 0.14, glass - 0.28, width * 0.281 * flank), Vector3.ZERO, 0.004)
	else:
		kit.side_profile(&"paint", [
			Vector2(rear, 0.95), Vector2(front - 0.95, 0.95), Vector2(front - 0.75, 0.72), Vector2(front, 0.72), Vector2(front + 0.03, glass),
			Vector2(front - shape.slope, roof), Vector2(rear, roof),
		], width, 0.0, 0.07)
	var lean := atan2(float(shape.slope), roof - glass)
	for flank: float in [-1.0, 1.0]:
		kit.box(&"glass", Vector3(0.03, (roof - glass) * 0.8 / cos(lean), width * 0.43),
			Vector3(face + 0.035 - shape.slope * 0.5, (glass + roof) / 2.0, width * 0.225 * flank), Vector3(0.0, 0.0, lean), 0.01)
		kit.box(&"glass", Vector3(cab.x * 0.38, cab.y * 0.3, 0.03), Vector3(rear + cab.x * 0.42, 0.85 + cab.y * 0.7, (width / 2.0 + 0.002) * flank), Vector3.ZERO, 0.01)
		# Türfuge, Griff, Trittstufen, Spiegel, Scheinwerfer
		kit.box(&"dark", Vector3(0.02, cab.y * 0.72, 0.012), Vector3(rear + cab.x * 0.2, 0.9 + cab.y * 0.45, (width / 2.0 + 0.001) * flank), Vector3.ZERO, 0.002)
		kit.box(&"metal", Vector3(0.16, 0.03, 0.04), Vector3(rear + cab.x * 0.32, 0.85 + cab.y * 0.42, (width / 2.0 + 0.02) * flank), Vector3.ZERO, 0.008)
		kit.box(&"metal", Vector3(0.5, 0.05, 0.2), Vector3(rear + cab.x * 0.4, 0.62, (width / 2.0 - 0.1) * flank))
		kit.box(&"dark", Vector3(0.06, 0.42, 0.24), Vector3(face - shape.slope * 0.6 - 0.1, glass + 0.36, (width / 2.0 + 0.24) * flank), Vector3.ZERO, 0.015)
		kit.pipe(&"metal", 0.014, [Vector3(face - 0.3, glass + 0.1, width / 2.0 * flank), Vector3(face - shape.slope * 0.6 - 0.1, glass + 0.2, (width / 2.0 + 0.24) * flank)], 4)
		kit.box(&"shade", Vector3(0.06, 0.26, 0.42), Vector3(front + 0.03, 1.02, width * 0.35 * flank), Vector3.ZERO, 0.02)
		kit.box(&"lamp", Vector3(0.03, 0.15, 0.17), Vector3(front + 0.06, 1.03, width * 0.38 * flank), Vector3.ZERO, 0.01)
	kit.box(&"shade", Vector3(0.28, 0.32, width), Vector3(front + 0.06, 0.62 if hood == 0.0 else 0.8, 0.0), Vector3.ZERO, 0.05)
	for i in 5:
		kit.box(&"dark", Vector3(0.03, 0.035, width * 0.42), Vector3(front + 0.035, 0.95 + i * 0.075, 0.0), Vector3.ZERO, 0.005)
	kit.tube(&"shade", 0.3, 0.08, Vector3(rear + cab.x * 0.55, roof + 0.03, width * 0.2), Vector3.UP, 0.28, 16)
	kit.box(&"team", Vector3(0.22, 0.02, width * 0.7), Vector3(rear + cab.x * 0.2, roof + 0.012, 0.0), Vector3.ZERO, 0.005)
	# Tank, Batteriekasten, Auspuff hinter dem Fahrerhaus
	kit.tube(&"metal", 0.27, 0.95, Vector3(0.05, 0.82, width / 2.0 - 0.3), Vector3.RIGHT, -1.0, 16)
	kit.box(&"shade", Vector3(0.7, 0.45, 0.4), Vector3(0.05, 0.82, 0.25 - width / 2.0))
	kit.tube(&"metal", 0.075, 1.5, Vector3(rear - 0.14, 1.9, -width * 0.4), Vector3.UP, -1.0, 10)
	return rear


static func wheel(kit: MeshKit, at: Vector3, radius: float, width: float, flank: float) -> void:
	kit.tube(&"rubber", radius, width * 0.7, at, Vector3.BACK, -1.0, 22)
	for side: float in [-1.0, 1.0]:
		kit.tube(&"rubber", radius, width * 0.16, at + Vector3.BACK * side * width * 0.42, Vector3.BACK * side, radius * 0.88, 22)
	# Profilstollen
	for i in 22:
		var turn := i * TAU / 22.0
		kit.box(&"rubber", Vector3(0.05, 0.05, width * 0.8), at + Vector3(cos(turn), sin(turn), 0.0) * radius, Vector3(0, 0, turn), 0.01)
	kit.tube(&"shade", radius * 0.55, 0.05, at + Vector3.BACK * flank * width * 0.45, Vector3.BACK * flank, radius * 0.45, 16)
	kit.tube(&"metal", radius * 0.2, 0.12, at + Vector3.BACK * flank * width * 0.48, Vector3.BACK * flank, radius * 0.16, 10)
	for i in 8:
		var turn := i * TAU / 8.0
		kit.tube(&"metal", 0.022, 0.03, at + Vector3(cos(turn) * radius * 0.34, sin(turn) * radius * 0.34, flank * width * 0.52), Vector3.BACK, -1.0, 5)


static func _truck(shape: Dictionary, materials: Dictionary[StringName, Material]) -> Dictionary:
	var kit := MeshKit.new()
	var rear := truck_chassis(kit, shape)
	var front: float = shape.length / 2.0
	var width: float = shape.width
	var deck := 1.38
	# Pritsche mit Bordwänden aus einzelnen Feldern
	var head := rear - 0.35
	var bed := head + front
	var middle := (head - front) / 2.0
	kit.box(&"shade", Vector3(bed, 0.14, width), Vector3(middle, deck, 0.0))
	var bays := 4
	for flank: float in [-1.0, 1.0]:
		for i in bays:
			var x := head - bed * (i + 0.5) / bays
			kit.box(&"paint", Vector3(bed / bays - 0.05, 0.4, 0.05), Vector3(x, deck + 0.28, (width / 2.0 - 0.02) * flank), Vector3.ZERO, 0.012)
			for rib: float in [-0.25, 0.25]:
				kit.box(&"shade", Vector3(0.05, 0.36, 0.03), Vector3(x + rib * bed / bays, deck + 0.28, (width / 2.0 + 0.02) * flank), Vector3.ZERO, 0.008)
		for i in bays + 1:
			kit.box(&"metal", Vector3(0.07, 0.5, 0.08), Vector3(head - bed * i / bays, deck + 0.28, (width / 2.0 - 0.01) * flank), Vector3.ZERO, 0.01)
		kit.box(&"red", Vector3(0.03, 0.09, 0.2), Vector3(-front - 0.02, 1.12, width * 0.4 * flank), Vector3.ZERO, 0.01)
	kit.box(&"paint", Vector3(0.05, 0.4, width - 0.1), Vector3(-front, deck + 0.28, 0.0), Vector3.ZERO, 0.012)
	kit.box(&"paint", Vector3(0.06, 0.95, width), Vector3(head, deck + 0.55, 0.0), Vector3.ZERO, 0.015)
	for i in 5:
		kit.pipe(&"metal", 0.02, [Vector3(head, deck + 1.0, (i - 2) * width * 0.23), Vector3(head, deck + 1.35, (i - 2) * width * 0.23)], 5)
	kit.pipe(&"metal", 0.025, [Vector3(head, deck + 1.35, -width * 0.47), Vector3(head, deck + 1.35, width * 0.47)], 5)
	var crates: Array[Vector3] = []
	for i in 4:
		crates.append(Vector3(rear - 1.15 - i * (bed - 1.6) / 3.0, deck + 0.07, 0.0))
	return {
		hull = kit.finish(materials), crates = crates, exhaust = [Vector3(rear - 0.14, 2.68, -width * 0.4)], exhaust_up = true, tracked = false,
		gauge = width - 0.42, track = 0.4,
	}
