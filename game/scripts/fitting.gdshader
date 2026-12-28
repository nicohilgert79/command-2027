// SPDX-License-Identifier: GPL-3.0-or-later
// Einfarbige Teile an Gebäuden: Glas, Lampen, Markierungen, Fahnen und die Farbe des Spielers. Sie
// teilen die Schäden mit den Mauern. Scheiben gehen mit zunehmendem Schaden zu Bruch.
shader_type spatial;
render_mode cull_disabled;

uniform vec3 color : source_color = vec3(1.0);
uniform float roughness = 0.9;
uniform float metallic = 0.0;
// Leuchtet in der eigenen Farbe.
uniform float glow = 0.0;
uniform bool glass = false;
// Leuchtet nur, solange das Gebäude Strom hat, mit `blink` im Takt.
uniform float lamp = 0.0;
uniform bool blink = false;
// Bild auf einer Fahne
uniform sampler2D picture : source_color, hint_default_white, filter_linear_mipmap_anisotropic;

varying vec3 place;
varying float upward;
varying float solid;

#include "res://scripts/damage.gdshaderinc"
// Hat das Gebäude Strom? Dann brennt in einigen Räumen Licht.
instance uniform float powered : instance_index(10) = 0.0;

void vertex() {
	place = VERTEX;
	upward = NORMAL.y;
	solid = COLOR.b;
	// Fahnen flattern: `UV2.x` wächst vom Mast bis zum losen Ende von 0 auf 1.
	float loose = UV2.x;
	if (loose > 0.0) {
		float beat = TIME * 5.5 - loose * 7.5 + dot(NODE_POSITION_WORLD.xz, vec2(1.7, 2.3));
		float swing = 0.13 + 0.05 * sin(TIME * 0.9 + NODE_POSITION_WORLD.x);
		VERTEX.z += sin(beat) * swing * VERTEX.x * 0.55;
		VERTEX.y -= loose * loose * (0.16 + 0.1 * sin(TIME * 0.7)) * VERTEX.x * 0.5;
		NORMAL = normalize(vec3(cos(beat) * swing * 4.0, 0.0, 1.0));
	}
}

void fragment() {
	float rim = rim_of(place, 0.5, solid);
	if (rim < 0.0) {
		discard;
	}
	float burnt = clamp(soot * 1.1 + smoothstep(1.2, 0.0, rim), 0.0, 1.0) * 0.9;
	float broken = 0.0;
	if (glass && soot > 0.0) {
		// Erst splittern einzelne Scheiben, zuletzt fast alle.
		broken = step(chance(floor(place / vec3(1.3, 1.6, 1.3) + 0.01)), soot * 1.6);
	}
	ALBEDO = mix(mix(color * texture(picture, UV).rgb, vec3(0.02), burnt), vec3(0.004), broken);
	ROUGHNESS = mix(roughness, 1.0, max(burnt, broken));
	METALLIC = metallic * (1.0 - max(burnt, broken));
	SPECULAR = mix(0.5, 0.05, broken);
	float on = powered * (1.0 - max(burnt, broken));
	EMISSION = color * (glow * (1.0 - burnt) + lamp * on * (blink ? step(0.55, fract(TIME * 0.65 + place.x * 0.31)) : 1.0));
	if (glass && on > 0.0) {
		// Von oben gesehen hängt die Lampe unter der Decke, nach unten hin wird es dunkler.
		vec3 cell = (place + 0.37) / vec3(2.7, 3.1, 2.7);
		float bright = smoothstep(0.5, 0.95, chance(floor(cell) + 3.0));
		float ceiling = mix(0.25, 1.0, smoothstep(0.1, 0.9, fract(cell.y)));
		EMISSION += vec3(1.0, 0.56, 0.2) * on * 0.42 * bright * ceiling * (1.0 - smoothstep(0.2, 0.6, abs(upward)));
	}
}
