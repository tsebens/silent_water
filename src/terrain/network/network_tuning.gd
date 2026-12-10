class_name NetworkTuning
extends Resource
## Every parameter of the network layout stage, so the Terrain Lab can show it later.

## Junction counts.
@export var trunk_junction_count: Vector2i = Vector2i(3, 5)
@export var hub_count: int = 1
@export var external_trunk_count: Vector2i = Vector2i(1, 2)
## Hub line count range (heavy gauge); the maximum is the hub scene's glands (see [GlandTable]).
@export var hub_line_count: Vector2i = Vector2i(4, 7)
## Lines out of a field junction (to sites) and of a trunk junction (at least).
@export var field_line_count: int = 2
@export var trunk_min_lines: int = 4

## Spacing (m).
@export var field_offset_m: float = 40.0
@export var trunk_spacing_m: float = 350.0
@export var junction_min_separation_m: float = 60.0

## Footprint radius (m) and pad relief (m) per junction size, indexed by NetworkJunction.Size.
@export var footprint_m: PackedFloat32Array = PackedFloat32Array([8.0, 12.0, 18.0])
@export var pad_relief_m: PackedFloat32Array = PackedFloat32Array([2.0, 3.0, 4.0])

## Routing costs over the macro grid.
@export var slope_cost: float = 4.0
## Extra cost per metre of height change (climb and descent both), on top of slope_cost. Makes a route held at
## one depth cheaper than one that goes up and back; distance still pulls it to the target. At 8 a hill of height
## h is skirted when the detour is under about 6h of extra length, so detours stay within a few times the straight run.
@export var height_change_cost: float = 8.0
@export var chasm_cost: float = 60.0
@export var cliff_cost: float = 40.0
## Extra cost of a cell already holding a laid cable, per cable (#2309). Lines are routed heaviest first; a later one
## takes the next cell over, about one cell apart, rather than lying on or weaving across one already laid, unless
## the way round costs more (a narrow pass is still shared).
@export var shared_route_cost: float = 8.0
## Within this distance (m) of either end of the line being routed, sharing is free: the leads of a junction's
## lines converge on its glands.
@export var shared_route_free_m: float = 25.0

## Source strength ranges (amperage) per source type; &"external" is the off-map trunks.
@export var source_strength: Dictionary = {
	&"external": Vector2(400.0, 600.0),
	&"reactor": Vector2(250.0, 400.0),
	&"generator": Vector2(60.0, 120.0),
}

## Fraction of lines that are dead with no work attached.
@export_range(0.0, 1.0) var dead_line_fraction: float = 0.12

## Distance between route markers (m).
@export var marker_spacing_m: float = 50.0

## Gland lead (see [GlandLead]): how far out along the gland axis the routed part starts (m), the tightest bend
## the cable may take (m), and the distance within which the lead sags from the gland down to the ground (m).
@export var gland_exit_m: float = 2.0
@export var min_bend_radius_m: float = 3.0
@export var drape_distance_m: float = 12.0


## The strength range for a source type, falling back to the external range.
func strength_range(kind: StringName) -> Vector2:
	if source_strength.has(kind):
		return source_strength[kind]
	return source_strength.get(&"external", Vector2.ZERO)


## True when ranges are ordered and the sizes and fractions are usable.
func is_valid() -> bool:
	if footprint_m.size() != 3 or pad_relief_m.size() != 3 or marker_spacing_m <= 0.0:
		return false
	if gland_exit_m < 0.0 or min_bend_radius_m <= 0.0 or drape_distance_m <= 0.0:
		return false
	if dead_line_fraction < 0.0 or dead_line_fraction > 1.0:
		return false
	for k: Variant in source_strength:
		var r: Vector2 = source_strength[k]
		if r.x > r.y or r.x < 0.0:
			return false
	return trunk_junction_count.x <= trunk_junction_count.y and hub_line_count.x <= hub_line_count.y
