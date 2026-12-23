// SPDX-License-Identifier: GPL-3.0-or-later
// Fluss: Tiefe aus der Karte, Schaum am Ufer, leichte Wellen in den Normalen.
shader_type spatial;

uniform vec2 map_size;
uniform sampler2D mask : filter_linear, repeat_disable;
uniform vec3 deep : source_color = vec3(0.05, 0.16, 0.19);
uniform vec3 shallow : source_color = vec3(0.19, 0.34, 0.33);

varying vec2 world;

float wave(vec2 p, vec2 direction, float speed) {
	return sin(dot(p, direction) + TIME * speed);
}

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	float water = texture(mask, world / map_size).r;
	if (water < 0.3) {
		discard;
	}
	float depth = smoothstep(0.45, 1.0, water);
	vec2 slope = vec2(
		wave(world, vec2(0.9, 0.7), 1.3) + wave(world, vec2(-1.7, 1.1), 1.9) * 0.6,
		wave(world, vec2(0.5, 1.3), 1.5) + wave(world, vec2(1.9, -0.6), 2.2) * 0.6
	);
	NORMAL = normalize((VIEW_MATRIX * vec4(slope.x * 0.045, 1.0, slope.y * 0.045, 0.0)).xyz);
	ALBEDO = mix(shallow, deep, depth);
	ROUGHNESS = 0.12;
	SPECULAR = 0.5;
	ALPHA = mix(0.7, 0.93, depth);
}
