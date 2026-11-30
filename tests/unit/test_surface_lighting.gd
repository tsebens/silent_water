extends TestCase
## Surfacing light ramp and day/night presets.


func test_sun_energy_and_colour_are_the_presets_at_every_depth() -> void:
	var node: SurfaceLighting = SurfaceLighting.new()
	node._sun = DirectionalLight3D.new()
	for p: LightPreset in [SurfaceLighting.DAY, SurfaceLighting.NIGHT]:
		node.preset = p
		for d: float in [-2.0, 0.0, 20.0, 40.0, 100.0, 200.0, 250.0]:
			node._apply()
			expect_near(node._sun.light_energy, p.sun_energy)
			expect(node._sun.light_color.is_equal_approx(p.light_color), "%s sun colour at %.0f m" % [p.preset_name, d])
	node._sun.free()
	node.free()


func test_environment_ambient_does_not_fade_with_depth() -> void:
	var env: Environment = Environment.new()
	env.ambient_light_energy = 0.15
	var we: WorldEnvironment = WorldEnvironment.new()
	we.environment = env
	var node: SurfaceLighting = SurfaceLighting.new()
	node.environment_node = we
	node._sun = DirectionalLight3D.new()
	node._apply()
	var colour: Color = env.ambient_light_color
	for d: float in [0.0, 30.0, 100.0, 250.0]:
		node._apply()
		expect(env.ambient_light_color.is_equal_approx(colour), "ambient colour at %.0f m" % d)
		expect_near(env.ambient_light_energy, 0.15)
	node._sun.free()
	node.free()
	we.free()


func test_sun_lights_only_the_world_layer_and_ambient_is_the_presets() -> void:
	var node: SurfaceLighting = SurfaceLighting.new()
	runner.add_child(node)
	var sun: DirectionalLight3D = node.get_node("Sun") as DirectionalLight3D
	expect(sun.light_cull_mask == WorldRoleMaterial.WORLD_LAYER, "the sun lights the world layer only")
	expect(sun.light_cull_mask & 1 == 0, "and not the default (cabin) layer")
	var a: Vector3 = SurfaceLighting.ambient_vector(SurfaceLighting.DAY)
	expect_near(a.x, SurfaceLighting.DAY.light_color.r * SurfaceLighting.DAY.ambient_energy)
	node.queue_free()


func test_day_and_night_differ_and_day_is_default() -> void:
	expect(SurfaceLighting.DAY.sun_energy > SurfaceLighting.NIGHT.sun_energy, "day brighter than night")
	expect(SurfaceLighting.NIGHT.sun_energy > 0.0, "night still has a faint cue")
	expect(not SurfaceLighting.DAY.light_color.is_equal_approx(SurfaceLighting.NIGHT.light_color), "colours differ")
	var node: SurfaceLighting = SurfaceLighting.new()
	expect(node.preset == SurfaceLighting.DAY, "day by default")
	node.free()


func test_dives_start_in_day_and_no_key_toggles_it() -> void:
	InputSetup.ensure_actions()
	expect(not InputMap.has_action(&"dev_toggle_night"), "no night toggle action")
	expect(SurfaceLighting.other(SurfaceLighting.DAY) == SurfaceLighting.NIGHT, "other of day")
	expect(SurfaceLighting.other(SurfaceLighting.NIGHT) == SurfaceLighting.DAY, "other of night")


func test_environment_fog_is_the_air_haze_at_every_depth() -> void:
	var env: Environment = Environment.new()
	var we: WorldEnvironment = WorldEnvironment.new()
	we.environment = env
	var node: SurfaceLighting = SurfaceLighting.new()
	node.environment_node = we
	node._sun = DirectionalLight3D.new()
	for p: LightPreset in [SurfaceLighting.DAY, SurfaceLighting.NIGHT]:
		node.preset = p
		expect_near(p.air_fog_density, 0.001, 0.0005)
		for d: float in [-2.0, 0.0, 20.0, 100.0, 250.0]:
			node._apply()
			expect_near(env.fog_density, p.air_fog_density)
			expect(env.fog_light_color.is_equal_approx(p.sky_color), "%s haze is the sky colour at %.0f m" % [p.preset_name, d])
			expect_near(env.fog_sky_affect, 0.0)
	node._sun.free()
	node.free()
	we.free()


