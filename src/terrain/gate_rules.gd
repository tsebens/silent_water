class_name GateRules
extends Resource
## Placement and the viability gates (stages 2, 6 and 7).

## Candidate cells keep this far from the map edge.
@export var candidate_edge_margin_m: float = 220.0
@export var min_separation_m: float = 350.0
@export var max_nearest_m: float = 1100.0
## Each of x and z must be spread over at least this share of the map.
@export_range(0.0, 1.0) var min_spread: float = 0.5
@export var placement_tries: int = 12
## Share of stations that must lie inside the apex territory: the difficulty knob (easy ~0.2, hard ~0.8).
@export_range(0.0, 1.0) var min_station_share: float = 0.6
## The territory's pool must hold at least this share of the map's water volume, or the flood can't grow
## (the layout aims at 0.19, so this leaves room for a flood that stalls short).
@export_range(0.0, 1.0) var min_territory_volume_frac: float = 0.15
## Soft-attractor distance scale used when an attractor has no hard limit (m).
@export var default_attractor_scale_m: float = 400.0
## Interior preference: edge distance over which placement stops preferring the middle (m).
@export var interior_scale_m: float = 500.0
## Farthest-point reward is capped at this share of [member max_nearest_m].
@export var spacing_cap_frac: float = 0.75
