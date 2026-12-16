class_name LayoutFit
extends RefCounted
## Fits a layout template into a structure's interior (docs/station_generation.md, "Rooms" and "Offline work"): sizes
## every room inside its range so each level's slicing tree tiles the interior envelope, and runs the play gates that
## need geometry. The fit table is this run offline over every shell and template of a kind; at load the same search,
## seeded, varies the room sizes, falling back to the unseeded arrangement the fit table proved.
##
## The gates here:
## - the shell has the template's levels, with headroom;
## - every door stands in a wall its two rooms share, with a jamb either side ([constant JAMB_M]); a stair or a
##   hatch between levels stands where its two rooms overlap in plan;
## - every tunnel port and docking collar of the shell meets a port room's wall, clear of its corners;
## - a room that needs a window touches the outer wall.
##
## Rooms are in the interior frame, in cells: x across the width from the left, y (the map's z) from the front, the
## footprint's frame ([StructureSocket]) less the wall.

## A tunnel's 3.1 m with a jamb either side: the wall a port needs.
const PORT_WIDTH_M: float = 3.6
## Wall either side of a door's clear width.
const JAMB_M: float = 0.25
## Plan length of a stair between levels.
const STAIR_RUN_M: float = 3.0
## Plan size of a hatch between levels.
const HATCH_M: float = 1.0
## Leaf placements the search may try before giving up.
const BUDGET: int = 20000
## Ways to share out one split that the search tries, nearest the target first.
const TRIES_PER_SPLIT: int = 48
## Ways of sharing out one split that are generated before sorting; enough for the trees authored so far.
const SPLITS_MAX: int = 20000


## Rooms placed in one shell.
class Arrangement:
	extends RefCounted
	var template: LayoutTemplate
	var structure: StructureDef
	## Room id to its floor (Rect2i, interior cells).
	var rects: Dictionary = {}
	## Why no arrangement was found. Empty when it was.
	var problems: PackedStringArray = PackedStringArray()

	func ok() -> bool:
		return problems.is_empty()


## Problems fitting [param t] into [param def]. Empty when the pair fits: a row of the fit table.
static func fits(t: LayoutTemplate, def: StructureDef) -> PackedStringArray:
	return arrange(t, def).problems


## Room sizes for load: the arrangement seeded by [param seed_value], or the fit table's unseeded one when the seeded
## search finds none.
static func for_load(t: LayoutTemplate, def: StructureDef, seed_value: int) -> Arrangement:
	var seeded: Arrangement = arrange(t, def, seed_value, BUDGET / 4)
	return seeded if seeded.ok() else arrange(t, def)


## Arranges [param t]'s rooms in [param def]. [param seed_value] below 0 gives the default arrangement: each split
## shared out in proportion to its parts' ranges first. A seed draws other proportions.
static func arrange(t: LayoutTemplate, def: StructureDef, seed_value: int = -1, budget: int = BUDGET) -> Arrangement:
	var a: Arrangement = Arrangement.new()
	a.template = t
	a.structure = def
	var tag: String = "%s in %s" % [t.id, def.id]
	if t.kind != def.kind:
		a.problems.append("%s: a %s layout in a %s shell" % [tag, t.kind, def.kind])
	if t.levels.size() != def.levels:
		a.problems.append("%s: %d levels in a shell of %d" % [tag, t.levels.size(), def.levels])
	if def.level_height_m < LayoutGates.HEADROOM_M:
		a.problems.append("%s: %.1f m floor to ceiling, under the %.1f m headroom" % [tag, def.level_height_m,
			LayoutGates.HEADROOM_M])
	var own: PackedStringArray = t.problems()
	if not own.is_empty():
		a.problems.append("%s: the template fails its own checks (%s)" % [tag, own[0]])
	if not a.problems.is_empty():
		return a
	var inner: Vector2i = def.interior_cells()
	var search: _Search = _Search.new(t, def, seed_value, budget)
	var queue: Array = []
	var trees: Array[LayoutSlice] = t.trees()
	for level: int in trees.size():
		var b: Vector4i = trees[level].box(search.specs)
		if inner.x < b.x or inner.x > b.y or inner.y < b.z or inner.y > b.w:
			a.problems.append("%s: level %d takes %d..%d by %d..%d cells; the interior is %d by %d" % [tag, level,
				b.x, b.y, b.z, b.w, inner.x, inner.y])
		queue.append([trees[level], Rect2i(Vector2i.ZERO, inner), level])
	if not a.problems.is_empty():
		return a
	if search.solve(queue):
		a.rects = search.rects.duplicate()
	else:
		a.problems.append("%s: no arrangement (%s)" % [tag, search.why()])
	return a


