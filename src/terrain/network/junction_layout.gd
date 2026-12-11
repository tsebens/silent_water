class_name JunctionLayout
extends RefCounted
## The network layout stage's topology half: creates the junctions and decides which connects to which.
##
## - Every placed site belongs to exactly one field junction; a field junction serves up to
##   [member NetworkTuning.field_line_count] nearby sites (its lines out to sites, listed in
##   [member Result.site_junction]) and has one line up to its trunk junction.
## - Field junctions are gathered into trunk junctions (at least [member NetworkTuning.trunk_min_lines] lines
##   each where there are fields enough); trunks hang off one hub near the map centre.
## - Power plants (#2362) stand apart from the sites, each wired to the hub by a heavy line and fed by a reactor
##   [NetworkSource]; the hub's feed gland faces the first plant.
## - One or two trunk lines leave through the map edge (a line whose [member NetworkLine.to_junction] is -1,
##   with an external [NetworkSource] at the edge), one fewer per plant.
## - Junction pads are searched near their target for ground inside the footprint and relief limits; if none is
##   clean the least-bad cell is used, so connection is never refused.
##
## Lines carry endpoints and gauge only; routing them is [LineRouter]'s job. Static and self-contained; the same
## inputs and sub-seed give the same record.

## How far from its target a junction's pad is searched for (m).
const SEARCH_M: float = 160.0
const _SEED_SALT: int = 0x6A0C7102

class Result:
	extends RefCounted
	var record: NetworkRecord = NetworkRecord.new()
	## Site id to the id of the field junction that serves it.
	var site_junction: Dictionary = {}
	## Junction id to true when its pad meets the footprint and relief limits.
	var clean_pad: Dictionary = {}
	## Ids of the junctions by size.
	var field_ids: PackedInt32Array = PackedInt32Array()
	var trunk_ids: PackedInt32Array = PackedInt32Array()
	var plant_ids: PackedInt32Array = PackedInt32Array()
	var hub_id: int = -1

	## Ids of the junctions reachable from the hub through lines.
	func reachable_from_hub() -> PackedInt32Array:
		var seen: Dictionary = {}
		var queue: Array[int] = [hub_id]
		seen[hub_id] = true
		while not queue.is_empty():
			var cur: int = queue.pop_front()
			for lid: int in record.junction(cur).line_ids:
				var l: NetworkLine = record.line(lid)
				var other: int = l.to_junction if l.from_junction == cur else l.from_junction
				if other >= 0 and not seen.has(other):
					seen[other] = true
					queue.append(other)
		var out: PackedInt32Array = PackedInt32Array()
		for k: Variant in seen:
			out.append(k)
		out.sort()
		return out


