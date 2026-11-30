class_name NetworkOverlayTuning
extends Resource
## Numbers of the connected/not-connected overlay on the network base layer: which palette roles the base
## elements use, how much brighter a connected one is, and how far a not-connected one dims.

## Palette roles of the base colours.
@export var line_swatch: StringName = &"light_infra_amber"
@export var junction_swatch: StringName = &"light_infra_amber"
@export var site_swatch: StringName = &"light_infra_yellow"
## Colour multiplier of an element on the sub's subnetwork (brighter than base, same hue).
@export_range(1.0, 4.0, 0.05) var connected_factor: float = 1.6
## Colour multiplier of an element not on it (about 40% of base).
@export_range(0.0, 1.0, 0.01) var not_connected_factor: float = 0.4


func base_color(swatch: StringName) -> Color:
	return Palette.main().color(swatch)


func connected_color(base: Color) -> Color:
	return Color(base.r * connected_factor, base.g * connected_factor, base.b * connected_factor, base.a)


func not_connected_color(base: Color) -> Color:
	return Color(base.r * not_connected_factor, base.g * not_connected_factor, base.b * not_connected_factor, base.a)
