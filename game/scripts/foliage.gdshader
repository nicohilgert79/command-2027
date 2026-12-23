// SPDX-License-Identifier: GPL-3.0-or-later
// Laub und Nadeln: Wind, durchscheinendes Licht, etwas andere Farbe je Baum, auf Wunsch Schnee.
// Eckenfarbe: Rot, wie stark sich die Stelle bewegt, Grün, wie viel Licht sie abbekommt.
shader_type spatial;
render_mode cull_disabled;

uniform sampler2D leaves : source_color, filter_linear_mipmap, repeat_disable;
uniform vec3 tint : source_color = vec3(1.0);
uniform vec3 other_tint : source_color = vec3(1.0);
uniform float snow = 0.0;

varying vec3 tone;
varying float upward;

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	float chance = fract(sin(dot(root.xz, vec2(12.9898, 78.233))) * 43758.5453);
	tone = mix(tint, other_tint, chance) * mix(0.6, 1.25, COLOR.g);
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float beat = TIME * 1.3 + chance * 20.0;
	world.xz += vec2(0.9, 0.5) * (sin(beat) * 0.09 + sin(beat * 2.7 + VERTEX.y) * 0.035) * COLOR.r;
	world.y += sin(beat * 3.1 + VERTEX.x * 2.0) * 0.03 * COLOR.r;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(world, 1.0)).xyz;
	upward = normalize(MODEL_NORMAL_MATRIX * NORMAL).y;
}

void fragment() {
	vec4 leaf = texture(leaves, UV);
	ALPHA = leaf.a;
	ALPHA_SCISSOR_THRESHOLD = 0.52;
	float light = dot(leaf.rgb, vec3(0.3, 0.55, 0.15));
	float white = snow * smoothstep(0.1, 0.55, upward + light * 0.9 - 0.15);
	ALBEDO = mix(leaf.rgb * tone, vec3(0.82, 0.86, 0.92), white);
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	BACKLIGHT = leaf.rgb * tone * 0.7 * (1.0 - white);
	ROUGHNESS = 0.8;
	SPECULAR = 0.2;
}
