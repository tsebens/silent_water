@tool
class_name TerrainLabStageCache
extends RefCounted
## Per-stage result cache for the Terrain Lab runs. An entry is valid while the key it was stored under (a hash
## of the stage's input Resources, sub-seed and upstream key) equals the key asked for. Safe to share between the
## worker threads and the main thread.

var _entries: Dictionary = {}
var _mutex: Mutex = Mutex.new()


## The cached value for `stage` when it was stored under `key`; null otherwise.
func lookup(stage: StringName, key: int) -> Variant:
	_mutex.lock()
	var e: Variant = _entries.get(stage)
	var out: Variant = null
	if e != null and (e as Dictionary)["key"] == key:
		out = (e as Dictionary)["value"]
	_mutex.unlock()
	return out


## Time the cached stage took to compute, in ms; -1 when it is not cached under `key`.
func cached_ms(stage: StringName, key: int) -> int:
	_mutex.lock()
	var e: Variant = _entries.get(stage)
	var out: int = -1
	if e != null and (e as Dictionary)["key"] == key:
		out = (e as Dictionary)["ms"] as int
	_mutex.unlock()
	return out


func store(stage: StringName, key: int, value: Variant, ms: int) -> void:
	_mutex.lock()
	_entries[stage] = {"key": key, "value": value, "ms": ms}
	_mutex.unlock()


func clear() -> void:
	_mutex.lock()
	_entries.clear()
	_mutex.unlock()


## A stable hash of a Resource's stored properties (nested Resources and arrays included), so two Resources with
## equal contents hash alike and any edit changes the hash.
static func hash_resource(r: Resource) -> int:
	return _describe(r).hash()


## Combines hashes and values into one key.
static func combine(parts: Array) -> int:
	var s: String = ""
	for p: Variant in parts:
		s += str(p) + "|"
	return s.hash()


static func _describe(v: Variant) -> String:
	if v is Resource:
		var r: Resource = v as Resource
		var s: String = "{"
		for p: Dictionary in r.get_property_list():
			var usage: int = p["usage"] as int
			var pname: String = p["name"] as String
			if not (usage & PROPERTY_USAGE_STORAGE) or pname.begins_with("resource_") or pname == "script":
				continue
			s += "%s=%s;" % [pname, _describe(r.get(pname))]
		return s + "}"
	if v is Array:
		var parts: PackedStringArray = PackedStringArray()
		for e: Variant in v as Array:
			parts.append(_describe(e))
		return "[" + ",".join(parts) + "]"
	if v == null:
		return "null"
	return var_to_str(v)
