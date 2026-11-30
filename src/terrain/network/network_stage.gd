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
	var router: LineRouter = LineRouter.new(heights, chasm, cliff, tuning)
	for l: NetworkLine in rec.lines:
		var a: Vector3 = rec.junction(l.from_junction).position
		var b: Vector3 = _far_end(rec, l)
		l.polyline = router.route(Vector2(a.x, a.z), Vector2(b.x, b.z))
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
