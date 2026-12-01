class_name SuitLabPanel
extends PanelContainer
## Control panel for the suit lab: a row for every exported float of the diver motion tuning.
## Each change is written to the running tuning at once; a button saves it as the preset.

## Emitted after a value was applied to the tuning.
signal applied(param: StringName, value: float)
## Emitted after the preset was written.
signal saved(path: String)

const PRESET_PATH: String = "res://src/player/diver_motion_tuning.tres"

var tuning: DiverMotionTuning = null
var preset_path: String = PRESET_PATH
var boxes: Dictionary[StringName, SpinBox] = {}


## `{param, label, min, max, step}` for every exported float of [DiverMotionTuning], in order.
static func rows() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var defaults: DiverMotionTuning = DiverMotionTuning.new()
	for prop: Dictionary in DiverMotionTuning.new().get_property_list():
		if (int(prop["usage"]) & PROPERTY_USAGE_EDITOR) == 0 or int(prop["type"]) != TYPE_FLOAT:
			continue
		var name: StringName = StringName(prop["name"] as String)
		var d: float = float(defaults.get(name))
		out.append({
			"param": name,
			"label": (prop["name"] as String).capitalize(),
			"min": 0.0,
			"max": maxf(d * 4.0, 1.0),
			"step": 0.05,
		})
	return out


func setup(target: DiverMotionTuning) -> void:
	tuning = target
	var col: VBoxContainer = VBoxContainer.new()
	add_child(col)
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	col.add_child(grid)
	for row: Dictionary in rows():
		var lab: Label = Label.new()
		lab.text = row["label"] as String
		grid.add_child(lab)
		var box: SpinBox = SpinBox.new()
		box.min_value = row["min"] as float
		box.max_value = row["max"] as float
		box.step = row["step"] as float
		var p: StringName = row["param"] as StringName
		box.value = float(tuning.get(p))
		box.value_changed.connect(_apply.bind(p))
		grid.add_child(box)
		boxes[p] = box
	var button: Button = Button.new()
	button.text = "Save as preset"
	button.pressed.connect(save_preset)
	col.add_child(button)


## Set a row as if the user had typed it.
func set_param(param: StringName, value: float) -> void:
	if boxes.has(param):
		boxes[param].value = value
		_apply(boxes[param].value, param)


func _apply(value: float, param: StringName) -> void:
	if tuning == null:
		return
	tuning.set(param, value)
	applied.emit(param, value)


## Write the running tuning to the preset file.
func save_preset() -> Error:
	var err: Error = ResourceSaver.save(tuning, preset_path)
	if err == OK:
		saved.emit(preset_path)
	return err
