# SPDX-License-Identifier: GPL-3.0-or-later
class_name JetFactory
extends RefCounted
## Baut die Kampfflugzeuge, die auf einem Fliegerhorst stehen. Alle Maße in `SHAPES` sind die
## wirklichen in Metern, das fertige Modell ist um `SCALE` kleiner. Der Nullpunkt liegt in der Mitte des
## Rumpfs, vorne ist +x.

## Wie bei den Transportflugzeugen etwa halb so groß wie in Wirklichkeit.
const SCALE := 0.52

## `hull` sind die Stationen des Rumpfs wie in `MeshKit.spine`. `pods` sind weitere Rümpfe auf beiden
## Seiten: Stationen und Abstand von der Mitte, `keel` einer darunter. `planes` sind Flächen auf beiden
## Seiten (Farbe, vier Ecken, Dicke), `fins` solche in der Mitte. `canopy` ist die Haube: x, y und ihre
## halben Maße. `intakes` sind die dunklen Öffnungen (Mitte, Größe, Neigung), `nozzles` die Düsen mit
## Radius. `gear` gibt das Bugrad, die Räder am Rumpf und deren Abstand von der Mitte an. An `racks`
## hängen die Waffen einer Seite, die beim Schießen zuerst fehlen vorne in der Reihe.
const SHAPES: Dictionary[String, Dictionary] = {
	"f_35a": {
		tone = Color(0.29, 0.305, 0.32), second = Color(0.33, 0.345, 0.36),
		hull = [[7.8, -0.12, 0.04, 0.04], [7.0, -0.1, 0.38, 0.32], [5.7, 0.0, 0.72, 0.6, 2.2], [4.3, 0.06, 0.98, 0.8, 2.6], [2.6, 0.02, 1.45, 0.86, 3.0], [0.0, -0.04, 1.72, 0.9, 3.0], [-2.8, 0.0, 1.55, 0.82, 3.0], [-5.0, 0.06, 1.0, 0.72, 2.4], [-6.4, 0.08, 0.68, 0.66]],
		pods = [], planes = [
			[&"paint", [Vector3(3.0, 0.12, 1.3), Vector3(-1.9, 0.02, 5.35), Vector3(-3.1, 0.02, 5.35), Vector3(-3.9, 0.12, 1.3)], 0.22],
			[&"paint", [Vector3(-4.2, 0.05, 0.9), Vector3(-6.7, 0.05, 3.45), Vector3(-7.7, 0.05, 3.35), Vector3(-7.4, 0.05, 1.0)], 0.14],
			[&"light", [Vector3(-3.0, 0.5, 1.15), Vector3(-5.1, 2.6, 2.05), Vector3(-6.4, 2.6, 2.05), Vector3(-6.4, 0.5, 1.15)], 0.16],
		], fins = [], canopy = [4.2, 0.72, 1.75, 0.52, 0.56], gold = true,
		intakes = [[Vector3(3.55, -0.05, 1.16), Vector3(0.1, 0.86, 0.5), Vector3(0.0, 0.5, 0.25)]],
		nozzles = [[Vector3(-6.9, 0.08, 0.0), 0.62]], gear = [4.6, -1.0, 1.5], racks = [],
	},
	"f_15e": {
		tone = Color(0.2, 0.215, 0.23), second = Color(0.235, 0.25, 0.265),
		hull = [[9.7, -0.28, 0.04, 0.04], [8.5, -0.2, 0.44, 0.42], [7.0, -0.05, 0.64, 0.64], [5.0, 0.1, 0.74, 0.82], [3.0, 0.15, 0.78, 0.82], [1.0, 0.22, 0.72, 0.62, 2.6], [-3.0, 0.26, 0.62, 0.42, 3.0], [-7.2, 0.2, 0.5, 0.26]],
		pods = [
			[[[4.0, 0.12, 0.46, 0.62, 6.0], [2.8, 0.0, 0.52, 0.84, 6.0], [0.6, -0.05, 0.76, 0.86, 4.0], [-3.0, 0.0, 0.8, 0.8, 3.0], [-6.2, 0.02, 0.68, 0.68], [-7.3, 0.02, 0.6, 0.6]], 1.2],
			[[[3.0, -0.3, 0.1, 0.15], [2.0, -0.3, 0.42, 0.52, 2.4], [-2.6, -0.3, 0.42, 0.52, 2.4], [-4.4, -0.3, 0.1, 0.15]], 2.05],
			[[[-3.6, 0.16, 0.24, 0.24, 3.0], [-9.4, 0.16, 0.12, 0.14, 3.0]], 2.0],
		], planes = [
			[&"paint", [Vector3(1.9, 0.5, 1.6), Vector3(-2.7, 0.44, 6.5), Vector3(-4.3, 0.44, 6.5), Vector3(-4.6, 0.5, 1.6)], 0.26],
			[&"paint", [Vector3(-5.6, 0.14, 1.9), Vector3(-8.1, 0.14, 4.3), Vector3(-9.6, 0.14, 4.3), Vector3(-9.2, 0.14, 1.9)], 0.14],
			[&"light", [Vector3(-5.3, 0.2, 2.0), Vector3(-7.9, 3.7, 2.0), Vector3(-9.2, 3.7, 2.0), Vector3(-8.7, 0.2, 2.0)], 0.16],
		], fins = [], canopy = [5.0, 0.95, 2.4, 0.56, 0.56],
		intakes = [[Vector3(4.02, 0.1, 1.2), Vector3(0.1, 1.16, 0.84), Vector3(0.0, 0.0, 0.2)]],
		nozzles = [[Vector3(-7.8, 0.02, 1.15), 0.56]], gear = [5.6, -1.6, 1.7],
		racks = [Vector3(-1.4, -0.35, 3.1)],
	},
	"eurofighter": {
		tone = Color(0.47, 0.5, 0.52), second = Color(0.5, 0.53, 0.55),
		hull = [[8.0, -0.16, 0.04, 0.04], [7.1, -0.1, 0.38, 0.36], [5.6, 0.02, 0.58, 0.62], [4.0, 0.12, 0.66, 0.78], [2.0, 0.12, 0.82, 0.76, 2.6], [-1.0, 0.1, 1.05, 0.72, 3.0], [-4.0, 0.08, 1.02, 0.64, 3.0], [-6.4, 0.06, 0.9, 0.5, 3.0]],
		pods = [], keel = [[3.9, -0.95, 0.76, 0.3, 5.0], [2.6, -0.86, 0.8, 0.36, 4.0], [-1.4, -0.6, 0.72, 0.36, 3.0], [-3.4, -0.4, 0.4, 0.2]],
		planes = [
			[&"paint", [Vector3(2.6, -0.24, 0.8), Vector3(-3.9, -0.32, 5.3), Vector3(-4.9, -0.32, 5.3), Vector3(-4.7, -0.24, 0.8)], 0.2],
			[&"light", [Vector3(5.4, 0.12, 0.5), Vector3(4.1, -0.12, 2.0), Vector3(3.4, -0.12, 2.0), Vector3(3.5, 0.1, 0.5)], 0.1],
		], fins = [[&"light", [Vector3(-1.8, 0.7, 0.0), Vector3(-5.6, 3.5, 0.0), Vector3(-7.0, 3.5, 0.0), Vector3(-6.4, 0.6, 0.0)], 0.18]],
		canopy = [4.4, 0.78, 1.7, 0.5, 0.52], tips = [Vector3(-3.9, -0.32, 5.35), 2.6, 0.16],
		intakes = [[Vector3(3.95, -0.95, 0.38), Vector3(0.1, 0.46, 0.68), Vector3(0.0, 0.0, -0.2)]],
		nozzles = [[Vector3(-6.8, 0.06, 0.5), 0.46]], gear = [4.4, -1.4, 1.5],
		racks = [Vector3(-0.4, -0.58, 2.5), Vector3(-2.0, -0.6, 3.7)],
	},
	"tornado": {
		tone = Color(0.38, 0.41, 0.43), second = Color(0.33, 0.36, 0.38),
		hull = [[8.4, -0.2, 0.04, 0.04], [7.3, -0.12, 0.42, 0.42], [5.8, 0.0, 0.62, 0.68], [4.0, 0.12, 0.74, 0.86, 2.6], [2.4, 0.1, 1.1, 0.88, 4.0], [0.0, 0.1, 1.28, 0.88, 4.0], [-3.5, 0.1, 1.2, 0.8, 3.5], [-6.1, 0.08, 1.02, 0.62, 3.0]],
		pods = [[[[3.2, 0.1, 0.32, 0.66, 6.0], [1.0, 0.1, 0.42, 0.74, 6.0], [-2.0, 0.05, 0.3, 0.5, 4.0]], 1.2]],
		planes = [
			[&"paint", [Vector3(3.2, 0.62, 1.0), Vector3(0.8, 0.62, 2.3), Vector3(-1.9, 0.62, 2.3), Vector3(-1.9, 0.62, 1.0)], 0.3],
			[&"paint", [Vector3(0.9, 0.62, 1.9), Vector3(-2.6, 0.56, 5.7), Vector3(-3.9, 0.56, 5.7), Vector3(-2.4, 0.62, 1.9)], 0.18],
			[&"paint", [Vector3(-4.2, 0.0, 1.0), Vector3(-6.7, 0.0, 3.4), Vector3(-7.9, 0.0, 3.4), Vector3(-7.6, 0.0, 1.0)], 0.14],
		], fins = [[&"light", [Vector3(-2.2, 0.85, 0.0), Vector3(-5.7, 4.1, 0.0), Vector3(-7.3, 4.1, 0.0), Vector3(-6.9, 0.7, 0.0)], 0.2]],
		canopy = [4.9, 0.86, 2.2, 0.52, 0.52], tanks = [Vector3(-0.6, -0.42, 3.3), 5.4, 0.36],
		intakes = [[Vector3(3.24, 0.1, 1.2), Vector3(0.1, 1.2, 0.54), Vector3(0.0, 0.0, 0.25)]],
		nozzles = [[Vector3(-6.7, 0.02, 0.54), 0.48]], gear = [4.8, -1.4, 1.3],
		racks = [Vector3(1.4, -1.06, 0.55), Vector3(-1.6, -1.02, 0.55)],
	},
	"j_20": {
		tone = Color(0.24, 0.265, 0.29), second = Color(0.335, 0.36, 0.38), third = Color(0.28, 0.3, 0.325), pattern = 1,
		hull = [[10.5, -0.12, 0.04, 0.04], [9.1, -0.08, 0.48, 0.36], [7.4, 0.0, 0.82, 0.62], [5.4, 0.1, 1.08, 0.9, 2.4], [3.0, 0.05, 1.65, 0.94, 3.4], [-1.0, 0.0, 1.88, 0.92, 3.4], [-5.0, 0.02, 1.7, 0.78, 3.0], [-7.9, 0.04, 1.3, 0.6, 2.8]],
		pods = [[[[4.7, 0.0, 0.42, 0.66, 4.0], [2.4, 0.0, 0.5, 0.8, 4.0], [-1.0, -0.05, 0.4, 0.7, 4.0]], 1.5]],
		planes = [
			[&"paint", [Vector3(1.2, 0.16, 1.7), Vector3(-4.6, 0.02, 6.45), Vector3(-6.0, 0.02, 6.45), Vector3(-6.3, 0.16, 1.7)], 0.24],
			[&"light", [Vector3(4.6, 0.36, 1.7), Vector3(2.4, 0.66, 3.9), Vector3(1.4, 0.66, 3.9), Vector3(1.9, 0.36, 1.7)], 0.12],
			[&"light", [Vector3(-5.4, 0.55, 1.35), Vector3(-7.3, 2.7, 2.3), Vector3(-8.7, 2.7, 2.3), Vector3(-8.4, 0.5, 1.35)], 0.16],
			[&"shade", [Vector3(-6.2, -0.4, 1.4), Vector3(-7.4, -1.5, 1.9), Vector3(-8.2, -1.5, 1.9), Vector3(-8.2, -0.4, 1.4)], 0.12],
		], fins = [], canopy = [6.1, 0.8, 2.1, 0.58, 0.56], gold = true,
		intakes = [[Vector3(4.74, 0.0, 1.5), Vector3(0.1, 1.1, 0.7), Vector3(0.0, 0.3, 0.25)]],
		nozzles = [[Vector3(-8.5, 0.0, 0.66), 0.56]], gear = [6.4, -2.0, 1.7], racks = [],
	},
	"j_16": {
		tone = Color(0.27, 0.29, 0.31), second = Color(0.3, 0.32, 0.34), flanker = true,
		hull = [[10.9, -0.56, 0.04, 0.04], [9.6, -0.42, 0.44, 0.44], [8.0, -0.2, 0.68, 0.74], [6.2, 0.1, 0.8, 1.02], [4.0, 0.36, 0.8, 0.98], [1.6, 0.38, 0.9, 0.66, 2.6], [-2.0, 0.3, 1.1, 0.46, 3.0], [-6.0, 0.16, 0.7, 0.32, 3.0], [-9.4, 0.06, 0.34, 0.3], [-10.6, 0.06, 0.2, 0.2]],
		canopy = [5.8, 0.98, 2.6, 0.56, 0.6], racks = [Vector3(-0.6, -0.5, 3.4)],
	},
	"su_35s": {
		tone = Color(0.24, 0.29, 0.33), second = Color(0.35, 0.4, 0.44), third = Color(0.29, 0.34, 0.385), pattern = 1, flanker = true,
		hull = [[10.9, -0.56, 0.04, 0.04], [9.6, -0.42, 0.46, 0.46], [8.0, -0.2, 0.7, 0.74], [6.2, 0.08, 0.78, 0.96], [4.2, 0.32, 0.74, 0.88], [1.6, 0.34, 0.9, 0.58, 2.6], [-2.0, 0.3, 1.1, 0.44, 3.0], [-6.0, 0.16, 0.7, 0.32, 3.0], [-9.6, 0.06, 0.36, 0.32], [-11.0, 0.06, 0.22, 0.22]],
		canopy = [6.1, 0.9, 1.8, 0.54, 0.58], racks = [Vector3(-0.6, -0.4, 3.4), Vector3(-1.8, -0.36, 4.9)],
	},
	"su_34": {
		tone = Color(0.17, 0.3, 0.34), second = Color(0.23, 0.38, 0.42), third = Color(0.2, 0.34, 0.38), pattern = 1, flanker = true,
		hull = [[11.7, -0.34, 0.08, 0.04], [11.2, -0.32, 0.5, 0.14, 2.6], [10.2, -0.24, 0.8, 0.34, 2.8], [8.8, -0.04, 1.0, 0.68, 2.8], [7.2, 0.26, 1.08, 1.02, 3.0], [5.0, 0.42, 1.08, 1.08, 3.0], [2.4, 0.42, 1.0, 0.86, 2.8], [-2.0, 0.32, 1.1, 0.5, 3.0], [-6.0, 0.2, 0.8, 0.4, 3.0], [-10.0, 0.16, 0.46, 0.44], [-11.6, 0.2, 0.32, 0.34]],
		canopy = [7.7, 0.82, 1.35, 0.52, 0.94], racks = [Vector3(-0.6, -0.5, 3.4)],
		planes = [[&"light", [Vector3(5.4, 0.2, 0.9), Vector3(3.4, 0.2, 3.1), Vector3(2.5, 0.2, 3.1), Vector3(2.6, 0.2, 0.9)], 0.12]],
	},
	"f_16am": {
		tone = Color(0.42, 0.445, 0.465), second = Color(0.35, 0.375, 0.395),
		hull = [[7.6, -0.12, 0.04, 0.04], [6.6, -0.08, 0.34, 0.32], [5.2, 0.0, 0.56, 0.54], [3.6, 0.1, 0.64, 0.66], [1.5, 0.12, 0.78, 0.7, 2.6], [-1.5, 0.1, 0.84, 0.68, 2.6], [-4.2, 0.1, 0.68, 0.64], [-6.2, 0.1, 0.54, 0.54]],
		pods = [[[[-3.6, 0.0, 0.26, 0.2, 3.0], [-6.6, 0.0, 0.16, 0.12, 3.0]], 0.72]],
		keel = [[3.5, -0.78, 0.5, 0.36, 3.0], [2.0, -0.72, 0.56, 0.42, 3.0], [-1.6, -0.5, 0.5, 0.36, 3.0], [-3.6, -0.3, 0.3, 0.2]],
		planes = [
			[&"paint", [Vector3(1.4, 0.08, 0.6), Vector3(-2.0, 0.08, 4.7), Vector3(-3.1, 0.08, 4.7), Vector3(-3.2, 0.08, 0.6)], 0.2],
			[&"paint", [Vector3(4.6, 0.16, 0.45), Vector3(1.2, 0.12, 1.4), Vector3(-0.8, 0.12, 1.4), Vector3(-0.8, 0.12, 0.45)], 0.12],
			[&"paint", [Vector3(-4.5, 0.0, 0.7), Vector3(-6.3, -0.24, 2.8), Vector3(-7.1, -0.24, 2.8), Vector3(-7.0, 0.0, 0.7)], 0.12],
			[&"shade", [Vector3(-3.6, -0.4, 0.4), Vector3(-4.4, -1.2, 0.7), Vector3(-5.4, -1.2, 0.7), Vector3(-5.4, -0.4, 0.4)], 0.08],
		], fins = [[&"light", [Vector3(-2.6, 0.7, 0.0), Vector3(-5.8, 3.5, 0.0), Vector3(-7.0, 3.5, 0.0), Vector3(-6.4, 0.6, 0.0)], 0.18]],
		canopy = [3.8, 0.66, 1.7, 0.5, 0.52],
		intakes = [[Vector3(3.52, -0.8, 0.0), Vector3(0.1, 0.46, 0.78), Vector3(0.0, 0.0, -0.15)]],
		nozzles = [[Vector3(-6.7, 0.1, 0.0), 0.5]], gear = [1.6, -1.5, 1.2],
		racks = [Vector3(-2.2, 0.08, 4.85), Vector3(-1.2, -0.42, 3.2)],
	},
	"su_25": {
		tone = Color(0.27, 0.3, 0.2), second = Color(0.36, 0.32, 0.21), third = Color(0.19, 0.24, 0.17), pattern = 1,
		hull = [[7.7, -0.3, 0.1, 0.1], [7.2, -0.3, 0.32, 0.34], [6.0, -0.15, 0.54, 0.64], [4.2, 0.02, 0.58, 0.9], [2.0, 0.08, 0.62, 0.9], [-2.0, 0.06, 0.58, 0.84], [-5.0, 0.24, 0.42, 0.62], [-7.9, 0.5, 0.16, 0.3]],
		pods = [
			[[[2.5, 0.05, 0.44, 0.52], [1.8, 0.05, 0.54, 0.62], [-2.4, 0.0, 0.52, 0.58], [-3.8, -0.06, 0.4, 0.42]], 1.05],
			[[[1.1, 0.26, 0.1, 0.12], [0.7, 0.26, 0.22, 0.24], [-1.3, 0.26, 0.22, 0.24], [-1.9, 0.26, 0.08, 0.1]], 7.1],
		], planes = [
			[&"paint", [Vector3(2.0, 0.5, 1.0), Vector3(0.4, 0.28, 7.0), Vector3(-0.9, 0.28, 7.0), Vector3(-1.6, 0.5, 1.0)], 0.26],
			[&"paint", [Vector3(-5.4, 0.6, 0.2), Vector3(-6.4, 0.8, 2.3), Vector3(-7.4, 0.8, 2.3), Vector3(-7.2, 0.6, 0.2)], 0.14],
		], fins = [[&"light", [Vector3(-4.2, 0.7, 0.0), Vector3(-6.3, 3.3, 0.0), Vector3(-7.5, 3.3, 0.0), Vector3(-7.4, 0.5, 0.0)], 0.18]],
		canopy = [4.8, 0.86, 1.05, 0.46, 0.44],
		intakes = [[Vector3(2.52, 0.05, 1.05), Vector3(0.08, 0.78, 0.68), Vector3(0.0, 0.0, 0.1)]],
		nozzles = [[Vector3(-4.0, -0.06, 1.05), 0.38]], gear = [4.4, -0.6, 1.2],
		racks = [Vector3(0.2, -0.3, 3.6)],
	},
}
## Was die drei Verwandten der Su-27 gemeinsam haben
const FLANKER := {
	pods = [
		[[[2.9, -0.86, 0.52, 0.56, 6.0], [1.4, -0.84, 0.6, 0.64, 5.0], [-2.6, -0.6, 0.74, 0.74, 2.6], [-6.6, -0.34, 0.7, 0.7], [-8.1, -0.26, 0.62, 0.62]], 1.45],
		[[[-3.4, -0.1, 0.24, 0.3, 3.0], [-9.2, -0.1, 0.14, 0.18, 3.0]], 2.3],
	],
	planes = [
		[&"paint", [Vector3(6.4, 0.16, 0.5), Vector3(1.2, 0.16, 2.6), Vector3(-6.2, 0.16, 2.6), Vector3(-6.2, 0.16, 0.5)], 0.36],
		[&"paint", [Vector3(1.6, 0.16, 2.3), Vector3(-2.9, 0.1, 7.0), Vector3(-4.6, 0.1, 7.3), Vector3(-4.3, 0.16, 2.3)], 0.24],
		[&"paint", [Vector3(-6.2, -0.1, 2.2), Vector3(-8.7, -0.1, 4.9), Vector3(-10.0, -0.1, 4.9), Vector3(-9.3, -0.1, 2.2)], 0.16],
		[&"light", [Vector3(-4.9, 0.1, 2.35), Vector3(-7.3, 3.7, 2.35), Vector3(-8.9, 3.7, 2.35), Vector3(-8.3, 0.1, 2.35)], 0.18],
	],
	fins = [], intakes = [[Vector3(2.94, -0.86, 1.45), Vector3(0.1, 0.92, 0.84), Vector3(0.0, 0.0, 0.3)]],
	nozzles = [[Vector3(-8.6, -0.24, 1.45), 0.56]], gear = [6.0, -1.8, 2.2],
}
## So hoch liegt die Mitte des Rumpfs über dem Boden, wenn das Fahrwerk steht.
const STANCE := 2.35

