class_name StationEntry
extends Resource
## One station's needs of the ground. The terrain never knows what a station is: it sees an id, a depth band,
## a footprint and the most relief a levelled pad can absorb.

@export var id: StringName = &""
## Depth band as (deep, shallow) world y.
@export var depth_band: Vector2 = Vector2(-300.0, -100.0)
## Pad footprint radius (m).
@export var footprint_m: float = 20.0
## Greatest height range allowed inside the footprint (m).
@export var max_relief_m: float = 8.0
@export var attractors: Array[FeatureAttractor] = []


## True when the band is ordered (deep <= shallow) and the sizes are positive.
func is_valid() -> bool:
	return id != &"" and depth_band.x <= depth_band.y and footprint_m > 0.0 and max_relief_m > 0.0
