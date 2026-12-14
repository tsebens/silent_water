@tool
class_name TerrainLabRunModel
extends Node
## Runs the terrain generator for the Terrain Lab, in the editor process, one stage at a time. Each stage's output
## is cached under a hash of its input Resources, the sub-seed and the stages it reads, so editing a feature rule
## reruns features onward and a landform edit reruns the macro stage. A run goes on a worker thread; the previous
## output stays and is marked stale until the new one arrives. Starting a run while one is in flight replaces it:
## the old result is discarded. Needs no autoload and no game scene.
##
## A Node only so the worker's result can be handed back through call_deferred; add it to the tree (the panel does).

signal run_started
## The newest run's output arrived (it replaces [member output]).
signal run_finished(result: TerrainOutput)

## Stages in the order they run.
const STAGES: Array[StringName] = [&"landforms", &"early_gate", &"erosion", &"shallow", &"features", &"territory", &"placement", &"late_gate", &"formations", &"rock_cut", &"network"]

var config: TerrainLabConfigModel
var cache: TerrainLabStageCache = TerrainLabStageCache.new()
## The newest delivered output; kept while a newer run is in flight.
var output: TerrainOutput = null
## The configuration [member output] was generated from (the run's snapshot of the inputs).
var output_config: TerrainConfiguration = null
## True from the moment a run starts until its output is delivered (and before any run).
var stale: bool = true
## Stages recomputed (not served from the cache) by the newest delivered run, in order.
var last_computed: Array[StringName] = []
## Stage to the number of times it has been computed since this model was made.
var compute_counts: Dictionary = {}

var _ticket: int = 0
var _threads: Dictionary = {}
var _stage_ms: Dictionary = {}
var _count_mutex: Mutex = Mutex.new()


func _init(config_model: TerrainLabConfigModel = null) -> void:
	config = config_model if config_model != null else TerrainLabConfigModel.new()


func _exit_tree() -> void:
	join_all()


## True while a run's thread has not been delivered or discarded yet.
func is_busy() -> bool:
	return not _threads.is_empty()


## Per-stage rows for the results panel: stage, milliseconds and "fresh" or "stale". A stage that has not run
## yet has -1 ms. Everything is stale while a run is in flight or after the inputs changed under a finished run.
func stage_status() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for s: StringName in STAGES:
		rows.append({"stage": s, "ms": _stage_ms.get(s, -1), "state": "stale" if stale or not _stage_ms.has(s) else "fresh"})
	return rows


## Starts a run on a worker thread from a snapshot of the current inputs. Returns its ticket.
func start_run() -> int:
	_ticket += 1
	stale = true
	var snap: TerrainConfiguration = config.snapshot()
	var t: Thread = Thread.new()
	_threads[_ticket] = t
	t.start(_work.bind(_ticket, snap))
	run_started.emit()
	return _ticket


## Randomizes the seed and starts a run.
func randomize_and_run(rng: RandomNumberGenerator = null) -> int:
	config.seed_model.randomize_seed(rng)
	return start_run()


## Runs on the calling thread and delivers at once (superseding any run in flight). For tests and tools.
func run_blocking() -> TerrainOutput:
	_ticket += 1
	var ticket: int = _ticket
	stale = true
	var snap: TerrainConfiguration = config.snapshot()
	var res: Dictionary = compute(snap)
	res["config"] = snap
	_accept(ticket, res)
	return output


## Waits for every worker thread to end, delivering nothing further.
func join_all() -> void:
	for t: Variant in _threads.values():
		(t as Thread).wait_to_finish()
	_threads.clear()


func _work(ticket: int, snap: TerrainConfiguration) -> void:
	var res: Dictionary = compute(snap)
	res["config"] = snap
	_deliver.call_deferred(ticket, res)


func _deliver(ticket: int, res: Dictionary) -> void:
	var t: Thread = _threads.get(ticket) as Thread
	if t != null:
		t.wait_to_finish()
		_threads.erase(ticket)
	_accept(ticket, res)


func _accept(ticket: int, res: Dictionary) -> void:
	if ticket != _ticket:
		return
	output = res["output"] as TerrainOutput
	output_config = res.get("config") as TerrainConfiguration
	_stage_ms = res["ms"] as Dictionary
	last_computed.assign(res["computed"] as Array)
	stale = false
	run_finished.emit(output)


