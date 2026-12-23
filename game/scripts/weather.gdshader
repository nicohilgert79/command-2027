// SPDX-License-Identifier: GPL-3.0-or-later
// Schneeflocken und Sandschleier. Die Teilchen füllen einen Quader um den Blickpunkt der Kamera
// und tauchen auf der anderen Seite wieder auf, wenn sie ihn verlassen.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec3 focus;
uniform vec3 box = vec3(110.0, 40.0, 90.0);
uniform vec3 drift = vec3(1.5, -3.0, 0.8);
uniform vec2 extent = vec2(0.1);
uniform vec4 tint : source_color = vec4(1.0);
uniform sampler2D picture : source_color, filter_linear_mipmap, repeat_disable;
uniform bool has_picture = false;

varying float strength;

void vertex() {
	vec3 dice = INSTANCE_CUSTOM.xyz;
	vec3 at = dice * box + drift * TIME * (0.7 + 0.6 * INSTANCE_CUSTOM.w);
	at.xz += sin(TIME * vec2(0.9, 0.7) + dice.zx * 40.0) * 0.6;
	vec3 inside = mod(at - focus + box / 2.0, box) - box / 2.0;
	vec3 share = abs(inside) / (box / 2.0);
	strength = (1.0 - smoothstep(0.7, 1.0, max(share.x, share.z))) * (1.0 - smoothstep(0.8, 1.0, share.y));
	vec2 grown = VERTEX.xy * extent * (0.6 + 0.8 * dice.y);
	vec3 world = focus + inside + INV_VIEW_MATRIX[0].xyz * grown.x + INV_VIEW_MATRIX[1].xyz * grown.y;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(world, 1.0)).xyz;
}

void fragment() {
	float round = 1.0 - smoothstep(0.25, 1.0, length(UV * 2.0 - 1.0));
	ALBEDO = tint.rgb;
	ALPHA = tint.a * strength * (has_picture ? texture(picture, UV).a * round : round);
}
