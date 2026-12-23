// SPDX-License-Identifier: GPL-3.0-or-later
// Trümmer und Erdbrocken auf Wurfbahnen. Sie bleiben liegen, wo sie den Boden treffen. Belegung:
//   x: Geschwindigkeit    y: Größe, Lebensdauer, Entstehungszeit
//   z: Höhe des Bodens, Drehungen je Sekunde, Glut    Ursprung: Ort
shader_type spatial;

uniform float now;
const float GRAVITY = 13.0;

varying vec3 tone;
varying float glow;

void vertex() {
	float size = MODEL_MATRIX[1].x;
	float life = MODEL_MATRIX[1].y;
	float age = now - MODEL_MATRIX[1].z;
	vec3 speed = MODEL_MATRIX[0].xyz;
	vec3 start = MODEL_MATRIX[3].xyz;
	float chance = fract(sin(dot(start.xz + speed.xz, vec2(12.9898, 78.233))) * 43758.5453);
	float fall = max(start.y - MODEL_MATRIX[2].x, 0.0);
	float landing = (speed.y + sqrt(speed.y * speed.y + 2.0 * GRAVITY * fall)) / GRAVITY;
	float flying = min(age, landing);
	vec3 at = start + speed * flying - vec3(0.0, 0.5 * GRAVITY * flying * flying, 0.0);
	float turn = flying * MODEL_MATRIX[2].y * 6.28 + chance * 6.28;
	vec3 axis = normalize(vec3(chance - 0.5, 0.35, fract(chance * 7.0) - 0.5));
	vec3 p = VERTEX * vec3(1.0, 0.45 + 0.5 * fract(chance * 13.0), 0.6 + 0.6 * fract(chance * 31.0)) * size;
	p = p * cos(turn) + cross(axis, p) * sin(turn) + axis * dot(axis, p) * (1.0 - cos(turn));
	if (life <= 0.0 || age < 0.0 || age > life) {
		p = vec3(0.0);
		at = vec3(0.0, -100.0, 0.0);
	}
	p *= 1.0 - smoothstep(0.85, 1.0, age / max(life, 0.01));
	vec3 n = NORMAL * cos(turn) + cross(axis, NORMAL) * sin(turn) + axis * dot(axis, NORMAL) * (1.0 - cos(turn));
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(at + p, 1.0);
	VERTEX = (inverse(MODELVIEW_MATRIX) * (VIEW_MATRIX * vec4(at + p, 1.0))).xyz;
	NORMAL = n;
	tone = COLOR.rgb;
	glow = MODEL_MATRIX[2].z * exp(-age * 2.4);
}

void fragment() {
	NORMAL = normalize(cross(dFdy(VERTEX), dFdx(VERTEX)));
	ALBEDO = tone;
	ROUGHNESS = 0.9;
	EMISSION = vec3(1.6, 0.42, 0.06) * glow;
}
