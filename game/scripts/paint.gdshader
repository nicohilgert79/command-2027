// SPDX-License-Identifier: GPL-3.0-or-later
// Fahrzeuglack: Tarnmuster, matte Struktur, abgeriebene Kanten, Staub, Schlamm und Ruß.
// Eckenfarbe: Rot Kanten, Grün Nähe zum Boden.
shader_type spatial;

uniform vec3 base : source_color = vec3(0.4);
uniform vec3 second : source_color = vec3(0.3);
uniform vec3 third : source_color = vec3(0.2);
// 0 einfarbig, 1 große Flecken, 2 Pixelmuster
uniform int pattern = 0;
uniform float gloss = 0.0;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
uniform sampler2D detail_map : filter_linear_mipmap, repeat_enable;

global uniform vec4 mud_color;
// Anstrich für die Landschaft, etwa Weiß im Winter. Alpha ist seine Deckung.
global uniform vec4 camo_color;
// Ruß von 0 bis 1: Beschädigung, ganz ausgebrannt bei 1
instance uniform float soot : instance_index(0) = 0.0;

varying vec3 place;
varying vec3 facing;

void vertex() {
	place = VERTEX;
	facing = NORMAL;
}

void fragment() {
	// Das Muster läuft schräg durch den Körper, so passt es auch über Kanten hinweg zusammen.
	vec3 at = pattern == 2 ? floor(place / 0.16) * 0.16 : place;
	vec2 flow = at.xz + vec2(0.71, 0.43) * at.y;
	vec4 camo = texture(noise_map, flow / 17.0 + 0.13);
	vec4 camo_fine = texture(noise_map, flow / 5.0 + 0.61);
	vec3 color = base;
	if (pattern > 0) {
		float edge = pattern == 2 ? 0.004 : 0.012;
		float one = camo.r * 0.75 + camo_fine.r * 0.25;
		float two = camo.g * 0.75 + camo_fine.g * 0.25;
		color = mix(color, second, smoothstep(0.5 - edge, 0.5 + edge, one));
		color = mix(color, third, smoothstep(0.6 - edge, 0.6 + edge, two));
	}

	// Flüchtig aufgetragen: An einigen Stellen bleibt die alte Farbe stehen.
	color = mix(color, camo_color.rgb, camo_color.a * smoothstep(0.62, 0.5, camo.a * 0.6 + camo_fine.b * 0.4));

	vec2 skin = abs(facing.y) > 0.6 ? place.xz : (abs(facing.x) > 0.6 ? place.zy : place.xy);
	vec4 grain = texture(noise_map, skin / 1.9);
	vec4 worn = texture(detail_map, skin / 1.3);
	color *= 0.86 + 0.3 * grain.b;
	// Abgeplatzter Lack an den Kanten und einzelne Kratzer
	float chips = COLOR.r * smoothstep(0.4, 0.62, grain.a + grain.r * 0.25);
	color = mix(color, color * 1.35 + 0.05, COLOR.r * 0.45);
	color = mix(color, vec3(0.2, 0.19, 0.18), chips * 0.6);

	vec3 up = normalize(MODEL_NORMAL_MATRIX * facing);
	float dust = smoothstep(0.3, 1.0, up.y) * (0.1 + 0.3 * grain.g);
	float mud = smoothstep(0.15, 0.95, COLOR.g * 1.05 + (texture(noise_map, skin / 3.1).r - 0.5) * 0.9);
	color = mix(color, mud_color.rgb * 1.5, dust);
	color = mix(color, mud_color.rgb * (0.55 + 0.5 * grain.b), mud * 0.85);

	float burnt = smoothstep(0.15, 0.85, soot * 1.5 + (texture(noise_map, skin / 4.3).g - 0.6) * 1.1 * (1.0 - soot));
	color = mix(color, vec3(0.022, 0.02, 0.019) + vec3(0.09, 0.045, 0.02) * grain.r * smoothstep(0.6, 1.0, soot), burnt);

	vec3 bump = vec3(worn.x - 0.5, 0.0, 0.5 - worn.y) * 0.35;
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(up + bump), 0.0)).xyz);
	ALBEDO = color;
	ROUGHNESS = mix(mix(0.72, 0.35, gloss) + 0.2 * (grain.b - 0.5), 0.97, max(max(mud, dust), burnt));
	METALLIC = chips * 0.4 * (1.0 - burnt);
	SPECULAR = 0.4;
}
