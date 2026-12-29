// SPDX-License-Identifier: GPL-3.0-or-later
// Was Boden, Gras und Spuren gemeinsam über das Gelände wissen müssen. Battlefield setzt die Werte.

uniform vec2 map_size;
uniform float margin;
uniform float height_step;
uniform sampler2D heights : filter_linear, repeat_disable;
// Rot Wasser, Grün Fels, Blau Hügel, Alpha Wald
uniform sampler2D mask : filter_linear, repeat_disable;
// Rot Straße, Grün weicher Boden, Blau ein gehacktes Feld, Alpha eine Straße, die jenseits der Karte weiterführt
uniform sampler2D paths : filter_linear, repeat_disable;
// Rot: hier steht ein Gebäude, Grün: niedergefahren
uniform sampler2D built : filter_linear, repeat_disable;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
// 1: bestelltes Land
uniform float fields = 0.0;

float height(vec2 at) {
	return textureLod(heights, ((at + margin) / height_step + 0.5) / vec2(textureSize(heights, 0)), 0.0).r;
}

// Höhe auf den Dreiecken des Bodens. Was flach darauf liegt, taucht damit nirgends ein.
float surface(vec2 at) {
	vec2 place = clamp((at + margin) / height_step, vec2(0.0), vec2(textureSize(heights, 0)) - 1.001);
	ivec2 cell = ivec2(place);
	vec2 part = place - vec2(cell);
	float near_z = texelFetch(heights, cell + ivec2(1, 0), 0).r;
	float near_x = texelFetch(heights, cell + ivec2(0, 1), 0).r;
	if (part.x + part.y < 1.0) {
		float corner = texelFetch(heights, cell, 0).r;
		return corner + part.x * (near_z - corner) + part.y * (near_x - corner);
	}
	float corner = texelFetch(heights, cell + ivec2(1, 1), 0).r;
	return corner + (1.0 - part.x) * (near_x - corner) + (1.0 - part.y) * (near_z - corner);
}

vec3 relief(vec2 at) {
	return normalize(vec3(
		height(at - vec2(height_step, 0.0)) - height(at + vec2(height_step, 0.0)),
		height_step * 2.0,
		height(at - vec2(0.0, height_step)) - height(at + vec2(0.0, height_step))
	));
}

// Anteile von Abwechslung, kahlen Stellen, Geröll und Waldboden, jeweils 0 bis 1
vec4 layers(vec2 at, float steep) {
	vec4 area = textureLod(mask, at / map_size, 0.0);
	vec4 wide = textureLod(noise_map, at / 310.0, 0.0);
	vec4 middle = textureLod(noise_map, at / 83.0 + 0.4, 0.0);
	vec4 fine = textureLod(noise_map, at / 17.0 + 0.7, 0.0);
	// Wald und Fels am Kartenrand enden kurz dahinter, statt als Streifen weiterzulaufen.
	vec2 beyond = max(-at, at - map_size);
	area.ga *= 1.0 - smoothstep(2.0, 22.0, max(beyond.x, beyond.y) + (middle.r - 0.5) * 30.0);
	float dry = smoothstep(0.34, 0.68, wide.r * 0.5 + middle.r * 0.3 + fine.r * 0.2);
	float bare = smoothstep(0.55, 0.73, middle.b * 0.5 + fine.g * 0.3 + wide.g * 0.2) * 0.9
		+ smoothstep(0.05, 0.2, steep + (fine.r - 0.5) * 0.08) * 0.7;
	float stones = smoothstep(0.03, 0.4, area.r + (fine.b - 0.5) * 0.3) * 1.4
		+ smoothstep(0.08, 0.6, area.g + (fine.r - 0.5) * 0.6) * 1.3;
	float forest = smoothstep(0.15, 0.7, area.a + (fine.g - 0.5) * 0.6) * 1.3;
	return clamp(vec4(dry, bare, stones, forest), 0.0, 1.0);
}

// Anteile von Straße und weichem Boden
vec2 paving(vec2 at) {
	// Jenseits des Kartenrands führen nur Straßen weiter, die ihn queren.
	vec2 beyond = max(max(-at, at - map_size), vec2(0.0));
	vec4 found = textureLod(paths, at / map_size, 0.0);
	vec2 area = max(beyond.x, beyond.y) > 0.0 ? vec2(found.r * step(0.4, found.a), 0.0) : found.rg;
	float rough = textureLod(noise_map, at / 13.0 + 0.2, 0.0).g - 0.5;
	return vec2(smoothstep(0.5, 0.6, area.r + rough * 0.1), smoothstep(0.15, 0.75, area.g + rough * 0.7));
}

// Felder von 64 mal 96 Metern: Anteil Acker, Anteil Getreide, Tiefe der Furche
vec3 field(vec2 at) {
	if (fields < 0.5) {
		return vec3(0.0);
	}
	vec2 extent = vec2(64.0, 96.0);
	vec2 plot = (at + vec2(32.0, 48.0)) / extent;
	vec2 cell = floor(plot);
	float chance = fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453);
	vec2 inside = (0.5 - abs(fract(plot) - 0.5)) * extent;
	float rough = textureLod(noise_map, at / 23.0, 0.0).r - 0.5;
	float share = smoothstep(3.0, 5.0, min(inside.x, inside.y) + rough * 5.0);
	// Auf Hügeln, im Wald und am Wasser wird nichts angebaut.
	vec4 area = textureLod(mask, at / map_size, 0.0);
	share *= 1.0 - smoothstep(0.05, 0.3, area.r + area.g + area.b + area.a);
	bool across = fract(chance * 7.3) > 0.5;
	float furrow = 0.5 + 0.5 * sin((across ? at.x : at.y) * 5.2);
	float sown = smoothstep(0.35, 0.6, textureLod(paths, at / map_size, 0.0).b + rough * 0.3);
	return vec3(max(chance < 0.34 ? share : 0.0, sown), chance > 0.62 ? share * (1.0 - sown) : 0.0, furrow);
}

// Großflächige Schwankungen von Helligkeit und Farbton
vec3 variation(vec2 at) {
	vec4 wide = texture(noise_map, at / 270.0 + 0.2);
	float large = wide.b * 0.6 + texture(noise_map, at / 71.0).a * 0.4;
	return mix(0.76, 1.2, large) * mix(vec3(1.05, 1.0, 0.9), vec3(0.94, 1.0, 1.04), wide.a);
}
