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
var _lines: Dictionary = {}  # line id -> CableRun
var _views: Dictionary = {}  # line id -> RouteMarkerView
var _vaults: Dictionary = {}  # junction id -> JunctionVault
var _splices: Dictionary = {}  # line id -> BreakSpark
var _material: Material = null
var _order: Array[int] = []  # line ids in the order they are laid: heaviest gauge first, then by id
var _bed: CableBed = CableBed.new()  # the cables laid so far, for crossings
var _clamps: Dictionary = {}  # line id -> [start, end]: each end's clamp ([method _clamp_at])

## An end that no gland holds.
const NO_CLAMP: Vector3 = Vector3(INF, INF, INF)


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
	_bed.clear()
	_clamps.clear()
	_views.clear()
	_vaults.clear()
	_splices.clear()
	record = null


func line_count() -> int:
	return _lines.size()


## Seated centre points of a line's cable (empty when there is none).
func cable_points(line_id: int) -> PackedVector3Array:
	var l: CableRun = _lines.get(line_id) as CableRun
	return PackedVector3Array() if l == null else l.points


func cable_radius(line_id: int) -> float:
	var l: CableRun = _lines.get(line_id) as CableRun
	return 0.0 if l == null else l.radius


## The armour bands of a line's cable, one MultiMeshInstance3D per piece (empty when its gauge has none).
func cable_bands(line_id: int) -> Array[MultiMeshInstance3D]:
	var out: Array[MultiMeshInstance3D] = []
	var l: CableRun = _lines.get(line_id) as CableRun
	if l != null:
		for p: CableRun.Piece in l.pieces:
			if p.bands != null:
				out.append(p.bands)
	return out


## The line's cable pieces (MeshInstance3D).
func cable_pieces(line_id: int) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	var l: CableRun = _lines.get(line_id) as CableRun
	if l != null:
		for p: CableRun.Piece in l.pieces:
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
	var l: CableRun = CableRun.create(src.id, src.polyline, src.gauge, tuning, _material, "Cable_%d" % src.id)
	_clamps[src.id] = [_clamp_at(src.from_junction), _clamp_at(src.to_junction)]
	add_child(l.group)
	_lines[src.id] = l
	_seat_cable(l, Rect2(), false)
	_bed.add(l)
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


## Lay [param l] on the ground ([method CableRun.seat]): a sample's support is the drawn ground with the cable sunk
## as its surface takes it, or the top of a cable laid before it; its ends are held in their glands. Only the stretch
## near [param area] is laid again (the whole cable when [param only_area] is false).
func _seat_cable(l: CableRun, area: Rect2, only_area: bool) -> void:
	var clamps: Array = _clamps[l.id]
	l.clamp_start = NAN if clamps[0] == NO_CLAMP else _clamp_height(clamps[0])
	l.clamp_end = NAN if clamps[1] == NO_CLAMP else _clamp_height(clamps[1])
	l.seat(func(xz: Vector2) -> float:
		var s: Vector2 = terrain.surface_at(xz.x, xz.y)
		return maxf(terrain.mesh_height_at(xz.x, xz.y) + tuning.centre_lift(l.radius, s.x, s.y), _bed.support(l, xz)),
		tuning, area, only_area)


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
		_seat_cable(_lines[id] as CableRun, area, true)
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
		for p: CableRun.Piece in (_lines[id] as CableRun).pieces:
			var dx: float = maxf(maxf(p.rect.position.x - v.x, v.x - p.rect.end.x), 0.0)
			var dz: float = maxf(maxf(p.rect.position.y - v.y, v.y - p.rect.end.y), 0.0)
			p.node.visible = sqrt(dx * dx + dz * dz) <= limit
			if p.bands != null:
				p.bands.visible = p.node.visible
