class_name CableGauges
extends RefCounted
## The seabed cable gauge table, read from `assets/network/cable_gauges.json`: per gauge (field 1, trunk 2, hub 3) a
## diameter, the tightest bend radius, the sides of the swept cross-section, a material role and a surface-detail block: the spacing, role and proportions of the armour bands clamped along it.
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
	# Filled aside and swapped in whole: the generator reads the table from worker threads, and a reader must never
	# see it half built.
	var loaded: Array[Dictionary] = []
	for key: StringName in ORDER:
		assert(gauges.has(String(key)), "CableGauges: no '%s' gauge" % key)
		loaded.append(gauges[String(key)] as Dictionary)
	_entries = loaded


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


## Surface-detail block of [param gauge] (empty when none).
static func surface_detail_for(gauge: int) -> Dictionary:
	return entry(gauge).get("surface_detail", {}) as Dictionary


## Tightest radius (m) a cable of [param gauge] bends to.
static func bend_radius_for(gauge: int) -> float:
	return float(entry(gauge).get("min_bend_radius_m", diameter_for(gauge) * 12.5))


## Spacing (m) of the armour bands along a cable of [param gauge]; 0 when it has none.
static func band_spacing_for(gauge: int) -> float:
	return float(surface_detail_for(gauge).get("armour_band_spacing_m", 0.0))


## World role material of the armour bands of [param gauge] (the cable's own role when the table names none).
static func band_role_for(gauge: int) -> String:
	return String(surface_detail_for(gauge).get("armour_band_role", role_for(gauge)))


## A band's radius and length as factors of the cable's radius and diameter.
static func band_radius_factor_for(gauge: int) -> float:
	return float(surface_detail_for(gauge).get("armour_band_radius_factor", 1.2))


static func band_length_factor_for(gauge: int) -> float:
	return float(surface_detail_for(gauge).get("armour_band_length_factor", 1.0))


## Number of gauges in the table.
static func count() -> int:
	_load()
	return _entries.size()
