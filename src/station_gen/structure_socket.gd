class_name StructureSocket
extends Resource
## An opening made offline in a structure's shell (docs/station_generation.md, "The four definitions"). At load a
## socket is live (a module is fitted) or blanked (a plug panel); a shell is never cut at load.

const KINDS: Array[StringName] = [&"tunnel", &"door", &"window", &"collar", &"gland"]
## Outward facing in quarter turns, in the structure's own frame: the front faces -Z (toward a drop).
const FRONT: int = 0
const RIGHT: int = 1
const BACK: int = 2
const LEFT: int = 3

@export var id: StringName = &""
@export var kind: StringName = &"tunnel"
## Grid point on the footprint's edge (0.5 m cells), counted from the footprint's corner at its front left:
## x across the width, y from front to back. Ranges 0..size inclusive.
@export var cell: Vector2i = Vector2i.ZERO
## Which side it faces: [constant FRONT], [constant RIGHT], [constant BACK] or [constant LEFT].
@export_range(0, 3) var facing: int = FRONT
## Level index, 0 at the base.
@export var level: int = 0


## True when [member cell] lies on the edge that [member facing] names, for a footprint of [param size] cells.
func on_edge(size: Vector2i) -> bool:
	var inside: bool = cell.x >= 0 and cell.y >= 0 and cell.x <= size.x and cell.y <= size.y
	match facing:
		FRONT:
			return inside and cell.y == 0
		RIGHT:
			return inside and cell.x == size.x
		BACK:
			return inside and cell.y == size.y
		LEFT:
			return inside and cell.x == 0
	return false
