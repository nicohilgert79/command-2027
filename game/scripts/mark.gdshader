// SPDX-License-Identifier: GPL-3.0-or-later
// Spuren am Boden: Ketten, Reifen, Brandflecken und Trichter. Sie folgen dem Relief. Belegung:
//   x: Längsachse    y: Entstehungszeit, Lebensdauer, Art    z: Querachse    Ursprung: Ort
// Art: 0 Kette, 1 Reifen, 2 Brandfleck, 3 Trichter
// Farbe: Rot Anteil der Spurbreite, Grün Weg in Metern (Bruchteil), Alpha Deckkraft
shader_type spatial;
render_mode blend_mix, depth_draw_never, shadows_disabled;

#include "res://scripts/terrain.gdshaderinc"

uniform float now;
global uniform vec4 mud_color;

varying vec2 world;
varying flat vec4 info;
varying flat float kind;
varying flat float fade;
varying flat vec3 along;
varying flat float length_m;

void vertex() {
	float born = MODEL_MATRIX[1].x;
	float life = MODEL_MATRIX[1].y;
	kind = MODEL_MATRIX[1].z;
	info = COLOR;
	float age = now - born;
	fade = life > 0.0 && age >= 0.0 ? 1.0 - smoothstep(0.6, 1.0, age / life) : 0.0;
	vec3 at = MODEL_MATRIX[3].xyz + MODEL_MATRIX[0].xyz * VERTEX.x + MODEL_MATRIX[2].xyz * VERTEX.z;
	world = at.xz;
	length_m = length(MODEL_MATRIX[0].xyz);
	along = MODEL_MATRIX[0].xyz / max(length_m, 0.001);
	at.y = surface(world) + 0.05;
	vec3 view = (VIEW_MATRIX * vec4(at, 1.0)).xyz * 0.9982;
	POSITION = fade > 0.0 ? PROJECTION_MATRIX * vec4(view, 1.0) : vec4(3.0, 3.0, 3.0, 1.0);
	NORMAL = vec3(0.0, 1.0, 0.0);
}

void fragment() {
	vec4 grain = texture(noise_map, world / 5.3);
	vec4 fine = texture(noise_map, world / 1.7 + 0.3);
	vec3 normal = relief(world);
	vec3 soil = mud_color.rgb * (0.4 + 0.35 * grain.b);
	float cover = 0.0;
	vec3 side = vec3(-along.z, 0.0, along.x);
	float shine = 0.95;
	if (kind < 1.5) {
		// Zwei Streifen links und rechts, dazwischen bleibt der Boden, wie er war.
		float across = min(UV.y, 1.0 - UV.y) / max(info.r, 0.01);
		float inside = smoothstep(0.0, 0.12, across) * smoothstep(1.0, 0.88, across);
		float run = (UV.x + 0.02) * length_m + info.g * 10.0;
		float bars;
		if (kind < 0.5) {
			bars = smoothstep(0.35, 0.5, abs(fract(run / 0.17) - 0.5) * 2.0);
			bars *= 1.0 - 0.6 * smoothstep(0.12, 0.05, abs(across - 0.5));
		} else {
			float slant = run / 0.22 + abs(across - 0.5) * 1.6;
			bars = smoothstep(0.3, 0.6, abs(fract(slant) - 0.5) * 2.0) * smoothstep(0.05, 0.12, abs(across - 0.5));
		}
		cover = inside * (0.5 + 0.4 * bars) * smoothstep(0.12, 0.5, grain.r + 0.12);
		soil *= mix(0.78, 1.12, bars);
		normal = normalize(normal + side * (smoothstep(0.75, 1.0, across) - smoothstep(0.25, 0.0, across)) * 0.35 * inside
			+ along * (bars - 0.5) * 0.25 * inside);
		cover *= smoothstep(0.0, 0.06, UV.x) * smoothstep(1.0, 0.94, UV.x);
	} else {
		vec2 out_from = UV * 2.0 - 1.0;
		// Bei großen Trichtern ist auch der Rand gröber gezackt, sonst wiederholt sich das Muster.
		float wide = max(length_m / 8.0, 1.0);
		grain = texture(noise_map, world / (5.3 * wide));
		fine = mix(fine, texture(noise_map, world / (2.3 * wide) + 0.3), clamp(wide - 1.0, 0.0, 0.75));
		float away = length(out_from) + (grain.r - 0.5) * 0.7 + (fine.g - 0.5) * 0.35;
		if (kind < 2.5) {
			cover = smoothstep(0.95, 0.15, away);
			soil = mix(vec3(0.02, 0.018, 0.016), soil * 0.6, smoothstep(0.2, 0.9, away));
		} else {
			// Mulde mit aufgeworfenem Rand, außen herausgeschleuderte Erde
			float bowl = smoothstep(0.62, 0.2, away);
			float rim = smoothstep(0.3, 0.55, away) * smoothstep(0.85, 0.6, away);
			cover = max(smoothstep(0.7, 0.5, away), smoothstep(1.0, 0.55, away) * smoothstep(0.35, 0.65, fine.r + 0.1) * 0.9);
			soil = mix(soil * 1.15, vec3(0.045, 0.038, 0.03) * (0.6 + fine.b), bowl * 0.85);
			vec2 way = out_from / max(length(out_from), 0.001);
			normal = normalize(normal + vec3(-way.x, 0.0, -way.y) * bowl * smoothstep(0.0, 0.35, length(out_from)) * 1.3
				+ vec3(way.x, 0.0, way.y) * rim * 0.7);
		}
	}
	NORMAL = normalize((VIEW_MATRIX * vec4(normal, 0.0)).xyz);
	ALBEDO = soil;
	ALPHA = clamp(cover * info.a * fade, 0.0, 1.0);
	ROUGHNESS = shine;
	SPECULAR = 0.2;
}
