class_name CableGauges
extends RefCounted
## The seabed cable gauge table, read from `assets/network/cable_gauges.json`: per gauge (field 1, trunk 2, hub 3) a
## diameter, the sides of the swept cross-section, a material role and an optional surface-detail block (data only).
## This is the one place a cable's size is written down.

const PATH: String = "res://assets/network/cable_gauges.json"
const ORDER: Array[StringName] = [&"field", &"trunk", &"hub"]

static var _entries: Array[Dictionary] = []


static func _load() -> void:
	if not _entries.is_empty():
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	assert(parsed is Dictionary, "CableGauges: %s did not parse" % PATH)
	var gauges: Dictionary = (parsed as Dictionary).get("gauges", {})
	for key: StringName in ORDER:
		assert(gauges.has(String(key)), "CableGauges: no '%s' gauge" % key)
		_entries.append(gauges[String(key)] as Dictionary)


## Forget the cached table (tests).
static func reload() -> void:
	_entries = []
	_load()


## The table entry for [param gauge] (1 field, 2 trunk, 3 or more hub; below 1 is field).
static func entry(gauge: int) -> Dictionary:
	_load()
	return _entries[clampi(gauge, 1, _entries.size()) - 1]


## Diameter (m) of a cable of [param gauge].
static func diameter_for(gauge: int) -> float:
	return float(entry(gauge)["diameter_m"])


## Sides of the swept cross-section of a cable of [param gauge].
static func sides_for(gauge: int) -> int:
	return int(entry(gauge)["sides"])


## World role material of a cable of [param gauge].
static func role_for(gauge: int) -> String:
	return String(entry(gauge)["role"])


## Surface-detail block of [param gauge] (empty when none). Data only.
static func surface_detail_for(gauge: int) -> Dictionary:
	return entry(gauge).get("surface_detail", {}) as Dictionary


## Number of gauges in the table.
static func count() -> int:
	_load()
	return _entries.size()
