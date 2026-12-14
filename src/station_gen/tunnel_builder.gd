class_name TunnelBuilder
extends RefCounted
## Builds one routed tunnel ([StationProgram.Tunnel]) from the tunnel kit's pieces (M32.15, #2457): the generated
## scenes in assets/models/facility_parts/tunnel_kit/ (tools/cadkit/scenes/tunnel_kit.py, which documents each
## piece's frame). Every peer builds the same geometry from the same program.
##
## Along each run the floor follows [method StationProgram.Tunnel.run_floor]: level through the ports, the bends and
## round a shaft, ramping between. A run is laid as one stretched `run` piece per stretch of constant slope, sheared
## (not rotated) so its ribs, glass and walls stay vertical; each run is cut back by the setback of the bend at its end
## ([method TunnelKit.setback]) or by half a shaft. Ribs stand at every joint and at most [constant RIB_EVERY_M]
## apart, with a steel frame between two; a stilt stands under a rib wherever the ground falls away below the slab.
## A shaft is a concrete well [member TunnelKit.shaft_length_m] long with a doorway at each floor and the ladder
## under the upper one.
##
## Colours come from the pieces' palette roles; nothing here names one.

const PIECE: String = "res://assets/models/facility_parts/tunnel_kit/tunnel_kit_%s.tscn"
const LADDER: String = "res://assets/models/facility_parts/ladder/ladder.tscn"
## Most distance between two ribs along a run (m).
const RIB_EVERY_M: float = 2.0
## No frame in a bay shorter than this (m).
const FRAME_MIN_BAY_M: float = 1.2
## The slab under the floor (m); the run piece's underside.
const SLAB_M: float = 0.4
## The collar's depth from the structure's wall (m); no rib stands within it and a half rib of it.
const COLLAR_DEPTH_M: float = 0.6
const RIB_DEPTH_M: float = 0.3
## The kit's outer half width (m), at a shaft's side walls.
const HALF_WIDTH_M: float = 1.55
## A shaft's walls and how far its doorway wall reaches above the floor (m).
const SHAFT_WALL_M: float = 0.2
const SHAFT_DOOR_M: float = 3.1
## A stilt only where the ground is at least this far below the slab (m).
const STILT_MIN_GAP_M: float = 0.15
## The stilt's foot stands this far proud of the ground (m).
const FOOT_PROUD_M: float = 0.15
## Where a climber steps to from the shaft's ladder: through the upper doorway into the tunnel (m, ladder frame).
const STEP_THROUGH_M: float = 1.5


## The tunnel's geometry in world space. [param ground] maps a map position (x, z in metres) to the ground's height;
## without it no stilts are placed.
static func build(tunnel: StationProgram.Tunnel, kit: TunnelKit, ground: Callable = Callable()) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "Tunnel_%s_%s" % [tunnel.a_slot, tunnel.b_slot]
	var pts: PackedVector2Array = tunnel.points()
	var runs: Array[Vector2i] = tunnel.runs()
	if runs.is_empty():
		return root
	var ribs: Array[Transform3D] = []
	for r: int in range(runs.size()):
		_lay_run(root, tunnel, kit, r, ribs)
	for i: int in range(1, pts.size() - 1):
		var t: int = tunnel.turn_at(i)
		if t > 0 and not tunnel.is_shaft(i):
			_lay_bend(root, tunnel, i, t)
	for i: int in range(1, pts.size()):
		if pts[i] == pts[i - 1]:
			_lay_shaft(root, tunnel, kit, i - 1, ground)
	# The collars: one at each socket, its back on the structure's wall.
	var first: Vector2 = _dir(pts[runs[0].x], pts[runs[0].y])
	var last_run: Vector2i = runs[runs.size() - 1]
	var last: Vector2 = _dir(pts[last_run.y], pts[last_run.x])
	_add(root, "collar", _frame(pts[0], tunnel.floors_cm[0] / 100.0, first))
	_add(root, "collar", _frame(pts[pts.size() - 1], tunnel.floors_cm[pts.size() - 1] / 100.0, last))
	for xf: Transform3D in ribs:
		_add(root, "rib", xf)
		if ground.is_valid():
			_lay_stilt(root, xf, ground)
	return root


## The pieces' scene for [param piece] (`run`, `rib`, `bend_90`, ...).
static func scene(piece: String) -> PackedScene:
	return load(PIECE % piece) as PackedScene


