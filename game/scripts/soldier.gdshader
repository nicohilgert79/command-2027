// SPDX-License-Identifier: GPL-3.0-or-later
// Soldaten: Tarnmuster auf der Kleidung, dazu Schritte und Knien. Alle Soldaten eines Trupps sind
// Kopien eines Modells, deshalb bewegt der Shader die Beine.
//
// Texturkoordinate x: 0 Oberkörper, 1 linkes, 2 rechtes Bein. y: 0 Oberschenkel, 1 Unterschenkel.
// Eckenfarbe: Alpha 1 feste Farbe, 0.5 Tarnmuster, 0 Farbe des Spielers.
// Werte je Kopie: x Phase des Schritts, y Schrittweite von 0 bis 1, z Knien von 0 bis 1, w Helligkeit
shader_type spatial;

uniform vec3 base : source_color = vec3(0.4);
uniform vec3 second : source_color = vec3(0.3);
uniform vec3 third : source_color = vec3(0.2);
uniform vec3 team : source_color = vec3(1.0);
global uniform vec4 camo_color;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;

const float HIP = 0.92;
const float KNEE = 0.49;

varying vec3 place;
varying float tone;

// Dreht um die Querachse. Positive Winkel schwingen nach vorne.
vec2 swing(vec2 at, float height, float angle) {
	at.y -= height;
	return vec2(at.x * cos(angle) - at.y * sin(angle), at.x * sin(angle) + at.y * cos(angle)) + vec2(0.0, height);
}

void vertex() {
	place = VERTEX;
	float phase = INSTANCE_CUSTOM.x;
	float stride = INSTANCE_CUSTOM.y;
	float kneel = INSTANCE_CUSTOM.z;
	tone = INSTANCE_CUSTOM.w;
	vec2 normal = NORMAL.xy;
	if (UV.x > 0.5) {
		bool left = UV.x < 1.5;
		float turn = phase + (left ? 0.0 : PI);
		float hip = mix(sin(turn) * 0.62 * stride, left ? 1.45 : -0.12, kneel);
		float knee = mix(-max(cos(turn), 0.0) * 1.1 * stride, left ? -1.45 : -1.45, kneel);
		if (UV.y > 0.5) {
			VERTEX.xy = swing(VERTEX.xy, KNEE, knee);
			normal = swing(normal, 0.0, knee);
		}
		VERTEX.xy = swing(VERTEX.xy, HIP, hip);
		NORMAL.xy = swing(normal, 0.0, hip);
	} else {
		// Beim Laufen beugt sich der Oberkörper etwas vor.
		VERTEX.xy = swing(VERTEX.xy, HIP, -0.14 * stride);
	}
	VERTEX.y += abs(cos(phase)) * 0.05 * stride - 0.43 * kneel;
}

void fragment() {
	vec3 color = COLOR.rgb;
	if (COLOR.a < 0.25) {
		color = team;
	} else if (COLOR.a < 0.75) {
		vec4 camo = texture(noise_map, (place.xy + place.zy) / 0.6);
		vec3 cloth = mix(base, second, smoothstep(0.49, 0.51, camo.r));
		cloth = mix(cloth, third, smoothstep(0.6, 0.62, camo.g));
		color = mix(cloth, camo_color.rgb, camo_color.a * smoothstep(0.6, 0.5, camo.b)) * COLOR.rgb;
	}
	ALBEDO = color * tone;
	ROUGHNESS = 0.92;
	SPECULAR = 0.25;
	EMISSION = COLOR.a < 0.25 ? team * 0.25 : vec3(0.0);
}
