class_name GlandLead
extends RefCounted
## Builds a cable's lead: from a gland's exit point, out along the gland axis, turning onto the route heading at
## the route start. Pure and deterministic; the frame is passed in, nothing is read from [GlandTable].
## The plan curve is a straight run of [member NetworkTuning.gland_exit_m] then a cubic Hermite whose tangents are
## lengthened until no bend is tighter than [member NetworkTuning.min_bend_radius_m]. Height sags like a heavy
## cable: steepest at the gland, on the ground within [member NetworkTuning.drape_distance_m].

const MAX_SCALE_FACTOR: float = 40.0


## Returns the lead as points in world space.
## [param exit_point] is the gland exit (its y is the exit height), [param axis] the plan direction out of the gland
## (x, z), [param route_start] and [param route_heading] the plan point and direction where the routed part begins.
## Samples are about [param step] metres apart. [param bend_radius] overrides
## [member NetworkTuning.min_bend_radius_m] when positive (a heavier cable's own limit).
static func build(exit_point: Vector3, axis: Vector2, route_start: Vector2, route_heading: Vector2,
		heights: TerrainGrid, tuning: NetworkTuning, step: float = 0.5, bend_radius: float = -1.0) -> PackedVector3Array:
	var dir: Vector2 = axis.normalized() if axis.length() > 0.0001 else Vector2.RIGHT
	var head: Vector2 = route_heading.normalized() if route_heading.length() > 0.0001 else Vector2.RIGHT
	var p0: Vector2 = Vector2(exit_point.x, exit_point.z)
	var plan: PackedVector2Array = _plan(p0, dir, route_start, head, tuning, maxf(step, 0.01),
			bend_radius if bend_radius > 0.0 else tuning.min_bend_radius_m)
	return _drape(plan, exit_point.y, heights, tuning.drape_distance_m)


static func _plan(p0: Vector2, dir: Vector2, s: Vector2, head: Vector2, tuning: NetworkTuning, step: float,
		radius: float) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array()
	out.append(p0)
	var e: Vector2 = p0 + dir * tuning.gland_exit_m
	var n_straight: int = int(ceil(tuning.gland_exit_m / step))
	for i: int in range(1, n_straight + 1):
		out.append(p0.lerp(e, float(i) / n_straight))
	var limit: float = 1.0 / radius
	var arcs: PackedVector2Array = _arc_line_arc(e, dir, s, head, radius / 0.97, step)
	if arcs.size() > 1:
		out.append_array(arcs.slice(1))
		return out
	var base_m: float = maxf(e.distance_to(s), 2.0 * radius)
	var scale_m: float = base_m
	var best: PackedVector2Array = PackedVector2Array()
	var best_curve: float = INF
	# Tangent growth is capped: a larger scale only makes the curve loop wide, so the tightest candidate wins.
	while scale_m <= base_m * MAX_SCALE_FACTOR:
		var cand: PackedVector2Array = _hermite(e, dir * scale_m, s, head * scale_m, step)
		var all: PackedVector2Array = out.duplicate()
		all.append_array(cand.slice(1))
		var curve: float = _max_curvature(all)
		if curve < best_curve:
			best_curve = curve
			best = cand
		if curve <= limit * 0.98:
			break
		scale_m *= 1.2
	out.append_array(best.slice(1))
	return out


