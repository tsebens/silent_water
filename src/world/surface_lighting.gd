class_name SurfaceLighting
extends Node
## Ambient and directional light that grow over the last RAMP_DEPTH metres of
## ascent, so the surface is visible before the gauge shows it. Sky, light
## colour and strength come from the active LightPreset (day by default, no
## cycle). The ocean surface shader takes its colours from the same preset.

const RAMP_DEPTH: float = 40.0
const DAY: LightPreset = preload("res://src/world/presets/day.tres")
const NIGHT: LightPreset = preload("res://src/world/presets/night.tres")

@export var environment_node: WorldEnvironment
@export var surface: OceanSurface
@export var sub_frame: SubFrame

var preset: LightPreset = DAY
var _sun: DirectionalLight3D
var _base_ambient_energy: float
var _captured: bool = false


## 0 at and below RAMP_DEPTH, 1 at the surface; smooth and monotonic.
static func ramp(depth: float) -> float:
	var t: float = 1.0 - clampf(depth / RAMP_DEPTH, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


## Directional (sun/moon) energy at a depth under a preset.
static func light_intensity(p: LightPreset, depth: float) -> float:
	return p.sun_energy * ramp(depth)


## Light colour at a depth: dark below the ramp, the preset's colour at the surface.
static func light_color_at(p: LightPreset, depth: float) -> Color:
	return Color.BLACK.lerp(p.light_color, ramp(depth))


## `Environment.fog_sky_affect` at a depth: 0 at the surface (sky shows), 1 at and below RAMP_DEPTH
## (the depth colour hides the sky completely); monotonically non-decreasing with depth.
static func sky_fog_affect(depth: float) -> float:
	return 1.0 - ramp(depth)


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
	add_child(_sun)
	if DevSettings.night:
		preset = NIGHT
	_apply_surface_colors()


func _process(_delta: float) -> void:
	if DevSettings.night != (preset == NIGHT):
		set_preset(NIGHT if DevSettings.night else DAY)
	if sub_frame == null:
		sub_frame = get_tree().get_first_node_in_group(&"sub_frame") as SubFrame
		if sub_frame == null:
			return
	_apply(-sub_frame.sub_transform.origin.y)


func _apply(depth: float) -> void:
	var r: float = ramp(depth)
	_sun.light_energy = light_intensity(preset, depth)
	_sun.light_color = preset.light_color
	if environment_node == null or environment_node.environment == null:
		return
	var env: Environment = environment_node.environment
	if not _captured:
		_captured = true
		_base_ambient_energy = env.ambient_light_energy
	var pal: Palette = Palette.main()
	env.fog_sky_affect = sky_fog_affect(depth)
	env.ambient_light_color = pal.color(&"env_teal").lerp(preset.light_color, r)
	env.ambient_light_energy = lerpf(_base_ambient_energy, preset.ambient_energy, r)
	env.fog_light_color = OceanSurface.fog_color().lerp(preset.sky_color * 0.5, r)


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
	var dir: Vector3 = preset.sun_direction.normalized()
	if dir.is_zero_approx():
		return
	var up: Vector3 = Vector3.UP if absf(dir.y) < 0.99 else Vector3.RIGHT
	_sun.basis = Basis.looking_at(-dir, up)
