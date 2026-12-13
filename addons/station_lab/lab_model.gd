@tool
class_name StationLabModel
extends Node
## The Station Lab's state and runs: a brief, the recipe rules, the library and siting rules, and a range of seeds.
## [method run] makes a trial per seed, generating terrain on worker threads for seeds not in the terrain cache;
## [method resite] re-sites the trials it has on their cached terrain (well under a second each), which is what
## tuning siting needs. The cache is keyed by [method StationTrial.Setup.terrain_key], so a change that reaches the
## terrain (the crew, the rules' footprint) generates afresh.
##
## A Node only so worker results come back through call_deferred; the panel adds it to the tree. Tests can call
## [method run_blocking].

signal run_started
## A seed's trial arrived (or was re-sited).
signal trial_ready(index: int)
signal run_finished

const LIBRARY_PATH: String = "res://assets/station_gen/library.tres"
const SITING_PATH: String = "res://assets/station_gen/siting.tres"
const RULES_DIR: String = "res://assets/station_gen/rules/"
const MAX_SEEDS: int = 12

var brief: StationBrief = StationBrief.new()
var rules: StationRecipeRules
var library: StructureLibrary
var siting: SitingRules
var first_seed: int = 31
var seed_count: int = 6
var threads: int = 4
## One per seed in the range, in order; null until its trial arrives.
var trials: Array[StationTrial] = []
## Terrain key to [TerrainOutput].
var cache: Dictionary = {}

var _ticket: int = 0
var _pending: int = 0
var _workers: Array[Thread] = []


func _init() -> void:
	brief.id = &"station_lab"
	brief.station_class = &"research"
	brief.crew = 10
	library = load(LIBRARY_PATH) as StructureLibrary
	siting = load(SITING_PATH) as SitingRules
	rules = load(RULES_DIR + "research.tres") as StationRecipeRules


func _exit_tree() -> void:
	_join()


## Rules files the Lab can pick from.
static func rules_files() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for f: String in DirAccess.get_files_at(RULES_DIR):
		if f.ends_with(".tres"):
			out.append(RULES_DIR + f)
	return out


func setup() -> StationTrial.Setup:
	var s: StationTrial.Setup = StationTrial.Setup.new()
	s.brief = brief.duplicate() as StationBrief
	s.rules = rules
	s.library = library
	s.siting = siting
	if rules != null:
		s.brief.station_class = rules.station_class
	return s


func seeds() -> Array[int]:
	var out: Array[int] = []
	for k: int in range(clampi(seed_count, 1, MAX_SEEDS)):
		out.append(first_seed + k)
	return out


func is_busy() -> bool:
	return _pending > 0


## Makes a trial per seed: cached terrain at once, the rest on worker threads. Supersedes a run in flight.
func run() -> void:
	_join()
	_ticket += 1
	var ticket: int = _ticket
	var s: StationTrial.Setup = setup()
	var recipe: CompoundRecipe = s.recipe()
	var list: Array[int] = seeds()
	trials.clear()
	trials.resize(list.size())
	run_started.emit()
	var missing: Array[int] = []
	for i: int in range(list.size()):
		if recipe.is_valid() and cache.has(s.terrain_key(recipe, list[i])):
			trials[i] = StationTrial.run(s, list[i], cache)
			trial_ready.emit(i)
		else:
			missing.append(i)
	_pending = missing.size()
	if _pending == 0:
		run_finished.emit()
		return
	var next: Array[int] = [0]
	var lock: Mutex = Mutex.new()
	for k: int in range(mini(threads, missing.size())):
		var th: Thread = Thread.new()
		th.start(_work.bind(ticket, s, list, missing, next, lock))
		_workers.append(th)


## Re-sites every trial that has terrain, on the calling thread, with the current siting rules and recipe.
func resite() -> void:
	var s: StationTrial.Setup = setup()
	for i: int in range(trials.size()):
		var t: StationTrial = trials[i]
		if t == null or t.terrain == null:
			continue
		if s.terrain_key(s.recipe(), t.seed_value) != s.terrain_key(t.recipe, t.seed_value):
			continue
		trials[i] = t.resite(s)
		trial_ready.emit(i)


## Saves a terrain slice of every sited trial under [param dir] (M32.10): the fixed sites the unit tests site on.
## A line per trial: the path written, or why not (starting "error: "). Nothing while a run is in flight.
func save_slices(dir: String = TerrainSlice.DIR) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	if is_busy():
		out.append("error: wait for the run to finish")
		return out
	var s: StationTrial.Setup = setup()
	for t: StationTrial in trials:
		if t != null and t.outcome == StationTrial.Outcome.SITED:
			out.append(TerrainSlice.save(t, s, dir))
	if out.is_empty():
		out.append("error: no sited seed to save")
	return out


## Runs every seed on the calling thread. For tests and tools.
func run_blocking() -> void:
	_join()
	var s: StationTrial.Setup = setup()
	var list: Array[int] = seeds()
	trials.clear()
	for sd: int in list:
		trials.append(StationTrial.run(s, sd, cache))
	run_finished.emit()


## The counts over the trials that have arrived.
func tally() -> StationTrial.Tally:
	var t: StationTrial.Tally = StationTrial.Tally.new()
	for tr: StationTrial in trials:
		if tr != null:
			t.add(tr)
	return t


func _work(ticket: int, s: StationTrial.Setup, list: Array[int], missing: Array[int], next: Array[int], lock: Mutex) -> void:
	while true:
		lock.lock()
		var k: int = next[0]
		next[0] += 1
		lock.unlock()
		if k >= missing.size() or ticket != _ticket:
			return
		var local: Dictionary = {}
		var t: StationTrial = StationTrial.run(s, list[missing[k]], local)
		_deliver.call_deferred(ticket, missing[k], t, local)


func _deliver(ticket: int, index: int, t: StationTrial, local: Dictionary) -> void:
	if ticket != _ticket:
		return
	cache.merge(local, true)
	trials[index] = t
	_pending -= 1
	trial_ready.emit(index)
	if _pending == 0:
		run_finished.emit()


func _join() -> void:
	_ticket += 1
	for th: Thread in _workers:
		if th.is_started():
			th.wait_to_finish()
	_workers.clear()
	_pending = 0
