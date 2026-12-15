class_name TunnelRouter
extends RefCounted
## Step 5 of a generated station: route each link's tunnel between the structures siting placed
## (docs/station_generation.md, "Tunnels"; M32.5, rules M32.18). Works on the 10 m macro height (and the sediment
## grid, when given), like the siter. The route comes from a few physical rules ([TunnelKit]), as a cable's does
## ([LineRouter], [CableLay]): the plan first, then the floor along it.
##
## **Plan.** A tunnel leaves a free tunnel socket straight out of its port for [member TunnelKit.port_run_m], then runs
## in straights and curves no tighter than [member TunnelKit.turn_radius_m], and enters the other socket the same way.
## The search is a hybrid A*: from each state (position, one of 16 headings) it steps straight
## [member TunnelKit.step_m] or curves a sixteenth of a turn either way at the turn radius, costing metres plus
## [member TunnelKit.turn_cost_m] per quarter turn, and it tries to finish with the shortest clear Dubins curve
## (curve, straight, curve) onto the far port. Positions are kept on the 0.5 m grid for the closed set. A position is
## closed when the tunnel there would come within [member TunnelKit.keep_out_m] of another structure, a dock's
## approach or a tunnel already routed, touch either structure it joins, leave the site, or stand over ground it could
## never meet. (The siter keeps only [member SitingRules.gap_m] between structures, so between the two it joins a
## tunnel may run along a wall.) The plan is kept as a polyline whose corners are rounded at the turn radius.
##
## **Floor.** Along the plan, every 0.5 m, the floor must stand no lower than the ground across the tunnel's width
## less what it may sink ([method TunnelKit.floor_low]: deeper into sediment than into rock) and no higher than the
## tallest stilts ([method TunnelKit.floor_high]), level through each collar ([member TunnelKit.port_level_m]), and
## never steeper than [member TunnelKit.max_slope]. Within those bounds it keeps to the straight grade between the two
## floors, bending only where the ground makes it (as a cable lies taut and touches down only where it must). Where no
## such floor exists, one shaft takes the rise: at least [member TunnelKit.shaft_min_m] and at most
## [member TunnelKit.shaft_max_m], on a straight, level for [member TunnelKit.shaft_length_m] round it; the shortest
## shaft that works is chosen. Where the ground rises too steeply out of a port for any ramp (a dock at a cliff's
## foot), the shaft has to stand at the port itself, so when the floor cannot be settled the plan is made again with
## a port's straight run long enough for one ([method TunnelKit.shaft_run_m]): the far port's, the near port's, then
## both (#2474). The route holds when it is no longer than the link allows, with
## [member TunnelKit.detour_max] for going round what is in the way. Socket pairs are tried nearest first. Same inputs
## give the same routes.

const GRID_M: float = StationProgram.GRID_M
## Headings the search keeps apart: a sixteenth of a turn each.
const HEADINGS: int = 16
## Sample spacing along a route (m), for clearance and the floor.
const SAMPLE_M: float = 0.5
## Slack (m) in the search's test that the ground is within reach of a floor: the floor's own fit is exact.
const GROUND_SLACK_M: float = 0.5

## [member reason] when no floor, ramp or shaft, fits the plan.
const SHAFT_FAILS: String = "too steep for a shaft"

const FREE: int = 1
const CLOSED: int = 2


## One routed tunnel.
class Route:
	extends RefCounted
	var a_slot: StringName
	var a_socket: StringName
	var b_slot: StringName
	var b_socket: StringName
	## The plan's vertices (m, x and z), socket to socket, corners rounded at [member radius].
	var vertices: PackedVector2Array = PackedVector2Array()
	var radius: float = 0.0
	## The floor's knots (m: distance along the centre line, height). A shaft is two knots at one distance.
	var knots: PackedVector2Array = PackedVector2Array()
	## Length to walk (m): centre line plus shaft.
	var length_m: float = 0.0
	## Height of the shaft (m), 0 when ramps made the rise.
	var shaft_m: float = 0.0
	## The centre line, sampled, for keeping later routes clear.
	var line: PackedVector2Array = PackedVector2Array()

	func path() -> TunnelPath:
		return TunnelPath.make(vertices, radius, knots)


## A structure as the router sees it: where its sockets are and how high its floor is.
class End:
	extends RefCounted
	var slot: StringName
	var def: StructureDef
	## Footprint centre on the program grid (m), as the program stores it.
	var centre: Vector2
	var turns: int
	var floor_y: float
	var rect: Rect2

	static func of(spot: StationSiter.Spot) -> End:
		var e: End = End.new()
		e.slot = spot.slot
		e.def = spot.def
		e.centre = (spot.centre / GRID_M).round() * GRID_M
		e.turns = spot.turns
		e.floor_y = roundi(spot.base_y * 100.0) / 100.0
		e.rect = StationSiter.footprint_rect(spot.def, e.centre, spot.turns)
		return e


