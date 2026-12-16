class_name StructureDef
extends Resource
## One shell in the structure library (docs/station_generation.md, "The four definitions"). Made offline; at load
## the generator picks and places it. A shell from the shell library (M32.7, `tools/structure_kit/shells.py`) also names
## its model and carries the interior envelope measured from it.
##
## Frame: the footprint is [member size_cells] on the 0.5 m grid, x across the width, y from front to back; the
## front faces -Z, toward a drop for an edge structure.

const GRID_M: float = 0.5
## &"compact" is a self-contained small station: the fallback ladder's last rung.
const KINDS: Array[StringName] = [&"habitat", &"lab", &"maintenance", &"dock", &"reactor", &"mast", &"compact"]
## How it meets the ground. A grounded shell stands wholly on the ground; a cantilevered one hangs its front over a
## drop from a supported back. Siting puts either's supported part on a slab or on stilts, by the gap under it.
const SUPPORTS: Array[StringName] = [&"ground", &"cantilever"]
## Ground it suits, for picking (M32.2).
const SITE_TAGS: Array[StringName] = [&"flat", &"slope", &"edge", &"sheltered"]

@export var id: StringName = &""
@export var kind: StringName = &"habitat"
## Footprint in 0.5 m cells (width, depth).
@export var size_cells: Vector2i = Vector2i(40, 30)
@export var levels: int = 1
@export var support: StringName = &"ground"
## Tallest stilts the shell may stand on: the most ground relief under it that siting accepts (m).
@export var stilt_max_m: float = 8.0
## Cantilever only: depth from the front that hangs unsupported, in cells.
@export var overhang_cells: int = 0
@export var site_tags: Array[StringName] = []
@export var sockets: Array[StructureSocket] = []
## Outer wall, in cells: without an [member interior], the interior envelope is the footprint inset by this on every
## side.
@export var wall_cells: int = 2
## The interior envelope in cells, in the footprint's frame (x across the width, y from front to back), as measured
## from the shell's model. Empty for a footprint-only definition: then [member wall_cells] gives it.
@export var interior: Rect2i = Rect2i()
## The shell's model (a GLB built by `tools/structure_kit/shells.py`), centred on the footprint, front toward -Z, its
## floor at y 0. Empty for a footprint-only definition.
@export_file("*.glb") var model: String = ""
## Floor to ceiling on every level (m).
@export var level_height_m: float = 3.0
## Layout templates proven to fit this shell: the fit table (M32.6), written by `tools/station_fit.gd`.
@export var layouts: Array[StringName] = []


## The interior envelope of every level, in cells: the box rooms tile.
func interior_cells() -> Vector2i:
	return interior_rect().size


## The interior envelope of every level as a rectangle of cells in the footprint's frame.
func interior_rect() -> Rect2i:
	if interior.has_area():
		return interior
	return Rect2i(Vector2i(wall_cells, wall_cells), size_cells - Vector2i(wall_cells, wall_cells) * 2)


func size_m() -> Vector2:
	return Vector2(size_cells) * GRID_M


func area_m2() -> float:
	var s: Vector2 = size_m()
	return s.x * s.y


## Distance from the footprint's centre to a corner (m).
func half_diagonal_m() -> float:
	return size_m().length() * 0.5


## Sockets of [param socket_kind].
func sockets_of(socket_kind: StringName) -> Array[StructureSocket]:
	var out: Array[StructureSocket] = []
	for s: StructureSocket in sockets:
		if s != null and s.kind == socket_kind:
			out.append(s)
	return out


## Problems with the definition. Empty when fine.
func problems() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var tag: String = str(id) if id != &"" else "(no id)"
	if id == &"":
		out.append("structure has no id")
	if not KINDS.has(kind):
		out.append("%s: unknown kind %s" % [tag, kind])
	if not SUPPORTS.has(support):
		out.append("%s: unknown support %s" % [tag, support])
	if size_cells.x < 1 or size_cells.y < 1:
		out.append("%s: empty footprint" % tag)
	if levels < 1:
		out.append("%s: needs at least one level" % tag)
	var inner: Rect2i = interior_rect()
	if inner.size.x < 1 or inner.size.y < 1 or (not interior.has_area() and wall_cells < 1):
		out.append("%s: wall leaves no interior" % tag)
	elif not Rect2i(Vector2i.ZERO, size_cells).encloses(inner):
		out.append("%s: interior runs outside the footprint" % tag)
	if model != "" and not ResourceLoader.exists(model):
		out.append("%s: model %s is missing" % [tag, model])
	if stilt_max_m < 0.0:
		out.append("%s: negative stilt height" % tag)
	if support == &"cantilever":
		if overhang_cells < 1 or overhang_cells >= size_cells.y:
			out.append("%s: cantilever overhang must be inside the footprint's depth" % tag)
	elif overhang_cells != 0:
		out.append("%s: only a cantilever overhangs" % tag)
	for t: StringName in site_tags:
		if not SITE_TAGS.has(t):
			out.append("%s: unknown site tag %s" % [tag, t])
	var seen: Dictionary = {}
	for s: StructureSocket in sockets:
		if s == null:
			out.append("%s: null socket" % tag)
			continue
		if seen.has(s.id) or s.id == &"":
			out.append("%s: socket id missing or repeated: %s" % [tag, s.id])
		seen[s.id] = true
		if not StructureSocket.KINDS.has(s.kind):
			out.append("%s: socket %s has unknown kind %s" % [tag, s.id, s.kind])
		if not s.on_edge(size_cells):
			out.append("%s: socket %s is not on the edge it faces" % [tag, s.id])
		if s.level < 0 or s.level >= levels:
			out.append("%s: socket %s is on a level the structure lacks" % [tag, s.id])
	if kind != &"mast" and sockets_of(&"tunnel").is_empty():
		out.append("%s: needs a tunnel socket" % tag)
	if (kind == &"dock" or kind == &"compact") and sockets_of(&"collar").is_empty():
		out.append("%s: a dock or compact station needs a collar socket" % tag)
	return out
