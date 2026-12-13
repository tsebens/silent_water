class_name TerrainSlice
extends Resource
## A saved piece of real generated terrain round a station's site (M32.10, #2346): the macro height field and every
## feature field over a window round the site, with the brief and rules the station was sited from. The unit tests
## site the station again on each slice saved under [constant DIR], with no terrain generation, and check it reaches
## the ladder rung pinned when it was saved (docs/station_generation.md, "Station Lab").
##
## A slice keeps the whole map's grid size and stores only the window's cells, so a world position samples exactly
## as it did on the terrain it was cut from: siting on a slice is byte-identical to siting on the full terrain while
## siting never samples outside the window. [method save] checks both before it writes.

const DIR: String = "res://tests/fixtures/station_sites"
## Metres kept beyond the site's footprint radius: room for the dock's approach, the edge look past a structure and
## a structure's half-size beyond its centre.
const MARGIN_M: float = 60.0

## The seed the terrain was generated with; siting uses it too.
@export var seed_value: int = 0
## [constant TerrainCache.GENERATOR_VERSION] when it was saved: a newer generator makes other terrain from the seed.
@export var generator_version: int = 0
@export var brief: StationBrief
@export var rules: StationRecipeRules
## The site the terrain chose: world x and z.
@export var site: Vector2 = Vector2.ZERO
## The site's pad level.
@export var site_y: float = 0.0
@export var nx: int = 0
@export var nz: int = 0
@export var cell_m: float = 10.0
## The stored cells: columns [code]position.x[/code] onward, rows [code]position.y[/code] onward.
@export var window: Rect2i = Rect2i()
@export var height: PackedFloat32Array = PackedFloat32Array()
@export var features: Dictionary[StringName, PackedFloat32Array] = {}
## The ladder rung siting reached when the slice was saved (pinned; re-pin with tools/station_runs.gd).
@export var rung: int = 0
## The trial's line when saved, for the reader.
@export var summary: String = ""


## A [TerrainGrid] with the whole map's size that holds only a window of its cells. [TerrainGrid.sample] reads
## cells through [method get_cell], so sampling is the full grid's to the bit inside the window. A read outside it
## counts a miss and returns the nearest cell in the window.
class Grid:
	extends TerrainGrid
	var window: Rect2i
	var cells: PackedFloat32Array
	var misses: int = 0

	func get_cell(i: int, j: int) -> float:
		var li: int = i - window.position.x
		var lj: int = j - window.position.y
		if li < 0 or lj < 0 or li >= window.size.x or lj >= window.size.y:
			misses += 1
			li = clampi(li, 0, window.size.x - 1)
			lj = clampi(lj, 0, window.size.y - 1)
		return cells[lj * window.size.x + li]

	func set_cell(_i: int, _j: int, _v: float) -> void:
		push_error("a terrain slice is read-only")


## What siting on a slice gave.
class Siting:
	extends RefCounted
	var result: StationSiter.Result
	## Reads outside the window, over every grid; more than none means the slice is too small to trust.
	var misses: int = 0


## Cuts the slice for a sited [param trial] of [param setup]: the window covers the site's footprint radius plus
## [param margin_m].
static func cut(trial: StationTrial, setup: StationTrial.Setup, margin_m: float = MARGIN_M) -> TerrainSlice:
	var s: TerrainSlice = TerrainSlice.new()
	s.seed_value = trial.seed_value
	s.generator_version = TerrainCache.GENERATOR_VERSION
	s.brief = trial.recipe.brief.duplicate() as StationBrief
	s.rules = setup.rules
	s.site = Vector2(trial.site.x, trial.site.y)
	s.site_y = trial.site.z
	var h: TerrainGrid = trial.terrain.height
	s.nx = h.nx
	s.nz = h.nz
	s.cell_m = h.cell_m
	var reach: float = trial.recipe.footprint_m + margin_m
	var lo: Vector2i = h.world_to_cell(s.site.x - reach, s.site.y - reach)
	var hi: Vector2i = h.world_to_cell(s.site.x + reach, s.site.y + reach)
	s.window = Rect2i(lo, hi - lo + Vector2i.ONE)
	s.height = _window_of(h, s.window)
	for k: Variant in trial.terrain.features:
		var g: TerrainGrid = trial.terrain.features[k] as TerrainGrid
		if g != null and g.nx == h.nx and g.nz == h.nz:
			s.features[StringName(k)] = _window_of(g, s.window)
	s.rung = trial.rung()
	s.summary = trial.summary()
	return s


