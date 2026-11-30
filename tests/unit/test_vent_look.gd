extends TestCase
## The vent look (#1305): every vent scene loads, active chimneys carry exactly one plume (at most 150 particles, no
## collision), dead chimneys and mounds none, shapes keep their collision; the vent material takes palette swatches,
## never emits and keeps the world's sun-path absorption.

const DIR: String = "res://assets/decorations/vents/"
const MANIFEST: String = "res://tools/rockgen/chimney_manifest.json"
const SRC_DIR: String = "res://src/terrain/decoration/"


func _entries() -> Array:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST)) as Dictionary
	return data["entries"] as Array


func _collect(n: Node, all: Array[Node]) -> void:
	all.append(n)
	for c: Node in n.get_children():
		_collect(c, all)


func test_every_vent_scene_loads_with_the_right_plumes_and_collision() -> void:
	var count: int = 0
	for e: Dictionary in _entries():
		var file: String = (e["file"] as String).get_basename() + ".tscn"
		var scene: PackedScene = load(DIR + file) as PackedScene
		expect(scene != null, "%s loads" % file)
		if scene == null:
			continue
		count += 1
		var root: Node = scene.instantiate()
		runner.add_child(root)
		var all: Array[Node] = []
		_collect(root, all)
		var plumes: int = 0
		var shapes: int = 0
		for n: Node in all:
			if n is GPUParticles3D or n is CPUParticles3D:
				plumes += 1
				expect(n is VentPlume, "%s: the particles are a VentPlume" % file)
				expect((n as GPUParticles3D).amount <= VentPlume.MAX_PARTICLES, "%s: at most the particle budget" % file)
				expect(n.get_children().is_empty(), "%s: the plume has no children" % file)
			if n is CollisionShape3D:
				shapes += 1
			expect(not (n is CollisionObject3D and n.get_parent() is VentPlume), "%s: plume has no collision" % file)
		expect_eq(plumes, 1 if e["kind"] == "active" else 0, "%s plume count" % file)
		var plume_shapes: int = 0
		for n: Node in all:
			if n is VentPlume:
				for d: Node in n.find_children("*", "CollisionShape3D", true, false):
					plume_shapes += 1
		expect_eq(plume_shapes, 0, "%s: no collision shape under the plume" % file)
		expect(shapes >= 1, "%s keeps its collision" % file)
		root.queue_free()
	expect_eq(count, _entries().size(), "every vent has a scene")


func test_the_particle_budget_is_stated_in_vent_plume() -> void:
	expect_eq(VentPlume.MAX_PARTICLES, 150, "150 particles per plume")
	var plume: VentPlume = VentPlume.new()
	expect_eq(plume.amount, 150, "default amount is the budget")
	plume.count = 100000
	expect_eq(plume.amount, 150, "count is clamped to the budget")
	plume.free()


func test_meshes_wear_the_vent_material_on_the_world_layer() -> void:
	var root: Node = (load(DIR + "vent_active_00.tscn") as PackedScene).instantiate()
	runner.add_child(root)
	var meshes: Array[Node] = root.find_children("*", "MeshInstance3D", true, false)
	expect(meshes.size() > 0, "has meshes")
	for n: Node in meshes:
		var mi: MeshInstance3D = n as MeshInstance3D
		expect(mi.material_override is VentMaterial, "vent material")
		expect((mi.layers & WorldRoleMaterial.WORLD_LAYER) != 0, "on the world light layer")
	root.queue_free()


func test_material_uses_palette_swatches_only() -> void:
	var pal: Palette = Palette.main()
	var m: VentMaterial = VentMaterial.new()
	for uniform: StringName in VentMaterial.SWATCHES:
		var swatch: StringName = VentMaterial.SWATCHES[uniform]
		expect(pal.paint.has(swatch), "palette has %s" % swatch)
		var got: Color = m.get_shader_parameter(uniform)
		var want: Color = pal.color(swatch)
		expect(got.is_equal_approx(Color(want.r, want.g, want.b)), "%s is %s" % [uniform, swatch])
	for f: String in ["vent_material.gd", "vent_plume.gd", "vent_scene.gd"]:
		var code: String = FileAccess.get_file_as_string(SRC_DIR + f)
		expect(not RegEx.create_from_string("\\bColor8?\\(\\s*[-+.\\d]").search(code), "%s has no colour literal" % f)
	var shader: String = FileAccess.get_file_as_string(SRC_DIR + "vent.gdshader")
	expect(not RegEx.create_from_string("source_color\\s*=").search(shader), "no colour defaults in the shader (colours are uniforms from swatches)")


func test_palette_change_reaches_the_material() -> void:
	var pal: Palette = Palette.main()
	var old: Color = pal.color(&"vent_ochre")
	var m: VentMaterial = VentMaterial.new()
	pal.set_color(&"vent_ochre", Color.RED)
	var v: Color = m.get_shader_parameter(&"tint_ochre")
	pal.set_color(&"vent_ochre", old)
	expect(v.is_equal_approx(Color.RED), "tint_ochre follows the swatch")


func test_shader_has_no_emission_and_keeps_the_sun_path_absorption() -> void:
	var code: String = (VentMaterial.SHADER as Shader).code
	expect(code.contains('#include "res://src/world/water_light.gdshaderinc"'), "includes the water model")
	expect(code.contains("LIGHT_IS_DIRECTIONAL ? absorb(depth_m)"), "directional light is absorbed")
	expect(code.contains("world_depth_row"), "depth comes from the world row")
	expect(not code.contains("emission_energy") and not code.contains("uniform vec4 emission"), "no emission uniform")
	for line: String in code.split("\n"):
		if line.contains("EMISSION") and not line.strip_edges().begins_with("//"):
			expect(line.contains("world_ambient") and line.contains("absorb("), "EMISSION is only the absorbed ambient: %s" % line)
	expect(code.contains("detail_tex") and code.contains("w_pos"), "world-space triplanar detail")
