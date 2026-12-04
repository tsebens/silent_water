extends TestCase
## The look-dev depth and day/night node sets the same world globals SurfaceLighting does.

const SCENE: String = "res://assets/palette/lookdev/lookdev.tscn"


## The value the node pushed for a global; where the renderer keeps globals, the real one must equal it.
func _global(node: LookdevDepth, n: StringName) -> Variant:
	var real: Variant = RenderingServer.global_shader_parameter_get(n)
	if real != null:
		expect(real == node.pushed[n], "the renderer holds what was pushed for " + n)
	return node.pushed[n]


func test_globals_match_surface_lighting_at_each_depth_and_preset() -> void:
	var root: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(root)
	var node: LookdevDepth = root.get_node("Depth") as LookdevDepth
	var key: DirectionalLight3D = root.get_node("Key") as DirectionalLight3D
	for night: bool in [false, true]:
		node.preset = LookdevDepth.Preset.NIGHT if night else LookdevDepth.Preset.DAY
		var p: LightPreset = SurfaceLighting.NIGHT if night else SurfaceLighting.DAY
		for d: float in [0.0, 50.0, 200.0]:
			node.depth_m = d
			var tag: String = "%s %.0f m" % [p.preset_name, d]
			# What SurfaceLighting pushes for a sub at that depth, read back from the same globals.
			var got_row: Vector4 = _global(node, WorldRoleMaterial.DEPTH_ROW) as Vector4
			# Depth the shader computes for the diorama origin: the node's row at the root's own position.
			var depth_seen: float = -(got_row.y * root.position.y + got_row.w)
			expect_near(depth_seen, d)
			expect(got_row == SurfaceLighting.depth_row_of(Transform3D.IDENTITY), "identity depth row, " + tag)
			var a: Vector3 = _global(node, WorldRoleMaterial.AMBIENT) as Vector3
			expect(a.is_equal_approx(SurfaceLighting.ambient_vector(p)), "ambient, " + tag)
			var sc: Color = WaterPath.scatter_base(p)
			var s: Vector3 = _global(node, SurfaceLighting.SCATTER_BASE) as Vector3
			expect(s.is_equal_approx(Vector3(sc.r, sc.g, sc.b)), "scatter base, " + tag)
			expect_near(key.light_energy, p.sun_energy)
			expect(key.light_color.is_equal_approx(p.light_color), "key colour, " + tag)
	root.queue_free()
