class_name NetworkJunction
extends Resource
## One junction of the seabed network: a vault with a breaker per outgoing line. A power plant (#2362) is a node of
## size PLANT: its lines leave by its own glands and breakers, and a reactor source feeds it.

enum Size { FIELD, TRUNK, HUB, PLANT }

## Footprint radius (m) of a power plant: the detail terrain levels a circle this wide under each plant, as under a
## station. Its structures reach 15.6 m from its centre (the cube plinth's corner), so this levels all of them with the
## same 5 m margin the program's rectangular pad (37 x 36 m) adds (assets/models/facilities/power_plant/program.yaml).
const PLANT_FOOTPRINT_M: float = 21.0
enum BreakerState { CLOSED, TRIPPED, BLOWN }

@export var id: int = 0
@export var size: Size = Size.FIELD
## World position (m), on the pad.
@export var position: Vector3 = Vector3.ZERO
## Heading (radians about y) of the junction's front; turns the feed gland to face the upstream line.
@export var facing: float = 0.0
## Outgoing line ids, parallel to `breaker_states`.
@export var line_ids: PackedInt32Array = PackedInt32Array()
## BreakerState per outgoing line.
@export var breaker_states: PackedInt32Array = PackedInt32Array()
## Gland index (see [GlandTable]) each outgoing line leaves by, parallel to `line_ids`. Empty on a record laid
## out before glands.
@export var gland_ids: PackedInt32Array = PackedInt32Array()


## The breaker state for a line, or -1 when the junction has no breaker for it.
func breaker_for(line_id: int) -> int:
	var i: int = line_ids.find(line_id)
	return -1 if i < 0 else breaker_states[i]


## Canonical text of every field, for the record digest.
func canonical() -> String:
	return "J|%d|%d|%s|%s|%s|%s|%s" % [id, size, var_to_str(position), var_to_str(facing), var_to_str(line_ids),
			var_to_str(breaker_states), var_to_str(gland_ids)]
