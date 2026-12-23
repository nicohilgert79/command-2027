// SPDX-License-Identifier: GPL-3.0-or-later
// Was Boden, Gras und Spuren gemeinsam über das Gelände wissen müssen. Battlefield setzt die Werte.

uniform vec2 map_size;
uniform float margin;
uniform float height_step;
uniform sampler2D heights : filter_linear, repeat_disable;
// Rot Wasser, Grün Fels, Blau Hügel, Alpha Wald
uniform sampler2D mask : filter_linear, repeat_disable;
// Rot: hier steht ein Gebäude, Grün: niedergefahren
uniform sampler2D built : filter_linear, repeat_disable;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;

float height(vec2 at) {
	return textureLod(heights, ((at + margin) / height_step + 0.5) / vec2(textureSize(heights, 0)), 0.0).r;
}

vec3 relief(vec2 at) {
	return normalize(vec3(
		height(at - vec2(height_step, 0.0)) - height(at + vec2(height_step, 0.0)),
		height_step * 2.0,
		height(at - vec2(0.0, height_step)) - height(at + vec2(0.0, height_step))
	));
}

// Anteile von Abwechslung, kahlen Stellen, Geröll und Waldboden, jeweils 0 bis 1
vec4 layers(vec2 at, float steep) {
	vec4 area = textureLod(mask, at / map_size, 0.0);
	vec4 wide = textureLod(noise_map, at / 310.0, 0.0);
	vec4 middle = textureLod(noise_map, at / 83.0 + 0.4, 0.0);
	vec4 fine = textureLod(noise_map, at / 17.0 + 0.7, 0.0);
	float dry = smoothstep(0.34, 0.68, wide.r * 0.5 + middle.r * 0.3 + fine.r * 0.2);
	float bare = smoothstep(0.55, 0.73, middle.b * 0.5 + fine.g * 0.3 + wide.g * 0.2) * 0.9
		+ smoothstep(0.02, 0.09, steep) * 0.7;
	float stones = smoothstep(0.03, 0.4, area.r + (fine.b - 0.5) * 0.3) * 1.4
		+ smoothstep(0.08, 0.6, area.g + (fine.r - 0.5) * 0.6) * 1.3;
	float forest = smoothstep(0.15, 0.7, area.a + (fine.g - 0.5) * 0.6) * 1.3;
	return clamp(vec4(dry, bare, stones, forest), 0.0, 1.0);
}

// Großflächige Schwankungen von Helligkeit und Farbton
vec3 variation(vec2 at) {
	vec4 wide = texture(noise_map, at / 270.0 + 0.2);
	float large = wide.b * 0.6 + texture(noise_map, at / 71.0).a * 0.4;
	return mix(0.76, 1.2, large) * mix(vec3(1.05, 1.0, 0.9), vec3(0.94, 1.0, 1.04), wide.a);
}
