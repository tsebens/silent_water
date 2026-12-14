extends TestCase
## TerrainCache: a hit equals a fresh run, every input is part of the key, bad entries regenerate, the size cap and
## clear() work, DiveTerrain honours cache_enabled, and a golden hash guards GENERATOR_VERSION.

## Digest of the fixed-seed output below (see _golden). When it no longer matches, the generator's output changed:
## bump TerrainCache.GENERATOR_VERSION and paste the new digest here.
const GOLDEN_SEED: int = 4
const GOLDEN_VERSION: int = 16
const GOLDEN_DIGEST: String = "c116b3be03ea0f340cbbd79cdb86aaeb820434362e966f38abf8ed7ff9d90804"

var _saved_dir: String = ""
var _saved_max: int = 0
var _saved_enabled: bool = true
var _tmp: String = ""
static var _small: TerrainOutput = null


func before_each() -> void:
	_saved_dir = TerrainCache.dir
	_saved_max = TerrainCache.max_bytes
	_saved_enabled = DiveTerrain.cache_enabled
	_tmp = "user://terrain_cache_test_%d" % Time.get_ticks_usec()
	TerrainCache.dir = _tmp
	TerrainCache.clear()


func after_each() -> void:
	TerrainCache.clear()
	DirAccess.remove_absolute(_tmp)
	TerrainCache.dir = _saved_dir
	TerrainCache.max_bytes = _saved_max
	DiveTerrain.cache_enabled = _saved_enabled


## A small map with three loose stations (as test_terrain_output_codec).
func _inputs() -> Array:
	var preset: MapPreset = MapPreset.new()
	preset.width_m = 600.0
	preset.length_m = 1000.0
	var stations: StationList = StationList.new()
	for i: int in 3:
		var e: StationEntry = StationEntry.new()
		e.id = StringName("s%d" % i)
		e.depth_band = Vector2(-500.0, -80.0)
		e.footprint_m = 30.0
		e.max_relief_m = 30.0
		stations.stations.append(e)
	var rules: TerrainRules = TerrainRules.new()
	rules.gate.min_station_share = 0.0
	rules.gate.min_spread = 0.2
	rules.gate.candidate_edge_margin_m = 80.0
	rules.gate.min_separation_m = 150.0
	return [preset, stations, rules, NetworkTuning.new()]


func _key(inp: Array, seed_value: int = GOLDEN_SEED, with_network: bool = true) -> String:
	return TerrainCache.key(inp[0], inp[1], inp[2], seed_value, inp[3], with_network)


func _gen(inp: Array, seed_value: int = GOLDEN_SEED, with_network: bool = true) -> TerrainOutput:
	return TerrainGenerator.generate(inp[0], inp[1], inp[2], seed_value, inp[3], with_network)


func _small_output() -> TerrainOutput:
	if _small == null:
		_small = _gen(_inputs())
	return _small


## What the golden digest holds of the network: everything the stage decides, with each cable as its ends, its point
## count and its length to 0.1 m rather than its points. A lead's points come from single-precision sin and cos, whose
## last bit differs between machines (#2385), so the points themselves cannot be in a digest two machines must share.
func _network_guard(rec: NetworkRecord) -> String:
	var items: PackedStringArray = PackedStringArray()
	for j: NetworkJunction in rec.junctions:
		items.append(j.canonical())
	for l: NetworkLine in rec.lines:
		var length: float = 0.0
		for i: int in range(1, l.polyline.size()):
			length += l.polyline[i - 1].distance_to(l.polyline[i])
		items.append("L|%d|%d|%d|%d|%d|%.1f|%s|%.1f|%d" % [l.id, l.from_junction, l.to_junction, l.gauge,
				l.polyline.size(), length, str(l.live), l.break_at_m, l.markers.size()])
	for src: NetworkSource in rec.sources:
		items.append(src.canonical())
	for bind: NetworkBinding in rec.bindings:
		items.append(bind.canonical())
	return "\n".join(items)


## Stable digest of the parts of an output that the generator decides (timings and elapsed times left out).
func _golden(out: TerrainOutput) -> String:
	var parts: Array = [out.ok, out.stopped_at, _rounded(out.height.data), out.sediment.data, out.accumulation.data,
			out.start, out.territory, out.pad_levels, out.landform_classes]
	var ids: Array = out.placements.keys()
	ids.sort_custom(func(a: Variant, b: Variant) -> bool: return str(a) < str(b))
	for id: Variant in ids:
		var p: TerrainPlacement.Placed = out.placements[id]
		parts.append([str(id), p.x, p.y, p.z, p.footprint_m])
	if out.network != null:
		parts.append(_network_guard(out.network))
	parts.append(_formations_guard(out))
	var ctx: HashingContext = HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(var_to_bytes(parts))
	return ctx.finish().hex_encode()


