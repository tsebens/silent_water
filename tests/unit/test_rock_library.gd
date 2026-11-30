extends TestCase
## The generated rock library (tools/rockgen): every GLB imports, sits in its class's size range and triangle budget,
## carries a convex collision shape for boulders, outcrops and monoliths only, and keeps Godot's automatic mesh LODs on.

const DIR: String = "res://assets/decorations/rocks/"
const MANIFEST: String = "res://tools/rockgen/manifest.json"
const CONVEX_CLASSES: Array[String] = ["boulders", "outcrops", "monoliths"]


func _entries() -> Array:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST)) as Dictionary
	return data["entries"] as Array


func _collect(n: Node, meshes: Array[MeshInstance3D], shapes: Array[CollisionShape3D]) -> void:
	if n is MeshInstance3D:
		meshes.append(n)
	if n is CollisionShape3D:
		shapes.append(n)
	for c: Node in n.get_children():
		_collect(c, meshes, shapes)


func test_manifest_has_8_to_12_variants_per_class() -> void:
	var counts: Dictionary = {}
	for e: Dictionary in _entries():
		counts[e["class"]] = int(counts.get(e["class"], 0)) + 1
	expect_eq(counts.size(), 5, "five classes")
	for cls: String in counts:
		expect(int(counts[cls]) >= 8 and int(counts[cls]) <= 12, "%s has 8 to 12 variants" % cls)


func test_every_glb_imports_within_size_and_budget() -> void:
	for e: Dictionary in _entries():
		var file: String = e["file"]
		var p: Dictionary = e["parameters"]
		var scene: PackedScene = load(DIR + file) as PackedScene
		expect(scene != null, "%s imports" % file)
		if scene == null:
			continue
		var root: Node = scene.instantiate()
		var meshes: Array[MeshInstance3D] = []
		var shapes: Array[CollisionShape3D] = []
		_collect(root, meshes, shapes)
		var tris: int = 0
		var box: AABB = AABB()
		var first: bool = true
		for m: MeshInstance3D in meshes:
			tris += m.mesh.get_faces().size() / 3
			var b: AABB = m.transform * m.mesh.get_aabb()
			box = b if first else box.merge(b)
			first = false
		var size: float = maxf(box.size.x, box.size.z) if e["class"] == "gravel" else maxf(box.size.y, maxf(box.size.x, box.size.z))
		expect(size >= float(p["size_min"]) - 0.001 and size <= float(p["size_max"]) + 0.001, "%s size %.2f in range" % [file, size])
		expect(tris > 0 and tris <= int(p["budget"]), "%s has %d triangles within budget" % [file, tris])
		var wants_col: bool = CONVEX_CLASSES.has(e["class"])
		expect_eq(shapes.size() > 0, wants_col, "%s collision shape only for boulders, outcrops and monoliths" % file)
		for s: CollisionShape3D in shapes:
			expect(s.shape is ConvexPolygonShape3D, "%s collision is convex" % file)
		root.free()


func test_no_glb_opts_out_of_automatic_lods() -> void:
	for e: Dictionary in _entries():
		var cfg: ConfigFile = ConfigFile.new()
		var path: String = DIR + (e["file"] as String) + ".import"
		expect_eq(cfg.load(path), OK, "%s exists" % path)
		expect(cfg.get_value("params", "meshes/generate_lods", true) != false, "%s keeps generate_lods on" % path)
