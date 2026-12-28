// SPDX-License-Identifier: GPL-3.0-or-later
// Tiere: Alle einer Art sind Kopien eines Modells, deshalb bewegt der Shader Beine, Hals und Flügel.
//
// Texturkoordinate x: 0 Rumpf, 1 und 2 Vorderbeine links und rechts, 3 und 4 Hinterbeine, 5 Hals, 6 Kopf,
// 7 linker und 8 rechter Flügel. y: 1 unterhalb des Knies.
// Werte je Kopie: x Phase, y Schrittweite oder wie weit die Flügel offen sind, z wie tief der Kopf hängt,
// w Helligkeit
shader_type spatial;

// Drehpunkte von der Seite gesehen, x nach vorne und y nach oben
uniform vec2 fore = vec2(0.36, 0.85);
uniform vec2 hind = vec2(-0.42, 0.85);
uniform float knee = 0.45;
uniform vec2 neck = vec2(0.4, 1.0);
uniform vec2 nape = vec2(0.8, 1.6);
uniform vec2 bend = vec2(2.2, 1.2);
uniform float shoulder = 0.06;
uniform float bounce = 0.12;

varying float tone;

vec2 swing(vec2 at, vec2 around, float angle) {
	at -= around;
	return vec2(at.x * cos(angle) - at.y * sin(angle), at.x * sin(angle) + at.y * cos(angle)) + around;
}

void vertex() {
	float phase = INSTANCE_CUSTOM.x;
	float stride = INSTANCE_CUSTOM.y;
	float graze = INSTANCE_CUSTOM.z;
	tone = INSTANCE_CUSTOM.w;
	vec2 normal = NORMAL.xy;
	int part = int(UV.x + 0.5);
	if (part >= 1 && part <= 4) {
		bool front = part <= 2;
		bool left = part == 1 || part == 3;
		// Im Schritt wechseln sich die Beine über Kreuz ab, im Galopp greifen beide Vorderbeine zusammen aus.
		float walk = front == left ? 0.0 : PI;
		float gallop = (front ? 0.0 : 2.6) + (left ? 0.0 : 0.55);
		float turn = phase + mix(walk, gallop, smoothstep(0.35, 0.7, stride));
		float hip = sin(turn) * 0.8 * stride;
		float fold = max(cos(turn), 0.0) * 1.25 * stride * (front ? -1.0 : 1.0);
		vec2 joint = front ? fore : hind;
		if (UV.y > 0.5) {
			VERTEX.xy = swing(VERTEX.xy, vec2(joint.x, knee), fold);
			normal = swing(normal, vec2(0.0), fold);
		}
		VERTEX.xy = swing(VERTEX.xy, joint, hip);
		normal = swing(normal, vec2(0.0), hip);
	} else if (part == 5 || part == 6) {
		float low = -bend.x * graze - 0.35 * stride;
		if (part == 6) {
			float level = bend.y * graze + 0.35 * stride;
			VERTEX.xy = swing(VERTEX.xy, nape, level);
			normal = swing(normal, vec2(0.0), level);
		}
		VERTEX.xy = swing(VERTEX.xy, neck, low);
		normal = swing(normal, vec2(0.0), low);
	} else if (part >= 7) {
		float side = part == 7 ? -1.0 : 1.0;
		vec2 arm = vec2(VERTEX.z * side - shoulder, VERTEX.y - neck.y);
		arm.x *= mix(0.22, 1.0, stride);
		float beat = mix(-1.15, 0.12 + sin(phase) * 0.75, stride);
		// Die Spitzen hinken dem Schlag hinterher.
		beat += cos(phase) * 0.5 * stride * smoothstep(0.15, 0.6, arm.x);
		arm = swing(arm, vec2(0.0), beat);
		VERTEX.zy = vec2((arm.x + shoulder) * side, arm.y + neck.y);
		VERTEX.x -= (1.0 - stride) * abs(UV.y) * 0.1;
	}
	NORMAL.xy = normal;
	VERTEX.xy = swing(VERTEX.xy, vec2(0.0, neck.y), sin(phase) * 0.07 * stride * step(part >= 7 ? 1.0 : 0.0, 0.5) * step(0.001, bounce));
	VERTEX.y += max(sin(phase + 0.8), 0.0) * bounce * stride;
}

void fragment() {
	ALBEDO = COLOR.rgb * tone;
	ROUGHNESS = 0.95;
	SPECULAR = 0.2;
}