static func layout(sites: Array[TerrainPlacement.Placed], heights: TerrainGrid, tuning: NetworkTuning,
		seed_value: int) -> Result:
	var res: Result = Result.new()
	if sites.is_empty() or heights == null:
		return res
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value ^ _SEED_SALT
	var placed: Array[Vector2] = []

	# Field junctions: pair nearby sites.
	var groups: Array[Array] = _group_sites(sites, tuning)
	var field_pos: Array[Vector2] = []
	for g: Array in groups:
		var c: Vector2 = Vector2.ZERO
		for s: TerrainPlacement.Placed in g:
			c += Vector2(s.x, s.z)
		c /= float(g.size())
		if g.size() == 1:
			var s0: TerrainPlacement.Placed = g[0]
			var toward: Vector2 = (-Vector2(s0.x, s0.z)).normalized()
			c += toward * tuning.field_offset_m
		field_pos.append(c)

	# Trunk clusters of field junctions.
	var f_count: int = groups.size()
	var rolled: int = rng.randi_range(tuning.trunk_junction_count.x, tuning.trunk_junction_count.y)
	var t_count: int = clampi(mini(rolled, f_count / maxi(tuning.trunk_min_lines - 1, 1)), 1, maxi(f_count, 1))
	# A trunk has glands for its feed and 4 lines out; keep one trunk with a gland spare for an external line.
	var max_members: int = GlandTable.count(NetworkJunction.Size.TRUNK) - 1
	t_count = clampi(maxi(t_count, f_count / max_members + 1), 1, maxi(f_count, 1))
	var clusters: Array[Array] = _cluster(field_pos, t_count, tuning.trunk_min_lines - 1, rng)
	_cap_clusters(clusters, field_pos, max_members)

	# Place junctions: hub first (centre), then plants, then trunks, then fields, so the big pads get first pick.
	var hub: NetworkJunction = _make(res, NetworkJunction.Size.HUB, Vector2.ZERO, heights, tuning, placed)
	res.hub_id = hub.id
	var plant_n: int = rng.randi_range(tuning.plant_count.x, tuning.plant_count.y)
	_plants(res, sites, hub, heights, tuning, plant_n, rng, placed)
	var trunk_of_field: Dictionary = {}
	var trunks: Array[NetworkJunction] = []
	for ci: int in range(clusters.size()):
		var members: Array = clusters[ci]
		var c: Vector2 = Vector2.ZERO
		for fi: int in members:
			c += field_pos[fi]
		c /= float(members.size())
		var tj: NetworkJunction = _make(res, NetworkJunction.Size.TRUNK, c, heights, tuning, placed)
		trunks.append(tj)
		res.trunk_ids.append(tj.id)
		for fi: int in members:
			trunk_of_field[fi] = ci
	var fields: Array[NetworkJunction] = []
	for fi: int in range(f_count):
		var fj: NetworkJunction = _make(res, NetworkJunction.Size.FIELD, field_pos[fi], heights, tuning, placed)
		fields.append(fj)
		res.field_ids.append(fj.id)
		for s: TerrainPlacement.Placed in groups[fi]:
			res.site_junction[s.id] = fj.id

	# Lines.
	for fi: int in range(f_count):
		_link(res, fields[fi], trunks[trunk_of_field[fi]], 1)
	for tj: NetworkJunction in trunks:
		_link(res, tj, hub, 3)
	var ext_rolled: int = rng.randi_range(tuning.external_trunk_count.x, tuning.external_trunk_count.y)
	var ext_n: int = mini(maxi(ext_rolled - res.plant_ids.size(), 0), trunks.size())
	_external_trunks(res, trunks, heights, tuning, ext_n, rng)
	var hub_cap: int = mini(tuning.hub_line_count.y, GlandTable.count(NetworkJunction.Size.HUB))
	# Top the hub up to its minimum with direct field links, nearest first.
	var hub_lines: int = hub.line_ids.size()
	if hub_lines < tuning.hub_line_count.x:
		var linked: Dictionary = {}
		var order: Array[NetworkJunction] = fields.duplicate()
		order.sort_custom(func(a: NetworkJunction, b: NetworkJunction) -> bool:
			var da: float = Vector2(a.position.x, a.position.z).length()
			var db: float = Vector2(b.position.x, b.position.z).length()
			return da < db if da != db else a.id < b.id)
		for fj: NetworkJunction in order:
			if hub.line_ids.size() >= mini(tuning.hub_line_count.x, hub_cap):
				break
			if not linked.has(fj.id):
				linked[fj.id] = true
				_link(res, fj, hub, 2)
	for j: NetworkJunction in res.record.junctions:
		_assign_glands(res, j)
	return res


## Match every junction's glands again, aiming each line at [param aims] (junction id to {line id: world point the
## line's route reaches [constant LEAD_REACH_M] out}) where given, rather than straight at its far end: a route the
## terrain turns aside leaves by the gland on that side (#2309).
static func reassign_glands(res: Result, aims: Dictionary) -> void:
	for j: NetworkJunction in res.record.junctions:
		_assign_glands(res, j, aims.get(j.id, {}) as Dictionary)