var kit: TunnelKit
var height: TerrainGrid
## Sediment thickness (m) over the site; null reads as bare rock.
var sediment: TerrainGrid
var site_centre: Vector2
var site_radius: float
var ends: Array[End] = []
## The structures' late pads ([method StationPads.structure_stamps]): the ground a tunnel meets near a structure is
## the pad's. A filled pad is made ground, as soft as sediment.
var pads: Array[TerrainStamp] = []
## World rectangles no tunnel may come near: the docks' approaches.
var keep_clear: Array[Rect2] = []
var routes: Array[Route] = []
## Slot to the tunnel sockets already joined.
var used: Dictionary = {}
## Why the last [method link] failed.
var reason: String = ""
## When above 0, the search's budget instead of [member TunnelKit.max_expansions]: the siter's checks while placing
## give up sooner than the final routing (#2474).
var expansion_cap: int = 0

# Per-route search state.
var _run: Vector2
var _origin: Vector2i
var _size: Vector2i
var _cells: PackedByteArray
var _lo: float
var _hi: float
var _a: End
var _b: End
var _start: Vector2
var _goal: Vector2


## A router for the structures [param spots] placed around [param centre] within [param radius]. With
## [param terrain_sediment], tunnels sink deeper where sediment lies thick.
static func make(tunnel_kit: TunnelKit, terrain_height: TerrainGrid, centre: Vector2, radius: float,
		spots: Array[StationSiter.Spot], siting: SitingRules, terrain_sediment: TerrainGrid = null) -> TunnelRouter:
	var r: TunnelRouter = TunnelRouter.new()
	r.kit = tunnel_kit
	r.height = terrain_height
	r.sediment = terrain_sediment
	r.site_centre = centre
	r.site_radius = radius
	for s: StationSiter.Spot in spots:
		var e: End = End.of(s)
		r.ends.append(e)
		r.pads.append_array(StationPads.structure_stamps(s.def, e.centre, e.turns, e.floor_y, s.pad, siting))
		if s.def.kind == &"dock":
			r.keep_clear.append(StationSiter.approach_rect(s.def, e.centre, e.turns, siting))
	return r


func end_of(slot: StringName) -> End:
	for e: End in ends:
		if e.slot == slot:
			return e
	return null


## Route a tunnel from [param a_slot] to [param b_slot] no longer than [param max_length_m] times the kit's
## [member TunnelKit.detour_max], trying the nearest free socket pairs first. The route, kept as an obstacle for later
## ones, or null with [member reason] set.
func link(a_slot: StringName, b_slot: StringName, max_length_m: float) -> Route:
	var a: End = end_of(a_slot)
	var b: End = end_of(b_slot)
	if a == null or b == null:
		reason = "a linked structure is not placed"
		return null
	var pairs: Array = []
	for sa: StructureSocket in _free(a):
		for sb: StructureSocket in _free(b):
			var d: float = _socket(a, sa).distance_to(_socket(b, sb))
			pairs.append([d, String(sa.id), String(sb.id), sa, sb])
	if pairs.is_empty():
		reason = "no free tunnel socket"
		return null
	pairs.sort_custom(func(x: Array, y: Array) -> bool: return StationSiter._less(x.slice(0, 3), y.slice(0, 3)))
	var reasons: PackedStringArray = PackedStringArray()
	var long_run: float = kit.shaft_run_m()
	var runs: Array[Vector2] = [Vector2(kit.port_run_m, kit.port_run_m), Vector2(kit.port_run_m, long_run),
		Vector2(long_run, kit.port_run_m), Vector2(long_run, long_run)]
	for i: int in range(mini(kit.pair_tries, pairs.size())):
		for run: Vector2 in runs:
			var r: Route = _route(a, pairs[i][3] as StructureSocket, b, pairs[i][4] as StructureSocket, max_length_m, run)
			if r != null:
				routes.append(r)
				_use(a.slot, r.a_socket)
				_use(b.slot, r.b_socket)
				return r
			if not reasons.has(reason):
				reasons.append(reason)
			# Only a floor that could not be settled asks for a shaft at a port.
			if run == runs[0] and reason != SHAFT_FAILS:
				break
	reason = ", ".join(reasons)
	return null


func _free(e: End) -> Array[StructureSocket]:
	var out: Array[StructureSocket] = []
	var taken: Dictionary = used.get(e.slot, {})
	for so: StructureSocket in e.def.sockets_of(&"tunnel"):
		if not taken.has(so.id):
			out.append(so)
	return out


func _use(slot: StringName, socket: StringName) -> void:
	if not used.has(slot):
		used[slot] = {}
	(used[slot] as Dictionary)[socket] = true


## A socket's position (m), to the centimetre.
func _socket(e: End, so: StructureSocket) -> Vector2:
	return (StationSiter.socket_world(e.def, e.centre, e.turns, so) * 100.0).round() * 0.01


