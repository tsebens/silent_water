class_name LayoutGates
extends RefCounted
## The play gates on a layout template's room graph (docs/station_generation.md, "Offline work"): the checks of
## `cadkit plan` (asset_process.md, 10.3) that need no geometry. The ones that do (doors in shared walls, ports and
## windows on the outer wall) are [LayoutFit]'s, run against each shell.
##
## The station-wide routes are proved by composition: each template proves that its tunnel-port rooms join each
## other, and reach its mission anchors, with no powered door, and that its port rooms and its refuge join at carry
## width. Tunnels have no powered doors and are wider than the carry width, so any station built from proven parts
## can be walked from the dock to the reactor in the dark, and survivors carried from the refuge to the sub.

const GRID_M: float = 0.5
## Every door: a crew member in a dive suit.
const DOOR_SUITED_M: float = 1.0
## Doors on the carry route: a survivor carried between two.
const DOOR_CARRY_M: float = 1.2
## Passages (halls, corridors, stairs) on the carry route, in both directions.
const PASSAGE_CARRY_M: float = 1.6
## Clear height on every level.
const HEADROOM_M: float = 2.4
## Floor per bunk, lockers and floor space included.
const BUNK_AREA_M2: float = 5.0
## A level with at least this many rooms has a loop: two ways round, no dead-end chase.
const LOOP_ROOMS: int = 4
## Doors that may join two watertight zones.
const ZONE_DOORS: Array[StringName] = [&"watertight", &"hatch"]
## Doors that may join two levels: a stair (open) or a ladder (hatch).
const LEVEL_DOORS: Array[StringName] = [&"open", &"hatch"]
## The anchor the carry route starts from.
const SURVIVORS: StringName = &"survivors"


## Problems with [param t]'s graph. Empty when every gate holds. Assumes the template's own basic checks passed.
static func check(t: LayoutTemplate) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var tag: String = str(t.id)
	var by_id: Dictionary = {}
	for r: RoomSpec in t.rooms:
		if r != null:
			by_id[r.id] = r
	var doored: Dictionary = {}
	for d: DoorSpec in t.doors:
		if d == null or not by_id.has(d.a) or not by_id.has(d.b):
			continue
		doored[d.a] = true
		doored[d.b] = true
		var ra: RoomSpec = by_id[d.a]
		var rb: RoomSpec = by_id[d.b]
		var name: String = "%s: door %s-%s" % [tag, d.a, d.b]
		var levels_apart: int = absi(ra.level - rb.level)
		if levels_apart > 1:
			out.append("%s joins levels %d and %d, not adjacent" % [name, ra.level, rb.level])
		elif levels_apart == 1 and not LEVEL_DOORS.has(d.kind):
			out.append("%s joins two levels, so it is a stair (open) or a hatch, not %s" % [name, d.kind])
		elif levels_apart == 0 and d.kind == &"hatch":
			out.append("%s is a hatch between rooms on one level" % name)
		if d.kind != &"hatch" and d.width_m < DOOR_SUITED_M - 0.001:
			out.append("%s is %.2f m wide; a suited diver needs %.1f m" % [name, d.width_m, DOOR_SUITED_M])
		if ra.zone != rb.zone and not ZONE_DOORS.has(d.kind):
			out.append("%s joins zones %s and %s, so it is watertight" % [name, _zone(ra), _zone(rb)])
		for r: RoomSpec in [ra, rb]:
			if r.has_need(&"sealed") and not ZONE_DOORS.has(d.kind):
				out.append("%s opens the sealed room %s, so it is watertight" % [name, r.id])
	for r: RoomSpec in t.rooms:
		if r == null:
			continue
		if by_id.size() > 1 and not doored.has(r.id):
			out.append("%s: room %s has no door" % [tag, r.id])
		var cells: int = ceili(PASSAGE_CARRY_M / GRID_M - 0.001)
		if r.passage and (r.min_cells.x < cells or r.min_cells.y < cells):
			out.append("%s: passage %s can be under %.1f m wide" % [tag, r.id, PASSAGE_CARRY_M])
		var floor_m2: float = float(r.min_cells.x * r.min_cells.y) * GRID_M * GRID_M
		if r.bunks > 0 and floor_m2 < BUNK_AREA_M2 * r.bunks - 0.001:
			out.append("%s: %s can be %.1f m² for %d bunks; each needs %.1f m²" % [tag, r.id, floor_m2, r.bunks,
				BUNK_AREA_M2])
	out.append_array(_loops(t, tag))
	out.append_array(_routes(t, tag, by_id))
	return out


