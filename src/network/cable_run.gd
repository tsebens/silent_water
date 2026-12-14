class_name CableRun
extends RefCounted
## One laid cable: a route's samples, settled on what lies under them as a heavy cable ([CableLay]) and drawn as a
## swept tube in pieces with its armour bands ([CableMesh]). The owner ([NetworkSite] for the network's lines,
## [SiteCables] for a site's own) says what supports it and where its ends are held.

class Piece:
	extends RefCounted
	var node: MeshInstance3D
	var bands: MultiMeshInstance3D = null
	var first: int = 0
	var last: int = 0
	var rect: Rect2 = Rect2()


## Length of the level hold behind a clamped end, in bend radii: the plug and gland it leaves from, so it leaves level.
const CLAMP_HOLD_RADII: float = 2.0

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
## The cable's nodes: add it to the tree.
var group: Node3D
var pieces: Array[Piece] = []
## The height each end is held at, level, in its gland's plug. NAN for an end no gland holds.
var clamp_start: float = NAN
var clamp_end: float = NAN


## A cable of [param gauge] along [param polyline] (only its x and z are kept; [method seat] gives the heights),
## not yet seated. [param material] is the cable's own; its bands take their gauge's role material.
static func create(id_: int, polyline: PackedVector3Array, gauge_: int, tuning: CableTuning, material: Material,
		node_name: String) -> CableRun:
	var l: CableRun = CableRun.new()
	l.id = id_
	l.radius = tuning.radius_for(gauge_)
	l.gauge = gauge_
	l.bend_radius = CableGauges.bend_radius_for(gauge_)
	var spacing: float = CableGauges.band_spacing_for(gauge_)
	var band_material: Material = null
	if spacing > 0.0:
		l.band_mesh = CableMesh.band(l.radius, l.radius * CableGauges.band_radius_factor_for(gauge_),
				l.radius * 2.0 * CableGauges.band_length_factor_for(gauge_), tuning.sides)
		band_material = WorldRoleMaterial.lookup(CableGauges.band_role_for(gauge_))
	var samples: PackedVector3Array = CableMesh.resample(polyline, tuning.sample_step_m)
	for p: Vector3 in samples:
		var here: Vector2 = Vector2(p.x, p.z)
		l.dist.append(0.0 if l.xz.is_empty() else l.dist[l.dist.size() - 1] + here.distance_to(l.xz[l.xz.size() - 1]))
		l.xz.append(here)
	l.points.resize(samples.size())
	l.lengths.resize(samples.size())
	l.group = Node3D.new()
	l.group.name = node_name
	var per: int = maxi(tuning.piece_samples, 2)
	var i: int = 0
	var n: int = samples.size()
	while i < n - 1:
		var p: Piece = Piece.new()
		p.first = i
		p.last = mini(i + per - 1, n - 1)
		p.node = MeshInstance3D.new()
		p.node.name = "Piece_%d" % l.pieces.size()
		p.node.material_override = material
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
	return l


## Lay the cable: every sample's support height from [param support] (a Callable taking the sample's (x, z) as a
## Vector2 and returning the lowest the cable's centre can sit there), then [method CableLay.settle]. Only the stretch
## within [member CableTuning.settle_margin_m] of [param area] is laid again and only its pieces rebuilt (the whole
## cable when [param only_area] is false).
func seat(support_at: Callable, tuning: CableTuning, area: Rect2 = Rect2(), only_area: bool = false) -> void:
	var n: int = xz.size()
	if n < 2:
		return
	var lo: int = 0
	var hi: int = n - 1
	if only_area:
		var near: Rect2 = area.grow(tuning.settle_margin_m)
		lo = n
		hi = -1
		for k: int in n:
			if near.has_point(xz[k]):
				lo = mini(lo, k)
				hi = maxi(hi, k)
		if hi < lo:
			return
	var support: PackedFloat64Array = PackedFloat64Array()
	support.resize(hi - lo + 1)
	for k: int in range(lo, hi + 1):
		support[k - lo] = support_at.call(xz[k])
	var d: PackedFloat64Array = dist.slice(lo, hi + 1)
	# A clamped end is held level behind it, as in its gland, so the cable leaves the gland level.
	var step: float = maxf(tuning.sample_step_m, 0.01)
	var hold: int = int(ceil(CLAMP_HOLD_RADII * bend_radius / step))
	var front: int = 0
	var clamps: PackedInt32Array = PackedInt32Array()
	if lo == 0 and not is_nan(clamp_start):
		var pin: float = clamp_start
		support[0] = maxf(support[0], pin)
		var ext_d: PackedFloat64Array = PackedFloat64Array()
		var ext_s: PackedFloat64Array = PackedFloat64Array()
		for i: int in range(hold, 0, -1):
			ext_d.append(d[0] - i * step)
			ext_s.append(pin)
		ext_d.append_array(d)
		ext_s.append_array(support)
		d = ext_d
		support = ext_s
		front = hold
		clamps.append(hold)
	if hi == n - 1 and not is_nan(clamp_end):
		var pin: float = clamp_end
		var last: int = support.size() - 1
		support[last] = maxf(support[last], pin)
		var end_d: float = d[last]
		clamps.append(last)
		for i: int in range(1, hold + 1):
			d.append(end_d + i * step)
			support.append(pin)
	var y: PackedFloat64Array = CableLay.settle(d, support, bend_radius, clamps).slice(front, front + hi - lo + 1)
	# A stretch cut out of a longer cable is not trusted at its cut ends, where the cable beyond would have held it
	# up: only the middle is kept.
	var trim: int = int(tuning.settle_margin_m * 0.5 / maxf(tuning.sample_step_m, 0.01))
	var keep_lo: int = lo if lo == 0 else mini(lo + trim, hi)
	var keep_hi: int = hi if hi == n - 1 else maxi(hi - trim, keep_lo)
	for k: int in range(keep_lo, keep_hi + 1):
		points[k] = Vector3(xz[k].x, y[k - lo], xz[k].y)
	lo = keep_lo
	hi = keep_hi
	for k: int in range(1, n):
		lengths[k] = lengths[k - 1] + points[k].distance_to(points[k - 1])
	var last_piece: int = pieces.size() - 1
	for i: int in pieces.size():
		var p: Piece = pieces[i]
		if p.node.mesh != null and (p.last < lo or p.first > hi):
			continue
		var seg: PackedVector3Array = points.slice(p.first, p.last + 1)
		var drawn: PackedVector3Array = PackedVector3Array()
		for k: int in CableMesh.simplify(seg, tuning.mesh_tolerance_m):
			drawn.append(seg[k])
		p.node.mesh = CableMesh.tube(drawn, radius, tuning.sides, lengths[p.first], i == 0, i == last_piece)
		if p.bands != null:
			var xf: Array[Transform3D] = CableMesh.band_transforms(points, lengths, p.first, p.last,
					CableGauges.band_spacing_for(gauge))
			var mm: MultiMesh = p.bands.multimesh
			mm.instance_count = xf.size()
			for b: int in xf.size():
				mm.set_instance_transform(b, xf[b])
		var corner: Vector2 = Vector2(INF, INF)
		var far: Vector2 = Vector2(-INF, -INF)
		for k: int in range(p.first, p.last + 1):
			corner = corner.min(xz[k])
			far = far.max(xz[k])
		p.rect = Rect2(corner, far - corner)