## The frame of a piece at map position [param at] (m) on floor [param floor_y], the tunnel running along [param dir].
static func _frame(at: Vector2, floor_y: float, dir: Vector2) -> Transform3D:
	var right: Vector3 = Vector3(-dir.y, 0.0, dir.x)
	return Transform3D(Basis(right, Vector3.UP, -Vector3(dir.x, 0.0, dir.y)), Vector3(at.x, floor_y, at.y))


static func _dir(a: Vector2, b: Vector2) -> Vector2:
	return (b - a).normalized()


## How far a run is cut back from waypoint [param i]: a bend's setback or half a shaft.
static func _trim(tunnel: StationProgram.Tunnel, kit: TunnelKit, i: int) -> float:
	if tunnel.is_shaft(i):
		return kit.shaft_length_m * 0.5
	return kit.setback(tunnel.turn_at(i))


static func _lay_run(root: Node3D, tunnel: StationProgram.Tunnel, kit: TunnelKit, r: int, ribs: Array[Transform3D]) -> void:
	var run: Vector2i = tunnel.runs()[r]
	var pts: PackedVector2Array = tunnel.points()
	var a: Vector2 = pts[run.x]
	var dir: Vector2 = _dir(a, pts[run.y])
	var length: float = a.distance_to(pts[run.y])
	var d0: float = _trim(tunnel, kit, run.x)
	var d1: float = length - _trim(tunnel, kit, run.y)
	var knots: PackedVector2Array = tunnel.run_floor(r, kit)
	# The stretches of constant slope, between the trims.
	var cuts: PackedFloat32Array = PackedFloat32Array([d0])
	for k: Vector2 in knots:
		if k.x > d0 + 1e-3 and k.x < d1 - 1e-3:
			cuts.append(k.x)
	cuts.append(maxf(d0, d1))
	for c: int in range(cuts.size() - 1):
		var s0: float = cuts[c]
		var s1: float = cuts[c + 1]
		var f0: float = StationPads.floor_at(knots, s0)
		var f1: float = StationPads.floor_at(knots, s1)
		var span: float = s1 - s0
		if span > 1e-3:
			var origin: Vector2 = a + dir * s0
			var xf: Transform3D = _frame(origin, f0, dir)
			# Stretched along the run and sheared so the far end sits at f1: local -Z reaches the far end's floor.
			xf.basis.z = -(Vector3(dir.x, 0.0, dir.y) * span + Vector3.UP * (f1 - f0))
			_add(root, "run", xf)
		# Ribs at both ends of the stretch and at most RIB_EVERY_M apart, steel frames between.
		var bays: int = maxi(1, ceili(span / RIB_EVERY_M - 1e-3)) if span > 1e-3 else 0
		for k: int in range(bays + 1):
			var s: float = s0 + span * k / maxf(bays, 1)
			var near_socket: bool = (r == 0 and s < COLLAR_DEPTH_M + RIB_DEPTH_M * 0.5) or \
				(r == tunnel.runs().size() - 1 and length - s < COLLAR_DEPTH_M + RIB_DEPTH_M * 0.5)
			if not near_socket:
				_add_rib(ribs, _frame(a + dir * s, StationPads.floor_at(knots, s), dir))
			if k < bays and span / bays >= FRAME_MIN_BAY_M:
				var m: float = s + span / bays * 0.5
				_add(root, "frame", _frame(a + dir * m, StationPads.floor_at(knots, m), dir))
		if bays == 0:
			_add_rib(ribs, _frame(a + dir * s0, f0, dir))


## Keeps one rib per joint: a joint two runs share is listed once.
static func _add_rib(ribs: Array[Transform3D], xf: Transform3D) -> void:
	for o: Transform3D in ribs:
		if o.origin.distance_to(xf.origin) < 0.05:
			return
	ribs.append(xf)


## A bend at waypoint [param i]: the kit's piece turns right, so a left turn is the piece laid the other way round.
static func _lay_bend(root: Node3D, tunnel: StationProgram.Tunnel, i: int, octants: int) -> void:
	var pts: PackedVector2Array = tunnel.points()
	var d_in: Vector2 = _dir(pts[i - 1], pts[i])
	var d_out: Vector2 = _dir(pts[i], pts[i + 1])
	var right: Vector2 = Vector2(-d_in.y, d_in.x)
	var floor_y: float = tunnel.floors_cm[i] / 100.0
	var piece: String = "bend_45" if octants == 1 else "bend_90"
	if right.dot(d_out) > 0.0:
		_add(root, piece, _frame(pts[i], floor_y, d_in))
	else:
		_add(root, piece, _frame(pts[i], floor_y, -d_out))