## Shortest arc, line, arc path of radius [param r] from pose (a, da) to pose (b, db); empty when none exists (the poses
## are too close for it). Every bend is exactly 1 / r, so the limit holds without any long loop.
static func _arc_line_arc(a: Vector2, da: Vector2, b: Vector2, db: Vector2, r: float, step: float) -> PackedVector2Array:
	var best: PackedVector2Array = PackedVector2Array()
	var best_len: float = INF
	for sa: int in [-1, 1]:
		for sb: int in [-1, 1]:
			var c1: Vector2 = a + Vector2(-da.y, da.x) * (r * sa)
			var c2: Vector2 = b + Vector2(-db.y, db.x) * (r * sb)
			var d: Vector2 = c2 - c1
			var dist: float = d.length()
			if dist < 0.0001:
				continue
			var dirs: Array[Vector2] = []
			if sa == sb:
				dirs.append(d / dist)
			elif dist >= 2.0 * r:
				var phi: float = asin(2.0 * r / dist)
				dirs.append((d / dist).rotated(phi))
				dirs.append((d / dist).rotated(-phi))
			for u: Vector2 in dirs:
				var turn1: float = fposmod((u.angle() - da.angle()) * sa, TAU)
				var turn2: float = fposmod((db.angle() - u.angle()) * sb, TAU)
				var p1: Vector2 = c1 + (a - c1).rotated(sa * turn1)
				var p2: Vector2 = c2 + (b - c2).rotated(-sb * turn2)
				var line_len: float = (p2 - p1).dot(u)
				if line_len < -0.0001 or ((p2 - p1) - u * line_len).length() > 0.01:
					continue
				var total: float = r * (turn1 + turn2) + line_len
				if total >= best_len:
					continue
				best_len = total
				best = PackedVector2Array()
				best.append(a)
				var n1: int = int(ceil(r * turn1 / step))
				for i: int in range(1, n1 + 1):
					best.append(c1 + (a - c1).rotated(sa * turn1 * i / n1))
				var nl: int = int(ceil(maxf(line_len, 0.0) / step))
				for i: int in range(1, nl + 1):
					best.append(p1.lerp(p2, float(i) / nl))
				var n2: int = int(ceil(r * turn2 / step))
				for i: int in range(1, n2 + 1):
					best.append(c2 + (p2 - c2).rotated(sb * turn2 * i / n2))
				best[best.size() - 1] = b
	return best


static func _hermite(a: Vector2, ta: Vector2, b: Vector2, tb: Vector2, step: float) -> PackedVector2Array:
	var approx: float = a.distance_to(b) + (ta.length() + tb.length()) * 0.5
	var n: int = maxi(8, int(ceil(approx / step)))
	var pts: PackedVector2Array = PackedVector2Array()
	for i: int in range(n + 1):
		var t: float = float(i) / n
		var t2: float = t * t
		var t3: float = t2 * t
		pts.append(a * (2.0 * t3 - 3.0 * t2 + 1.0) + ta * (t3 - 2.0 * t2 + t) + b * (-2.0 * t3 + 3.0 * t2) + tb * (t3 - t2))
	return pts


## Largest Menger curvature over consecutive sample triples.
static func _max_curvature(pts: PackedVector2Array) -> float:
	var worst: float = 0.0
	for i: int in range(1, pts.size() - 1):
		worst = maxf(worst, curvature_at(pts[i - 1], pts[i], pts[i + 1]))
	return worst


## Curvature (1 / radius) of the circle through three points; 0 when they are collinear or coincide.
static func curvature_at(a: Vector2, b: Vector2, c: Vector2) -> float:
	var ab: float = a.distance_to(b)
	var bc: float = b.distance_to(c)
	var ca: float = c.distance_to(a)
	var d: float = ab * bc * ca
	if d < 0.000001:
		return 0.0
	return 2.0 * absf((b - a).cross(c - a)) / d


## [param heights] null (no terrain to hand: a site's own cable) leaves the lead level at the exit height; the cable
## is seated when it is laid.
static func _drape(plan: PackedVector2Array, exit_h: float, heights: TerrainGrid, drape_m: float) -> PackedVector3Array:
	var dist: PackedFloat32Array = PackedFloat32Array()
	var run: float = 0.0
	for i: int in range(plan.size()):
		if i > 0:
			run += plan[i - 1].distance_to(plan[i])
		dist.append(run)
	# The reach snaps to the last sample within the drape distance, so the lead is on the ground by then.
	var reach: float = 0.0
	var ref: float = exit_h
	for i: int in range(plan.size()):
		if dist[i] <= drape_m or i == 0:
			reach = dist[i]
			ref = heights.sample(plan[i].x, plan[i].y) if heights != null else exit_h
	var out: PackedVector3Array = PackedVector3Array()
	for i: int in range(plan.size()):
		var ground: float = heights.sample(plan[i].x, plan[i].y) if heights != null else exit_h
		var h: float = ground
		if dist[i] < reach and reach > 0.0:
			var u: float = 1.0 - dist[i] / reach
			h = maxf(ground, minf(exit_h, ref + (exit_h - ref) * u * u))
		out.append(Vector3(plan[i].x, h, plan[i].y))
	return out