## The tunnel from socket [param sa] of [param a] to [param sb] of [param b], leaving each port straight for
## [param run] (m: a's, b's), or null with [member reason] set.
func _route(a: End, sa: StructureSocket, b: End, sb: StructureSocket, max_length_m: float, run: Vector2) -> Route:
	var pa: Vector2 = _socket(a, sa)
	var pb: Vector2 = _socket(b, sb)
	var ua: Vector2 = StationSiter.socket_facing(sa, a.turns).normalized()
	var fb: Vector2 = StationSiter.socket_facing(sb, b.turns).normalized()
	var start: Vector2 = pa + ua * run.x
	var goal: Vector2 = pb + fb * run.y
	_run = run
	_a = a
	_b = b
	_start = start
	_goal = goal
	_lo = minf(a.floor_y, b.floor_y)
	_hi = maxf(a.floor_y, b.floor_y)
	var margin: float = kit.search_margin_m + kit.turn_radius_m
	var lo_m: Vector2 = Vector2(minf(start.x, goal.x), minf(start.y, goal.y)) - Vector2(margin, margin)
	var hi_m: Vector2 = Vector2(maxf(start.x, goal.x), maxf(start.y, goal.y)) + Vector2(margin, margin)
	_origin = Vector2i((lo_m / GRID_M).floor())
	_size = Vector2i((hi_m / GRID_M).ceil()) - _origin + Vector2i.ONE
	_cells = PackedByteArray()
	_cells.resize(_size.x * _size.y)
	if not _stub_clear(pa, start, a) or not _stub_clear(pb, goal, b):
		reason = "a port is blocked"
		return null
	var limit: float = max_length_m * kit.detour_max - run.x - run.y
	var pieces: Array[TunnelPath.Piece] = []
	# Facing ports twice the port run apart: the two runs meet, and the tunnel is one straight.
	var met: bool = start.distance_to(goal) < 0.01 and ua.dot(-fb) > 0.999
	if not met:
		pieces = _search(start, ua, goal, -fb, limit)
		if pieces.is_empty():
			return null
	var r: Route = Route.new()
	r.a_slot = a.slot
	r.a_socket = sa.id
	r.b_slot = b.slot
	r.b_socket = sb.id
	r.radius = kit.turn_radius_m
	r.vertices = _vertices(pa, pieces, pb)
	var path: TunnelPath = TunnelPath.make(r.vertices, r.radius, PackedVector2Array())
	if path.problem != "":
		reason = "plan cannot be rounded: %s" % path.problem
		return null
	r.knots = settle(path, a.floor_y, b.floor_y)
	if r.knots.is_empty():
		return null
	path.knots = r.knots
	r.shaft_m = path.shaft_height()
	r.length_m = path.length() + r.shaft_m
	if r.length_m > max_length_m * kit.detour_max:
		reason = "routed tunnel too long"
		return null
	r.line = path.sampled(1.0)
	return r


## True when the straight port stub from [param from] to [param to] stays clear of everything but its own structure.
func _stub_clear(from: Vector2, to: Vector2, own: End) -> bool:
	var steps: int = maxi(1, ceili(from.distance_to(to) / SAMPLE_M))
	for k: int in range(steps + 1):
		if _closed_at(from.lerp(to, float(k) / steps), own):
			return false
	return _free_at(to)


# ---- plan -----------------------------------------------------------------------------------------------------------

## The pieces of the plan from [param start] heading [param u_start] to [param goal] arriving heading [param u_goal],
## no longer than [param limit] m, or empty with [member reason] set.
func _search(start: Vector2, u_start: Vector2, goal: Vector2, u_goal: Vector2, limit: float) -> Array[TunnelPath.Piece]:
	var n: int = _size.x * _size.y * HEADINGS
	var best: PackedFloat32Array = PackedFloat32Array()
	best.resize(n)
	best.fill(INF)
	var parent: PackedInt32Array = PackedInt32Array()
	parent.resize(n)
	parent.fill(-1)
	var at: PackedVector2Array = PackedVector2Array()
	at.resize(n)
	var h0: int = _heading_index(u_start)
	var s0: int = _state(start, h0)
	if s0 < 0:
		reason = "no clear route"
		return []
	best[s0] = 0.0
	at[s0] = start
	var heap: Array = []
	var counter: int = 0
	_push(heap, [start.distance_to(goal), counter, s0])
	var expanded: int = 0
	var turn: float = TAU / HEADINGS
	var arc_len: float = kit.turn_radius_m * turn
	var turn_price: float = kit.turn_cost_m * turn / (PI * 0.5)
	while not heap.is_empty():
		var top: Array = _pop(heap)
		var s: int = top[2]
		var g: float = best[s]
		var p: Vector2 = at[s]
		if float(top[0]) > g + p.distance_to(goal) + 1e-4:
			continue
		var h: int = s % HEADINGS
		var u: Vector2 = _heading(h)
		expanded += 1
		if expanded > (expansion_cap if expansion_cap > 0 else kit.max_expansions):
			reason = "route search gave up"
			return []
		# Try to finish: the shortest clear Dubins curve onto the far port.
		if expanded % 3 == 1 or p.distance_to(goal) < kit.turn_radius_m * 4.0:
			for cand: Array in dubins(p, u, goal, u_goal, kit.turn_radius_m):
				if g + float(cand[0]) > limit:
					break
				var tail: Array[TunnelPath.Piece] = []
				tail.assign(cand[1])
				if _pieces_clear(tail):
					var out: Array[TunnelPath.Piece] = _trace(s, parent, at)
					out.append_array(tail)
					return out
		for side: int in [0, 1, -1]:
			var piece: TunnelPath.Piece = _step(p, u, side, turn)
			var end: Array = piece.pose(piece.length)
			var np: Vector2 = end[0]
			var nh: int = posmod(h + side, HEADINGS)
			var ns: int = _state(np, nh)
			if ns < 0 or not _pieces_clear([piece]):
				continue
			var ng: float = g + (kit.step_m if side == 0 else arc_len + turn_price)
			if ng > limit:
				continue
			if ng < best[ns] - 1e-5:
				best[ns] = ng
				parent[ns] = s
				at[ns] = np
				counter += 1
				_push(heap, [ng + np.distance_to(goal), counter, ns])
	reason = "no clear route"
	return []


