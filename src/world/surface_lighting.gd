class_name SurfaceLighting
extends Node
## The sun (or moon) and the environment ambient. They no longer depend on the sub's depth: the sun is the preset's at
## every depth, and the water takes it away per surface, in the world materials (WorldRoleMaterial, #875). This node
## gives those materials what they need each frame: the sub's pose (so a surface knows its own depth) and the
## preset's ambient. Sky, light colour and strength come from the active LightPreset (day by default, no cycle).
## The ocean surface shader takes its colours from the same preset.

## Names of the shader globals the transparents read (water_light.gdshaderinc), with `WorldRoleMaterial.DEPTH_ROW`.
const SCATTER_BASE: StringName = &"water_scatter_base"
const WATERLINE_GLOBAL: StringName = &"water_surface_y"
const DAY: LightPreset = preload("res://src/world/presets/day.tres")
const NIGHT: LightPreset = preload("res://src/world/presets/night.tres")

@export var environment_node: WorldEnvironment
@export var surface: OceanSurface
@export var sub_frame: SubFrame

var preset: LightPreset = DAY
var _sun: DirectionalLight3D
var _depth_row: Vector4 = Vector4(0.0, 1.0, 0.0, 0.0)


## The preset's ambient light (colour times energy), what a world material adds before its absorption.
static func ambient_vector(p: LightPreset) -> Vector3:
	var c: Color = p.light_color
	return Vector3(c.r, c.g, c.b) * p.ambient_energy


## The horizon haze colour for a preset: the sky colour lifted toward the light colour.
static func haze_color(p: LightPreset) -> Color:
	return p.sky_color.lerp(p.light_color, 0.45)


## The other preset.
static func other(p: LightPreset) -> LightPreset:
	return NIGHT if p == DAY else DAY


## Unit drift direction of the clouds on the xz plane: the wave wind direction.
func wind_vector() -> Vector2:
	var deg: float = surface.wind_direction_deg if surface != null else 30.0
	return Vector2(cos(deg_to_rad(deg)), sin(deg_to_rad(deg)))


func set_preset(p: LightPreset) -> void:
	preset = p
	_apply_surface_colors()


func _ready() -> void:
	_sun = DirectionalLight3D.new()
	_sun.name = "Sun"
	_sun.shadow_enabled = false
	_sun.light_energy = 0.0
	# The sun lights the world's layer only, never the cabin.
	_sun.light_cull_mask = WorldRoleMaterial.WORLD_LAYER
	add_child(_sun)
	if DevSettings.night:
		preset = NIGHT
	_apply_surface_colors()
	var world: Node = get_node_or_null("../World")
	if world != null:
		WorldRoleMaterial.mark_world(world)
		world.child_entered_tree.connect(_on_world_child)


func _on_world_child(node: Node) -> void:
	# A node added to the world after startup (a creature, a spawned object) joins the sun's layer when it is ready.
	node.ready.connect(WorldRoleMaterial.mark_world.bind(node), CONNECT_ONE_SHOT)


func _process(_delta: float) -> void:
	if DevSettings.night != (preset == NIGHT):
		set_preset(NIGHT if DevSettings.night else DAY)
	if sub_frame == null:
		sub_frame = get_tree().get_first_node_in_group(&"sub_frame") as SubFrame
	if sub_frame != null:
		_depth_row = depth_row_of(sub_frame.render_transform())
		push_pose(_depth_row)
	_apply()


## Tells the world materials the sub's world y row: y_world = dot(row.xyz, render position) + row.w.
func push_pose(row: Vector4) -> void:
	RenderingServer.global_shader_parameter_set(WorldRoleMaterial.DEPTH_ROW, row)


## The shader globals a preset sets: the world materials' ambient and the transparents' scatter base. Static so the
## look-dev scene can set them the same way.
static func push_world_globals(p: LightPreset) -> void:
	RenderingServer.global_shader_parameter_set(WorldRoleMaterial.AMBIENT, ambient_vector(p))
	# What the transparents (surface underside, snow, dome glass) need to attenuate themselves like the water pass.
	var sc: Color = WaterPath.scatter_base(p)
	RenderingServer.global_shader_parameter_set(SCATTER_BASE, Vector3(sc.r, sc.g, sc.b))


