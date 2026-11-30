class_name SchoolLabPanel
extends PanelContainer
## Small control panel for the school lab, built for the school: the count, the circle radius and
## noise, and the main weights. Every change is written to the running school's tuning at once;
## the count re-spawns the school. Not `LabPanel`, which belongs to the terrain lab.

## Emitted after a value was applied to the school.
signal applied(param: StringName, value: float)

## `{param, label, min, max, step}` for each row, in display order.
const ROWS: Array[Dictionary] = [
	{"param": &"count", "label": "Fish count", "min": 1.0, "max": 50.0, "step": 1.0},
	{"param": &"circle_radius", "label": "Circle radius (m)", "min": 2.0, "max": 60.0, "step": 0.5},
	{"param": &"radius_noise_amplitude", "label": "Radius noise (m)", "min": 0.0, "max": 15.0, "step": 0.25},
	{"param": &"height_noise_amplitude", "label": "Height noise (m)", "min": 0.0, "max": 10.0, "step": 0.25},
	{"param": &"speed_noise_amplitude", "label": "Speed noise", "min": 0.0, "max": 0.9, "step": 0.01},
	{"param": &"repulsion_weight", "label": "Repulsion weight", "min": 0.0, "max": 4.0, "step": 0.05},
	{"param": &"orientation_weight", "label": "Orientation weight", "min": 0.0, "max": 4.0, "step": 0.05},
	{"param": &"attraction_weight", "label": "Attraction weight", "min": 0.0, "max": 4.0, "step": 0.05},
	{"param": &"guide_weight", "label": "Guide weight", "min": 0.0, "max": 2.0, "step": 0.05},
]

var school: School = null
var boxes: Dictionary[StringName, SpinBox] = {}
var _syncing: bool = false


func setup(target: School) -> void:
	school = target
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	add_child(grid)
	for row: Dictionary in ROWS:
		var lab: Label = Label.new()
		lab.text = row["label"] as String
		grid.add_child(lab)
		var box: SpinBox = SpinBox.new()
		box.min_value = row["min"] as float
		box.max_value = row["max"] as float
		box.step = row["step"] as float
		var p: StringName = row["param"] as StringName
		box.value = read_param(p)
		box.value_changed.connect(_on_changed.bind(p))
		grid.add_child(box)
		boxes[p] = box


func read_param(param: StringName) -> float:
	return float(school.tuning.get(param))


## Set a row as if the user had typed it; applies to the school.
func set_param(param: StringName, value: float) -> void:
	if boxes.has(param):
		boxes[param].value = value  # fires value_changed unless unchanged
		_apply(param, boxes[param].value)


func _on_changed(value: float, param: StringName) -> void:
	_apply(param, value)


func _apply(param: StringName, value: float) -> void:
	if school == null or school.tuning == null:
		return
	if param == &"count":
		if int(value) == school.tuning.count and school.fish.size() == int(value):
			return
		school.tuning.count = int(value)
		school.respawn()
	else:
		school.tuning.set(param, value)
	applied.emit(param, value)