static var _flame: ArrayMesh


static func has(id: String) -> bool:
	return SHAPES.has(id)


## Modell eines Typs mit `weapon`, der Kennung seiner Bewaffnung: `hull` und `gear`, das Fahrwerk.
## `stores` sind die Orte der Waffen in der Reihenfolge, in der sie abgefeuert werden, `store` ist deren
## Modell. `nozzles` sind die Düsen mit Ort `at` und `radius`, `tips` die Flügelspitzen.
static func build(id: String, faction: int, weapon: String) -> Dictionary:
	var shape: Dictionary = SHAPES[id]
	if shape.get("flanker", false):
		var whole := FLANKER.duplicate()
		whole.merge(shape, true)
		whole.planes = FLANKER.planes + shape.get("planes", [])
		shape = whole
	var materials := VehicleFactory.paints(faction, {base = shape.tone, second = shape.second, third = shape.get("third", shape.tone), pattern = shape.get("pattern", 0)})
	if shape.get("gold", false):
		# Die Haube ist gegen Radar bedampft und schimmert golden.
		var glass: StandardMaterial3D = materials[&"glass"]
		glass.albedo_color = Color(0.16, 0.11, 0.04)
		glass.metallic = 0.75
		glass.roughness = 0.12
	var kit := _kit()
	_body(kit, shape)
	_surfaces(kit, shape)
	_details(kit, shape)
	var gear := _kit()
	_gear(gear, shape)
	var model := {
		hull = kit.finish(materials), gear = gear.finish(materials), stores = [] as Array[Vector3], nozzles = [] as Array[Dictionary],
		tips = [] as Array[Vector3], rest = STANCE * SCALE, store = null,
	}
	for rack: Vector3 in shape.racks:
		for flank: float in [1.0, -1.0]:
			model.stores.append((rack + Vector3.DOWN * 0.24) * Vector3(1.0, 1.0, flank) * SCALE)
	if MissileFactory.has(weapon) and not model.stores.is_empty():
		model.store = MissileFactory.build(weapon).mesh
	for nozzle: Array in shape.nozzles:
		for flank: float in ([1.0, -1.0] if nozzle[0].z > 0.0 else [1.0]):
			model.nozzles.append({at = nozzle[0] * Vector3(1.0, 1.0, flank) * SCALE, radius = nozzle[1] * SCALE})
	var tip := Vector3.ZERO
	for plane: Array in shape.planes:
		for corner: Vector3 in plane[1]:
			if corner.z >= tip.z:
				tip = corner
	model.tips.assign([tip * SCALE, tip * Vector3(1.0, 1.0, -1.0) * SCALE])
	return model


