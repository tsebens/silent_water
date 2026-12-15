class_name LayoutTemplate
extends Resource
## A pre-validated room graph for one structure kind (docs/station_generation.md, "The four definitions"). The order
## of rooms is fixed: each level is a slicing tree ([LayoutSlice]) that tiles the shell's interior. Room sizes vary at
## load inside each room's range ([LayoutFit]). [method problems] checks the graph and runs the play gates on it
## ([LayoutGates]); the gates that need a shell run in the fit table.

@export var id: StringName = &""
@export var kind: StringName = &"habitat"
@export var rooms: Array[RoomSpec] = []
@export var doors: Array[DoorSpec] = []
## Rooms that may meet a tunnel port or a docking collar.
@export var port_rooms: Array[StringName] = []
## One slicing tree per level, as text, base level first ([LayoutSlice]): each names every room on its level once.
@export var levels: PackedStringArray = PackedStringArray()


## The level trees, parsed; null where one is malformed.
func trees() -> Array[LayoutSlice]:
	var out: Array[LayoutSlice] = []
	for source: String in levels:
		out.append(LayoutSlice.parse(source))
	return out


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
		for a: StringName in r.anchors:
			if not RoomSpec.ANCHORS.has(a):
				out.append("%s: room %s has unknown anchor %s" % [tag, r.id, a])
		if r.level < 0 or r.level >= maxi(levels.size(), 1):
			out.append("%s: room %s is on level %d; the template has %d" % [tag, r.id, r.level, levels.size()])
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
	out.append_array(_tree_problems(tag))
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
	if out.is_empty():
		out.append_array(LayoutGates.check(self))
	return out


func _tree_problems(tag: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	if levels.is_empty():
		out.append("%s: no level trees" % tag)
		return out
	var placed: Dictionary = {}
	for i: int in levels.size():
		var errors: PackedStringArray = PackedStringArray()
		var tree: LayoutSlice = LayoutSlice.parse(levels[i], errors)
		if tree == null:
			out.append("%s: level %d tree: %s" % [tag, i, "; ".join(errors)])
			continue
		for room_id: StringName in tree.rooms():
			var r: RoomSpec = room(room_id)
			if r == null:
				out.append("%s: level %d tree names %s, not a room" % [tag, i, room_id])
			elif placed.has(room_id):
				out.append("%s: room %s is in the trees twice" % [tag, room_id])
			elif r.level != i:
				out.append("%s: room %s is on level %d but in level %d's tree" % [tag, room_id, r.level, i])
			placed[room_id] = true
	for r: RoomSpec in rooms:
		if r != null and not placed.has(r.id):
			out.append("%s: room %s is in no level tree" % [tag, r.id])
	return out
