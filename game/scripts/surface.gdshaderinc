// SPDX-License-Identifier: GPL-3.0-or-later
// Fotografierte Oberfläche für Felsen, Stämme und Bauten, von drei Seiten aufgetragen. So brauchen
// die erzeugten Körper keine Texturkoordinaten. Mit `DAMAGE` zeigt sie auch Schäden an Gebäuden.

uniform sampler2D color_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_map : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_map : filter_linear_mipmap, repeat_enable;
uniform vec3 tint : source_color = vec3(1.0);
// So stark ersetzt `tint` die Farbe der Vorlage: 0 multipliziert nur, 1 nimmt nur ihre Helligkeit.
uniform float repaint = 0.0;
uniform float size = 3.0;
uniform float bump = 1.0;
uniform float metal = 0.0;
uniform float grime = 0.5;
// Mindestens so rau, damit Gras und Erde in der Sonne nicht glänzen
uniform float dull = 0.0;
// Moos, Sand oder Schnee auf allem, was nach oben zeigt
uniform vec4 cover : source_color = vec4(0.0);
// Dasselbe aus der Landschaft, für alles ohne eigenen Belag
global uniform vec4 weather_cover;
#ifdef DAMAGE
// Abstand der Rippen von Trapezblech, 0 ist glatt.
uniform float ribs = 0.0;
// Tarnnetz mit so vielen Lücken von 0 bis 1 und Flecken in dieser zweiten Farbe
uniform float gaps = 0.0;
uniform vec3 second : source_color = vec3(0.0);
#endif

varying vec3 place;
varying vec3 facing;
varying vec3 world;
#ifdef DAMAGE
varying float solid;
#include "res://scripts/damage.gdshaderinc"
#endif

void vertex() {
	// Mit der Größe der Kopie, aber ohne ihre Drehung, damit nichts verzerrt.
	vec3 stretch = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	place = VERTEX * stretch;
	facing = NORMAL;
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
#ifdef DAMAGE
	solid = COLOR.b;
#endif
}

void fragment() {
#ifdef DAMAGE
	float rim = rim_of(place, texture(noise_map, vec2(place.x + place.z * 0.7, place.y) / 5.0).g, solid);
	if (rim < 0.0) {
		discard;
	}
	float weave = 0.0;
	if (gaps > 0.0) {
		weave = texture(noise_map, (place.xz + place.y) / 2.1).g;
		if (texture(noise_map, (place.xz - place.y) / 1.15).r > 1.0 - gaps) {
			discard;
		}
	}
#endif
	vec3 side = pow(abs(normalize(facing)), vec3(6.0));
	side /= side.x + side.y + side.z;
	vec3 at = place / size;
	vec4 color = texture(color_map, at.zy) * side.x + texture(color_map, at.xz) * side.y
		+ texture(color_map, at.xy) * side.z;
	vec4 nx = texture(normal_map, at.zy);
	vec4 ny = texture(normal_map, at.xz);
	vec4 nz = texture(normal_map, at.xy);
	vec4 detail = nx * side.x + ny * side.y + nz * side.z;
	vec3 lean = vec3(0.0, nx.y * 2.0 - 1.0, nx.x * 2.0 - 1.0) * side.x
		+ vec3(ny.x * 2.0 - 1.0, 0.0, 1.0 - ny.y * 2.0) * side.y
		+ vec3(nz.xy * 2.0 - 1.0, 0.0) * side.z;
	vec3 normal = normalize(facing + lean * bump);
#ifdef DAMAGE
	float groove = 0.0;
	if (ribs > 0.0) {
		// Die Rippen laufen die Wand hinunter und das Dach hinab. Aus der Ferne verschwimmen sie.
		bool along_z = abs(facing.x) > abs(facing.z);
		float run = (along_z ? place.z : place.x) / ribs;
		float sharp = 1.0 - smoothstep(0.2, 0.55, fwidth(run));
		normal = normalize(normal + (along_z ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0)) * cos(run * TAU) * 0.45 * sharp);
		groove = (0.5 - 0.5 * sin(run * TAU)) * sharp;
	}
#endif

	float light = dot(color.rgb, vec3(0.3, 0.55, 0.15));
	vec3 albedo = mix(color.rgb * tint, tint * (0.45 + light * 1.4), repaint);
#ifdef DAMAGE
	albedo *= 1.0 - 0.2 * groove;
	if (gaps > 0.0) {
		albedo = mix(albedo, second, smoothstep(0.48, 0.52, weave));
	}
#endif
	// Schmutz läuft in Bahnen herunter und sammelt sich am Boden.
	vec4 noise = texture(noise_map, vec2(world.x + world.z, world.y * 0.12) / 9.0);
	float dirt = smoothstep(0.42, 0.75, noise.r) * 0.45 * (1.0 - 0.75 * side.y) + smoothstep(1.6, 0.0, place.y) * 0.4;
	albedo *= 1.0 - grime * dirt;
	vec3 up = normalize(MODEL_NORMAL_MATRIX * normal);
	vec4 top = cover.a > 0.0 ? cover : weather_cover;
	float lying = top.a * smoothstep(0.45, 0.8, up.y + (texture(noise_map, world.xz / 6.0).g - 0.5) * 0.9);
	// Unter Staub verblasst die Farbe, sonst würde Sand auf Blau lila.
	albedo = mix(albedo, vec3(dot(albedo, vec3(0.3, 0.55, 0.15))), min(lying * 1.8, 1.0));
	albedo = mix(albedo, top.rgb * (0.7 + light * 0.6), lying);

#ifdef DAMAGE
	float burnt = 0.0;
	if (!FRONT_FACING) {
		// Durch ein Loch sieht man ins ausgebrannte Innere: Decken, Stützen, sonst Dunkel.
		vec3 bay = abs(fract(place / vec3(3.4, 3.0, 3.4)) - 0.5);
		float frame = max(smoothstep(0.43, 0.46, bay.y), max(smoothstep(0.44, 0.47, bay.x) * side.z, smoothstep(0.44, 0.47, bay.z) * side.x));
		albedo = vec3(0.035, 0.032, 0.03) * (0.5 + light) + vec3(0.09, 0.085, 0.08) * frame;
		normal = -normal;
		burnt = 1.0;
		lying = 0.0;
	} else if (soot > 0.0 || rim < 2.0) {
		float patches = texture(noise_map, vec2(place.x + place.z, place.y) / 11.0).g;
		burnt = smoothstep(0.15, 0.9, soot * 1.35 + (patches - 0.6) * 1.5 * (1.0 - soot) + smoothstep(1.7, 0.0, rim) * 0.85);
		// Frisch gebrochener Rand
		float broken = smoothstep(0.16, 0.05, rim);
		albedo = mix(albedo, vec3(0.02, 0.018, 0.017) + 0.03 * light, burnt * 0.93);
		albedo = mix(albedo, vec3(0.3, 0.27, 0.24) * (0.4 + light), broken * clamp(1.0 - soot * 1.4, 0.0, 1.0));
	}
#endif
	NORMAL = normalize((VIEW_MATRIX * vec4(MODEL_NORMAL_MATRIX * normal, 0.0)).xyz);
	ALBEDO = albedo;
	ROUGHNESS = max(mix(detail.z, 0.95, lying), dull);
	METALLIC = metal * (1.0 - lying);
#ifdef DAMAGE
	ROUGHNESS = mix(ROUGHNESS, 0.97, burnt);
	METALLIC *= 1.0 - burnt;
#endif
	SPECULAR = 0.35;
	AO = detail.a;
	AO_LIGHT_AFFECT = 0.3;
}
