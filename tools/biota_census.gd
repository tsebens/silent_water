extends SceneTree
## Headless census of the life in a typical view from the sub, against the written targets (docs/biota_census.md).
##   godot --headless --script tools/biota_census.gd -- [--seeds=31,7,12] [--view=100] [--extent=300] [--step=100]
## Defaults: the default dive seed, the targets' view distance, a 300 m reach around the start at 100 m spacing.


func _init() -> void:
	var seeds: Array[int] = [DiveTerrain.DEFAULT_SEED]
	var view: float = -1.0
	var extent: float = 300.0
	var step: float = 100.0
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--seeds="):
			seeds.clear()
			for t: String in a.trim_prefix("--seeds=").split(",", false):
				seeds.append(int(t))
		elif a.begins_with("--view="):
			view = float(a.trim_prefix("--view="))
		elif a.begins_with("--extent="):
			extent = float(a.trim_prefix("--extent="))
		elif a.begins_with("--step="):
			step = float(a.trim_prefix("--step="))
	var targets: ViewTargets = load(ViewTargets.DEFAULT_PATH) as ViewTargets
	if targets == null:
		push_error("cannot load %s" % ViewTargets.DEFAULT_PATH)
		quit(1)
		return
	if view <= 0.0:
		view = targets.view_distance_m
	var bands: DepthBands = load("res://assets/biota/depth_bands.tres") as DepthBands
	var registry: DecorationRegistry = DecorationRegistry.load_dir()
	for sd: int in seeds:
		var out: TerrainOutput = DiveTerrain.output(sd)
		print("=== seed %d (view %.0f m, reach %.0f m, step %.0f m) ===" % [sd, view, extent, step])
		if out == null:
			print("seed rejected by the generator")
			continue
		var samples: Array[Census.Sample] = []
		for p: Vector2 in Census.sample_points(out, extent, step):
			samples.append(Census.sample(out, registry, bands, p, view))
		print(Census.report(samples, targets))
	quit(0)