static func _kit() -> MeshKit:
	var kit := MeshKit.new()
	kit.mud_height = 0.0
	kit.place(Transform3D(Basis.from_scale(Vector3.ONE * SCALE), Vector3.ZERO))
	return kit


static func _body(kit: MeshKit, shape: Dictionary) -> void:
	kit.spine(&"paint", shape.hull, 0.0, 20)
	if shape.has("keel"):
		kit.spine(&"paint", shape.keel, 0.0, 16)
	for pod: Array in shape.pods:
		for flank: float in [-1.0, 1.0]:
			kit.spine(&"paint", pod[0], pod[1] * flank, 16)
	for nozzle: Array in shape.nozzles:
		for flank: float in ([-1.0, 1.0] if nozzle[0].z > 0.0 else [1.0]):
			var at: Vector3 = nozzle[0] * Vector3(1.0, 1.0, flank)
			var radius: float = nozzle[1]
			kit.tube(&"metal", radius, 1.1, at, Vector3.LEFT, radius * 0.8, 18)
			kit.tube(&"dark", radius * 0.72, 0.06, at + Vector3(-0.56, 0.0, 0.0), Vector3.LEFT, -1.0, 18)
	for intake: Array in shape.intakes:
		for flank: float in ([-1.0, 1.0] if intake[0].z > 0.0 else [1.0]):
			var lean: Vector3 = intake[2]
			kit.box(&"dark", intake[1], intake[0] * Vector3(1.0, 1.0, flank), Vector3(lean.x, lean.y * flank, lean.z), 0.03)
	# Radom an der Spitze und Haube mit Rahmen
	var nose: float = shape.hull[0][0]
	var front: Array = shape.hull[1]
	kit.spine(&"shade", [shape.hull[0], [front[0], front[1], front[2] * 1.015, front[3] * 1.015, front[4] if front.size() > 4 else 2.0]], 0.0, 20)
	kit.tube(&"dark", 0.035, 0.8, Vector3(nose + 0.3, shape.hull[0][1], 0.0), Vector3.RIGHT, 0.015, 6)
	var canopy: Array = shape.canopy
	kit.ball(&"glass", Vector3(canopy[2], canopy[3], canopy[4]), Vector3(canopy[0], canopy[1], 0.0), 18)
	for share: float in ([0.25] if canopy[2] < 2.2 else [0.5, -0.15]):
		var bow := PackedVector3Array()
		var shrink := sqrt(1.0 - share * share)
		for i in 9:
			var turn := i / 8.0 * PI
			bow.append(Vector3(canopy[0] + canopy[2] * share, canopy[1] + sin(turn) * canopy[3] * shrink * 1.01, cos(turn) * canopy[4] * shrink * 1.01))
		kit.pipe(&"paint", 0.05, bow, 5)


