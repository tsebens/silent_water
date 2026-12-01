class_name LayoutRules
extends Resource
## Start point and apex territory (stage 5).

## The start is a random cell among the shallowest share of the map.
@export_range(0.0, 1.0) var start_shallowest_frac: float = 0.03
## The territory seed is a random cell among the deepest share.
@export_range(0.0, 1.0) var apex_deepest_frac: float = 0.05
## The flooded territory's pool holds this share of the map's water volume.
@export_range(0.0, 1.0) var volume_frac: float = 0.19
## The territory has no passage narrower than this: the flood runs over terrain thickened by this distance, so
## gullies thinner than twice it read as ground. 0 floods like plain water.
@export var min_passage_m: float = 60.0
@export var edge_margin_m: float = 150.0
