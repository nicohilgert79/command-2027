// SPDX-License-Identifier: GPL-3.0-or-later
// Rauch, Staub und Feuer aus gerechneten Bildfolgen (art/fluid). Belegung der Lage:
//   x: Geschwindigkeit    y: Größe am Anfang, am Ende, Lebensdauer
//   z: Luftwiderstand, Auftrieb, Entstehungszeit    Ursprung: Ort
// Farbe: Ton des Rauchs, im Alphakanal die Deckkraft.
shader_type spatial;
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, skip_vertex_transform;

// 8 mal 8 Bilder: Rot beleuchteter Rauch, Grün Glut, Blau Gegenlicht
uniform sampler2D sheet : filter_linear_mipmap, repeat_disable;
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;
uniform float now;
// Bilder, die während der Lebensdauer ablaufen
uniform float first_frame = 0.0;
uniform float last_frame = 63.0;
// Durchläufe je Sekunde für Schleifen, 0: einmal über die Lebensdauer
uniform float loop = 0.0;
// 0.5: das Bild steht mit der Unterkante am Ort, 0: der Ort ist die Mitte
uniform float foot = 0.0;
uniform float heat = 0.0;
// So stark glüht der Rauch selbst, solange er jung ist, für Mündungsfeuer und Blitze.
uniform float ember = 0.0;
uniform vec3 sun : source_color = vec3(1.0, 0.95, 0.86);
uniform vec3 shade : source_color = vec3(0.44, 0.45, 0.46);
uniform vec2 wind = vec2(0.7, 0.25);

varying flat float share;
varying flat float frame;
varying flat float strength;
varying vec4 tone;
varying float depth_here;

void vertex() {
	float life = MODEL_MATRIX[1].z;
	float born = MODEL_MATRIX[2].z;
	float age = now - born;
	vec3 start = MODEL_MATRIX[3].xyz;
	float chance = fract(sin(dot(start.xz + born, vec2(12.9898, 78.233))) * 43758.5453);
	share = life > 0.0 ? age / life : 2.0;
	tone = COLOR;
	if (share < 0.0 || share >= 1.0) {
		POSITION = vec4(3.0, 3.0, 3.0, 1.0);
	} else {
		float drag = max(MODEL_MATRIX[2].x, 0.001);
		vec3 at = start + MODEL_MATRIX[0].xyz * (1.0 - exp(-drag * age)) / drag;
		at.y += MODEL_MATRIX[2].y * age;
		at.xz += wind * age * (0.4 + 0.6 * share) * (1.0 - foot * 1.6);
		float size = mix(MODEL_MATRIX[1].x, MODEL_MATRIX[1].y, 1.0 - pow(1.0 - share, 2.2));
		vec2 corner = UV - vec2(0.5, 1.0 - 0.5 * (1.0 - foot * 2.0));
		corner.y = -corner.y;
		if (chance > 0.5) {
			corner.x = -corner.x;
		}
		float turn = foot > 0.0 ? 0.0 : chance * 40.0 + (chance - 0.5) * age * 0.7;
		corner = mat2(vec2(cos(turn), sin(turn)), vec2(-sin(turn), cos(turn))) * corner * size;
		vec3 middle = (VIEW_MATRIX * vec4(at, 1.0)).xyz;
		// Etwas zur Kamera gezogen, damit der Boden das Bild nicht anschneidet
		VERTEX = middle + vec3(corner, 0.0) - normalize(middle) * size * 0.3 * foot * 2.0;
		depth_here = VERTEX.z;
		POSITION = PROJECTION_MATRIX * vec4(VERTEX, 1.0);
		frame = loop > 0.0 ? fract(chance + age * loop) * 64.0 : mix(first_frame, last_frame, share);
	}
	strength = foot > 0.0 && loop == 0.0 ? 1.0 - smoothstep(0.55, 1.0, share)
		: smoothstep(0.0, 0.1, share) * (1.0 - smoothstep(0.5, 1.0, share));
}

vec4 picture(float index, vec2 uv) {
	index = mod(floor(index), 64.0);
	// Ein halber Bildpunkt Abstand, damit nichts vom Nachbarbild hereinblutet
	vec2 inner = clamp(uv, 0.008, 0.992);
	return textureLod(sheet, (vec2(mod(index, 8.0), floor(index / 8.0)) + inner) / 8.0, 0.0);
}

void fragment() {
	vec4 smoke = mix(picture(frame, UV), picture(frame + 1.0, UV), fract(frame));
	// Zu den Rändern hin auslaufen lassen, unten weicher, damit Feuer nicht wie abgeschnitten steht
	vec2 rim = smoothstep(vec2(0.0), vec2(0.05), UV) * smoothstep(vec2(1.0), vec2(0.95), UV);
	float inside = rim.x * rim.y * (foot > 0.0 ? smoothstep(1.0, 0.86, UV.y + 0.1 * abs(UV.x - 0.5)) : 1.0);
	smoke.ga *= inside;
	float depth = texture(depth_texture, SCREEN_UV).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	depth = depth * 2.0 - 1.0;
#endif
	vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	float soft = clamp((depth_here - behind.z / behind.w) / 1.2, 0.0, 1.0);
	float cover = (1.0 - pow(1.0 - smoke.a, 2.4)) * tone.a * strength * soft;
	vec3 body = tone.rgb * (shade * (0.45 + 0.55 * smoke.b) + sun * smoke.r * 0.95);
	float glow = smoke.g * heat + smoke.a * (0.4 + smoke.r) * ember * (1.0 - share) * (1.0 - share);
	// Glut wird mit der Hitze erst dunkelorange, dann gelb, dann weiß.
	glow *= loop > 0.0 ? 1.0 : mix(1.15, 0.3, smoothstep(0.2, 0.75, share));
	vec3 fire = vec3(2.1 * pow(glow, 1.5), 1.1 * pow(glow, 1.75), 0.42 * pow(glow, 3.0)) * 1.9;
	ALBEDO = body * cover + fire * strength * soft;
	ALPHA = clamp(cover, 0.0, 1.0);
}