## One search step from [param p] heading [param u]: straight ([param side] 0) or a curve of [param angle] to the
## left (1) or right (-1) at the turn radius.
func _step(p: Vector2, u: Vector2, side: int, angle: float) -> TunnelPath.Piece:
	var piece: TunnelPath.Piece = TunnelPath.Piece.new()
	piece.p0 = p
	piece.u0 = u
	if side == 0:
		piece.length = kit.step_m
		return piece
	piece.arc = true
	piece.side = float(side)
	piece.sweep = angle
	piece.length = kit.turn_radius_m * angle
	piece.centre = p + TunnelPath.left(u) * piece.side * kit.turn_radius_m
	return piece


## The search's pieces from the start to state [param s].
func _trace(s: int, parent: PackedInt32Array, at: PackedVector2Array) -> Array[TunnelPath.Piece]:
	var chain: Array[int] = []
	var k: int = s
	while k >= 0:
		chain.push_front(k)
		k = parent[k]
	var out: Array[TunnelPath.Piece] = []
	var turn: float = TAU / HEADINGS
	for i: int in range(1, chain.size()):
		var h0: int = chain[i - 1] % HEADINGS
		var h1: int = chain[i] % HEADINGS
		var side: int = 0 if h0 == h1 else (1 if posmod(h1 - h0, HEADINGS) == 1 else -1)
		out.append(_step(at[chain[i - 1]], _heading(h0), side, turn))
	return out


## Heading [param h] as a direction: 0 faces -Z, counting to the left.
static func _heading(h: int) -> Vector2:
	return TunnelPath.turned(Vector2(0.0, -1.0), h * TAU / HEADINGS)


static func _heading_index(u: Vector2) -> int:
	return posmod(roundi(TunnelPath.turn(Vector2(0.0, -1.0), u) / (TAU / HEADINGS)), HEADINGS)


func _state(p: Vector2, h: int) -> int:
	var c: Vector2i = Vector2i((p / GRID_M).round()) - _origin
	if c.x < 0 or c.y < 0 or c.x >= _size.x or c.y >= _size.y:
		return -1
	return (c.y * _size.x + c.x) * HEADINGS + h


## The shortest curve-straight-curve paths at [param r] from ([param p0], [param u0]) to ([param p1], [param u1]), as
## [length, pieces] sorted shortest first. Each curve turns less than half a turn.
static func dubins(p0: Vector2, u0: Vector2, p1: Vector2, u1: Vector2, r: float) -> Array:
	var out: Array = []
	for s0: float in [1.0, -1.0]:
		for s1: float in [1.0, -1.0]:
			var c0: Vector2 = p0 + TunnelPath.left(u0) * s0 * r
			var c1: Vector2 = p1 + TunnelPath.left(u1) * s1 * r
			var d: Vector2 = c1 - c0
			var dist: float = d.length()
			var v: Vector2
			if s0 == s1:
				if dist < 1e-6:
					v = u0 if is_zero_approx(TunnelPath.turn(u0, u1)) else Vector2.ZERO
					if v == Vector2.ZERO:
						continue
				else:
					v = d / dist
			else:
				if dist < 2.0 * r:
					continue
				var e: Vector2 = d / dist
				var beta: float = asin(clampf(2.0 * s0 * r / dist, -1.0, 1.0))
				v = e * cos(beta) + TunnelPath.left(e) * sin(beta)
			var t0: Vector2 = c0 - TunnelPath.left(v) * s0 * r
			var t1: Vector2 = c1 - TunnelPath.left(v) * s1 * r
			var straight: float = (t1 - t0).dot(v)
			if straight < -1e-4:
				continue
			var sw0: float = fposmod(TunnelPath.turn(u0, v) * s0, TAU)
			var sw1: float = fposmod(TunnelPath.turn(v, u1) * s1, TAU)
			sw0 = 0.0 if sw0 > TAU - 1e-6 else sw0
			sw1 = 0.0 if sw1 > TAU - 1e-6 else sw1
			if sw0 > PI or sw1 > PI:
				continue
			var pieces: Array = []
			if sw0 > 1e-6:
				var a: TunnelPath.Piece = TunnelPath.Piece.new()
				a.arc = true
				a.side = s0
				a.sweep = sw0
				a.length = r * sw0
				a.p0 = p0
				a.u0 = u0
				a.centre = c0
				pieces.append(a)
			if straight > 1e-4:
				var st: TunnelPath.Piece = TunnelPath.Piece.new()
				st.p0 = t0
				st.u0 = v
				st.length = straight
				pieces.append(st)
			if sw1 > 1e-6:
				var b: TunnelPath.Piece = TunnelPath.Piece.new()
				b.arc = true
				b.side = s1
				b.sweep = sw1
				b.length = r * sw1
				b.p0 = t1
				b.u0 = v
				b.centre = c1
				pieces.append(b)
			out.append([r * (sw0 + sw1) + maxf(straight, 0.0), pieces])
	out.sort_custom(func(x: Array, y: Array) -> bool: return float(x[0]) < float(y[0]))
	return out