## Move members out of any cluster over [param cap], farthest from its centre first, to the nearest cluster with room.
static func _cap_clusters(clusters: Array[Array], pts: Array[Vector2], cap: int) -> void:
	for _guard: int in range(pts.size() * clusters.size() + 1):
		var over: int = -1
		for ci: int in range(clusters.size()):
			if clusters[ci].size() > cap:
				over = ci
				break
		if over < 0:
			return
		var centres: Array[Vector2] = []
		for m: Array in clusters:
			var sum: Vector2 = Vector2.ZERO
			for fi: int in m:
				sum += pts[fi]
			centres.append(sum / float(maxi(m.size(), 1)))
		var far: int = -1
		var far_d: float = -1.0
		for fi: int in clusters[over]:
			var d: float = pts[fi].distance_to(centres[over])
			if d > far_d:
				far_d = d
				far = fi
		var dest: int = -1
		var dest_d: float = INF
		for ci: int in range(clusters.size()):
			if ci != over and clusters[ci].size() < cap and pts[far].distance_to(centres[ci]) < dest_d:
				dest_d = pts[far].distance_to(centres[ci])
				dest = ci
		if dest < 0:
			return
		clusters[over].erase(far)
		clusters[dest].append(far)


## Pairs of nearby sites, in a stable order. Each group is an Array of Placed, at most field_line_count long.
static func _group_sites(sites: Array[TerrainPlacement.Placed], tuning: NetworkTuning) -> Array[Array]:
	var order: Array[TerrainPlacement.Placed] = sites.duplicate()
	order.sort_custom(func(a: TerrainPlacement.Placed, b: TerrainPlacement.Placed) -> bool:
		return String(a.id) < String(b.id))
	var reach: float = tuning.trunk_spacing_m * 0.4
	var taken: Dictionary = {}
	var out: Array[Array] = []
	for a: TerrainPlacement.Placed in order:
		if taken.has(a.id):
			continue
		taken[a.id] = true
		var group: Array = [a]
		while group.size() < maxi(tuning.field_line_count, 1):
			var best: TerrainPlacement.Placed = null
			var best_d: float = reach
			for b: TerrainPlacement.Placed in order:
				if taken.has(b.id):
					continue
				var d: float = Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z))
				if d < best_d:
					best_d = d
					best = b
			if best == null:
				break
			taken[best.id] = true
			group.append(best)
		out.append(group)
	return out


## Split point indices into [param k] clusters of at least [param min_size] (where the count allows):
## farthest-point seeds, nearest assignment, a few centroid passes, then undersized clusters borrow.
static func _cluster(pts: Array[Vector2], k: int, min_size: int, rng: RandomNumberGenerator) -> Array[Array]:
	var n: int = pts.size()
	var centres: Array[Vector2] = [pts[rng.randi_range(0, n - 1)]]
	while centres.size() < k:
		var far: int = 0
		var far_d: float = -1.0
		for i: int in range(n):
			var d: float = INF
			for c: Vector2 in centres:
				d = minf(d, pts[i].distance_to(c))
			if d > far_d:
				far_d = d
				far = i
		centres.append(pts[far])
	var assign: PackedInt32Array = PackedInt32Array()
	assign.resize(n)
	for _pass: int in range(4):
		for i: int in range(n):
			assign[i] = _nearest(pts[i], centres)
		for ci: int in range(k):
			var sum: Vector2 = Vector2.ZERO
			var cnt: int = 0
			for i: int in range(n):
				if assign[i] == ci:
					sum += pts[i]
					cnt += 1
			if cnt > 0:
				centres[ci] = sum / float(cnt)
	for _guard: int in range(n * k):
		var sizes: PackedInt32Array = PackedInt32Array()
		sizes.resize(k)
		for i: int in range(n):
			sizes[assign[i]] += 1
		var small: int = -1
		for ci: int in range(k):
			if sizes[ci] < min_size and (small < 0 or sizes[ci] < sizes[small]):
				small = ci
		if small < 0:
			break
		var pick: int = -1
		var pick_d: float = INF
		for i: int in range(n):
			if sizes[assign[i]] > min_size and pts[i].distance_to(centres[small]) < pick_d:
				pick_d = pts[i].distance_to(centres[small])
				pick = i
		if pick < 0:
			break
		assign[pick] = small
	var out: Array[Array] = []
	for ci: int in range(k):
		var members: Array = []
		for i: int in range(n):
			if assign[i] == ci:
				members.append(i)
		if not members.is_empty():
			out.append(members)
	return out


