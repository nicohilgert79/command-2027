// SPDX-License-Identifier: GPL-3.0-or-later
// Grasbüschel. Sie stehen nur, wo der Boden bewachsen ist, und nehmen dessen Farbe an.
shader_type spatial;
render_mode cull_disabled, specular_disabled;

#include "res://scripts/terrain.gdshaderinc"

uniform sampler2D blades : source_color, filter_linear_mipmap, repeat_disable;
uniform vec3 fresh : source_color = vec3(0.3, 0.36, 0.14);
uniform vec3 withered : source_color = vec3(0.52, 0.47, 0.25);

varying vec3 tone;
varying vec3 up;

void vertex() {
	vec2 at = MODEL_MATRIX[3].xz;
	up = relief(at);
	vec4 shares = layers(at, 1.0 - up.y);
	float size = 1.0 - smoothstep(0.25, 0.6, max(shares.y, max(shares.z, shares.w * 0.7)));
	vec4 worn = textureLod(built, at / map_size, 0.0);
	size *= (1.0 - smoothstep(0.02, 0.3, worn.r)) * (1.0 - 0.9 * worn.g);
	vec2 way = paving(at);
	vec3 crop = field(at);
	size *= mix(mix(1.0, 0.62, shares.x), 1.25, crop.y);
	size *= (1.0 - max(way.x, way.y * 0.85)) * (1.0 - crop.x);
	VERTEX *= size;
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float gust = textureLod(noise_map, at / 60.0 + TIME * vec2(0.035, 0.02), 0.0).r - 0.45;
	float sway = (gust * 0.9 + sin(TIME * 2.3 + at.x * 1.7 + at.y) * 0.06) * (1.0 - UV.y) * size;
	world.xz += vec2(0.55, 0.3) * sway;
	world.y += height(at) - 0.04;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(world, 1.0)).xyz;
	tone = mix(fresh, withered, max(shares.x * 0.85, crop.y) + 0.1 * INSTANCE_CUSTOM.x)
		* variation(at) * mix(0.9, 1.25, 1.0 - UV.y);
}

void fragment() {
	vec4 blade = texture(blades, UV);
	ALPHA = blade.a;
	ALPHA_SCISSOR_THRESHOLD = 0.35;
	float light = dot(blade.rgb, vec3(0.3, 0.55, 0.15));
	ALBEDO = tone * mix(0.75, 1.5, smoothstep(0.02, 0.3, light));
	// Beleuchtet wie der Boden darunter, sonst flimmern die Büschel.
	NORMAL = normalize((VIEW_MATRIX * vec4(up, 0.0)).xyz);
	ROUGHNESS = 1.0;
}