static func _surfaces(kit: MeshKit, shape: Dictionary) -> void:
	for fin: Array in shape.fins:
		kit.wing(fin[0], fin[1], fin[2])
	for plane: Array in shape.planes:
		for flank: float in [-1.0, 1.0]:
			var corners := PackedVector3Array()
			for corner: Vector3 in plane[1]:
				corners.append(corner * Vector3(1.0, 1.0, flank))
			kit.wing(plane[0], corners, plane[2])


## Kennzeichen in der Farbe des Spielers, Fugen der Klappen, Lichter und Zusatztanks
static func _details(kit: MeshKit, shape: Dictionary) -> void:
	var main: Array = shape.planes[0]
	if shape.get("flanker", false) or shape.has("tanks"):
		main = shape.planes[1]
	var corners: Array = main[1]
	var lift: float = main[2] / 2.0 + 0.012
	for flank: float in [-1.0, 1.0]:
		var side := Vector3(1.0, 1.0, flank)
		var on := func(out: float, back: float) -> Vector3:
			var fore: Vector3 = corners[0].lerp(corners[1], out)
			var aft: Vector3 = corners[3].lerp(corners[2], out)
			return fore.lerp(aft, back) * side + Vector3.UP * lift
		for pair: Array in [[0.12, 0.62], [0.65, 0.93]]:
			kit.pipe(&"dark", 0.03, [on.call(pair[0], 0.8), on.call(pair[1], 0.8)], 4)
		kit.wing(&"team", [on.call(0.62, 0.3), on.call(0.8, 0.3), on.call(0.8, 0.62), on.call(0.62, 0.62)], 0.02)
		kit.ball(&"red" if flank < 0.0 else &"lamp", Vector3(0.16, 0.08, 0.08), corners[1].lerp(corners[2], 0.2) * side, 8)
		if shape.has("tips"):
			var at: Vector3 = shape.tips[0] * side
			kit.spine(&"light", [[at.x + shape.tips[1] / 2.0, at.y, 0.03, 0.03], [at.x + shape.tips[1] * 0.3, at.y, shape.tips[2], shape.tips[2]], [at.x - shape.tips[1] / 2.0, at.y, shape.tips[2], shape.tips[2]]], at.z, 10)
		if shape.has("tanks"):
			var at: Vector3 = shape.tanks[0] * side
			var long: float = shape.tanks[1] / 2.0
			var thick: float = shape.tanks[2]
			kit.spine(&"light", [[at.x + long, at.y, 0.03, 0.03], [at.x + long * 0.6, at.y, thick * 0.8, thick * 0.8], [at.x + long * 0.2, at.y, thick, thick], [at.x - long * 0.4, at.y, thick, thick], [at.x - long, at.y, 0.06, 0.06]], at.z, 14)
			kit.box(&"paint", Vector3(1.8, 0.7, 0.12), at + Vector3(0.0, thick + 0.25, 0.0), Vector3.ZERO, 0.03)
		for rack: Vector3 in shape.racks:
			if rack.z > 2.0 and rack.y < 0.0:
				kit.box(&"paint", Vector3(1.5, 0.42, 0.12), rack * side + Vector3.UP * 0.16, Vector3.ZERO, 0.03)
		# Farbband am Seitenleitwerk
		for fin: Array in shape.fins + shape.planes:
			var tail: Array = fin[1]
			if fin[0] == &"light" and tail[1].y - tail[0].y > 1.5:
				var low := 0.72
				var out: Vector3 = Vector3.BACK * flank * (float(fin[2]) / 2.0 + 0.012)
				for place: float in ([1.0, -1.0] if tail[0].z > 0.0 else [1.0]):
					var mirror := Vector3(1.0, 1.0, place)
					kit.wing(&"team", [tail[0].lerp(tail[1], low) * mirror + out, tail[0].lerp(tail[1], 0.9) * mirror + out,
						tail[3].lerp(tail[2], 0.9) * mirror + out, tail[3].lerp(tail[2], low) * mirror + out], 0.015)


