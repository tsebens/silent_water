class_name RoomSpec
extends Resource
## One room in a [LayoutTemplate]: its role and the size it may take at load (docs/station_generation.md, "Rooms").

## Needs a room may state: a window on a live socket, or a sealed space (life support).
const NEEDS: Array[StringName] = [&"window", &"sealed"]

@export var id: StringName = &""
## What the room is for (design doc, "The research station"): &"science_lab", &"commons", &"dorm", ...
@export var role: StringName = &""
@export var level: int = 0
## Smallest and largest floor, in 0.5 m cells.
@export var min_cells: Vector2i = Vector2i(8, 8)
@export var max_cells: Vector2i = Vector2i(12, 12)
@export var needs: Array[StringName] = []
