class_name NetworkSite
extends Node3D
## Builds the seabed network of a dive from its [NetworkRecord], on every peer: a swept cable per line along its
## routed polyline, with armour bands clamped along it, and a [RouteMarkerView] per line. Deterministic from the record and the ground; nothing is synced.
##
## - Sampling: the polyline is resampled to at most [member CableTuning.sample_step_m] (the detail grid's cell) and
##   every sample gets a support height: the drawn ground ([method TerrainSite.mesh_height_at]) with the cable's
##   underside sunk by a depth that follows the surface ([method TerrainSite.surface_at],
##   [method CableTuning.sink_depth]): a little into sand, barely into rock.
## - Settling: [method CableLay.settle] then lays the cable on its supports as a heavy cable that cannot bend
##   tighter than its gauge's bend radius: it arcs over a crest and bridges a hollow it cannot sag into.
## - Glands: a cable that ends at a junction is clamped level in its gland's plug, [method GlandTable.exit_height]
##   above the vault's ground, and eases down to the seabed from there within its bend radius (#2309).
## - Crossings: cables are laid heaviest first. Where a cable passes over one already laid, the lower cable's top is
##   its support there, so it drapes over.
## - Armour bands: a collar every [method CableGauges.band_spacing_for] metres along the cable, one MultiMesh per
##   piece, drawn within [member CableTuning.band_range_m] of the viewer.
## - Culling: a line's cable is split into pieces of [member CableTuning.piece_samples] samples; [method update_focus]
##   shows those within the terrain's fog distance of the viewer.
## - Ground changes: when a detail tile replaces macro ground, everything near it is re-seated. [signal reseated]
##   announces the area so pieces built by later arcs (vaults, bays) can seat themselves too.

## Area (world x, z) whose ground just changed and was re-seated.
signal reseated(area: Rect2)

@export var tuning: CableTuning = preload("res://src/network/presets/cable_tuning.tres")

var terrain: TerrainSite = null
var record: NetworkRecord = null
var _lines: Dictionary = {}  # line id -> Line
var _views: Dictionary = {}  # line id -> RouteMarkerView
var _vaults: Dictionary = {}  # junction id -> JunctionVault
var _splices: Dictionary = {}  # line id -> BreakSpark
var _material: Material = null
var _order: Array[int] = []  # line ids in the order they are laid: heaviest gauge first, then by id
var _laid: Dictionary = {}  # Vector2i cell -> PackedInt32Array of (line id, sample) pairs: the segments laid there

## Cell (m) of the index of laid cable segments.
const LAID_CELL_M: float = 2.0
## An end that no gland holds.
const NO_CLAMP: Vector3 = Vector3(INF, INF, INF)
## Length of the level hold behind a clamped end, in bend radii: the plug and gland it leaves from, so it leaves level.
const CLAMP_HOLD_RADII: float = 2.0


class Piece:
	extends RefCounted
	var node: MeshInstance3D
	var bands: MultiMeshInstance3D = null
	var first: int = 0
	var last: int = 0
	var rect: Rect2 = Rect2()


class Line:
	extends RefCounted
	var id: int = 0
	var radius: float = 0.0
	var gauge: int = 1
	var band_mesh: ArrayMesh = null
	var bend_radius: float = 1.0
	var xz: PackedVector2Array = PackedVector2Array()
	## Horizontal distance along the route to each sample (m).
	var dist: PackedFloat64Array = PackedFloat64Array()
	## Seated centre line, one point per sample.
	var points: PackedVector3Array = PackedVector3Array()
	## Distance along the seated cable to each sample (m).
	var lengths: PackedFloat32Array = PackedFloat32Array()
	var group: Node3D
	var pieces: Array[Piece] = []
	## Where each end is clamped in a gland: the junction's centre (x, z) with the plug end's height above the vault's
	## ground in y. [constant NO_CLAMP] for an end that is not at a gland (an off-map line's far end).
	var clamp_start: Vector3 = NO_CLAMP
	var clamp_end: Vector3 = NO_CLAMP


