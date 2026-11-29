class_name RouteSmoothing
extends RefCounted
## Turns a cell path into a polyline that follows the terrain, and places route markers along it.
## Pure static functions over plain arrays, so they test on synthetic data.


## String-pulls a cell path: from each anchor, jumps to the farthest later point whose straight segment costs no
## more than [param slack] times the path it replaces. [param seg_cost] is a Callable (Vector2, Vector2) -> float
## and [param path_cost] the cumulative path cost at each point. Returns the kept points.
static func shortcut(points: PackedVector2Array, path_cost: PackedFloat64Array, seg_cost: Callable, slack: float) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array()
	if points.size() <= 2:
		return points.duplicate()
	var i: int = 0
	out.append(points[0])
	while i < points.size() - 1:
		var next: int = i + 1
		for j: int in range(points.size() - 1, i + 1, -1):
			var along: float = path_cost[j] - path_cost[i]
			if float(seg_cost.call(points[i], points[j])) <= along * slack:
				next = j
				break
		out.append(points[next])
		i = next
	return out


## Chaikin corner cutting, endpoints fixed.
static func chaikin(points: PackedVector2Array, iterations: int) -> PackedVector2Array:
	var cur: PackedVector2Array = points.duplicate()
	for _it: int in range(iterations):
		if cur.size() < 3:
			break
		var nxt: PackedVector2Array = PackedVector2Array()
		var last: int = cur.size() - 2
		for k: int in range(cur.size() - 1):
			var p: Vector2 = cur[k]
			var q: Vector2 = cur[k + 1]
			nxt.append(p if k == 0 else p.lerp(q, 0.25))
			nxt.append(q if k == last else p.lerp(q, 0.75))
		cur = nxt
	return cur


## Resamples a plan-view path so no segment exceeds [param max_step] and lifts each point to the terrain height.
static func drape(points: PackedVector2Array, heights: TerrainGrid, max_step: float) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	if points.is_empty():
		return out
	out.append(Vector3(points[0].x, heights.sample(points[0].x, points[0].y), points[0].y))
	for k: int in range(1, points.size()):
		var a: Vector2 = points[k - 1]
		var b: Vector2 = points[k]
		var n: int = maxi(1, int(ceil(a.distance_to(b) / max_step)))
		for s: int in range(1, n + 1):
			var p: Vector2 = a.lerp(b, float(s) / n)
			out.append(Vector3(p.x, heights.sample(p.x, p.y), p.y))
	return out


## Length of a polyline (m).
static func length(polyline: PackedVector3Array) -> float:
	var total: float = 0.0
	for k: int in range(1, polyline.size()):
		total += polyline[k - 1].distance_to(polyline[k])
	return total


## Markers every [param spacing] m of polyline length, starting one spacing in; none within half a spacing of the
## far end, so the last gap is never short. Every marker lies on the polyline.
static func markers(polyline: PackedVector3Array, spacing: float) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	if polyline.size() < 2 or spacing <= 0.0:
		return out
	var total: float = length(polyline)
	var count: int = int(floor((total - spacing * 0.5) / spacing))
	if count < 1:
		return out
	# Spread the leftover so the gaps are equal and within a fraction of the tuned value.
	var gap: float = total / (count + 1)
	var want: float = gap
	var walked: float = 0.0
	for k: int in range(1, polyline.size()):
		var a: Vector3 = polyline[k - 1]
		var b: Vector3 = polyline[k]
		var seg: float = a.distance_to(b)
		while out.size() < count and want <= walked + seg and seg > 0.0:
			out.append(a.lerp(b, (want - walked) / seg))
			want += gap
		walked += seg
	return out
