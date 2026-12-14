class_name TerrainOutputCodec
extends RefCounted
## Turns a whole [TerrainOutput] into a [PackedByteArray] and back. Plain data: no scene, no disk access.
##
## Layout: magic (4 bytes), format version (u32), payload length (u32), SHA-256 of the payload (32 bytes), then the
## payload, a Variant-encoded Dictionary of plain values (no objects). [method decode] returns null for a truncated,
## corrupt or wrong-version buffer; it never returns a partial output. Timings are stored but are not part of equality.

## Bump when the byte layout changes.
const FORMAT_VERSION: int = 5
const MAGIC: PackedByteArray = [0x53, 0x57, 0x54, 0x4f]  # "SWTO"
const HEADER_SIZE: int = 44

## Every var of [TerrainOutput], each written by [method encode]. A test checks this against the script's properties.
const FIELDS: PackedStringArray = [
	"ok", "stopped_at", "seed_value", "reasons", "height", "sediment", "accumulation", "features", "vents",
	"landform_classes", "biome_map", "start", "apex_seed", "territory", "territory_cells", "placements",
	"pad_levels", "network", "formations", "uncut_cells", "uncut_heights", "early_verdict", "late_verdict", "log", "timings_ms",
]


static func encode(out: TerrainOutput) -> PackedByteArray:
	var d: Dictionary = {
		"ok": out.ok,
		"stopped_at": out.stopped_at,
		"seed_value": out.seed_value,
		"reasons": out.reasons,
		"height": _grid_to(out.height),
		"sediment": _grid_to(out.sediment),
		"accumulation": _grid_to(out.accumulation),
		"features": _features_to(out.features),
		"vents": PackedVector3Array(out.vents),
		"landform_classes": out.landform_classes,
		"biome_map": _biomes_to(out.biome_map),
		"start": out.start,
		"apex_seed": out.apex_seed,
		"territory": out.territory,
		"territory_cells": out.territory_cells,
		"placements": _placements_to(out.placements),
		"pad_levels": out.pad_levels,
		"network": _network_to(out.network),
		"formations": _formations_to(out.formations),
		"uncut_cells": out.uncut_cells,
		"uncut_heights": out.uncut_heights,
		"early_verdict": _early_to(out.early_verdict),
		"late_verdict": _late_to(out.late_verdict),
		"log": out.log,
		"timings_ms": out.timings_ms,
	}
	var payload: PackedByteArray = var_to_bytes(d)
	var buf: StreamPeerBuffer = StreamPeerBuffer.new()
	buf.put_data(MAGIC)
	buf.put_u32(FORMAT_VERSION)
	buf.put_u32(payload.size())
	buf.put_data(_hash(payload))
	buf.put_data(payload)
	return buf.data_array


## The output, or null when the buffer is truncated, corrupt or of another version.
static func decode(bytes: PackedByteArray) -> TerrainOutput:
	if bytes.size() < HEADER_SIZE or bytes.slice(0, 4) != MAGIC:
		return null
	var buf: StreamPeerBuffer = StreamPeerBuffer.new()
	buf.data_array = bytes
	buf.seek(4)
	if buf.get_u32() != FORMAT_VERSION:
		return null
	var length: int = buf.get_u32()
	if length != bytes.size() - HEADER_SIZE:
		return null
	var payload: PackedByteArray = bytes.slice(HEADER_SIZE)
	if bytes.slice(12, HEADER_SIZE) != _hash(payload):
		return null
	var v: Variant = bytes_to_var(payload)
	if typeof(v) != TYPE_DICTIONARY:
		return null
	return _from_dict(v)


static func _hash(payload: PackedByteArray) -> PackedByteArray:
	var ctx: HashingContext = HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(payload)
	return ctx.finish()


## True when [param d] has [param key] holding a value of [param type].
static func _has(d: Dictionary, key: String, type: int) -> bool:
	return d.has(key) and typeof(d[key]) == type