## Build the cables, marker views, junction vaults and splice points for [param rec] on [param ground].
## [param system] is the [NetworkSystem] they follow; null in a bare scene (markers stay at their dead colour).
## [param trunk] is the sub's lock-out trunk, wired to each hard dock.
func build(rec: NetworkRecord, ground: TerrainSite, system: Node = null, trunk: LockoutTrunk = null) -> void:
	clear()
	record = rec
	terrain = ground
	if rec == null or ground == null:
		return
	if tuning == null:
		tuning = CableTuning.new()
	_material = WorldRoleMaterial.lookup(tuning.role)
	if ground.detail_tile_applied.is_connected(_on_tile) == false:
		ground.detail_tile_applied.connect(_on_tile)
	var in_order: Array[NetworkLine] = rec.lines.duplicate()
	in_order.sort_custom(func(a: NetworkLine, b: NetworkLine) -> bool:
		return a.gauge > b.gauge if a.gauge != b.gauge else a.id < b.id)
	for l: NetworkLine in in_order:
		_build_line(l, system)
		_order.append(l.id)
	for j: NetworkJunction in rec.junctions:
		var v: JunctionVault = JunctionVault.new()
		v.position = Vector3(j.position.x, 0.0, j.position.z)
		v.build(j, system, trunk)
		add_child(v)
		v.seat(ground)
		_vaults[j.id] = v
	for l: NetworkLine in rec.lines:
		var sp: BreakSpark = BreakSpark.at_break(l)
		if sp == null:
			continue
		sp.system = system
		sp.name = "Splice_%d" % l.id
		add_child(sp)
		_splices[l.id] = sp
		sp.position.y = ground.height_at(sp.position.x, sp.position.z) + tuning.marker_lift_m
	WorldRoleMaterial.mark_world(self)


func clear() -> void:
	if terrain != null and is_instance_valid(terrain) and terrain.detail_tile_applied.is_connected(_on_tile):
		terrain.detail_tile_applied.disconnect(_on_tile)
	for c: Node in get_children():
		remove_child(c)
		c.free()
	_lines.clear()
	_order.clear()
	_laid.clear()
	_views.clear()
	_vaults.clear()
	_splices.clear()
	record = null


func line_count() -> int:
	return _lines.size()


## Seated centre points of a line's cable (empty when there is none).
func cable_points(line_id: int) -> PackedVector3Array:
	var l: Line = _lines.get(line_id) as Line
	return PackedVector3Array() if l == null else l.points


func cable_radius(line_id: int) -> float:
	var l: Line = _lines.get(line_id) as Line
	return 0.0 if l == null else l.radius


## The armour bands of a line's cable, one MultiMeshInstance3D per piece (empty when its gauge has none).
func cable_bands(line_id: int) -> Array[MultiMeshInstance3D]:
	var out: Array[MultiMeshInstance3D] = []
	var l: Line = _lines.get(line_id) as Line
	if l != null:
		for p: Piece in l.pieces:
			if p.bands != null:
				out.append(p.bands)
	return out


## The line's cable pieces (MeshInstance3D).
func cable_pieces(line_id: int) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	var l: Line = _lines.get(line_id) as Line
	if l != null:
		for p: Piece in l.pieces:
			out.append(p.node)
	return out


func marker_view(line_id: int) -> RouteMarkerView:
	return _views.get(line_id) as RouteMarkerView


func vault(junction_id: int) -> JunctionVault:
	return _vaults.get(junction_id) as JunctionVault


func vault_count() -> int:
	return _vaults.size()


## The splice point at a line's break, or null when the line has none.
func splice_point(line_id: int) -> BreakSpark:
	return _splices.get(line_id) as BreakSpark


