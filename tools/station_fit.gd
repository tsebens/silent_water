extends SceneTree
## The fit table (docs/station_generation.md, "Offline work"): fits every layout template in the structure library
## into every shell of its kind ([LayoutFit]) and lists the pairs that fit.
##
##   godot --headless --path . --script tools/station_fit.gd -- [--write] [--plans=<dir>] [--seeds=<n>]
##
## With no flags it prints the table and fails (exit 1) when the library's table differs from it. `--write` saves
## the table into the library. `--plans=` draws each fitting pair's default arrangement, a PNG per level, with
## `--seeds=` seeded arrangements beside it (the room sizes a load may take).

const LIBRARY_PATH: String = "res://assets/station_gen/library.tres"
const PX: int = 8


func _init() -> void:
	var write: bool = false
	var plans: String = ""
	var seeds: int = 0
	for a: String in OS.get_cmdline_user_args():
		if a == "--write":
			write = true
		elif a.begins_with("--plans="):
			plans = a.trim_prefix("--plans=")
		elif a.begins_with("--seeds="):
			seeds = a.trim_prefix("--seeds=").to_int()
	var lib: StructureLibrary = load(LIBRARY_PATH)
	var stale: int = 0
	for s: StructureDef in lib.structures:
		var fits: Array[StringName] = []
		for t: LayoutTemplate in lib.layouts:
			if t.kind != s.kind:
				continue
			var started: int = Time.get_ticks_usec()
			var a: LayoutFit.Arrangement = LayoutFit.arrange(t, s)
			var ms: float = (Time.get_ticks_usec() - started) / 1000.0
			if a.ok():
				fits.append(t.id)
				print("%-18s %-28s fits (%.1f ms)" % [s.id, t.id, ms])
				if plans != "":
					_plans(a, plans, seeds)
			else:
				print("%-18s %-28s no: %s" % [s.id, t.id, a.problems[0]])
		if fits != s.layouts:
			stale += 1
			print("  %s: the library lists %s" % [s.id, s.layouts])
			s.layouts = fits
	if write and stale > 0:
		var err: Error = ResourceSaver.save(lib, LIBRARY_PATH)
		print("wrote the fit table (%d structures changed): %s" % [stale, error_string(err)])
	elif stale > 0:
		print("the library's fit table is stale for %d structures; run with --write" % stale)
		quit(1)
		return
	quit(0)


## One PNG per level: the default arrangement, then [param seeds] seeded ones, side by side.
func _plans(a: LayoutFit.Arrangement, dir: String, seeds: int) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	var inner: Vector2i = a.structure.interior_cells()
	var shown: Array[LayoutFit.Arrangement] = [a]
	for i: int in seeds:
		shown.append(LayoutFit.for_load(a.template, a.structure, i + 1))
	for level: int in a.template.levels.size():
		var gap: int = 4 * PX
		var img: Image = Image.create((inner.x * PX + gap) * shown.size(), inner.y * PX, false, Image.FORMAT_RGB8)
		img.fill(Color.from_hsv(0.0, 0.0, 0.1))
		for k: int in shown.size():
			var ox: int = k * (inner.x * PX + gap)
			var i: int = 0
			for r: RoomSpec in a.template.rooms:
				i += 1
				if r.level != level or not shown[k].rects.has(r.id):
					continue
				var rect: Rect2i = shown[k].rects[r.id]
				var fill: Color = Color.from_hsv(fmod(i * 0.137, 1.0), 0.35 if r.passage else 0.6, 0.85)
				var px: Rect2i = Rect2i(rect.position * PX + Vector2i(ox, 0), rect.size * PX)
				img.fill_rect(px, Color.from_hsv(0.0, 0.0, 0.15))
				img.fill_rect(px.grow(-1), fill)
		img.save_png("%s/%s__%s__L%d.png" % [dir, a.structure.id, a.template.id, level])
