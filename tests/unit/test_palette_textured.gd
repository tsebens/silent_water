extends TestCase
## Textured interior roles (docs/palette.md, "Textured roles"): the swatch reaches the shader, a palette change
## updates it, the shader and textures carry no colour, and untextured roles stay plain RoleMaterials.

const SHADER_FILE: String = "res://src/palette/shaders/textured_role.gdshader"
const TEXTURED: Array[String] = ["hull_metal", "interior_panel", "deck", "interior_dark", "upholstery", "trim_black",
		"control_interface"]


func test_swatch_colour_reaches_the_shader_and_follows_the_palette() -> void:
	var pal: Palette = Palette.main()
	for role: String in TEXTURED:
		var m: TexturedRoleMaterial = RoleMaterial.lookup(role) as TexturedRoleMaterial
		expect(m != null, "%s is a textured role" % role)
		if m == null:
			continue
		var original: Color = pal.color(m.swatch)
		var got: Color = m.get_shader_parameter(&"albedo")
		expect(got.is_equal_approx(original), "%s: swatch reaches the shader (%s)" % [role, got])
		pal.set_color(m.swatch, Color(0.1, 0.9, 0.2))
		got = m.get_shader_parameter(&"albedo")
		expect(got.is_equal_approx(Color(0.1, 0.9, 0.2)), "%s: palette change updates it" % role)
		pal.set_color(m.swatch, original)
		got = m.get_shader_parameter(&"albedo")
		expect(got.is_equal_approx(original), "%s: and back" % role)


func test_textures_wear_and_scale_reach_the_shader() -> void:
	for role: String in TEXTURED:
		var m: TexturedRoleMaterial = RoleMaterial.lookup(role) as TexturedRoleMaterial
		expect(m.get_shader_parameter(&"detail_map") == m.detail and m.detail != null, "%s detail" % role)
		expect(m.get_shader_parameter(&"normal_map") == m.normal and m.normal != null, "%s normal" % role)
		expect(m.get_shader_parameter(&"roughness_map") == m.roughness_map and m.roughness_map != null, "%s roughness" % role)
		expect(m.worn_detail != null and m.worn_normal != null and m.worn_roughness_map != null, "%s has the worn variant" % role)
		expect(m.get_shader_parameter(&"worn_detail_map") == m.worn_detail, "%s worn detail" % role)
		expect_near(float(m.get_shader_parameter(&"wear")), m.wear, 0.0001, "%s wear" % role)
		expect_near(float(m.get_shader_parameter(&"grain_scale")), m.grain_scale, 0.0001, "%s scale" % role)
		var copy: TexturedRoleMaterial = m.duplicate() as TexturedRoleMaterial
		copy.wear = 0.8
		expect_near(float(copy.get_shader_parameter(&"wear")), 0.8, 0.0001, "%s wear edit reaches the shader" % role)


func test_glow_and_opacity_work_as_in_role_material() -> void:
	var m: TexturedRoleMaterial = TexturedRoleMaterial.new()
	m.swatch = &"sub_grey"
	expect(m.shader == TexturedRoleMaterial.SHADER, "opaque uses the base shader")
	expect(m.get_shader_parameter(&"emissive") == false, "no glow")
	m.glow = &"light_readout"
	expect(m.get_shader_parameter(&"emissive") == true, "glow on")
	var e: Color = m.get_shader_parameter(&"emission")
	expect(e.is_equal_approx(Palette.main().color(&"light_readout")), "emits its light swatch")
	m.opacity = 0.5
	expect(m.shader != TexturedRoleMaterial.SHADER and m.shader.code.contains("ALPHA = opacity;"), "translucent variant")
	var a: Color = m.get_shader_parameter(&"albedo")
	expect_near(a.a, 0.5, 0.0001, "albedo carries the opacity")