## True when some pair of tunnel sockets between [param a] and [param b] (port positions [param ports_a] and
## [param ports_b], facings [param faces_a] and [param faces_b]) can be joined by the shortest kind of tunnel the kit
## allows (straight out of each port, then a curve, a straight and a curve at the turn radius) clear of both
## structures' footprints [param rect_a] and [param rect_b] and of the [param others] placed, over ground a floor
## could follow ([param ground] takes a point and its distance along the tunnel from the nearer socket), no longer
## than [param limit] m. Ignores tunnels and the dock's approach: the siter's quick test that a placement leaves room
## for its tunnel. Nearest pairs first, at most [member TunnelKit.pair_tries].
static func turnable(tk: TunnelKit, ports_a: PackedVector2Array, faces_a: PackedVector2Array, rect_a: Rect2,
		ports_b: PackedVector2Array, faces_b: PackedVector2Array, rect_b: Rect2, others: Array[Rect2],
		ground: Callable, limit: float) -> bool:
	var pairs: Array = []
	for i: int in range(ports_a.size()):
		for j: int in range(ports_b.size()):
			pairs.append([ports_a[i].distance_to(ports_b[j]), i, j])
	pairs.sort_custom(func(x: Array, y: Array) -> bool: return StationSiter._less(x, y))
	var keep_a: Rect2 = rect_a.grow(tk.width_m * 0.5 - 0.05)
	var keep_b: Rect2 = rect_b.grow(tk.width_m * 0.5 - 0.05)
	var keep: Array[Rect2] = [keep_a, keep_b]
	for o: Rect2 in others:
		keep.append(o.grow(tk.width_m * 0.5 + tk.keep_out_m - 0.05))
	for k: int in range(mini(tk.pair_tries, pairs.size())):
		var i: int = pairs[k][1]
		var j: int = pairs[k][2]
		var start: Vector2 = ports_a[i] + faces_a[i] * tk.port_run_m
		var goal: Vector2 = ports_b[j] + faces_b[j] * tk.port_run_m
		if _inside_any(keep, start) or _inside_any(keep, goal):
			continue
		for cand: Array in dubins(start, faces_a[i], goal, -faces_b[j], tk.turn_radius_m):
			var total: float = float(cand[0]) + 2.0 * tk.port_run_m
			if total > limit:
				break
			var clear: bool = true
			var along: float = tk.port_run_m
			for piece: TunnelPath.Piece in cand[1]:
				var steps: int = maxi(1, ceili(piece.length))
				for n: int in range(steps + 1):
					var at: float = piece.length * n / steps
					var q: Vector2 = piece.pose(at)[0]
					if _inside_any(keep, q) or not bool(ground.call(q, minf(along + at, total - along - at))):
						clear = false
						break
				along += piece.length
				if not clear:
					break
			if clear:
				return true
	return false


static func _inside_any(rects: Array[Rect2], p: Vector2) -> bool:
	for r: Rect2 in rects:
		if r.has_point(p):
			return true
	return false


## The plan's vertices: [param from], a corner per curve (split so none turns more than a quarter), [param to].
static func _vertices_of(from: Vector2, pieces: Array[TunnelPath.Piece], to: Vector2, r: float) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array([from])
	var i: int = 0
	while i < pieces.size():
		var p: TunnelPath.Piece = pieces[i]
		if not p.arc:
			i += 1
			continue
		# One curve: this piece and every curve after it turning the same way.
		var sweep: float = p.sweep
		var j: int = i + 1
		while j < pieces.size() and pieces[j].arc and pieces[j].side == p.side:
			sweep += pieces[j].sweep
			j += 1
		var parts: int = maxi(1, ceili(sweep / (PI * 0.5) - 1e-6))
		var each: float = sweep / parts
		for k: int in range(parts):
			var u: Vector2 = TunnelPath.turned(p.u0, p.side * each * k)
			var start: Vector2 = p.centre - TunnelPath.left(u) * p.side * r
			out.append(start + u * r * tan(each * 0.5))
		i = j
	out.append(to)
	var clean: PackedVector2Array = PackedVector2Array()
	for v: Vector2 in out:
		var c: Vector2 = (v * 100.0).round() * 0.01
		if clean.is_empty() or clean[clean.size() - 1].distance_to(c) > 0.005:
			clean.append(c)
	return clean


func _vertices(from: Vector2, pieces: Array[TunnelPath.Piece], to: Vector2) -> PackedVector2Array:
	return _vertices_of(from, pieces, to, kit.turn_radius_m)


## True when every point along [param pieces] is free.
func _pieces_clear(pieces: Array) -> bool:
	for piece: TunnelPath.Piece in pieces:
		var steps: int = maxi(1, ceili(piece.length / SAMPLE_M))
		for k: int in range(1, steps + 1):
			if not _free_at(piece.pose(piece.length * k / steps)[0] as Vector2):
				return false
	return true


