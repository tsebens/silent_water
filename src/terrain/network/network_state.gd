class_name NetworkState
extends RefCounted
## The network layout stage's state half: gives the topology its live state for the dive.
##
## - Power sources: the external trunks already on the record, plus a source at each site whose type carries a plant
##   (reactor, generator), with a strength rolled within the tuned range for that plant.
## - Dead spots: [member NetworkTuning.dead_line_fraction] of the lines (rounded) are dead with no job attached,
##   each through a break (at a position along the line) or a tripped or blown breaker at one end.
## - Work: bought junction work items are bound to a real line or breaker by [WorkBinder].
##
## Nothing changes mid-dive; the crew's actions do that later. Static and deterministic for the same inputs and
## sub-seed. Mutates the layout's record.

const _SEED_SALT: int = 0x51A7E5D1

class Result:
	extends RefCounted
	var record: NetworkRecord
	## Junction id to true when a source reaches it over live lines.
	var junction_powered: Dictionary = {}
	## Line id to true when it carries power (it is the record's own `live`).
	var line_live: Dictionary = {}
	## Ids of the lines seeded dead with no job attached.
	var dead_spot_ids: PackedInt32Array = PackedInt32Array()

	func is_site_powered(layout: JunctionLayout.Result, site_id: StringName) -> bool:
		return layout.site_junction.has(site_id) and junction_powered.has(layout.site_junction[site_id])


## [param plants] maps a site id to the kind of plant it carries (a key of [member NetworkTuning.source_strength]).
static func apply(layout: JunctionLayout.Result, sites: Array[TerrainPlacement.Placed], plants: Dictionary,
		requests: Array[WorkBinder.Request], needed_sites: Array[StringName], tuning: NetworkTuning,
		seed_value: int) -> Result:
	var res: Result = Result.new()
	res.record = layout.record
	var rec: NetworkRecord = layout.record
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value ^ _SEED_SALT
	_add_plant_sources(layout, sites, plants, tuning, rng)
	res.dead_spot_ids = _seed_dead(rec, tuning, rng)
	WorkBinder.bind(layout, requests, needed_sites, seed_value)
	var powered: Dictionary = powered_junctions(rec, -1)
	res.junction_powered = powered
	for l: NetworkLine in rec.lines:
		res.line_live[l.id] = l.live
	return res


static func _add_plant_sources(layout: JunctionLayout.Result, sites: Array[TerrainPlacement.Placed],
		plants: Dictionary, tuning: NetworkTuning, rng: RandomNumberGenerator) -> void:
	var order: Array[TerrainPlacement.Placed] = sites.duplicate()
	order.sort_custom(func(a: TerrainPlacement.Placed, b: TerrainPlacement.Placed) -> bool:
		return String(a.id) < String(b.id))
	for s: TerrainPlacement.Placed in order:
		if not plants.has(s.id) or not layout.site_junction.has(s.id):
			continue
		var src: NetworkSource = NetworkSource.new()
		src.id = layout.record.sources.size()
		src.kind = plants[s.id]
		src.position = Vector3(s.x, s.y, s.z)
		src.junction_id = layout.site_junction[s.id]
		var r: Vector2 = tuning.strength_range(src.kind)
		src.strength = rng.randf_range(r.x, r.y)
		layout.record.sources.append(src)


## Make round(fraction x lines) lines dead, each by a break or a faulty breaker. Returns their ids.
static func _seed_dead(rec: NetworkRecord, tuning: NetworkTuning, rng: RandomNumberGenerator) -> PackedInt32Array:
	var ids: Array[int] = []
	for l: NetworkLine in rec.lines:
		ids.append(l.id)
	for i: int in range(ids.size() - 1, 0, -1):
		var k: int = rng.randi_range(0, i)
		var t: int = ids[i]
		ids[i] = ids[k]
		ids[k] = t
	var n: int = clampi(roundi(tuning.dead_line_fraction * rec.lines.size()), 0, rec.lines.size())
	var out: PackedInt32Array = PackedInt32Array()
	for k: int in range(n):
		var line: NetworkLine = rec.line(ids[k])
		if rng.randf() < 0.5:
			break_line(line, rng)
		else:
			var ends: Array[int] = []
			if line.from_junction >= 0:
				ends.append(line.from_junction)
			if line.to_junction >= 0:
				ends.append(line.to_junction)
			var state: int = NetworkJunction.BreakerState.TRIPPED if rng.randf() < 0.5 \
					else NetworkJunction.BreakerState.BLOWN
			fault_breaker(rec, line, ends[rng.randi_range(0, ends.size() - 1)], state)
		out.append(line.id)
	return out


## Kill a line with a break somewhere along it, away from its ends.
static func break_line(line: NetworkLine, rng: RandomNumberGenerator) -> void:
	line.live = false
	line.break_at_m = line_length(line) * rng.randf_range(WorkBinder.BREAK_MARGIN, 1.0 - WorkBinder.BREAK_MARGIN)


## Kill a line through the breaker at [param junction_id].
static func fault_breaker(rec: NetworkRecord, line: NetworkLine, junction_id: int, state: int) -> void:
	line.live = false
	var j: NetworkJunction = rec.junction(junction_id)
	var i: int = j.line_ids.find(line.id)
	j.breaker_states[i] = state


## Length along the polyline (m); 0 when it is not routed yet.
static func line_length(line: NetworkLine) -> float:
	var total: float = 0.0
	for i: int in range(1, line.polyline.size()):
		total += line.polyline[i - 1].distance_to(line.polyline[i])
	return total


## Junctions a source reaches over live lines, leaving out line [param skip] (-1 for none).
static func powered_junctions(rec: NetworkRecord, skip: int) -> Dictionary:
	var seen: Dictionary = {}
	var queue: Array[int] = []
	for s: NetworkSource in rec.sources:
		if not seen.has(s.junction_id):
			seen[s.junction_id] = true
			queue.append(s.junction_id)
	while not queue.is_empty():
		var cur: int = queue.pop_back()
		for lid: int in rec.junction(cur).line_ids:
			var l: NetworkLine = rec.line(lid)
			if lid == skip or not l.live:
				continue
			var other: int = l.to_junction if l.from_junction == cur else l.from_junction
			if other >= 0 and not seen.has(other):
				seen[other] = true
				queue.append(other)
	return seen
