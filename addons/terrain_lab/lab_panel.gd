@tool
class_name TerrainLabPanel
extends HSplitContainer
## The Terrain Lab main-screen tab. Thin UI over TerrainLabConfigModel, TerrainLabPropertyTree and
## TerrainLabSeed: the configuration dropdown, the seed, and the nested parameter groups. The map view and
## results (later arcs) go to the right of the left panel.

const META_SECTION: String = "terrain_lab"
const META_KEY: String = "collapsed"

## Top-level groups and the live Resource each shows (Sites is a placeholder in this arc).
const LAYOUT: Array[Dictionary] = [
	{"label": "Terrain", "parts": [["Map preset", "preset"], ["Landform", "rules.landform"], ["Erosion", "rules.erosion"]]},
	{"label": "Feature identification", "parts": [["Features", "rules.feature"]]},
	{"label": "Sites", "parts": [], "sites": true},
	{"label": "Layout", "parts": [["Layout", "rules.layout"]]},
	{"label": "Gates", "parts": [["Gates", "rules.gate"]]},
	{"label": "Network", "parts": [["Network", "network"]]},
]

var model: TerrainLabConfigModel = TerrainLabConfigModel.new()
var run_model: TerrainLabRunModel
var shortcuts: TerrainLabShortcuts = TerrainLabShortcuts.new()

var _dropdown: OptionButton
var _seed_edit: LineEdit
var _tree_box: VBoxContainer
var _name_dialog: ConfirmationDialog
var _name_edit: LineEdit
var _status: Label
var results_panel: TerrainLabResultsPanel
var map_view: TerrainLabMapView
var _readout: Label
var _station_pick: OptionButton
var sites_panel: TerrainLabSitesPanel
var _collapsed: Dictionary = {}


func _init() -> void:
	model.load_placeholder_stations()
	sites_panel = TerrainLabSitesPanel.new(model.sites)
	sites_panel.seed_source = func() -> int: return model.seed_model.value
	sites_panel.preset_source = func() -> MapPreset: return model.preset
	sites_panel.list_changed.connect(_on_sites_changed)
	if model.names().has("default"):
		model.apply("default")
	run_model = TerrainLabRunModel.new(model)
	add_child(run_model)
	run_model.run_started.connect(_refresh_stages)
	run_model.run_finished.connect(func(_o: TerrainOutput) -> void: _refresh_stages())
	map_view = TerrainLabMapView.new()
	map_view.network_tuning = model.network
	run_model.run_started.connect(func() -> void: map_view.set_stale(true))
	run_model.run_finished.connect(func(out: TerrainOutput) -> void: map_view.show_output(out, run_model.output_config))
	run_model.run_finished.connect(func(_o: TerrainOutput) -> void: _refresh_stations())
	shortcuts.from_dict(_load_shortcuts())
	_collapsed = _load_collapsed()
	map_view.layers.from_dict(_load_layers())
	_build_ui()
	_refresh_dropdown()
	_refresh_seed()
	_rebuild_tree()
	_refresh_stages()


