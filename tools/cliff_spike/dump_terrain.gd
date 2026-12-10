extends SceneTree
## godot --headless --path <repo> -s <this> -- <seed> <out.json>: the macro terrain of one seed, with its landforms.

func _init() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var seed_value: int = int(args[0])
	var out: TerrainOutput = DiveTerrain.output(seed_value)
	if out == null or out.height == null:
		print("NO OUTPUT")
		quit(1)
		return
	var forms: TerrainLandforms.Result = TerrainLandforms.build(DiveTerrain.preset(), DiveTerrain.dive_rules(seed_value), DiveTerrain.stations(), seed_value)
	var fl: Array = []
	for f: TerrainLandforms.Form in forms.forms:
		var pts: Array = []
		for p: Vector2 in f.pts:
			pts.append([p.x, p.y])
		fl.append({"kind": String(f.kind), "pts": pts, "size": f.size, "amount": f.amount})
	var d: Dictionary = {"nx": out.height.nx, "nz": out.height.nz, "cell_m": out.height.cell_m,
		"height": Array(out.height.data), "sediment": Array(out.sediment.data) if out.sediment != null else [],
		"cliff": Array((out.features[&"cliff"] as TerrainGrid).data) if out.features.has(&"cliff") else [], "forms": fl}
	var f2: FileAccess = FileAccess.open(args[1], FileAccess.WRITE)
	f2.store_string(JSON.stringify(d))
	f2.close()
	print("WROTE ", args[1], " forms ", fl.size())
	quit(0)