## Runs the stages over `cfg` through the cache. Returns {output, ms, computed}. Thread-safe.
func compute(cfg: TerrainConfiguration) -> Dictionary:
	var preset: MapPreset = cfg.preset
	var rules: TerrainRules = cfg.rules
	var stations: StationList = cfg.stations
	var seed_value: int = cfg.seed_value
	var out: TerrainOutput = TerrainOutput.new()
	out.seed_value = seed_value
	var ms: Dictionary = {}
	var computed: Array[StringName] = []
	var h: Callable = TerrainLabStageCache.hash_resource
	var k_preset: int = h.call(preset)
	var k_stations: int = h.call(stations)
	var k_gate: int = h.call(rules.gate)

	# Landforms.
	var k_forms: int = TerrainLabStageCache.combine([k_preset, h.call(rules.landform), k_stations, seed_value])
	var forms: TerrainLandforms.Result = _stage(&"landforms", k_forms, ms, computed, func() -> Variant:
		return TerrainLandforms.build(preset, rules, stations, seed_value)) as TerrainLandforms.Result
	out.height = forms.height
	out.log.append_array(forms.log)

	# Early gate.
	var k_early: int = TerrainLabStageCache.combine([k_forms, k_preset, k_gate, k_stations])
	var early: TerrainEarlyGate.Verdict = _stage(&"early_gate", k_early, ms, computed, func() -> Variant:
		return TerrainEarlyGate.check(forms.height, preset, rules, stations)) as TerrainEarlyGate.Verdict
	out.early_verdict = early
	out.log.append_array(early.log)
	if not early.ok:
		return _stopped(out, &"early_gate", early.reasons, ms, computed)

	# Macro erosion.
	var k_eros: int = TerrainLabStageCache.combine([k_forms, k_preset, h.call(rules.erosion), seed_value])
	var eroded: MacroErosion.Result = _stage(&"erosion", k_eros, ms, computed, func() -> Variant:
		return MacroErosion.run(forms, preset, rules, seed_value)) as MacroErosion.Result
	out.height = eroded.height
	out.sediment = eroded.sediment
	out.accumulation = eroded.accumulation
	out.log.append_array(eroded.log)

	# The shallow gate.
	var k_shal: int = TerrainLabStageCache.combine([k_eros, h.call(rules.shallow)])
	var shallow: ShallowGate.Result = _stage(&"shallow", k_shal, ms, computed, func() -> Variant:
		return ShallowGate.check(eroded.height, rules.shallow)) as ShallowGate.Result
	out.log.append_array(shallow.log)
	if not shallow.ok:
		return _stopped(out, &"shallow", shallow.reasons, ms, computed)
	var surface: TerrainGrid = eroded.height

	# Features.
	var k_feat: int = TerrainLabStageCache.combine([k_shal, k_forms, k_preset, h.call(rules.feature), seed_value])
	var feat: TerrainFeatures.Result = _stage(&"features", k_feat, ms, computed, func() -> Variant:
		return TerrainFeatures.run(surface, forms.forms, preset, rules, seed_value)) as TerrainFeatures.Result
	out.features = feat.fields
	out.vents = feat.vents
	out.log.append_array(feat.log)

	# Start and territory.
	var k_terr: int = TerrainLabStageCache.combine([k_shal, h.call(rules.layout), seed_value])
	var terr: TerrainTerritory.Result = _stage(&"territory", k_terr, ms, computed, func() -> Variant:
		return TerrainTerritory.run(surface, rules, seed_value)) as TerrainTerritory.Result
	out.start = terr.start
	out.apex_seed = terr.apex_seed
	out.territory = terr.territory
	out.territory_cells = terr.cell_count
	out.log.append_array(terr.log)

	# Placement.
	var k_place: int = TerrainLabStageCache.combine([k_shal, k_feat, k_terr, k_preset, k_gate, k_stations, seed_value])
	var placed: TerrainPlacement.Result = _stage(&"placement", k_place, ms, computed, func() -> Variant:
		return TerrainPlacement.run(surface, preset, rules, stations, feat.fields, terr.territory, seed_value)
		) as TerrainPlacement.Result
	out.placements = placed.by_id
	for id: StringName in placed.by_id:
		out.pad_levels[id] = (placed.by_id[id] as TerrainPlacement.Placed).y
	out.log.append_array(placed.log)

	# Late gate.
	var k_late: int = TerrainLabStageCache.combine([k_place, k_terr])
	var late: TerrainLateGate.Verdict = _stage(&"late_gate", k_late, ms, computed, func() -> Variant:
		return TerrainLateGate.check(surface, preset, rules, stations, placed, terr, feat.fields)
		) as TerrainLateGate.Verdict
	out.late_verdict = late
	out.log.append_array(late.log)
	if not late.ok:
		return _stopped(out, &"late_gate", late.reasons, ms, computed)

	# Rock formations: the cliff faces that carry a carved formation (M36).
	var k_formations: int = TerrainLabStageCache.combine([k_place, k_forms, k_feat, h.call(rules.formation), seed_value])
	var found: RockFormations.Result = _stage(&"formations", k_formations, ms, computed, func() -> Variant:
		return RockFormations.find(surface, forms.forms, feat.fields, placed.by_id, rules.formation, seed_value)
		) as RockFormations.Result
	out.formations = found.formations
	out.log.append_array(found.log)

	# The seabed cut back to the rock (M36.3). Its profiles go onto the output's formations; the cut ground is the
	# output's height and what the network is routed over.
	var k_cut: int = TerrainLabStageCache.combine([k_formations, k_shal])
	var cut: RockCut.Result = _stage(&"rock_cut", k_cut, ms, computed, func() -> Variant:
		return RockCut.run(found.formations, surface, rules.formation)) as RockCut.Result
	for k: int in found.formations.size():
		found.formations[k].cut = cut.profiles[k]
	surface = cut.height
	out.uncut_cells = cut.uncut_cells
	out.uncut_heights = cut.uncut_heights
	out.height = surface
	out.log.append_array(cut.log)

	# Network layout: its own cached stage, so a tuning edit reruns nothing else.
	var net_tuning: NetworkTuning = cfg.network if cfg.network != null else NetworkTuning.new()
	var k_net: int = TerrainLabStageCache.combine([k_place, k_feat, k_cut, h.call(net_tuning), seed_value])
	out.network = _stage(&"network", k_net, ms, computed, func() -> Variant:
		var sites: Array[TerrainPlacement.Placed] = []
		for id: StringName in placed.by_id:
			sites.append(placed.by_id[id])
		return NetworkStage.run(sites, surface, feat.fields, net_tuning, seed_value)) as NetworkRecord
	out.log.append("network: %d junctions, %d lines" % [out.network.junctions.size(), out.network.lines.size()])
	out.ok = true
	out.timings_ms = ms.duplicate()
	var total: int = 0
	for s: StringName in ms:
		total += ms[s] as int
	out.timings_ms[&"total"] = total
	out.log.append("terrain: seed %d viable, %d ms" % [seed_value, total])
	return {"output": out, "ms": ms, "computed": computed}


func _stage(stage: StringName, key: int, ms: Dictionary, computed: Array[StringName], body: Callable) -> Variant:
	var hit: Variant = cache.lookup(stage, key)
	if hit != null:
		ms[stage] = cache.cached_ms(stage, key)
		return hit
	var t0: int = Time.get_ticks_msec()
	var value: Variant = body.call()
	var took: int = Time.get_ticks_msec() - t0
	cache.store(stage, key, value, took)
	ms[stage] = took
	computed.append(stage)
	_count_mutex.lock()
	compute_counts[stage] = (compute_counts.get(stage, 0) as int) + 1
	_count_mutex.unlock()
	return value


func _stopped(out: TerrainOutput, stage: StringName, reasons: PackedStringArray, ms: Dictionary,
		computed: Array[StringName]) -> Dictionary:
	out.ok = false
	out.stopped_at = stage
	out.reasons = reasons
	out.timings_ms = ms.duplicate()
	out.log.append("terrain: seed %d rejected at the %s" % [out.seed_value, stage])
	return {"output": out, "ms": ms, "computed": computed}
