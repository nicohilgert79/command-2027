// SPDX-License-Identifier: GPL-3.0-or-later
// Autos und Kleinkram. Die Farbe steckt in den Ecken, ihre Deckkraft sagt, woraus das Teil ist:
// 1 fest, 0.75 in der Farbe des Stücks, 0.5 Glas, 0.25 Blinker.
shader_type spatial;

uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
global uniform vec4 weather_cover;

// Linear, nicht als Farbe
instance uniform vec3 paint = vec3(0.5);
// 1: platt gewalzt
instance uniform float pressed = 0.0;
instance uniform float burnt = 0.0;
instance uniform float blink = 0.0;

varying float part;
varying vec3 place;
varying vec3 world;

void vertex() {
	part = COLOR.a;
	place = VERTEX;
	float lump = textureLod(noise_map, VERTEX.xz / 5.0 + 0.3, 0.0).r;
	float dent = textureLod(noise_map, VERTEX.zx / 2.6 + VERTEX.y * 0.3, 0.0).g - 0.5;
	VERTEX.y *= mix(1.0, 0.09 + 0.2 * lump, pressed);
	VERTEX.xz *= 1.0 + 0.1 * pressed;
	VERTEX.xz += vec2(dent, -dent) * 0.35 * pressed;
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (pressed > 0.02) {
		vec3 facet = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
		facet = dot(facet, VIEW) < 0.0 ? -facet : facet;
		// Beulen und Falten im Blech
		vec3 fold = texture(noise_map, place.xz / 1.9 + place.y).rgb + texture(noise_map, place.zx / 0.8).gbr - 1.0;
		NORMAL = normalize(mix(NORMAL, facet + fold * 1.5, pressed));
	}
	bool painted = abs(part - 0.75) < 0.1;
	bool glass = abs(part - 0.5) < 0.1;
	bool lamp = abs(part - 0.25) < 0.1;
	vec3 albedo = painted ? COLOR.rgb * paint : COLOR.rgb;
	float rough = painted ? 0.32 : (glass ? 0.07 : 0.78);
	float grit = texture(noise_map, (place.xz + place.y) / 2.4).r;
	// Zersplittertes Glas ist weiß.
	albedo = glass ? mix(albedo, vec3(0.42, 0.46, 0.47) * (0.5 + grit), pressed * 0.8) : albedo;
	rough = mix(rough, 0.6, pressed);
	albedo *= 1.0 - pressed * 0.55 * smoothstep(0.5, 0.7, texture(noise_map, place.xz / 1.3).g);
	albedo *= 1.0 - 0.45 * smoothstep(0.5, 0.0, place.y) * grit;
	albedo = mix(albedo, vec3(0.018, 0.016, 0.015) + vec3(0.06, 0.03, 0.015) * smoothstep(0.5, 0.75, grit), burnt * 0.96);
	rough = mix(rough, 0.95, burnt);

	vec3 up = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	float lying = weather_cover.a * smoothstep(0.5, 0.85, up.y + (texture(noise_map, world.xz / 6.0).g - 0.5) * 0.9) * (1.0 - burnt) * (1.0 - 0.7 * pressed);
	ALBEDO = mix(albedo, weather_cover.rgb, lying * (glass ? 0.6 : 1.0));
	ROUGHNESS = mix(rough, 0.95, lying);
	SPECULAR = 0.5;
	EMISSION = lamp ? vec3(5.0, 1.6, 0.1) * blink : vec3(0.0);
}
