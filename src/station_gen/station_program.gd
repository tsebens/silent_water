class_name StationProgram
extends RefCounted
## What was chosen for one station: the record the host makes and sends to every peer, who build geometry from it
## (docs/station_generation.md, "The four definitions"). It holds choices and whole numbers only (ids, cells on the
## 0.5 m grid, centimetres, quarter turns), never computed geometry, so it is small and reads the same everywhere.
##
## Room sizes, live sockets and mission state join it with the arcs that make them (M32.6, M32.8, M32.9).

const VERSION: int = 3
## How far (m) a tunnel's ends may stand from its sockets, and its profile's from its path's ends: centimetre rounding.
const END_SLACK_M: float = 0.05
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


## One routed tunnel, socket to socket (M32.18): a plan polyline whose corners are rounded at [member radius_cm], and
## a floor profile along it. Whole centimetres, so it reads the same on every peer; [method path] gives the geometry.
class Tunnel:
	extends RefCounted
	var a_slot: StringName = &""
	var a_socket: StringName = &""
	var b_slot: StringName = &""
	var b_socket: StringName = &""
	## The plan's vertices (cm, world x and z interleaved), from a's socket to b's. Every corner is rounded by an arc of
	## [member radius_cm] tangent to both legs.
	var path_cm: PackedInt32Array = PackedInt32Array()
	## The curves' radius (cm, of the centre line).
	var radius_cm: int = 0
	## The floor's knots (cm: distance along the centre line from a's socket, floor height, interleaved), straight
	## between knots. A shaft is two knots at one distance.
	var profile_cm: PackedInt32Array = PackedInt32Array()

	func to_dict() -> Dictionary:
		return {"a_slot": a_slot, "a_socket": a_socket, "b_slot": b_slot, "b_socket": b_socket, "path_cm": path_cm,
			"radius_cm": radius_cm, "profile_cm": profile_cm}

	## The plan's vertices in world metres (x, z).
	func points() -> PackedVector2Array:
		var out: PackedVector2Array = PackedVector2Array()
		for i: int in range(0, path_cm.size() - 1, 2):
			out.append(Vector2(path_cm[i], path_cm[i + 1]) * 0.01)
		return out

	## The floor's knots in metres (distance, height).
	func knots() -> PackedVector2Array:
		var out: PackedVector2Array = PackedVector2Array()
		for i: int in range(0, profile_cm.size() - 1, 2):
			out.append(Vector2(profile_cm[i], profile_cm[i + 1]) * 0.01)
		return out

	## The centre line and floor as geometry.
	func path() -> TunnelPath:
		return TunnelPath.make(points(), radius_cm * 0.01, knots())

	## Length to walk (m): the centre line plus the height of any shaft.
	func length_m() -> float:
		var p: TunnelPath = path()
		return p.length() + p.shaft_height()

	## Where its shafts stand (m, x and z).
	func shafts() -> PackedVector2Array:
		var p: TunnelPath = path()
		var out: PackedVector2Array = PackedVector2Array()
		for sh: Array in p.shafts():
			out.append(p.pose(float(sh[0]))[0] as Vector2)
		return out

	## Sets the plan and floor from metres.
	func set_geometry(vertices: PackedVector2Array, radius_m: float, profile: PackedVector2Array) -> void:
		path_cm = PackedInt32Array()
		for v: Vector2 in vertices:
			path_cm.append(roundi(v.x * 100.0))
			path_cm.append(roundi(v.y * 100.0))
		radius_cm = roundi(radius_m * 100.0)
		profile_cm = PackedInt32Array()
		for k: Vector2 in profile:
			profile_cm.append(roundi(k.x * 100.0))
			profile_cm.append(roundi(k.y * 100.0))

	static func from_dict(d: Dictionary) -> Tunnel:
		var t: Tunnel = Tunnel.new()
		t.a_slot = d.get("a_slot", &"")
		t.a_socket = d.get("a_socket", &"")
		t.b_slot = d.get("b_slot", &"")
		t.b_socket = d.get("b_socket", &"")
		t.path_cm = d.get("path_cm", PackedInt32Array())
		t.radius_cm = d.get("radius_cm", 0)
		t.profile_cm = d.get("profile_cm", PackedInt32Array())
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
## does not start and end on its sockets or cannot be rounded at its radius, a profile that does not run forward over
## the whole path, or a socket joined twice. Empty when fine.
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
		var ends: Array[Vector2] = []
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
			ends.append(StationSiter.socket_world(def, Vector2(p.cell) * GRID_M, p.turns, found))
		if t.path_cm.size() % 2 != 0 or t.profile_cm.size() % 2 != 0:
			out.append("%s has an odd path or profile" % name)
			continue
		if t.path_cm.size() < 4 or t.profile_cm.size() < 4 or t.radius_cm <= 0:
			out.append("%s needs two points or more, two knots or more and a radius" % name)
			continue
		var pts: PackedVector2Array = t.points()
		if ends.size() == 2 and (pts[0].distance_to(ends[0]) > END_SLACK_M or pts[pts.size() - 1].distance_to(ends[1]) > END_SLACK_M):
			out.append("%s does not start and end on its sockets" % name)
		var path: TunnelPath = t.path()
		if path.problem != "":
			out.append("%s: %s" % [name, path.problem])
		var ks: PackedVector2Array = t.knots()
		for k: int in range(1, ks.size()):
			if ks[k].x < ks[k - 1].x:
				out.append("%s: its profile runs backward" % name)
				break
		if absf(ks[0].x) > END_SLACK_M or absf(ks[ks.size() - 1].x - path.length()) > END_SLACK_M:
			out.append("%s: its profile does not span the path" % name)
	return out
