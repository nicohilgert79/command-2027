// SPDX-License-Identifier: GPL-3.0-or-later
// Nebel des Krieges: dunkelt das fertige Bild ab, je nachdem, welches Stück Boden hinter einem
// Bildpunkt liegt. So verschwinden Gelände, Felsen, Bäume und Gebäude gleichmäßig.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled, shadows_disabled, fog_disabled;

uniform vec2 map_size;
// Helligkeit jeder Zelle
uniform sampler2D light : filter_linear, repeat_disable;
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec3 tint : source_color = vec3(0.035, 0.045, 0.06);
// So deutlich scheint unerkundetes Gelände durch.
uniform float faint = 0.07;

void vertex() {
	// Das Rechteck füllt immer den ganzen Bildschirm.
	POSITION = vec4(VERTEX.xy, 0.5, 1.0);
}

// Kubische B-Splines statt linearer Übergänge, sonst sähe man die Zellen.
float smooth_light(vec2 uv) {
	vec2 size = vec2(textureSize(light, 0));
	vec2 at = uv * size - 0.5;
	vec2 f = fract(at);
	at -= f;
	vec2 g = 1.0 - f;
	vec2 w0 = g * g * g / 6.0;
	vec2 w1 = (4.0 - 6.0 * f * f + 3.0 * f * f * f) / 6.0;
	vec2 w3 = f * f * f / 6.0;
	vec2 w2 = 1.0 - w0 - w1 - w3;
	vec2 low = w0 + w1;
	vec2 high = w2 + w3;
	vec2 a = (at - 0.5 + w1 / low) / size;
	vec2 b = (at + 1.5 + w3 / high) / size;
	return low.y * (low.x * texture(light, a).r + high.x * texture(light, vec2(b.x, a.y)).r)
		+ high.y * (low.x * texture(light, vec2(a.x, b.y)).r + high.x * texture(light, b).r);
}

void fragment() {
	float depth = texture(depth_texture, SCREEN_UV).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	// OpenGL rechnet die Tiefe von -1 bis 1.
	depth = depth * 2.0 - 1.0;
#endif
	vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	vec3 world = (INV_VIEW_MATRIX * vec4(view.xyz / view.w, 1.0)).xyz;
	float seen = smooth_light(world.xz / map_size);
	ALBEDO = tint;
	ALPHA = 1.0 - max(seen, faint);
}
