class_name StationProgram
extends RefCounted
## What was chosen for one station: the record the host makes and sends to every peer, who build geometry from it
## (docs/station_generation.md, "The four definitions"). It holds choices and whole numbers only (ids, cells on the
## 0.5 m grid, centimetres, quarter turns), never computed geometry, so it is small and reads the same everywhere.
##
## Room sizes, live sockets and mission state join it with the arcs that make them (M32.6, M32.8, M32.9).

const VERSION: int = 2
const GRID_M: float = 0.5


## One placed structure.
class Placed:
	extends RefCounted
	## The recipe slot it fills, e.g. &"habitat_1".
	var slot: StringName = &""
	var structure: StringName = &""
	var layout: StringName = &""
	## Map position of the footprint's centre, in 0.5 m cells.
	var cell: Vector2i = Vector2i.ZERO
	## Floor height of its base (cm, world y).
	var base_cm: int = 0
	## Rotation in quarter turns about +Y, 0 to 3; 0 puts the front toward -Z.
	var turns: int = 0
	var mirror: bool = false
	## True: a level pad is stamped into the terrain under it and it stands on a slab. False: it stands on stilts.
	var pad: bool = false

	func to_dict() -> Dictionary:
		return {"slot": slot, "structure": structure, "layout": layout, "cell": cell, "base_cm": base_cm,
			"turns": turns, "mirror": mirror, "pad": pad}

	static func from_dict(d: Dictionary) -> Placed:
		var p: Placed = Placed.new()
		p.slot = d.get("slot", &"")
		p.structure = d.get("structure", &"")
		p.layout = d.get("layout", &"")
		p.cell = d.get("cell", Vector2i.ZERO)
		p.base_cm = d.get("base_cm", 0)
		p.turns = d.get("turns", 0)
		p.mirror = d.get("mirror", false)
		p.pad = d.get("pad", false)
		return p


