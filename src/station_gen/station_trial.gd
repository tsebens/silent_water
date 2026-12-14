class_name StationTrial
extends RefCounted
## One generated station on one seed, start to finish as far as it goes today: the recipe, the terrain with the
## recipe's site entry, siting and its tunnels (docs/station_generation.md, steps 1 to 5). The Station Lab and the
## headless seed runs (tools/station_runs.gd) both use it; [StationTrial.Tally] counts many trials.
##
## The station is one site among the dive's placeholder sites: its entry replaces the placeholder with the brief's
## id, or else [member Setup.replace_id], so the map keeps the same number of sites as the game's.
##
## The terrain retries as a dive does (step 2, "the terrain's own retry"): the seed, then seeds derived from it
## ([method DiveTerrain.seed_candidates]), up to [member Setup.terrain_tries]. Most terrain seeds are rejected on the
## game's own placeholder sites too (#2435), so a trial fails at the terrain only when every try is rejected.

## What a trial is run from. Shared, read-only, by every trial of a run.
class Setup:
	extends RefCounted
	var brief: StationBrief
	var rules: StationRecipeRules
	var library: StructureLibrary
	var siting: SitingRules
	## The placeholder site the station takes the place of when none has the brief's id.
	var replace_id: StringName = &"station_d"
	## Terrain seeds tried per trial, as a dive tries them; 1 takes the trial's seed or fails.
	var terrain_tries: int = DiveTerrain.SEED_TRIES

	## The terrain seeds a trial of [param seed_value] tries, in order.
	func terrain_seeds(seed_value: int) -> Array[int]:
		return DiveTerrain.seed_candidates(seed_value).slice(0, clampi(terrain_tries, 1, DiveTerrain.SEED_TRIES))

	## The recipe this setup builds (step 1; pure, so built once per setup).
	func recipe() -> CompoundRecipe:
		return CompoundRecipe.build(brief, rules, library)

	## The dive's station list with this station's entry in place of the placeholder.
	func stations(station_recipe: CompoundRecipe) -> StationList:
		var list: StationList = DiveTerrain.stations().duplicate(true) as StationList
		var entry: StationEntry = station_recipe.site_entry()
		var at: int = -1
		for i: int in range(list.stations.size()):
			if list.stations[i].id == entry.id:
				at = i
		if at < 0:
			for i: int in range(list.stations.size()):
				if list.stations[i].id == replace_id:
					at = i
		if at < 0:
			list.stations.append(entry)
		else:
			list.stations[at] = entry
		return list

	## A key for the terrain this setup asks for on a seed: the same key, the same terrain. Only the site entry
	## reaches the terrain, so tuning siting or anything else past step 2 keeps the key.
	func terrain_key(station_recipe: CompoundRecipe, seed_value: int) -> int:
		var e: StationEntry = station_recipe.site_entry()
		var parts: Array = [seed_value, e.id, e.depth_band, e.footprint_m, e.max_relief_m, e.core_m, e.levels_footprint,
				replace_id, terrain_tries]
		for a: FeatureAttractor in e.attractors:
			parts.append([a.feature, a.max_m, a.weight])
		return hash(parts)


## How far a trial got.
enum Outcome { SITED, TERRAIN_FAILED, NOT_PLACED, RECIPE_INVALID }
const OUTCOME_NAMES: Array[String] = ["sited", "terrain failed", "site not placed", "recipe invalid"]

var seed_value: int = 0
var outcome: Outcome = Outcome.SITED
## Where the terrain stopped and why, when it failed.
var stopped_at: StringName = &""
var reasons: PackedStringArray = PackedStringArray()
## The site the terrain chose (x, z) and its pad level (y).
var site: Vector3 = Vector3.ZERO
## The terrain seed the map is of, and how many terrain seeds were tried (1 when the trial's own seed passed).
var terrain_seed: int = 0
var terrain_tries: int = 0
var recipe: CompoundRecipe
var terrain: TerrainOutput
var result: StationSiter.Result
var terrain_ms: int = 0
var siting_ms: int = 0
## True when the terrain came from the caller's cache.
var terrain_cached: bool = false


