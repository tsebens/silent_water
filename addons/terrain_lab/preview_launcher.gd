@tool
class_name TerrainLabPreviewLauncher
extends RefCounted
## Launches the Terrain Lab's preview scene from the editor. The lab writes the current configuration and seed to a
## handoff file under user://, then asks the editor to run the scene with its run-custom-scene call; the scene reads the
## same file back. The preview scene is a development tool: nothing under src/ refers to it.

const SCENE_PATH: String = "res://addons/terrain_lab/preview_scene.tscn"
const HANDOFF_PATH: String = "user://terrain_lab_preview.tres"


## Writes `config` (preset, rules, stations and seed) to the handoff file. OK, or an Error code.
static func write_handoff(config: TerrainConfiguration, path: String = HANDOFF_PATH) -> Error:
	if config == null:
		return ERR_INVALID_PARAMETER
	return ResourceSaver.save(config, path)


## The configuration in the handoff file, or null when there is none or it is unreadable.
static func read_handoff(path: String = HANDOFF_PATH) -> TerrainConfiguration:
	if not FileAccess.file_exists(path):
		return null
	return ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as TerrainConfiguration


## Writes the handoff and runs the preview scene in a separate game window. Editor only. OK, or an Error code.
static func launch(config: TerrainConfiguration) -> Error:
	var err: Error = write_handoff(config)
	if err != OK:
		return err
	EditorInterface.play_custom_scene(SCENE_PATH)
	return OK
