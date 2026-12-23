# SPDX-License-Identifier: GPL-3.0-or-later
class_name GroundInfo
extends PanelContainer
## Zeigt, was der Boden unter der Maus für die ausgewählte Einheit bedeutet.

const WIDTH := 282.0

var _shown := {}
var _label := RichTextLabel.new()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.custom_minimum_size.x = WIDTH
	_label.bbcode_enabled = true
	_label.fit_content = true
	_label.scroll_active = false
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_font_override("bold_font", ActionButton.BOLD)
	_label.add_theme_font_size_override("normal_font_size", 15)
	_label.add_theme_font_size_override("bold_font_size", 17)
	add_child(_label)
	hide()


## `ground` stammt aus `RtsSimulation.ground_at` und ist auf offenem Boden leer. `who` ist der Name
## der Einheit, für die es gilt, oder leer.
func show_ground(ground: Dictionary, who := "") -> void:
	visible = not ground.is_empty()
	if ground == _shown or ground.is_empty():
		return
	_shown = ground
	var lines := PackedStringArray(["[b]%s[/b]" % ground.name])
	if who:
		lines[0] += "  [color=#a9b5a6]%s[/color]" % who
		if ground.conceals:
			lines.append("[color=#a6e18f]Getarnt bis zum Schuss oder bis jemand nahe kommt[/color]")
		for name: String in ground.effects:
			var value: int = ground.effects[name]
			lines.append("[color=%s]%s%d %%[/color]  %s" % ["#a6e18f" if value > 0 else "#ff8a70", "+" if value > 0 else "−", absi(value), name])
	else:
		lines.append("[color=#c4cdc1]%s[/color]" % ground.text)
	_label.text = "\n".join(lines)
	# Erst nach dem Umbruch schrumpft das Feld wieder auf seinen Inhalt.
	reset_size.call_deferred()