static func _from_dict(d: Dictionary) -> TerrainOutput:
	var types: Dictionary = {
		"ok": TYPE_BOOL, "stopped_at": TYPE_STRING_NAME, "seed_value": TYPE_INT, "reasons": TYPE_PACKED_STRING_ARRAY,
		"height": TYPE_NIL, "sediment": TYPE_NIL, "accumulation": TYPE_NIL, "features": TYPE_DICTIONARY,
		"vents": TYPE_PACKED_VECTOR3_ARRAY, "landform_classes": TYPE_PACKED_BYTE_ARRAY, "biome_map": TYPE_NIL,
		"start": TYPE_VECTOR3, "apex_seed": TYPE_VECTOR3, "territory": TYPE_PACKED_BYTE_ARRAY,
		"territory_cells": TYPE_INT, "placements": TYPE_DICTIONARY, "pad_levels": TYPE_DICTIONARY,
		"network": TYPE_NIL, "formations": TYPE_ARRAY, "uncut_cells": TYPE_PACKED_INT32_ARRAY,
		"uncut_heights": TYPE_PACKED_FLOAT32_ARRAY, "early_verdict": TYPE_NIL, "late_verdict": TYPE_NIL, "log": TYPE_PACKED_STRING_ARRAY,
		"timings_ms": TYPE_DICTIONARY,
	}
	for key: String in FIELDS:
		if not d.has(key):
			return null
		var want: int = types[key]
		var got: int = typeof(d[key])
		if want != TYPE_NIL and got != want:
			return null
		# Nullable entries are a Dictionary or null.
		if want == TYPE_NIL and got != TYPE_NIL and got != TYPE_DICTIONARY:
			return null
	var o: TerrainOutput = TerrainOutput.new()
	o.ok = d["ok"]
	o.stopped_at = d["stopped_at"]
	o.seed_value = d["seed_value"]
	o.reasons = d["reasons"]
	var failed: Array[bool] = [false]
	o.height = _grid_from(d["height"], failed)
	o.sediment = _grid_from(d["sediment"], failed)
	o.accumulation = _grid_from(d["accumulation"], failed)
	var feats: Dictionary = d["features"]
	for k: Variant in feats:
		if typeof(k) != TYPE_STRING_NAME:
			return null
		o.features[k] = _grid_from(feats[k], failed)
		if o.features[k] == null:
			return null
	for p: Vector3 in (d["vents"] as PackedVector3Array):
		o.vents.append(p)
	o.landform_classes = d["landform_classes"]
	o.biome_map = _biomes_from(d["biome_map"], failed)
	o.start = d["start"]
	o.apex_seed = d["apex_seed"]
	o.territory = d["territory"]
	o.territory_cells = d["territory_cells"]
	var pl: Dictionary = d["placements"]
	for k: Variant in pl:
		var placed: TerrainPlacement.Placed = _placed_from(pl[k], failed)
		if typeof(k) != TYPE_STRING_NAME or placed == null:
			return null
		o.placements[k] = placed
	o.pad_levels = d["pad_levels"]
	o.network = _network_from(d["network"], failed)
	for row: Variant in d["formations"] as Array:
		var fm: RockFormations.Formation = _formation_from(row)
		if fm == null:
			return null
		o.formations.append(fm)
	o.uncut_cells = d["uncut_cells"]
	o.uncut_heights = d["uncut_heights"]
	if o.uncut_cells.size() != o.uncut_heights.size():
		return null
	for k: int in o.uncut_cells:
		if o.height == null or k < 0 or k >= o.height.data.size():
			return null
	o.early_verdict = _early_from(d["early_verdict"], failed)
	o.late_verdict = _late_from(d["late_verdict"], failed)
	o.log = d["log"]
	o.timings_ms = d["timings_ms"]
	if failed[0]:
		return null
	# Nullable entries present in the payload must have decoded.
	for key: String in ["height", "sediment", "accumulation", "biome_map", "network", "early_verdict", "late_verdict"]:
		if d[key] != null and o.get(key) == null:
			return null
	return o


# --- grids ---

static func _grid_to(g: TerrainGrid) -> Variant:
	if g == null:
		return null
	return {"nx": g.nx, "nz": g.nz, "cell_m": g.cell_m, "data": g.data}


static func _grid_from(v: Variant, failed: Array[bool]) -> TerrainGrid:
	if v == null:
		return null
	if typeof(v) != TYPE_DICTIONARY:
		failed[0] = true
		return null
	var d: Dictionary = v
	if not (_has(d, "nx", TYPE_INT) and _has(d, "nz", TYPE_INT) and _has(d, "cell_m", TYPE_FLOAT)
			and _has(d, "data", TYPE_PACKED_FLOAT32_ARRAY)):
		failed[0] = true
		return null
	var g: TerrainGrid = TerrainGrid.new()
	g.nx = d["nx"]
	g.nz = d["nz"]
	g.cell_m = d["cell_m"]
	g.data = d["data"]
	if g.nx < 0 or g.nz < 0 or g.data.size() != g.nx * g.nz:
		failed[0] = true
		return null
	return g