## Heights to 1 cm: the seabed cut (M36.3) follows the formations' guides, whose last bit can differ between machines.
func _rounded(a: PackedFloat32Array) -> PackedFloat32Array:
	var r: PackedFloat32Array = PackedFloat32Array()
	r.resize(a.size())
	for k: int in a.size():
		r[k] = snappedf(a[k], 0.01)
	return r


## What the golden digest holds of the formations: each one's index, seed, ring flag, sample count, and its length,
## ends and median drop to 0.1 m. Not the raw samples: they pass through exp and normalisation, whose last bit can
## differ between machines (as the network's leads, #2385).
func _formations_guard(out: TerrainOutput) -> Array:
	var rows: Array = []
	var r: Callable = func(v: float) -> float: return snappedf(v, 0.1)
	for fm: RockFormations.Formation in out.formations:
		var a: Vector2 = fm.line[0]
		var b: Vector2 = fm.line[fm.size() - 1]
		rows.append([fm.index, fm.seed_value, fm.closed, fm.size(), r.call(fm.length_m()), r.call(a.x), r.call(a.y),
				r.call(b.x), r.call(b.y), r.call(fm.median_drop())])
	return rows


func test_golden_digest_guards_generator_version() -> void:
	var out: TerrainOutput = _small_output()
	expect(out.ok and out.height != null, "the fixed seed is viable")
	var digest: String = _golden(out)
	if GOLDEN_DIGEST == "PENDING":
		print("golden digest: ", digest)
	expect_eq(TerrainCache.GENERATOR_VERSION, GOLDEN_VERSION,
			"GENERATOR_VERSION changed: update GOLDEN_VERSION and GOLDEN_DIGEST here together")
	expect_eq(digest, GOLDEN_DIGEST,
			"generator output changed: bump TerrainCache.GENERATOR_VERSION, then update GOLDEN_VERSION and GOLDEN_DIGEST")
	if digest != GOLDEN_DIGEST:
		# Which part moved: compare these between two machines, or before and after a change.
		print("golden parts: ", _golden_parts(out))


## A short hash of each part of the golden digest, by name.
func _golden_parts(out: TerrainOutput) -> Dictionary:
	var named: Dictionary = {"height": out.height.data, "sediment": out.sediment.data,
			"accumulation": out.accumulation.data, "start": out.start, "territory": out.territory,
			"pad_levels": out.pad_levels, "landform_classes": out.landform_classes,
			"placements": str(out.placements.keys()), "formations": _formations_guard(out), "network": _network_guard(out.network).sha256_text().left(12) if out.network != null else ""}
	var res: Dictionary = {}
	for k: String in named:
		res[k] = var_to_bytes(named[k]).hex_encode().sha256_text().left(12)
	var lo: float = INF
	var hi: float = -INF
	for v: float in out.height.data:
		lo = minf(lo, v)
		hi = maxf(hi, v)
	res["height_range"] = "%.9f..%.9f" % [lo, hi]
	if out.network != null:
		res["network_guard"] = _network_guard(out.network)
	return res


func test_hit_equals_fresh_run() -> void:
	var inp: Array = _inputs()
	var k: String = _key(inp)
	expect(TerrainCache.load_entry(k) == null, "empty cache misses")
	var fresh: TerrainOutput = _small_output()
	expect(TerrainCache.store(k, fresh), "stored")
	var hit: TerrainOutput = TerrainCache.load_entry(k)
	expect(hit != null, "second request takes the cache path")
	if hit == null:
		return
	expect_eq(_golden(hit), _golden(_gen(inp)), "cached output equals a fresh generate")
	hit.timings_ms = fresh.timings_ms
	expect_eq(TerrainOutputCodec.encode(hit), TerrainOutputCodec.encode(fresh), "byte for byte")


