class_name GlandTable
extends RefCounted
## Where each junction size's cable glands are, in the junction scene's local frame (metres; +z is the front, the
## scene's facing 0). Index 0 is always the feed gland. Copied from the `Gland_*` nodes of
## `assets/models/facilities/{field,trunk,hub}_junction/*.tscn` and `power_plant/power_plant.tscn` (a plant's gland 0
## takes its line to the hub); a unit test keeps the two equal.

## Gland node names per size (indexed by NetworkJunction.Size), in gland-index order.
const NAMES: Array = [
	["Gland_feed_in", "Gland_out_w", "Gland_out_e"],
	["Gland_feed_in", "Gland_out_1", "Gland_out_2", "Gland_out_3", "Gland_out_4"],
	["Gland_feed_in", "Gland_trunk_1", "Gland_trunk_2", "Gland_trunk_3", "Gland_trunk_4", "Gland_trunk_5",
			"Gland_trunk_6"],
	["Gland_out_1", "Gland_out_2"],
]

## Gland positions per size, parallel to NAMES.
const POSITIONS: Array = [
	[Vector3(-1.0, 0.0, 1.5), Vector3(-2.0, 0.0, 0.75), Vector3(2.0, 0.0, 0.75)],
	[Vector3(-1.5, 0.0, 2.0), Vector3(-3.0, 0.0, 0.68), Vector3(-1.27, 0.0, 2.0), Vector3(1.27, 0.0, 2.0),
			Vector3(3.0, 0.0, 0.68)],
	[Vector3(-2.5, 0.0, 3.0), Vector3(-5.0, 0.0, 0.78), Vector3(-3.54, 0.0, 3.0), Vector3(-1.29, 0.0, 3.0),
			Vector3(1.29, 0.0, 3.0), Vector3(3.54, 0.0, 3.0), Vector3(5.0, 0.0, 0.78)],
	[Vector3(-2.0, 0.0, 10.5), Vector3(2.0, 0.0, 10.5)],
]


## Where a gland of each size (indexed by NetworkJunction.Size) holds its cable: the end of the cable's plug, as
## (distance out from the wall along the gland's axis, height above the seabed), metres. Copied from the `Cable` marker
## of `assets/models/facility_parts/cable_gland/cable_gland_{field,trunk,hub}.tscn` (+Z is the axis); a unit test keeps
## the two equal. The cable is clamped level there and eases down to the seabed (#2309). A plant's glands are hub glands.
const EXITS: Array[Vector2] = [Vector2(0.3528, 0.2344), Vector2(0.588, 0.364), Vector2(0.9408, 0.5584),
		Vector2(0.9408, 0.5584)]

## Which way each gland faces, parallel to POSITIONS: the heading (radians, as [method heading_of]) of the normal of
## the vault wall it is mounted on. A gland stands square to its wall (#2309), so its cable leaves along this.
## Copied from the `Gland_*` nodes' rotation; the unit test keeps the two equal.
const AXES: Array = [
	[0.0, -PI / 2.0, PI / 2.0],
	[0.0, -PI / 2.0, 0.0, 0.0, PI / 2.0],
	[0.0, -PI / 2.0, 0.0, 0.0, 0.0, 0.0, PI / 2.0],
	[0.0, 0.0],
]


## Glands on a junction of this size, the feed included.
static func count(size: int) -> int:
	return POSITIONS[size].size()


## Local position of gland [param index].
static func position_of(size: int, index: int) -> Vector3:
	return POSITIONS[size][index]


## Heading (radians, atan2(x, z) in the ground plane) of gland [param index]'s outward direction in the local
## frame: from the junction's centre through the gland. Lines are given to glands by this; the cable itself leaves
## along [method axis_of].
static func heading_of(size: int, index: int) -> float:
	var p: Vector3 = POSITIONS[size][index]
	return atan2(p.x, p.z)


## Heading (radians, as [method heading_of]) gland [param index] faces: square out of its wall.
static func axis_of(size: int, index: int) -> float:
	return AXES[size][index]


## Local position (junction frame) of the end of gland [param index]'s plug, where its cable leaves level along
## [method axis_of]. Each gland is turned so its +Z points along that.
static func exit_of(size: int, index: int) -> Vector3:
	var h: float = axis_of(size, index)
	var e: Vector2 = EXITS[size]
	return POSITIONS[size][index] + Vector3(sin(h) * e.x, e.y, cos(h) * e.x)


## Height (m) of a gland's cable exit above the seabed, for a junction of [param size].
static func exit_height(size: int) -> float:
	return EXITS[size].y
