@tool
class_name StationLabPanel
extends HSplitContainer
## The Station Lab tab: inputs on the left (rules, crew, seeds, run and re-site), a grid of site views, one per seed,
## and the counts over the seeds under the inputs. Logic lives in [StationLabModel]; this only wires it to controls.
## Editing the siting rules (the button opens them in the Inspector) re-sites every seed on its cached terrain.

const COLUMNS: int = 3
const LEGEND: String = "Filled: on a pad and slab. Hatched: on stilts. Label: slot and floor height. Dashed box: a cantilever's overhang; green, a dock's approach. Lines: tunnels as routed (dashed when optional; a ring is a shaft); red dashed, a link left unrouted. Blue tint: within reach of the feature the dock prefers. Circle: the site. Contours every 2 m."

var model: StationLabModel = StationLabModel.new()

var _rules: OptionButton
var _crew: SpinBox
var _first: SpinBox
var _count: SpinBox
var _run: Button
var _status: Label
var _tally: RichTextLabel
var _grid: GridContainer
var _views: Array[StationLabSiteView] = []


func _ready() -> void:
	add_child(model)
	var side_scroll: ScrollContainer = ScrollContainer.new()
	side_scroll.custom_minimum_size = Vector2(270, 0)
	side_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(side_scroll)
	var side: VBoxContainer = VBoxContainer.new()
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side_scroll.add_child(side)
	side.add_child(_heading("Brief"))
	_rules = OptionButton.new()
	for f: String in StationLabModel.rules_files():
		_rules.add_item(f.get_file().get_basename())
		_rules.set_item_metadata(_rules.item_count - 1, f)
	_rules.item_selected.connect(_on_rules)
	side.add_child(_row("Rules", _rules))
	_crew = _spin(1, 64, model.brief.crew)
	_crew.value_changed.connect(func(v: float) -> void: model.brief.crew = int(v))
	side.add_child(_row("Crew", _crew))
	side.add_child(_heading("Seeds"))
	_first = _spin(0, 1_000_000, model.first_seed)
	_first.value_changed.connect(func(v: float) -> void: model.first_seed = int(v))
	side.add_child(_row("First", _first))
	_count = _spin(1, StationLabModel.MAX_SEEDS, model.seed_count)
	_count.value_changed.connect(func(v: float) -> void: model.seed_count = int(v))
	side.add_child(_row("Count", _count))
	_run = Button.new()
	_run.text = "Run"
	_run.tooltip_text = "Generate terrain for seeds not cached, then site the station on every seed."
	_run.pressed.connect(model.run)
	side.add_child(_run)
	var next: Button = Button.new()
	next.text = "Next seeds"
	next.pressed.connect(_on_next)
	side.add_child(next)
	var resite: Button = Button.new()
	resite.text = "Re-site"
	resite.tooltip_text = "Site again on the cached terrain, with the current siting rules."
	resite.pressed.connect(model.resite)
	side.add_child(resite)
	var save: Button = Button.new()
	save.text = "Save slices"
	save.tooltip_text = "Save the terrain round every sited seed's site to tests/fixtures/station_sites, as a fixed site the unit tests site on (pinned at the rung it reached)."
	save.pressed.connect(_on_save)
	side.add_child(save)
	var edit: Button = Button.new()
	edit.text = "Edit siting rules"
	edit.pressed.connect(func() -> void:
		if Engine.is_editor_hint():
			EditorInterface.edit_resource(model.siting))
	side.add_child(edit)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(_status)
	var legend: Label = Label.new()
	legend.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	legend.add_theme_font_size_override(&"font_size", 12)
	legend.text = LEGEND
	side.add_child(legend)
	side.add_child(_heading("Counts"))
	_tally = RichTextLabel.new()
	_tally.fit_content = true
	side.add_child(_tally)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(scroll)
	_grid = GridContainer.new()
	_grid.columns = COLUMNS
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_grid)
	model.run_started.connect(_on_started)
	model.trial_ready.connect(_on_trial)
	model.run_finished.connect(_on_finished)
	if model.siting != null:
		model.siting.changed.connect(model.resite)
	_status.text = "Pick a rules file and seeds, then Run. Terrain takes several seconds a seed."


func _on_rules(index: int) -> void:
	model.rules = load(String(_rules.get_item_metadata(index))) as StationRecipeRules


func _on_next() -> void:
	_first.value = model.first_seed + model.seed_count
	model.run()


func _on_save() -> void:
	var lines: PackedStringArray = model.save_slices()
	var saved: int = 0
	for l: String in lines:
		saved += 0 if l.begins_with("error") else 1
	_status.text = "Saved %d slices.\n%s" % [saved, "\n".join(lines)]
	if Engine.is_editor_hint() and saved > 0:
		EditorInterface.get_resource_filesystem().scan()


func _on_started() -> void:
	for v: StationLabSiteView in _views:
		v.queue_free()
	_views.clear()
	for k: int in range(model.trials.size()):
		var v: StationLabSiteView = StationLabSiteView.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_grid.add_child(v)
		_views.append(v)
	_status.text = "Running %d seeds…" % model.trials.size()
	_refresh_tally()


func _on_trial(index: int) -> void:
	if index < _views.size():
		_views[index].show_trial(model.trials[index], model.library, model.siting)
	_refresh_tally()


func _on_finished() -> void:
	_status.text = "Done: seeds %d to %d." % [model.first_seed, model.first_seed + model.trials.size() - 1]
	_refresh_tally()


func _refresh_tally() -> void:
	_tally.text = "\n\n".join(model.tally().lines())


static func _heading(text: String) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.add_theme_font_size_override(&"font_size", 15)
	return l


static func _row(label: String, control: Control) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	var l: Label = Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(60, 0)
	row.add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	return row


static func _spin(lo: int, hi: int, value: int) -> SpinBox:
	var s: SpinBox = SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = 1
	s.value = value
	return s