## Runs one trial. [param terrain_cache] (terrain key to [TerrainOutput]) is read and filled when given, so a
## caller re-running the same seeds after a siting change skips the terrain.
static func run(setup: Setup, p_seed: int, terrain_cache: Dictionary = {}) -> StationTrial:
	var t: StationTrial = StationTrial.new()
	t.seed_value = p_seed
	t.recipe = setup.recipe()
	if not t.recipe.is_valid():
		t.outcome = Outcome.RECIPE_INVALID
		t.reasons = t.recipe.problems
		return t
	var key: int = setup.terrain_key(t.recipe, p_seed)
	var t0: int = Time.get_ticks_msec()
	if terrain_cache.has(key):
		t.terrain = terrain_cache[key] as TerrainOutput
		t.terrain_cached = true
	else:
		t.terrain = TerrainGenerator.generate_first_viable(DiveTerrain.preset(), setup.stations(t.recipe),
			DiveTerrain.dive_rules(p_seed), setup.terrain_seeds(p_seed), null, false)
		terrain_cache[key] = t.terrain
	t.terrain_ms = Time.get_ticks_msec() - t0
	t._count_tries(setup)
	return t._site(setup)


## Which terrain seed the map is of, and how many were tried to reach it.
func _count_tries(setup: Setup) -> void:
	var seeds: Array[int] = setup.terrain_seeds(seed_value)
	if terrain == null or not terrain.ok:
		terrain_seed = seeds[0]
		terrain_tries = seeds.size()
		return
	var at: int = seeds.find(terrain.seed_value)
	# A map that is none of the tried seeds' (a test's hand-made terrain) counts as the first.
	terrain_seed = seeds[at] if at >= 0 else seeds[0]
	terrain_tries = at + 1 if at >= 0 else 1


## Re-sites this trial's terrain with [param setup]'s siting (the recipe rebuilt, the terrain kept). The setup must
## give the same terrain key, or the result is siting on a terrain made for another site entry.
func resite(setup: Setup) -> StationTrial:
	var t: StationTrial = StationTrial.new()
	t.seed_value = seed_value
	t.recipe = setup.recipe()
	t.terrain = terrain
	t.terrain_cached = true
	t._count_tries(setup)
	if not t.recipe.is_valid():
		t.outcome = Outcome.RECIPE_INVALID
		t.reasons = t.recipe.problems
		return t
	return t._site(setup)


func _site(setup: Setup) -> StationTrial:
	if terrain == null or not terrain.ok:
		outcome = Outcome.TERRAIN_FAILED
		stopped_at = terrain.stopped_at if terrain != null else &"none"
		reasons = terrain.reasons if terrain != null else PackedStringArray()
		return self
	var placed: TerrainPlacement.Placed = terrain.placements.get(recipe.brief.id) as TerrainPlacement.Placed
	if placed == null:
		outcome = Outcome.NOT_PLACED
		return self
	site = Vector3(placed.x, placed.z, placed.y)
	var t0: int = Time.get_ticks_msec()
	result = StationSiter.run(recipe, setup.library, setup.siting, terrain, Vector2(placed.x, placed.z), seed_value)
	siting_ms = Time.get_ticks_msec() - t0
	outcome = Outcome.SITED
	return self


## The ladder rung reached, or -1 when the trial never got to siting.
func rung() -> int:
	return result.rung if result != null else -1


## One line for a report: seed, outcome or rung, times.
func summary() -> String:
	if outcome != Outcome.SITED:
		var why: String = ""
		if outcome == Outcome.TERRAIN_FAILED:
			why = " at %s" % stopped_at
			if terrain_tries > 1:
				why += " on all %d terrain seeds (the first's reasons)" % terrain_tries
		if not reasons.is_empty():
			why += ": %s" % reasons[0]
			if reasons.size() > 1:
				why += " (and %d more)" % (reasons.size() - 1)
		return "seed %d: %s%s" % [seed_value, OUTCOME_NAMES[outcome], why]
	var tried: String = ""
	if terrain_tries > 1:
		tried = " on terrain seed %d (try %d)" % [terrain_seed, terrain_tries]
	var dropped: String = " (%d dropped)" % result.dropped.size() if not result.dropped.is_empty() else ""
	return "seed %d: rung %d (%s)%s, %d structures, %d tunnels%s, terrain %d ms%s, siting %d ms" % [seed_value,
		result.rung, StationSiter.RUNG_NAMES[result.rung], tried, result.program.structures.size(),
		result.program.tunnels.size(), dropped, terrain_ms, " (cached)" if terrain_cached else "", siting_ms]


