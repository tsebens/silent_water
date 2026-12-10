class_name TerrainPlacement
extends RefCounted
## Stage 6, placement, on the 10 m grid. A port of the placement half of tools/terrain_sketch/terrain_sketch/stations.py.
##
## - Candidates: the early gate's mask (band, edge margin, pad relief) narrowed by every hard attractor limit.
## - Order: fewest candidates first. A try that leaves a station with no room promotes that station to the front
##   for the next try. With a territory and a share, the first ceil(share x N) stations that fit
##   inside it are placed inside it, and go first so they claim their room before the rest spread out.
## - Each station takes the best-scoring cell: spacing from what is placed (a hard minimum, then a capped
##   farthest-point reward), an interior preference, soft attractor pulls and some randomness.
## - Up to [member GateRules.placement_tries] arrangements are tried; the first with an acceptable spread wins,
##   otherwise the most spread one is returned flagged as not arranged.
##
## Static and self-contained. Same seed and inputs give the same result.

class Placed:
	extends RefCounted
	var id: StringName = &""
	## World position and the ground height there (the pad level).
	var x: float = 0.0
	var z: float = 0.0
	var y: float = 0.0
	var footprint_m: float = 0.0
	var cell: Vector2i = Vector2i.ZERO

	func position() -> Vector3:
		return Vector3(x, z, y)


class Result:
	extends RefCounted
	## Placements in the order they were made.
	var placements: Array[Placed] = []
	var by_id: Dictionary = {}
	## Ids chosen to go inside the territory.
	var inside_ids: Array[StringName] = []
	## Every station was given a cell.
	var complete: bool = false
	## The arrangement has the spread and no outlier (see [method arrangement]).
	var arranged: bool = false
	var reasons: PackedStringArray = PackedStringArray()
	var tries_used: int = 0
	var log: PackedStringArray = PackedStringArray()
	var elapsed_ms: int = 0

	func ok() -> bool:
		return complete and arranged