func _build_ui() -> void:
	var left: VBoxContainer = VBoxContainer.new()
	left.custom_minimum_size = Vector2(360, 0)
	add_child(left)

	_dropdown = OptionButton.new()
	_dropdown.item_selected.connect(_on_config_selected)
	left.add_child(_dropdown)
	var row: HBoxContainer = HBoxContainer.new()
	left.add_child(row)
	for spec: Array in [["Save as…", _on_save_as], ["Save", _on_save], ["Delete", _on_delete]]:
		var b: Button = Button.new()
		b.text = spec[0] as String
		b.pressed.connect(spec[1] as Callable)
		row.add_child(b)

	var seed_row: HBoxContainer = HBoxContainer.new()
	left.add_child(seed_row)
	var seed_label: Label = Label.new()
	seed_label.text = "Seed"
	seed_row.add_child(seed_label)
	_seed_edit = LineEdit.new()
	_seed_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_seed_edit.text_submitted.connect(_on_seed_submitted)
	_seed_edit.focus_exited.connect(func() -> void: _on_seed_submitted(_seed_edit.text))
	seed_row.add_child(_seed_edit)
	var rnd: Button = Button.new()
	rnd.text = "Randomize"
	rnd.pressed.connect(_on_randomize)
	seed_row.add_child(rnd)

	var run_row: HBoxContainer = HBoxContainer.new()
	left.add_child(run_row)
	var run_btn: Button = Button.new()
	run_btn.text = "Run (%s)" % shortcuts.describe(TerrainLabShortcuts.RUN)
	run_btn.pressed.connect(run_model.start_run)
	run_row.add_child(run_btn)
	var rr_btn: Button = Button.new()
	rr_btn.text = "Randomize + run (%s)" % shortcuts.describe(TerrainLabShortcuts.RANDOMIZE_RUN)
	rr_btn.pressed.connect(_on_randomize_run)
	run_row.add_child(rr_btn)
	var pv_btn: Button = Button.new()
	pv_btn.text = "Preview (%s)" % shortcuts.describe(TerrainLabShortcuts.OPEN_PREVIEW)
	pv_btn.tooltip_text = "Run the current configuration and seed in the preview scene: game water, fog and lights, free camera"
	pv_btn.pressed.connect(_on_open_preview)
	run_row.add_child(pv_btn)

	_status = Label.new()
	left.add_child(_status)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left.add_child(scroll)
	_tree_box = VBoxContainer.new()
	_tree_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_tree_box)

	var centre: VBoxContainer = VBoxContainer.new()
	centre.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(centre)
	var bar: HFlowContainer = HFlowContainer.new()
	centre.add_child(bar)
	for l: StringName in TerrainLabLayerModel.ORDER:
		if l == TerrainLabLayerModel.DEPTH:
			continue
		var cb: CheckBox = CheckBox.new()
		cb.text = String(l).replace("_", " ")
		cb.button_pressed = map_view.layers.is_on(l)
		cb.toggled.connect(_on_layer_toggled.bind(l))
		bar.add_child(cb)
	_station_pick = OptionButton.new()
	_station_pick.tooltip_text = "Station whose candidate mask the candidates layer shows"
	_station_pick.item_selected.connect(func(_i: int) -> void: _refresh_candidates())
	bar.add_child(_station_pick)
	centre.add_child(map_view)
	_readout = Label.new()
	_readout.custom_minimum_size = Vector2(0, 44)
	centre.add_child(_readout)
	map_view.hover_changed.connect(func(t: String) -> void: _readout.text = t)

	results_panel = TerrainLabResultsPanel.new()
	add_child(results_panel)

	_name_dialog = ConfirmationDialog.new()
	_name_dialog.title = "Save configuration as"
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "name"
	_name_dialog.add_child(_name_edit)
	_name_dialog.confirmed.connect(_on_name_confirmed)
	add_child(_name_dialog)


func _live(path: String) -> Resource:
	var cur: Variant = model
	for part: String in path.split("."):
		cur = (cur as Object).get(part)
	return cur as Resource


func _rebuild_tree() -> void:
	for c: Node in _tree_box.get_children():
		c.queue_free()
	for top: Dictionary in LAYOUT:
		var top_node: Dictionary = {"kind": "group", "label": top["label"], "key": top["label"], "children": [] as Array[Dictionary]}
		for part: Array in top["parts"] as Array:
			(top_node["children"] as Array[Dictionary]).append(
				TerrainLabPropertyTree.build(_live(part[1] as String), part[0] as String, top["label"] as String))
		_tree_box.add_child(_group_ui(top_node, top.get("sites", false) as bool))


func _group_ui(node: Dictionary, placeholder: bool = false) -> Control:
	var key: String = node["key"] as String
	var box: VBoxContainer = VBoxContainer.new()
	var head: Button = Button.new()
	head.toggle_mode = true
	head.flat = true
	head.alignment = HORIZONTAL_ALIGNMENT_LEFT
	box.add_child(head)
	var body: VBoxContainer = VBoxContainer.new()
	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_child(body)
	box.add_child(margin)
	if placeholder:
		if sites_panel.get_parent() != null:
			sites_panel.get_parent().remove_child(sites_panel)
		sites_panel.refresh()
		body.add_child(sites_panel)
	for c: Dictionary in node["children"] as Array[Dictionary]:
		body.add_child(_group_ui(c) if c["kind"] == "group" else _property_ui(c))
	var open: bool = not _collapsed.has(key)
	head.button_pressed = open
	margin.visible = open
	head.text = ("▾ " if open else "▸ ") + (node["label"] as String)
	head.toggled.connect(func(on: bool) -> void:
		margin.visible = on
		head.text = ("▾ " if on else "▸ ") + (node["label"] as String)
		if on:
			_collapsed.erase(key)
		else:
			_collapsed[key] = true
		_save_collapsed())
	return box


