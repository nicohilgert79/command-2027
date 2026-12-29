// SPDX-License-Identifier: GPL-3.0-or-later
// Soldaten: ein Skelett, das der Shader selbst bewegt, und Tarnmuster auf der Kleidung. Alle Soldaten
// eines Trupps sind Kopien eines Modells, so braucht ein ganzer Trupp nur einen Zeichenaufruf.
//
// Texturkoordinate 1, x: Knochen, siehe `SoldierFactory.Bone`. Jedes Teil ist im System seines Gelenks
// gebaut, der Nullpunkt liegt also in Hüfte, Knie, Schulter und so weiter.
// Texturkoordinate 2, x: Plätze im Trupp, die dieses Teil tragen, ein Bit je Platz.
// Eckenfarbe: Alpha 1 feste Farbe, 0.75 Haut, 0.5 Tarnmuster, 0 Farbe des Spielers.
//
// Werte je Kopie:
// x  Phase des Schritts, bei 0 ist das linke Bein vorne
// y  Schrittweite von 0 bis 1. Negativ bei Gefallenen, -1 liegt ganz am Boden.
// z  Haltung: 0 steht, 1 kniet, 2 liegt. Bei Gefallenen die Nummer der Haltung am Boden.
// w  Hände: 0 bis 1 Waffe hoch, 1 bis 2 Rückstoß, ab 2 Magazinwechsel, ab 3 „Halt“, ab 4 „Vorwärts“,
//    ab 5 zeigt er nach vorne. Der Bruchteil ist jeweils der Fortschritt.
shader_type spatial;

uniform vec3 base : source_color = vec3(0.4);
uniform vec3 second : source_color = vec3(0.3);
uniform vec3 third : source_color = vec3(0.2);
uniform vec3 team : source_color = vec3(1.0);
global uniform vec4 camo_color;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
// Zwei Bits je Platz: 0 Gewehr, 1 Startrohr auf der Schulter, 2 Steuergerät
instance uniform int holds = 0;
// Damit nicht alle Trupps im Gleichtakt atmen.
instance uniform float seed = 0.0;

const float THIGH = 0.43;
const float SHIN = 0.41;
const float ANKLE = 0.08;
const float TOE = 0.17;
const float UPPER_ARM = 0.29;
const float FOREARM = 0.27;
const vec3 SHOULDER = vec3(0.0, 0.5, 0.2);
const vec3 NECK = vec3(0.0, 0.57, 0.0);
const vec3 MAGAZINE = vec3(0.1, -0.03, 0.0);

// Griff der Waffe im Anschlag, von der Hüfte aus: stehend, kniend, liegend. Dieselben Zahlen stehen
// in `SoldierFactory`, dort bestimmen sie die Mündung.
const vec3 RIFLE_AIM[3] = { vec3(0.26, 0.45, 0.08), vec3(0.28, 0.44, 0.08), vec3(0.65, 0.17, 0.08) };
const vec3 TUBE_AIM[3] = { vec3(0.28, 0.55, 0.16), vec3(0.28, 0.55, 0.16), vec3(0.65, 0.2, 0.16) };
const vec3 PAD_AIM[3] = { vec3(0.36, 0.3, 0.0), vec3(0.36, 0.3, 0.0), vec3(0.6, 0.12, 0.0) };

