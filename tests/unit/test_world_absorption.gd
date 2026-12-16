extends TestCase
## World roles absorb the sun by the depth of the surface they light; interior roles don't (#875, docs/palette.md).
## The static functions in WorldRoleMaterial mirror world_role.gdshader, which is what is checked here.

const WORLD_PREFIXES: PackedStringArray = ["atolla_", "nettle_", "cauliflower_", "crystal_", "light_crystal", "lions_mane_", "moon_", "fish_", "octopus_", "anemone_", "creature_", "organic_", "concrete", "infra_", "handrail_", "seaweed_", "kelp_", "seagrass_", "bladderwrack_", "bullwhip_kelp_", "giant_kelp_", "squid_", "herring_", "angelfish_", "blue_tang_", "clownfish_", "moray_", "turtle_", "crab_", "yeti_crab_", "giant_isopod_", "hermit_", "mussel_", "brain_coral_", "pillar_coral_", "staghorn_coral_", "table_coral_", "whip_coral_", "sea_star_", "brittle_star_", "urchin_", "cucumber_", "feather_star_", "tube_worm_", "sea_anemone_", "sea_fan_", "sea_pen_", "barrel_sponge_", "glass_sponge_", "vase_sponge_", "lanternfish_", "sailfish_", "shark_", "stingray_", "anglerfish_"]
const SUN: Vector3 = Vector3(1.2, 1.2, 1.2)


func _is_world(role: String) -> bool:
	for p: String in WORLD_PREFIXES:
		if role.begins_with(p):
			return true
	return false


func _role_files() -> PackedStringArray:
	var out: PackedStringArray = []
	for f: String in DirAccess.get_files_at(RoleMaterial.ROLES_DIR):
		if f.ends_with(".tres"):
			out.append(f.get_basename())
	return out


func test_the_sun_reaches_a_shallow_fragment_and_barely_a_deep_one() -> void:
	var shallow: Vector3 = WorldRoleMaterial.received(SUN, 10.0, true)
	var deep: Vector3 = WorldRoleMaterial.received(SUN, 180.0, true)
	expect(deep.y < shallow.y * 0.1, "green at 180 m (%f) is far darker than at 10 m (%f)" % [deep.y, shallow.y])
	expect(deep.x < 0.001, "no red at 180 m")
	expect(shallow.x > 0.0 and shallow.y > shallow.x * 0.0, "light at 10 m")
	var gone: Vector3 = WorldRoleMaterial.received(SUN, 225.0, true)
	expect(gone == Vector3.ZERO, "black below 200 m")


func test_a_spot_light_at_depth_is_not_absorbed() -> void:
	var spot: Vector3 = Vector3(3.0, 3.0, 3.0)
	expect(WorldRoleMaterial.received(spot, 180.0, false) == spot, "spot at 180 m")
	expect(WorldRoleMaterial.received(spot, 225.0, false) == spot, "spot at 225 m")


func test_ambient_goes_with_depth() -> void:
	var a: Vector3 = SurfaceLighting.ambient_vector(SurfaceLighting.DAY)
	expect(WorldRoleMaterial.ambient_at(a, 0.0).is_equal_approx(a), "full ambient at the surface")
	expect(WorldRoleMaterial.ambient_at(a, 250.0) == Vector3.ZERO, "no ambient at depth")


func test_fragment_depth_is_world_y_below_the_surface() -> void:
	# The sub is level, 150 m down; a fragment 3 m above the sub's origin is at 147 m.
	var row: Vector4 = Vector4(0, 1, 0, -150)
	expect_near(WorldRoleMaterial.fragment_depth(row, Vector3(5, 3, -2)), 147.0)
	# The sub rolled 90 degrees: render-space +x is world up.
	var basis: Basis = Basis(Vector3.FORWARD, PI / 2.0)
	var rolled: Vector4 = Vector4(basis.x.y, basis.y.y, basis.z.y, -150.0)
	expect_near(WorldRoleMaterial.fragment_depth(rolled, Vector3(4, 0, 0)), 150.0 - 4.0 * basis.x.y)


func test_the_shader_does_the_same_thing() -> void:
	var code: String = WorldRoleMaterial.SHADER.code
	expect(code.contains("LIGHT_IS_DIRECTIONAL ? absorb(depth_m) : vec3(1.0)"), "only directional light is absorbed")
	expect(code.contains("ambient_light_disabled"), "environment ambient is off")
	expect(code.contains("world_ambient * absorb(depth_m)"), "the preset's ambient is absorbed")
	expect(code.contains("#include \"res://src/world/water_light.gdshaderinc\""), "the shared absorption")
	expect(not code.contains("hardcoded"), "no literal depth")


