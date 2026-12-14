class_name TerrainGenerator
extends RefCounted
## The terrain stages in order, behind one call: landforms, early gate, macro erosion, shallow gate, feature fields, landform classes, biomes, start and
## territory, placement, late gate, rock formations, network layout. Resources and a seed in, a [TerrainOutput] out;
## no scene tree, no autoload.
## The same inputs give the same output. A failed gate stops the run and the output says which and why;
## [method generate_first_viable] tries a list of seeds in turn.
## [param on_stage] (optional) is called with each stage's name as it finishes, in order, then once with
## [code]&"done"[/code] when the run ends (viable or rejected). See [TerrainJob].

static func generate(preset: MapPreset, stations: StationList, rules: TerrainRules, seed_value: int,
		network_tuning: NetworkTuning = null, with_network: bool = true, on_stage: Callable = Callable()) -> TerrainOutput:
	var out: TerrainOutput = TerrainOutput.new()
	out.seed_value = seed_value
	var t0: int = Time.get_ticks_msec()
	var t: int = t0

	var forms: TerrainLandforms.Result = TerrainLandforms.build(preset, rules, stations, seed_value)
	t = _mark(out, &"landforms", t)
	_report(on_stage, &"landforms")
	out.height = forms.height
	out.log.append_array(forms.log)

	out.early_verdict = TerrainEarlyGate.check(forms.height, preset, rules, stations)
	t = _mark(out, &"early_gate", t)
	_report(on_stage, &"early_gate")
	out.log.append_array(out.early_verdict.log)
	if not out.early_verdict.ok:
		return _stop(out, &"early_gate", out.early_verdict.reasons, t0, on_stage)

	var eroded: MacroErosion.Result = MacroErosion.run(forms, preset, rules, seed_value)
	t = _mark(out, &"erosion", t)
	_report(on_stage, &"erosion")
	out.height = eroded.height
	out.sediment = eroded.sediment
	out.accumulation = eroded.accumulation
	out.log.append_array(eroded.log)

	var shallow: ShallowGate.Result = ShallowGate.check(eroded.height, rules.shallow)
	t = _mark(out, &"shallow", t)
	_report(on_stage, &"shallow")
	out.log.append_array(shallow.log)
	if not shallow.ok:
		return _stop(out, &"shallow", shallow.reasons, t0, on_stage)
	var surface: TerrainGrid = eroded.height

	var feat: TerrainFeatures.Result = TerrainFeatures.run(surface, forms.forms, preset, rules, seed_value)
	t = _mark(out, &"features", t)
	_report(on_stage, &"features")
	out.features = feat.fields
	out.vents = feat.vents
	out.log.append_array(feat.log)

	var classes: LandformClasses.Result = LandformClasses.run(surface, rules.landform_class)
	t = _mark(out, &"landform_classes", t)
	_report(on_stage, &"landform_classes")
	out.landform_classes = classes.classes
	out.log.append_array(classes.log)

	var biomes: BiomeMap.Result = BiomeMap.run(surface, eroded.sediment, feat.fields[&"vent"], classes.classes,
			BiomeMap.load_defs(), seed_value)
	t = _mark(out, &"biomes", t)
	_report(on_stage, &"biomes")
	out.biome_map = biomes
	out.log.append_array(biomes.log)

	var terr: TerrainTerritory.Result = TerrainTerritory.run(surface, rules, seed_value)
	t = _mark(out, &"territory", t)
	_report(on_stage, &"territory")
	out.start = terr.start
	out.apex_seed = terr.apex_seed
	out.territory = terr.territory
	out.territory_cells = terr.cell_count
	out.log.append_array(terr.log)

	var placed: TerrainPlacement.Result = TerrainPlacement.run(surface, preset, rules, stations, feat.fields,
			terr.territory, seed_value)
	t = _mark(out, &"placement", t)
	_report(on_stage, &"placement")
	out.placements = placed.by_id
	for id: StringName in placed.by_id:
		out.pad_levels[id] = (placed.by_id[id] as TerrainPlacement.Placed).y
	out.log.append_array(placed.log)

	out.late_verdict = TerrainLateGate.check(surface, preset, rules, stations, placed, terr, feat.fields)
	t = _mark(out, &"late_gate", t)
	_report(on_stage, &"late_gate")
	out.log.append_array(out.late_verdict.log)
	if not out.late_verdict.ok:
		return _stop(out, &"late_gate", out.late_verdict.reasons, t0, on_stage)

	var found: RockFormations.Result = RockFormations.find(surface, forms.forms, feat.fields, placed.by_id,
			rules.formation, seed_value)
	t = _mark(out, &"formations", t)
	_report(on_stage, &"formations")
	out.formations = found.formations
	out.log.append_array(found.log)

	# The seabed cut back to the rock: everything after (the network, and from the output the detail tiles, collision
	# and decoration) stands on the cut ground.
	var cut: RockCut.Result = RockCut.run(found.formations, surface, rules.formation)
	for k: int in found.formations.size():
		found.formations[k].cut = cut.profiles[k]
	surface = cut.height
	out.uncut_cells = cut.uncut_cells
	out.uncut_heights = cut.uncut_heights
	out.height = surface
	t = _mark(out, &"rock_cut", t)
	_report(on_stage, &"rock_cut")
	out.log.append_array(cut.log)

	if with_network:
		var sites: Array[TerrainPlacement.Placed] = []
		for id: StringName in placed.by_id:
			sites.append(placed.by_id[id])
		var net_tuning: NetworkTuning = network_tuning if network_tuning != null else NetworkTuning.new()
		out.network = NetworkStage.run(sites, surface, feat.fields, net_tuning, seed_value)
		t = _mark(out, &"network", t)
		_report(on_stage, &"network")
		out.log.append("network: %d junctions, %d lines" % [out.network.junctions.size(), out.network.lines.size()])
	out.ok = true
	_report(on_stage, &"done")
	out.timings_ms[&"total"] = Time.get_ticks_msec() - t0
	out.log.append("terrain: seed %d viable, %d ms" % [seed_value, out.timings_ms[&"total"]])
	return out