## True when ground of (height, sediment) [param ground] lies within reach of a floor [param from_port_m] along the
## tunnel from the nearer socket, between floors [param lo] and [param hi]: not higher than a ramp could climb (the
## floor level through the collar) nor deeper than the stilts reach. Loose by [constant GROUND_SLACK_M]: the floor's
## own fit is exact, this only keeps a search off ground no floor could follow.
static func within_reach(tk: TunnelKit, ground: Vector2, from_port_m: float, lo: float, hi: float) -> bool:
	var climb: float = tk.max_slope * maxf(0.0, from_port_m - tk.port_level_m) + GROUND_SLACK_M
	return tk.floor_low(ground.x, ground.y) <= hi + climb and tk.floor_high(ground.x) >= lo - climb


## True when a tunnel's centre line may pass through [param p]. Structures and docks' approaches are tested at
## [param p] itself, so a tunnel may run close along a wall; tunnels already routed and the ground once per 0.5 m cell
## per route.
func _free_at(p: Vector2) -> bool:
	var local: Vector2i = Vector2i((p / GRID_M).round()) - _origin
	if local.x < 0 or local.y < 0 or local.x >= _size.x or local.y >= _size.y:
		return false
	if _blocked_at(p, null):
		return false
	var i: int = local.y * _size.x + local.x
	if _cells[i] == 0:
		var c: Vector2 = Vector2(local + _origin) * GRID_M
		var closed: bool = _near_route(c)
		if not closed:
			# Ground the floor could never meet: higher than a ramp could climb from the nearer socket (level through
			# its collar), or deeper than the stilts reach below the lower floor. The floor's own fit decides the
			# rest; this only keeps the search off ground no floor could follow.
			var from_port: float = minf(c.distance_to(_start) + _run.x, c.distance_to(_goal) + _run.y)
			closed = not within_reach(kit, _ground_at(c), from_port, _lo, _hi)
		_cells[i] = CLOSED if closed else FREE
	return _cells[i] == FREE


## True when a tunnel centred at [param p] would come too near a structure (but [param own]), a dock's approach or a
## routed tunnel, or leave the site. The two structures being joined need only not be touched.
func _closed_at(p: Vector2, own: End) -> bool:
	return _blocked_at(p, own) or _near_route(p)


## True when a tunnel centred at [param p] would come too near a structure (but [param own]) or a dock's approach,
## or leave the site.
func _blocked_at(p: Vector2, own: End) -> bool:
	var half: float = kit.width_m * 0.5
	if p.distance_to(site_centre) > site_radius + kit.search_margin_m:
		return true
	for e: End in ends:
		var grow: float = half if (e == _a or e == _b) else half + kit.keep_out_m
		if e != own and e.rect.grow(grow).has_point(p):
			return true
	for r: Rect2 in keep_clear:
		if r.grow(half).has_point(p):
			return true
	return false


## True when a tunnel centred at [param p] would come too near one already routed.
func _near_route(p: Vector2) -> bool:
	var apart: float = kit.width_m + kit.keep_out_m
	for t: Route in routes:
		for k: int in range(t.line.size() - 1):
			if p.distance_to(Geometry2D.get_closest_point_to_segment(p, t.line[k], t.line[k + 1])) < apart:
				return true
	return false


## The ground at [param p] as (height, sediment thickness), with the structures' pads applied.
func _ground_at(p: Vector2) -> Vector2:
	return ground_with(height, sediment, pads, kit, p)


## The ground of [param ground_height] and [param ground_sediment] (or bare rock) at [param p] as (height, sediment
## thickness), with [param stamps] applied: a filled pad is made ground, as soft as sediment can be.
static func ground_with(ground_height: TerrainGrid, ground_sediment: TerrainGrid, stamps: Array[TerrainStamp],
		tk: TunnelKit, p: Vector2) -> Vector2:
	var h: float = ground_height.sample(p.x, p.y)
	var sed: float = maxf(ground_sediment.sample(p.x, p.y), 0.0) if ground_sediment != null else 0.0
	for st: TerrainStamp in stamps:
		var w: float = st.weight(p.x, p.y)
		if w > 0.0:
			h = st.apply(p.x, p.y, h)
			if st.fill:
				sed = lerpf(sed, tk.sink_soft_m, w)
	return Vector2(h, sed)


# ---- floor ----------------------------------------------------------------------------------------------------------

