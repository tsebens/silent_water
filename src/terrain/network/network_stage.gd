class_name NetworkStage
extends RefCounted
## The network layout stage: placed sites plus the macro terrain become a [NetworkRecord]. Composes
## [JunctionLayout] (topology), [LineRouter] (every line's route and markers) and [NetworkState] (sources, dead
## spots, work binding). Runs after placement. The stage has its own sub-seed, derived from the terrain seed, so
## its tuning never disturbs terrain or placement. Static and deterministic; nothing is synced, every peer builds
## the same record.

const _SEED_SALT: int = 0x4E57A6E1
## Sample spacing of a gland lead, metres.
const LEAD_STEP_M: float = 2.0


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
	var router: LineRouter = LineRouter.new(heights, chasm, cliff, tuning)
	for l: NetworkLine in rec.lines:
		l.polyline = _assemble(rec, l, router, heights, tuning)
		l.markers = router.markers_for(l.polyline)
	NetworkState.apply(layout, sites, plants, requests, needed_sites, tuning, sub)
	return rec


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


## A line's whole polyline, from plug end to plug end: start lead, the route between the two gland exit points, end lead reversed. An
## off-map line has no end gland and runs on to its source.
static func _assemble(rec: NetworkRecord, l: NetworkLine, router: LineRouter, heights: TerrainGrid,
		tuning: NetworkTuning) -> PackedVector3Array:
	var ja: NetworkJunction = rec.junction(l.from_junction)
	var ga: int = ja.gland_ids[ja.line_ids.find(l.id)]
	var a: Vector2 = gland_exit_point(ja, ga, tuning, l.gauge)
	var radius: float = lead_radius(tuning, l.gauge)
	var jb: NetworkJunction = rec.junction(l.to_junction) if l.to_junction >= 0 else null
	var gb: int = -1
	var b: Vector2
	if jb != null:
		gb = jb.gland_ids[jb.line_ids.find(l.id)]
		b = gland_exit_point(jb, gb, tuning, l.gauge)
	else:
		var far: Vector3 = _far_end(rec, l)
		b = Vector2(far.x, far.z)
	var route: PackedVector3Array = router.route(a, b)
	var out: PackedVector3Array = GlandLead.build(gland_tip(ja, ga), gland_axis(ja, ga), a,
			_heading_into(route, false), heights, tuning, LEAD_STEP_M, radius)
	out[0] = gland_tip(ja, ga)
	out.resize(out.size() - 1)
	out.append_array(route)
	if jb != null:
		var lead: PackedVector3Array = GlandLead.build(gland_tip(jb, gb), gland_axis(jb, gb), b,
				_heading_into(route, true), heights, tuning, LEAD_STEP_M, radius)
		lead[0] = gland_tip(jb, gb)
		out.resize(out.size() - 1)
		for k: int in range(lead.size() - 1, -1, -1):
			out.append(lead[k])
	return out


## Plan direction the lead at one end of [param route] must arrive with: along the route, away from that end.
static func _heading_into(route: PackedVector3Array, at_end: bool) -> Vector2:
	var n: int = route.size()
	var base: Vector3 = route[n - 1] if at_end else route[0]
	for k: int in range(1, n):
		var q: Vector3 = route[n - 1 - k] if at_end else route[k]
		var d: Vector2 = Vector2(q.x - base.x, q.z - base.z)
		if d.length() >= 2.0:
			return d
	return Vector2.ZERO
