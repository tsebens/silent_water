class_name ShallowRules
extends Resource
## The shallow gate after erosion (stage 3b). See [ShallowGate]. The shallows themselves are made by the landform
## stage ([LandformRules], "Shallows").

## Depth that counts as shallow (m below the surface).
@export var band_m: float = 50.0
## Share of the map that must lie within [member band_m] of the surface; a seed under it is rejected at the
## &"shallow" stage.
@export_range(0.0, 1.0) var min_share: float = 0.03
## The largest shallow patch must hold this share of the shallow area (two or three separate shallow areas are
## fine), and its area-to-perimeter ratio (m) must be at least [member min_patch_thickness_m].
@export_range(0.0, 1.0) var min_patch_share: float = 0.3
@export var min_patch_thickness_m: float = 25.0
