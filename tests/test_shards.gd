class_name TestShards
extends RefCounted
## Deterministic split of the sorted test file list into shards.
## File i of the sorted list belongs to shard i % shards, so every file lands
## in exactly one shard and the split needs no per-file bookkeeping.


## The files shard `index` (0-based) of `shards` runs, in sorted order.
## Measured seconds per test file (by file name); a file not listed weighs [constant DEFAULT_SECONDS].
const WEIGHTS_PATH: String = "res://tests/test_weights.json"
const DEFAULT_SECONDS: float = 1.0

static var _weights: Dictionary = {}


## The files of shard [param index] of [param shards], in the order of [param files]. Files are dealt heaviest first
## (by [param weights], file name to seconds; the measured table when empty), each to the shard with the least time so
## far, ties to the lower shard; equal weights go in file order. So shards finish at about the same time, and a new
## light file moves no heavy one.
static func files_for_shard(files: PackedStringArray, index: int, shards: int,
		weights: Dictionary = {}) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	if shards < 1 or index < 0 or index >= shards:
		return out
	var w: Dictionary = weights if not weights.is_empty() else measured_weights()
	var order: Array[int] = []
	for i: int in files.size():
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool:
		var wa: float = weight_of(files[a], w)
		var wb: float = weight_of(files[b], w)
		return wa > wb if wa != wb else a < b)
	var load_s: PackedFloat64Array = PackedFloat64Array()
	load_s.resize(shards)
	var mine: Dictionary = {}
	for i: int in order:
		var best: int = 0
		for s: int in range(1, shards):
			if load_s[s] < load_s[best]:
				best = s
		load_s[best] += weight_of(files[i], w)
		if best == index:
			mine[i] = true
	for i: int in files.size():
		if mine.has(i):
			out.append(files[i])
	return out


## Seconds [param path] is expected to take, from [param weights] (file name to seconds).
static func weight_of(path: String, weights: Dictionary) -> float:
	return float(weights.get(path.get_file(), DEFAULT_SECONDS))


## The measured table, `tests/test_weights.json`.
static func measured_weights() -> Dictionary:
	if _weights.is_empty() and FileAccess.file_exists(WEIGHTS_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(WEIGHTS_PATH))
		if parsed is Dictionary:
			_weights = (parsed as Dictionary).get("seconds", {}) as Dictionary
	return _weights


## Every `test_*.gd` under `dir`, sorted.
static func find_test_files(dir: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	_collect(dir, out)
	out.sort()
	return out


static func _collect(dir: String, out: PackedStringArray) -> void:
	var d: DirAccess = DirAccess.open(dir)
	if d == null:
		return
	for sub: String in d.get_directories():
		_collect(dir.path_join(sub), out)
	for f: String in d.get_files():
		if f.begins_with("test_") and f.ends_with(".gd"):
			out.append(dir.path_join(f))


## Coverage check: returns an error message, or "" if the shards' union is
## exactly `files` with no file twice.
static func coverage_error(files: PackedStringArray, shards: int) -> String:
	var seen: Dictionary = {}
	for s: int in range(shards):
		for f: String in files_for_shard(files, s, shards):
			if seen.has(f):
				return "%s appears in shards %d and %d" % [f, seen[f], s]
			seen[f] = s
	for f: String in files:
		if not seen.has(f):
			return "%s is in no shard" % f
	if seen.size() != files.size():
		return "shard union has %d files, expected %d" % [seen.size(), files.size()]
	return ""
