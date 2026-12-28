// SPDX-License-Identifier: GPL-3.0-or-later
// Soldaten: Tarnmuster auf der Kleidung, dazu Schritte und Knien. Alle Soldaten eines Trupps sind
// Kopien eines Modells, deshalb bewegt der Shader die Beine.
//
// Texturkoordinate x: 0 Oberkörper, 1 linkes, 2 rechtes Bein, 3 rechter, 4 linker Arm, 5 Waffe.
// y: 0 Oberschenkel, 1 Unterschenkel.
// Eckenfarbe: Alpha 1 feste Farbe, 0.5 Tarnmuster, 0 Farbe des Spielers.
// Werte je Kopie: x Phase des Schritts, y Schrittweite von 0 bis 1, z Knien von 0 bis 1, w Helligkeit.
// Bei Gefallenen ist y negativ, -1 liegt ganz am Boden, und z ist die Nummer der Haltung.
shader_type spatial;

uniform vec3 base : source_color = vec3(0.4);
uniform vec3 second : source_color = vec3(0.3);
uniform vec3 third : source_color = vec3(0.2);
uniform vec3 team : source_color = vec3(1.0);
global uniform vec4 camo_color;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;

const float HIP = 0.92;
const float KNEE = 0.49;

// Haltungen am Boden: 0 und 1 auf dem Rücken, 2 und 3 auf dem Bauch, 4 auf der Seite.
// Beine: links Hüfte und Knie, rechts Hüfte und Knie. Dazu, wie weit jedes zur Seite zeigt.
const vec4 LEGS[5] = { vec4(0.95, -1.75, 0.05, -0.1), vec4(0.1, -0.2, 0.35, -0.75), vec4(0.0, -0.12, 0.1, -0.5), vec4(0.0, 0.0, 0.0, -0.25), vec4(0.75, -1.3, 0.3, -0.7) };
const vec2 SPREAD[5] = { vec2(0.12, 0.3), vec2(0.28, 0.42), vec2(0.5, 0.12), vec2(0.16, 0.3), vec2(0.0, 0.1) };
// Wohin die Arme zeigen: aus dem Anschlag um die Hochachse zur Seite, dann um die Blickachse
const vec2 RIGHT_ARM[5] = { vec2(1.35, 0.5), vec2(1.2, -0.75), vec2(1.3, 1.05), vec2(1.25, -0.85), vec2(0.15, 0.2) };
const vec2 LEFT_ARM[5] = { vec2(1.15, -0.55), vec2(0.25, -0.2), vec2(1.2, -0.7), vec2(1.3, 0.95), vec2(0.6, 0.1) };
// Waffe neben dem Körper: quer, längs und Drehung in der Ebene des Bodens
const vec3 WEAPON[5] = { vec3(0.85, 0.75, 0.5), vec3(-0.8, 1.15, -0.35), vec3(0.75, 1.5, 0.9), vec3(-0.85, 0.7, 0.3), vec3(0.95, 0.9, -0.6) };
// Seite, auf der er liegt: 1 Rücken, -1 Bauch, 0 Flanke
const float LYING[5] = { 1.0, 1.0, -1.0, -1.0, 0.0 };

varying vec3 place;
varying float tone;

// Dreht um die Querachse. Positive Winkel schwingen nach vorne.
vec2 swing(vec2 at, float height, float angle) {
	at.y -= height;
	return vec2(at.x * cos(angle) - at.y * sin(angle), at.x * sin(angle) + at.y * cos(angle)) + vec2(0.0, height);
}

vec2 rotate(vec2 at, float angle) {
	return vec2(at.x * cos(angle) - at.y * sin(angle), at.x * sin(angle) + at.y * cos(angle));
}

// Glieder und Waffe eines Gefallenen, `share` läuft von 0 beim Treffer bis 1 am Boden.
void lie_down(inout vec3 at, inout vec3 normal, vec2 mark, int pose, float share) {
	if (mark.x < 0.5) {
		return;
	}
	if (mark.x < 2.5) {
		bool left = mark.x < 1.5;
		vec2 leg = (left ? LEGS[pose].xy : LEGS[pose].zw) * share;
		float aside = (left ? SPREAD[pose].x : -SPREAD[pose].y) * share;
		if (mark.y > 0.5) {
			at.xy = swing(at.xy, KNEE, leg.y);
			normal.xy = rotate(normal.xy, leg.y);
		}
		at.xy = swing(at.xy, HIP, leg.x);
		normal.xy = rotate(normal.xy, leg.x);
		at.zy = swing(at.zy, HIP, aside);
		normal.zy = rotate(normal.zy, aside);
		return;
	}
	if (mark.x < 4.5) {
		float side = mark.x < 3.5 ? 1.0 : -1.0;
		vec2 turn = (side > 0.0 ? RIGHT_ARM[pose] : LEFT_ARM[pose]) * share;
		vec3 shoulder = vec3(0.0, 1.42, 0.21 * side);
		at -= shoulder;
		at.xz = rotate(at.xz, turn.x * side);
		at.yz = rotate(at.yz, turn.y);
		normal.xz = rotate(normal.xz, turn.x * side);
		normal.yz = rotate(normal.yz, turn.y);
		at += shoulder;
		return;
	}
	// Die Waffe rutscht aus den Händen und liegt flach neben ihm. Beim Liegen zeigt x nach oben oder
	// unten, der Boden ist also eine Ebene mit festem x.
	vec3 rest = at - vec3(0.4, 1.33, 0.06);
	vec3 flat_at = vec3(rest.z, rest.x, rest.y);
	vec3 flat_normal = vec3(normal.z, normal.x, normal.y);
	flat_at.yz = rotate(flat_at.yz, WEAPON[pose].z);
	flat_normal.yz = rotate(flat_normal.yz, WEAPON[pose].z);
	float lies = LYING[pose];
	if (lies == 0.0) {
		// Auf der Flanke steht z senkrecht.
		flat_at = vec3(flat_at.z, flat_at.y, flat_at.x) + vec3(WEAPON[pose].x, WEAPON[pose].y, 0.24);
		flat_normal = vec3(flat_normal.z, flat_normal.y, flat_normal.x);
	} else {
		flat_at += vec3(-0.17 * lies, WEAPON[pose].y, WEAPON[pose].x);
	}
	at = mix(at, flat_at, share);
	normal = normalize(mix(normal, flat_normal, share));
}

void vertex() {
	place = VERTEX;
	float phase = INSTANCE_CUSTOM.x;
	float stride = INSTANCE_CUSTOM.y;
	float kneel = INSTANCE_CUSTOM.z;
	tone = INSTANCE_CUSTOM.w;
	vec2 normal = NORMAL.xy;
	if (stride < 0.0) {
		lie_down(VERTEX, NORMAL, UV, int(kneel + 0.5), -stride);
	} else {
		if (UV.x > 0.5 && UV.x < 2.5) {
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