func test_textured_roles_return_the_textured_material_and_others_the_plain_one() -> void:
	expect(TEXTURED.size() == 7, "seven textured roles")
	for role: String in TEXTURED:
		expect(RoleMaterial.lookup(role) is TexturedRoleMaterial, "%s is a TexturedRoleMaterial" % role)
	for role: String in ["button", "lever", "label_plate"]:
		var m: Material = RoleMaterial.lookup(role)
		expect(m is RoleMaterial and not (m is TexturedRoleMaterial), "%s is still a plain RoleMaterial" % role)
	var btn: RoleMaterial = RoleMaterial.lookup("button") as RoleMaterial
	expect(btn.albedo_texture == null and btn.albedo_color.is_equal_approx(Palette.main().color(btn.swatch)), "button albedo is its swatch")


func test_control_frames_are_the_most_worn() -> void:
	var control: float = (RoleMaterial.lookup("control_interface") as TexturedRoleMaterial).wear
	for role: String in TEXTURED:
		if role != "control_interface":
			expect(control > (RoleMaterial.lookup(role) as TexturedRoleMaterial).wear, "control_interface is more worn than %s" % role)


func test_the_information_cyan_stays_off_textured_roles() -> void:
	for role: String in TEXTURED:
		var m: TexturedRoleMaterial = RoleMaterial.lookup(role) as TexturedRoleMaterial
		expect(not Palette.in_information_band(Palette.main().color(m.swatch)), "%s is not information cyan" % role)
		expect(m.glow == &"", "%s does not glow" % role)


func test_shader_has_no_colour_literals() -> void:
	var code: String = FileAccess.get_file_as_string(SHADER_FILE)
	var re: RegEx = RegEx.new()
	# A vec4 built only from numbers (vec4(1.0), vec4(0.2, 0.3, 0.4, 1.0)) or a hex colour; vec4(VERTEX, 1.0) is fine.
	re.compile("vec4\\s*\\(\\s*[0-9.]+\\s*[,)]|#[0-9a-fA-F]{6}")
	for line: String in code.split("\n"):
		var code_part: String = line.get_slice("//", 0)
		expect(re.search(code_part) == null, "no colour literal in: %s" % line.strip_edges())


func test_textures_of_textured_roles_carry_no_colour() -> void:
	for role: String in TEXTURED:
		var m: TexturedRoleMaterial = RoleMaterial.lookup(role) as TexturedRoleMaterial
		for tex: Texture2D in [m.detail, m.roughness_map, m.worn_detail, m.worn_roughness_map]:
			var img: Image = tex.get_image()
			expect(img != null, "%s loads" % tex.resource_path)
			var grey: bool = true
			for y: int in range(0, img.get_height(), 7):
				for x: int in range(0, img.get_width(), 5):
					var c: Color = img.get_pixel(x, y)
					if absf(c.r - c.g) > 0.004 or absf(c.g - c.b) > 0.004:
						grey = false
			expect(grey, "%s is greyscale" % tex.resource_path)


func test_uniform_wear_role_does_not_sample_its_worn_maps() -> void:
	var m: TexturedRoleMaterial = TexturedRoleMaterial.new()
	m.swatch = &"sub_grey"
	m.wear = 0.2
	expect(not m.blends_wear(), "no baked weight and no crease term: uniform")
	expect(m.sample_count() == TexturedRoleMaterial.PLANES * TexturedRoleMaterial.MAPS, "one map set: 6 samples")
	expect(not m.shader.code.contains("#define WEAR_BLEND"), "the uniform permutation has no blend")
	m.detail = load("res://assets/palette/textures/tread_plate/tread_plate_detail.png") as Texture2D
	m.worn_detail = load("res://assets/palette/textures/tread_plate/tread_plate_worn_detail.png") as Texture2D
	m.wear = 0.2
	expect(m.get_shader_parameter(&"detail_map") == m.detail, "low uniform wear reads the base set")
	m.wear = 0.8
	expect(m.get_shader_parameter(&"detail_map") == m.worn_detail, "high uniform wear reads the worn set")
	m.baked_wear = true
	expect(m.blends_wear() and m.sample_count() == 12, "a baked weight blends both sets: 12 samples")
	expect(m.shader.code.contains("#define WEAR_BLEND"), "the blend permutation")
	expect(m.get_shader_parameter(&"detail_map") == m.detail, "the blend permutation binds the base set")
	var e: TexturedRoleMaterial = TexturedRoleMaterial.new()
	e.edge_wear = 0.3
	expect(e.blends_wear(), "the crease term needs both sets")


