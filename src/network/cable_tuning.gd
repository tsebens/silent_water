@tool
class_name CableTuning
extends Resource
## Tunables of the seabed cables built by [NetworkSite]: gauge sizes come from [CableGauges]; sampling, how far a cable sinks into the ground, and how far its armour bands are drawn. Biomes may supply their own embedding values through another instance of this Resource later.

## Largest gap (m) between samples along a cable: a quarter of the detail grid's cell, so the cable can follow and
## bridge relief finer than the grid's creases.
@export var sample_step_m: float = 0.5
## Samples per mesh piece; a piece is shown or hidden as a whole by distance.
@export var piece_samples: int = 128
## A settled sample is left out of the drawn tube when it lies within this distance (m) of the straight line between
## the samples kept either side, so a cable on even ground costs few triangles.
@export var mesh_tolerance_m: float = 0.004
## When ground changes, the cable is settled again this far (m) to either side of the change: further than a cable
## spans between two touches.
@export var settle_margin_m: float = 24.0
## How far the cable's underside sinks into the ground, as a fraction of its diameter, on soft sediment and on bare
## rock. A cable lies on the seabed: most of it shows, and it is never left floating.
@export_range(0.0, 1.0) var sink_soft: float = 0.3
@export_range(0.0, 1.0) var sink_rock: float = 0.05
## Armour bands are drawn within this distance (m) of the viewer.
@export var band_range_m: float = 60.0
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


## Depth (m) the underside of a cable of [param radius] sinks below the ground for the surface ([param rock] 0..1,
## [param sediment] m). Blends from the soft value to the rock value by rock weight; the soft value is limited by the
## sediment thickness (a cable cannot sink further than the sand lies) but never drops below the rock value.
func sink_depth(radius: float, rock: float, sediment: float) -> float:
	var hard: float = sink_rock * radius * 2.0
	var soft: float = clampf(sediment, hard, maxf(sink_soft * radius * 2.0, hard))
	return lerpf(soft, hard, clampf(rock, 0.0, 1.0))


## Height (m) of the cable's centre above the ground on that surface: its radius less what it sinks.
func centre_lift(radius: float, rock: float, sediment: float) -> float:
	return radius - sink_depth(radius, rock, sediment)