func _property_ui(item: Dictionary) -> Control:
	var res: Resource = item["owner"] as Resource
	var pname: String = item["name"] as String
	var row: HBoxContainer = HBoxContainer.new()
	var label: Label = Label.new()
	label.text = item["label"] as String
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.clip_text = true
	row.add_child(label)
	match item["kind"]:
		"bool":
			var cb: CheckBox = CheckBox.new()
			cb.button_pressed = res.get(pname) as bool
			cb.toggled.connect(func(on: bool) -> void: res.set(pname, on))
			row.add_child(cb)
		"int", "float":
			var sb: SpinBox = SpinBox.new()
			sb.min_value = item["min"] as float
			sb.max_value = item["max"] as float
			sb.step = item["step"] as float
			sb.allow_greater = true
			sb.allow_lesser = true
			sb.value = res.get(pname) as float
			var is_int: bool = item["kind"] == "int"
			sb.value_changed.connect(func(v: float) -> void: res.set(pname, int(v) if is_int else v))
			row.add_child(sb)
		"enum":
			var ob: OptionButton = OptionButton.new()
			var current: Variant = res.get(pname)
			for o: Dictionary in item["options"] as Array[Dictionary]:
				ob.add_item(o["label"] as String, o["value"] as int)
			if current is int:
				ob.select(ob.get_item_index(current as int))
			ob.item_selected.connect(func(i: int) -> void: res.set(pname, ob.get_item_id(i)))
			row.add_child(ob)
		"vector":
			var v: Variant = res.get(pname)
			var comps: Array[String] = ["x", "y", "z"]
			var n: int = 3 if (v is Vector3 or v is Vector3i) else 2
			for i: int in n:
				var sb: SpinBox = SpinBox.new()
				sb.min_value = -1.0e9
				sb.max_value = 1.0e9
				sb.step = 1.0 if (v is Vector2i or v is Vector3i) else 0.001
				sb.value = v[comps[i]] as float
				sb.value_changed.connect(func(x: float) -> void:
					var cur: Variant = res.get(pname)
					cur[comps[i]] = x
					res.set(pname, cur))
				row.add_child(sb)
		"curve":
			var cb: Button = Button.new()
			cb.text = "Edit curve"
			cb.pressed.connect(func() -> void: EditorInterface.inspect_object(res.get(pname) as Object))
			row.add_child(cb)
		"text":
			var le: LineEdit = LineEdit.new()
			le.text = str(res.get(pname))
			le.text_submitted.connect(func(t: String) -> void: res.set(pname, t))
			row.add_child(le)
		_:
			var l: Label = Label.new()
			l.text = "(edit in inspector)"
			row.add_child(l)
	return row


func _refresh_dropdown() -> void:
	_dropdown.clear()
	_dropdown.add_item("(unsaved)")
	var sel: int = 0
	for n: String in model.names():
		_dropdown.add_item(n)
		if n == model.selected:
			sel = _dropdown.item_count - 1
	_dropdown.select(sel)


func _refresh_seed() -> void:
	_seed_edit.text = str(model.seed_model.value)
	if sites_panel != null:
		sites_panel.reroll()


func _on_sites_changed() -> void:
	_refresh_stations()


func _say(text: String) -> void:
	_status.text = text


func _on_config_selected(i: int) -> void:
	if i == 0:
		model.selected = ""
		return
	var err: Error = model.apply(_dropdown.get_item_text(i))
	_say("Applied %s" % model.selected if err == OK else "Apply failed: %s" % error_string(err))
	_refresh_seed()
	_rebuild_tree()


func _on_save_as() -> void:
	_name_edit.text = ""
	_name_dialog.popup_centered(Vector2i(300, 100))


func _on_name_confirmed() -> void:
	var err: Error = model.save_as(_name_edit.text)
	_say("Saved %s" % model.selected if err == OK else "Save as failed: %s" % error_string(err))
	if err == OK:
		EditorInterface.get_resource_filesystem().scan()
	_refresh_dropdown()


func _on_save() -> void:
	var err: Error = model.save()
	_say("Saved %s" % model.selected if err == OK else "Save failed: %s" % error_string(err))


func _on_delete() -> void:
	var name: String = model.selected
	var err: Error = model.delete(name)
	_say("Deleted %s" % name if err == OK else "Delete failed: %s" % error_string(err))
	if err == OK:
		EditorInterface.get_resource_filesystem().scan()
	_refresh_dropdown()


