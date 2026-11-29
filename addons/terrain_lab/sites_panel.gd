@tool
class_name TerrainLabSitesPanel
extends VBoxContainer
## The Sites input list UI: a source toggle, the dive size for a point buy, and the custom table. A thin
## layer over TerrainLabSitesModel; every control writes through the model, which validates and says why
## when it refuses.

signal list_changed

var model: TerrainLabSitesModel
## Supplies the dive seed and the map preset for a point buy.
var seed_source: Callable = func() -> int: return 0
var preset_source: Callable = func() -> MapPreset: return null

var _source_pick: OptionButton
var _size_pick: OptionButton
var _message: Label
var _rows: VBoxContainer
var _import_dialog: FileDialog


func _init(sites: TerrainLabSitesModel = null) -> void:
	model = sites if sites != null else TerrainLabSitesModel.new()
	_build()
	refresh()


func _build() -> void:
	var top: HBoxContainer = HBoxContainer.new()
	add_child(top)
	_source_pick = OptionButton.new()
	_source_pick.add_item("Randomized point buy", TerrainLabSitesModel.Source.POINT_BUY)
	_source_pick.add_item("Custom list", TerrainLabSitesModel.Source.CUSTOM)
	_source_pick.item_selected.connect(_on_source_selected)
	top.add_child(_source_pick)
	_size_pick = OptionButton.new()
	for n: StringName in TerrainLabSitesModel.size_names():
		_size_pick.add_item(String(n))
	_size_pick.item_selected.connect(_on_size_selected)
	top.add_child(_size_pick)
	var buy: Button = Button.new()
	buy.text = "Re-roll"
	buy.tooltip_text = "Run the point buy again for the current seed"
	buy.pressed.connect(reroll)
	top.add_child(buy)
	_message = Label.new()
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_message)
	var bar: HBoxContainer = HBoxContainer.new()
	add_child(bar)
	var add: Button = Button.new()
	add.text = "Add"
	add.pressed.connect(func() -> void:
		model.add_row()
		_after_edit())
	bar.add_child(add)
	var imp: Button = Button.new()
	imp.text = "Import JSON…"
	imp.pressed.connect(func() -> void: _import_dialog.popup_centered_ratio(0.6))
	bar.add_child(imp)
	_import_dialog = FileDialog.new()
	_import_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_import_dialog.access = FileDialog.ACCESS_RESOURCES
	_import_dialog.add_filter("*.json", "Station list")
	_import_dialog.file_selected.connect(func(path: String) -> void:
		model.import_file(path)
		_after_edit())
	add_child(_import_dialog)
	_rows = VBoxContainer.new()
	add_child(_rows)


## Re-runs the point buy with the current seed when that is the source; otherwise does nothing.
func reroll() -> void:
	if model.source != TerrainLabSitesModel.Source.POINT_BUY:
		return
	model.point_buy(seed_source.call() as int, preset_source.call() as MapPreset)
	_after_edit()


## Rebuilds the controls from the model.
func refresh() -> void:
	_source_pick.select(_source_pick.get_item_index(model.source))
	for i: int in _size_pick.item_count:
		if _size_pick.get_item_text(i) == String(model.size_name):
			_size_pick.select(i)
	_size_pick.visible = model.source == TerrainLabSitesModel.Source.POINT_BUY
	var custom: bool = model.source == TerrainLabSitesModel.Source.CUSTOM
	for c: Node in get_children():
		if c is HBoxContainer and c != _source_pick.get_parent():
			(c as Control).visible = custom
	for c: Node in _rows.get_children():
		_rows.remove_child(c)
		c.queue_free()
	for i: int in model.row_count():
		_rows.add_child(_row_ui(i, custom))
	var msg: String = model.last_error
	if msg == "":
		var problems: PackedStringArray = model.problems()
		msg = "" if problems.is_empty() else "; ".join(problems)
	_message.text = msg


func _after_edit() -> void:
	refresh()
	list_changed.emit()


func _on_source_selected(i: int) -> void:
	model.set_source(_source_pick.get_item_id(i) as TerrainLabSitesModel.Source,
			seed_source.call() as int, preset_source.call() as MapPreset)
	_after_edit()


