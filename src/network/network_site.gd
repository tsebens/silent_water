class_name NetworkSite
extends Node3D
## Builds the seabed network of a dive from its [NetworkRecord], on every peer: a low-poly swept cable per line along
## its routed polyline, and a [RouteMarkerView] per line. Deterministic from the record and the ground; nothing is synced.
##
## - Sampling: the polyline is resampled to at most [member CableTuning.sample_step_m] (the detail grid's cell) and
##   every sample is seated on [method TerrainSite.height_at], then sunk by a depth that follows the surface
##   ([method TerrainSite.surface_at], [method CableTuning.embed_depth]): a cable is bedded in sand and barely sunk
##   into rock, and never floats.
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


class Piece:
	extends RefCounted
	var node: MeshInstance3D
	var first: int = 0
	var last: int = 0
	var rect: Rect2 = Rect2()


class Line:
	extends RefCounted
	var id: int = 0
	var radius: float = 0.0
	var xz: PackedVector2Array = PackedVector2Array()
	## Seated centre line, one point per sample.
	var points: PackedVector3Array = PackedVector3Array()
	var group: Node3D
	var pieces: Array[Piece] = []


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
	for l: NetworkLine in rec.lines:
		_build_line(l, system)
	for j: NetworkJunction in rec.junctions:
		var v: JunctionVault = JunctionVault.new()
		v.position = Vector3(j.position.x, 0.0, j.position.z)
		v.build(j, system, trunk, _material)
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
	var samples: PackedVector3Array = CableMesh.resample(src.polyline, tuning.sample_step_m)
	for p: Vector3 in samples:
		l.xz.append(Vector2(p.x, p.z))
	l.points.resize(samples.size())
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
		l.pieces.append(p)
		i = p.last
	_lines[src.id] = l
	_seat_cable(l, Rect2(), false)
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


## Seat each sample of [param l] on the ground: height minus the surface's embedding depth. Only the pieces that
## touch [param area] are rebuilt (all of them when [param only_area] is false).
func _seat_cable(l: Line, area: Rect2, only_area: bool) -> void:
	for p: Piece in l.pieces:
		if only_area and not p.rect.grow(l.radius).intersects(area):
			continue
		for k: int in range(p.first, p.last + 1):
			var xz: Vector2 = l.xz[k]
			var s: Vector2 = terrain.surface_at(xz.x, xz.y)
			l.points[k] = Vector3(xz.x, terrain.height_at(xz.x, xz.y) - tuning.embed_depth(l.radius, s.x, s.y), xz.y)
	for p: Piece in l.pieces:
		if only_area and not p.rect.grow(l.radius).intersects(area) and p.node.mesh != null:
			continue
		var seg: PackedVector3Array = l.points.slice(p.first, p.last + 1)
		p.node.mesh = CableMesh.tube(seg, l.radius, tuning.sides)
		var lo: Vector2 = Vector2(INF, INF)
		var hi: Vector2 = Vector2(-INF, -INF)
		for k: int in range(p.first, p.last + 1):
			lo = lo.min(l.xz[k])
			hi = hi.max(l.xz[k])
		p.rect = Rect2(lo, hi - lo)


func _seat_markers(view: RouteMarkerView, area: Rect2, only_area: bool) -> void:
	for c: Node in view.get_children():
		var m: MeshInstance3D = c as MeshInstance3D
		if m == null or m.is_queued_for_deletion():
			continue
		if only_area and not area.has_point(Vector2(m.position.x, m.position.z)):
			continue
		m.position.y = terrain.height_at(m.position.x, m.position.z) + tuning.marker_lift_m


## Re-seat everything within [param area] (world x, z) on the ground as it is now. The hook for ground changes.
func reseat(area: Rect2) -> void:
	if terrain == null:
		return
	for id: Variant in _lines:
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