static func _window_of(g: TerrainGrid, w: Rect2i) -> PackedFloat32Array:
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(w.size.x * w.size.y)
	for j: int in range(w.size.y):
		for i: int in range(w.size.x):
			out[j * w.size.x + i] = g.get_cell(w.position.x + i, w.position.y + j)
	return out


## The slice as terrain output: the height and feature fields, as [TerrainSlice.Grid]s.
func terrain() -> TerrainOutput:
	var out: TerrainOutput = TerrainOutput.new()
	out.ok = true
	out.seed_value = seed_value
	out.height = _grid(height)
	for k: StringName in features:
		out.features[k] = _grid(features[k])
	return out


func _grid(cells: PackedFloat32Array) -> Grid:
	var g: Grid = Grid.new()
	g.nx = nx
	g.nz = nz
	g.cell_m = cell_m
	g.window = window
	g.cells = cells
	return g


## Sites the station on the slice with [param library] and [param siting], from the brief and rules it was saved with.
func site_station(library: StructureLibrary, siting: SitingRules) -> Siting:
	var t: TerrainOutput = terrain()
	var out: Siting = Siting.new()
	var recipe: CompoundRecipe = CompoundRecipe.build(brief, rules, library)
	out.result = StationSiter.run(recipe, library, siting, t, site, seed_value)
	out.misses = (t.height as Grid).misses
	for k: StringName in t.features:
		out.misses += (t.features[k] as Grid).misses
	return out


## What is wrong with saving this slice of [param trial]: siting on it must read only inside the window and give
## the trial's program, byte for byte. Empty when it can be saved.
func problems(trial: StationTrial, setup: StationTrial.Setup) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	if trial.outcome != StationTrial.Outcome.SITED:
		out.append("seed %d was not sited" % trial.seed_value)
		return out
	var again: Siting = site_station(setup.library, setup.siting)
	if again.misses > 0:
		out.append("siting read %d cells outside the window; widen the margin" % again.misses)
	if again.result.program.to_bytes() != trial.result.program.to_bytes():
		out.append("siting on the slice gives another program than on the full terrain")
	return out


## The file name for a slice of seed [param seed_value] of [param brief]: class and seed.
static func file_name(slice_brief: StationBrief, slice_seed: int) -> String:
	return "%s_seed%d.tres" % [slice_brief.station_class, slice_seed]


## Cuts, checks and writes the slice of [param trial] under [param dir]. Returns the path written, or the problems
## that stopped it, each starting "error: ".
static func save(trial: StationTrial, setup: StationTrial.Setup, dir: String = DIR) -> String:
	if trial.outcome != StationTrial.Outcome.SITED:
		return "error: seed %d was not sited (%s)" % [trial.seed_value, trial.summary()]
	var s: TerrainSlice = cut(trial, setup)
	var bad: PackedStringArray = s.problems(trial, setup)
	if not bad.is_empty():
		return "error: seed %d: %s" % [trial.seed_value, "; ".join(bad)]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var path: String = dir.path_join(file_name(s.brief, s.seed_value))
	var err: Error = ResourceSaver.save(s, path)
	if err != OK:
		return "error: seed %d: cannot write %s (%s)" % [trial.seed_value, path, error_string(err)]
	return path


## Every slice saved under [param dir], by file name.
static func load_all(dir: String = DIR) -> Array[TerrainSlice]:
	var out: Array[TerrainSlice] = []
	var files: PackedStringArray = DirAccess.get_files_at(dir)
	files.sort()
	for f: String in files:
		if f.ends_with(".tres"):
			var s: TerrainSlice = load(dir.path_join(f)) as TerrainSlice
			if s != null:
				out.append(s)
	return out