## A shaft at waypoints [param i] and i + 1: a well with the lower tunnel's doorway at one end and the upper's at the
## other, the ladder on the wall under the upper doorway.
static func _lay_shaft(root: Node3D, tunnel: StationProgram.Tunnel, kit: TunnelKit, i: int, ground: Callable) -> void:
	var pts: PackedVector2Array = tunnel.points()
	var travel: Vector2 = _dir(pts[i - 1], pts[i]) if i > 0 else _dir(pts[i + 1], pts[i + 2])
	var f_in: float = tunnel.floors_cm[i] / 100.0
	var f_out: float = tunnel.floors_cm[i + 1] / 100.0
	var rise: float = absi(tunnel.floors_cm[i + 1] - tunnel.floors_cm[i]) / 100.0
	# The shaft's frame: its lower doorway at local +Z, the upper at -Z.
	var toward_upper: Vector2 = travel if f_out >= f_in else -travel
	var frame: Transform3D = _frame(pts[i], minf(f_in, f_out), toward_upper)
	var shaft: Node3D = Node3D.new()
	shaft.name = "Shaft%d" % i
	shaft.transform = frame
	root.add_child(shaft)
	var half: float = kit.shaft_length_m * 0.5
	var turn: Basis = Basis(Vector3.UP, PI)
	_add(shaft, "shaft_slab", Transform3D(Basis(), Vector3.ZERO))
	_add(shaft, "shaft_slab", Transform3D(Basis(), Vector3(0.0, rise + SHAFT_DOOR_M + SLAB_M, 0.0)))
	_add(shaft, "shaft_door", Transform3D(Basis(), Vector3(0.0, 0.0, half)))
	_add(shaft, "shaft_door", Transform3D(turn, Vector3(0.0, rise, -half)))
	var wall_h: float = rise + SHAFT_DOOR_M + SLAB_M * 2.0
	var across: float = HALF_WIDTH_M * 2.0
	for side: float in [1.0, -1.0]:
		var b: Basis = Basis(Vector3.UP, side * PI * 0.5).scaled_local(Vector3(kit.shaft_length_m, wall_h, 1.0))
		_add(shaft, "shaft_panel", Transform3D(b, Vector3(side * HALF_WIDTH_M, -SLAB_M, 0.0)))
	_add(shaft, "shaft_panel", Transform3D(turn.scaled_local(Vector3(across, rise, 1.0)), Vector3(0.0, -SLAB_M, -half)))
	_add(shaft, "shaft_panel", Transform3D(Basis().scaled_local(Vector3(across, rise, 1.0)), Vector3(0.0, SHAFT_DOOR_M, half)))
	var ladder: Ladder = (load(LADDER) as PackedScene).instantiate() as Ladder
	ladder.name = "Ladder"
	ladder.rungs = Ladder.rungs_for_rise(rise)
	ladder.position = Vector3(0.0, 0.0, -half + SHAFT_WALL_M)
	ladder.step_off = Vector3(0.0, rise - ladder.height_m(), -STEP_THROUGH_M)
	shaft.add_child(ladder)
	if ground.is_valid():
		_lay_stilt(root, frame, ground)


## A stilt under the rib at [param xf] where the ground falls away below the slab.
static func _lay_stilt(root: Node3D, xf: Transform3D, ground: Callable) -> void:
	var g: float = float(ground.call(Vector2(xf.origin.x, xf.origin.z)))
	var underside: float = xf.origin.y - SLAB_M
	var gap: float = underside - g
	if gap < STILT_MIN_GAP_M + FOOT_PROUD_M:
		return
	var stilt: Node3D = _add(root, "stilt", Transform3D(xf.basis, Vector3(xf.origin.x, underside, xf.origin.z)))
	(stilt.get_node(^"Column") as Node3D).scale = Vector3(1.0, gap - FOOT_PROUD_M, 1.0)
	(stilt.get_node(^"Foot") as Node3D).position = Vector3(0.0, -gap, 0.0)


static func _add(parent: Node3D, piece: String, xf: Transform3D) -> Node3D:
	var n: Node3D = scene(piece).instantiate() as Node3D
	n.name = piece.to_pascal_case() + str(parent.get_child_count())
	n.transform = xf
	parent.add_child(n)
	return n
