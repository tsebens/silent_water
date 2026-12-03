extends TestCase
## The generated giant kelp: rigged GLBs (a root bone and a 5-bone chain per stipe), no script, three heights (8, 14 default, 20 m), base on Y=0, palette roles only.

const SCENES: Dictionary = {
	"res://assets/models/organics/giant_kelp/giant_kelp_h8.tscn": 8.0,
	"res://assets/models/organics/giant_kelp/giant_kelp.tscn": 14.0,
	"res://assets/models/organics/giant_kelp/giant_kelp_h20.tscn": 20.0,
}


func _make(path: String) -> Node3D:
	var n: Node3D = (load(path) as PackedScene).instantiate() as Node3D
	runner.add_child(n)
	return n


func _meshes(root: Node3D) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		out.append(n as MeshInstance3D)
	return out


func test_bounds_match_the_height_and_base_on_floor() -> void:
	for path: String in SCENES:
		var h: float = SCENES[path] as float
		var a: Node3D = _make(path)
		expect(a.get_script() == null, "no script on %s" % path)
		var ms: Array[MeshInstance3D] = _meshes(a)
		expect_eq(ms.size(), 1)
		var b: AABB = a.global_transform.affine_inverse() * ms[0].global_transform * ms[0].get_aabb()
		expect_near(b.position.y, 0.0, 1e-3, "base on Y=0 (%s)" % path)
		expect_near(b.end.y, h, h * 0.01, "height %s m" % h)
		expect(b.position.x < 0.0 and b.end.x > 0.0 and b.position.z < 0.0 and b.end.z > 0.0, "bounds enclose the holdfast: %s" % b)
		a.queue_free()


func test_surfaces_are_palette_roles() -> void:
	var a: Node3D = _make("res://assets/models/organics/giant_kelp/giant_kelp.tscn")
	var mesh: Mesh = _meshes(a)[0].mesh
	var names: Array[String] = []
	for i: int in mesh.get_surface_count():
		names.append(mesh.surface_get_material(i).resource_name)
	for role: String in ["giant_kelp_holdfast", "giant_kelp_stipe", "giant_kelp_blade_olive", "giant_kelp_blade_gold", "giant_kelp_bladder"]:
		expect(names.has(role), "%s surface: %s" % [role, names])
	a.queue_free()


func test_triangle_count_in_budget() -> void:
	for path: String in SCENES:
		var a: Node3D = _make(path)
		var mesh: Mesh = _meshes(a)[0].mesh
		var tris: int = 0
		for i: int in mesh.get_surface_count():
			var arrays: Array = mesh.surface_get_arrays(i)
			var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] as PackedInt32Array
			tris += (idx.size() if idx.size() > 0 else (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
		expect(tris > 0 and tris <= 8000, "triangles within budget: %d" % tris)
		a.queue_free()


func _skel(root: Node3D) -> Skeleton3D:
	var found: Array[Node] = root.find_children("*", "Skeleton3D", true, false)
	expect_eq(found.size(), 1)
	return found[0] as Skeleton3D


func test_skeleton_has_the_named_bones() -> void:
	for path: String in SCENES:
		var a: Node3D = _make(path)
		var sk: Skeleton3D = _skel(a)
		expect_eq(sk.get_bone_count(), 36)
		expect(sk.find_bone("root") >= 0, "root bone")
		for k: int in 7:
			for i: int in 5:
				var b: int = sk.find_bone("s%d_%d" % [k, i])
				expect(b >= 0, "bone s%d_%d in %s" % [k, i, path])
				var parent: int = sk.get_bone_parent(b)
				expect_eq(sk.get_bone_name(parent), "root" if i == 0 else "s%d_%d" % [k, i - 1])
		a.queue_free()


## Mean X of the skinned vertices above 10 cm under the skeleton's current pose.
func _skinned_top_x(mi: MeshInstance3D, sk: Skeleton3D) -> float:
	var skin: Skin = mi.skin
	var sum: float = 0.0
	var n: int = 0
	for s: int in mi.mesh.get_surface_count():
		var arrays: Array = mi.mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		for i: int in verts.size():
			if verts[i].y < 10.0:
				continue
			var p: Vector3 = Vector3.ZERO
			for j: int in 4:
				var w: float = weights[i * 4 + j]
				if w > 0.0:
					var b: int = skin.get_bind_bone(bones[i * 4 + j]) if skin.get_bind_bone(bones[i * 4 + j]) >= 0 else sk.find_bone(skin.get_bind_name(bones[i * 4 + j]))
					p += w * (sk.get_bone_global_pose(b) * skin.get_bind_pose(bones[i * 4 + j]) * verts[i])
			sum += p.x
			n += 1
	return sum / float(maxi(n, 1))


func test_moving_a_bone_moves_its_part() -> void:
	var a: Node3D = _make("res://assets/models/organics/giant_kelp/giant_kelp.tscn")
	var sk: Skeleton3D = _skel(a)
	var mi: MeshInstance3D = _meshes(a)[0]
	var before: float = _skinned_top_x(mi, sk)
	var b: int = sk.find_bone("s2_2")
	sk.set_bone_pose_rotation(b, Quaternion(Vector3(0.0, 0.0, 1.0), -0.5))
	var after: float = _skinned_top_x(mi, sk)
	expect(absf(after - before) > 0.05, "bending s2_2 moves the upper plant: %f -> %f" % [before, after])
	a.queue_free()

const FIBROUS_ROLES: Array[String] = ["giant_kelp_holdfast", "giant_kelp_stipe", "giant_kelp_blade_olive", "giant_kelp_blade_gold", "giant_kelp_bladder"]

## Every surface's role wears the fibrous family, fibres running up the plant (M28.19).
func _expect_fibrous(roles: Array[String]) -> void:
	for r: String in roles:
		var m: WorldRoleMaterial = load("res://assets/palette/roles/%s.tres" % r) as WorldRoleMaterial
		expect(m != null, "%s loads" % r)
		if m == null:
			continue
		var s: RoleSurface = m.surface
		expect(s != null, "%s has a surface" % r)
		if s == null:
			continue
		expect(s.detail != null and s.detail.resource_path.contains("/fibrous/"), "%s is the fibrous family" % r)
		expect(s.orientation == RoleSurface.Direction.POS_Y, "%s fibres run up (+Y)" % r)
		expect(s.tiling > 0.0 and s.tiling <= 1.0, "%s tiling in 0..1: %f" % [r, s.tiling])


func test_roles_use_the_fibrous_family() -> void:
	_expect_fibrous(FIBROUS_ROLES)
