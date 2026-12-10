class_name StationProgram
extends RefCounted
## What was chosen for one station: the record the host makes and sends to every peer, who build geometry from it
## (docs/station_generation.md, "The four definitions"). It holds choices and whole numbers only (ids, cells on the
## 0.5 m grid, centimetres, quarter turns), never computed geometry, so it is small and reads the same everywhere.
##
## Room sizes, live sockets and mission state join it with the arcs that make them (M32.6, M32.8, M32.9).

const VERSION: int = 1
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
	## Waypoints in 0.5 m cells, x and z interleaved.
	var path: PackedInt32Array = PackedInt32Array()

	func to_dict() -> Dictionary:
		return {"a_slot": a_slot, "a_socket": a_socket, "b_slot": b_slot, "b_socket": b_socket, "path": path}

	static func from_dict(d: Dictionary) -> Tunnel:
		var t: Tunnel = Tunnel.new()
		t.a_slot = d.get("a_slot", &"")
		t.a_socket = d.get("a_socket", &"")
		t.b_slot = d.get("b_slot", &"")
		t.b_socket = d.get("b_socket", &"")
		t.path = d.get("path", PackedInt32Array())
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
## the structure's fit table, a rotation out of range, a tunnel naming a missing slot or socket. Empty when fine.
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
	for t: Tunnel in tunnels:
		for end: Array in [[t.a_slot, t.a_socket], [t.b_slot, t.b_socket]]:
			var p: Placed = slots.get(end[0]) as Placed
			if p == null:
				out.append("tunnel names missing slot %s" % end[0])
				continue
			var def: StructureDef = library.structure(p.structure)
			if def == null:
				continue
			var found: bool = false
			for s: StructureSocket in def.sockets_of(&"tunnel"):
				found = found or s.id == end[1]
			if not found:
				out.append("tunnel names %s's missing tunnel socket %s" % [end[0], end[1]])
		if t.path.size() % 2 != 0:
			out.append("tunnel %s-%s has an odd path" % [t.a_slot, t.b_slot])
	return out