// Haltungen am Boden: 0 und 1 auf dem Rücken, 2 und 3 auf dem Bauch, 4 auf der Seite.
// Beine: links Hüfte und Knie, rechts Hüfte und Knie. Dazu, wie weit jedes zur Seite zeigt.
const vec4 LEGS[5] = { vec4(0.95, -1.75, 0.05, -0.1), vec4(0.1, -0.2, 0.35, -0.75), vec4(0.0, -0.12, 0.1, -0.5), vec4(0.0, 0.0, 0.0, -0.25), vec4(0.75, -1.3, 0.3, -0.7) };
const vec2 SPREAD[5] = { vec2(0.12, 0.3), vec2(0.28, 0.42), vec2(0.5, 0.12), vec2(0.16, 0.3), vec2(0.0, 0.1) };
// Arme: Winkel von Ober- und Unterarm, 0 zeigt zu den Füßen, 3.1 über den Kopf
const vec2 RIGHT_ARM[5] = { vec2(1.9, 2.6), vec2(0.8, 0.3), vec2(2.2, 2.7), vec2(0.7, 0.4), vec2(0.6, 1.4) };
const vec2 LEFT_ARM[5] = { vec2(0.7, 1.0), vec2(1.3, 2.2), vec2(0.5, 0.9), vec2(2.1, 1.5), vec2(0.3, 1.0) };
// Waffe neben dem Körper: quer, längs und Drehung in der Ebene des Bodens
const vec3 DROPPED[5] = { vec3(0.85, 0.75, 0.5), vec3(-0.8, 1.15, -0.35), vec3(0.75, 1.5, 0.9), vec3(-0.85, 0.7, 0.3), vec3(0.95, 0.9, -0.6) };
// Seite, auf der er liegt: 1 Rücken, -1 Bauch, 0 Flanke
const float LYING[5] = { 1.0, 1.0, -1.0, -1.0, 0.0 };

varying vec3 place;
varying float tone;
varying float complexion;

// Um die Querachse: Positive Winkel heben, was nach vorne zeigt, und schwingen Beine nach vorne.
mat3 pitch(float a) {
	float c = cos(a), s = sin(a);
	return mat3(vec3(c, s, 0.0), vec3(-s, c, 0.0), vec3(0.0, 0.0, 1.0));
}

// Um die Hochachse: Positive Winkel drehen nach links.
mat3 yaw(float a) {
	float c = cos(a), s = sin(a);
	return mat3(vec3(c, 0.0, -s), vec3(0.0, 1.0, 0.0), vec3(s, 0.0, c));
}

// Um die Blickachse: Positive Winkel neigen nach rechts.
mat3 roll(float a) {
	float c = cos(a), s = sin(a);
	return mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, c, s), vec3(0.0, -s, c));
}

float random(float index, float salt) {
	return fract(sin(index * 12.9898 + salt * 78.233 + seed * 37.719) * 43758.5453);
}

// Anteil einer Handlung, der langsam kommt und wieder geht
float bell(float share, float edge) {
	return smoothstep(0.0, edge, share) * (1.0 - smoothstep(1.0 - edge, 1.0, share));
}

// Winkel von Hüfte, Knie und Fuß beim Gehen und Laufen, `go` und `run` von 0 bis 1
vec3 gait(float phase, float go, float run) {
	float reach = 0.36 * go + 0.24 * run;
	float hip = 0.06 * go + 0.14 * run + reach * cos(phase);
	float swing = max(sin(phase - PI + 0.3), 0.0);
	float give = max(sin(phase), 0.0);
	float knee = -(0.1 * go + 0.3 * run * give * give + pow(swing, 1.3) * (0.9 * go + 0.8 * run));
	// Die Ferse löst sich zuerst, aufgesetzt wird mit ihr.
	float push = smoothstep(0.55 * PI, PI, phase) * (1.0 - smoothstep(1.35 * PI, 1.8 * PI, phase));
	float heel = smoothstep(1.7 * PI, 1.95 * PI, phase) + 1.0 - smoothstep(0.0, 0.2 * PI, phase);
	return vec3(hip, knee, go * (-1.0 * push + 0.28 * (1.0 - 0.6 * run) * heel));
}

// So hoch steht die Hüfte über dem Boden, wenn dieses Bein ihn berührt.
float stand_height(vec3 leg) {
	return THIGH * cos(leg.x) + SHIN * cos(leg.x + leg.y) + ANKLE + TOE * max(sin(-leg.z), 0.0);
}

