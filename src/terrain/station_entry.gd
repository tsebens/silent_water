class_name StationEntry
extends Resource
## One station's needs of the ground. The terrain never knows what a station is: it sees an id, a depth band,
## a footprint and the most relief its ground may have.
##
## Two kinds of site (docs/station_generation.md, "Meeting the ground"):
## - **Levelled** (the default): the relief limit holds over the whole footprint, and the detail terrain levels a pad
##   over all of it.
## - **Loose** (a generated compound, M32.4): a wide footprint that asks for features, not flatness. The relief limit
##   holds only over a small [member core_m] at its centre, enough for the compound's fallback structure to stand.
##   The terrain levels nothing; small pads are stamped after siting, from the station program.

@export var id: StringName = &""
## Depth band as (deep, shallow) world y.
@export var depth_band: Vector2 = Vector2(-300.0, -100.0)
## Footprint radius (m).
@export var footprint_m: float = 20.0
## Greatest height range allowed inside the footprint, or inside the core when [member core_m] is set (m).
@export var max_relief_m: float = 8.0
## Radius (m) of the core the relief limit holds over; 0 holds it over the whole footprint.
@export var core_m: float = 0.0
## True: the detail terrain levels a pad over the whole footprint. False for a loose site.
@export var levels_footprint: bool = true
@export var attractors: Array[FeatureAttractor] = []


## True when the band is ordered (deep <= shallow) and the sizes are positive, with any core inside the footprint.
func is_valid() -> bool:
	return id != &"" and depth_band.x <= depth_band.y and footprint_m > 0.0 and max_relief_m > 0.0 \
			and core_m >= 0.0 and core_m <= footprint_m


## Radius (m) the relief limit holds over.
func relief_radius_m() -> float:
	return core_m if core_m > 0.0 else footprint_m


## Radius in grid cells of the disc of nodes whose range the relief test reads, at least one cell. A core reaches one
## cell further, so it holds every node a bilinear sample inside the core can read: the ground there stays inside the
## limit wherever it is sampled.
func relief_cells(cell_m: float) -> int:
	if core_m > 0.0:
		return int(ceil(core_m / cell_m)) + 1
	return maxi(int(round(footprint_m / cell_m)), 1)


## "8 m relief over a 20 m footprint", or "12 m relief over a 15 m core" for a loose site: for gate reasons.
func relief_text() -> String:
	if core_m > 0.0:
		return "%.0f m relief over a %.0f m core" % [max_relief_m, core_m]
	return "%.0f m relief over a %.0f m footprint" % [max_relief_m, footprint_m]
