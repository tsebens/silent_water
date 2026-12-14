class_name TerrainCache
extends RefCounted
## A per-machine disk cache of generator output, so a seed built once starts fast the next time (#1793). One file per
## key under [member dir] (`user://`, never committed), holding [TerrainOutputCodec] bytes.
##
## The key is the seed, the network flag, a digest of every input (map preset, station list, rules and network
## tuning, hashed from their stored properties, nested Resources included) and [constant GENERATOR_VERSION], so a
## changed input can never be served a stale entry. A corrupt or unreadable entry is deleted and reads as a miss, so
## the caller regenerates and stores over it. Past [member max_bytes] the oldest entries are removed first.

## Bump when generator code changes the output (any stage, any default it reads that the digest cannot see).
## test_terrain_cache.gd pins a digest of a small fixed-seed output; a changed output without a bump fails it.
const GENERATOR_VERSION: int = 12
const EXTENSION: String = "swto"
const DEFAULT_DIR: String = "user://terrain_cache"
const DEFAULT_MAX_BYTES: int = 1 << 30  # 1 GiB
const _MAX_DEPTH: int = 12

## Where entries live. Tests point this at a temp directory.
static var dir: String = DEFAULT_DIR
## Total size past which [method store] evicts the oldest entries.
static var max_bytes: int = DEFAULT_MAX_BYTES


## The cache key (hex) for these inputs.
static func key(preset: MapPreset, stations: StationList, rules: TerrainRules, seed_value: int,
		network_tuning: NetworkTuning, with_network: bool) -> String:
	var parts: Array = [GENERATOR_VERSION, seed_value, with_network, _plain(preset, 0), _plain(stations, 0),
			_plain(rules, 0), _plain(network_tuning, 0)]
	var ctx: HashingContext = HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(var_to_bytes(parts))
	return ctx.finish().hex_encode()


## The cached output for [param cache_key], or null on a miss. An unreadable or corrupt entry is removed.
static func load_entry(cache_key: String) -> TerrainOutput:
	var path: String = _path(cache_key)
	if not FileAccess.file_exists(path):
		return null
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
	var out: TerrainOutput = TerrainOutputCodec.decode(bytes) if not bytes.is_empty() else null
	if out == null:
		DirAccess.remove_absolute(path)
	return out


## Write [param out] under [param cache_key] (replacing any entry), then trim to [member max_bytes]. False if the
## write failed; the cache is only ever an accelerator, so callers carry on.
static func store(cache_key: String, out: TerrainOutput) -> bool:
	if DirAccess.make_dir_recursive_absolute(dir) != OK:
		return false
	var path: String = _path(cache_key)
	var tmp: String = path + ".tmp"
	var f: FileAccess = FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(TerrainOutputCodec.encode(out))
	f.close()
	if DirAccess.rename_absolute(tmp, path) != OK:
		DirAccess.remove_absolute(tmp)
		return false
	_evict(path)
	return true


## Remove every entry.
static func clear() -> void:
	for f: String in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))


## Number of entries on disk.
static func entry_count() -> int:
	return _entries().size()


## Remove the oldest entries until the total is within [member max_bytes]; [param keep] is never removed.
static func _evict(keep: String) -> void:
	var entries: Array[Dictionary] = _entries()
	var total: int = 0
	for e: Dictionary in entries:
		total += e.size as int
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return (a.time as int) < (b.time as int))
	for e: Dictionary in entries:
		if total <= max_bytes:
			break
		if e.path == keep:
			continue
		DirAccess.remove_absolute(e.path as String)
		total -= e.size as int


static func _entries() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	for f: String in DirAccess.get_files_at(dir):
		if f.get_extension() != EXTENSION:
			continue
		var p: String = dir.path_join(f)
		var f_in: FileAccess = FileAccess.open(p, FileAccess.READ)
		if f_in == null:
			continue
		list.append({"path": p, "size": f_in.get_length(), "time": FileAccess.get_modified_time(p)})
	return list


static func _path(cache_key: String) -> String:
	return dir.path_join(cache_key + "." + EXTENSION)


## A plain, order-stable value for a Resource: its script and every stored property, nested Resources and
## containers included. This is what makes any exported field a cache input without listing them.
static func _plain(v: Variant, depth: int) -> Variant:
	if depth > _MAX_DEPTH:
		return null
	if v is Resource:
		var res: Resource = v as Resource
		var script: Script = res.get_script() as Script
		var fields: Array = [res.get_class(), script.resource_path if script != null else ""]
		for p: Dictionary in res.get_property_list():
			if (p.usage as int) & PROPERTY_USAGE_STORAGE == 0:
				continue
			var n: String = p.name as String
			if n == "script" or n.begins_with("resource_") or n == "metadata/_custom_type_script":
				continue
			fields.append([n, _plain(res.get(n), depth + 1)])
		return fields
	if v is Array:
		var out: Array = []
		for item: Variant in v as Array:
			out.append(_plain(item, depth + 1))
		return out
	if v is Dictionary:
		var d: Dictionary = v as Dictionary
		var keys: Array = d.keys()
		keys.sort_custom(func(a: Variant, b: Variant) -> bool: return str(a) < str(b))
		var out_d: Array = []
		for k: Variant in keys:
			out_d.append([str(k), _plain(d[k], depth + 1)])
		return out_d
	return v
