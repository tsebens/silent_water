@tool
class_name TerrainLabSitesModel
extends RefCounted
## The Sites input list's logic: where the station list comes from and how a custom list is edited.
## Two sources: POINT_BUY runs the dive composer from the dive-size budget, seeded from the dive seed, and
## writes the result to the station list; CUSTOM is a table of rows edited in place. Both write to the
## same StationList Resource that the current configuration holds. Edits that would make a row invalid
## are rejected with a message and change nothing.

enum Source { POINT_BUY, CUSTOM }

const CATALOGUE_PATH: String = "res://src/dive/presets/site_catalogue.tres"
const COSTS_PATH: String = "res://src/dive/presets/work_costs.tres"
const SIZES_PATH: String = "res://src/dive/presets/dive_sizes.tres"
const DIFFICULTY_PATH: String = "res://src/dive/presets/difficulty_table.tres"
const DENSITY_PATH: String = "res://src/dive/presets/site_density.tres"

## The live station list; every edit writes to it.
var list: StationList
var source: Source = Source.CUSTOM
var size_name: StringName = &"medium"
## The plan behind the last point buy; null before one.
var last_plan: DivePlan = null
## Why the last edit or import was rejected; "" after a success.
var last_error: String = ""

var _custom_stash: Array[StationEntry] = []


func _init(station_list: StationList = null) -> void:
	list = station_list if station_list != null else StationList.new()


## Names of the dive sizes the budget table offers.
static func size_names() -> Array[StringName]:
	var out: Array[StringName] = []
	var t: WorkCostTable = load(SIZES_PATH) as WorkCostTable
	if t != null:
		for s: DiveSize in t.sizes:
			out.append(s.size_name)
	return out


## Switches the source. Leaving CUSTOM keeps its rows; returning to it brings them back. Entering POINT_BUY
## rewrites the list from a point buy with `dive_seed` and `preset`.
func set_source(new_source: Source, dive_seed: int = 0, preset: MapPreset = null) -> void:
	if new_source == source:
		return
	if source == Source.CUSTOM:
		_custom_stash = _copies(list.stations)
	source = new_source
	if source == Source.POINT_BUY:
		point_buy(dive_seed, preset)
	else:
		list.stations = _copies(_custom_stash)
		last_error = ""


## Records the source read from a saved configuration without touching the list (it is already loaded).
func adopt(saved_source: int, saved_size: StringName) -> void:
	source = Source.POINT_BUY if saved_source == Source.POINT_BUY else Source.CUSTOM
	size_name = saved_size
	_custom_stash = []
	if source == Source.CUSTOM:
		_custom_stash = _copies(list.stations)


## Composition from the dive-size budget, seeded from the dive seed; replaces the list. Returns the number
## of stations, or -1 with `last_error` set when the size is unknown.
func point_buy(dive_seed: int, preset: MapPreset = null) -> int:
	last_error = ""
	var table: WorkCostTable = (load(COSTS_PATH) as WorkCostTable).duplicate() as WorkCostTable
	table.sizes = (load(SIZES_PATH) as WorkCostTable).sizes
	if not table.has_size(size_name):
		last_error = "unknown dive size '%s'" % size_name
		return -1
	var request: DiveRequest = DiveRequest.new()
	request.seed_value = dive_seed
	request.size_name = size_name
	var composer: DiveComposer = DiveComposer.new()
	last_plan = composer.compose(request, load(CATALOGUE_PATH) as SiteCatalogue, table,
			load(DIFFICULTY_PATH) as DifficultyTable, load(DENSITY_PATH) as SiteDensity)
	var p: MapPreset = preset if preset != null else MapPreset.new()
	var out: Array[StationEntry] = []
	if last_plan.site_list != null:
		for e: SiteEntry in last_plan.site_list.entries:
			out.append(_to_station(e, p))
	list.stations = out
	return out.size()


## A composed site as the terrain wants it: depth fractions 0 (surface) to 1 (deepest) become world y inside
## the preset's depth range.
static func _to_station(e: SiteEntry, preset: MapPreset) -> StationEntry:
	var s: StationEntry = StationEntry.new()
	s.id = e.instance_id
	var shallow: float = preset.depth_shallow - e.depth_band_min * preset.span_m()
	var deep: float = preset.depth_shallow - e.depth_band_max * preset.span_m()
	s.depth_band = Vector2(deep, shallow)
	s.footprint_m = e.footprint_radius
	s.max_relief_m = maxf(e.max_relief, 0.5)
	for f: StringName in e.attractors:
		if FeatureAttractor.FEATURES.has(f):
			var a: FeatureAttractor = FeatureAttractor.new()
			a.feature = f
			a.weight = 1.0
			s.attractors.append(a)
	return s


# --- custom rows ----------------------------------------------------------------------------------

func row_count() -> int:
	return list.stations.size()


## Appends a row with a fresh id and the entry defaults. Returns its index, or -1 when not in CUSTOM.
func add_row() -> int:
	if not _editable():
		return -1
	var s: StationEntry = StationEntry.new()
	var n: int = list.stations.size() + 1
	while _id_taken(StringName("station_%d" % n), -1):
		n += 1
	s.id = StringName("station_%d" % n)
	list.stations.append(s)
	return list.stations.size() - 1


func remove_row(i: int) -> bool:
	if not _editable() or not _in_range(i):
		return false
	list.stations.remove_at(i)
	return true


## Sets one row's id. Rejected when empty or already used by another row.
func set_id(i: int, id: StringName) -> bool:
	if not _editable() or not _in_range(i):
		return false
	if String(id).strip_edges() == "":
		return _reject("row %d: id is empty" % i)
	if _id_taken(id, i):
		return _reject("duplicate id '%s'" % id)
	list.stations[i].id = id
	return true


