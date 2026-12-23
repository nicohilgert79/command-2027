// SPDX-License-Identifier: GPL-3.0-or-later
// Funken als leuchtende Striche in Flugrichtung. Belegung wie in shard.gdshader, `size` ist die Dicke.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, skip_vertex_transform;

uniform float now;
const float GRAVITY = 9.0;

varying vec3 tone;
varying flat float fade;

void vertex() {
	float life = MODEL_MATRIX[1].y;
	float age = now - MODEL_MATRIX[1].z;
	tone = COLOR.rgb;
	fade = life > 0.0 ? 1.0 - age / life : 0.0;
	if (life <= 0.0 || age < 0.0 || age > life) {
		POSITION = vec4(3.0, 3.0, 3.0, 1.0);
	} else {
		vec3 speed = MODEL_MATRIX[0].xyz * exp(-age * 1.8);
		vec3 at = MODEL_MATRIX[3].xyz + MODEL_MATRIX[0].xyz * (1.0 - exp(-1.8 * age)) / 1.8;
		at.y = max(at.y - 0.5 * GRAVITY * age * age, MODEL_MATRIX[2].x + 0.05);
		vec3 middle = (VIEW_MATRIX * vec4(at, 1.0)).xyz;
		vec3 along = (VIEW_MATRIX * vec4(speed - vec3(0.0, GRAVITY * age, 0.0), 0.0)).xyz;
		vec3 aside = normalize(cross(along, middle) + vec3(0.0001));
		float size = MODEL_MATRIX[1].x;
		VERTEX = middle + aside * (UV.x - 0.5) * size + along * (UV.y - 0.5) * 0.05;
		POSITION = PROJECTION_MATRIX * vec4(VERTEX, 1.0);
	}
}

void fragment() {
	float edge = (1.0 - abs(UV.x * 2.0 - 1.0)) * (1.0 - abs(UV.y * 2.0 - 1.0));
	ALBEDO = tone * edge * fade * 7.0;
}