## Where each station could go: station id to a byte mask. Stations with the same needs share one computation.
## [param features] maps feature name to a [TerrainGrid]; a hard attractor limit keeps only cells at or under it.
static func candidate_masks(height: TerrainGrid, preset: MapPreset, rules: TerrainRules, stations: StationList,
		features: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var by_need: Dictionary = {}
	for s: StationEntry in stations.stations:
		var key: Array = [s.depth_band, s.footprint_m, s.max_relief_m, _limits(s)]
		if not by_need.has(key):
			var m: PackedByteArray = TerrainEarlyGate.candidate_mask(height, preset, s, rules.gate.candidate_edge_margin_m)
			for a: FeatureAttractor in s.attractors:
				if not a.has_limit():
					continue
				var field: TerrainGrid = features.get(a.feature)
				for q: int in range(m.size()):
					if m[q] != 0 and (field == null or field.data[q] > a.max_m):
						m[q] = 0
			by_need[key] = m
		out[s.id] = by_need[key]
	return out


static func _limits(s: StationEntry) -> Array:
	var out: Array = []
	for a: FeatureAttractor in s.attractors:
		if a.has_limit():
			out.append([a.feature, a.max_m])
	return out


## Place every station. [param territory] is a byte per cell (empty for none); [param seed_value] is the terrain
## sub-seed.
static func run(height: TerrainGrid, preset: MapPreset, rules: TerrainRules, stations: StationList, features: Dictionary,
		territory: PackedByteArray, seed_value: int) -> Result:
	var t0: int = Time.get_ticks_msec()
	var gr: GateRules = rules.gate
	var res: Result = Result.new()
	var masks: Dictionary = candidate_masks(height, preset, rules, stations, features)
	var nx: int = height.nx
	var n: int = stations.stations.size()
	for s: StationEntry in stations.stations:
		var m: PackedByteArray = masks[s.id]
		if _count(m) == 0:
			var near: String = ""
			for a: FeatureAttractor in s.attractors:
				if a.has_limit():
					near += ", within %.0f m of a %s" % [a.max_m, a.feature]
			res.reasons.append("%s: no ground in (%.0f, %.0f) within %.0f m relief over a %.0f m footprint%s"
					% [s.id, s.depth_band.x, s.depth_band.y, s.max_relief_m, s.footprint_m, near])
	if not res.reasons.is_empty():
		res.elapsed_ms = Time.get_ticks_msec() - t0
		res.log.append("placement: no candidates, %d ms" % res.elapsed_ms)
		return res

	# Order: fewest candidates first; ties keep list order.
	var count: Dictionary = {}
	var order: Dictionary = {}
	for k: int in range(n):
		var s: StationEntry = stations.stations[k]
		count[s.id] = _count(masks[s.id])
		order[s.id] = k
	var slots: Array[StationEntry] = stations.stations.duplicate()
	slots.sort_custom(func(a: StationEntry, b: StationEntry) -> bool:
		if count[a.id] != count[b.id]:
			return count[a.id] < count[b.id]
		return order[a.id] < order[b.id])
	var use_territory: bool = not territory.is_empty() and gr.min_station_share > 0.0
	var inside: Dictionary = {}
	var inside_n: Dictionary = {}
	if use_territory:
		var need: int = int(ceil(gr.min_station_share * n - 1.0e-9))
		var fits: Array[StationEntry] = []
		for s: StationEntry in slots:
			var c: int = 0
			var m: PackedByteArray = masks[s.id]
			for q: int in range(m.size()):
				if m[q] != 0 and territory[q] != 0:
					c += 1
			inside_n[s.id] = c
			if c > 0:
				fits.append(s)
		fits.sort_custom(func(a: StationEntry, b: StationEntry) -> bool:
			if inside_n[a.id] != inside_n[b.id]:
				return inside_n[a.id] < inside_n[b.id]
			return order[a.id] < order[b.id])
		for k: int in range(mini(need, fits.size())):
			inside[fits[k].id] = true
			res.inside_ids.append(fits[k].id)
		slots.sort_custom(func(a: StationEntry, b: StationEntry) -> bool:
			var ia: bool = inside.has(a.id)
			var ib: bool = inside.has(b.id)
			if ia != ib:
				return ia
			if count[a.id] != count[b.id]:
				return count[a.id] < count[b.id]
			return order[a.id] < order[b.id])

	# Candidate cell lists, narrowed to the territory for the stations that go inside it.
	var cells: Dictionary = {}
	for s: StationEntry in slots:
		var m: PackedByteArray = masks[s.id]
		var list: PackedInt32Array = PackedInt32Array()
		var only_inside: bool = inside.has(s.id)
		for q: int in range(m.size()):
			if m[q] != 0 and (not only_inside or territory[q] != 0):
				list.append(q)
		cells[s.id] = list

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value * 9173 + 31
	var half_w: float = height.width_m() / 2.0
	var half_l: float = height.length_m() / 2.0
	var best: Array[Placed] = []
	var best_spread: float = -1.0
	var chosen: bool = false
	for t: int in range(maxi(gr.placement_tries, 1)):
		res.tries_used = t + 1
		var placed: Array[Placed] = []
		var complete: bool = true
		var blocked: StationEntry = null
		for s: StationEntry in slots:
			var q: int = _pick(height, s, cells[s.id], placed, gr, rng, features, half_w, half_l)
			if q < 0:
				complete = false
				blocked = s
				break
			var i: int = q % nx
			var j: int = q / nx
			var p: Placed = Placed.new()
			p.id = s.id
			p.x = height.x_of(i)
			p.z = height.z_of(j)
			p.y = height.data[q]
			p.footprint_m = s.footprint_m
			p.cell = Vector2i(i, j)
			placed.append(p)
		if not complete:
			# The station that found no room goes first on the next try, so it claims its ground before the others
			# spread out. The first try's order is never changed, so a seed that places at once is unaffected.
			slots.erase(blocked)
			slots.push_front(blocked)
			continue
		var m: Dictionary = arrangement(placed, preset)
		var good: bool = m["spread_x"] >= gr.min_spread and m["spread_z"] >= gr.min_spread and m["max_nearest"] <= gr.max_nearest_m
		var spread: float = m["spread_x"] + m["spread_z"]
		if good or spread > best_spread:
			best = placed
			best_spread = spread
			res.arranged = good
		chosen = true
		if good:
			break
	if not chosen:
		res.reasons.append("no arrangement keeps every station apart")
	else:
		res.complete = true
		res.placements = best
		for p: Placed in best:
			res.by_id[p.id] = p
		if not res.arranged:
			var m: Dictionary = arrangement(best, preset)
			res.reasons.append("lopsided: spread %.2f x %.2f of the map, farthest nearest-neighbour %.0f m"
					% [m["spread_x"], m["spread_z"], m["max_nearest"]])
	res.elapsed_ms = Time.get_ticks_msec() - t0
	res.log.append("placement: %s, %d of %d stations, %d inside the territory, %d tries, %d ms"
			% ["ok" if res.ok() else "FAIL", res.placements.size(), n, res.inside_ids.size(), res.tries_used, res.elapsed_ms])
	res.log.append_array(res.reasons)
	return res


## The best cell for a station among [param cells], or -1 when none keeps its distance from what is placed.
static func _pick(height: TerrainGrid, s: StationEntry, cells: PackedInt32Array, placed: Array[Placed], gr: GateRules,
		rng: RandomNumberGenerator, features: Dictionary, half_w: float, half_l: float) -> int:
	var nx: int = height.nx
	var sep2: float = gr.min_separation_m * gr.min_separation_m
	var cap: float = gr.max_nearest_m * gr.spacing_cap_frac
	var soft: Array[FeatureAttractor] = []
	for a: FeatureAttractor in s.attractors:
		if a.weight > 0.0 and features.has(a.feature):
			soft.append(a)
	var best_q: int = -1
	var best_score: float = -1.0
	for q: int in cells:
		var i: int = q % nx
		var j: int = q / nx
		var x: float = height.x_of(i)
		var z: float = height.z_of(j)
		var dmin2: float = INF
		for p: Placed in placed:
			var d2: float = (x - p.x) * (x - p.x) + (z - p.z) * (z - p.z)
			if d2 < dmin2:
				dmin2 = d2
		if dmin2 < sep2:
			continue
		var pull: float = 1.0
		for a: FeatureAttractor in soft:
			var scale: float = a.max_m if a.max_m > 0.0 else gr.default_attractor_scale_m
			var field: TerrainGrid = features[a.feature]
			pull *= 1.0 + a.weight * (1.0 - clampf(field.data[q] / scale, 0.0, 1.0))
		var edge: float = minf(half_w - absf(x), half_l - absf(z))
		var score: float
		if placed.is_empty():
			score = clampf(edge / gr.interior_scale_m, 0.0, 1.0) * pull * rng.randf()
		else:
			var interior: float = 0.55 + 0.45 * clampf(edge / gr.interior_scale_m, 0.0, 1.0)
			score = minf(sqrt(dmin2), cap) * interior * pull * rng.randf_range(0.85, 1.0)
		if score > best_score:
			best_score = score
			best_q = q
	return best_q


## Spread and spacing of an arrangement: spread_x and spread_z (share of the map's width and length covered),
## min_pair (closest pair, m) and max_nearest (the largest nearest-neighbour distance, m; 0 for one station).
static func arrangement(placed: Array[Placed], preset: MapPreset) -> Dictionary:
	var out: Dictionary = {"spread_x": 0.0, "spread_z": 0.0, "min_pair": INF, "max_nearest": 0.0}
	if placed.is_empty():
		return out
	var lo_x: float = INF
	var hi_x: float = -INF
	var lo_z: float = INF
	var hi_z: float = -INF
	for p: Placed in placed:
		lo_x = minf(lo_x, p.x)
		hi_x = maxf(hi_x, p.x)
		lo_z = minf(lo_z, p.z)
		hi_z = maxf(hi_z, p.z)
	out["spread_x"] = (hi_x - lo_x) / preset.width_m
	out["spread_z"] = (hi_z - lo_z) / preset.length_m
	if placed.size() > 1:
		for a: Placed in placed:
			var nearest: float = INF
			for b: Placed in placed:
				if a != b:
					nearest = minf(nearest, Vector2(a.x - b.x, a.z - b.z).length())
			out["min_pair"] = minf(out["min_pair"], nearest)
			out["max_nearest"] = maxf(out["max_nearest"], nearest)
	return out


static func _count(mask: PackedByteArray) -> int:
	var n: int = 0
	for b: int in mask:
		n += b
	return n