static func _nearest(p: Vector2, centres: Array[Vector2]) -> int:
	var best: int = 0
	var best_d: float = INF
	for ci: int in range(centres.size()):
		var d: float = p.distance_to(centres[ci])
		if d < best_d:
			best_d = d
			best = ci
	return best


## Create a junction near [param target] and add it to the record.
static func _make(res: Result, size: NetworkJunction.Size, target: Vector2, heights: TerrainGrid,
		tuning: NetworkTuning, placed: Array[Vector2]) -> NetworkJunction:
	var j: NetworkJunction = NetworkJunction.new()
	j.id = res.record.junctions.size()
	j.size = size
	var found: Array = _find_pad(target, size, heights, tuning, placed)
	var at: Vector2 = found[0]
	res.clean_pad[j.id] = found[1]
	j.position = Vector3(at.x, heights.sample(at.x, at.y), at.y)
	placed.append(at)
	res.record.junctions.append(j)
	return j


## [position, clean]: the nearest cell to [param target] whose footprint relief and spacing are within limits,
## else the least-bad cell in reach.
static func _find_pad(target: Vector2, size: NetworkJunction.Size, heights: TerrainGrid, tuning: NetworkTuning,
		placed: Array[Vector2]) -> Array:
	var foot: float = tuning.footprint_for(size)
	var relief_max: float = tuning.relief_for(size)
	var margin: int = int(ceil(foot / heights.cell_m)) + 1
	var origin: Vector2i = heights.world_to_cell(target.x, target.y)
	var reach: int = int(ceil(SEARCH_M / heights.cell_m))
	var best_pos: Vector2 = target
	var best_score: float = INF
	var best_clean: bool = false
	for dj: int in range(-reach, reach + 1):
		for di: int in range(-reach, reach + 1):
			var i: int = origin.x + di
			var j: int = origin.y + dj
			if i < margin or j < margin or i >= heights.nx - margin or j >= heights.nz - margin:
				continue
			var p: Vector2 = heights.cell_to_world(i, j)
			var dist: float = p.distance_to(target)
			if dist > SEARCH_M:
				continue
			var excess: float = maxf(_relief(heights, p, foot) - relief_max, 0.0)
			var deficit: float = 0.0
			for q: Vector2 in placed:
				deficit = maxf(deficit, tuning.junction_min_separation_m - p.distance_to(q))
			var clean: bool = excess <= 0.0 and deficit <= 0.0
			var score: float = dist + excess * 50.0 + deficit * 20.0
			if clean != best_clean:
				if not clean:
					continue
			elif score >= best_score:
				continue
			best_score = score
			best_pos = p
			best_clean = clean
	if best_score == INF:
		var c: Vector2i = Vector2i(clampi(origin.x, 0, heights.nx - 1), clampi(origin.y, 0, heights.nz - 1))
		best_pos = heights.cell_to_world(c.x, c.y)
	return [best_pos, best_clean]


## Height range (m) over the cells within [param radius] of [param p].
static func _relief(heights: TerrainGrid, p: Vector2, radius: float) -> float:
	var c: Vector2i = heights.world_to_cell(p.x, p.y)
	var r: int = int(ceil(radius / heights.cell_m))
	var lo: float = INF
	var hi: float = -INF
	for dj: int in range(-r, r + 1):
		for di: int in range(-r, r + 1):
			var i: int = c.x + di
			var j: int = c.y + dj
			if not heights.in_bounds(i, j):
				continue
			if heights.cell_to_world(i, j).distance_to(p) > radius:
				continue
			var h: float = heights.get_cell(i, j)
			lo = minf(lo, h)
			hi = maxf(hi, h)
	return 0.0 if lo == INF else hi - lo


## Add a line between two junctions and its breakers.
static func _link(res: Result, a: NetworkJunction, b: NetworkJunction, gauge: int) -> NetworkLine:
	var l: NetworkLine = NetworkLine.new()
	l.id = res.record.lines.size()
	l.from_junction = a.id
	l.to_junction = b.id
	l.gauge = gauge
	res.record.lines.append(l)
	_attach(a, l.id)
	_attach(b, l.id)
	return l