## Sets a row's depth band as world y, deep then shallow. Rejected when inverted.
func set_depth_band(i: int, deep: float, shallow: float) -> bool:
	if not _editable() or not _in_range(i):
		return false
	if deep > shallow:
		return _reject("%s: depth band is inverted (deep %.0f is above shallow %.0f)" % [list.stations[i].id, deep, shallow])
	list.stations[i].depth_band = Vector2(deep, shallow)
	return true


func set_footprint(i: int, metres: float) -> bool:
	if not _editable() or not _in_range(i):
		return false
	if metres <= 0.0:
		return _reject("%s: footprint must be positive" % list.stations[i].id)
	list.stations[i].footprint_m = metres
	return true


func set_max_relief(i: int, metres: float) -> bool:
	if not _editable() or not _in_range(i):
		return false
	if metres <= 0.0:
		return _reject("%s: maximum pad relief must be positive" % list.stations[i].id)
	list.stations[i].max_relief_m = metres
	return true


## Appends an attractor to a row and returns its index, or -1.
func add_attractor(i: int, feature: StringName = &"cliff") -> int:
	if not _editable() or not _in_range(i):
		return -1
	if not FeatureAttractor.FEATURES.has(feature):
		_reject("unknown feature '%s'" % feature)
		return -1
	var a: FeatureAttractor = FeatureAttractor.new()
	a.feature = feature
	list.stations[i].attractors.append(a)
	return list.stations[i].attractors.size() - 1


func remove_attractor(i: int, k: int) -> bool:
	if not _editable() or not _in_range(i) or k < 0 or k >= list.stations[i].attractors.size():
		return false
	list.stations[i].attractors.remove_at(k)
	return true


## Edits one attractor: feature must be a known one; max_m a negative number means no limit.
func set_attractor(i: int, k: int, feature: StringName, max_m: float, weight: float) -> bool:
	if not _editable() or not _in_range(i) or k < 0 or k >= list.stations[i].attractors.size():
		return false
	if not FeatureAttractor.FEATURES.has(feature):
		return _reject("%s: unknown feature '%s'" % [list.stations[i].id, feature])
	if weight < 0.0:
		return _reject("%s: attractor weight may not be negative" % list.stations[i].id)
	var a: FeatureAttractor = list.stations[i].attractors[k]
	a.feature = feature
	a.max_m = max_m
	a.weight = weight
	return true


# --- import ---------------------------------------------------------------------------------------

## Replaces the list with the entries of the prototype's JSON (an array of {id, depth_band [deep, shallow],
## footprint_m, max_relief_m, attractors [{feature, max_m, weight}]}). All or nothing: any invalid entry
## rejects the import and leaves the list alone.
func import_json(text: String) -> bool:
	if not _editable():
		return false
	var json: JSON = JSON.new()
	if json.parse(text) != OK or not (json.data is Array):
		return _reject("import: expected a JSON array of stations")
	var out: Array[StationEntry] = []
	var seen: Dictionary = {}
	for item: Variant in json.data as Array:
		if not (item is Dictionary):
			return _reject("import: every station must be an object")
		var d: Dictionary = item as Dictionary
		var s: StationEntry = StationEntry.new()
		s.id = StringName(str(d.get("id", "")))
		var band: Variant = d.get("depth_band", [-300.0, -100.0])
		if not (band is Array) or (band as Array).size() != 2:
			return _reject("import: %s: depth_band must be [deep, shallow]" % s.id)
		s.depth_band = Vector2(float((band as Array)[0]), float((band as Array)[1]))
		s.footprint_m = float(d.get("footprint_m", s.footprint_m))
		s.max_relief_m = float(d.get("max_relief_m", s.max_relief_m))
		for a: Variant in d.get("attractors", []) as Array:
			if not (a is Dictionary):
				return _reject("import: %s: attractors must be objects" % s.id)
			var fa: FeatureAttractor = FeatureAttractor.new()
			fa.feature = StringName(str((a as Dictionary).get("feature", "")))
			fa.max_m = float((a as Dictionary).get("max_m", fa.max_m))
			fa.weight = float((a as Dictionary).get("weight", fa.weight))
			s.attractors.append(fa)
		if seen.has(s.id):
			return _reject("import: duplicate id '%s'" % s.id)
		seen[s.id] = true
		out.append(s)
	var holder: StationList = StationList.new()
	holder.stations = out
	var problems: PackedStringArray = holder.problems()
	if not problems.is_empty():
		return _reject("import: " + "; ".join(problems))
	list.stations = out
	last_error = ""
	return true


## Reads a JSON file and imports it.
func import_file(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return _reject("import: no such file %s" % path)
	return import_json(FileAccess.get_file_as_string(path))


## Problems with the table as it stands (an invalid row or a repeated id); empty when fine.
func problems() -> PackedStringArray:
	return list.problems()


# --- helpers --------------------------------------------------------------------------------------

func _editable() -> bool:
	if source != Source.CUSTOM:
		last_error = "switch to the custom list to edit rows"
		return false
	last_error = ""
	return true


func _in_range(i: int) -> bool:
	return i >= 0 and i < list.stations.size()


func _reject(message: String) -> bool:
	last_error = message
	return false


func _id_taken(id: StringName, except: int) -> bool:
	for k: int in list.stations.size():
		if k != except and list.stations[k].id == id:
			return true
	return false


static func _copies(src: Array[StationEntry]) -> Array[StationEntry]:
	var out: Array[StationEntry] = []
	for s: StationEntry in src:
		out.append(TerrainConfiguration.deep_copy(s) as StationEntry)
	return out
