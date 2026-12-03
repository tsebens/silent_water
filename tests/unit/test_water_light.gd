extends TestCase
## The water's per-channel light profile (#874) and view-path coefficients.


func test_absorb_profile() -> void:
	var a0: Vector3 = WaterLight.absorb(0.0)
	expect(a0.x > 0.9 and a0.y > 0.9 and a0.z > 0.9, "all channels above 0.9 at the surface")
	expect(WaterLight.absorb(50.0).x < 0.05, "red below 0.05 at 50 m")
	expect(WaterLight.absorb(150.0).y < 0.1, "green below 0.1 at 150 m")
	var b150: float = WaterLight.absorb(150.0).z
	expect(b150 > 0.02 and b150 < 0.1, "blue between 0.02 and 0.1 at 150 m (%f)" % b150)
	for d: float in [200.0, 201.0, 250.0, 1000.0]:
		expect(WaterLight.absorb(d) == Vector3.ZERO, "exactly black at %.0f m" % d)


func test_absorb_is_monotonic_and_blue_outlasts_red() -> void:
	var prev: Vector3 = Vector3.ONE * 2.0
	var d: float = 0.0
	while d <= 210.0:
		var a: Vector3 = WaterLight.absorb(d)
		expect(a.x <= prev.x + 0.000001 and a.y <= prev.y + 0.000001 and a.z <= prev.z + 0.000001, "no channel brightens at %.0f m" % d)
		prev = a
		d += 5.0
	for depth: float in [20.0, 60.0, 120.0]:
		var a: Vector3 = WaterLight.absorb(depth)
		expect(a.z > a.y and a.y > a.x, "blue > green > red at %.0f m" % depth)


func test_zone_height_is_one_constant() -> void:
	expect_near(WaterLight.ZONE_HEIGHT_M, 50.0)


func test_view_coefficients_mean_matches_the_fog_density() -> void:
	var k: Vector3 = WaterLight.K_VIEW_RGB
	var mean: float = (k.x + k.y + k.z) / 3.0
	expect(absf(mean - 0.018) <= 0.0018, "mean %f within 10%% of 0.018" % mean)
	var t: Vector3 = WaterLight.transmit(50.0)
	expect(t.z > t.x and t.y > t.x, "blue and green transmit farther than red")
	expect(WaterLight.transmit(0.0) == Vector3.ONE, "nothing lost over no water")


func test_shader_include_mirrors_the_script() -> void:
	var src: String = FileAccess.get_file_as_string("res://src/world/water_light.gdshaderinc")
	expect(src.contains("ZONE_HEIGHT_M = %.1f" % WaterLight.ZONE_HEIGHT_M), "zone height in the include")
	expect(_vec_const(src, "K_ABSORB_RGB").is_equal_approx(WaterLight.K_ABSORB_RGB), "absorb rates in the include")
	expect(_vec_const(src, "K_VIEW_RGB").is_equal_approx(WaterLight.K_VIEW_RGB), "view rates in the include")


func _vec_const(src: String, name: String) -> Vector3:
	var re: RegEx = RegEx.create_from_string(name + " = vec3\\(([^,]+), ([^,]+), ([^)]+)\\)")
	var m: RegExMatch = re.search(src)
	if m == null:
		return Vector3.INF
	return Vector3(m.get_string(1).to_float(), m.get_string(2).to_float(), m.get_string(3).to_float())


func test_underside_uses_camera_depth_absorb() -> void:
	expect(WaterLight.absorb(0.0).is_equal_approx(Vector3.ONE), "about 1 at depth 0")
	expect(WaterLight.absorb(200.0) == Vector3.ZERO and WaterLight.absorb(300.0) == Vector3.ZERO, "0 at and below 200 m")
	var surf: String = FileAccess.get_file_as_string("res://src/world/ocean_surface.gdshader")
	expect(surf.contains("c *= absorb(camera_depth(cam_r))"), "surface underside multiplied by absorb(camera depth)")
	var path: String = FileAccess.get_file_as_string("res://src/world/water_path.gdshader")
	expect(path.contains("col *= absorb(cam_depth)"), "sky pixels multiplied by absorb(camera depth)")


func test_strength_defaults_to_one_and_scales_the_exponent() -> void:
	for d: float in [0.0, 30.0, 120.0, 199.0, 250.0]:
		expect(WaterLight.absorb(d, 1.0) == WaterLight.absorb(d), "strength 1.0 is the default at %.0f m" % d)
	expect(WaterLight.transmit(40.0, 1.0) == WaterLight.transmit(40.0), "view strength 1.0 is the default")
	expect(WaterLight.absorb(300.0, 0.1).x > 0.0, "a low strength still has light at 300 m")
	expect(WaterLight.absorb(300.0, 0.1).is_equal_approx(WaterLight.absorb(30.0)), "darkening scales the depth")
	var t: Vector3 = WaterLight.transmit(100.0, 0.05)
	expect(t.is_equal_approx(WaterLight.transmit(5.0)), "fog strength scales the length")


func test_shader_uses_the_strength_globals_like_the_script() -> void:
	var src: String = FileAccess.get_file_as_string("res://src/world/water_light.gdshaderinc")
	expect(src.contains("global uniform float water_absorb_strength;"), "absorb strength declared")
	expect(src.contains("global uniform float water_view_strength;"), "view strength declared")
	expect(src.contains("depth_m *= water_absorb_strength;"), "absorb reads the profile at depth * strength")
	expect(src.contains("K_VIEW_RGB * water_view_strength * view_water_length("), "view_transmit scales the view path")
	var path: String = FileAccess.get_file_as_string("res://src/world/water_path.gdshader")
	expect(path.contains("K_VIEW_RGB * water_view_strength * len"), "water pass scales the view path")


func test_globals_default_to_one_and_only_the_preview_sets_them() -> void:
	for g: String in ["water_absorb_strength", "water_view_strength"]:
		var decl: Dictionary = ProjectSettings.get_setting("shader_globals/" + g, {})
		expect_near(float(decl.get("value", -1.0)), 1.0)
		var hits: PackedStringArray = []
		for f: String in _gd_files("res://src"):
			if FileAccess.get_file_as_string(f).contains("global_shader_parameter_set(&\"%s\"" % g):
				hits.append(f)
		expect(hits.is_empty(), "nothing in src/ sets %s: %s" % [g, hits])


func _gd_files(dir: String) -> PackedStringArray:
	var out: PackedStringArray = []
	for f: String in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	for d: String in DirAccess.get_directories_at(dir):
		out.append_array(_gd_files(dir.path_join(d)))
	return out
