extends SceneTree
## Headless seed runs for generated stations (docs/station_generation.md, "Station Lab"): many seeds through the
## recipe, the terrain and siting, counting failures by step and the ladder rungs reached.
##   godot --headless --path . --script tools/station_runs.gd -- [--seeds=1-40 | --seeds=11,31,32]
##       [--rules=res://assets/station_gen/rules/research.tres] [--crew=10] [--class=research] [--mission=investigate]
##       [--threads=4] [--out=build/station_runs.md] [--quiet]
## Defaults: seeds 1 to 20, the research rules, a crew of ten, four threads. Terrain takes about 6 s a seed.

const LIBRARY_PATH: String = "res://assets/station_gen/library.tres"
const SITING_PATH: String = "res://assets/station_gen/siting.tres"


func _init() -> void:
	var seeds: Array[int] = []
	var rules_path: String = "res://assets/station_gen/rules/research.tres"
	var brief: StationBrief = StationBrief.new()
	brief.id = &"station_lab"
	brief.station_class = &"research"
	brief.crew = 10
	var threads: int = 4
	var out_path: String = ""
	var quiet: bool = false
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--seeds="):
			seeds = parse_seeds(a.trim_prefix("--seeds="))
		elif a.begins_with("--rules="):
			rules_path = a.trim_prefix("--rules=")
		elif a.begins_with("--crew="):
			brief.crew = int(a.trim_prefix("--crew="))
		elif a.begins_with("--class="):
			brief.station_class = StringName(a.trim_prefix("--class="))
		elif a.begins_with("--mission="):
			brief.mission = StringName(a.trim_prefix("--mission="))
		elif a.begins_with("--threads="):
			threads = maxi(1, int(a.trim_prefix("--threads=")))
		elif a.begins_with("--out="):
			out_path = a.trim_prefix("--out=")
		elif a == "--quiet":
			quiet = true
	if seeds.is_empty():
		seeds = parse_seeds("1-20")
	var setup: StationTrial.Setup = StationTrial.Setup.new()
	setup.brief = brief
	setup.rules = load(rules_path) as StationRecipeRules
	setup.library = load(LIBRARY_PATH) as StructureLibrary
	setup.siting = load(SITING_PATH) as SitingRules
	if setup.rules == null or setup.library == null or setup.siting == null:
		push_error("cannot load the rules, library or siting rules")
		quit(1)
		return
	var t0: int = Time.get_ticks_msec()
	var trials: Array[StationTrial] = run_all(setup, seeds, threads)
	var tally: StationTrial.Tally = StationTrial.Tally.new()
	var lines: PackedStringArray = PackedStringArray()
	lines.append("# Station runs: %s, crew %d, %s" % [brief.station_class, brief.crew, rules_path.get_file()])
	lines.append("")
	for t: StationTrial in trials:
		tally.add(t)
		if not quiet:
			lines.append("- " + t.summary())
	lines.append("")
	for l: String in tally.lines():
		lines.append(l)
		lines.append("")
	lines.append("Wall time %d s on %d threads." % [(Time.get_ticks_msec() - t0) / 1000, threads])
	var text: String = "\n".join(lines)
	print(text)
	if out_path != "":
		DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
		var f: FileAccess = FileAccess.open(out_path, FileAccess.WRITE)
		f.store_string(text + "\n")
	quit(0)


## Seeds from "a-b" ranges and single numbers, comma-separated.
static func parse_seeds(spec: String) -> Array[int]:
	var out: Array[int] = []
	for part: String in spec.split(",", false):
		if part.contains("-"):
			var ends: PackedStringArray = part.split("-", false)
			for s: int in range(int(ends[0]), int(ends[1]) + 1):
				out.append(s)
		else:
			out.append(int(part))
	return out


## Every seed's trial, [param threads] at a time, in seed order.
static func run_all(setup: StationTrial.Setup, seeds: Array[int], threads: int) -> Array[StationTrial]:
	var trials: Array[StationTrial] = []
	trials.resize(seeds.size())
	var next: Array[int] = [0]
	var lock: Mutex = Mutex.new()
	var work: Callable = func() -> void:
		while true:
			lock.lock()
			var i: int = next[0]
			next[0] += 1
			lock.unlock()
			if i >= seeds.size():
				return
			trials[i] = StationTrial.run(setup, seeds[i])
	var pool: Array[Thread] = []
	for k: int in range(mini(threads, seeds.size())):
		var th: Thread = Thread.new()
		th.start(work)
		pool.append(th)
	for th: Thread in pool:
		th.wait_to_finish()
	return trials
