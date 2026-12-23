// SPDX-License-Identifier: GPL-3.0-or-later
// Übersichtskarte, abgedunkelt durch denselben Nebel wie das Schlachtfeld.
shader_type canvas_item;

uniform sampler2D light : filter_linear, repeat_disable;

void fragment() {
	COLOR = vec4(texture(TEXTURE, UV).rgb * max(texture(light, UV).r, 0.12), 1.0);
}
