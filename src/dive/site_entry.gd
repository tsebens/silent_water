class_name SiteEntry
extends Resource
## One line of the composed site list: what the terrain must give one site instance, and what the dive wants of it.

enum Role { WORK, HELP, EMPTY }

@export var instance_id: StringName = &""
@export var type_id: StringName = &""
@export var role: Role = Role.EMPTY
## True for the main objective's sites; the map must place these.
@export var required: bool = false
## Depth 0 (surface) to 1 (deepest) drawn from the difficulty's distribution, and the band around it.
@export_range(0.0, 1.0) var depth: float = 0.5
@export_range(0.0, 1.0) var depth_band_min: float = 0.0
@export_range(0.0, 1.0) var depth_band_max: float = 1.0
## Footprint radius in metres.
@export var footprint_radius: float = 10.0
## Largest height difference across the pad in metres.
@export var max_relief: float = 2.0
@export var attractors: Array[StringName] = []


func role_name() -> String:
	return ["work", "help", "empty"][role]
