// SPDX-License-Identifier: GPL-3.0-or-later
// Fluss: Tiefe aus der Karte, treibende Wellen aus mehreren Lagen Rauschen, Schaum am Ufer.
shader_type spatial;
render_mode depth_draw_opaque;

uniform vec2 map_size;
uniform sampler2D mask : filter_linear, repeat_disable;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
uniform vec3 deep : source_color = vec3(0.03, 0.08, 0.08);
uniform vec3 shallow : source_color = vec3(0.13, 0.2, 0.16);
// 0: fließendes Wasser, 1: zugefroren
uniform float frozen = 0.0;

varying vec2 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

float waves(vec2 at) {
	vec2 flow = vec2(0.15, 1.0) * TIME * (1.0 - frozen);
	return texture(noise_map, at / 17.0 + flow * 0.021).r * 0.55
		+ texture(noise_map, at / 7.3 - flow.yx * vec2(0.03, -0.05)).g * 0.3
		+ texture(noise_map, at / 2.9 + flow * 0.09).b * 0.15;
}

void fragment() {
	float water = texture(mask, world / map_size).r;
	if (water < 0.28) {
		discard;
	}
	float depth = smoothstep(0.42, 0.95, water);
	const float REACH = 0.25;
	float here = waves(world);
	vec2 slope = vec2(waves(world + vec2(REACH, 0.0)) - here, waves(world + vec2(0.0, REACH)) - here) / REACH;
	vec3 normal = normalize(vec3(-slope.x * 0.55, 1.0, -slope.y * 0.55));
	NORMAL = normalize((VIEW_MATRIX * vec4(normal, 0.0)).xyz);

	float edge = 1.0 - smoothstep(0.3, 0.5, water);
	float bubbles = texture(noise_map, world / 3.1 + vec2(0.0, TIME * 0.05)).b;
	float foam = smoothstep(0.5, 0.75, bubbles + edge * 0.3 - 0.12) * edge * 0.45 * (1.0 - frozen);
	vec3 color = mix(shallow, deep, depth);
	vec3 ice = mix(vec3(0.62, 0.72, 0.78), vec3(0.85, 0.9, 0.93), smoothstep(0.4, 0.7, here));
	color = mix(color, ice, frozen);
	ALBEDO = mix(color, vec3(0.8, 0.83, 0.82), foam * 0.7);
	ROUGHNESS = mix(mix(0.06, 0.28, frozen), 0.7, foam);
	SPECULAR = 0.55;
	METALLIC = 0.0;
	ALPHA = mix(mix(0.62, 0.97, depth), 1.0, frozen);
}