static func _features_to(f: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k: Variant in f:
		out[k] = _grid_to(f[k])
	return out


# --- biomes ---

static func _biomes_to(b: BiomeMap.Result) -> Variant:
	if b == null:
		return null
	var ids: PackedStringArray = PackedStringArray()
	for id: StringName in b.ids:
		ids.append(String(id))
	return {"ids": ids, "weights": b.weights, "nx": b.nx, "nz": b.nz, "log": b.log, "elapsed_ms": b.elapsed_ms}


static func _biomes_from(v: Variant, failed: Array[bool]) -> BiomeMap.Result:
	if v == null:
		return null
	if typeof(v) != TYPE_DICTIONARY:
		failed[0] = true
		return null
	var d: Dictionary = v
	if not (_has(d, "ids", TYPE_PACKED_STRING_ARRAY) and _has(d, "weights", TYPE_PACKED_FLOAT32_ARRAY)
			and _has(d, "nx", TYPE_INT) and _has(d, "nz", TYPE_INT) and _has(d, "log", TYPE_PACKED_STRING_ARRAY)
			and _has(d, "elapsed_ms", TYPE_INT)):
		failed[0] = true
		return null
	var b: BiomeMap.Result = BiomeMap.Result.new()
	for s: String in (d["ids"] as PackedStringArray):
		b.ids.append(StringName(s))
	b.weights = d["weights"]
	b.nx = d["nx"]
	b.nz = d["nz"]
	b.log = d["log"]
	b.elapsed_ms = d["elapsed_ms"]
	if b.nx < 0 or b.nz < 0 or b.weights.size() != b.nx * b.nz * b.ids.size():
		failed[0] = true
		return null
	return b


# --- placements ---

static func _placements_to(p: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k: Variant in p:
		var pl: TerrainPlacement.Placed = p[k]
		out[k] = {"id": pl.id, "x": pl.x, "z": pl.z, "y": pl.y, "footprint_m": pl.footprint_m, "cell": pl.cell}
	return out


static func _placed_from(v: Variant, failed: Array[bool]) -> TerrainPlacement.Placed:
	if typeof(v) != TYPE_DICTIONARY:
		failed[0] = true
		return null
	var d: Dictionary = v
	if not (_has(d, "id", TYPE_STRING_NAME) and _has(d, "x", TYPE_FLOAT) and _has(d, "z", TYPE_FLOAT)
			and _has(d, "y", TYPE_FLOAT) and _has(d, "footprint_m", TYPE_FLOAT) and _has(d, "cell", TYPE_VECTOR2I)):
		failed[0] = true
		return null
	var p: TerrainPlacement.Placed = TerrainPlacement.Placed.new()
	p.id = d["id"]
	p.x = d["x"]
	p.z = d["z"]
	p.y = d["y"]
	p.footprint_m = d["footprint_m"]
	p.cell = d["cell"]
	return p


# --- formations ---

static func _formations_to(list: Array[RockFormations.Formation]) -> Array:
	var out: Array = []
	for fm: RockFormations.Formation in list:
		out.append({"index": fm.index, "seed": fm.seed_value, "kind": fm.kind, "closed": fm.closed, "step_m": fm.step_m,
				"line": fm.line, "tangent": fm.tangent, "normal": fm.normal, "top": fm.top, "foot": fm.foot,
				"foot_v": fm.foot_v, "cut": _cut_to(fm.cut)})
	return out


## The cut profile (M36.3), or null.
static func _cut_to(c: RockCut.Profile) -> Variant:
	if c == null:
		return null
	return {"closed": c.closed, "step_m": c.step_m, "line": c.line, "tangent": c.tangent, "normal": c.normal,
			"base": c.base, "wall": c.wall, "foot": c.foot, "yq": c.yq, "top": c.top, "foot_v": c.foot_v, "w": c.w,
			"foot_min": c.foot_min, "tanb": c.tanb, "cap": _cap_to(c.cap)}


## A rim cap (M36.7), or null. The silt grid is not stored: it is made again from the slabs.
static func _cap_to(cap: RockRim.Cap) -> Variant:
	if cap == null:
		return null
	var slabs: Array = []
	for sl: RockRim.Slab in cap.slabs:
		slabs.append([sl.uw, sl.top, sl.shows, sl.u, sl.bev, sl.id])
	return {"seed": cap.seed_value, "rim_w": cap.rim_w, "front": cap.front, "bank": cap.bank, "w_clear": cap.w_clear,
			"dip": cap.dip, "back": cap.back, "slabs": slabs}


## A rim cap back, null for none, or false when it is malformed. `p` is its profile (for the silt grid).
static func _cap_from(v: Variant, p: RockCut.Profile) -> Variant:
	if v == null:
		return null
	if typeof(v) != TYPE_DICTIONARY:
		return false
	var d: Dictionary = v
	if not (_has(d, "seed", TYPE_INT) and _has(d, "rim_w", TYPE_FLOAT) and _has(d, "w_clear", TYPE_FLOAT)
			and _has(d, "back", TYPE_FLOAT) and _has(d, "dip", TYPE_VECTOR2) and _has(d, "slabs", TYPE_ARRAY)
			and _has(d, "front", TYPE_PACKED_FLOAT32_ARRAY) and _has(d, "bank", TYPE_PACKED_FLOAT32_ARRAY)):
		return false
	var cap: RockRim.Cap = RockRim.Cap.new()
	cap.seed_value = d["seed"]
	cap.rim_w = d["rim_w"]
	cap.w_clear = d["w_clear"]
	cap.back = d["back"]
	cap.dip = d["dip"]
	cap.front = d["front"]
	cap.bank = d["bank"]
	if cap.front.size() != p.size() or cap.bank.size() != p.size():
		return false
	for r: Variant in d["slabs"] as Array:
		if typeof(r) != TYPE_ARRAY or (r as Array).size() != 6:
			return false
		var a: Array = r
		if typeof(a[0]) != TYPE_PACKED_VECTOR2_ARRAY or typeof(a[1]) != TYPE_FLOAT or typeof(a[2]) != TYPE_BOOL \
				or typeof(a[3]) != TYPE_FLOAT or typeof(a[4]) != TYPE_FLOAT or typeof(a[5]) != TYPE_INT:
			return false
		var sl: RockRim.Slab = RockRim.Slab.new()
		sl.uw = a[0]
		sl.top = a[1]
		sl.shows = a[2]
		sl.u = a[3]
		sl.bev = a[4]
		sl.id = a[5]
		if sl.uw.size() < 3:
			return false
		cap.slabs.append(sl)
	cap.build_grid(p)
	return cap


## A cut profile back, null for none, or false when it is malformed.
static func _cut_from(v: Variant) -> Variant:
	if v == null:
		return null
	if typeof(v) != TYPE_DICTIONARY:
		return false
	var d: Dictionary = v
	if not (_has(d, "closed", TYPE_BOOL) and _has(d, "step_m", TYPE_FLOAT) and _has(d, "foot_min", TYPE_FLOAT)
			and _has(d, "tanb", TYPE_FLOAT)):
		return false
	for key: String in ["line", "tangent", "normal"]:
		if not _has(d, key, TYPE_PACKED_VECTOR2_ARRAY):
			return false
	for key: String in ["base", "wall", "foot", "yq", "top", "foot_v", "w"]:
		if not _has(d, key, TYPE_PACKED_FLOAT32_ARRAY):
			return false
	var c: RockCut.Profile = RockCut.Profile.new()
	c.closed = d["closed"]
	c.step_m = d["step_m"]
	c.line = d["line"]
	c.tangent = d["tangent"]
	c.normal = d["normal"]
	c.base = d["base"]
	c.wall = d["wall"]
	c.foot = d["foot"]
	c.yq = d["yq"]
	c.top = d["top"]
	c.foot_v = d["foot_v"]
	c.w = d["w"]
	c.foot_min = d["foot_min"]
	c.tanb = d["tanb"]
	var n: int = c.line.size()
	for a: Variant in [c.tangent, c.normal, c.base, c.wall, c.foot, c.yq, c.top, c.foot_v, c.w]:
		if (a as Variant).size() != n:
			return false
	var cap: Variant = _cap_from(d.get("cap"), c)
	if typeof(cap) == TYPE_BOOL:
		return false
	c.cap = cap as RockRim.Cap
	return c


static func _formation_from(v: Variant) -> RockFormations.Formation:
	if typeof(v) != TYPE_DICTIONARY:
		return null
	var d: Dictionary = v
	if not (_has(d, "index", TYPE_INT) and _has(d, "seed", TYPE_INT) and _has(d, "kind", TYPE_STRING_NAME)
			and _has(d, "closed", TYPE_BOOL) and _has(d, "step_m", TYPE_FLOAT)):
		return null
	for key: String in ["line", "tangent", "normal"]:
		if not _has(d, key, TYPE_PACKED_VECTOR2_ARRAY):
			return null
	for key: String in ["top", "foot", "foot_v"]:
		if not _has(d, key, TYPE_PACKED_FLOAT32_ARRAY):
			return null
	var fm: RockFormations.Formation = RockFormations.Formation.new()
	fm.index = d["index"]
	fm.seed_value = d["seed"]
	fm.kind = d["kind"]
	fm.closed = d["closed"]
	fm.step_m = d["step_m"]
	fm.line = d["line"]
	fm.tangent = d["tangent"]
	fm.normal = d["normal"]
	fm.top = d["top"]
	fm.foot = d["foot"]
	fm.foot_v = d["foot_v"]
	var n: int = fm.line.size()
	if fm.tangent.size() != n or fm.normal.size() != n or fm.top.size() != n or fm.foot.size() != n or fm.foot_v.size() != n:
		return null
	var cut: Variant = _cut_from(d.get("cut"))
	if typeof(cut) == TYPE_BOOL:
		return null
	fm.cut = cut as RockCut.Profile
	return fm


# --- network ---

static func _network_to(n: NetworkRecord) -> Variant:
	if n == null:
		return null
	var js: Array = []
	for j: NetworkJunction in n.junctions:
		js.append([j.id, int(j.size), j.position, j.facing, j.line_ids, j.breaker_states, j.gland_ids])
	var ls: Array = []
	for l: NetworkLine in n.lines:
		ls.append([l.id, l.from_junction, l.to_junction, l.gauge, l.polyline, l.live, l.break_at_m, l.markers])
	var ss: Array = []
	for s: NetworkSource in n.sources:
		ss.append([s.id, s.kind, s.position, s.junction_id, s.strength])
	var bs: Array = []
	for b: NetworkBinding in n.bindings:
		bs.append([b.work_id, int(b.kind), b.line_id, b.junction_id])
	return {"junctions": js, "lines": ls, "sources": ss, "bindings": bs, "site_junctions": n.site_junctions}


## True when [param row] is an Array with exactly [param types] as the types of its entries.
static func _row_ok(row: Variant, types: Array[int]) -> bool:
	if typeof(row) != TYPE_ARRAY or (row as Array).size() != types.size():
		return false
	for i: int in range(types.size()):
		if typeof(row[i]) != types[i]:
			return false
	return true


static func _network_from(v: Variant, failed: Array[bool]) -> NetworkRecord:
	if v == null:
		return null
	if typeof(v) != TYPE_DICTIONARY:
		failed[0] = true
		return null
	var d: Dictionary = v
	if not (_has(d, "junctions", TYPE_ARRAY) and _has(d, "lines", TYPE_ARRAY) and _has(d, "sources", TYPE_ARRAY)
			and _has(d, "bindings", TYPE_ARRAY) and _has(d, "site_junctions", TYPE_DICTIONARY)):
		failed[0] = true
		return null
	var n: NetworkRecord = NetworkRecord.new()
	for r: Variant in d["junctions"]:
		if not _row_ok(r, [TYPE_INT, TYPE_INT, TYPE_VECTOR3, TYPE_FLOAT, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT32_ARRAY,
				TYPE_PACKED_INT32_ARRAY]):
			failed[0] = true
			return null
		var j: NetworkJunction = NetworkJunction.new()
		j.id = r[0]
		j.size = r[1]
		j.position = r[2]
		j.facing = r[3]
		j.line_ids = r[4]
		j.breaker_states = r[5]
		j.gland_ids = r[6]
		n.junctions.append(j)
	for r: Variant in d["lines"]:
		if not _row_ok(r, [TYPE_INT, TYPE_INT, TYPE_INT, TYPE_INT, TYPE_PACKED_VECTOR3_ARRAY, TYPE_BOOL, TYPE_FLOAT,
				TYPE_PACKED_VECTOR3_ARRAY]):
			failed[0] = true
			return null
		var l: NetworkLine = NetworkLine.new()
		l.id = r[0]
		l.from_junction = r[1]
		l.to_junction = r[2]
		l.gauge = r[3]
		l.polyline = r[4]
		l.live = r[5]
		l.break_at_m = r[6]
		l.markers = r[7]
		n.lines.append(l)
	for r: Variant in d["sources"]:
		if not _row_ok(r, [TYPE_INT, TYPE_STRING_NAME, TYPE_VECTOR3, TYPE_INT, TYPE_FLOAT]):
			failed[0] = true
			return null
		var s: NetworkSource = NetworkSource.new()
		s.id = r[0]
		s.kind = r[1]
		s.position = r[2]
		s.junction_id = r[3]
		s.strength = r[4]
		n.sources.append(s)
	for r: Variant in d["bindings"]:
		if not _row_ok(r, [TYPE_STRING_NAME, TYPE_INT, TYPE_INT, TYPE_INT]):
			failed[0] = true
			return null
		var b: NetworkBinding = NetworkBinding.new()
		b.work_id = r[0]
		b.kind = r[1]
		b.line_id = r[2]
		b.junction_id = r[3]
		n.bindings.append(b)
	n.site_junctions = d["site_junctions"]
	return n


# --- verdicts ---

static func _early_to(v: TerrainEarlyGate.Verdict) -> Variant:
	if v == null:
		return null
	return {"ok": v.ok, "reasons": v.reasons, "counts": v.counts, "log": v.log, "elapsed_ms": v.elapsed_ms}


static func _early_from(v: Variant, failed: Array[bool]) -> TerrainEarlyGate.Verdict:
	if v == null:
		return null
	if typeof(v) != TYPE_DICTIONARY:
		failed[0] = true
		return null
	var d: Dictionary = v
	if not (_has(d, "ok", TYPE_BOOL) and _has(d, "reasons", TYPE_PACKED_STRING_ARRAY)
			and _has(d, "counts", TYPE_DICTIONARY) and _has(d, "log", TYPE_PACKED_STRING_ARRAY)
			and _has(d, "elapsed_ms", TYPE_INT)):
		failed[0] = true
		return null
	var o: TerrainEarlyGate.Verdict = TerrainEarlyGate.Verdict.new()
	o.ok = d["ok"]
	o.reasons = d["reasons"]
	o.counts = d["counts"]
	o.log = d["log"]
	o.elapsed_ms = d["elapsed_ms"]
	return o


const _LATE_FLOATS: PackedStringArray = [
	"share", "spread_x", "spread_z", "min_pair", "max_nearest", "volume_share", "area_share", "flood_level",
]


static func _late_to(v: TerrainLateGate.Verdict) -> Variant:
	if v == null:
		return null
	var d: Dictionary = {"ok": v.ok, "reasons": v.reasons, "inside_count": v.inside_count,
			"start_inside": v.start_inside, "log": v.log}
	for f: String in _LATE_FLOATS:
		d[f] = v.get(f)
	return d


static func _late_from(v: Variant, failed: Array[bool]) -> TerrainLateGate.Verdict:
	if v == null:
		return null
	if typeof(v) != TYPE_DICTIONARY:
		failed[0] = true
		return null
	var d: Dictionary = v
	if not (_has(d, "ok", TYPE_BOOL) and _has(d, "reasons", TYPE_PACKED_STRING_ARRAY)
			and _has(d, "inside_count", TYPE_INT) and _has(d, "start_inside", TYPE_BOOL)
			and _has(d, "log", TYPE_PACKED_STRING_ARRAY)):
		failed[0] = true
		return null
	var o: TerrainLateGate.Verdict = TerrainLateGate.Verdict.new()
	o.ok = d["ok"]
	o.reasons = d["reasons"]
	o.inside_count = d["inside_count"]
	o.start_inside = d["start_inside"]
	o.log = d["log"]
	for f: String in _LATE_FLOATS:
		if not _has(d, f, TYPE_FLOAT):
			failed[0] = true
			return null
		o.set(f, d[f])
	return o
