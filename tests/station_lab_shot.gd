extends Node
## Renders the Station Lab panel after a run to a PNG (needs a display server):
##   xvfb-run -a godot --path . res://tests/station_lab_shot.tscn -- <out.png> [--seeds=31,32,1] [--crew=10]
## Terrain is generated for each seed (several seconds a seed).


func _ready() -> void:
	var win: Window = get_window()
	win.size = Vector2i(1500, 860)
	var out: String = "station_lab.png"
	var seeds: Array[int] = [31, 32, 1]
	var crew: int = 10
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--seeds="):
			seeds.clear()
			for t: String in a.trim_prefix("--seeds=").split(",", false):
				seeds.append(int(t))
		elif a.begins_with("--crew="):
			crew = int(a.trim_prefix("--crew="))
		elif a.ends_with(".png"):
			out = a
	var panel: StationLabPanel = StationLabPanel.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(panel)
	panel.model.brief.crew = crew
	panel._count.value = seeds.size()
	panel._first.value = seeds[0]
	panel.model.run_started.emit()
	panel.model.trials.resize(seeds.size())
	panel._on_started()
	var s: StationTrial.Setup = panel.model.setup()
	for i: int in range(seeds.size()):
		panel.model.trials[i] = StationTrial.run(s, seeds[i], panel.model.cache)
		panel._on_trial(i)
	panel._status.text = "Done: seeds %s." % ", ".join(seeds.map(func(x: int) -> String: return str(x)))
	for i: int in 8:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(out)
	get_tree().quit()
