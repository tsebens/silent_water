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


## Packets travelling the connected lines, and junction flashes on arrival.
## Packet speed range (display metres per second); each line gets a speed in it.
@export_range(0.1, 10.0, 0.1) var packet_speed_min: float = 2.0
@export_range(0.1, 10.0, 0.1) var packet_speed_max: float = 4.0
## Packets a wave puts on each line.
@export_range(1, 8, 1) var packets_per_line: int = 3
## Gap between a line's packets (display metres), drawn per packet between these.
@export_range(0.0, 1.0, 0.005) var packet_spacing_min: float = 0.03
@export_range(0.0, 1.0, 0.005) var packet_spacing_max: float = 0.09
## Extra delay before a line's first packet (display metres), at most this much, per line.
@export_range(0.0, 1.0, 0.005) var packet_start_offset_max: float = 0.05
## Seconds between waves leaving the sub's junction, and how much each interval may vary (fraction).
@export_range(0.2, 30.0, 0.1) var wave_interval: float = 3.0
@export_range(0.0, 0.9, 0.05) var wave_jitter: float = 0.4
## Packet edge length (display metres) and its palette role.
@export_range(0.001, 0.1, 0.001) var packet_size: float = 0.01
@export var packet_swatch: StringName = &"light_infra_yellow"
## Junction flash length (s) and colour multiplier over the connected colour.
@export_range(0.05, 3.0, 0.05) var flash_duration: float = 0.3
@export_range(1.0, 6.0, 0.05) var flash_factor: float = 2.2


func packet_color() -> Color:
	var c: Color = Palette.main().color(packet_swatch)
	return Color(c.r * connected_factor, c.g * connected_factor, c.b * connected_factor, c.a)


func flash_color(connected: Color) -> Color:
	return Color(connected.r * flash_factor, connected.g * flash_factor, connected.b * flash_factor, connected.a)
