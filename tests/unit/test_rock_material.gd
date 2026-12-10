extends TestCase
## The rock material (#1880): palette-only colours, a material per rock role, bound to every rock mesh in a built
## decoration tile, and edge wear / crevice depth moving the colour the right way.

const DIR: String = "res://src/terrain/decoration/"
const RE_LITERAL: String = "Color\\s*\\(|#[0-9a-fA-F]{6}\\b|tint_\\w+\\s*(:[^=]*)?=\\s*vec3"


func _def(id: StringName) -> DecorationDef:
	for d: DecorationDef in DecorationRegistry.load_dir().entries():
		if d.id == id:
			return d
	return null


func test_no_colour_literals() -> void:
	var re: RegEx = RegEx.new()
	re.compile(RE_LITERAL)
	for f: String in ["rock_material.gd", "rock.gdshader"]:
		var src: String = FileAccess.get_file_as_string(DIR + f)
		expect(not src.is_empty(), "%s reads" % f)
		for line: String in src.split("\n"):
			if line.strip_edges().begins_with("//") or line.strip_edges().begins_with("##"):
				continue
			expect(re.search(line) == null, "%s has no colour literal: %s" % [f, line.strip_edges()])


func test_each_role_resolves_to_a_material() -> void:
	expect_eq(RockMaterial.ROLES.size(), 3)
	for r: StringName in RockMaterial.ROLES:
		var m: RockMaterial = RockMaterial.for_role(r)
		expect(m != null and m.shader != null, "%s has a material" % r)
		expect(RockMaterial.for_role(r) == m, "%s is shared" % r)
		var want: Color = Palette.main().color(r)
		var got: Vector3 = m.get_shader_parameter(&"tint_base") as Vector3
		expect_near(got.x, want.r, 0.001)
		expect_near(got.y, want.g, 0.001)
	expect(RockMaterial.for_role(&"floor_mud") == null, "not a rock role")


func _placed(def: DecorationDef, i: int) -> Decorator.Placed:
	var p: Decorator.Placed = Decorator.Placed.new()
	p.def = def
	p.transform = Transform3D(Basis.IDENTITY, Vector3(i * 3.0, 0.0, 0.0))
	return p


func test_tile_rocks_carry_the_rock_material() -> void:
	var cache: Dictionary = {}
	var list: Array[Decorator.Placed] = []
	for id: StringName in [&"rock_gravel", &"rock_cobbles", &"rock_boulders", &"rock_large"]:
		var d: DecorationDef = _def(id)
		expect(d != null, "%s registered" % id)
		if d != null:
			list.append(_placed(d, list.size()))
	var tile: DecoratorTile = DecoratorTile.new()
	tile.build(list, cache)
	expect(tile.batches.size() >= 4, "batches built")
	var surfaces: int = 0
	for b: MultiMeshInstance3D in tile.batches:
		var mesh: Mesh = b.multimesh.mesh
		for i: int in range(mesh.get_surface_count()):
			surfaces += 1
			expect(mesh.surface_get_material(i) is RockMaterial, "%s surface %d is a RockMaterial" % [b.name, i])
	expect(surfaces > 0)
	tile.free()


func test_wear_and_crevice_move_the_colour() -> void:
	for r: StringName in RockMaterial.ROLES:
		var flat: Color = RockMaterial.albedo(r, 0.0, 0.0)
		var worn: Color = RockMaterial.albedo(r, 1.0, 0.0)
		var deep: Color = RockMaterial.albedo(r, 0.0, 1.0)
		expect_near(flat.r, Palette.main().color(r).r, 0.001)
		if r != &"floor_rock_light":
			expect(worn.get_luminance() > flat.get_luminance(), "%s lightens with wear" % r)
		if r != &"floor_rock_black":
			expect(deep.get_luminance() < flat.get_luminance(), "%s darkens in crevices" % r)


func test_shader_reads_vertex_data_and_has_no_per_frame_gdscript() -> void:
	var src: String = FileAccess.get_file_as_string(DIR + "rock.gdshader")
	expect(src.contains("COLOR"), "the shader reads the vertex colour")
	var gd: String = FileAccess.get_file_as_string(DIR + "rock_material.gd")
	expect(not gd.contains("_process"), "no per-frame GDScript")
	expect(not src.contains("sampler2D"), "no texture reads")


func test_silt_comes_from_the_biome() -> void:
	expect_near(Decorator.rock_silt_of(&"mud_flat"), 1.0, 0.001)
	expect(Decorator.rock_silt_of(&"sediment_plain") > 0.0, "sediment plain has some silt")
	expect_near(Decorator.rock_silt_of(&"hard_ground"), 0.0, 0.001)
	expect_near(Decorator.rock_silt_of(&"no_such_biome"), 0.0, 0.001)
	var m: RockMaterial = RockMaterial.for_role(&"floor_rock")
	var got: Vector3 = m.get_shader_parameter(&"tint_silt") as Vector3
	expect_near(got.y, Palette.main().color(&"floor_silt").g, 0.001)


func test_tile_batches_carry_each_rocks_silt() -> void:
	var d: DecorationDef = _def(&"rock_cobbles")
	expect(d != null, "rock_cobbles registered")
	if d == null:
		return
	var list: Array[Decorator.Placed] = []
	for i: int in range(3):
		var p: Decorator.Placed = _placed(d, i)
		p.variant = 0
		p.silt = 0.25 * float(i + 1)
		list.append(p)
	var tile: DecoratorTile = DecoratorTile.new()
	tile.build(list, {})
	expect(not tile.batches.is_empty(), "batches built")
	for bi: int in range(tile.batches.size()):
		var b: MultiMeshInstance3D = tile.batches[bi]
		expect(b.multimesh.use_custom_data, "%s carries custom data" % b.name)
		var seen: Array[float] = []
		for c: Color in tile.batch_customs(bi):
			seen.append(snappedf(c.r, 0.01))
			expect_near(c.g, d.burial_depth, 0.001)
		seen.sort()
		expect_eq(seen, [0.25, 0.5, 0.75] as Array[float])
	tile.free()


func test_shader_draws_cracks_and_silt_from_its_inputs() -> void:
	var src: String = FileAccess.get_file_as_string(DIR + "rock.gdshader")
	expect(src.contains("rock_data.a"), "crack cell size from COLOR alpha")
	expect(src.contains("INSTANCE_CUSTOM"), "silt from the instance's custom data")
