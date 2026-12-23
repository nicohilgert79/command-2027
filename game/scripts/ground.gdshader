// SPDX-License-Identifier: GPL-3.0-or-later
// Gelände aus fotografierten Oberflächen. An den Übergängen setzt sich die jeweils höhere Stelle
// durch, so ragen Steine aus dem Gras statt durchzuscheinen.
shader_type spatial;

#include "res://scripts/terrain.gdshaderinc"

// Grundfläche, Abwechslung, kahle Stellen, Geröll, Waldboden: Farbe und Höhe, Normale und Rauheit
uniform sampler2D color_0 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D color_1 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D color_2 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D color_3 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D color_4 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_0 : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_1 : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_2 : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_3 : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_4 : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 tint_0 : source_color = vec3(1.0);
uniform vec3 tint_1 : source_color = vec3(1.0);
uniform vec3 tint_2 : source_color = vec3(1.0);
uniform vec3 tint_3 : source_color = vec3(1.0);
uniform vec3 tint_4 : source_color = vec3(1.0);

varying vec2 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	VERTEX.y += height(world);
}

mat2 turned(float angle) {
	return mat2(vec2(cos(angle), sin(angle)), vec2(-sin(angle), cos(angle)));
}

// Zwei gedrehte Lagen, zwischen denen Rauschen wechselt. Sonst sähe man das Muster der Kacheln.
void layer(
	sampler2D color_map, sampler2D normal_map, vec3 tint, float size, float swap,
	out vec4 color, out vec4 detail
) {
	mat2 turn = turned(2.1);
	vec2 a = world / size;
	vec2 b = turn * world / (size * 1.37) + 0.37;
	color = mix(texture(color_map, a), texture(color_map, b), swap);
	color.rgb *= tint;
	vec4 na = texture(normal_map, a);
	vec4 nb = texture(normal_map, b);
	na.xy = na.xy * 2.0 - 1.0;
	nb.xy = (nb.xy * 2.0 - 1.0) * turn;
	detail = mix(na, nb, swap);
}

void cover(inout vec4 color, inout vec4 detail, vec4 next, vec4 next_detail, float share) {
	float relief_here = (next.a - color.a) * 0.55 + (share * 2.0 - 1.0);
	float blend = smoothstep(-0.45, 0.45, relief_here) * smoothstep(0.0, 0.12, share);
	blend = mix(blend, 1.0, smoothstep(0.88, 1.0, share));
	color = mix(color, next, blend);
	detail = mix(detail, next_detail, blend);
}

void fragment() {
	vec3 slope = relief(world);
	vec4 shares = layers(world, 1.0 - slope.y);
	float swap = smoothstep(0.4, 0.6, texture(noise_map, world / 47.0 + 0.1).g);

	vec4 color;
	vec4 detail;
	vec4 next;
	vec4 next_detail;
	layer(color_0, normal_0, tint_0, 4.5, swap, color, detail);
	layer(color_1, normal_1, tint_1, 6.5, swap, next, next_detail);
	cover(color, detail, next, next_detail, shares.x);
	layer(color_2, normal_2, tint_2, 5.5, swap, next, next_detail);
	cover(color, detail, next, next_detail, shares.y);
	layer(color_4, normal_4, tint_4, 4.5, swap, next, next_detail);
	cover(color, detail, next, next_detail, shares.w);
	layer(color_3, normal_3, tint_3, 4.5, swap, next, next_detail);
	cover(color, detail, next, next_detail, shares.z);

	color.rgb *= variation(world);
	float wet = smoothstep(0.12, 0.42, texture(mask, world / map_size).r);
	color.rgb *= 1.0 - 0.45 * wet;

	vec3 normal = normalize(slope + vec3(detail.x, 0.0, -detail.y) * 0.85);
	NORMAL = normalize((VIEW_MATRIX * vec4(normal, 0.0)).xyz);
	ALBEDO = color.rgb;
	ROUGHNESS = mix(clamp(detail.z, 0.6, 1.0), 0.35, wet * 0.8);
	SPECULAR = 0.25;
	AO = detail.a;
	AO_LIGHT_AFFECT = 0.4;
}
