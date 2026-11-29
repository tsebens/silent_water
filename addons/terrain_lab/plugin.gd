@tool
extends EditorPlugin
## Adds the Terrain Lab main-screen tab. The editor-only UI lives in lab_panel.gd; all logic is in the
## models (configuration, property tree, seed), which the unit tests drive.

const LabPanel: GDScript = preload("res://addons/terrain_lab/lab_panel.gd")

var _panel: Control


func _enter_tree() -> void:
	_panel = LabPanel.new() as Control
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
	return "Terrain Lab"


func _get_plugin_icon() -> Texture2D:
	return EditorInterface.get_editor_theme().get_icon("Environment", "EditorIcons")
