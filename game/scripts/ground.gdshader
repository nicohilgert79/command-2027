// SPDX-License-Identifier: GPL-3.0-or-later
// Gelände: Wiese mit trockenen Stellen, Ufer am Wasser, Geröll um Felsen.
shader_type spatial;

uniform vec2 map_size;
uniform sampler2D mask : filter_linear, repeat_disable;

uniform vec3 grass : source_color = vec3(0.31, 0.36, 0.19);
uniform vec3 meadow : source_color = vec3(0.42, 0.43, 0.24);
uniform vec3 soil : source_color = vec3(0.45, 0.37, 0.26);
uniform vec3 bank : source_color = vec3(0.55, 0.48, 0.35);
uniform vec3 rubble : source_color = vec3(0.41, 0.39, 0.36);

varying vec2 world;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

float layers(vec2 p) {
	return noise(p) * 0.55 + noise(p * 2.7 + 11.0) * 0.3 + noise(p * 6.1 + 5.0) * 0.15;
}

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	float water = textureLod(mask, world / map_size, 0.0).r;
	VERTEX.y -= smoothstep(0.35, 0.95, water) * 1.8;
}

void fragment() {
	vec2 area = texture(mask, world / map_size).rg;
	float wide = layers(world * 0.035);
	float fine = layers(world * 0.6);

	vec3 color = mix(grass, meadow, smoothstep(0.35, 0.65, wide + (fine - 0.5) * 0.35));
	color = mix(color, soil, smoothstep(0.62, 0.74, layers(world * 0.055 + 40.0) + (fine - 0.5) * 0.2));
	color = mix(color, bank, smoothstep(0.08, 0.4, area.r + (fine - 0.5) * 0.25));
	color = mix(color, rubble, smoothstep(0.15, 0.6, area.g + (fine - 0.5) * 0.4));
	color *= 0.86 + 0.28 * fine;

	ALBEDO = color;
	ROUGHNESS = 0.96;
	SPECULAR = 0.15;
}