## The floor along [param path] from [param fa] at a's socket to [param fb] at b's, as knots (see the class
## description), or empty with [member reason] set.
func settle(path: TunnelPath, fa: float, fb: float) -> PackedVector2Array:
	var length: float = path.length()
	var n: int = maxi(2, ceili(length / SAMPLE_M) + 1)
	var s: PackedFloat64Array = PackedFloat64Array()
	var lo: PackedFloat64Array = PackedFloat64Array()
	var hi: PackedFloat64Array = PackedFloat64Array()
	var half: float = kit.width_m * 0.5
	for i: int in range(n):
		var d: float = length * i / (n - 1)
		s.append(d)
		var pose: Array = path.pose(d)
		var c: Vector2 = pose[0]
		var side: Vector2 = TunnelPath.left(pose[1] as Vector2) * half
		var g_hi: float = -INF
		var g_lo: float = INF
		var sed: float = INF
		for q: Vector2 in [c - side, c, c + side]:
			var ground: Vector2 = _ground_at(q)
			g_hi = maxf(g_hi, ground.x)
			g_lo = minf(g_lo, ground.x)
			sed = minf(sed, ground.y)
		if d <= kit.port_level_m + 1e-4:
			lo.append(fa)
			hi.append(fa)
		elif d >= length - kit.port_level_m - 1e-4:
			lo.append(fb)
			hi.append(fb)
		else:
			lo.append(kit.floor_low(g_hi, sed))
			hi.append(kit.floor_high(g_lo))
	var m: float = kit.max_slope
	var whole: PackedFloat64Array = _fit(s, lo, hi, _grade(s, 0, n - 1, kit.port_level_m, length - kit.port_level_m, fa, fb), m)
	if not whole.is_empty():
		return _knots(s, whole, -1, 0.0)
	# No ramp makes it: one shaft, the shortest that works, nearest the middle among those. The floor is level for
	# half the shaft's length either side of it, so each side is fitted up to the end of its landing, whose bounds
	# are the tightest under the landing.
	var hl: float = kit.shaft_length_m * 0.5
	var rise: float = signf(fb - fa) if not is_equal_approx(fa, fb) else 0.0
	var best: Array = []
	for c: int in range(1, n - 1):
		if s[c] - hl < kit.port_level_m or s[c] + hl > length - kit.port_level_m or not path.straight_at(s[c], hl):
			continue
		var kl: int = _index_at(s, s[c] - hl)
		var kr: int = _index_at(s, s[c] + hl)
		var lb: Array = _bounds_at_end(s.slice(0, kl + 1), _landed(lo, 0, kl, c, true), _landed(hi, 0, kl, c, false), m, false)
		var rb: Array = _bounds_at_end(s.slice(kr), _landed(lo, kr, n - 1, c, true), _landed(hi, kr, n - 1, c, false), m, true)
		if lb.is_empty() or rb.is_empty():
			continue
		for sign: float in ([rise] if rise != 0.0 else [1.0, -1.0]):
			# The jump J = above - below: sign * J within the shaft's sizes, and possible from both sides.
			var a_j: float = maxf(float(rb[0]) - float(lb[1]), kit.shaft_min_m if sign > 0.0 else -kit.shaft_max_m)
			var b_j: float = minf(float(rb[1]) - float(lb[0]), kit.shaft_max_m if sign > 0.0 else -kit.shaft_min_m)
			if a_j > b_j + 1e-6:
				continue
			var jump: float = a_j if sign > 0.0 else b_j
			var key: Array = [absf(jump), absf(s[c] - length * 0.5)]
			if best.is_empty() or key[0] < best[0][0] - 1e-6 or (absf(key[0] - best[0][0]) <= 1e-6 and key[1] < best[0][1]):
				best = [key, c, jump, lb, rb, kl, kr]
	if best.is_empty():
		reason = SHAFT_FAILS
		return PackedVector2Array()
	var c2: int = best[1]
	var jump2: float = best[2]
	var lb2: Array = best[3]
	var rb2: Array = best[4]
	var kl2: int = best[5]
	var kr2: int = best[6]
	# The landing below as near the port's floor as both sides allow.
	var below: float = clampf(fa, maxf(float(lb2[0]), float(rb2[0]) - jump2), minf(float(lb2[1]), float(rb2[1]) - jump2))
	var l_lo: PackedFloat64Array = lo.slice(0, kl2 + 1)
	var l_hi: PackedFloat64Array = hi.slice(0, kl2 + 1)
	l_lo[kl2] = below
	l_hi[kl2] = below
	var r_lo: PackedFloat64Array = lo.slice(kr2)
	var r_hi: PackedFloat64Array = hi.slice(kr2)
	r_lo[0] = below + jump2
	r_hi[0] = below + jump2
	var left: PackedFloat64Array = _fit(s.slice(0, kl2 + 1), l_lo, l_hi, _grade(s, 0, kl2, kit.port_level_m, s[kl2], fa, below), m)
	var right: PackedFloat64Array = _fit(s.slice(kr2), r_lo, r_hi, _grade(s, kr2, n - 1, s[kr2], length - kit.port_level_m, below + jump2, fb), m)
	if left.is_empty() or right.is_empty():
		reason = SHAFT_FAILS
		return PackedVector2Array()
	var f: PackedFloat64Array = left
	for i: int in range(kl2 + 1, kr2):
		f.append(below if i <= c2 else below + jump2)
	f.append_array(right)
	return _knots(s, f, c2, below + jump2)


## Over samples [param i0] to [param i1]: [param from] up to [param d0], [param to] from [param d1], and the
## straight grade between.
static func _grade(s: PackedFloat64Array, i0: int, i1: int, d0: float, d1: float, from: float, to: float) -> PackedFloat64Array:
	var out: PackedFloat64Array = PackedFloat64Array()
	for i: int in range(i0, i1 + 1):
		out.append(lerpf(from, to, clampf((s[i] - d0) / maxf(d1 - d0, 1e-6), 0.0, 1.0)))
	return out