// Ellbogen eines Arms zwischen Schulter und Hand. Zu weit entfernte Ziele rücken heran.
vec3 elbow(vec3 from, inout vec3 to, vec3 pole) {
	vec3 way = to - from;
	float far = clamp(length(way), 0.1, UPPER_ARM + FOREARM - 0.004);
	way = normalize(way);
	to = from + way * far;
	float along = (UPPER_ARM * UPPER_ARM - FOREARM * FOREARM + far * far) / (2.0 * far);
	vec3 out_ = normalize(pole - way * dot(pole, way) + vec3(1e-5));
	return from + way * along + out_ * sqrt(max(UPPER_ARM * UPPER_ARM - along * along, 0.0));
}

// Ein Glied zeigt im Modell nach unten, hier von `from` nach `to`.
mat3 along_limb(vec3 from, vec3 to, vec3 front) {
	vec3 up = normalize(from - to);
	vec3 ahead = normalize(front - up * dot(front, up) + vec3(1e-5));
	return mat3(ahead, up, cross(ahead, up));
}

mat3 pointing(vec3 way, float turn) {
	vec3 ahead = normalize(way);
	vec3 side = normalize(cross(ahead, vec3(0.0, 1.0, 0.0)) + vec3(0.0, 0.0, 1e-4));
	return mat3(ahead, cross(side, ahead), side) * roll(turn);
}

