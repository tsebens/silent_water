class_name FeatureRules
extends Resource
## Feature field parameters (stage 4): cliff definition, vents.

@export_group("Cliff")
## A rim is a cell with a drop of at least this within [member cliff_run_m] (30 m within 6 m, about 79 degrees).
@export var cliff_drop_m: float = 30.0
@export var cliff_run_m: float = 6.0
## Only rims that start less than this above the cell count, so a cliff's foot ignores the cliff above it.
@export var cliff_climb_m: float = 5.0
## Height step of the banded distance transform.
@export var cliff_band_m: float = 5.0
@export_group("Vents")
@export var vent_count: Vector2i = Vector2i(3, 6)
## Vents sit on ground in the deepest share of the map...
@export var vent_deep_frac: float = 0.3
## ...within this distance of a fault or chasm line...
@export var vent_near_m: float = 120.0
## ...and at least this far apart.
@export var vent_spacing_m: float = 220.0
@export_group("Chasm")
## A chasm's footprint reaches this share of its half-width from the centreline.
@export var chasm_footprint_frac: float = 0.75
