class_name NetworkStage
extends RefCounted
## The network layout stage: placed sites plus the macro terrain become a [NetworkRecord]. Composes
## [JunctionLayout] (topology), [LineRouter] (every line's route and markers) and [NetworkState] (sources, dead
## spots, work binding). Runs after placement. The stage has its own sub-seed, derived from the terrain seed, so
## its tuning never disturbs terrain or placement. Static and deterministic; nothing is synced, every peer builds
## the same record.

const _SEED_SALT: int = 0x4E57A6E1


## The network sub-seed for a terrain seed.
static func sub_seed(seed_value: int) -> int:
	return hash(seed_value ^ _SEED_SALT)


## [param features] is the generator's feature-field dictionary (&"chasm", &"cliff" grids, either may be absent).
## [param plants] maps a site id to its plant kind; [param requests] and [param needed_sites] are the dive
## composition's work items and the sites it needs (all may be empty).
static func run(sites: Array[TerrainPlacement.Placed], heights: TerrainGrid, features: Dictionary,
		tuning: NetworkTuning, seed_value: int, plants: Dictionary = {},
		requests: Array[WorkBinder.Request] = [], needed_sites: Array[StringName] = []) -> NetworkRecord:
	var sub: int = sub_seed(seed_value)
	var layout: JunctionLayout.Result = JunctionLayout.layout(sites, heights, tuning, sub)
	var rec: NetworkRecord = layout.record
	rec.site_junctions = layout.site_junction.duplicate()
	if rec.lines.is_empty():
		return rec
	var chasm: TerrainGrid = features.get(&"chasm") as TerrainGrid
	var cliff: TerrainGrid = features.get(&"cliff") as TerrainGrid
	# A first, rough routing, cable by cable on bare ground, shows which way each line really leaves its junctions; the
	# glands are matched again to that before the cables are laid (#2309).
	var scout: LineRouter = LineRouter.new(heights, chasm, cliff, tuning)
	scout.quick = true
	var aims: Dictionary = {}
	for l: NetworkLine in rec.lines:
		var pl: PackedVector3Array = _assemble(rec, l, scout, heights, tuning)
		(aims.get_or_add(l.from_junction, {}) as Dictionary)[l.id] = _point_along(pl, JunctionLayout.LEAD_REACH_M, false)
		if l.to_junction >= 0:
			(aims.get_or_add(l.to_junction, {}) as Dictionary)[l.id] = _point_along(pl, JunctionLayout.LEAD_REACH_M, true)
	JunctionLayout.reassign_glands(layout, aims)
	var router: LineRouter = LineRouter.new(heights, chasm, cliff, tuning)
	# Heaviest first (then by id), the order the cables are laid in: a later line keeps clear of those before it.
	var in_order: Array[NetworkLine] = rec.lines.duplicate()
	in_order.sort_custom(func(a: NetworkLine, b: NetworkLine) -> bool:
		return a.gauge > b.gauge if a.gauge != b.gauge else a.id < b.id)
	for l: NetworkLine in in_order:
		l.polyline = _assemble(rec, l, router, heights, tuning)
		l.markers = router.markers_for(l.polyline)
		router.occupy(l.polyline)
	NetworkState.apply(layout, sites, plants, requests, needed_sites, tuning, sub)
	return rec


## The point [param dist] m along [param pl] from its start (or its end, [param from_end]); its far end if shorter.
static func _point_along(pl: PackedVector3Array, dist: float, from_end: bool) -> Vector3:
	var n: int = pl.size()
	var run: float = 0.0
	for k: int in range(1, n):
		var a: Vector3 = pl[n - k] if from_end else pl[k - 1]
		var b: Vector3 = pl[n - 1 - k] if from_end else pl[k]
		var seg: float = a.distance_to(b)
		if run + seg >= dist:
			return a.lerp(b, (dist - run) / maxf(seg, 0.0001))
		run += seg
	return pl[0] if from_end else pl[n - 1]


