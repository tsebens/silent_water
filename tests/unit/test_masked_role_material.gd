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


func test_wear_is_off_without_a_profile_and_takes_the_worn_roles_surface_with_one() -> void:
	var pal: Palette = Palette.main()
	var m: MaskedRoleMaterial = _make()
	expect(m.get_shader_parameter(&"wear_enabled") == false, "no profile: wear is off")
	var profile: WearProfile = WearProfile.new()
	m.wear = profile
	expect(m.get_shader_parameter(&"wear_enabled") == false, "a profile with no worn role: wear is off")
	profile.worn_role = &"no_such_role"
	expect(m.get_shader_parameter(&"wear_enabled") == false, "an unknown worn role: wear is off")
	profile.worn_role = &"hull_metal"
	expect(m.get_shader_parameter(&"wear_enabled") == true, "a worn role turns wear on")
	var metal: Material = RoleMaterial.lookup_any("hull_metal")
	var swatch: StringName = metal.get(&"swatch") as StringName
	var worn: Color = m.get_shader_parameter(&"worn_albedo")
	expect(worn.is_equal_approx(Color(pal.color(swatch), 1.0)), "the worn colour is the worn role's swatch (%s)" % worn)
	var finish: Vector4 = m.get_shader_parameter(&"worn_finish")
	expect(is_equal_approx(finish.x, float(metal.get(&"roughness"))) and is_equal_approx(finish.y, float(metal.get(&"metallic"))),
		"the worn finish is the worn role's roughness and metallic (%s)" % finish)


func test_one_profile_drives_every_material_that_shares_it() -> void:
	var profile: WearProfile = WearProfile.new()
	var a: MaskedRoleMaterial = _make()
	var b: MaskedRoleMaterial = _make()
	a.wear = profile
	b.wear = profile
	profile.edge_lo = 0.3
	profile.ao_protects = 0.25
	for m: MaskedRoleMaterial in [a, b]:
		expect(is_equal_approx(float(m.get_shader_parameter(&"edge_lo")), 0.3), "an edit to the profile reaches edge_lo")
		expect(is_equal_approx(float(m.get_shader_parameter(&"ao_protects")), 0.25), "and ao_protects")
	b.wear = null
	profile.edge_lo = 0.4
	expect(is_equal_approx(float(a.get_shader_parameter(&"edge_lo")), 0.4), "the material still on the profile follows it")
	expect(is_equal_approx(float(b.get_shader_parameter(&"edge_lo")), 0.15), "one taken off it returns to the defaults and stops following")
	a.show_mask = true
	expect(a.get_shader_parameter(&"show_mask") == true and b.get_shader_parameter(&"show_mask") == false,
		"the debug view is each material's own")


func test_each_class_wears_by_the_profiles_gain() -> void:
	var m: MaskedRoleMaterial = _make()
	var finish: PackedVector4Array = m.get_shader_parameter(&"role_finish")
	expect(is_equal_approx(finish[0].w, 0.0), "no profile: no class wears")
	var profile: WearProfile = WearProfile.new()
	m.wear = profile
	finish = m.get_shader_parameter(&"role_finish")
	expect(is_equal_approx(finish[0].w, 1.0), "a profile with no gains: every class wears fully")
	var gains: Array[float] = [1.0, 0.0, 2.5]
	profile.gains = gains
	finish = m.get_shader_parameter(&"role_finish")
	expect(is_equal_approx(finish[0].w, 1.0) and is_equal_approx(finish[1].w, 0.0), "the gain rides in the finish's w")
	expect(is_equal_approx(finish[2].w, 1.0), "a gain is held to 0..1 (%s)" % finish[2].w)
	expect(is_equal_approx(finish[5].w, 1.0), "a class past the list wears fully")


func test_the_standard_class_order_matches_the_masks() -> void:
	expect(MaskedRoleMaterial.Class.size() == MaskedRoleMaterial.MAX_ROLES, "one name per class")
	expect(MaskedRoleMaterial.Class.BASE == 0, "the base is what the masks leave")
	expect(MaskedRoleMaterial.Class.SOFT == 1 and MaskedRoleMaterial.Class.ACCENT == 2
		and MaskedRoleMaterial.Class.IDENTITY == 3, "mask_a is soft, accent, identity")
	expect(MaskedRoleMaterial.Class.MARKING == 4 and MaskedRoleMaterial.Class.GLASS == 5
		and MaskedRoleMaterial.Class.LAMP == 6, "mask_b is marking, glass, lamp")
	var profile: WearProfile = load("res://assets/materials/wear/painted_metal.tres") as WearProfile
	expect(profile != null and profile.gains.size() == MaskedRoleMaterial.MAX_ROLES, "painted metal has a gain per class")
	if profile == null:
		return
	for c: int in [MaskedRoleMaterial.Class.SOFT, MaskedRoleMaterial.Class.GLASS, MaskedRoleMaterial.Class.LAMP]:
		expect(is_zero_approx(profile.gain(c)), "class %d (rubber, glass, lamps) never wears" % c)
	expect(profile.gain(MaskedRoleMaterial.Class.BASE) > 0.0, "the painted base wears")