static func _gear(kit: MeshKit, shape: Dictionary) -> void:
	var legs: Array[Vector3] = [Vector3(shape.gear[0], 0.0, 0.0)]
	for flank: float in [-1.0, 1.0]:
		legs.append(Vector3(shape.gear[1], 0.0, shape.gear[2] * flank))
	for leg in legs:
		var is_nose := leg.z == 0.0
		var radius := 0.34 if is_nose else 0.46
		var hub := leg + Vector3.DOWN * (STANCE - radius)
		kit.pipe(&"metal", 0.09, [leg + Vector3.DOWN * 0.3, hub], 8)
		kit.pipe(&"metal", 0.05, [leg + Vector3(0.7, -0.5, 0.0), hub + Vector3.UP * 0.6], 6)
		for side: float in ([-0.16, 0.16] if is_nose else [0.0]):
			kit.tube(&"rubber", radius, 0.24, hub + Vector3.BACK * side, Vector3.BACK, -1.0, 16)
			kit.tube(&"metal", radius * 0.5, 0.26, hub + Vector3.BACK * side, Vector3.BACK, -1.0, 12)
		kit.box(&"paint", Vector3(1.3, 0.6, 0.05), leg + Vector3(-0.1, -1.05, 0.34 if is_nose else signf(leg.z) * 0.34), Vector3.ZERO, 0.01)
		if is_nose:
			kit.ball(&"lamp", Vector3.ONE * 0.13, hub + Vector3(0.12, 0.85, 0.0), 8)


## Abgasstrahl des Nachbrenners für einen Radius von einem Meter, zeigt nach hinten.
static func flame() -> ArrayMesh:
	if not _flame:
		var kit := MeshKit.new()
		kit.mud_height = 0.0
		kit.spine(&"core", [[0.0, 0.0, 0.5, 0.5], [-1.4, 0.0, 0.42, 0.42], [-3.4, 0.0, 0.02, 0.02]], 0.0, 12)
		kit.spine(&"halo", [[0.0, 0.0, 0.82, 0.82], [-2.0, 0.0, 0.7, 0.7], [-6.0, 0.0, 0.02, 0.02]], 0.0, 12)
		_flame = kit.finish({&"core": _glow(Color(1.0, 0.82, 0.62) * 2.2), &"halo": _glow(Color(1.0, 0.42, 0.14) * 0.6)})
	return _flame


static func _glow(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.albedo_color = color
	return material
