@tool
extends EditorPlugin
## Adds the Station Lab main-screen tab. The UI is lab_panel.gd; the logic is in lab_model.gd, site_drawing.gd and
## src/station_gen/station_trial.gd, which the unit tests drive.

var _panel: StationLabPanel


func _enter_tree() -> void:
	_panel = StationLabPanel.new()
	_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	EditorInterface.get_editor_main_screen().add_child(_panel)
	_make_visible(false)


func _exit_tree() -> void:
	if _panel != null:
		_panel.queue_free()
		_panel = null


func _has_main_screen() -> bool:
	return true


func _make_visible(visible: bool) -> void:
	if _panel != null:
		_panel.visible = visible


func _get_plugin_name() -> String:
	return "Station Lab"


func _get_plugin_icon() -> Texture2D:
	return EditorInterface.get_editor_theme().get_icon("GridContainer", "EditorIcons")
