class_name LayoutRules
extends Resource
## Start point and apex territory (stage 5).

## The start is a random cell among the shallowest share of the map.
@export_range(0.0, 1.0) var start_shallowest_frac: float = 0.03
## The territory seed is a random cell among the deepest share.
@export_range(0.0, 1.0) var apex_deepest_frac: float = 0.05
## The flooded territory covers this share of the map.
@export_range(0.0, 1.0) var area_frac: float = 0.35
@export var edge_margin_m: float = 150.0