static func _attach(j: NetworkJunction, line_id: int) -> void:
	j.line_ids.append(line_id)
	j.breaker_states.append(NetworkJunction.BreakerState.CLOSED)


## Headings (from the hub) tried for a plant.
const PLANT_HEADINGS: int = 16


## Place [param count] plants around the hub, each at a rolled distance on the heading that keeps farthest from the
## sites and the junctions already placed, then link each to the hub and give it a reactor source.
static func _plants(res: Result, sites: Array[TerrainPlacement.Placed], hub: NetworkJunction, heights: TerrainGrid,
		tuning: NetworkTuning, count: int, rng: RandomNumberGenerator, placed: Array[Vector2]) -> void:
	var half: Vector2 = Vector2(heights.width_m(), heights.length_m()) / 2.0
	var centre: Vector2 = Vector2(hub.position.x, hub.position.z)
	var edge_keep: float = NetworkJunction.PLANT_FOOTPRINT_M + SEARCH_M * 0.25
	for _k: int in range(count):
		var dist: float = rng.randf_range(tuning.plant_distance_m.x, tuning.plant_distance_m.y)
		var phase: float = rng.randf() * TAU / float(PLANT_HEADINGS)
		var best: Vector2 = centre
		var best_score: float = -INF
		for h: int in range(PLANT_HEADINGS):
			var a: float = phase + TAU * float(h) / float(PLANT_HEADINGS)
			var p: Vector2 = centre + Vector2(sin(a), cos(a)) * dist
			p.x = clampf(p.x, -half.x + edge_keep, half.x - edge_keep)
			p.y = clampf(p.y, -half.y + edge_keep, half.y - edge_keep)
			var near: float = INF
			for s: TerrainPlacement.Placed in sites:
				near = minf(near, p.distance_to(Vector2(s.x, s.z)))
			# Junctions count as far as the site clearance would; past it, open water is all alike.
			var score: float = minf(near, tuning.plant_site_clearance_m * 2.0)
			for q: Vector2 in placed:
				score = minf(score, p.distance_to(q))
			if score > best_score:
				best_score = score
				best = p
		var pj: NetworkJunction = _make(res, NetworkJunction.Size.PLANT, best, heights, tuning, placed)
		res.plant_ids.append(pj.id)
		_link(res, pj, hub, 3)
		var src: NetworkSource = NetworkSource.new()
		src.id = res.record.sources.size()
		src.kind = &"reactor"
		src.position = pj.position
		src.junction_id = pj.id
		var r: Vector2 = tuning.strength_range(&"reactor")
		src.strength = rng.randf_range(r.x, r.y)
		res.record.sources.append(src)


## One or two trunk junctions nearest the map edge each send a heavy line off it, with an external source.
static func _external_trunks(res: Result, trunks: Array[NetworkJunction], heights: TerrainGrid,
		tuning: NetworkTuning, count: int, rng: RandomNumberGenerator) -> void:
	var half: Vector2 = Vector2(heights.width_m(), heights.length_m()) / 2.0
	var order: Array[NetworkJunction] = []
	for t: NetworkJunction in trunks:
		if t.line_ids.size() < GlandTable.count(NetworkJunction.Size.TRUNK):
			order.append(t)
	order.sort_custom(func(a: NetworkJunction, b: NetworkJunction) -> bool:
		var da: float = _edge_gap(a.position, half)
		var db: float = _edge_gap(b.position, half)
		return da < db if da != db else a.id < b.id)
	for k: int in range(mini(count, order.size())):
		var tj: NetworkJunction = order[k]
		var l: NetworkLine = NetworkLine.new()
		l.id = res.record.lines.size()
		l.from_junction = tj.id
		l.to_junction = -1
		l.gauge = 3
		res.record.lines.append(l)
		_attach(tj, l.id)
		var src: NetworkSource = NetworkSource.new()
		src.id = res.record.sources.size()
		src.kind = &"external"
		src.position = _edge_point(tj.position, half, heights)
		src.junction_id = tj.id
		var r: Vector2 = tuning.strength_range(&"external")
		src.strength = rng.randf_range(r.x, r.y)
		res.record.sources.append(src)