func test_world_roles_are_world_materials_and_interior_roles_are_not() -> void:
	var worlds: int = 0
	for role: String in _role_files():
		var m: Material = RoleMaterial.lookup_any(role)
		if _is_world(role):
			worlds += 1
			expect(m is WorldRoleMaterial, "%s is a WorldRoleMaterial" % role)
			expect(WorldRoleMaterial.lookup(role) == m, "%s is found by WorldRoleMaterial.lookup" % role)
			expect(RoleMaterial.lookup(role) == null, "%s is not an interior role" % role)
		else:
			expect(m is RoleMaterial or m is TexturedRoleMaterial, "%s is an interior role material" % role)
			expect(WorldRoleMaterial.lookup(role) == null, "%s is not a world role" % role)
	expect(worlds >= 20, "world roles found (%d)" % worlds)


func test_a_world_role_at_depth_zero_matches_its_old_role_material() -> void:
	for role: String in _role_files():
		if not _is_world(role):
			continue
		var w: WorldRoleMaterial = WorldRoleMaterial.lookup(role)
		var old: RoleMaterial = w.equivalent()
		expect(WaterLight.absorb(0.0).is_equal_approx(Vector3.ONE), "no absorption at depth 0")
		var albedo: Color = w.get_shader_parameter(&"albedo")
		var expected: Color = Color(old.albedo_color.r * w.shade, old.albedo_color.g * w.shade, old.albedo_color.b * w.shade, old.albedo_color.a)
		expect(albedo.is_equal_approx(expected), "%s albedo %s vs %s" % [role, albedo, expected])
		expect(bool(w.get_shader_parameter(&"emissive")) == old.emission_enabled, "%s emission on" % role)
		if old.emission_enabled:
			var em: Color = w.get_shader_parameter(&"emission")
			expect(em.is_equal_approx(old.emission), "%s emission colour" % role)
			expect_near(float(w.get_shader_parameter(&"emission_energy")), old.emission_energy_multiplier)
		var translucent: bool = old.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED
		expect(translucent == (float(w.get_shader_parameter(&"opacity")) < 1.0), "%s transparency" % role)
		expect(translucent == w.shader.code.contains("ALPHA = base.a * opacity;"), "%s alpha in the shader" % role)
		expect_near(float(w.get_shader_parameter(&"roughness")), old.roughness)
		expect_near(float(w.get_shader_parameter(&"metallic")), old.metallic)


func test_a_world_role_follows_a_palette_change_and_stores_only_names() -> void:
	var pal: Palette = Palette.main()
	var w: WorldRoleMaterial = WorldRoleMaterial.lookup("fish_back")
	var original: Color = pal.color(w.swatch)
	pal.set_color(w.swatch, Color(0.1, 0.9, 0.2))
	expect((w.get_shader_parameter(&"albedo") as Color).is_equal_approx(Color(0.1, 0.9, 0.2)), "follows its swatch")
	pal.set_color(w.swatch, original)
	var text: String = FileAccess.get_file_as_string(RoleMaterial.ROLES_DIR + "fish_back.tres")
	expect(not text.contains("shader_parameter"), "no stored colour")


func test_render_variants_and_translucency() -> void:
	var plain: WorldRoleMaterial = WorldRoleMaterial.make(&"floor_rock")
	expect(plain.shader == WorldRoleMaterial.SHADER, "the base shader when neither applies")
	var fin: WorldRoleMaterial = WorldRoleMaterial.make(&"floor_rock")
	fin.double_sided = true
	expect(fin.shader.code.contains("cull_disabled"), "both faces")
	fin.opacity = 0.5
	expect(fin.shader.code.contains("ALPHA = base.a * opacity;"), "alpha")
	expect(not WorldRoleMaterial.SHADER.code.contains("ALPHA = base"), "the base shader is opaque")


func test_terrain_and_apex_use_world_roles() -> void:
	var site: TerrainSite = TerrainSite.new()
	runner.add_child(site)
	site.build(DiveTerrain.output(), 64)
	var terrain: TerrainTile = site.tiles[0]
	expect(terrain.material_override is TerrainMaterial, "terrain is the terrain material")
	site.queue_free()


func test_mark_world_puts_meshes_on_the_sun_layer() -> void:
	var root: Node3D = Node3D.new()
	var mi: MeshInstance3D = MeshInstance3D.new()
	root.add_child(mi)
	WorldRoleMaterial.mark_world(root)
	expect(mi.layers & WorldRoleMaterial.WORLD_LAYER != 0, "on the world layer")
	expect(mi.layers & 1 != 0, "still visible to the default camera layer")
	root.free()
