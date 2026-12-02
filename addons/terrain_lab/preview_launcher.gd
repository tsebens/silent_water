@tool
class_name TerrainLabPreviewLauncher
extends RefCounted
## Launches the Terrain Lab's preview scene from the editor. The lab writes the current configuration and seed to a
## handoff file under user://, then asks the editor to run the scene with its run-custom-scene call; the scene reads the
## same file back. The preview scene is a development tool: nothing under src/ refers to it.

const SCENE_PATH: String = "res://addons/terrain_lab/preview_scene.tscn"
const HANDOFF_PATH: String = "user://terrain_lab_preview.tres"


## Writes `config` (preset, rules, stations and seed) to the handoff file. OK, or an Error code. The preview's last
## camera stays in the file when the configuration is the same as the one it was left in, and is dropped otherwise.
static func write_handoff(config: TerrainConfiguration, path: String = HANDOFF_PATH) -> Error:
	if config == null:
		return ERR_INVALID_PARAMETER
	var key: String = config.fingerprint()
	var old: TerrainConfiguration = read_handoff(path)
	if old != null and old.has_camera and old.camera_key == key:
		config.has_camera = true
		config.camera_key = key
		config.camera_orbit = old.camera_orbit
		config.camera_pivot = old.camera_pivot
		config.camera_yaw = old.camera_yaw
		config.camera_pitch = old.camera_pitch
		config.camera_distance = old.camera_distance
		config.camera_fly_position = old.camera_fly_position
		config.camera_fly_yaw = old.camera_fly_yaw
		config.camera_fly_pitch = old.camera_fly_pitch
	else:
		config.has_camera = false
		config.camera_key = ""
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
