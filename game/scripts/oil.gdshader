// SPDX-License-Identifier: GPL-3.0-or-later
// Ölfleck auf dem Gelände: getränkter Boden, darin glänzende Lachen.
shader_type spatial;
render_mode depth_draw_never;

#include "res://scripts/terrain.gdshaderinc"

varying vec2 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	VERTEX.y = surface(world) + 0.05 - MODEL_MATRIX[3].y;
}

void fragment() {
	float coarse = texture(noise_map, world / 31.0 + 0.15).r;
	float fine = texture(noise_map, world / 9.0 + 0.6).g;
	float rough = (coarse - 0.5) * 1.1 + (fine - 0.5) * 0.45;
	float far = length(UV - 0.5) * 2.0 + rough;
	float puddle = smoothstep(0.5, 0.42, far) * smoothstep(0.4, 0.5, fine) + smoothstep(0.3, 0.2, far);
	puddle = clamp(puddle, 0.0, 1.0);
	ALBEDO = mix(vec3(0.045, 0.034, 0.024), vec3(0.006, 0.006, 0.007), puddle);
	ROUGHNESS = mix(0.8, 0.08, puddle);
	SPECULAR = mix(0.3, 0.7, puddle);
	vec3 up = mix(relief(world), vec3(0.0, 1.0, 0.0), puddle * 0.8);
	NORMAL = normalize((VIEW_MATRIX * vec4(up, 0.0)).xyz);
	ALPHA = smoothstep(0.98, 0.5, far) * 0.94;
}