func _build_line(src: NetworkLine, system: Node) -> void:
	var l: Line = Line.new()
	l.id = src.id
	l.radius = tuning.radius_for(src.gauge)
	l.gauge = src.gauge
	l.bend_radius = CableGauges.bend_radius_for(src.gauge)
	var spacing: float = CableGauges.band_spacing_for(src.gauge)
	var band_material: Material = null
	if spacing > 0.0:
		l.band_mesh = CableMesh.band(l.radius, l.radius * CableGauges.band_radius_factor_for(src.gauge),
				l.radius * 2.0 * CableGauges.band_length_factor_for(src.gauge), tuning.sides)
		band_material = WorldRoleMaterial.lookup(CableGauges.band_role_for(src.gauge))
	l.clamp_start = _clamp_at(src.from_junction)
	l.clamp_end = _clamp_at(src.to_junction)
	var samples: PackedVector3Array = CableMesh.resample(src.polyline, tuning.sample_step_m)
	for p: Vector3 in samples:
		var here: Vector2 = Vector2(p.x, p.z)
		l.dist.append(0.0 if l.xz.is_empty() else l.dist[l.dist.size() - 1] + here.distance_to(l.xz[l.xz.size() - 1]))
		l.xz.append(here)
	l.points.resize(samples.size())
	l.lengths.resize(samples.size())
	l.group = Node3D.new()
	l.group.name = "Cable_%d" % src.id
	add_child(l.group)
	var per: int = maxi(tuning.piece_samples, 2)
	var i: int = 0
	var n: int = samples.size()
	while i < n - 1:
		var p: Piece = Piece.new()
		p.first = i
		p.last = mini(i + per - 1, n - 1)
		p.node = MeshInstance3D.new()
		p.node.name = "Piece_%d" % l.pieces.size()
		p.node.material_override = _material
		l.group.add_child(p.node)
		if l.band_mesh != null:
			p.bands = MultiMeshInstance3D.new()
			p.bands.name = "Bands_%d" % l.pieces.size()
			p.bands.material_override = band_material
			p.bands.visibility_range_end = tuning.band_range_m
			p.bands.multimesh = MultiMesh.new()
			p.bands.multimesh.transform_format = MultiMesh.TRANSFORM_3D
			p.bands.multimesh.mesh = l.band_mesh
			l.group.add_child(p.bands)
		l.pieces.append(p)
		i = p.last
	_lines[src.id] = l
	_seat_cable(l, Rect2(), false)
	_index_laid(l)
	var view: RouteMarkerView = RouteMarkerView.new()
	view.name = "Markers_%d" % src.id
	view.line_id = src.id
	view.system = system
	add_child(view)
	if view.marker_count() == 0 and not src.markers.is_empty():
		var graph: NetworkGraph = null
		var rt: NetworkRuntimeTuning = null
		if system != null:
			graph = system.get(&"graph") as NetworkGraph
			rt = system.get(&"tuning") as NetworkRuntimeTuning
		view.bind(graph, rt, src)
	_views[src.id] = view
	_seat_markers(view, Rect2(), false)


