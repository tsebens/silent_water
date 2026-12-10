@tool
class_name TerrainLabConfigModel
extends RefCounted
## The named-configuration dropdown's logic: list, save as, save, apply and delete configurations kept as
## .tres files in a folder. Holds the live input Resources, the same ones the game loads.

const DEFAULT_DIR: String = "res://addons/terrain_lab/configurations"
const PLACEHOLDER_STATIONS: String = "res://src/terrain/placeholder_stations.tres"

var dir: String
var preset: MapPreset = MapPreset.new()
var rules: TerrainRules = TerrainRules.new()
var stations: StationList = StationList.new()
## Tuning of the network layout stage (the game runs the stage with this Resource's defaults).
var network: NetworkTuning = NetworkTuning.new()
var seed_model: TerrainLabSeed = TerrainLabSeed.new()
## The Sites input list; edits the live `stations`.
var sites: TerrainLabSitesModel = TerrainLabSitesModel.new(stations)
## Name of the configuration last saved or applied; "" when none.
var selected: String = ""


func _init(config_dir: String = DEFAULT_DIR) -> void:
	dir = config_dir


## "Quiet Basin" -> "quiet_basin"; "" when nothing usable is left.
static func slugify(name: String) -> String:
	var out: String = ""
	for ch: String in name.strip_edges().to_lower():
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "-":
			out += ch
		elif ch == " " or ch == "_":
			out += "_"
	return out.strip_edges().trim_prefix("_").trim_suffix("_")


func path_for(name: String) -> String:
	return "%s/%s.tres" % [dir, slugify(name)]


## Names of the saved configurations, sorted.
func names() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var d: DirAccess = DirAccess.open(dir)
	if d == null:
		return out
	for f: String in d.get_files():
		if f.ends_with(".tres"):
			out.append(f.get_basename())
	out.sort()
	return out


## Snapshot of the live inputs and seed.
func snapshot() -> TerrainConfiguration:
	var c: TerrainConfiguration = TerrainConfiguration.capture(preset, rules, stations, seed_model.value, network)
	c.sites_source = sites.source
	c.sites_size = sites.size_name
	return c


## Saves the live inputs under a new name; refuses a name already taken. OK, or an Error code.
func save_as(name: String) -> Error:
	var slug: String = slugify(name)
	if slug == "":
		return ERR_INVALID_PARAMETER
	if FileAccess.file_exists(path_for(slug)):
		return ERR_ALREADY_EXISTS
	return _write(slug)


## Overwrites the selected configuration with the live inputs.
func save() -> Error:
	if selected == "":
		return ERR_UNCONFIGURED
	return _write(selected)


## Reapplies a saved configuration onto the live inputs and selects it.
func apply(name: String) -> Error:
	var slug: String = slugify(name)
	var p: String = path_for(slug)
	if slug == "" or not FileAccess.file_exists(p):
		return ERR_FILE_NOT_FOUND
	var c: TerrainConfiguration = ResourceLoader.load(p, "", ResourceLoader.CACHE_MODE_IGNORE) as TerrainConfiguration
	if c == null:
		return ERR_FILE_CORRUPT
	c.apply_to(preset, rules, stations, network)
	seed_model.set_value(c.seed_value)
	sites.adopt(c.sites_source, c.sites_size)
	selected = slug
	return OK


func delete(name: String) -> Error:
	var slug: String = slugify(name)
	var p: String = path_for(slug)
	if slug == "" or not FileAccess.file_exists(p):
		return ERR_FILE_NOT_FOUND
	var err: Error = DirAccess.remove_absolute(p)
	if err == OK and selected == slug:
		selected = ""
	return err


## Loads the placeholder station list over the live one (the starting configuration's station list).
func load_placeholder_stations() -> void:
	var s: StationList = load(PLACEHOLDER_STATIONS) as StationList
	if s != null:
		TerrainConfiguration.copy_into(s, stations)
	sites.adopt(TerrainLabSitesModel.Source.CUSTOM, sites.size_name)


func _write(slug: String) -> Error:
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var err: Error = ResourceSaver.save(snapshot(), path_for(slug))
	if err == OK:
		selected = slug
	return err
