class_name LayoutTemplate
extends Resource
## A pre-validated room graph for one structure kind (docs/station_generation.md, "The four definitions"). The order
## of rooms is fixed; room sizes vary at load inside each room's range. The play gates (loops, watertight zones,
## dark-start and carry routes) come with M32.6; [method problems] checks the graph's basic soundness.

@export var id: StringName = &""
@export var kind: StringName = &"habitat"
@export var rooms: Array[RoomSpec] = []
@export var doors: Array[DoorSpec] = []
## Rooms that may meet a tunnel port.
@export var port_rooms: Array[StringName] = []


## The room with [param room_id], or null.
func room(room_id: StringName) -> RoomSpec:
	for r: RoomSpec in rooms:
		if r != null and r.id == room_id:
			return r
	return null


## Problems with the template. Empty when fine.
func problems() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var tag: String = str(id) if id != &"" else "(no id)"
	if id == &"":
		out.append("layout has no id")
	if not StructureDef.KINDS.has(kind):
		out.append("%s: unknown kind %s" % [tag, kind])
	if rooms.is_empty():
		out.append("%s: no rooms" % tag)
	var ids: Dictionary = {}
	for r: RoomSpec in rooms:
		if r == null:
			out.append("%s: null room" % tag)
			continue
		if r.id == &"" or ids.has(r.id):
			out.append("%s: room id missing or repeated: %s" % [tag, r.id])
		ids[r.id] = true
		if r.min_cells.x < 1 or r.min_cells.y < 1 or r.max_cells.x < r.min_cells.x or r.max_cells.y < r.min_cells.y:
			out.append("%s: room %s has a bad size range" % [tag, r.id])
		for n: StringName in r.needs:
			if not RoomSpec.NEEDS.has(n):
				out.append("%s: room %s has unknown need %s" % [tag, r.id, n])
	var adjacent: Dictionary = {}
	for d: DoorSpec in doors:
		if d == null:
			out.append("%s: null door" % tag)
			continue
		if not ids.has(d.a) or not ids.has(d.b) or d.a == d.b:
			out.append("%s: door %s-%s does not join two of its rooms" % [tag, d.a, d.b])
			continue
		if not DoorSpec.KINDS.has(d.kind):
			out.append("%s: door %s-%s has unknown kind %s" % [tag, d.a, d.b, d.kind])
		adjacent.get_or_add(d.a, []).append(d.b)
		adjacent.get_or_add(d.b, []).append(d.a)
	if port_rooms.is_empty() and kind != &"mast":
		out.append("%s: no room meets a tunnel port" % tag)
	for p: StringName in port_rooms:
		if not ids.has(p):
			out.append("%s: port room %s is not a room" % [tag, p])
	if ids.size() > 1:
		var reached: Dictionary = {}
		var queue: Array = [ids.keys()[0]]
		while not queue.is_empty():
			var at: StringName = queue.pop_back()
			if reached.has(at):
				continue
			reached[at] = true
			for nxt: Variant in adjacent.get(at, []):
				queue.append(nxt)
		for room_id: Variant in ids.keys():
			if not reached.has(room_id):
				out.append("%s: room %s cannot be reached through the doors" % [tag, room_id])
	return out
