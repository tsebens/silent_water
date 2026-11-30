class_name VentPlume
extends GPUParticles3D
## The dark, turbulent plume that rises from an active chimney (#1305): particles rise, spread and fade with height.
## Lit by the scene's lights only (a per-pixel lit, non-emissive material), so it shows in the headlights and
## not on its own. At most [constant MAX_PARTICLES] per plume, and no collision.

## The particle budget of one plume. The test asserts it.
const MAX_PARTICLES: int = 150
const LIFETIME_S: float = 8.0
## Rise speed (m/s) and the plume's height before it fades out.
const RISE_MPS: float = 1.6
## Radius (m) of the soft puff each particle is drawn as, at birth and at the end of its life.
const PUFF_START_M: float = 1.2
const PUFF_END_M: float = 6.0

@export_range(1, MAX_PARTICLES) var count: int = MAX_PARTICLES:
	set(v):
		count = clampi(v, 1, MAX_PARTICLES)
		amount = count


func _init() -> void:
	amount = count
	lifetime = LIFETIME_S
	preprocess = LIFETIME_S
	local_coords = false
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visibility_aabb = AABB(Vector3(-6, -1, -6), Vector3(12, RISE_MPS * LIFETIME_S + 4.0, 12))
	process_material = _process_material()
	draw_pass_1 = _puff()
	layers |= WorldRoleMaterial.WORLD_LAYER


func _process_material() -> ParticleProcessMaterial:
	var m: ParticleProcessMaterial = ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	m.emission_sphere_radius = 0.25
	m.direction = Vector3.UP
	m.spread = 12.0
	m.initial_velocity_min = RISE_MPS * 0.8
	m.initial_velocity_max = RISE_MPS * 1.2
	m.gravity = Vector3.ZERO
	m.damping_min = 0.0
	m.damping_max = 0.05
	m.turbulence_enabled = true
	m.turbulence_noise_strength = 0.9
	m.turbulence_noise_scale = 1.4
	m.turbulence_influence_min = 0.05
	m.turbulence_influence_max = 0.2
	m.scale_min = PUFF_START_M * 0.8
	m.scale_max = PUFF_START_M * 1.2
	var grow: Curve = Curve.new()
	grow.max_value = PUFF_END_M / PUFF_START_M
	grow.add_point(Vector2(0.0, 1.0))
	grow.add_point(Vector2(1.0, grow.max_value))
	var tex: CurveTexture = CurveTexture.new()
	tex.curve = grow
	m.scale_curve = tex
	# Fades with height: opaque at the vent, gone at the end of the life.
	var fade: Gradient = Gradient.new()
	fade.set_color(0, Color(Color.WHITE, 0.9))
	fade.set_color(1, Color(Color.WHITE, 0.0))
	var ramp: GradientTexture1D = GradientTexture1D.new()
	ramp.gradient = fade
	m.color_ramp = ramp
	return m


## A camera-facing quad with a dark, soft, lit surface. Lit by scene lights, never emissive, no sun absorption needed
## (the plume sits in the water the lights already cross).
func _puff() -> QuadMesh:
	var q: QuadMesh = QuadMesh.new()
	q.size = Vector2.ONE
	var pal: Palette = Palette.main()
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = pal.color(&"floor_rock_black")
	mat.albedo_texture = _soft_disc()
	mat.roughness = 1.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	q.material = mat
	return q


static func _soft_disc() -> Texture2D:
	var g: Gradient = Gradient.new()
	g.set_color(0, Color.WHITE)
	g.set_color(1, Color(Color.WHITE, 0.0))
	var t: GradientTexture2D = GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 64
	t.height = 64
	return t
