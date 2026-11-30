class_name TestShards
extends RefCounted
## Deterministic split of the sorted test file list into shards.
## File i of the sorted list belongs to shard i % shards, so every file lands
## in exactly one shard and the split needs no per-file bookkeeping.


## The files shard `index` (0-based) of `shards` runs, in sorted order.
static func files_for_shard(files: PackedStringArray, index: int, shards: int) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	if shards < 1 or index < 0 or index >= shards:
		return out
	for i: int in range(files.size()):
		if i % shards == index:
			out.append(files[i])
	return out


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