func test_presets_use_the_sky_swatch_and_only_day_has_a_sun_disc() -> void:
	expect(SurfaceLighting.DAY.sky_swatch == &"sky_day", "day sky is sky_day")
	expect(Palette.main().has(&"sky_day"), "sky_day exists")
	expect(SurfaceLighting.DAY.sun_disc_size > 0.0, "day has a disc")
	expect_near(SurfaceLighting.NIGHT.sun_disc_size, 0.0)
	expect_near(SurfaceLighting.NIGHT.sun_glow, 0.0)


func test_sky_material_follows_preset() -> void:
	var env: Environment = Environment.new()
	env.sky = Sky.new()
	var m: ShaderMaterial = ShaderMaterial.new()
	m.shader = load("res://src/world/sky.gdshader") as Shader
	env.sky.sky_material = m
	var we: WorldEnvironment = WorldEnvironment.new()
	we.environment = env
	var node: SurfaceLighting = SurfaceLighting.new()
	node.environment_node = we
	node.set_preset(SurfaceLighting.DAY)
	expect(m.get_shader_parameter(&"sky_color") == SurfaceLighting.DAY.sky_color, "day sky colour")
	expect(float(m.get_shader_parameter(&"sun_disc_size")) > 0.0, "day disc")
	expect_near(float(m.get_shader_parameter(&"cloud_amount")), SurfaceLighting.DAY.cloud_amount)
	expect(SurfaceLighting.DAY.cloud_amount > 0.0, "day has clouds")
	expect(m.get_shader_parameter(&"wind_direction").is_equal_approx(node.wind_vector()), "wind reaches sky")
	node.set_preset(SurfaceLighting.NIGHT)
	expect_near(float(m.get_shader_parameter(&"sun_disc_size")), 0.0)
	expect(SurfaceLighting.NIGHT.cloud_amount <= 0.05, "night has (almost) no clouds")
	expect_near(float(m.get_shader_parameter(&"cloud_amount")), SurfaceLighting.NIGHT.cloud_amount)
	node.free()
	we.free()


func test_preset_sun_reaches_surface_material() -> void:
	var surface: OceanSurface = OceanSurface.new()
	runner.add_child(surface)
	var m: ShaderMaterial = surface.material_override as ShaderMaterial
	var node: SurfaceLighting = SurfaceLighting.new()
	node.surface = surface
	for p: LightPreset in [SurfaceLighting.DAY, SurfaceLighting.NIGHT]:
		node.set_preset(p)
		expect(m.get_shader_parameter(&"sun_direction").is_equal_approx(p.sun_direction.normalized()), "%s direction" % p.preset_name)
		expect(m.get_shader_parameter(&"sun_color") == p.light_color, "%s colour" % p.preset_name)
		expect_near(float(m.get_shader_parameter(&"sun_strength")), p.sun_energy)
	expect(not SurfaceLighting.DAY.sun_direction.normalized().is_equal_approx(SurfaceLighting.NIGHT.sun_direction.normalized()), "presets set different sun directions")
	expect(SurfaceLighting.DAY.sun_direction.y > 0.0 and SurfaceLighting.NIGHT.sun_direction.y > 0.0, "sun above the horizon")
	node.free()
	surface.free()


func test_air_fog_only_above_the_waterline() -> void:
	expect_near(SurfaceLighting.fog_density_at(SurfaceLighting.DAY, 0.0), SurfaceLighting.DAY.air_fog_density)
	expect_near(SurfaceLighting.fog_density_at(SurfaceLighting.DAY, -3.0), SurfaceLighting.DAY.air_fog_density)
	expect_near(SurfaceLighting.fog_density_at(SurfaceLighting.DAY, 100.0), 0.0)
