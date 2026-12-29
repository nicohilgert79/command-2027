// SPDX-License-Identifier: GPL-3.0-or-later
// Bild einer Drohnenkamera: Zeilen, Rauschen, dunkle Ecken. Mit `loss` von 0 bis 1 reißt es ab.
shader_type canvas_item;

uniform float loss = 0.0;

float noise(vec2 at) {
	return fract(sin(dot(at, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 grid = floor(UV * vec2(320.0, 180.0));
	float tick = floor(TIME * 24.0);
	// Einzelne Zeilen springen zur Seite, bei schwacher Verbindung immer mehr.
	float row = noise(vec2(grid.y, tick));
	float tear = step(0.985 - loss * 0.75, row) * (row - 0.5) * (0.05 + loss * 0.5);
	vec3 picture = texture(TEXTURE, vec2(fract(UV.x + tear), UV.y)).rgb;
	float grey = dot(picture, vec3(0.3, 0.59, 0.11));
	picture = mix(picture, vec3(grey), 0.4) * vec3(1.3, 1.42, 1.31);
	picture = mix(picture, vec3(noise(grid + tick)), 0.06 + loss * 0.9);
	picture *= 0.93 + 0.07 * step(0.5, fract(UV.y * 90.0));
	picture *= 1.0 - 0.85 * dot(UV - 0.5, UV - 0.5);
	COLOR = vec4(picture, 1.0);
}