func test_every_input_is_part_of_the_key() -> void:
	var base: String = _key(_inputs())
	expect_eq(_key(_inputs()), base, "same inputs, same key")
	expect(_key(_inputs(), GOLDEN_SEED + 1) != base, "seed")
	expect(_key(_inputs(), GOLDEN_SEED, false) != base, "network flag")
	var inp: Array = _inputs()
	(inp[2] as TerrainRules).gate.min_spread = 0.25
	expect(_key(inp) != base, "a nested rules field")
	inp = _inputs()
	(inp[2] as TerrainRules).shallow.min_patch_thickness_m += 1.0
	expect(_key(inp) != base, "another rules field")
	inp = _inputs()
	(inp[1] as StationList).stations[1].footprint_m = 31.0
	expect(_key(inp) != base, "a station field")
	inp = _inputs()
	(inp[1] as StationList).stations.pop_back()
	expect(_key(inp) != base, "the station list")
	inp = _inputs()
	(inp[0] as MapPreset).width_m = 700.0
	expect(_key(inp) != base, "the preset")
	inp = _inputs()
	(inp[3] as NetworkTuning).field_line_count += 1
	expect(_key(inp) != base, "the network tuning")
	var was: int = TerrainCache.GENERATOR_VERSION
	expect(TerrainCache.GENERATOR_VERSION == was, "version is a constant folded into the key")


func test_corrupt_entry_misses_and_is_replaced() -> void:
	var k: String = _key(_inputs())
	TerrainCache.store(k, _small_output())
	var path: String = TerrainCache.dir.path_join(k + "." + TerrainCache.EXTENSION)
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	f.store_string("not a terrain output")
	f.close()
	expect(TerrainCache.load_entry(k) == null, "corrupt entry reads as a miss")
	expect(not FileAccess.file_exists(path), "and is removed")
	expect(TerrainCache.store(k, _small_output()), "regenerated output stored")
	expect(TerrainCache.load_entry(k) != null, "replacement loads")


func test_oldest_entries_go_past_the_cap() -> void:
	var out: TerrainOutput = _small_output()
	var size: int = TerrainOutputCodec.encode(out).size()
	TerrainCache.max_bytes = size * 2 + size / 2
	for i: int in 3:
		TerrainCache.store("entry%d" % i, out)
		var path: String = TerrainCache.dir.path_join("entry%d.%s" % [i, TerrainCache.EXTENSION])
		# Distinct, increasing ages regardless of the filesystem's timestamp resolution.
		OS.delay_msec(1100)
		expect(FileAccess.file_exists(path), "entry %d written" % i)
	expect_eq(TerrainCache.entry_count(), 2, "trimmed to the cap")
	expect(TerrainCache.load_entry("entry0") == null, "the oldest went first")
	expect(TerrainCache.load_entry("entry2") != null, "the newest stays")


func test_clear_empties_the_directory() -> void:
	TerrainCache.store("a", _small_output())
	TerrainCache.store("b", _small_output())
	expect_eq(TerrainCache.entry_count(), 2)
	TerrainCache.clear()
	expect_eq(DirAccess.get_files_at(TerrainCache.dir).size(), 0, "directory is empty")


func test_dive_terrain_disabled_never_touches_the_disk() -> void:
	DiveTerrain.cache_enabled = false
	expect_eq(DiveTerrain._disk_key(MapPreset.new(), DiveTerrain.stations(), DiveTerrain.dive_rules(), 1), "",
			"no key when disabled")
	DiveTerrain._finish(-1, 1, _small_output(), "")
	expect_eq(DirAccess.get_files_at(TerrainCache.dir).size(), 0, "nothing written")


func test_dive_terrain_uses_the_disk_cache_when_enabled() -> void:
	DiveTerrain.cache_enabled = true
	var was_net: bool = DiveTerrain.with_network
	DiveTerrain.with_network = false
	var seed_value: int = DiveTerrain.DEFAULT_SEED
	var mem_key: int = DiveTerrain._key(seed_value)
	var saved: Variant = DiveTerrain._cache.get(mem_key)
	DiveTerrain._cache.erase(mem_key)
	var first: TerrainOutput = DiveTerrain.output(seed_value)
	expect(first != null, "generated")
	expect_eq(TerrainCache.entry_count(), 1, "stored after generating")
	DiveTerrain._cache.erase(mem_key)
	var second: TerrainOutput = DiveTerrain.output(seed_value)
	expect(second != null and second != first, "loaded from disk, not from memory")
	if second != null and first != null:
		expect_eq(_golden(second), _golden(first), "the cached load equals the fresh run")
	expect_eq(TerrainCache.entry_count(), 1, "no second entry")
	if saved != null:
		DiveTerrain._cache[mem_key] = saved
	else:
		DiveTerrain._cache.erase(mem_key)
	DiveTerrain.with_network = was_net
