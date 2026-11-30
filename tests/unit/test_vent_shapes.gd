extends TestCase
## The generated vent shape library (tools/rockgen/chimney.py): every scene loads, chimneys and mounds carry at least one
## convex collision shape, and nothing has a plume (or any particle node) yet.

const DIR: String = "res://assets/decorations/vents/"
const MANIFEST: String = "res://tools/rockgen/chimney_manifest.json"


func _entries() -> Array:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST)) as Dictionary
	return data["entries"] as Array


func _collect(n: Node, all: Array[Node]) -> void:
	all.append(n)
	for c: Node in n.get_children():
		_collect(c, all)


func test_manifest_covers_three_kinds() -> void:
	var kinds: Dictionary = {}
	for e: Dictionary in _entries():
		kinds[e["kind"]] = true
	expect_eq(kinds.size(), 3, "active, dead and mound")


func test_every_vent_scene_loads_with_convex_collision_and_no_plume() -> void:
	for e: Dictionary in _entries():
		var file: String = e["file"]
		var scene: PackedScene = load(DIR + file) as PackedScene
		expect(scene != null, "%s loads" % file)
		if scene == null:
			continue
		var root: Node = scene.instantiate()
		var all: Array[Node] = []
		_collect(root, all)
		var meshes: int = 0
		var shapes: int = 0
		for n: Node in all:
			if n is MeshInstance3D:
				meshes += 1
			if n is CollisionShape3D:
				shapes += 1
				expect((n as CollisionShape3D).shape is ConvexPolygonShape3D, "%s collision is convex" % file)
			expect(not (n is GPUParticles3D or n is CPUParticles3D), "%s has no plume" % file)
		expect(meshes > 0, "%s has a mesh" % file)
		expect(shapes >= 1, "%s has a convex collision shape" % file)
		root.free()