func test_interior_roles_stay_below_eighteen_samples() -> void:
	for role: String in TEXTURED:
		var m: TexturedRoleMaterial = RoleMaterial.lookup(role) as TexturedRoleMaterial
		expect(m.sample_count() < 18, "%s: %d samples" % [role, m.sample_count()])
	for role: String in ["deck", "hull_metal", "control_interface"]:
		expect((RoleMaterial.lookup(role) as TexturedRoleMaterial).baked_wear, "%s carries a baked weight" % role)


const DEFAULT_METAL_ROLES: Array[String] = ["interior_dark", "upholstery", "trim_black"]
## The only roles that keep a pitted detail map of their own; every other textured role uses default_metal.
const OWN_DETAIL: Dictionary[String, String] = {
	"hull_metal": "hull_plate", "deck": "tread_plate", "control_interface": "orange_paint", "interior_panel": "matte_panel",
}


func _surface_of(m: TexturedRoleMaterial) -> String:
	return m.detail.resource_path.get_file().trim_suffix("_detail.png")


func test_dark_seat_and_trim_roles_share_the_default_metal_maps() -> void:
	for role: String in DEFAULT_METAL_ROLES:
		var m: TexturedRoleMaterial = RoleMaterial.lookup(role) as TexturedRoleMaterial
		expect_eq(_surface_of(m), "default_metal", "%s uses default_metal" % role)
		expect(m.normal.resource_path.ends_with("default_metal_normal.png"), "%s normal" % role)
		expect(m.roughness_map.resource_path.ends_with("default_metal_roughness.png"), "%s roughness" % role)
		expect(m.worn_detail.resource_path.ends_with("default_metal_worn_detail.png"), "%s worn detail" % role)
		expect(m.worn_normal.resource_path.ends_with("default_metal_worn_normal.png"), "%s worn normal" % role)
		expect(m.worn_roughness_map.resource_path.ends_with("default_metal_worn_roughness.png"), "%s worn roughness" % role)


func test_default_metal_is_glossier_than_matte_panel() -> void:
	var dm: Image = (load("res://assets/palette/textures/default_metal/default_metal_roughness.png") as Texture2D).get_image()
	var mp: Image = (load("res://assets/palette/textures/matte_panel/matte_panel_roughness.png") as Texture2D).get_image()
	var a: float = 0.0
	var b: float = 0.0
	for y: int in range(0, 256, 4):
		for x: int in range(0, 256, 4):
			a += dm.get_pixel(x, y).r
			b += mp.get_pixel(x, y).r
	expect(a < b, "default_metal base roughness is below matte_panel's (%f vs %f)" % [a / 4096.0, b / 4096.0])


func test_only_four_roles_carry_their_own_pitted_detail_map() -> void:
	var dir: DirAccess = DirAccess.open("res://assets/palette/roles")
	var seen: int = 0
	for f: String in dir.get_files():
		if not f.ends_with(".tres"):
			continue
		var m: TexturedRoleMaterial = load("res://assets/palette/roles/" + f) as TexturedRoleMaterial
		if m == null or m.detail == null:
			continue
		seen += 1
		var role: String = f.get_basename()
		var surface: String = _surface_of(m)
		if OWN_DETAIL.has(role):
			expect_eq(surface, OWN_DETAIL[role], "%s keeps its own map" % role)
		else:
			expect_eq(surface, "default_metal", "%s uses the default metal, not its own map" % role)
	expect(seen >= 7, "walked the textured roles (%d)" % seen)
