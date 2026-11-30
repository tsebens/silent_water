extends TestCase
## The kit digital_gauge scene: the screen is a DigitalGauge, the quad fits the bezel, and the housing fits the stated
## footprint and stand-out (the `gauge` mount: back 10 mm behind the origin, front within 14 mm).

const SCENE: String = "res://assets/models/kit/digital_gauge/digital_gauge.tscn"
const BEZEL_OUT: float = 0.112
const STAND_OUT: float = 0.014


func _make() -> Node3D:
	var n: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(n)
	return n


func _housing_box(n: Node3D) -> AABB:
	var box: AABB
	var first: bool = true
	for m: Node in n.get_node("Housing").find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = m as MeshInstance3D
		var b: AABB = n.global_transform.affine_inverse() * mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func test_screen_is_a_digital_gauge() -> void:
	var n: Node3D = _make()
	var g: DigitalGauge = n.get_node("Screen") as DigitalGauge
	expect(g != null, "Screen is a DigitalGauge")
	expect(g.global_transform.basis.z.normalized().dot(Vector3.BACK) > 0.999, "the quad faces +Z")
	n.queue_free()


func test_screen_quad_fits_the_bezel() -> void:
	var n: Node3D = _make()
	var g: DigitalGauge = n.get_node("Screen") as DigitalGauge
	var box: AABB = _housing_box(n)
	expect(g.screen_diameter * 0.5 < 0.096, "the quad is inside the bezel's inner radius")
	expect(g.position.z > 0.0 and g.position.z < box.end.z, "the screen is recessed behind the bezel's front")
	n.queue_free()


func test_meshes_fit_footprint_and_stand_out() -> void:
	var n: Node3D = _make()
	var box: AABB = _housing_box(n)
	expect_near(box.position.z, -0.010, 0.0005)
	expect(box.end.z <= STAND_OUT + 0.0001, "stand-out within the gauge's 14 mm")
	expect(box.size.x <= 2.0 * BEZEL_OUT + 0.0001 and box.size.y <= 2.0 * BEZEL_OUT + 0.0001, "within the gauge bezel size")
	expect(absf(box.get_center().x) < 0.001 and absf(box.get_center().y) < 0.001, "centred on the origin")
	n.queue_free()
