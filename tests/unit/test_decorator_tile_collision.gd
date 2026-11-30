extends TestCase
## Colliding props use the scene's convex shape when it has one (scaled with the instance), else the bounding box (#1650).


func _scene(with_convex: bool) -> PackedScene:
	var root: Node3D = Node3D.new()
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = BoxMesh.new()
	mi.name = "M"
	root.add_child(mi)
	mi.owner = root
	if with_convex:
		var cs: CollisionShape3D = CollisionShape3D.new()
		cs.name = "Hull"
		var shape: ConvexPolygonShape3D = ConvexPolygonShape3D.new()
		shape.points = PackedVector3Array([Vector3(0, 1, 0), Vector3(1, 0, 0), Vector3(-1, 0, 1), Vector3(-1, 0, -1)])
		cs.shape = shape
		root.add_child(cs)
		cs.owner = root
	var ps: PackedScene = PackedScene.new()
	ps.pack(root)
	root.free()
	return ps


func _tile(with_convex: bool, scale: float) -> DecoratorTile:
	var d: DecorationDef = DecorationDef.new()
	d.id = &"rock"
	d.collides = true
	d.scene = _scene(with_convex)
	var p: Decorator.Placed = Decorator.Placed.new()
	p.def = d
	p.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * scale), Vector3(5, 0, 5))
	var t: DecoratorTile = DecoratorTile.new()
	var placed: Array[Decorator.Placed] = [p]
	t.build(placed, {})
	return t


func test_convex_scene_shape_is_used_and_scaled() -> void:
	var t: DecoratorTile = _tile(true, 3.0)
	expect_eq(t.body.get_child_count(), 1)
	var cs: CollisionShape3D = t.body.get_child(0) as CollisionShape3D
	expect(cs.shape is ConvexPolygonShape3D)
	expect_near(cs.transform.basis.get_scale().x, 3.0)
	t.free()


func test_scene_without_convex_keeps_box() -> void:
	var t: DecoratorTile = _tile(false, 1.0)
	expect_eq(t.body.get_child_count(), 1)
	expect((t.body.get_child(0) as CollisionShape3D).shape is BoxShape3D)
	t.free()
