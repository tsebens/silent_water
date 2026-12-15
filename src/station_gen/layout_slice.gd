class_name LayoutSlice
extends RefCounted
## One node of a level's slicing tree (docs/station_generation.md, "Rooms"). A level's interior is cut into strips
## along one axis, each strip into rooms or further strips along the other, so every room is a rectangle, the rooms
## tile the interior with no gaps or overlaps, and neighbours share walls. Room sizes flex inside their ranges; the
## tree (the order of rooms) never changes.
##
## Written as text on the template: a room id is a leaf; `x(a b c)` lays its parts side by side across the width
## (x), `z(a b c)` from front to back (z). For example `z(x(commons galley) hall x(stores stair refuge))`.

const AXIS_X: int = 0
const AXIS_Z: int = 1

## A leaf's room id; empty on a split.
var room: StringName = &""
## The split's axis, [constant AXIS_X] or [constant AXIS_Z]; unused on a leaf.
var axis: int = AXIS_X
var parts: Array[LayoutSlice] = []


func is_leaf() -> bool:
	return room != &""


## Room ids under this node, in order.
func rooms() -> Array[StringName]:
	var out: Array[StringName] = []
	if is_leaf():
		out.append(room)
	else:
		for p: LayoutSlice in parts:
			out.append_array(p.rooms())
	return out


## The sizes this node can take, in cells: (min x, max x, min z, max z). A leaf takes its room's range; a split
## sums its parts along its axis and takes the overlap of their ranges across it. Empty (min above max) when the
## parts cannot share a cross size. [param specs] maps room ids to [RoomSpec].
func box(specs: Dictionary) -> Vector4i:
	if is_leaf():
		var r: RoomSpec = specs.get(room)
		if r == null:
			return Vector4i(1, 0, 1, 0)
		return Vector4i(r.min_cells.x, r.max_cells.x, r.min_cells.y, r.max_cells.y)
	var along_lo: int = 0
	var along_hi: int = 0
	var cross_lo: int = 0
	var cross_hi: int = 1 << 30
	for p: LayoutSlice in parts:
		var b: Vector4i = p.box(specs)
		if axis == AXIS_X:
			along_lo += b.x
			along_hi += b.y
			cross_lo = maxi(cross_lo, b.z)
			cross_hi = mini(cross_hi, b.w)
		else:
			along_lo += b.z
			along_hi += b.w
			cross_lo = maxi(cross_lo, b.x)
			cross_hi = mini(cross_hi, b.y)
	if axis == AXIS_X:
		return Vector4i(along_lo, along_hi, cross_lo, cross_hi)
	return Vector4i(cross_lo, cross_hi, along_lo, along_hi)


## The tree as text, the inverse of [method parse].
func text() -> String:
	if is_leaf():
		return str(room)
	var bits: PackedStringArray = PackedStringArray()
	for p: LayoutSlice in parts:
		bits.append(p.text())
	return "%s(%s)" % ["x" if axis == AXIS_X else "z", " ".join(bits)]


## Parses a tree from [param source]. Returns null and appends to [param errors] when it is malformed.
static func parse(source: String, errors: PackedStringArray = PackedStringArray()) -> LayoutSlice:
	var tokens: PackedStringArray = _tokens(source)
	var at: Array[int] = [0]
	var node: LayoutSlice = _read(tokens, at, errors)
	if node != null and at[0] != tokens.size():
		errors.append("unexpected '%s' after the tree in '%s'" % [tokens[at[0]], source])
		return null
	return node


static func _tokens(source: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var word: String = ""
	for ch: String in source:
		if ch == "(" or ch == ")" or ch == " " or ch == "\t" or ch == "\n":
			if word != "":
				out.append(word)
				word = ""
			if ch == "(" or ch == ")":
				out.append(ch)
		else:
			word += ch
	if word != "":
		out.append(word)
	return out


static func _read(tokens: PackedStringArray, at: Array[int], errors: PackedStringArray) -> LayoutSlice:
	if at[0] >= tokens.size():
		errors.append("the tree ends early")
		return null
	var t: String = tokens[at[0]]
	at[0] += 1
	if t == "(" or t == ")":
		errors.append("unexpected '%s'" % t)
		return null
	var node: LayoutSlice = LayoutSlice.new()
	var opens: bool = at[0] < tokens.size() and tokens[at[0]] == "("
	if not opens:
		node.room = StringName(t)
		return node
	if t != "x" and t != "z":
		errors.append("a split is x(...) or z(...), not %s(...)" % t)
		return null
	node.axis = AXIS_X if t == "x" else AXIS_Z
	at[0] += 1
	while at[0] < tokens.size() and tokens[at[0]] != ")":
		var part: LayoutSlice = _read(tokens, at, errors)
		if part == null:
			return null
		node.parts.append(part)
	if at[0] >= tokens.size():
		errors.append("a split is not closed")
		return null
	at[0] += 1
	if node.parts.size() < 2:
		errors.append("%s(...) needs at least two parts" % t)
		return null
	return node