static func _edge_gap(p: Vector3, half: Vector2) -> float:
	return minf(half.x - absf(p.x), half.y - absf(p.z))


## The point on the map edge nearest [param p].
static func _edge_point(p: Vector3, half: Vector2, heights: TerrainGrid) -> Vector3:
	var x: float = p.x
	var z: float = p.z
	if half.x - absf(p.x) < half.y - absf(p.z):
		x = half.x * (1.0 if p.x >= 0.0 else -1.0)
	else:
		z = half.y * (1.0 if p.z >= 0.0 else -1.0)
	return Vector3(x, heights.sample(x, z), z)


## The world position the line leaves junction [param j] toward: the far junction, or the edge source.
static func _line_target(res: Result, j: NetworkJunction, line_id: int) -> Vector3:
	var l: NetworkLine = res.record.line(line_id)
	var other: int = l.to_junction if l.from_junction == j.id else l.from_junction
	if other >= 0:
		return res.record.junction(other).position
	for s: NetworkSource in res.record.sources:
		if s.junction_id == j.id:
			return s.position
	return j.position


## Index into [param j]'s line_ids of its upstream line: field to trunk, trunk to hub, hub its first line.
static func _upstream_index(res: Result, j: NetworkJunction) -> int:
	if j.size == NetworkJunction.Size.TRUNK:
		for k: int in range(j.line_ids.size()):
			var l: NetworkLine = res.record.line(j.line_ids[k])
			if l.from_junction == res.hub_id or l.to_junction == res.hub_id:
				return k
	return 0


static func _heading(d: Vector3) -> float:
	return 0.0 if Vector2(d.x, d.z).length() < 0.001 else atan2(d.x, d.z)


## Turn [param j] and give its lines glands. The upstream line always has the feed gland, and the junction faces it
## upstream, or turned up to a quarter turn either way if that serves its other lines better. Each line's lead is
## drawn as a path: out of its gland square to the wall for [constant LEAD_OUT_M], then straight to its aim point
## [constant LEAD_REACH_M] out along the line. Every matching is tried (at most six lines on six glands) at each
## facing, and the one with the fewest crossing leads and leads across the vault, then the shortest leads in all
## and the least turn from upstream, wins, so lines leave side by side in the order they go (#2309). [param aims]
## maps a line id to the world point its route reaches; a line without one is aimed straight at its far end.
static func _assign_glands(res: Result, j: NetworkJunction, aims: Dictionary = {}) -> void:
	var n: int = j.line_ids.size()
	j.gland_ids = PackedInt32Array()
	j.gland_ids.resize(n)
	j.facing = 0.0
	if n == 0:
		return
	var up: int = _upstream_index(res, j)
	var reach: Array[Vector2] = []
	for k: int in range(n):
		var aim: Vector3 = aims.get(j.line_ids[k], _line_target(res, j, j.line_ids[k])) as Vector3
		var h: float = _heading(aim - j.position)
		reach.append(Vector2(sin(h), cos(h)) * LEAD_REACH_M)
	var lines: Array[int] = []
	var others: Array[Vector2] = []
	for k: int in range(n):
		if k != up:
			lines.append(k)
			others.append(reach[k])
	# Snapped to a microradian: atan2's last bit differs between CPUs, and the facing goes into the record's digest,
	# which every peer must agree on (#2311).
	var straight: float = snappedf(wrapf(atan2(reach[up].x, reach[up].y) - GlandTable.heading_of(j.size, 0), -PI, PI), 1.0e-6)
	var vault: float = _vault_radius(j.size)
	var best: Array = [INF, PackedInt32Array(), straight]
	for step: int in FACING_STEPS:
		var turn: float = float(step) * FACING_STEP_RAD
		j.facing = wrapf(straight + turn, -PI, PI)
		var leads: Array = []
		for g: int in range(GlandTable.count(j.size)):
			leads.append(_lead_start(j, g))
		var feed: Array = [leads[0][0], leads[0][1], reach[up]]
		var start: float = absf(turn) * FACING_TURN_COST + _lead_cost(feed, [], vault)
		var found: Array = [best[0], PackedInt32Array()]
		_match_glands(others, leads, [feed], PackedInt32Array(), start, found, vault)
		if float(found[0]) < float(best[0]):
			best = [found[0], found[1], j.facing]
	j.facing = best[2]
	j.gland_ids[up] = 0
	var chosen: PackedInt32Array = best[1]
	for i: int in range(lines.size()):
		j.gland_ids[lines[i]] = chosen[i]


