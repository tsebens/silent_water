class_name ShallowRules
extends Resource
## The bounded shallow remap after erosion (stage 3b) and its share gate. See [ShallowRemap].

## Share of the map that must lie within [member band_m] of the surface. A map under it is lifted by the remap.
@export_range(0.0, 1.0) var target_share: float = 0.07
## The share the gate demands after the remap; a seed under it is rejected at the &"shallow" stage.
@export_range(0.0, 1.0) var min_share: float = 0.07
## Depth of the shallowest point after the remap (m below the surface).
@export var shallowest_depth_m: float = 5.0
## Depth that counts as shallow (m below the surface): the target-percentile height maps here.
@export var band_m: float = 50.0
## Height range below the target-percentile height over which the lift fades to the identity (m). Ground deeper
## than that is untouched.
@export var fade_m: float = 60.0
## Bounds the next arc gates on: the remap's derivative (slope factor) must stay inside them.
@export var max_slope_factor: float = 1.5
@export var min_slope_factor: float = 0.3
## Bounds the next arc gates on: the largest shallow patch must hold this share of the shallow area, and its
## area-to-perimeter ratio (m) must be at least [member min_patch_thickness_m].
@export_range(0.0, 1.0) var min_patch_share: float = 0.5
@export var min_patch_thickness_m: float = 25.0