void pose(vec4 state, int index, int bone, inout vec3 at, inout vec3 normal) {
	float number = float(index);
	float phase = state.x;
	float stride = state.y;
	float posture = state.z;
	float action = state.w;
	int hold = (holds >> (index * 2)) & 3;
	float fallen = 0.0;
	int lying = 0;
	if (stride < 0.0) {
		fallen = -stride;
		lying = int(posture + 0.5);
		phase = 0.0;
		stride = 0.0;
		posture = 0.0;
		action = 0.6;
	}
	float down = smoothstep(0.0, 1.0, posture - 1.0);
	float knees = smoothstep(0.0, 1.0, posture) - down;
	float upright = 1.0 - knees - down;
	float raised = clamp(action, 0.0, 1.0);
	float kick = action > 1.0 && action < 2.0 ? action - 1.0 : 0.0;
	float share = fract(action);
	float loading = action >= 2.0 && action < 3.0 ? bell(share, 0.14) : 0.0;
	float signal = action >= 3.0 ? bell(share, 0.2) : 0.0;
	if (action >= 3.0) {
		raised = 0.0;
	}
	// Im Liegen ist die Waffe immer vorne.
	raised = smoothstep(0.0, 1.0, max(raised, down));
	float go = smoothstep(0.0, 0.3, stride);
	float run = smoothstep(0.4, 1.0, stride);
	float calm = (1.0 - raised) * (1.0 - go) * (1.0 - fallen);
	float breath = sin(TIME * (1.4 + random(number, 1.0) * 0.4) + random(number, 2.0) * TAU) * (1.0 - fallen);
	float look = sin(TIME * 0.33 + random(number, 3.0) * TAU) * sin(TIME * 0.19 + random(number, 4.0) * TAU);

	// Beine: Hüfte, Knie, Fuß
	vec3 left = vec3(mix(0.1, 0.34, raised), mix(-0.09, -0.42, raised), 0.0);
	vec3 right = vec3(mix(-0.05, -0.14, raised), mix(-0.05, -0.22, raised), 0.0);
	left = mix(left, vec3(0.0), go) + gait(phase, go, run);
	right = mix(right, vec3(0.0), go) + gait(mod(phase + PI, TAU), go, run);
	float height = max(stand_height(left), stand_height(right)) + run * 0.06 * (0.5 + 0.5 * cos(2.0 * phase));
	left = left * upright + vec3(1.5, -1.5, 0.0) * knees + vec3(-1.45, -0.12, -2.7) * down;
	right = right * upright + vec3(-0.1, -1.47, -1.35) * knees + vec3(-1.36, -0.34, -2.7) * down;
	vec2 apart = vec2(0.07 * upright * (1.0 - go) + 0.12 * knees);
	float splayed = 0.24 * down;

	vec3 hip = vec3(-0.25 * down, height * upright + 0.52 * knees + 0.15 * down, 0.0);
	hip.z += (-0.025 * sin(phase) * go + 0.018 * calm * sin(TIME * 0.4 + random(number, 5.0) * TAU)) * upright;
	float hip_turn = -0.14 * cos(phase) * go;
	float lean = (0.03 + 0.13 * raised + 0.05 * go + (0.16 + 0.12 * raised) * run) * upright + (0.1 + 0.08 * raised) * knees + 1.15 * down;
	float twist = 0.16 * cos(phase) * go - (0.45 * upright + 0.35 * knees + 0.18 * down) * raised * (hold == 0 ? 1.0 : 0.2) + 0.25 * look * calm;
	vec2 head = vec2(0.02 * breath - 0.06 * raised, look * (0.9 * calm + 0.35 * go * (1.0 - raised)));
	float nod = hold == 0 ? 0.16 * raised : 0.0;
	if (hold == 2) {
		// Wer steuert, schaut auf den Bildschirm.
		head = mix(head, vec2(-0.45, 0.06 * look), raised);
	}

	vec4 legs = LEGS[lying];
	left = mix(left, vec3(legs.xy, legs.x + legs.y - 0.5), fallen);
	right = mix(right, vec3(legs.zw, legs.z + legs.w - 0.5), fallen);
	apart = mix(apart, SPREAD[lying], fallen);
	hip = mix(hip, vec3(0.0, THIGH + SHIN + ANKLE, 0.0), fallen);
	lean *= 1.0 - fallen;
	twist *= 1.0 - fallen;

	mat3 chest = pitch(-lean) * yaw(twist);
	if (bone <= 2) {
		if (bone == 0) {
			mat3 turn = pitch(-lean * mix(0.35, 1.0, down)) * yaw(hip_turn);
			at = hip + turn * at;
			normal = turn * normal;
		} else if (bone == 1) {
			at.xz *= 1.0 + 0.012 * breath * smoothstep(0.1, 0.4, at.y);
			at = hip + chest * at;
			normal = chest * normal;
		} else {
			mat3 turn = yaw(head.y * (1.0 - fallen) + (fallen > 0.0 ? (random(number, 6.0) - 0.5) * 1.6 * fallen : 0.0)) * pitch(head.x - 0.25 * lean * (1.0 - down)) * roll(nod);
			at = hip + chest * NECK + turn * at;
			normal = turn * normal;
		}
		return;
	}
	if (bone <= 8) {
		bool is_left = bone == 3 || bone == 5 || bone == 7;
		float side = is_left ? -1.0 : 1.0;
		vec3 leg = is_left ? left : right;
		mat3 aside = yaw(splayed * side + hip_turn) * roll(-(is_left ? apart.x : apart.y) * side);
		vec3 joint = vec3(0.0);
		mat3 turn = pitch(leg.x);
		if (bone > 4) {
			joint = turn * vec3(0.0, -THIGH, 0.0);
			turn = pitch(leg.x + leg.y);
		}
		if (bone > 6) {
			joint += turn * vec3(0.0, -SHIN, 0.0);
			turn = pitch(leg.z);
		}
		at = hip + yaw(hip_turn) * vec3(0.0, 0.0, 0.095 * side) + aside * (joint + turn * at);
		normal = aside * turn * normal;
		return;
	}

	// Waffe: getragen vor der Brust, im Anschlag waagerecht
	bool high = random(number, 7.0) < mix(0.3, 0.75, run);
	vec3 grip = high ? vec3(0.2, 0.2, 0.17) : vec3(0.17, 0.28, 0.17);
	vec3 way = high ? vec3(0.42, 0.5, -0.76) : vec3(0.58, -0.45, -0.68);
	vec3 aim = RIFLE_AIM[0] * upright + RIFLE_AIM[1] * knees + RIFLE_AIM[2] * down;
	vec3 right_grip = vec3(-0.01, -0.07, 0.0);
	vec3 left_grip = vec3(0.3, -0.04, 0.0);
	if (hold == 1) {
		grip = vec3(0.26, 0.5, 0.16);
		way = vec3(0.95, 0.3, -0.06);
		aim = TUBE_AIM[0] * upright + TUBE_AIM[1] * knees + TUBE_AIM[2] * down;
		right_grip = vec3(0.0, -0.03, 0.0);
		left_grip = vec3(0.08, -0.05, -0.15);
	} else if (hold == 2) {
		grip = vec3(0.3, 0.14, 0.0);
		way = vec3(1.0, -0.1, 0.0);
		aim = PAD_AIM[0] * upright + PAD_AIM[1] * knees + PAD_AIM[2] * down;
		right_grip = vec3(0.0, -0.01, 0.15);
		left_grip = vec3(0.0, -0.01, -0.15);
	}
	grip = mix(grip, vec3(0.22, 0.36, 0.1), loading);
	way = mix(way, vec3(0.86, 0.42, -0.15), loading);
	grip = mix(grip, vec3(0.18, 0.24, 0.2), signal);
	way = mix(way, vec3(0.5, -0.8, -0.3), signal);
	float level = raised * (1.0 - loading);
	vec3 at_grip = mix(chest * grip, aim, level) + hip + vec3(-0.045 * kick, 0.004 * breath, 0.0);
	mat3 weapon = pointing(mix(chest * normalize(way), vec3(1.0, 0.05 * kick, 0.0), level), 0.35 * loading);

	// Hände und Ellbogen
	vec3 shoulders[2] = { hip + chest * SHOULDER, hip + chest * (SHOULDER * vec3(1.0, 1.0, -1.0)) };
	vec3 poles[2] = { vec3(-0.2, -0.8, 0.45 + 0.35 * down), vec3(0.1, -1.0, -0.3 - 0.2 * down) };
	vec3 hands[2] = { at_grip + weapon * right_grip, at_grip + weapon * left_grip };
	vec3 well = at_grip + weapon * (MAGAZINE + vec3(0.0, -0.12, 0.0));
	bool is_changing = false;
	if (loading > 0.0) {
		// Altes Magazin heraus, zur Tasche, neues hinein, dann wieder an den Handschutz
		vec3 pouch = hip + chest * vec3(0.17, 0.1, -0.14);
		float out_ = smoothstep(0.2, 0.36, share) - smoothstep(0.46, 0.62, share);
		vec3 hand = mix(well, pouch, out_);
		hands[1] = mix(hands[1], hand, smoothstep(0.04, 0.16, share) * (1.0 - smoothstep(0.76, 0.95, share)));
		is_changing = share > 0.19 && share < 0.63;
	}
	if (signal > 0.0) {
		vec3 sign_ = vec3(0.1, 0.5, -0.12);
		if (action >= 5.0) {
			sign_ = vec3(0.5, 0.1, -0.1);
		} else if (action >= 4.0) {
			float swing = mix(-0.1, 1.5, 0.5 - 0.5 * cos(share * 2.0 * TAU));
			sign_ = vec3(sin(swing), cos(swing), -0.2) * 0.53;
		}
		hands[1] = mix(hands[1], shoulders[1] + sign_, signal);
		poles[1] = mix(poles[1], vec3(-0.2, -0.4, -0.9), signal);
	}
	if (fallen > 0.0) {
		vec2 angles[2] = { RIGHT_ARM[lying], LEFT_ARM[lying] };
		for (int i = 0; i < 2; i++) {
			float side = i == 0 ? 1.0 : -1.0;
			vec3 upper = vec3(-0.15 * LYING[lying], -cos(angles[i].x), sin(angles[i].x) * side);
			vec3 lower = vec3(-0.25 * LYING[lying], -cos(angles[i].y), sin(angles[i].y) * side);
			if (LYING[lying] == 0.0) {
				upper = vec3(sin(angles[i].x), -cos(angles[i].x), 0.1 * side);
				lower = vec3(sin(angles[i].y), -cos(angles[i].y), -0.1 * side);
			}
			hands[i] = mix(hands[i], shoulders[i] + upper * UPPER_ARM + lower * FOREARM, fallen);
			poles[i] = mix(poles[i], upper, fallen);
		}
		// Die Waffe rutscht aus den Händen und liegt flach neben ihm. Beim Liegen zeigt x nach oben
		// oder unten, der Boden ist also eine Ebene mit festem x.
		vec3 drop = DROPPED[lying];
		float c = cos(drop.z), s = sin(drop.z);
		bool on_flank = LYING[lying] == 0.0;
		vec3 ahead = on_flank ? vec3(s, c, 0.0) : vec3(0.0, c, s);
		vec3 above = on_flank ? vec3(c, -s, 0.0) : vec3(0.0, -s, c);
		ahead = normalize(mix(weapon[0], ahead, fallen));
		above = mix(weapon[1], above, fallen);
		above = normalize(above - ahead * dot(above, ahead));
		weapon = mat3(ahead, above, cross(ahead, above));
		at_grip = mix(at_grip, on_flank ? vec3(drop.x, drop.y, 0.22) : vec3(-0.15 * LYING[lying], drop.y, drop.x), fallen);
	}
	if (bone >= 13) {
		vec3 origin = at_grip;
		if (bone == 14) {
			origin = at_grip + weapon * MAGAZINE;
			if (is_changing) {
				origin = hands[1] + weapon * vec3(0.0, 0.12, 0.0);
			}
		}
		at = origin + weapon * at;
		normal = weapon * normal;
		return;
	}
	int arm = bone == 9 || bone == 11 ? 0 : 1;
	vec3 hand = hands[arm];
	vec3 bend = elbow(shoulders[arm], hand, poles[arm]);
	mat3 turn;
	if (bone <= 10) {
		turn = along_limb(shoulders[arm], bend, vec3(1.0, 0.0, 0.0) + chest[1] * 0.3);
		at = shoulders[arm] + turn * at;
	} else {
		turn = along_limb(bend, hand, weapon[1]);
		at = bend + turn * at;
	}
	normal = turn * normal;
}

