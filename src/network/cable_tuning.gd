class_name CableTuning
extends Resource
## Tunables of the seabed cables built by [NetworkSite]: gauge sizes come from [CableGauges]; sampling, and how deep a cable sits in the
## ground. Biomes may supply their own embedding values through another instance of this Resource later.

## Largest gap (m) between samples along a cable: the detail grid's cell size.
@export var sample_step_m: float = 2.0
## Samples per mesh piece; a piece is shown or hidden as a whole by distance.
@export var piece_samples: int = 32
## How far below the ground (as a fraction of the cable's radius) its centre sits on soft sediment, and on bare rock.
@export_range(0.0, 1.0) var embed_soft: float = 0.6
@export_range(0.0, 1.0) var embed_rock: float = 0.15
## Height (m) of a route marker's centre above the ground.
@export var marker_lift_m: float = 0.12

## Sides of the swept cross-section. One mesh builder serves every gauge, so this is the largest of the table's
## per-gauge sides; the table is the only source.
var sides: int:
	get:
		var n: int = 3
		for g: int in range(1, CableGauges.count() + 1):
			n = maxi(n, CableGauges.sides_for(g))
		return n

## World role material of the cable: the field gauge's role in the table (all gauges share one material).
var role: String:
	get:
		return CableGauges.role_for(1)


## Radius (m) of a cable of [param gauge]: half the table diameter.
func radius_for(gauge: int) -> float:
	return CableGauges.diameter_for(gauge) * 0.5


## Depth (m) the cable's centre sits below the ground for the surface ([param rock] 0..1, [param sediment] m) and
## [param radius]. Blends from the soft value to the rock value by rock weight; the soft value is limited by the
## sediment thickness (a cable cannot sink further than the sand lies) but never drops below the rock value, so a
## cable is never left floating.
func embed_depth(radius: float, rock: float, sediment: float) -> float:
	var hard: float = embed_rock * radius
	var soft: float = clampf(sediment, hard, maxf(embed_soft * radius, hard))
	return lerpf(soft, hard, clampf(rock, 0.0, 1.0))
