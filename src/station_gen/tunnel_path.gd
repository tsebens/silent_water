class_name TunnelPath
extends RefCounted
## A tunnel's centre line and floor, as the router laid it and every peer rebuilds it (M32.18): the plan is a polyline
## whose every corner is rounded by an arc of [member radius] (tangent to both legs), and the floor is a profile of
## knots (distance along the centre line, floor height), straight between knots. A shaft is two knots at one distance.
##
## Distances are along the plan's centre line, from the first vertex (a's socket). Directions are unit vectors on the
## map (x, z). Turning left means toward -X when facing -Z.

## Arcs sweep no more than this (radians): a rounded corner is less than a U-turn.
const MAX_SWEEP: float = PI * 0.95
## Slack (m) when a leg must hold its two corners' arcs.
const FIT_SLACK_M: float = 0.05

## One piece of the centre line: a straight or an arc.
class Piece:
	extends RefCounted
	var arc: bool = false
	var s0: float = 0.0
	var length: float = 0.0
	var p0: Vector2 = Vector2.ZERO
	var u0: Vector2 = Vector2.ZERO
	## Arcs: +1 turning left, -1 right; the turn's centre; the angle swept (radians).
	var side: float = 0.0
	var centre: Vector2 = Vector2.ZERO
	var sweep: float = 0.0

	func pose(a: float) -> Array:
		if not arc:
			return [p0 + u0 * a, u0]
		var r: float = length / sweep if sweep > 0.0 else 0.0
		var phi: float = a / r if r > 0.0 else 0.0
		var u: Vector2 = TunnelPath.turned(u0, side * phi)
		return [centre - TunnelPath.left(u) * side * r, u]


var vertices: PackedVector2Array = PackedVector2Array()
var radius: float = 0.0
var knots: PackedVector2Array = PackedVector2Array()
var pieces: Array[Piece] = []
## Why the plan cannot be rounded, or "".
var problem: String = ""


## The path through [param plan_vertices] rounded at [param turn_radius], with the floor [param profile_knots].
static func make(plan_vertices: PackedVector2Array, turn_radius: float, profile_knots: PackedVector2Array) -> TunnelPath:
	var p: TunnelPath = TunnelPath.new()
	p.vertices = plan_vertices
	p.radius = turn_radius
	p.knots = profile_knots
	p._round()
	return p


## Left of [param u] on the map: toward -X when [param u] faces -Z.
static func left(u: Vector2) -> Vector2:
	return Vector2(u.y, -u.x)


## [param u] turned by [param angle] radians, positive to the left.
static func turned(u: Vector2, angle: float) -> Vector2:
	return u * cos(angle) + left(u) * sin(angle)


## The signed turn from [param a] to [param b] (radians, positive left), in (-PI, PI].
static func turn(a: Vector2, b: Vector2) -> float:
	return atan2(left(a).dot(b), a.dot(b))


func _round() -> void:
	pieces.clear()
	var n: int = vertices.size()
	if n < 2:
		problem = "a path needs two points"
		return
	var tangents: PackedFloat32Array = PackedFloat32Array()
	tangents.resize(n)
	for i: int in range(1, n - 1):
		var a: Vector2 = (vertices[i] - vertices[i - 1]).normalized()
		var b: Vector2 = (vertices[i + 1] - vertices[i]).normalized()
		var t: float = absf(turn(a, b))
		if t > MAX_SWEEP:
			problem = "a corner turns past %d degrees" % roundi(rad_to_deg(MAX_SWEEP))
		tangents[i] = radius * tan(t * 0.5)
	var s: float = 0.0
	var at: Vector2 = vertices[0]
	for i: int in range(1, n):
		var leg: Vector2 = vertices[i] - vertices[i - 1]
		var u: Vector2 = leg.normalized()
		var straight: float = leg.length() - tangents[i - 1] - tangents[i]
		if straight < -FIT_SLACK_M:
			problem = "a leg is too short for its curves at %s" % vertices[i]
		straight = maxf(straight, 0.0)
		if straight > 1e-4:
			var st: Piece = Piece.new()
			st.s0 = s
			st.length = straight
			st.p0 = at
			st.u0 = u
			pieces.append(st)
			s += straight
			at += u * straight
		if i < n - 1 and tangents[i] > 1e-5:
			var b: Vector2 = (vertices[i + 1] - vertices[i]).normalized()
			var sw: float = turn(u, b)
			var ar: Piece = Piece.new()
			ar.arc = true
			ar.s0 = s
			ar.side = signf(sw)
			ar.sweep = absf(sw)
			ar.length = radius * ar.sweep
			ar.p0 = vertices[i] - u * tangents[i]
			ar.u0 = u
			ar.centre = ar.p0 + left(u) * ar.side * radius
			pieces.append(ar)
			s += ar.length
			at = vertices[i] + b * tangents[i]


