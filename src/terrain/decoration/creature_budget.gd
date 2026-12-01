class_name CreatureBudget
extends RefCounted
## Caps how many spawner creatures are active near the sub (#1734). Animated creatures cost far more than static props,
## so beyond the cap the farthest spawners are parked: hidden and not simulated. Nearest first; a cap of 0 or less means no
## limit. The cap is [member TerrainSite.creature_budget].


## Which of [param positions] stay active for [param cap] and [param focus]: a bool per position, true for the nearest [param cap]
## (ties broken by index, so the result is stable). A cap of 0 or less activates all.
static func active_mask(positions: PackedVector3Array, focus: Vector3, cap: int) -> PackedByteArray:
	var n: int = positions.size()
	var mask: PackedByteArray = PackedByteArray()
	mask.resize(n)
	if cap <= 0 or n <= cap:
		mask.fill(1)
		return mask
	var order: Array[int] = []
	for i: int in range(n):
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool:
		var da: float = positions[a].distance_squared_to(focus)
		var db: float = positions[b].distance_squared_to(focus)
		return a < b if da == db else da < db)
	for k: int in range(cap):
		mask[order[k]] = 1
	return mask


## Activate the nearest [param cap] of [param spawners] to [param focus] and park the rest. Returns how many are active.
static func apply(spawners: Array[Node3D], focus: Vector3, cap: int) -> int:
	var live: Array[Node3D] = []
	for s: Node3D in spawners:
		if is_instance_valid(s):
			live.append(s)
	var positions: PackedVector3Array = PackedVector3Array()
	for s: Node3D in live:
		positions.append(s.global_position if s.is_inside_tree() else s.position)
	var mask: PackedByteArray = active_mask(positions, focus, cap)
	var active: int = 0
	for i: int in range(live.size()):
		var on: bool = mask[i] == 1
		set_parked(live[i], not on)
		if on:
			active += 1
	return active


## Park or wake one spawner: hidden and not processed while parked.
static func set_parked(s: Node3D, parked: bool) -> void:
	s.visible = not parked
	s.process_mode = Node.PROCESS_MODE_DISABLED if parked else Node.PROCESS_MODE_INHERIT


static func is_parked(s: Node3D) -> bool:
	return s.process_mode == Node.PROCESS_MODE_DISABLED
