class_name CableTuning
extends Resource
## Tunables of the seabed cables built by [NetworkSite]: gauge to radius, sampling, and how deep a cable sits in the
## ground. Biomes may supply their own embedding values through another instance of this Resource later.

## Largest gap (m) between samples along a cable: the detail grid's cell size.
@export var sample_step_m: float = 2.0
## Cable radius (m) per gauge: field (1), trunk (2), hub (3).
@export var radius_field: float = 0.06
@export var radius_trunk: float = 0.12
@export var radius_hub: float = 0.16
## Sides of the swept cross-section.
@export_range(3, 12) var sides: int = 6
## Samples per mesh piece; a piece is shown or hidden as a whole by distance.
@export var piece_samples: int = 32
## How far below the ground (as a fraction of the cable's radius) its centre sits on soft sediment, and on bare rock.
@export_range(0.0, 1.0) var embed_soft: float = 0.6
@export_range(0.0, 1.0) var embed_rock: float = 0.15
## Height (m) of a route marker's centre above the ground.
@export var marker_lift_m: float = 0.12
## World role material of the cable.
@export var role: String = "infra_metal"


## Radius (m) of a cable of [param gauge].
func radius_for(gauge: int) -> float:
	if gauge >= 3:
		return radius_hub
	if gauge == 2:
		return radius_trunk
	return radius_field


## Depth (m) the cable's centre sits below the ground for the surface ([param rock] 0..1, [param sediment] m) and
## [param radius]. Blends from the soft value to the rock value by rock weight; the soft value is limited by the
## sediment thickness (a cable cannot sink further than the sand lies) but never drops below the rock value, so a
## cable is never left floating.
func embed_depth(radius: float, rock: float, sediment: float) -> float:
	var hard: float = embed_rock * radius
	var soft: float = clampf(sediment, hard, maxf(embed_soft * radius, hard))
	return lerpf(soft, hard, clampf(rock, 0.0, 1.0))
