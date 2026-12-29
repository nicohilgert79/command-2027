// SPDX-License-Identifier: GPL-3.0-or-later
// Nebel des Krieges: dunkelt das fertige Bild ab, je nachdem, welches Stück Boden hinter einem
// Bildpunkt liegt. So verschwinden Gelände, Felsen, Bäume und Gebäude gleichmäßig. Auch das Land
// jenseits der Karte ist dunkler, damit man ihren Rand erkennt.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled, shadows_disabled, fog_disabled;

uniform vec2 map_size;
// Helligkeit jeder Zelle
uniform sampler2D light : filter_linear, repeat_disable;
uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec3 tint : source_color = vec3(0.035, 0.045, 0.06);
// So deutlich scheint unerkundetes Gelände durch.
uniform float faint = 0.07;
// So weit reicht die Landschaft über die Karte hinaus.
uniform float margin = 200.0;
uniform vec3 border : source_color = vec3(0.95, 0.8, 0.5);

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
	bool is_sky = depth <= 0.0;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	// OpenGL rechnet die Tiefe von -1 bis 1.
	depth = depth * 2.0 - 1.0;
#endif
	vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	vec3 world = (INV_VIEW_MATRIX * vec4(view.xyz / view.w, 1.0)).xyz;
	float seen = max(smooth_light(world.xz / map_size), faint);
	// Abstand zum Kartenrand, außerhalb positiv
	vec2 beyond = abs(world.xz - map_size * 0.5) - map_size * 0.5;
	float outside = max(beyond.x, beyond.y);
	seen *= mix(1.0, 0.55, smoothstep(0.0, 5.0, outside));
	// Wo die Landschaft aufhört, ist es schon dunkel.
	seen *= 1.0 - smoothstep(margin - 70.0, margin - 8.0, outside);
	// Gestrichelte Grenze, auch weit herausgezoomt noch gut einen Bildpunkt breit
	float along = beyond.x > beyond.y ? world.z : world.x;
	float width = max(0.22, fwidth(outside) * 0.8);
	float line = 1.0 - smoothstep(width, width * 1.8, abs(outside));
	line *= smoothstep(0.42, 0.5, abs(fract(along / 6.0) - 0.5) + 0.22) * step(max(beyond.x, beyond.y), 1.0);
	line *= 0.6 * step(abs(world.y), 60.0);
	ALBEDO = mix(tint, border, line);
	// Von oben ist hinter der Landschaft nichts mehr zu sehen, eine Drohne sieht den Himmel. Ihrer Kamera
	// fehlt dafür die Ebene 20.
	bool is_drone = (CAMERA_VISIBLE_LAYERS & (1u << 19u)) == 0u;
	ALPHA = is_sky && is_drone ? 0.0 : max(1.0 - seen, line);
}
