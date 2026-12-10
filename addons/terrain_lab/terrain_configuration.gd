@tool
class_name TerrainConfiguration
extends Resource
## One snapshot of every input Resource of the terrain generator, plus the seed. Saved as a .tres in
## addons/terrain_lab/configurations/.

@export var seed_value: int = 0
@export var preset: MapPreset = MapPreset.new()
@export var rules: TerrainRules = TerrainRules.new()
@export var stations: StationList = StationList.new()
## The network layout stage's tuning. A configuration saved before the lab had the stage loads with the defaults.
@export var network: NetworkTuning = NetworkTuning.new()
## Sites input source (TerrainLabSitesModel.Source) and the dive size a point buy uses.
@export var sites_source: int = 1
@export var sites_size: StringName = &"medium"
## The lab's decoration toggle, read by the preview scene.
@export var decorations: bool = false
## The preview's last camera, stored with the handoff. Valid only when `has_camera` is set and `camera_key` equals
## [method fingerprint]: the same configuration reopens where it was left, any other opens at the default view.
@export var has_camera: bool = false
@export var camera_key: String = ""
@export var camera_orbit: bool = true
@export var camera_pivot: Vector3 = Vector3.ZERO
@export var camera_yaw: float = 0.0
@export var camera_pitch: float = 0.0
@export var camera_distance: float = 100.0
@export var camera_fly_position: Vector3 = Vector3.ZERO
@export var camera_fly_yaw: float = 0.0
@export var camera_fly_pitch: float = 0.0

const _NOT_PART_OF_FINGERPRINT: Array[String] = ["decorations", "has_camera", "camera_key", "camera_orbit", "camera_pivot", "camera_yaw", "camera_pitch", "camera_distance", "camera_fly_position", "camera_fly_yaw", "camera_fly_pitch"]


## Snapshots the live inputs (deep copies; later edits to them do not change this).
static func capture(live_preset: MapPreset, live_rules: TerrainRules, live_stations: StationList, seed_v: int,
		live_network: NetworkTuning = null) -> TerrainConfiguration:
	var c: TerrainConfiguration = TerrainConfiguration.new()
	c.seed_value = seed_v
	c.preset = deep_copy(live_preset) as MapPreset
	c.rules = deep_copy(live_rules) as TerrainRules
	c.stations = deep_copy(live_stations) as StationList
	if live_network != null:
		c.network = deep_copy(live_network) as NetworkTuning
	return c


## Writes this snapshot onto the live inputs in place, so every holder of them sees it.
func apply_to(live_preset: MapPreset, live_rules: TerrainRules, live_stations: StationList,
		live_network: NetworkTuning = null) -> void:
	copy_into(preset, live_preset)
	copy_into(rules, live_rules)
	copy_into(stations, live_stations)
	if live_network != null:
		copy_into(network if network != null else NetworkTuning.new(), live_network)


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
	if v is Dictionary:
		return (v as Dictionary).duplicate(true)
	return v


## A string that changes whenever anything that shapes the map changes (the camera and the decoration toggle do not).
func fingerprint() -> String:
	return str(_describe(self)).md5_text()


static func _describe(v: Variant) -> String:
	if v is Resource:
		var r: Resource = v as Resource
		var parts: PackedStringArray = PackedStringArray()
		for p: Dictionary in r.get_property_list():
			var usage: int = p["usage"] as int
			if not (usage & PROPERTY_USAGE_SCRIPT_VARIABLE) or not (usage & PROPERTY_USAGE_STORAGE):
				continue
			var pname: String = p["name"] as String
			if r is TerrainConfiguration and _NOT_PART_OF_FINGERPRINT.has(pname):
				continue
			parts.append("%s=%s" % [pname, _describe(r.get(pname))])
		return "{%s}" % ",".join(parts)
	if v is Array:
		var items: PackedStringArray = PackedStringArray()
		for e: Variant in (v as Array):
			items.append(_describe(e))
		return "[%s]" % ",".join(items)
	return var_to_str(v)