## Length of the centre line on plan (m).
func length() -> float:
	if pieces.is_empty():
		return 0.0
	var last: Piece = pieces[pieces.size() - 1]
	return last.s0 + last.length


## The piece at distance [param s].
func piece_at(s: float) -> Piece:
	for p: Piece in pieces:
		if s <= p.s0 + p.length + 1e-6:
			return p
	return pieces[pieces.size() - 1]


## [position, direction] on the map at distance [param s].
func pose(s: float) -> Array:
	var p: Piece = piece_at(s)
	return p.pose(clampf(s - p.s0, 0.0, p.length))


## True when the stretch [param s] ± [param half] lies on one straight.
func straight_at(s: float, half: float) -> bool:
	for p: Piece in pieces:
		if not p.arc and s - half >= p.s0 - 1e-4 and s + half <= p.s0 + p.length + 1e-4:
			return true
	return false


## The floor at distance [param s]; at a shaft, the floor below it unless [param above].
func floor_at(s: float, above: bool = false) -> float:
	if knots.is_empty():
		return 0.0
	for k: int in range(1, knots.size()):
		if absf(knots[k].x - knots[k - 1].x) < 1e-4 and absf(s - knots[k].x) < 1e-3:
			return knots[k].y if above else knots[k - 1].y
	if s <= knots[0].x:
		return knots[0].y
	for k: int in range(1, knots.size()):
		var a: Vector2 = knots[k - 1]
		var b: Vector2 = knots[k]
		if b.x - a.x > 1e-4 and s <= b.x:
			return lerpf(a.y, b.y, (s - a.x) / (b.x - a.x))
	return knots[knots.size() - 1].y


## Each shaft as [distance, floor below, floor above].
func shafts() -> Array:
	var out: Array = []
	for k: int in range(1, knots.size()):
		if absf(knots[k].x - knots[k - 1].x) < 1e-4:
			out.append([knots[k].x, minf(knots[k].y, knots[k - 1].y), maxf(knots[k].y, knots[k - 1].y)])
	return out


## Total rise taken by shafts (m).
func shaft_height() -> float:
	var h: float = 0.0
	for sh: Array in shafts():
		h += float(sh[2]) - float(sh[1])
	return h


## Points along the centre line every [param step] m at most, for drawing and sampling.
func sampled(step: float) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array()
	for s: float in stations(step):
		out.append(pose(s)[0] as Vector2)
	return out


## Distances that break the centre line into pieces no longer than [param step] on curves: every piece's ends, a
## curve every [param step], and every profile knot. Sorted, without repeats.
func stations(step: float) -> PackedFloat32Array:
	var out: Array[float] = []
	for p: Piece in pieces:
		out.append(p.s0)
		if p.arc or step < p.length:
			var n: int = maxi(1, ceili(p.length / step - 1e-6)) if p.arc else 1
			for k: int in range(1, n):
				out.append(p.s0 + p.length * k / n)
	out.append(length())
	for k: Vector2 in knots:
		if k.x > 0.0 and k.x < length():
			out.append(k.x)
	out.sort()
	var clean: PackedFloat32Array = PackedFloat32Array()
	for s: float in out:
		if clean.is_empty() or s - clean[clean.size() - 1] > 1e-3:
			clean.append(s)
	return clean


## The steepest slope between two knots that are not a shaft.
func steepest() -> float:
	var m: float = 0.0
	for k: int in range(1, knots.size()):
		var run: float = knots[k].x - knots[k - 1].x
		if run > 1e-3:
			m = maxf(m, absf(knots[k].y - knots[k - 1].y) / run)
	return m