static func _zone(r: RoomSpec) -> String:
	return str(r.zone) if r.zone != &"" else "(structure)"


## A loop on every level with [constant LOOP_ROOMS] rooms or more: the level's own doors have a cycle.
static func _loops(t: LayoutTemplate, tag: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var level_of: Dictionary = {}
	var per_level: Dictionary = {}
	for r: RoomSpec in t.rooms:
		if r != null:
			level_of[r.id] = r.level
			per_level[r.level] = per_level.get(r.level, 0) + 1
	for level: int in per_level.keys():
		if per_level[level] < LOOP_ROOMS:
			continue
		var parent: Dictionary = {}
		for room_id: StringName in level_of.keys():
			if level_of[room_id] == level:
				parent[room_id] = room_id
		var cycles: int = 0
		for d: DoorSpec in t.doors:
			if d == null or not parent.has(d.a) or not parent.has(d.b):
				continue
			var ra: StringName = _root(parent, d.a)
			var rb: StringName = _root(parent, d.b)
			if ra == rb:
				cycles += 1
			else:
				parent[ra] = rb
		if cycles < 1:
			out.append("%s: level %d has %d rooms and no loop" % [tag, level, per_level[level]])
	return out


static func _root(parent: Dictionary, at: StringName) -> StringName:
	while parent[at] != at:
		at = parent[at]
	return at


## The dark-start and carry halves of the station-wide routes, proved inside the template.
static func _routes(t: LayoutTemplate, tag: String, by_id: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var ports: Array[StringName] = []
	for p: StringName in t.port_rooms:
		if by_id.has(p):
			ports.append(p)
	if ports.is_empty():
		return out
	var dark: Dictionary = _reach(t, ports[0], func(d: DoorSpec) -> bool: return d.unpowered())
	for p: StringName in ports:
		if not dark.has(p):
			out.append("%s: port rooms %s and %s are not joined without a powered door" % [tag, ports[0], p])
	for r: RoomSpec in t.rooms:
		if r != null and not r.anchors.is_empty() and not dark.has(r.id):
			out.append("%s: %s (%s) cannot be reached from a port without a powered door" % [tag, r.id,
				", ".join(PackedStringArray(r.anchors))])
	var carry: Dictionary = _reach(t, ports[0], func(d: DoorSpec) -> bool: return d.carries())
	for p: StringName in ports:
		if not carry.has(p):
			out.append("%s: a survivor cannot be carried between port rooms %s and %s" % [tag, ports[0], p])
	for r: RoomSpec in t.rooms:
		if r != null and r.anchors.has(SURVIVORS) and not carry.has(r.id):
			out.append("%s: survivors in %s cannot be carried to a port" % [tag, r.id])
	return out


## Rooms reached from [param start] through doors that [param passes] lets through.
static func _reach(t: LayoutTemplate, start: StringName, passes: Callable) -> Dictionary:
	var reached: Dictionary = {start: true}
	var queue: Array[StringName] = [start]
	while not queue.is_empty():
		var at: StringName = queue.pop_back()
		for d: DoorSpec in t.doors:
			if d == null or not passes.call(d):
				continue
			var other: StringName = d.b if d.a == at else (d.a if d.b == at else &"")
			if other != &"" and not reached.has(other):
				reached[other] = true
				queue.append(other)
	return reached