## Turns tried from facing the upstream line, in [constant FACING_STEP_RAD]; straight upstream first.
const FACING_STEPS: Array[int] = [0, -1, 1, -2, 2, -3, 3, -4, 4, -5, 5, -6, 6]
const FACING_STEP_RAD: float = PI / 12.0
## Cost (as metres of lead) of each radian the junction turns away from facing upstream.
const FACING_TURN_COST: float = 4.0


## Radius (m) of a circle inside a [param size] junction's vault walls, that no lead should cross.
static func _vault_radius(size: int) -> float:
	var r: float = INF
	for g: int in range(GlandTable.count(size)):
		var p: Vector3 = GlandTable.POSITIONS[size][g]
		r = minf(r, Vector2(p.x, p.z).length())
	return r * 0.9


## How far (m) a lead runs square out of its gland's wall before it turns, when glands are matched to lines.
const LEAD_OUT_M: float = 3.0
## How far (m) along its line's direction a lead is aimed, when glands are matched to lines.
const LEAD_REACH_M: float = 30.0
## What one pair of crossing leads costs against the leads' length (m), when glands are matched to lines.
const LEAD_CROSSING_COST: float = 1000.0


## Plan points (junction-centred) where gland [param g] of [param j] starts its lead and where it turns: the plug's
## end, and [constant LEAD_OUT_M] on, square to the wall.
static func _lead_start(j: NetworkJunction, g: int) -> Array:
	var e: Vector3 = GlandTable.exit_of(j.size, g).rotated(Vector3.UP, j.facing)
	var h: float = GlandTable.axis_of(j.size, g) + j.facing
	var tip: Vector2 = Vector2(e.x, e.z)
	return [tip, tip + Vector2(sin(h), cos(h)) * LEAD_OUT_M]


## Depth-first over every matching of the lines aimed at [param reach] to free glands (whose lead starts are
## [param leads]); [param placed] holds the leads drawn so far as [tip, turn, end]. [param best] keeps the least cost
## and its glands; the first matching of least cost wins, so the result is deterministic.
static func _match_glands(reach: Array[Vector2], leads: Array, placed: Array, picked: PackedInt32Array, cost: float,
		best: Array, vault: float) -> void:
	if cost >= float(best[0]):
		return
	var i: int = picked.size()
	if i == reach.size():
		best[0] = cost
		best[1] = picked.duplicate()
		return
	for g: int in range(1, leads.size()):
		if picked.has(g):
			continue
		var lead: Array = [leads[g][0], leads[g][1], reach[i]]
		var add: float = _lead_cost(lead, placed, vault)
		picked.append(g)
		placed.append(lead)
		_match_glands(reach, leads, placed, picked, cost + add, best, vault)
		placed.pop_back()
		picked.resize(picked.size() - 1)


## Cost of [param lead] ([tip, turn, end]) among the leads already [param placed]: its length, plus
## [constant LEAD_CROSSING_COST] for each lead it crosses and for running back across the vault.
static func _lead_cost(lead: Array, placed: Array, vault: float) -> float:
	var c: float = (lead[1] as Vector2).distance_to(lead[0]) + (lead[2] as Vector2).distance_to(lead[1])
	if Geometry2D.segment_intersects_circle(lead[1], lead[2], Vector2.ZERO, vault) >= 0.0:
		c += LEAD_CROSSING_COST
	for other: Array in placed:
		if _leads_cross(lead, other):
			c += LEAD_CROSSING_COST
	return c


## Whether two leads ([tip, turn, end]) cross in plan.
static func _leads_cross(a: Array, b: Array) -> bool:
	for p: int in range(2):
		for q: int in range(2):
			if Geometry2D.segment_intersects_segment(a[p], a[p + 1], b[q], b[q + 1]) != null:
				return true
	return false
