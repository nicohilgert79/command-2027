// SPDX-License-Identifier: GPL-3.0-or-later
// Einfarbige Teile an Gebäuden: Glas, Lampen, Markierungen und die Farbe des Spielers. Sie teilen die
// Schäden mit den Mauern. Scheiben gehen mit zunehmendem Schaden zu Bruch.
shader_type spatial;
render_mode cull_disabled;

uniform vec3 color : source_color = vec3(1.0);
uniform float roughness = 0.9;
uniform float metallic = 0.0;
// Leuchtet in der eigenen Farbe.
uniform float glow = 0.0;
uniform bool glass = false;

varying vec3 place;

#include "res://scripts/damage.gdshaderinc"

void vertex() {
	place = VERTEX;
}

void fragment() {
	float rim = rim_of(place, 0.5);
	if (rim < 0.0) {
		discard;
	}
	float burnt = clamp(soot * 1.1 + smoothstep(1.2, 0.0, rim), 0.0, 1.0) * 0.9;
	float broken = 0.0;
	if (glass && soot > 0.0) {
		// Erst splittern einzelne Scheiben, zuletzt fast alle.
		broken = step(chance(floor(place / vec3(1.3, 1.6, 1.3) + 0.01)), soot * 1.6);
	}
	ALBEDO = mix(mix(color, vec3(0.02), burnt), vec3(0.004), broken);
	ROUGHNESS = mix(roughness, 1.0, max(burnt, broken));
	METALLIC = metallic * (1.0 - max(burnt, broken));
	SPECULAR = mix(0.5, 0.05, broken);
	EMISSION = color * glow * (1.0 - burnt);
}
