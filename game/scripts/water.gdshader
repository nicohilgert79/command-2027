// SPDX-License-Identifier: GPL-3.0-or-later
// Fluss, See und Meer: Tiefe aus der Karte, treibende Wellen aus mehreren Lagen Rauschen, Schaum am Ufer.
shader_type spatial;
render_mode depth_draw_opaque;

uniform vec2 map_size;
uniform sampler2D mask : filter_linear, repeat_disable;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
uniform vec3 deep : source_color = vec3(0.03, 0.08, 0.08);
uniform vec3 shallow : source_color = vec3(0.13, 0.2, 0.16);
// Anteil der Fläche unter Eisschollen
uniform float floes = 0.0;
// Seegang: lange Wellen, die am Strand auslaufen
uniform float swell = 0.0;

varying vec2 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

float waves(vec2 at) {
	vec2 flow = vec2(0.15, 1.0) * TIME;
	float sea = swell > 0.0 ? texture(noise_map, at / 71.0 + vec2(0.7, 1.0) * TIME * 0.009).r * swell * 2.6 : 0.0;
	return sea + texture(noise_map, at / 17.0 + flow * 0.021).r * 0.55
		+ texture(noise_map, at / 7.3 - flow.yx * vec2(0.03, -0.05)).g * 0.3
		+ texture(noise_map, at / 2.9 + flow * 0.09).b * 0.15;
}

// Schollen aus einem Voronoi-Muster: x Rand, y Zufall je Scholle
vec2 floe(vec2 at) {
	vec2 cell = floor(at);
	float first = 9.0;
	float second = 9.0;
	float chance = 0.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 id = cell + vec2(float(x), float(y));
			vec2 dice = fract(sin(vec2(dot(id, vec2(127.1, 311.7)), dot(id, vec2(269.5, 183.3)))) * 43758.5453);
			vec2 sway = vec2(sin(TIME * 0.13 + dice.x * 6.0), cos(TIME * 0.11 + dice.y * 6.0)) * 0.04;
			float far = distance(at, id + 0.15 + dice * 0.7 + sway);
			if (far < first) {
				second = first;
				first = far;
				chance = dice.x;
			} else {
				second = min(second, far);
			}
		}
	}
	return vec2(second - first, chance);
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

	// Bei Seegang läuft die Brandung in Zügen auf den Strand.
	float surge = swell * 0.13 * sin(TIME * 0.7 + texture(noise_map, world / 90.0).g * 14.0);
	float edge = 1.0 - smoothstep(0.3, 0.5 + swell * 0.12, water + surge);
	float bubbles = texture(noise_map, world / 3.1 + vec2(0.0, TIME * 0.05)).b;
	float foam = smoothstep(0.5, 0.75, bubbles + edge * 0.3 - 0.12) * edge * 0.45;
	vec3 color = mix(shallow, deep, depth);
	float ice = 0.0;
	if (floes > 0.0) {
		vec4 grain = texture(noise_map, world / 9.0);
		vec2 bend = (grain.rg - 0.5) * 1.6;
		vec2 large = floe((world + bend) / 7.5);
		vec2 small = floe((world + bend) / 2.6 + 9.0);
		// Am Ufer hängt das Eis zusammen, in der Mitte treiben einzelne Schollen.
		float share = floes + (1.0 - depth) * 0.6;
		ice = max(
			step(large.y, share) * smoothstep(0.05, 0.075, large.x),
			step(small.y, share * 0.6) * smoothstep(0.1, 0.16, small.x));
		vec3 sheet = mix(vec3(0.5, 0.62, 0.7), vec3(0.8, 0.85, 0.9), smoothstep(0.02, 0.2, large.x + grain.b * 0.2));
		color = mix(color, sheet * (0.85 + 0.3 * grain.a), ice);
		NORMAL = normalize(mix(NORMAL, normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz), ice));
		foam *= 0.3;
	}
	ALBEDO = mix(color, vec3(0.8, 0.83, 0.82), foam * 0.7);
	ROUGHNESS = mix(mix(0.06, 0.55, ice), 0.7, foam);
	SPECULAR = 0.55;
	METALLIC = 0.0;
	ALPHA = mix(mix(0.62, 0.97, depth), 1.0, ice);
}
