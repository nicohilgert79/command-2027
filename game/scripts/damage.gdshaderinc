// SPDX-License-Identifier: GPL-3.0-or-later
// Schäden eines Gebäudes, die `StructureView` je Kopie einstellt. Alle Orte zählen im Modell.

// Ruß von 0 bis 1
instance uniform float soot : instance_index(0) = 0.0;
// Was höher liegt, ist eingestürzt.
instance uniform float cut : instance_index(1) = 1000.0;
// Löcher: Mitte und Radius, 0 ist keins.
instance uniform vec4 hole_0 : instance_index(2) = vec4(0.0);
instance uniform vec4 hole_1 : instance_index(3) = vec4(0.0);
instance uniform vec4 hole_2 : instance_index(4) = vec4(0.0);
instance uniform vec4 hole_3 : instance_index(5) = vec4(0.0);
instance uniform vec4 hole_4 : instance_index(6) = vec4(0.0);
instance uniform vec4 hole_5 : instance_index(7) = vec4(0.0);
instance uniform vec4 hole_6 : instance_index(8) = vec4(0.0);
instance uniform vec4 hole_7 : instance_index(9) = vec4(0.0);

float beyond(vec3 at, vec4 hole) {
	return hole.w > 0.0 ? distance(at, hole.xyz) - hole.w : 1000.0;
}

// Zufallszahl je Stein
float chance(vec3 stone) {
	return fract(sin(dot(stone, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

// Abstand zum nächsten Bruch in Metern, negativ im Loch. `noise` macht den Rand unruhig. Was `firm`
// ist, etwa ein Mast, wird nur schwarz, sonst schwebte sein oberer Teil in der Luft.
float rim_of(vec3 at, float noise, float firm) {
	float away = min(min(min(beyond(at, hole_0), beyond(at, hole_1)), min(beyond(at, hole_2), beyond(at, hole_3))),
		min(min(beyond(at, hole_4), beyond(at, hole_5)), min(beyond(at, hole_6), beyond(at, hole_7))));
	// Reste der Mauern stehen verschieden hoch.
	float jagged = cut + 1.9 * sin(at.x * 0.83 + 1.3) * sin(at.z * 0.71) + 1.1 * sin(at.x * 2.1 - at.z * 1.7);
	float under = jagged - at.y;
	if (min(away, under) > 3.0) {
		return min(away, under);
	}
	// Mauern brechen entlang der Steine.
	vec3 stone = floor(at / vec3(0.55, 0.3, 0.55) + 0.001);
	float rough = (chance(stone) - 0.5) * 0.45 + (noise - 0.5) * 1.1;
	return min(firm > 0.5 ? max(away + rough, 0.3) : away + rough, under + rough);
}
