extends TestCase
## Masked roles (docs/palette.md, "Masked roles"): each mask class draws its role's swatch and finish, follows the
## palette and the role, and the trial hard suit names only roles that exist.

const SUIT_MATERIAL: String = "res://assets/models/equipment/hard_suit_tripo/materials/hard_suit_tripo.tres"
const SUIT_SCENE: String = "res://assets/models/equipment/hard_suit_tripo/hard_suit_tripo.tscn"


func _make() -> MaskedRoleMaterial:
	var m: MaskedRoleMaterial = MaskedRoleMaterial.new()
	var roles: Array[StringName] = [&"interior_panel", &"trim_black", &"lamp_work"]
	m.roles = roles
	return m


func test_each_class_draws_its_roles_swatch_and_follows_the_palette() -> void:
	var pal: Palette = Palette.main()
	var m: MaskedRoleMaterial = _make()
	var albedo: PackedColorArray = m.get_shader_parameter(&"role_albedo")
	expect(albedo.size() == MaskedRoleMaterial.MAX_ROLES, "one colour per class (%d)" % albedo.size())
	var panel: Color = pal.color(&"sub_grey")
	expect(albedo[0].is_equal_approx(Color(panel, 1.0)), "class 0 is interior_panel's swatch (%s)" % albedo[0])
	expect(albedo[1].is_equal_approx(Color(pal.color(&"sub_black"), 1.0)), "class 1 is trim_black's swatch")
	pal.set_color(&"sub_grey", Color(0.1, 0.9, 0.2))
	albedo = m.get_shader_parameter(&"role_albedo")
	expect(albedo[0].is_equal_approx(Color(0.1, 0.9, 0.2)), "a palette change reaches the class (%s)" % albedo[0])
	pal.set_color(&"sub_grey", panel)
	albedo = m.get_shader_parameter(&"role_albedo")
	expect(albedo[0].is_equal_approx(Color(panel, 1.0)), "and back")


func test_finish_and_glow_come_from_the_role() -> void:
	var pal: Palette = Palette.main()
	var m: MaskedRoleMaterial = _make()
	var panel: Material = RoleMaterial.lookup_any("interior_panel")
	expect(is_equal_approx(m.class_finish(0).x, float(panel.get(&"roughness"))), "class 0 has the role's roughness")
	var lamp: RoleMaterial = RoleMaterial.lookup_any("lamp_work") as RoleMaterial
	var want: Color = pal.color(lamp.glow) * lamp.emission_energy_multiplier
	var got: Color = m.class_emission(2)
	expect(is_equal_approx(got.r, want.r) and is_equal_approx(got.g, want.g) and is_equal_approx(got.b, want.b),
		"the lamp class emits its role's glow at the role's energy (%s)" % got)
	expect(m.class_emission(0) == Color.BLACK, "a role without glow emits nothing")
	var finish: PackedVector4Array = m.get_shader_parameter(&"role_finish")
	expect(is_equal_approx(finish[0].x, m.class_finish(0).x), "the finish reaches the shader")


func test_apply_re_reads_an_edited_role() -> void:
	var m: MaskedRoleMaterial = _make()
	var lamp: RoleMaterial = RoleMaterial.lookup_any("lamp_work") as RoleMaterial
	var original: float = lamp.roughness
	lamp.roughness = 0.321
	m.apply()
	var finish: PackedVector4Array = m.get_shader_parameter(&"role_finish")
	expect(is_equal_approx(finish[2].x, 0.321), "apply() re-reads an edited role's roughness (%s)" % finish[2].x)
	lamp.roughness = original
	m._refresh()
	finish = m.get_shader_parameter(&"role_finish")
	expect(is_equal_approx(finish[2].x, original), "the editor's per-frame check picks up the change back")


func test_missing_roles_draw_black_and_matte() -> void:
	var m: MaskedRoleMaterial = _make()
	var roles: Array[StringName] = [&"interior_panel", &"no_such_role"]
	m.roles = roles
	expect(m.class_color(1) == Color.BLACK, "an unknown role is black")
	expect(m.class_color(5) == Color.BLACK, "a class past the list is black")
	expect(m.class_finish(5) == Vector3(1.0, 0.0, 0.5), "and matte")


func test_a_saved_copy_takes_its_colours_from_the_palette_again() -> void:
	var pal: Palette = Palette.main()
	var m: MaskedRoleMaterial = _make()
	var path: String = "user://test_masked_role_material.tres"
	var panel: Color = pal.color(&"sub_grey")
	pal.set_color(&"sub_grey", Color(0.9, 0.1, 0.1))
	expect(ResourceSaver.save(m, path) == OK, "the material saves")
	pal.set_color(&"sub_grey", panel)
	var again: MaskedRoleMaterial = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as MaskedRoleMaterial
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	expect(again != null and again.roles == m.roles, "the role names are saved")
	if again == null:
		return
	var albedo: PackedColorArray = again.get_shader_parameter(&"role_albedo")
	expect(albedo[0].is_equal_approx(Color(panel, 1.0)), "a loaded copy draws the palette's colour, not a saved one (%s)" % albedo[0])


func test_the_trial_hard_suit_names_real_roles_and_wears_the_material() -> void:
	var m: MaskedRoleMaterial = load(SUIT_MATERIAL) as MaskedRoleMaterial
	expect(m != null, "the suit's material is a MaskedRoleMaterial")
	if m == null:
		return
	expect(m.roles.size() == MaskedRoleMaterial.MAX_ROLES, "it names a role for every class (%d)" % m.roles.size())
	for i: int in range(m.roles.size()):
		expect(m.role_material(i) != null, "class %d's role exists (%s)" % [i, m.roles[i]])
	expect(m.mask_a != null and m.mask_b != null and m.baked_normal != null, "masks and normal map are set")
	var suit: HardSuitTripo = (load(SUIT_SCENE) as PackedScene).instantiate() as HardSuitTripo
	runner.add_child(suit)
	var meshes: Array[Node] = suit.find_children("*", "MeshInstance3D", true, false)
	expect(meshes.size() == 16, "the suit has its 16 parts (%d)" % meshes.size())
	for n: Node in meshes:
		expect((n as MeshInstance3D).material_override == m, "%s draws with the masked material" % n.name)
	expect(suit.find_children("*", "Skeleton3D", true, false).size() == 1, "one skeleton")
	suit.set_crew_slot(3)
	expect(suit.material != m and suit.material.roles[HardSuitTripo.BAND_CLASS] == &"crew_band_3",
		"a crew slot swaps the band role on the suit's own copy")
	expect(m.roles[HardSuitTripo.BAND_CLASS] == &"crew_band_2", "and leaves the shared material alone")
	suit.queue_free()