## Where the line ends: the other junction, or for an off-map trunk the external source at the edge.
static func _far_end(rec: NetworkRecord, l: NetworkLine) -> Vector3:
	if l.to_junction >= 0:
		return rec.junction(l.to_junction).position
	for s: NetworkSource in rec.sources:
		if s.kind == &"external" and s.junction_id == l.from_junction:
			return s.position
	return rec.junction(l.from_junction).position


## World position of gland [param index] on [param j]: the local gland point turned by the junction's facing.
static func gland_position(j: NetworkJunction, index: int) -> Vector3:
	return j.position + GlandTable.position_of(j.size, index).rotated(Vector3.UP, j.facing)


## World position of the end of gland [param index]'s plug on [param j]: where its cable leaves, level along the gland
## axis, [method GlandTable.exit_height] above the junction's ground.
static func gland_tip(j: NetworkJunction, index: int) -> Vector3:
	return j.position + GlandTable.exit_of(j.size, index).rotated(Vector3.UP, j.facing)


## Plan direction (x, z) out of gland [param index] on [param j], in world space: square out of its wall.
static func gland_axis(j: NetworkJunction, index: int) -> Vector2:
	var h: float = GlandTable.axis_of(j.size, index) + j.facing
	return Vector2(sin(h), cos(h))


## Where the routed part of a line meets the lead of gland [param index] on [param j]: out along the gland axis from
## the end of its plug, past the straight run, by one bend radius more. [param gauge] (0 for none) is the line's cable gauge: its lead
## bends no tighter than [method lead_radius].
static func gland_exit_point(j: NetworkJunction, index: int, tuning: NetworkTuning, gauge: int = 0) -> Vector2:
	var p: Vector3 = gland_tip(j, index)
	return Vector2(p.x, p.z) + gland_axis(j, index) * (tuning.gland_exit_m + lead_radius(tuning, gauge))


## Tightest plan bend (m) of a lead of [param gauge]: the tuning's bend radius, or the cable's own where that is
## larger (a hub cable bends no tighter than 4 m; [CableGauges]). [param gauge] 0 is the tuning's alone.
static func lead_radius(tuning: NetworkTuning, gauge: int) -> float:
	if gauge <= 0:
		return tuning.min_bend_radius_m
	return maxf(tuning.min_bend_radius_m, CableGauges.bend_radius_for(gauge))


## A line's whole polyline, from plug end to plug end: start lead, the route between the two gland exit points, end
## lead reversed ([method CablePath.assemble]). An off-map line has no end gland and runs on to its source.
static func _assemble(rec: NetworkRecord, l: NetworkLine, router: LineRouter, heights: TerrainGrid,
		tuning: NetworkTuning) -> PackedVector3Array:
	var ja: NetworkJunction = rec.junction(l.from_junction)
	var ga: int = ja.gland_ids[ja.line_ids.find(l.id)]
	var a: Vector2 = gland_exit_point(ja, ga, tuning, l.gauge)
	var radius: float = lead_radius(tuning, l.gauge)
	var jb: NetworkJunction = rec.junction(l.to_junction) if l.to_junction >= 0 else null
	var end: CablePath.End = null
	var b: Vector2
	if jb != null:
		var gb: int = jb.gland_ids[jb.line_ids.find(l.id)]
		b = gland_exit_point(jb, gb, tuning, l.gauge)
		end = gland_end(jb, gb)
	else:
		var far: Vector3 = _far_end(rec, l)
		b = Vector2(far.x, far.z)
	return CablePath.assemble(router.route(a, b), gland_end(ja, ga), end, heights, tuning, radius)


## Gland [param index] on [param j] as a cable end.
static func gland_end(j: NetworkJunction, index: int) -> CablePath.End:
	return CablePath.End.at(gland_tip(j, index), gland_axis(j, index))