void vertex() {
	int index = INSTANCE_ID;
	int bone = int(UV.x + 0.5);
	place = VERTEX + vec3(UV.x * 0.37 + float(index) * 0.13);
	tone = 0.88 + 0.24 * random(float(index), 8.0);
	complexion = random(float(index), 9.0);
	if (((int(UV2.x + 0.5) >> index) & 1) == 0) {
		VERTEX = vec3(0.0);
	} else {
		pose(INSTANCE_CUSTOM, index, bone, VERTEX, NORMAL);
	}
}

void fragment() {
	vec3 color = COLOR.rgb;
	if (COLOR.a < 0.25) {
		color = team;
	} else if (COLOR.a < 0.62) {
		vec4 camo = texture(noise_map, (place.xy + place.zy) / 0.6);
		vec3 cloth = mix(base, second, smoothstep(0.49, 0.51, camo.r));
		cloth = mix(cloth, third, smoothstep(0.6, 0.62, camo.g));
		color = mix(cloth, camo_color.rgb, camo_color.a * smoothstep(0.6, 0.5, camo.b)) * COLOR.rgb;
		// Falten im Stoff
		color *= 0.82 + 0.36 * texture(noise_map, vec2(place.x + place.z, place.y * 0.6) * 2.3).b;
	} else if (COLOR.a < 0.85) {
		color *= mix(vec3(0.45, 0.4, 0.38), vec3(1.25, 1.22, 1.2), smoothstep(0.0, 0.6, complexion));
	}
	ALBEDO = color * tone;
	ROUGHNESS = 0.92;
	SPECULAR = 0.25;
	EMISSION = COLOR.a < 0.25 ? team * 0.25 : vec3(0.0);
}