## One routed tunnel, socket to socket.
class Tunnel:
	extends RefCounted
	var a_slot: StringName = &""
	var a_socket: StringName = &""
	var b_slot: StringName = &""
	var b_socket: StringName = &""
	## Waypoints in 0.5 m cells, x and z interleaved, from a's socket to b's: the ports' ends and every bend. Each
	## run between two is straight in one of eight directions. A shaft is a waypoint given twice.
	var path: PackedInt32Array = PackedInt32Array()
	## Floor height at each waypoint (cm, world y). Between two the floor is level through a port's run, within a
	## bend's setback and round a shaft, and ramps evenly over the rest: [method run_floor].
	var floors_cm: PackedInt32Array = PackedInt32Array()

	func to_dict() -> Dictionary:
		return {"a_slot": a_slot, "a_socket": a_socket, "b_slot": b_slot, "b_socket": b_socket, "path": path,
			"floors_cm": floors_cm}

	## The waypoints in world metres (x, z).
	func points() -> PackedVector2Array:
		var out: PackedVector2Array = PackedVector2Array()
		for i: int in range(0, path.size() - 1, 2):
			out.append(Vector2(path[i], path[i + 1]) * GRID_M)
		return out

	## Length to walk (m): the run along the ground plus the height of any shaft.
	func length_m() -> float:
		var pts: PackedVector2Array = points()
		var total: float = 0.0
		for i: int in range(1, pts.size()):
			if pts[i] == pts[i - 1] and i < floors_cm.size():
				total += absf(floors_cm[i] - floors_cm[i - 1]) / 100.0
			else:
				total += pts[i].distance_to(pts[i - 1])
		return total

	## Where its shafts stand (m, x and z).
	func shafts() -> PackedVector2Array:
		var pts: PackedVector2Array = points()
		var out: PackedVector2Array = PackedVector2Array()
		for i: int in range(1, pts.size()):
			if pts[i] == pts[i - 1]:
				out.append(pts[i])
		return out

	## The runs on plan, each as its first and last waypoint's index; a shaft's two waypoints make no run.
	func runs() -> Array[Vector2i]:
		var pts: PackedVector2Array = points()
		var out: Array[Vector2i] = []
		for i: int in range(1, pts.size()):
			if pts[i] != pts[i - 1]:
				out.append(Vector2i(i - 1, i))
		return out

	## True when waypoint [param i] is one of a shaft's two.
	func is_shaft(i: int) -> bool:
		var pts: PackedVector2Array = points()
		return (i > 0 and pts[i] == pts[i - 1]) or (i + 1 < pts.size() and pts[i] == pts[i + 1])

	## The octants (0 to 2) the path turns at waypoint [param i]; 0 at the ends and at a shaft.
	func turn_at(i: int) -> int:
		var pts: PackedVector2Array = points()
		var j: int = i - 1
		while j >= 0 and pts[j] == pts[i]:
			j -= 1
		var k: int = i + 1
		while k < pts.size() and pts[k] == pts[i]:
			k += 1
		if j < 0 or k >= pts.size():
			return 0
		return roundi(absf((pts[i] - pts[j]).angle_to(pts[k] - pts[i])) / (PI * 0.25))

	## The floor along run [param r] of [method runs]: knots of (metres from its first waypoint, floor y), as the
	## router lays it. The ports' runs are level; elsewhere the floor is level for the whole grid steps that reach into
	## a bend's setback or a shaft's half length ([TunnelKit]) and ramps evenly between.
	func run_floor(r: int, kit: TunnelKit) -> PackedVector2Array:
		var run: Vector2i = runs()[r]
		var pts: PackedVector2Array = points()
		var length: float = pts[run.x].distance_to(pts[run.y])
		var fa: float = floors_cm[run.x] / 100.0
		var fb: float = floors_cm[run.y] / 100.0
		var out: PackedVector2Array = PackedVector2Array([Vector2(0.0, fa)])
		var step: float = GRID_M * (1.0 if is_zero_approx((pts[run.y] - pts[run.x]).x * (pts[run.y] - pts[run.x]).y) else sqrt(2.0))
		var wa: float = _level_reach(run.x, step, kit)
		var wb: float = _level_reach(run.y, step, kit)
		if r == 0 or r == runs().size() - 1 or wa + wb >= length - 1e-3:
			out.append(Vector2(length, fb))
			return out
		if wa > 0.0:
			out.append(Vector2(wa, fa))
		if wb > 0.0:
			out.append(Vector2(length - wb, fb))
		out.append(Vector2(length, fb))
		return out

	## How far the floor stays level from waypoint [param i] along a run of [param step] grid steps.
	func _level_reach(i: int, step: float, kit: TunnelKit) -> float:
		var half: float = kit.shaft_length_m * 0.5 if is_shaft(i) else kit.setback(turn_at(i))
		return ceilf((half - 1e-3) / step) * step if half > 0.0 else 0.0

	static func from_dict(d: Dictionary) -> Tunnel:
		var t: Tunnel = Tunnel.new()
		t.a_slot = d.get("a_slot", &"")
		t.a_socket = d.get("a_socket", &"")
		t.b_slot = d.get("b_slot", &"")
		t.b_socket = d.get("b_socket", &"")
		t.path = d.get("path", PackedInt32Array())
		t.floors_cm = d.get("floors_cm", PackedInt32Array())
		return t


var station_id: StringName = &""
var seed_value: int = 0
## The fallback ladder's rung that produced it: 0 when the first attempt held.
var rung: int = 0
var structures: Array[Placed] = []
var tunnels: Array[Tunnel] = []


## The placed structure filling [param slot_id], or null.
func placed(slot_id: StringName) -> Placed:
	for p: Placed in structures:
		if p.slot == slot_id:
			return p
	return null


func to_dict() -> Dictionary:
	var s: Array = []
	for p: Placed in structures:
		s.append(p.to_dict())
	var t: Array = []
	for tunnel: Tunnel in tunnels:
		t.append(tunnel.to_dict())
	return {"version": VERSION, "station_id": station_id, "seed": seed_value, "rung": rung, "structures": s, "tunnels": t}


