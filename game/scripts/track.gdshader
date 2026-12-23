// SPDX-License-Identifier: GPL-3.0-or-later
// Gleiskette: Die Glieder entstehen aus der Texturkoordinate und wandern mit der Fahrt.
shader_type spatial;

uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
uniform float link = 0.17;

global uniform vec4 mud_color : source_color;
// Zurückgelegter Weg in Metern
instance uniform float travel : instance_index(1) = 0.0;
instance uniform float soot : instance_index(0) = 0.0;

void fragment() {
	float along = (UV.x + travel) / link;
	float part = fract(along);
	float gap = smoothstep(0.0, 0.1, part) * smoothstep(1.0, 0.9, part);
	bool outside = UV.y <= 1.0;
	// Zwei Gummipolster je Glied, dazwischen Stahl und Führungszähne
	float pads = smoothstep(0.1, 0.14, UV.y) * smoothstep(0.46, 0.42, UV.y)
		+ smoothstep(0.54, 0.58, UV.y) * smoothstep(0.9, 0.86, UV.y);
	pads *= smoothstep(0.18, 0.26, part) * smoothstep(0.84, 0.76, part);
	if (!outside) {
		pads = 0.0;
	}
	vec4 grain = texture(noise_map, vec2(UV.x + travel, UV.y * 0.6) / 1.4);
	vec3 steel = vec3(0.13, 0.115, 0.1) * (0.6 + 0.8 * grain.b);
	vec3 color = mix(steel, vec3(0.045), pads);
	color = mix(color, mud_color.rgb * 0.55, smoothstep(0.42, 0.75, grain.r) * (1.0 - pads * 0.6) * 0.8);
	color *= mix(0.2, 1.0, gap);
	ALBEDO = mix(color, vec3(0.02), soot * 0.8);
	ROUGHNESS = mix(0.6, 0.95, pads);
	METALLIC = 0.35 * (1.0 - pads);
	SPECULAR = 0.4;
}
