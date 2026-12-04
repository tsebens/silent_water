@tool
class_name LookdevDepth
extends Node
## Depth and day/night control for the look-dev diorama, live in the editor viewport. It sets the world role shader
## globals (depth row, ambient, scatter base) and the key light through [SurfaceLighting]'s own functions.
## The scene's depth is the diorama root's y offset (the shader reads y_world = dot(row.xyz, p) + row.w with the
## identity row), so the root sits at y = -depth.

enum Preset { DAY, NIGHT }

## Depth of the diorama's origin below the waterline, in metres.
@export_range(0.0, 250.0, 0.5, "suffix:m") var depth_m: float = 0.0:
	set(v):
		depth_m = v
		apply()
@export var preset: Preset = Preset.DAY:
	set(v):
		preset = v
		apply()
## The directional light the preset drives.
@export var key_light: DirectionalLight3D:
	set(v):
		key_light = v
		apply()


## The last value pushed to each shader global, by name. The headless dummy renderer keeps no globals, so tests read
## these (and the real globals too where the renderer has them).
var pushed: Dictionary = {}


func _ready() -> void:
	apply()


## The light preset the choice names.
func light_preset() -> LightPreset:
	return SurfaceLighting.NIGHT if preset == Preset.NIGHT else SurfaceLighting.DAY


## Pushes depth, ambient, scatter base and the key light.
func apply() -> void:
	if not is_inside_tree():
		return
	var root: Node3D = get_parent() as Node3D
	if root != null:
		root.position.y = -depth_m
	var row: Vector4 = SurfaceLighting.depth_row_of(Transform3D.IDENTITY)
	RenderingServer.global_shader_parameter_set(WorldRoleMaterial.DEPTH_ROW, row)
	var p: LightPreset = light_preset()
	SurfaceLighting.push_world_globals(p)
	var sc: Color = WaterPath.scatter_base(p)
	pushed = {
		WorldRoleMaterial.DEPTH_ROW: row,
		WorldRoleMaterial.AMBIENT: SurfaceLighting.ambient_vector(p),
		SurfaceLighting.SCATTER_BASE: Vector3(sc.r, sc.g, sc.b),
	}
	if key_light != null:
		SurfaceLighting.apply_key(key_light, p)
