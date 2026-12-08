extends TestCase
## The look-dev scene (assets/palette/lookdev/look_dev.tscn): it loads, shows a labelled sample for every interior role, holds the
## real assets, and the three light presets switch.


func _scene() -> LookDev:
	var ps: PackedScene = load("res://assets/palette/lookdev/look_dev.tscn") as PackedScene
	expect(ps != null, "scene loads")
	var lab: LookDev = ps.instantiate() as LookDev
	runner.add_child(lab)
	return lab


func test_one_labelled_sample_per_interior_role() -> void:
	var lab: LookDev = _scene()
	var roles: Array[StringName] = LookDev.interior_roles()
	expect(roles.size() > 10, "found the interior roles")
	for role: StringName in roles:
		var s: Node = lab.samples.get_node_or_null("Sample_%s" % role)
		expect(s != null, "sample for role %s" % role)
		if s == null:
			continue
		var label: Label3D = s.get_node_or_null("Label") as Label3D
		expect(label != null and label.text == String(role), "label for role %s" % role)
		var mi: MeshInstance3D = s.get_node("Panel") as MeshInstance3D
		expect(mi.material_override == RoleMaterial.lookup(String(role)), "sample %s wears its role" % role)
	expect_eq(lab.samples.get_child_count(), roles.size(), "no sample without a role")
	lab.free()


func test_real_assets_load() -> void:
	var lab: LookDev = _scene()
	for spec: Dictionary in LookDev.REAL_ASSETS:
		expect(lab.assets.get_node_or_null(String(spec["name"])) != null, "%s instance" % spec["name"])
	lab.free()


func test_light_presets_switch() -> void:
	var lab: LookDev = _scene()
	for i: int in LookDev.PRESETS.size():
		lab.set_preset(i)
		expect_eq(lab.preset, i, "preset index")
		expect_eq(lab.key_light.light_color, Palette.main().color(LookDev.PRESETS[i]["swatch"]), "light colour %d" % i)
		expect_eq(lab.selector.selected, i, "selector follows")
	lab.free()
