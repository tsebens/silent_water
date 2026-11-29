@tool
class_name TerrainLabResultsPanel
extends ScrollContainer
## The Terrain Lab's right-hand results panel: a thin view over TerrainLabResultsModel.

var _label: RichTextLabel


func _init() -> void:
	custom_minimum_size = Vector2(300, 0)
	_label = RichTextLabel.new()
	_label.fit_content = true
	_label.selection_enabled = true
	_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_label)


## Redraws from the run model's current state.
func refresh(run_model: TerrainLabRunModel, stations: StationList) -> void:
	_label.text = TerrainLabResultsModel.describe(run_model.stage_status(), run_model.stale, run_model.output, stations)
