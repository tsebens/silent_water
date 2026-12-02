class_name WaterPath
extends Node3D
## The water between the eye and the world (#875): a full-screen pass that applies per-channel absorption over the
## part of each pixel's line of sight that lies below the drawn waterline and outside the hull. Cabin pixels have no
## water on their line, so the cabin is untouched; a camera above the waterline sees air. The shader is
## water_path.gdshader; the static functions here mirror it and are what the tests check.

const SHADER: Shader = preload("res://src/world/water_path.gdshader")
## Drawn before every other transparent surface.
const RENDER_PRIORITY: int = -128

@export var sub_frame: SubFrame

var _quad: MeshInstance3D
var _material: ShaderMaterial


## Length (m) of the line of sight from the camera to the fragment that is in water: below `surface_y` (world) and
## outside the hull box (render space: `hull_center`, `hull_half`). `basis`/`origin` take render space to world.
static func water_length(cam_r: Vector3, frag_r: Vector3, basis: Basis, origin: Vector3, surface_y: float,
		hull_center: Vector3, hull_half: Vector3) -> float:
	var total: float = cam_r.distance_to(frag_r)
	var y0: float = (basis * cam_r + origin).y - surface_y
	var y1: float = (basis * frag_r + origin).y - surface_y
	var wa: float = 0.0
	var wb: float = 0.0
	if y0 < 0.0 and y1 < 0.0:
		wb = 1.0
	elif (y0 < 0.0) != (y1 < 0.0):
		var tc: float = y0 / (y0 - y1)
		if y0 < 0.0:
			wb = tc
		else:
			wa = tc
			wb = 1.0
	var o: Vector3 = cam_r - hull_center
	var d: Vector3 = frag_r - cam_r
	var ba: float = 0.0
	var bb: float = 1.0
	for i: int in 3:
		if absf(d[i]) < 0.000001:
			if absf(o[i]) >= hull_half[i]:
				bb = -1.0
		else:
			var t1: float = (-hull_half[i] - o[i]) / d[i]
			var t2: float = (hull_half[i] - o[i]) / d[i]
			ba = maxf(ba, minf(t1, t2))
			bb = minf(bb, maxf(t1, t2))
	var overlap: float = maxf(0.0, minf(wb, bb) - maxf(wa, ba)) if bb > ba else 0.0
	return total * maxf((wb - wa) - overlap, 0.0)


## The water lit by a preset at the surface: `env_water` times the preset's light colour and energy (sun plus ambient),
## normalised so the day preset gives `env_water` times its own light colour at the surface. Take the
## `WaterLight.absorb` of the camera depth on top of this for the scatter colour at depth.
static func scatter_base(p: LightPreset) -> Color:
	var day: LightPreset = SurfaceLighting.DAY
	var e: float = (p.sun_energy + p.ambient_energy) / (day.sun_energy + day.ambient_energy)
	var water: Color = OceanSurface.water_color()
	var lc: Color = p.light_color
	return Color(water.r * lc.r * e, water.g * lc.g * e, water.b * lc.b * e)


## The scatter colour seen by a camera `camera_depth_m` below the surface.
static func scatter_color(p: LightPreset, camera_depth_m: float, absorb_strength: float = 1.0) -> Color:
	var base: Color = scatter_base(p)
	var a: Vector3 = WaterLight.absorb(camera_depth_m, absorb_strength)
	return Color(base.r * a.x, base.g * a.y, base.b * a.z)


## The colour of sky light seen from `camera_depth_m` below the surface (a sky pixel, or the surface's underside), before
## the view path: multiplied by `WaterLight.absorb`. A camera at or above the waterline (depth <= 0) sees it unchanged.
static func sky_seen(sky: Color, camera_depth_m: float, absorb_strength: float = 1.0) -> Color:
	if camera_depth_m <= 0.0:
		return sky
	var a: Vector3 = WaterLight.absorb(camera_depth_m, absorb_strength)
	return Color(sky.r * a.x, sky.g * a.y, sky.b * a.z, sky.a)


func _ready() -> void:
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	_material.render_priority = RENDER_PRIORITY
	_material.set_shader_parameter(&"surface_y", OceanSurface.SURFACE_Y)
	RenderingServer.global_shader_parameter_set(SurfaceLighting.WATERLINE_GLOBAL, OceanSurface.SURFACE_Y)
	_material.set_shader_parameter(&"hull_half_extents", SubController.HULL_SIZE * 0.5)
	var q: QuadMesh = QuadMesh.new()
	q.size = Vector2(2.0, 2.0)
	_quad = MeshInstance3D.new()
	_quad.mesh = q
	_quad.material_override = _material
	_quad.extra_cull_margin = 16384.0
	_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_quad)


func _process(_delta: float) -> void:
	if _material == null:
		return
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam != null:
		global_position = cam.global_position
	if sub_frame == null:
		sub_frame = get_tree().get_first_node_in_group(&"sub_frame") as SubFrame
	if sub_frame == null:
		return
	var pose: Transform3D = sub_frame.render_transform()
	_material.set_shader_parameter(&"sub_basis", pose.basis)
	_material.set_shader_parameter(&"sub_origin", pose.origin)
	var p: LightPreset = SurfaceLighting.NIGHT if DevSettings.night else SurfaceLighting.DAY
	var c: Color = scatter_base(p)
	_material.set_shader_parameter(&"scatter_base", Vector3(c.r, c.g, c.b))