## Lay [param l] on the ground: every sample's support height, then [method CableLay.settle]. Only the stretch
## within [member CableTuning.settle_margin_m] of [param area] is laid again and only its pieces rebuilt (the whole
## cable when [param only_area] is false).
func _seat_cable(l: Line, area: Rect2, only_area: bool) -> void:
	var n: int = l.xz.size()
	if n < 2:
		return
	var lo: int = 0
	var hi: int = n - 1
	if only_area:
		var near: Rect2 = area.grow(tuning.settle_margin_m)
		lo = n
		hi = -1
		for k: int in n:
			if near.has_point(l.xz[k]):
				lo = mini(lo, k)
				hi = maxi(hi, k)
		if hi < lo:
			return
	var support: PackedFloat64Array = PackedFloat64Array()
	support.resize(hi - lo + 1)
	for k: int in range(lo, hi + 1):
		var xz: Vector2 = l.xz[k]
		var s: Vector2 = terrain.surface_at(xz.x, xz.y)
		support[k - lo] = maxf(terrain.mesh_height_at(xz.x, xz.y) + tuning.centre_lift(l.radius, s.x, s.y),
				_laid_support(l, xz))
	var dist: PackedFloat64Array = l.dist.slice(lo, hi + 1)
	# A clamped end is held level behind it, as in its gland, so the cable leaves the gland level.
	var step: float = maxf(tuning.sample_step_m, 0.01)
	var hold: int = int(ceil(CLAMP_HOLD_RADII * l.bend_radius / step))
	var front: int = 0
	var clamps: PackedInt32Array = PackedInt32Array()
	if lo == 0 and l.clamp_start != NO_CLAMP:
		var pin: float = _clamp_height(l.clamp_start)
		support[0] = maxf(support[0], pin)
		var ext_d: PackedFloat64Array = PackedFloat64Array()
		var ext_s: PackedFloat64Array = PackedFloat64Array()
		for i: int in range(hold, 0, -1):
			ext_d.append(dist[0] - i * step)
			ext_s.append(pin)
		ext_d.append_array(dist)
		ext_s.append_array(support)
		dist = ext_d
		support = ext_s
		front = hold
		clamps.append(hold)
	if hi == n - 1 and l.clamp_end != NO_CLAMP:
		var pin: float = _clamp_height(l.clamp_end)
		var last: int = support.size() - 1
		support[last] = maxf(support[last], pin)
		var end_d: float = dist[last]
		clamps.append(last)
		for i: int in range(1, hold + 1):
			dist.append(end_d + i * step)
			support.append(pin)
	var y: PackedFloat64Array = CableLay.settle(dist, support, l.bend_radius, clamps).slice(front, front + hi - lo + 1)
	# A stretch cut out of a longer cable is not trusted at its cut ends, where the cable beyond would have held it
	# up: only the middle is kept.
	var trim: int = int(tuning.settle_margin_m * 0.5 / maxf(tuning.sample_step_m, 0.01))
	var keep_lo: int = lo if lo == 0 else mini(lo + trim, hi)
	var keep_hi: int = hi if hi == n - 1 else maxi(hi - trim, keep_lo)
	for k: int in range(keep_lo, keep_hi + 1):
		l.points[k] = Vector3(l.xz[k].x, y[k - lo], l.xz[k].y)
	lo = keep_lo
	hi = keep_hi
	for k: int in range(1, n):
		l.lengths[k] = l.lengths[k - 1] + l.points[k].distance_to(l.points[k - 1])
	var last_piece: int = l.pieces.size() - 1
	for i: int in l.pieces.size():
		var p: Piece = l.pieces[i]
		if p.node.mesh != null and (p.last < lo or p.first > hi):
			continue
		var seg: PackedVector3Array = l.points.slice(p.first, p.last + 1)
		var drawn: PackedVector3Array = PackedVector3Array()
		for k: int in CableMesh.simplify(seg, tuning.mesh_tolerance_m):
			drawn.append(seg[k])
		p.node.mesh = CableMesh.tube(drawn, l.radius, tuning.sides, l.lengths[p.first], i == 0, i == last_piece)
		if p.bands != null:
			var xf: Array[Transform3D] = CableMesh.band_transforms(l.points, l.lengths, p.first, p.last,
					CableGauges.band_spacing_for(l.gauge))
			var mm: MultiMesh = p.bands.multimesh
			mm.instance_count = xf.size()
			for b: int in xf.size():
				mm.set_instance_transform(b, xf[b])
		var corner: Vector2 = Vector2(INF, INF)
		var far: Vector2 = Vector2(-INF, -INF)
		for k: int in range(p.first, p.last + 1):
			corner = corner.min(l.xz[k])
			far = far.max(l.xz[k])
		p.rect = Rect2(corner, far - corner)


## The clamp of a cable end at junction [param junction_id]'s gland: the junction's centre (x, z) and the plug end's
## height above its ground. [constant NO_CLAMP] for no junction.
func _clamp_at(junction_id: int) -> Vector3:
	if junction_id < 0 or record == null:
		return NO_CLAMP
	var j: NetworkJunction = record.junction(junction_id)
	if j == null:
		return NO_CLAMP
	return Vector3(j.position.x, GlandTable.exit_height(j.size), j.position.z)


## World height of a clamped end: the plug's end over the ground its vault is seated on ([method JunctionVault.seat]).
func _clamp_height(c: Vector3) -> float:
	return terrain.height_at(c.x, c.z) + c.y


