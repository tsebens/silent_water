class_name CablePath
extends RefCounted
## The path of a cable between two glands: a lead out of each gland ([GlandLead]) and whatever route joins them.
## A cable is defined by its two ends; the network's lines ([NetworkStage]) and a site's own cables ([SiteCables])
## are both built here. Static and deterministic.

## Sample spacing of a gland lead, metres.
const LEAD_STEP_M: float = 2.0
## How far (m) from a route's end a gland lead may join it instead, to avoid a loop.
const JOIN_REACH_M: float = 30.0
## Extra turning (radians) a later join point must save to be chosen over a nearer one.
const JOIN_SLACK_RAD: float = 0.2


## One end of a cable: a gland.
class End:
	extends RefCounted
	## The end of the gland's plug, where the cable leaves it.
	var tip: Vector3 = Vector3.ZERO
	## Plan direction (x, z) out of the gland: square out of the wall it is mounted on.
	var axis: Vector2 = Vector2.RIGHT

	static func at(tip_: Vector3, axis_: Vector2) -> End:
		var e: End = End.new()
		e.tip = tip_
		e.axis = axis_.normalized() if axis_.length() > 0.0001 else Vector2.RIGHT
		return e


## Where the routed part of a cable meets the lead of [param e]: out along the gland axis from the end of its plug,
## past the straight run, by one bend [param radius] more.
static func exit_point(e: End, tuning: NetworkTuning, radius: float) -> Vector2:
	return Vector2(e.tip.x, e.tip.z) + e.axis * (tuning.gland_exit_m + radius)


## A cable straight from gland to gland: the two leads joined by a straight run between their exit points. For ends
## near enough that no routing over terrain is wanted (a site's own cables). Glands square on to each other, in line and too
## close for two leads, get a straight cable, plug to plug. Heights are the tips'; the cable is
## seated on the ground when it is laid ([CableRun]).
static func between(a: End, b: End, tuning: NetworkTuning, radius: float, step: float = LEAD_STEP_M) -> PackedVector3Array:
	var from: Vector2 = exit_point(a, tuning, radius)
	var to: Vector2 = exit_point(b, tuning, radius)
	var route: PackedVector3Array = PackedVector3Array()
	var span: Vector2 = Vector2(b.tip.x - a.tip.x, b.tip.z - a.tip.z)
	var facing: bool = a.axis.dot(b.axis) < -0.95 and absf(span.cross(a.axis)) < 0.25 * radius and span.dot(a.axis) > 0.0
	if facing and (to - from).dot(a.axis) < 2.0 * radius:
		# Two glands square on to each other, in line, too near for two leads (their exit points are within a bend
		# of meeting, or pass): the cable runs plug to plug, which is along both axes.
		var gap: float = Vector2(a.tip.x, a.tip.z).distance_to(Vector2(b.tip.x, b.tip.z))
		var m: int = maxi(int(ceil(gap / maxf(step, 0.01))), 1)
		for k: int in m + 1:
			route.append(a.tip.lerp(b.tip, float(k) / m))
		return route
	var n: int = maxi(int(ceil(from.distance_to(to) / maxf(step, 0.01))), 1)
	for k: int in n + 1:
		var p: Vector2 = from.lerp(to, float(k) / n)
		route.append(Vector3(p.x, lerpf(a.tip.y, b.tip.y, float(k) / n), p.y))
	return assemble(route, a, b, null, tuning, radius, step)


## A cable from a gland to a point with no gland (a lead off a site): the lead out of [param a], then straight to
## [param point] (plan x, z).
static func to_point(a: End, point: Vector2, tuning: NetworkTuning, radius: float, step: float = LEAD_STEP_M) -> PackedVector3Array:
	var from: Vector2 = exit_point(a, tuning, radius)
	var n: int = maxi(int(ceil(from.distance_to(point) / maxf(step, 0.01))), 1)
	var route: PackedVector3Array = PackedVector3Array()
	for k: int in n + 1:
		var p: Vector2 = from.lerp(point, float(k) / n)
		route.append(Vector3(p.x, a.tip.y, p.y))
	return assemble(route, a, null, null, tuning, radius, step)