## The first sample at or past [param d].
static func _index_at(s: PackedFloat64Array, d: float) -> int:
	for i: int in range(s.size()):
		if s[i] >= d - 1e-4:
			return i
	return s.size() - 1


## Bounds [param v] over samples [param i0] to [param i1], where the end nearer the shaft at [param c] takes the
## tightest bound under the landing: the highest low ([param low]) or the lowest high.
static func _landed(v: PackedFloat64Array, i0: int, i1: int, c: int, low: bool) -> PackedFloat64Array:
	var out: PackedFloat64Array = v.slice(i0, i1 + 1)
	var before: bool = i1 < c
	var k: int = out.size() - 1 if before else 0
	for i: int in range(i1 if before else c, (c if before else i0) + 1):
		out[k] = maxf(out[k], v[i]) if low else minf(out[k], v[i])
	return out


## The lowest line no steeper than [param m] on or above [param v] ([param above]), or the highest on or below it.
static func _envelope(s: PackedFloat64Array, v: PackedFloat64Array, m: float, above: bool) -> PackedFloat64Array:
	var out: PackedFloat64Array = v.duplicate()
	for i: int in range(1, s.size()):
		var reach: float = m * (s[i] - s[i - 1])
		out[i] = maxf(out[i], out[i - 1] - reach) if above else minf(out[i], out[i - 1] + reach)
	for i: int in range(s.size() - 2, -1, -1):
		var reach: float = m * (s[i + 1] - s[i])
		out[i] = maxf(out[i], out[i + 1] - reach) if above else minf(out[i], out[i + 1] + reach)
	return out


## A floor between [param lo] and [param hi] no steeper than [param m], as near [param target] as the bounds allow;
## empty when there is none.
static func _fit(s: PackedFloat64Array, lo: PackedFloat64Array, hi: PackedFloat64Array, target: PackedFloat64Array,
		m: float) -> PackedFloat64Array:
	var low: PackedFloat64Array = _envelope(s, lo, m, true)
	var high: PackedFloat64Array = _envelope(s, hi, m, false)
	var out: PackedFloat64Array = PackedFloat64Array()
	for i: int in range(s.size()):
		if low[i] > high[i] + 1e-4:
			return PackedFloat64Array()
		out.append(clampf(target[i], low[i], high[i]))
	return out


## The floors a slope-limited line can have at the last sample ([param at_start] false) or the first, as [lo, hi];
## empty when no line fits.
static func _bounds_at_end(s: PackedFloat64Array, lo: PackedFloat64Array, hi: PackedFloat64Array, m: float,
		at_start: bool) -> Array:
	var low: PackedFloat64Array = _envelope(s, lo, m, true)
	var high: PackedFloat64Array = _envelope(s, hi, m, false)
	for i: int in range(s.size()):
		if low[i] > high[i] + 1e-4:
			return []
	var k: int = 0 if at_start else s.size() - 1
	return [low[k], high[k]]


## Knots where the slope changes, with a shaft at sample [param shaft] (rising or falling to [param above]) when it
## is not -1. The floor at the shaft's sample in [param f] is the one below its jump.
static func _knots(s: PackedFloat64Array, f: PackedFloat64Array, shaft: int, above: float) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array([Vector2(s[0], f[0])])
	for i: int in range(1, f.size() - 1):
		if i == shaft:
			out.append(Vector2(s[i], f[i]))
			out.append(Vector2(s[i], above))
			continue
		# Either side of a shaft the floor is level, whatever the jump.
		var before: float = 0.0 if i - 1 == shaft else (f[i] - f[i - 1]) / (s[i] - s[i - 1])
		var after: float = 0.0 if i + 1 == shaft else (f[i + 1] - f[i]) / (s[i + 1] - s[i])
		if absf(after - before) > 1e-3:
			out.append(Vector2(s[i], f[i]))
	out.append(Vector2(s[s.size() - 1], f[f.size() - 1]))
	return out


# Binary heap of [f, counter, state], least f first, ties by counter so the order never depends on the platform.
static func _push(heap: Array, item: Array) -> void:
	heap.append(item)
	var i: int = heap.size() - 1
	while i > 0:
		var p: int = (i - 1) / 2
		if not _before(heap[i], heap[p]):
			break
		var t: Variant = heap[i]
		heap[i] = heap[p]
		heap[p] = t
		i = p


static func _pop(heap: Array) -> Array:
	var top: Array = heap[0]
	var last: Array = heap.pop_back()
	if heap.is_empty():
		return top
	heap[0] = last
	var i: int = 0
	var n: int = heap.size()
	while true:
		var l: int = i * 2 + 1
		var m: int = i
		if l < n and _before(heap[l], heap[m]):
			m = l
		if l + 1 < n and _before(heap[l + 1], heap[m]):
			m = l + 1
		if m == i:
			break
		var t: Variant = heap[i]
		heap[i] = heap[m]
		heap[m] = t
		i = m
	return top


static func _before(x: Array, y: Array) -> bool:
	return float(x[0]) < float(y[0]) or (float(x[0]) == float(y[0]) and int(x[1]) < int(y[1]))

