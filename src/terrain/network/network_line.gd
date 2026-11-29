class_name NetworkLine
extends Resource
## One cable between two junctions (or a junction and a source or site): route, gauge and state.

@export var id: int = 0
## Endpoint junction ids. An endpoint of -1 runs off the map edge (an external trunk).
@export var from_junction: int = -1
@export var to_junction: int = -1
## Heavier lines carry more; gauge is a relative rating (1 field, 2 trunk, 3 hub).
@export var gauge: int = 1
## Route over the terrain, from `from_junction` to `to_junction` (world m).
@export var polyline: PackedVector3Array = PackedVector3Array()
@export var live: bool = true
## Distance along the polyline (m) of the break, or -1 when the line has none.
@export var break_at_m: float = -1.0
## Route marker positions (world m).
@export var markers: PackedVector3Array = PackedVector3Array()


func has_break() -> bool:
	return break_at_m >= 0.0


## Canonical text of every field, for the record digest.
func canonical() -> String:
	return "L|%d|%d|%d|%d|%s|%s|%s|%s" % [id, from_junction, to_junction, gauge, var_to_str(polyline), str(live), var_to_str(break_at_m), var_to_str(markers)]