## A cable's whole polyline, from plug end to plug end: the lead out of [param a], [param route] (which runs between
## the two exit points), the lead out of [param b] reversed. [param b] null is a cable with no end gland: it runs on
## to the route's end. [param heights] null leaves the leads at their tips' height.
static func assemble(route: PackedVector3Array, a: End, b: End, heights: TerrainGrid, tuning: NetworkTuning,
		radius: float, step: float = LEAD_STEP_M) -> PackedVector3Array:
	var start: Array = join(route, false, a.tip, a.axis, heights, tuning, radius, step)
	var out: PackedVector3Array = start[0]
	out[0] = a.tip
	out.resize(out.size() - 1)
	var first: int = start[1]
	var last: int = route.size() - 1
	var end_lead: PackedVector3Array = PackedVector3Array()
	if b != null:
		var end: Array = join(route, true, b.tip, b.axis, heights, tuning, radius, step)
		end_lead = end[0]
		end_lead[0] = b.tip
		last = route.size() - 1 - int(end[1])
	if last < first:
		# The two joins overlap on a short route: both leads join its ends.
		out = start[2]
		out[0] = a.tip
		out.resize(out.size() - 1)
		first = 0
		last = route.size() - 1
		var end_ends: Array = join(route, true, b.tip, b.axis, heights, tuning, radius, step)
		end_lead = end_ends[2]
		end_lead[0] = b.tip
	out.append_array(route.slice(first, last + 1))
	if b != null:
		out.resize(out.size() - 1)
		for k: int in range(end_lead.size() - 1, -1, -1):
			out.append(end_lead[k])
	return out


## The lead from a gland (plug end [param tip], facing [param axis]) onto one end of [param route], and how many
## route points it replaces. Of the route points within [constant JOIN_REACH_M] of that end, it joins the one it
## reaches turning least beyond the heading change it has to make, no tighter than [param radius] (a nearer point
## wins unless a farther one saves [constant JOIN_SLACK_RAD]). A route that turns hard just after its exit point
## would otherwise force the stiff lead into a full loop to meet it there (#2309).
## Returns [lead, points cut, the lead onto the route's very end].
static func join(route: PackedVector3Array, at_end: bool, tip: Vector3, axis: Vector2, heights: TerrainGrid,
		tuning: NetworkTuning, radius: float, step: float = LEAD_STEP_M) -> Array:
	var n: int = route.size()
	var base: Vector3 = route[n - 1] if at_end else route[0]
	var fallback: PackedVector3Array = PackedVector3Array()
	var best: Array = []
	var best_excess: float = INF
	for k: int in range(n - 1):
		var i: int = n - 1 - k if at_end else k
		var p: Vector3 = route[i]
		if k > 0 and Vector2(p.x - base.x, p.z - base.z).length() > JOIN_REACH_M:
			break
		var rest: PackedVector3Array = route.slice(0, i + 1) if at_end else route.slice(i)
		var head: Vector2 = heading_into(rest, at_end)
		var lead: PackedVector3Array = GlandLead.build(tip, axis, Vector2(p.x, p.z), head, heights, tuning, step, radius)
		if k == 0:
			fallback = lead
		var need: float = absf(axis.angle_to(head)) if head.length() > 0.0001 else 0.0
		var excess: float = turning(lead) - need
		if excess < best_excess - JOIN_SLACK_RAD:
			best = [lead, k, fallback]
			best_excess = excess
	if best.is_empty():
		return [fallback, 0, fallback]
	best[2] = fallback
	return best


## Total plan turning (radians) along [param pl].
static func turning(pl: PackedVector3Array) -> float:
	var total: float = 0.0
	var prev: Vector2 = Vector2.ZERO
	for k: int in range(1, pl.size()):
		var d: Vector2 = Vector2(pl[k].x - pl[k - 1].x, pl[k].z - pl[k - 1].z)
		if d.length() < 0.001:
			continue
		if prev != Vector2.ZERO:
			total += absf(prev.angle_to(d))
		prev = d
	return total


## Plan direction the lead at one end of [param route] must arrive with: along the route, away from that end.
static func heading_into(route: PackedVector3Array, at_end: bool) -> Vector2:
	var n: int = route.size()
	var base: Vector3 = route[n - 1] if at_end else route[0]
	for k: int in range(1, n):
		var q: Vector3 = route[n - 1 - k] if at_end else route[k]
		var d: Vector2 = Vector2(q.x - base.x, q.z - base.z)
		if d.length() >= 2.0:
			return d
	return Vector2.ZERO