## Runs [method generate] on each of [param seeds] in turn and returns the first viable output; if none is, the
## first seed's (rejected) output. [member TerrainOutput.seed_value] says which seed the output is of.
## [param on_attempt] (optional) is called with the attempt's index before each run after the first, so a progress
## display can start over.
static func generate_first_viable(preset: MapPreset, stations: StationList, rules: TerrainRules, seeds: Array[int],
		network_tuning: NetworkTuning = null, with_network: bool = true, on_stage: Callable = Callable(),
		on_attempt: Callable = Callable()) -> TerrainOutput:
	var first: TerrainOutput = null
	var tried: PackedStringArray = PackedStringArray()
	for k: int in range(seeds.size()):
		if k > 0 and on_attempt.is_valid():
			on_attempt.call(k)
		var out: TerrainOutput = generate(preset, stations, rules, seeds[k], network_tuning, with_network, on_stage)
		if out.ok:
			if k > 0:
				out.log.append("terrain: seed %d used after %s" % [seeds[k], "; ".join(tried)])
			return out
		tried.append("seed %d rejected at the %s" % [seeds[k], out.stopped_at])
		if first == null:
			first = out
	if first != null and seeds.size() > 1:
		first.log.append("terrain: no viable seed in %d tries (%s)" % [seeds.size(), "; ".join(tried)])
	return first


## Tell the progress callback that [param stage] finished; [code]&"done"[/code] closes the run, rejected or not.
## The callback runs on whichever thread generates, so it must be thread-safe.
static func _report(on_stage: Callable, stage: StringName) -> void:
	if on_stage.is_valid():
		on_stage.call(stage)


static func _mark(out: TerrainOutput, stage: StringName, since: int) -> int:
	var now: int = Time.get_ticks_msec()
	out.timings_ms[stage] = now - since
	return now


static func _stop(out: TerrainOutput, stage: StringName, reasons: PackedStringArray, t0: int,
		on_stage: Callable = Callable()) -> TerrainOutput:
	out.ok = false
	out.stopped_at = stage
	out.reasons = reasons
	out.timings_ms[&"total"] = Time.get_ticks_msec() - t0
	out.log.append("terrain: seed %d rejected at the %s, %d ms" % [out.seed_value, stage, out.timings_ms[&"total"]])
	_report(on_stage, &"done")
	return out