## Counts over many trials, by step: how many failed where, the rungs siting reached, and why candidates were
## refused.
class Tally:
	extends RefCounted
	var trials: int = 0
	## Outcome name to count.
	var outcomes: Dictionary = {}
	## Where failed terrains stopped, to count.
	var terrain_stops: Dictionary = {}
	## Terrain seeds tried to reach a viable map, to count, over trials whose terrain passed.
	var terrain_tries: Dictionary = {}
	## Rung (0 to 4) to count, over sited trials.
	var rungs: PackedInt32Array = PackedInt32Array([0, 0, 0, 0, 0])
	## Rejection reason to the total over sited trials.
	var rejections: Dictionary = {}
	var attempts: int = 0
	## Tunnels routed, and optional links dropped by why, over sited trials.
	var tunnels: int = 0
	var dropped: Dictionary = {}
	var terrain_ms: int = 0
	var siting_ms: int = 0
	var sited: int = 0

	func add(t: StationTrial) -> void:
		trials += 1
		var name: String = OUTCOME_NAMES[t.outcome]
		outcomes[name] = int(outcomes.get(name, 0)) + 1
		terrain_ms += t.terrain_ms
		if t.outcome == Outcome.TERRAIN_FAILED:
			terrain_stops[String(t.stopped_at)] = int(terrain_stops.get(String(t.stopped_at), 0)) + 1
		elif t.terrain_tries > 0:
			terrain_tries[t.terrain_tries] = int(terrain_tries.get(t.terrain_tries, 0)) + 1
		if t.outcome != Outcome.SITED:
			return
		sited += 1
		siting_ms += t.siting_ms
		rungs[t.result.rung] += 1
		attempts += t.result.attempts
		for r: String in t.result.rejections:
			rejections[r] = int(rejections.get(r, 0)) + int(t.result.rejections[r])
		tunnels += t.result.program.tunnels.size()
		for d: String in t.result.dropped:
			var why: String = d.get_slice(": ", 1)
			dropped[why] = int(dropped.get(why, 0)) + 1

	## Share of sited trials that reached [param rung] (0 to 1).
	func rung_share(rung: int) -> float:
		return float(rungs[rung]) / float(sited) if sited > 0 else 0.0

	## The report, as Markdown lines.
	func lines() -> PackedStringArray:
		var out: PackedStringArray = PackedStringArray()
		out.append("%d seeds: %s" % [trials, _counts(outcomes)])
		if not terrain_stops.is_empty():
			out.append("Terrain stopped at: %s" % _counts(terrain_stops))
		if not terrain_tries.is_empty():
			var keys: Array = terrain_tries.keys()
			keys.sort()
			var parts: PackedStringArray = PackedStringArray()
			for k: Variant in keys:
				parts.append("%d try %d" % [int(k), int(terrain_tries[k])] if int(k) == 1 else "%d tries %d" % [int(k), int(terrain_tries[k])])
			out.append("Terrain seeds tried: %s" % ", ".join(parts))
		if sited > 0:
			var rows: PackedStringArray = PackedStringArray()
			for r: int in range(rungs.size()):
				rows.append("%d %s %d (%.0f%%)" % [r, StationSiter.RUNG_NAMES[r], rungs[r], rung_share(r) * 100.0])
			out.append("Rungs: " + ", ".join(rows))
			out.append("Mean attempts %.1f, mean siting %d ms, mean terrain %d ms" % [float(attempts) / sited,
				siting_ms / sited, terrain_ms / maxi(trials, 1)])
			out.append("Rejections: %s" % _counts(rejections))
			out.append("Tunnels: %d routed%s" % [tunnels, "" if dropped.is_empty() else ", optional links dropped: " + _counts(dropped)])
		return out

	static func _counts(d: Dictionary) -> String:
		var keys: Array = d.keys()
		keys.sort_custom(func(a: Variant, b: Variant) -> bool: return int(d[a]) > int(d[b]))
		var parts: PackedStringArray = PackedStringArray()
		for k: Variant in keys:
			parts.append("%s %d" % [k, int(d[k])])
		return ", ".join(parts)