## Sets a directional light to the preset's colour and energy.
static func apply_key(light: DirectionalLight3D, p: LightPreset) -> void:
	light.light_energy = p.sun_energy
	light.light_color = p.light_color
	var b: Basis = sun_basis(p)
	if b != Basis():
		light.basis = b


## The orientation of a light for a preset's sun (the light travels from the sun towards the water), or the zero basis
## when the preset has no direction.
static func sun_basis(p: LightPreset) -> Basis:
	var dir: Vector3 = p.sun_direction.normalized()
	if dir.is_zero_approx():
		return Basis()
	var up: Vector3 = Vector3.UP if absf(dir.y) < 0.99 else Vector3.RIGHT
	return Basis.looking_at(-dir, up)


## The depth row for a pose: y_world = dot(row.xyz, render position) + row.w.
static func depth_row_of(t: Transform3D) -> Vector4:
	return Vector4(t.basis.x.y, t.basis.y.y, t.basis.z.y, t.origin.y)


func _apply() -> void:
	_sun.light_energy = preset.sun_energy
	_sun.light_color = preset.light_color
	push_world_globals(preset)
	if environment_node == null or environment_node.environment == null:
		return
	var env: Environment = environment_node.environment
	# The water is the post pass's job (water_path.gd); the environment fog is only a faint air haze.
	env.fog_density = fog_density_at(preset, _camera_depth())
	env.fog_light_color = preset.sky_color
	env.fog_sky_affect = 0.0
	# The cabin's own dim ambient; the world's comes from the world materials.
	env.ambient_light_color = Palette.main().color(&"env_teal")


## The environment fog density for a camera `camera_depth_m` below the waterline: the preset's air haze above it, none
## below, where the water pass does all the fogging (haze toward the sky colour would lift the view up to the surface).
static func fog_density_at(p: LightPreset, camera_depth_m: float) -> float:
	return 0.0 if camera_depth_m > 0.0 else p.air_fog_density


## Depth (m) of the viewport's camera below the world's zero height (the sub pose row), 0 when unknown.
func _camera_depth() -> float:
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null or sub_frame == null:
		return 0.0
	var row: Vector4 = _depth_row
	return -(row.x * cam.global_position.x + row.y * cam.global_position.y + row.z * cam.global_position.z + row.w)


func _apply_surface_colors() -> void:
	_apply_sky()
	if surface != null:
		surface.set_colors(preset.surface_top_color, preset.surface_under_color, preset.sky_color)
		surface.set_sun(preset.sun_direction, preset.light_color, preset.sun_energy)
	if _sun != null:
		_aim_sun()


## Pushes the preset to the sky shader.
func _apply_sky() -> void:
	if environment_node == null or environment_node.environment == null:
		return
	var sky: Sky = environment_node.environment.sky
	if sky == null:
		return
	var m: ShaderMaterial = sky.sky_material as ShaderMaterial
	if m == null:
		return
	m.set_shader_parameter(&"sky_color", preset.sky_color)
	m.set_shader_parameter(&"haze_color", haze_color(preset))
	m.set_shader_parameter(&"sun_color", preset.light_color)
	m.set_shader_parameter(&"sun_direction", preset.sun_direction.normalized())
	m.set_shader_parameter(&"sun_disc_size", preset.sun_disc_size)
	m.set_shader_parameter(&"sun_glow", preset.sun_glow)
	m.set_shader_parameter(&"cloud_amount", preset.cloud_amount)
	m.set_shader_parameter(&"wind_direction", wind_vector())


## Points the directional light along the preset's sun direction (the light
## travels from the sun towards the water).
func _aim_sun() -> void:
	var b: Basis = sun_basis(preset)
	if b != Basis():
		_sun.basis = b