func _on_seed_submitted(text: String) -> void:
	if not model.seed_model.parse(text):
		_say("Seed must be a whole number from 0 to %d" % TerrainLabSeed.MAX_SEED)
	_refresh_seed()


func _on_randomize() -> void:
	model.seed_model.randomize_seed()
	_refresh_seed()


func _load_collapsed() -> Dictionary:
	if not Engine.is_editor_hint():
		return {}
	var v: Variant = EditorInterface.get_editor_settings().get_project_metadata(META_SECTION, META_KEY, {})
	return (v as Dictionary).duplicate() if v is Dictionary else {}


func _save_collapsed() -> void:
	if Engine.is_editor_hint():
		EditorInterface.get_editor_settings().set_project_metadata(META_SECTION, META_KEY, _collapsed)


func _shortcut_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	match shortcuts.action_for(event):
		TerrainLabShortcuts.RUN:
			run_model.start_run()
			get_viewport().set_input_as_handled()
		TerrainLabShortcuts.RANDOMIZE_RUN:
			_on_randomize_run()
			get_viewport().set_input_as_handled()
		TerrainLabShortcuts.SNAP_CAMERA:
			map_view.snap_to_default()
			get_viewport().set_input_as_handled()
		TerrainLabShortcuts.OPEN_PREVIEW:
			_on_open_preview()
			get_viewport().set_input_as_handled()


func _on_open_preview() -> void:
	var cfg: TerrainConfiguration = model.snapshot()
	cfg.decorations = map_view.layers.is_on(TerrainLabLayerModel.DECORATIONS)
	var err: Error = TerrainLabPreviewLauncher.launch(cfg)
	_say("Preview opened" if err == OK else "Preview failed: %s" % error_string(err))


func _on_randomize_run() -> void:
	run_model.randomize_and_run()
	_refresh_seed()


func _refresh_stages() -> void:
	results_panel.refresh(run_model, model.stations)


func _load_shortcuts() -> Dictionary:
	if not Engine.is_editor_hint():
		return {}
	var v: Variant = EditorInterface.get_editor_settings().get_project_metadata(META_SECTION, "shortcuts", {})
	return v as Dictionary if v is Dictionary else {}


func _on_layer_toggled(on: bool, layer: StringName) -> void:
	map_view.layers.set_on(layer, on)
	if layer == TerrainLabLayerModel.DECORATIONS:
		_say("Decorations are drawn in the preview, and in the map view with full build on")
	if layer == TerrainLabLayerModel.FULL_BUILD or layer == TerrainLabLayerModel.DECORATIONS:
		map_view.refresh_full_build()
	if layer == TerrainLabLayerModel.CANDIDATES:
		_refresh_candidates()
	map_view.refresh_layers()
	_save_layers()


func _refresh_stations() -> void:
	var sel: String = _station_pick.get_item_text(_station_pick.selected) if _station_pick.selected >= 0 else ""
	_station_pick.clear()
	for s: StationEntry in model.stations.stations:
		_station_pick.add_item(String(s.id))
		if String(s.id) == sel:
			_station_pick.select(_station_pick.item_count - 1)
	_refresh_candidates()


## Recomputes the chosen station's candidate mask from the current output and configuration.
func _refresh_candidates() -> void:
	map_view.candidate_mask = PackedByteArray()
	var out: TerrainOutput = run_model.output
	if map_view.layers.is_on(TerrainLabLayerModel.CANDIDATES) and out != null and out.height != null \
			and _station_pick.selected >= 0:
		var cfg: TerrainConfiguration = model.snapshot()
		var masks: Dictionary = TerrainPlacement.candidate_masks(out.height, cfg.preset, cfg.rules, cfg.stations, out.features)
		var id: StringName = StringName(_station_pick.get_item_text(_station_pick.selected))
		map_view.candidate_mask = masks.get(id, PackedByteArray()) as PackedByteArray
	map_view.refresh_layers()


func _load_layers() -> Dictionary:
	if not Engine.is_editor_hint():
		return {}
	var v: Variant = EditorInterface.get_editor_settings().get_project_metadata(META_SECTION, "layers", {})
	return v as Dictionary if v is Dictionary else {}


func _save_layers() -> void:
	if Engine.is_editor_hint():
		EditorInterface.get_editor_settings().set_project_metadata(META_SECTION, "layers", map_view.layers.to_dict())
