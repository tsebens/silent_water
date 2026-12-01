class_name GlandTable
extends RefCounted
## Where each junction size's cable glands are, in the junction scene's local frame (metres; +z is the front, the
## scene's facing 0). Index 0 is always the feed gland. Copied from the `Gland_*` nodes of
## `assets/models/facilities/{field,trunk,hub}_junction/*.tscn`; a unit test keeps the two equal.

## Gland node names per size (indexed by NetworkJunction.Size), in gland-index order.
const NAMES: Array = [
	["Gland_feed_in", "Gland_out_w", "Gland_out_e"],
	["Gland_feed_in", "Gland_out_1", "Gland_out_2", "Gland_out_3", "Gland_out_4"],
	["Gland_feed_in", "Gland_trunk_1", "Gland_trunk_2", "Gland_trunk_3", "Gland_trunk_4", "Gland_trunk_5",
			"Gland_trunk_6"],
]

## Gland positions per size, parallel to NAMES.
const POSITIONS: Array = [
	[Vector3(-1.0, 0.0, 1.5), Vector3(-2.0, 0.0, 0.75), Vector3(2.0, 0.0, 0.75)],
	[Vector3(-1.5, 0.0, 2.0), Vector3(-3.0, 0.0, 0.68), Vector3(-1.27, 0.0, 2.0), Vector3(1.27, 0.0, 2.0),
			Vector3(3.0, 0.0, 0.68)],
	[Vector3(-2.5, 0.0, 3.0), Vector3(-5.0, 0.0, 0.78), Vector3(-3.54, 0.0, 3.0), Vector3(-1.29, 0.0, 3.0),
			Vector3(1.29, 0.0, 3.0), Vector3(3.54, 0.0, 3.0), Vector3(5.0, 0.0, 0.78)],
]


## Glands on a junction of this size, the feed included.
static func count(size: int) -> int:
	return POSITIONS[size].size()


## Local position of gland [param index].
static func position_of(size: int, index: int) -> Vector3:
	return POSITIONS[size][index]


## Heading (radians, atan2(x, z) in the ground plane) of gland [param index]'s outward direction in the local
## frame: from the junction's centre through the gland.
static func heading_of(size: int, index: int) -> float:
	var p: Vector3 = POSITIONS[size][index]
	return atan2(p.x, p.z)
