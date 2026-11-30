class_name Census
extends RefCounted
## Headless census of the life in a typical view from the sub. Around a sample point it places everything the
## [Decorator] would, counts what lies within the view distance (and within each entry's own draw radius), and sets the
## counts against the [ViewTarget]s of the point's depth band and biome. Pure and deterministic: a function of the
## terrain output, the registry, the targets and the point. Run it with tools/biota_census.gd (docs/biota_census.md).


## What one sample point saw.
class Sample:
	extends RefCounted
	var point: Vector2 = Vector2.ZERO
	## Seabed depth under the point, metres.
	var depth_m: float = 0.0
	var band: StringName = &""
	var biome: StringName = &""
	## Entry id -> placed props in view.
	var props: Dictionary = {}
	## Entry id -> placed spawners (groups) in view.
	var groups: Dictionary = {}
	## Entry id -> creatures in those groups (spawner creature_count each).
	var creatures: Dictionary = {}


## Count a placement list around [param center] (world x, z). An item counts if it lies within [param view_m] and within
## the entry's draw radius ([param site_radius] when the entry has none).
static func count(placed: Array[Decorator.Placed], center: Vector2, view_m: float, site_radius: float = 100.0) -> Sample:
	var s: Sample = Sample.new()
	s.point = center
	for p: Decorator.Placed in placed:
		var d: Vector2 = Vector2(p.transform.origin.x, p.transform.origin.z) - center
		if d.length() > minf(view_m, p.def.radius_or(site_radius)):
			continue
		var id: StringName = p.def.id
		if p.def is SpawnerDef:
			s.groups[id] = int(s.groups.get(id, 0)) + 1
			s.creatures[id] = int(s.creatures.get(id, 0)) + (p.def as SpawnerDef).creature_count
		else:
			s.props[id] = int(s.props.get(id, 0)) + 1
	return s


## How many things [param target] counts in [param sample].
static func measure(target: ViewTarget, sample: Sample) -> int:
	var source: Dictionary = sample.props if target.metric == ViewTarget.Metric.PROPS else sample.groups
	var total: int = 0
	for id: StringName in source:
		if target.entries.is_empty() or target.entries.has(id):
			total += int(source[id])
	return total


## Place and count around one point of [param out]. Band and biome are those of the seabed there.
static func sample(out: TerrainOutput, registry: DecorationRegistry, bands: DepthBands, point: Vector2,
		view_m: float, site_radius: float = 100.0) -> Sample:
	var rect: Rect2 = Rect2(point - Vector2(view_m, view_m), Vector2(view_m, view_m) * 2.0)
	var s: Sample = count(Decorator.place(out, registry, rect), point, view_m, site_radius)
	s.depth_m = -out.height.sample(point.x, point.y)
	s.band = bands.band_of(s.depth_m)
	s.biome = dominant_biome(out, point)
	return s


## The biome with the greatest weight at [param point].
static func dominant_biome(out: TerrainOutput, point: Vector2) -> StringName:
	var bm: BiomeMap.Result = out.biome_map
	if bm == null or bm.ids.is_empty():
		return &""
	var cell: Vector2i = out.height.world_to_cell(point.x, point.y)
	var best: int = 0
	var best_w: float = -1.0
	for i: int in range(bm.ids.size()):
		var w: float = bm.weight_at(cell.x, cell.y, i)
		if w > best_w:
			best_w = w
			best = i
	return bm.ids[best]


## A lattice of sample points, [param step_m] apart, within [param extent_m] of the start, on ground at least
## [param min_depth_m] deep (row by row, so the order is stable).
static func sample_points(out: TerrainOutput, extent_m: float, step_m: float, min_depth_m: float = 5.0) -> Array[Vector2]:
	var pts: Array[Vector2] = []
	if step_m <= 0.0:
		return pts
	var n: int = int(floor(extent_m / step_m))
	for j: int in range(-n, n + 1):
		for i: int in range(-n, n + 1):
			var p: Vector2 = Vector2(out.start.x, out.start.y) + Vector2(i, j) * step_m
			if absf(p.x) > out.height.width_m() / 2.0 or absf(p.y) > out.height.length_m() / 2.0:
				continue
			if -out.height.sample(p.x, p.y) >= min_depth_m:
				pts.append(p)
	return pts


## The report: per sample point the counts against each target that applies, then per target a verdict. A target is met
## when the mean count over its sample points is within range; with no sample point in its band and biome it is "no sample".
static func report(samples: Array[Sample], targets: ViewTargets) -> String:
	var lines: PackedStringArray = PackedStringArray()
	var sums: Array[int] = []
	var ns: Array[int] = []
	var hits: Array[int] = []
	for t: ViewTarget in targets.targets:
		sums.append(0)
		ns.append(0)
		hits.append(0)
	for s: Sample in samples:
		lines.append("point (%.0f, %.0f)  depth %.0f m  band %s  biome %s" % [s.point.x, s.point.y, s.depth_m, s.band, s.biome])
		for i: int in range(targets.targets.size()):
			var t: ViewTarget = targets.targets[i]
			if not t.applies_to(s.band, s.biome):
				continue
			var c: int = measure(t, s)
			sums[i] += c
			ns[i] += 1
			hits[i] += 1 if t.is_met(c) else 0
			lines.append("    %-28s %3d  (want %s)  %s" % [t.label, c, _range_text(t), "met" if t.is_met(c) else "missed"])
	lines.append("")
	lines.append("targets (mean count over sample points in the band and biome):")
	for i: int in range(targets.targets.size()):
		var t: ViewTarget = targets.targets[i]
		var where: String = "%s / %s" % [t.band, t.biome if t.biome != &"" else "any"]
		if ns[i] == 0:
			lines.append("  %-27s %-24s no sample" % [t.label, where])
			continue
		var mean: float = float(sums[i]) / ns[i]
		var met: bool = mean >= t.min_count and (t.max_count < 0 or mean <= t.max_count)
		lines.append("  %-27s %-24s mean %6.1f over %2d points (want %s; %d of %d points in range)  %s" % [
				t.label, where, mean, ns[i], _range_text(t), hits[i], ns[i], "MET" if met else "MISSED"])
	return "\n".join(lines)


static func _range_text(t: ViewTarget) -> String:
	if t.max_count < 0:
		return "%d+" % t.min_count
	return "%d-%d" % [t.min_count, t.max_count]