func _on_size_selected(i: int) -> void:
	model.size_name = StringName(_size_pick.get_item_text(i))
	reroll()


func _row_ui(i: int, editable: bool) -> Control:
	var s: StationEntry = model.list.stations[i]
	var box: VBoxContainer = VBoxContainer.new()
	var line: HBoxContainer = HBoxContainer.new()
	box.add_child(line)
	var id_edit: LineEdit = LineEdit.new()
	id_edit.text = String(s.id)
	id_edit.editable = editable
	id_edit.custom_minimum_size = Vector2(90, 0)
	id_edit.text_submitted.connect(func(t: String) -> void:
		model.set_id(i, StringName(t.strip_edges()))
		_after_edit())
	line.add_child(id_edit)
	var deep: SpinBox = _spin(s.depth_band.x, -5000.0, 0.0, 1.0, editable, "Deep end of the depth band (m)")
	var shallow: SpinBox = _spin(s.depth_band.y, -5000.0, 0.0, 1.0, editable, "Shallow end of the depth band (m)")
	var band_changed: Callable = func(_v: float) -> void:
		model.set_depth_band(i, deep.value, shallow.value)
		_after_edit()
	deep.value_changed.connect(band_changed)
	shallow.value_changed.connect(band_changed)
	line.add_child(deep)
	line.add_child(shallow)
	var foot: SpinBox = _spin(s.footprint_m, 0.0, 1000.0, 1.0, editable, "Footprint radius (m)")
	foot.value_changed.connect(func(v: float) -> void:
		model.set_footprint(i, v)
		_after_edit())
	line.add_child(foot)
	var relief: SpinBox = _spin(s.max_relief_m, 0.0, 200.0, 0.5, editable, "Maximum pad relief (m)")
	relief.value_changed.connect(func(v: float) -> void:
		model.set_max_relief(i, v)
		_after_edit())
	line.add_child(relief)
	if editable:
		var plus: Button = Button.new()
		plus.text = "+attr"
		plus.pressed.connect(func() -> void:
			model.add_attractor(i)
			_after_edit())
		line.add_child(plus)
		var del: Button = Button.new()
		del.text = "Remove"
		del.pressed.connect(func() -> void:
			model.remove_row(i)
			_after_edit())
		line.add_child(del)
	for k: int in s.attractors.size():
		box.add_child(_attractor_ui(i, k, editable))
	return box


func _attractor_ui(i: int, k: int, editable: bool) -> Control:
	var a: FeatureAttractor = model.list.stations[i].attractors[k]
	var line: HBoxContainer = HBoxContainer.new()
	var pad: Control = Control.new()
	pad.custom_minimum_size = Vector2(16, 0)
	line.add_child(pad)
	var feat: OptionButton = OptionButton.new()
	feat.disabled = not editable
	for f: StringName in FeatureAttractor.FEATURES:
		feat.add_item(String(f))
		if f == a.feature:
			feat.select(feat.item_count - 1)
	line.add_child(feat)
	var max_m: SpinBox = _spin(a.max_m, -1.0, 5000.0, 1.0, editable, "Hard limit (m); -1 for none")
	var weight: SpinBox = _spin(a.weight, 0.0, 10.0, 0.05, editable, "Preference for being closer")
	var changed: Callable = func(_v: Variant) -> void:
		model.set_attractor(i, k, StringName(feat.get_item_text(feat.selected)), max_m.value, weight.value)
		_after_edit()
	feat.item_selected.connect(changed)
	max_m.value_changed.connect(changed)
	weight.value_changed.connect(changed)
	line.add_child(max_m)
	line.add_child(weight)
	if editable:
		var del: Button = Button.new()
		del.text = "x"
		del.pressed.connect(func() -> void:
			model.remove_attractor(i, k)
			_after_edit())
		line.add_child(del)
	return line


func _spin(value: float, lo: float, hi: float, step: float, editable: bool, tip: String) -> SpinBox:
	var sb: SpinBox = SpinBox.new()
	sb.min_value = lo
	sb.max_value = hi
	sb.step = step
	sb.value = value
	sb.editable = editable
	sb.tooltip_text = tip
	return sb
