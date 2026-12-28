// SPDX-License-Identifier: GPL-3.0-or-later
// Oberfläche von Gebäuden: Treffer reißen Löcher, durch die man ins Innere sieht, dazu Ruß. Deshalb
// zeichnet sie auch die Rückseiten.
shader_type spatial;
render_mode cull_disabled;

#define DAMAGE
#include "res://scripts/surface.gdshaderinc"
