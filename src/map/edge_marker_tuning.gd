class_name EdgeMarkerTuning
extends Resource
## Numbers of the off-map markers on the holograms ([EdgeMarker]).

## Display metres from the outline, along the ray from the centre, to the marker's centre.
@export var offset_m: float = 0.025
## Chevron length (point to tail) and width, display metres at the default marker size.
@export var glyph_length_m: float = 0.022
@export var glyph_width_m: float = 0.022
## Fraction of the pin's usual brightness an edge marker has.
@export_range(0.0, 1.0, 0.05) var dim: float = 0.55
## Fraction of the relief's marker room ([constant HoloMap.RELIEF_MARGIN]) it floats above the relief.
@export_range(0.0, 1.0, 0.05) var lift: float = 0.5
