// SPDX-License-Identifier: GPL-3.0-or-later
// Gelände aus fotografierten Oberflächen. An den Übergängen setzt sich die jeweils höhere Stelle
// durch, so ragen Steine aus dem Gras statt durchzuscheinen.
shader_type spatial;

#include "res://scripts/terrain.gdshaderinc"

// Schichten wie in Landscapes.LOOKS: Farbe und Höhe, Normale und Rauheit
uniform sampler2DArray colors : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray normals : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 tints[7] : source_color;
uniform float sizes[7];
// So nass ist weicher Boden.
uniform float wetness = 0.0;
// Ab dieser Höhe in Metern liegt Schnee, nur nicht auf steilem Fels.
uniform float snow_line = 1000.0;

varying vec2 world;
varying float level;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	level = height(world);
	VERTEX.y += level;
}

const mat2 TURN = mat2(vec2(-0.5048, 0.8632), vec2(-0.8632, -0.5048));

// Zwei gedrehte Lagen, zwischen denen Rauschen wechselt. Sonst sähe man das Muster der Kacheln.
void layer(int index, vec2 dx, vec2 dy, float swap, out vec4 color, out vec4 detail) {
	float size = sizes[index];
	vec3 a = vec3(world / size, float(index));
	vec3 b = vec3(TURN * world / (size * 1.37) + 0.37, float(index));
	vec2 bx = TURN * dx / (size * 1.37);
	vec2 by = TURN * dy / (size * 1.37);
	color = mix(textureGrad(colors, a, dx / size, dy / size), textureGrad(colors, b, bx, by), swap);
	color.rgb *= tints[index];
	vec4 na = textureGrad(normals, a, dx / size, dy / size);
	vec4 nb = textureGrad(normals, b, bx, by);
	na.xy = na.xy * 2.0 - 1.0;
	nb.xy = (nb.xy * 2.0 - 1.0) * TURN;
	detail = mix(na, nb, swap);
}

void cover(int index, vec2 dx, vec2 dy, float swap, float share, inout vec4 color, inout vec4 detail) {
	if (share < 0.004) {
		return;
	}
	vec4 next;
	vec4 next_detail;
	layer(index, dx, dy, swap, next, next_detail);
	float relief_here = (next.a - color.a) * 0.55 + (share * 2.0 - 1.0);
	float blend = smoothstep(-0.45, 0.45, relief_here) * smoothstep(0.0, 0.12, share);
	blend = mix(blend, 1.0, smoothstep(0.88, 1.0, share));
	color = mix(color, next, blend);
	detail = mix(detail, next_detail, blend);
}

void fragment() {
	vec2 dx = dFdx(world);
	vec2 dy = dFdy(world);
	vec3 slope = relief(world);
	vec4 shares = layers(world, 1.0 - slope.y);
	vec2 way = paving(world);
	vec3 crop = field(world);
	float swap = smoothstep(0.4, 0.6, texture(noise_map, world / 47.0 + 0.1).g);

	vec4 color;
	vec4 detail;
	layer(0, dx, dy, swap, color, detail);
	cover(1, dx, dy, swap, shares.x * (1.0 - crop.x), color, detail);
	cover(2, dx, dy, swap, max(shares.y, crop.x), color, detail);
	// Ackerfurchen und reifes Getreide
	color.rgb *= 1.0 - crop.x * 0.5 * crop.z;
	color.rgb = mix(color.rgb, color.rgb * vec3(1.35, 1.1, 0.62), crop.y);
	cover(4, dx, dy, swap, shares.w, color, detail);
	cover(6, dx, dy, swap, way.y, color, detail);
	cover(3, dx, dy, swap, shares.z, color, detail);
	// Straßen sind am Rand verschmutzt und in den Fahrspuren heller.
	float middle = textureLod(paths, world / map_size, 0.0).r;
	float grit = texture(noise_map, world / 6.0).r;
	cover(5, dx, dy, swap, way.x * smoothstep(0.44, 0.62, middle + (grit - 0.5) * 0.25), color, detail);
	color.rgb *= 1.0 + way.x * (0.16 * smoothstep(0.1, 0.0, abs(middle - 0.76)) - 0.12 * smoothstep(0.45, 0.7, grit));

	color.rgb *= variation(world);
	float snow = smoothstep(-7.0, 7.0, level - snow_line + (texture(noise_map, world / 61.0).r - 0.5) * 34.0)
		* smoothstep(0.42, 0.24, 1.0 - slope.y + (grit - 0.5) * 0.12);
	color.rgb = mix(color.rgb, vec3(0.78, 0.83, 0.9), snow);
	float puddle = way.y * wetness * smoothstep(0.35, 0.62, texture(noise_map, world / 11.0).b);
	float wet = max(smoothstep(0.12, 0.42, texture(mask, world / map_size).r), puddle);
	color.rgb *= 1.0 - 0.45 * wet;

	vec3 normal = normalize(slope + vec3(detail.x, 0.0, -detail.y) * 0.85 * (1.0 - 0.7 * puddle));
	NORMAL = normalize((VIEW_MATRIX * vec4(normal, 0.0)).xyz);
	ALBEDO = color.rgb;
	ROUGHNESS = mix(clamp(detail.z, 0.6, 1.0), mix(0.35, 0.12, puddle), wet * 0.8);
	SPECULAR = 0.25;
	AO = detail.a;
	AO_LIGHT_AFFECT = 0.4;
}