func test_the_trial_hard_suit_names_real_roles_and_wears_the_material() -> void:
	var m: MaskedRoleMaterial = load(SUIT_MATERIAL) as MaskedRoleMaterial
	expect(m != null, "the suit's material is a MaskedRoleMaterial")
	if m == null:
		return
	expect(m.roles.size() == MaskedRoleMaterial.MAX_ROLES, "it names a role for every class (%d)" % m.roles.size())
	for i: int in range(m.roles.size()):
		expect(m.role_material(i) != null, "class %d's role exists (%s)" % [i, m.roles[i]])
	expect(m.mask_a != null and m.mask_b != null and m.baked_normal != null, "masks and normal map are set")
	expect(m.ao_map != null and m.edge_map != null, "occlusion and edge maps are set")
	expect(m.wear != null and m.wear.resource_path == "res://assets/materials/wear/painted_metal.tres",
		"it wears by the shared painted-metal profile")
	expect(m.worn_material() != null, "the profile's worn role exists")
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
	expect(suit.material.wear == m.wear, "the copy still shares the wear profile")
	suit.queue_free()


func test_the_trial_hard_suits_test_motions_move_its_rig() -> void:
	var suit: HardSuitTripo = (load(SUIT_SCENE) as PackedScene).instantiate() as HardSuitTripo
	runner.add_child(suit)
	var player: AnimationPlayer = HardSuitTripoDemo.add_test_motions(suit)
	expect(player != null and player.has_animation(&"walk") and player.has_animation(&"reach"), "walk and reach are built")
	if player == null:
		suit.queue_free()
		return
	var skeleton: Skeleton3D = suit.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	for motion: StringName in [&"walk", &"reach"]:
		var anim: Animation = player.get_animation(motion)
		expect(anim.get_track_count() >= 5, "%s has its tracks (%d)" % [motion, anim.get_track_count()])
		for t: int in range(anim.get_track_count()):
			expect(suit.has_node(NodePath(anim.track_get_path(t).get_concatenated_names()))
				and skeleton.find_bone(anim.track_get_path(t).get_concatenated_subnames()) >= 0,
				"%s track %d names a bone of the rig (%s)" % [motion, t, anim.track_get_path(t)])
	var arm: int = skeleton.find_bone("L_Upperarm")
	var rest: Quaternion = skeleton.get_bone_rest(arm).basis.get_rotation_quaternion()
	player.play(&"reach")
	player.seek(0.0, true)
	expect(skeleton.get_bone_pose_rotation(arm).is_equal_approx(rest), "reach starts at the rest pose")
	player.seek(1.5, true)
	var raised: float = rad_to_deg(skeleton.get_bone_pose_rotation(arm).angle_to(rest))
	expect(absf(raised - 65.0) < 1.0, "halfway through, the upper arm is raised 65 degrees (%.1f)" % raised)
	suit.queue_free()


func test_the_trial_hard_suits_rigid_parts_follow_one_bone() -> void:
	var suit: HardSuitTripo = (load(SUIT_SCENE) as PackedScene).instantiate() as HardSuitTripo
	runner.add_child(suit)
	var skeleton: Skeleton3D = suit.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	# (the helmet is left out: its rubber neck ring blends to the torso)
	var want: Dictionary = {"tripo_part_6": "Spine02", "tripo_part_7": "Spine02",
		"tripo_part_10": "L_Upperarm", "tripo_part_11": "R_Upperarm", "tripo_part_12": "Spine02"}
	var seen: int = 0
	for n: Node in suit.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n as MeshInstance3D
		if not want.has(String(mi.name)):
			continue
		seen += 1
		var arrays: Array = mi.mesh.surface_get_arrays(0)
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var per: int = bones.size() / (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		var bone: int = mi.skin.get_bind_bone(bones[0]) if mi.skin.get_bind_bone(bones[0]) >= 0 else skeleton.find_bone(mi.skin.get_bind_name(bones[0]))
		var single: bool = true
		for v: int in range(0, bones.size(), per):
			if bones[v] != bones[0] or not is_equal_approx(weights[v], 1.0):
				single = false
				break
		expect(single, "%s follows one bone at weight 1" % mi.name)
		expect(skeleton.get_bone_name(bone) == String(want[String(mi.name)]),
			"%s follows %s (%s)" % [mi.name, want[String(mi.name)], skeleton.get_bone_name(bone)])
	expect(seen == want.size(), "the rigid parts are all there (%d)" % seen)
	suit.queue_free()


func test_the_dive_suit_from_the_same_route_loads_and_moves() -> void:
	var m: MaskedRoleMaterial = load("res://assets/models/equipment/dive_suit_tripo/materials/dive_suit_tripo.tres") as MaskedRoleMaterial
	expect(m != null and m.roles.size() == MaskedRoleMaterial.MAX_ROLES, "the dive suit's material names a role for every class")
	if m == null:
		return
	expect(m.mask_a != null and m.mask_b != null and m.baked_normal != null and m.ao_map != null and m.edge_map != null,
		"its five maps are set")
	expect(m.worn_material() != null, "it wears by a profile with a real worn role")
	var suit: HardSuitTripo = (load("res://assets/models/equipment/dive_suit_tripo/dive_suit_tripo.tscn") as PackedScene).instantiate() as HardSuitTripo
	runner.add_child(suit)
	var meshes: Array[Node] = suit.find_children("*", "MeshInstance3D", true, false)
	expect(meshes.size() == 22, "the dive suit has its 22 parts (%d)" % meshes.size())
	for n: Node in meshes:
		expect((n as MeshInstance3D).material_override == m, "%s draws with the masked material" % n.name)
	var player: AnimationPlayer = HardSuitTripoDemo.add_test_motions(suit)
	expect(player != null and player.get_animation(&"walk").get_track_count() >= 5, "the test motions find the same rig's bones")
	suit.queue_free()