## The program from [param d], or null when it is not a program of this [constant VERSION].
static func from_dict(d: Dictionary) -> StationProgram:
	if d.get("version", -1) != VERSION:
		return null
	var p: StationProgram = StationProgram.new()
	p.station_id = d.get("station_id", &"")
	p.seed_value = d.get("seed", 0)
	p.rung = d.get("rung", 0)
	for e: Variant in d.get("structures", []):
		if e is Dictionary:
			p.structures.append(Placed.from_dict(e as Dictionary))
	for e: Variant in d.get("tunnels", []):
		if e is Dictionary:
			p.tunnels.append(Tunnel.from_dict(e as Dictionary))
	return p


## Bytes to send to peers.
func to_bytes() -> PackedByteArray:
	return var_to_bytes(to_dict())


## The program from [param bytes], or null when they are not a program.
static func from_bytes(bytes: PackedByteArray) -> StationProgram:
	if bytes.size() < 4:
		return null
	var v: Variant = bytes_to_var(bytes)
	if v is Dictionary:
		return from_dict(v as Dictionary)
	return null


## Problems with the program against [param library]: unknown or repeated slots, unknown structures, a layout not in
## the structure's fit table, a rotation out of range, a tunnel naming a missing slot or socket, a tunnel whose path
## does not start and end on its sockets, runs off the eight directions or turns more than 90 degrees, or a socket
## joined twice. Empty when fine.
func problems(library: StructureLibrary) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var slots: Dictionary = {}
	for p: Placed in structures:
		if p.slot == &"" or slots.has(p.slot):
			out.append("slot missing or repeated: %s" % p.slot)
		slots[p.slot] = p
		var def: StructureDef = library.structure(p.structure)
		if def == null:
			out.append("%s: unknown structure %s" % [p.slot, p.structure])
		elif p.layout != &"" and not def.layouts.has(p.layout):
			out.append("%s: layout %s is not in %s's fit table" % [p.slot, p.layout, p.structure])
		if p.turns < 0 or p.turns > 3:
			out.append("%s: turns must be 0 to 3" % p.slot)
	var joined: Dictionary = {}
	for t: Tunnel in tunnels:
		var name: String = "tunnel %s-%s" % [t.a_slot, t.b_slot]
		var ends: Array[Vector2i] = []
		for end: Array in [[t.a_slot, t.a_socket], [t.b_slot, t.b_socket]]:
			var p: Placed = slots.get(end[0]) as Placed
			if p == null:
				out.append("tunnel names missing slot %s" % end[0])
				continue
			var def: StructureDef = library.structure(p.structure)
			if def == null:
				continue
			var found: StructureSocket = null
			for s: StructureSocket in def.sockets_of(&"tunnel"):
				if s.id == end[1]:
					found = s
			if found == null:
				out.append("tunnel names %s's missing tunnel socket %s" % [end[0], end[1]])
				continue
			var key: String = "%s/%s" % end
			if joined.has(key):
				out.append("%s joins %s, already joined" % [name, key])
			joined[key] = true
			var at: Vector2 = StationSiter.socket_world(def, Vector2(p.cell) * GRID_M, p.turns, found)
			ends.append(Vector2i((at / GRID_M).round()))
		if t.path.size() % 2 != 0:
			out.append("%s has an odd path" % name)
			continue
		if t.path.size() < 4 or t.floors_cm.size() * 2 != t.path.size():
			out.append("%s needs two waypoints or more and a floor for each" % name)
			continue
		var cells: Array[Vector2i] = []
		for i: int in range(0, t.path.size(), 2):
			cells.append(Vector2i(t.path[i], t.path[i + 1]))
		if ends.size() == 2 and (cells[0] != ends[0] or cells[cells.size() - 1] != ends[1]):
			out.append("%s does not start and end on its sockets" % name)
		var last: Vector2i = Vector2i.ZERO
		for i: int in range(1, cells.size()):
			var d: Vector2i = cells[i] - cells[i - 1]
			if d == Vector2i.ZERO:
				continue
			if d.x != 0 and d.y != 0 and absi(d.x) != absi(d.y):
				out.append("%s runs off the eight directions" % name)
			var step: Vector2i = d.sign()
			if last != Vector2i.ZERO and absf(Vector2(last).angle_to(Vector2(step))) > PI * 0.5 + 0.01:
				out.append("%s turns more than 90 degrees" % name)
			last = step
	return out