## Enter the segments of [param l] in the index of laid cable, so a cable laid after it can find where it crosses.
func _index_laid(l: Line) -> void:
	var reach: float = l.radius * 2.0
	for k: int in range(l.xz.size() - 1):
		var a: Vector2 = l.xz[k]
		var b: Vector2 = l.xz[k + 1]
		var c0: Vector2i = Vector2i(((a.min(b) - Vector2(reach, reach)) / LAID_CELL_M).floor())
		var c1: Vector2i = Vector2i(((a.max(b) + Vector2(reach, reach)) / LAID_CELL_M).floor())
		for cz: int in range(c0.y, c1.y + 1):
			for cx: int in range(c0.x, c1.x + 1):
				var cell: Vector2i = Vector2i(cx, cz)
				var held: PackedInt32Array = _laid.get(cell, PackedInt32Array()) as PackedInt32Array
				held.append(l.id)
				held.append(k)
				_laid[cell] = held


## The lowest the centre of [param l] can sit at [param at] for the cables laid before it: the top of any it passes
## over, plus its own radius. -INF where it crosses none.
func _laid_support(l: Line, at: Vector2) -> float:
	var held: Variant = _laid.get(Vector2i((at / LAID_CELL_M).floor()))
	if held == null:
		return -INF
	var pairs: PackedInt32Array = held as PackedInt32Array
	var best: float = -INF
	for i: int in range(0, pairs.size(), 2):
		if pairs[i] == l.id:
			continue
		var other: Line = _lines[pairs[i]] as Line
		var k: int = pairs[i + 1]
		var a: Vector2 = other.xz[k]
		var ab: Vector2 = other.xz[k + 1] - a
		var len2: float = ab.length_squared()
		var t: float = clampf((at - a).dot(ab) / len2, 0.0, 1.0) if len2 > 0.0 else 0.0
		if (a + ab * t).distance_to(at) <= l.radius + other.radius:
			best = maxf(best, lerpf(other.points[k].y, other.points[k + 1].y, t) + other.radius + l.radius)
	return best


func _seat_markers(view: RouteMarkerView, area: Rect2, only_area: bool) -> void:
	for c: Node in view.get_children():
		var m: Node3D = c as Node3D
		if m == null or m.is_queued_for_deletion():
			continue
		if only_area and not area.has_point(Vector2(m.position.x, m.position.z)):
			continue
		m.position.y = terrain.height_at(m.position.x, m.position.z) + tuning.marker_lift_m


## Re-seat everything within [param area] (world x, z) on the ground as it is now. The hook for ground changes.
func reseat(area: Rect2) -> void:
	if terrain == null:
		return
	for id: int in _order:  # in laying order, so a cable settles on the lower cable's new line
		_seat_cable(_lines[id] as Line, area, true)
	for id: Variant in _views:
		_seat_markers(_views[id] as RouteMarkerView, area, true)
	for id: Variant in _vaults:
		var v: JunctionVault = _vaults[id] as JunctionVault
		if area.has_point(Vector2(v.position.x, v.position.z)):
			v.seat(terrain)
	for id: Variant in _splices:
		var sp: BreakSpark = _splices[id] as BreakSpark
		if area.has_point(Vector2(sp.position.x, sp.position.z)):
			sp.position.y = terrain.height_at(sp.position.x, sp.position.z) + tuning.marker_lift_m
	reseated.emit(area)


func _on_tile(area: Rect2) -> void:
	reseat(area)


## Show the cable pieces within the terrain's fog distance of [param view_pos].
func update_focus(view_pos: Vector3) -> void:
	if terrain == null:
		return
	var limit: float = terrain.fog_distance + terrain.fog_margin
	var v: Vector2 = Vector2(view_pos.x, view_pos.z)
	for id: Variant in _lines:
		for p: Piece in (_lines[id] as Line).pieces:
			var dx: float = maxf(maxf(p.rect.position.x - v.x, v.x - p.rect.end.x), 0.0)
			var dz: float = maxf(maxf(p.rect.position.y - v.y, v.y - p.rect.end.y), 0.0)
			p.node.visible = sqrt(dx * dx + dz * dz) <= limit
			if p.bands != null:
				p.bands.visible = p.node.visible
