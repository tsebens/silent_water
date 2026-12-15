class_name RoomSpec
extends Resource
## One room in a [LayoutTemplate]: its role and the size it may take at load (docs/station_generation.md, "Rooms").

## Needs a room may state: a window (it must touch the shell's outer wall), or a sealed space whose every door is
## watertight (life support).
const NEEDS: Array[StringName] = [&"window", &"sealed"]
## Mission anchors (design doc, "Facilities").
const ANCHORS: Array[StringName] = [&"survivors", &"power_restart", &"data_coil", &"comms_test", &"bilges",
	&"life_support"]

@export var id: StringName = &""
## What the room is for (design doc, "The research station"): &"science_lab", &"commons", &"dorm", ...
@export var role: StringName = &""
@export var level: int = 0
## Smallest and largest floor, in 0.5 m cells: x across the structure's width, y from front to back.
@export var min_cells: Vector2i = Vector2i(8, 8)
@export var max_cells: Vector2i = Vector2i(12, 12)
@export var needs: Array[StringName] = []
## A passage people walk through (a hall, a corridor, a stair). Passages are held to the carry width.
@export var passage: bool = false
## Watertight zone. Empty: the structure's own. A door between two zones is watertight (or a hatch).
@export var zone: StringName = &""
## Bunks in the room: its smallest floor gives each one [constant LayoutGates.BUNK_AREA_M2].
@export_range(0, 12) var bunks: int = 0
## Mission anchors in the room (design doc, "Facilities"): &"survivors" (the refuge), &"power_restart",
## &"data_coil", &"comms_test", &"bilges", &"life_support". Each is reached from a tunnel port with no powered door.
@export var anchors: Array[StringName] = []


## True when the room states [param need].
func has_need(need: StringName) -> bool:
	return needs.has(need)
