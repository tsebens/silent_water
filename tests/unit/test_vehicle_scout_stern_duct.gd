extends TestCase
## The scout's stern duct (M29.7, #2100): the shroud and the prop are separate nodes, and the prop's pivot sits on the
## shaft axis inside the duct.

const SCENE: String = "res://assets/models/vehicles/scout_stern_duct/scout_stern_duct.tscn"
const PROGRAM: String = "res://assets/models/vehicles/scout/program.yaml"


func _make() -> Node3D:
	var n: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(n)
	return n


func _mesh(n: Node) -> MeshInstance3D:
	for c: Node in n.find_children("*", "MeshInstance3D", true, false):
		return c as MeshInstance3D
	return null


## The mesh's AABB in the scene root's frame.
func _aabb(root: Node3D, node: Node) -> AABB:
	var m: MeshInstance3D = _mesh(node)
	return (root.global_transform.affine_inverse() * m.global_transform) * m.get_aabb()


func test_prop_is_a_separate_node_under_a_pivot() -> void:
	var d: Node3D = _make()
	var shroud: Node3D = d.get_node("Shroud") as Node3D
	var pivot: Node3D = d.get_node("PropPivot") as Node3D
	var prop: Node3D = d.get_node("PropPivot/Prop") as Node3D
	expect(shroud != null and pivot != null and prop != null, "Shroud, PropPivot and PropPivot/Prop exist")
	expect(_mesh(shroud) != null and _mesh(prop) != null, "each has its own mesh")
	expect(not shroud.is_ancestor_of(prop) and not prop.is_ancestor_of(shroud), "the prop is not part of the shroud")
	expect(d.get_script() == null, "no script: the spin is a later arc")
	d.queue_free()


func test_pivot_is_on_the_shaft_axis() -> void:
	var d: Node3D = _make()
	var pivot: Node3D = d.get_node("PropPivot") as Node3D
	expect_near(pivot.position.x, 0.0, 0.0001, "pivot on the axis (x)")
	expect_near(pivot.position.y, 0.0, 0.0001, "pivot on the axis (y)")
	expect_near(pivot.position.z, 0.5, 0.001, "pivot at the program's prop centre, 0.5 m behind the flange")
	var pb: AABB = _aabb(d, d.get_node("PropPivot/Prop"))
	expect_near(pb.get_center().x, 0.0, 0.03, "prop centred on the shaft (x)")
	expect_near(pb.get_center().y, 0.0, 0.03, "prop centred on the shaft (y)")
	d.queue_free()


func test_prop_is_inside_the_duct() -> void:
	var d: Node3D = _make()
	var sb: AABB = _aabb(d, d.get_node("Shroud"))
	var pb: AABB = _aabb(d, d.get_node("PropPivot/Prop"))
	expect(sb.encloses(pb), "the prop's box lies inside the shroud's")
	expect(pb.size.x < 0.7 and pb.size.y < 0.7, "the prop is narrower than the 0.7 m bore")
	expect_near(sb.position.z, 0.0, 0.001, "origin on the front flange")
	expect_near(sb.size.z, 0.7, 0.001, "duct length 0.7 m")
	d.queue_free()


func test_matches_the_scout_program() -> void:
	var text: String = FileAccess.get_file_as_string(PROGRAM)
	expect(text.contains("outer_diameter_m: 0.9") and text.contains("inner_diameter_m: 0.7") and text.contains("length_m: 0.7"),
			"program duct sizes are the ones this scene was built for")
	var d: Node3D = _make()
	var sb: AABB = _aabb(d, d.get_node("Shroud"))
	expect(sb.size.x >= 0.9 and sb.size.x < 1.1, "outer diameter 0.9 m plus the front flange")
	d.queue_free()