## The wall [param a] and [param b] share on one level, as the two ends of a segment in interior cells; an empty
## array when they share none.
static func shared_wall(a: Rect2i, b: Rect2i) -> PackedVector2Array:
	for pair: Array in [[a, b], [b, a]]:
		var p: Rect2i = pair[0]
		var q: Rect2i = pair[1]
		if p.end.x == q.position.x:
			var lo: int = maxi(p.position.y, q.position.y)
			var hi: int = mini(p.end.y, q.end.y)
			if hi > lo:
				return PackedVector2Array([Vector2(p.end.x, lo), Vector2(p.end.x, hi)])
		if p.end.y == q.position.y:
			var lo: int = maxi(p.position.x, q.position.x)
			var hi: int = mini(p.end.x, q.end.x)
			if hi > lo:
				return PackedVector2Array([Vector2(lo, p.end.y), Vector2(hi, p.end.y)])
	return PackedVector2Array()


static func _cells(m: float) -> int:
	return ceili(m / LayoutGates.GRID_M - 0.001)


## The depth-first search over the trees' splits.
class _Search:
	extends RefCounted
	var template: LayoutTemplate
	var specs: Dictionary = {}
	var rects: Dictionary = {}
	var level_of: Dictionary = {}
	var inner: Vector2i
	## Per level: [facing, along, socket id] for every port and collar.
	var ports: Dictionary = {}
	var doors_of: Dictionary = {}
	var rng: RandomNumberGenerator = null
	var budget: int
	var misses: Dictionary = {}

	func _init(t: LayoutTemplate, def: StructureDef, seed_value: int, max_tries: int) -> void:
		template = t
		budget = max_tries
		inner = def.interior_cells()
		for r: RoomSpec in t.rooms:
			specs[r.id] = r
		for d: DoorSpec in t.doors:
			doors_of.get_or_add(d.a, []).append(d)
			doors_of.get_or_add(d.b, []).append(d)
		for s: StructureSocket in def.sockets:
			if s.kind != &"tunnel" and s.kind != &"collar":
				continue
			var origin: Vector2i = def.interior_rect().position
			var along: int = s.cell.x - origin.x if s.facing == StructureSocket.FRONT or s.facing == StructureSocket.BACK \
				else s.cell.y - origin.y
			ports.get_or_add(s.level, []).append([s.facing, along, s.id])
		if seed_value >= 0:
			rng = RandomNumberGenerator.new()
			rng.seed = seed_value

	## The commonest reasons the search turned rooms away.
	func why() -> String:
		var keys: Array = misses.keys()
		keys.sort_custom(func(x: String, y: String) -> bool: return misses[x] > misses[y])
		var top: PackedStringArray = PackedStringArray()
		for k: String in keys.slice(0, 3):
			top.append("%s ×%d" % [k, misses[k]])
		if budget <= 0:
			top.append("search budget spent")
		return "; ".join(top)

	func solve(queue: Array) -> bool:
		if queue.is_empty():
			return true
		if budget <= 0:
			return false
		var item: Array = queue[0]
		var node: LayoutSlice = item[0]
		var rect: Rect2i = item[1]
		var level: int = item[2]
		var rest: Array = queue.slice(1)
		if node.is_leaf():
			budget -= 1
			var miss: String = _admit(node.room, rect, level)
			if miss != "":
				misses[miss] = misses.get(miss, 0) + 1
				return false
			rects[node.room] = rect
			level_of[node.room] = level
			if solve(rest):
				return true
			rects.erase(node.room)
			level_of.erase(node.room)
			return false
		for sizes: PackedInt32Array in _shares(node, rect):
			var parts: Array = []
			var at: int = rect.position.x if node.axis == LayoutSlice.AXIS_X else rect.position.y
			for i: int in node.parts.size():
				var r: Rect2i = Rect2i(at, rect.position.y, sizes[i], rect.size.y) if node.axis == LayoutSlice.AXIS_X \
					else Rect2i(rect.position.x, at, rect.size.x, sizes[i])
				parts.append([node.parts[i], r, level])
				at += sizes[i]
			parts.append_array(rest)
			if solve(parts):
				return true
			if budget <= 0:
				return false
		return false

	## The ways to share [param rect]'s length along the split among its parts, nearest the target first.
	func _shares(node: LayoutSlice, rect: Rect2i) -> Array[PackedInt32Array]:
		var length: int = rect.size.x if node.axis == LayoutSlice.AXIS_X else rect.size.y
		var cross: int = rect.size.y if node.axis == LayoutSlice.AXIS_X else rect.size.x
		var lo: PackedInt32Array = PackedInt32Array()
		var hi: PackedInt32Array = PackedInt32Array()
		for p: LayoutSlice in node.parts:
			var b: Vector4i = p.box(specs)
			var c_lo: int = b.z if node.axis == LayoutSlice.AXIS_X else b.x
			var c_hi: int = b.w if node.axis == LayoutSlice.AXIS_X else b.y
			if cross < c_lo or cross > c_hi:
				misses["%s cannot be %d cells across" % [p.text(), cross]] = 1
				return []
			lo.append(b.x if node.axis == LayoutSlice.AXIS_X else b.z)
			hi.append(b.y if node.axis == LayoutSlice.AXIS_X else b.w)
		var all: Array[PackedInt32Array] = []
		_enumerate(lo, hi, length, 0, PackedInt32Array(), all)
		var sum_lo: int = 0
		var sum_hi: int = 0
		for i: int in lo.size():
			sum_lo += lo[i]
			sum_hi += hi[i]
		var f: float = 0.5 if sum_hi == sum_lo else float(length - sum_lo) / float(sum_hi - sum_lo)
		var target: PackedFloat32Array = PackedFloat32Array()
		for i: int in lo.size():
			var g: float = f if rng == null else clampf(f + rng.randf_range(-0.5, 0.5), 0.0, 1.0)
			target.append(lerpf(float(lo[i]), float(hi[i]), g))
		var scored: Array = []
		for s: PackedInt32Array in all:
			var d: float = 0.0
			for i: int in s.size():
				d += (s[i] - target[i]) * (s[i] - target[i])
			scored.append([d, s])
		scored.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
		var out: Array[PackedInt32Array] = []
		for e: Array in scored.slice(0, TRIES_PER_SPLIT):
			out.append(e[1])
		return out

	func _enumerate(lo: PackedInt32Array, hi: PackedInt32Array, left: int, i: int, prefix: PackedInt32Array,
			out: Array[PackedInt32Array]) -> void:
		if out.size() >= SPLITS_MAX:
			return
		if i == lo.size() - 1:
			if left >= lo[i] and left <= hi[i]:
				var s: PackedInt32Array = prefix.duplicate()
				s.append(left)
				out.append(s)
			return
		var rest_lo: int = 0
		var rest_hi: int = 0
		for j: int in range(i + 1, lo.size()):
			rest_lo += lo[j]
			rest_hi += hi[j]
		for v: int in range(maxi(lo[i], left - rest_hi), mini(hi[i], left - rest_lo) + 1):
			var s: PackedInt32Array = prefix.duplicate()
			s.append(v)
			_enumerate(lo, hi, left - v, i + 1, s, out)

	## Why [param room_id] cannot take [param rect], or "" when it can.
	func _admit(room_id: StringName, rect: Rect2i, level: int) -> String:
		var spec: RoomSpec = specs[room_id]
		var edge: bool = rect.position.x == 0 or rect.position.y == 0 or rect.end.x == inner.x \
			or rect.end.y == inner.y
		if spec.has_need(&"window") and not edge:
			return "%s needs a window and is inside" % room_id
		var margin: int = LayoutFit._cells(PORT_WIDTH_M * 0.5)
		for p: Array in ports.get(level, []):
			var span: Vector2i = _span_on(rect, p[0])
			if span.y < 0 or p[1] < span.x or p[1] > span.y:
				continue
			if not template.port_rooms.has(room_id):
				return "port %s meets %s" % [p[2], room_id]
			if p[1] - span.x < margin or span.y - p[1] < margin:
				return "port %s is at a corner of %s" % [p[2], room_id]
		for d: DoorSpec in doors_of.get(room_id, []):
			var other: StringName = d.b if d.a == room_id else d.a
			if not rects.has(other):
				continue
			var o: Rect2i = rects[other]
			if level_of[other] == level:
				var wall: PackedVector2Array = LayoutFit.shared_wall(rect, o)
				var need: int = LayoutFit._cells(d.width_m + 2.0 * JAMB_M)
				if wall.is_empty() or (wall[1] - wall[0]).length() < need:
					return "door %s-%s has no wall" % [d.a, d.b]
			else:
				var over: Rect2i = rect.intersection(o)
				var short: int = mini(over.size.x, over.size.y)
				var long: int = maxi(over.size.x, over.size.y)
				var fits: bool = short >= LayoutFit._cells(HATCH_M) if d.kind == &"hatch" \
					else short >= LayoutFit._cells(d.width_m) and long >= LayoutFit._cells(STAIR_RUN_M)
				if not fits:
					return "%s %s-%s has no room" % ["hatch" if d.kind == &"hatch" else "stair", d.a, d.b]
		return ""

	## The span along the outer wall that [param facing] names where [param rect] lies on it; (0, -1) if it does not.
	func _span_on(rect: Rect2i, facing: int) -> Vector2i:
		match facing:
			StructureSocket.FRONT:
				if rect.position.y == 0:
					return Vector2i(rect.position.x, rect.end.x)
			StructureSocket.BACK:
				if rect.end.y == inner.y:
					return Vector2i(rect.position.x, rect.end.x)
			StructureSocket.LEFT:
				if rect.position.x == 0:
					return Vector2i(rect.position.y, rect.end.y)
			StructureSocket.RIGHT:
				if rect.end.x == inner.x:
					return Vector2i(rect.position.y, rect.end.y)
		return Vector2i(0, -1)
