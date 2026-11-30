@tool
class_name TerrainConfiguration
extends Resource
## One snapshot of every input Resource of the terrain generator, plus the seed. Saved as a .tres in
## addons/terrain_lab/configurations/.

@export var seed_value: int = 0
@export var preset: MapPreset = MapPreset.new()
@export var rules: TerrainRules = TerrainRules.new()
@export var stations: StationList = StationList.new()
## Sites input source (TerrainLabSitesModel.Source) and the dive size a point buy uses.
@export var sites_source: int = 1
@export var sites_size: StringName = &"medium"
## The lab's decoration toggle, read by the preview scene.
@export var decorations: bool = false


## Snapshots the live inputs (deep copies; later edits to them do not change this).
static func capture(live_preset: MapPreset, live_rules: TerrainRules, live_stations: StationList, seed_v: int) -> TerrainConfiguration:
	var c: TerrainConfiguration = TerrainConfiguration.new()
	c.seed_value = seed_v
	c.preset = deep_copy(live_preset) as MapPreset
	c.rules = deep_copy(live_rules) as TerrainRules
	c.stations = deep_copy(live_stations) as StationList
	return c


## Writes this snapshot onto the live inputs in place, so every holder of them sees it.
func apply_to(live_preset: MapPreset, live_rules: TerrainRules, live_stations: StationList) -> void:
	copy_into(preset, live_preset)
	copy_into(rules, live_rules)
	copy_into(stations, live_stations)


## A new Resource of the same script with every stored property copied (nested Resources recursively).
static func deep_copy(src: Resource) -> Resource:
	if src == null:
		return null
	var dst: Resource = (src.get_script() as GDScript).new() as Resource
	copy_into(src, dst)
	return dst


## Copies every script variable of `src` onto `dst`. A nested Resource of the same script is updated in
## place; arrays of Resources are rebuilt with copies, so no element is shared with `src`.
static func copy_into(src: Resource, dst: Resource) -> void:
	for p: Dictionary in src.get_property_list():
		var usage: int = p["usage"] as int
		if not (usage & PROPERTY_USAGE_SCRIPT_VARIABLE) or not (usage & PROPERTY_USAGE_STORAGE):
			continue
		var pname: String = p["name"] as String
		dst.set(pname, _copy_value(src.get(pname), dst.get(pname)))


static func _copy_value(v: Variant, current: Variant) -> Variant:
	if v is Resource:
		var r: Resource = v as Resource
		var cur: Resource = current as Resource if current is Resource else null
		if cur != null and cur.get_script() == r.get_script() and r.get_script() != null:
			copy_into(r, cur)
			return cur
		if r.get_script() != null:
			return deep_copy(r)
		return r.duplicate(true)
	if v is Array:
		var out: Array = (v as Array).duplicate()
		for i: int in out.size():
			out[i] = _copy_value(out[i], null)
		return out
	return v
