extends TestCase
## The angelfish scene: a static smooth-shaded fish, no script, about 30 cm long, nose toward +Z.

const SCENE: String = "res://assets/models/organics/angelfish/angelfish.tscn"


func _body_box(root: Node3D) -> AABB:
	var box: AABB = AABB()
	var first: bool = true
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = n as MeshInstance3D
		var b: AABB = root.global_transform.affine_inverse() * m.global_transform * m.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func test_scene_loads_with_no_script() -> void:
	var ps: PackedScene = load(SCENE) as PackedScene
	expect(ps != null, "angelfish scene loads")
	var f: Node3D = ps.instantiate() as Node3D
	runner.add_child(f)
	expect(f.get_script() == null, "root has no script")
	f.queue_free()


func test_length_and_centring() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var b: AABB = _body_box(f)
	expect(b.size.z > 0.285 and b.size.z < 0.315, "about 30 cm long: %f" % b.size.z)
	expect(b.size.z > b.size.x and b.size.z > b.size.y, "longest along Z")
	expect_near(b.get_center().x, 0.0, 0.005, "centred in X")
	expect_near(b.get_center().y, 0.0, 0.005, "centred in Y")
	expect_near(b.get_center().z, 0.0, 0.005, "centred in Z")
	f.queue_free()


func test_nose_toward_plus_z() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	# the tail fin is tall at -Z; the nose end is slim
	var tall_front: float = 0.0
	var tall_back: float = 0.0
	for n: Node in f.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = n as MeshInstance3D
		var t: Transform3D = f.global_transform.affine_inverse() * m.global_transform
		for i: int in range(m.mesh.get_surface_count()):
			var arrays: Array = m.mesh.surface_get_arrays(i)
			for v: Vector3 in (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array):
				var p: Vector3 = t * v
				if p.z > 0.045:
					tall_front = maxf(tall_front, absf(p.y))
				elif p.z < -0.045:
					tall_back = maxf(tall_back, absf(p.y))
	expect(tall_back > tall_front, "the tail (-Z) is taller than the nose (%f vs %f)" % [tall_back, tall_front])
	f.queue_free()


const BONES: Array[String] = ["spine0", "spine1", "spine2", "spine3", "spine4", "tail", "dorsal", "anal", "pectoral_l",
		"pectoral_r", "pelvic_l", "pelvic_r"]


func _skeleton(f: Node3D) -> Skeleton3D:
	return f.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


## The skinned mesh's vertices in fish space, with the bone poses as they now stand.
func _posed_box(f: Node3D, region: Callable) -> AABB:
	var sk: Skeleton3D = _skeleton(f)
	var box: AABB = AABB()
	var first: bool = true
	for n: Node in f.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = n as MeshInstance3D
		var skin: Skin = m.skin
		for s: int in range(m.mesh.get_surface_count()):
			var arrays: Array = m.mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			for i: int in range(verts.size()):
				var p: Vector3 = Vector3.ZERO
				for k: int in range(4):
					var w: float = weights[i * 4 + k]
					if w <= 0.0:
						continue
					var bi: int = sk.find_bone(skin.get_bind_name(bones[i * 4 + k]))
					p += w * (sk.get_bone_global_pose(bi) * skin.get_bind_pose(bones[i * 4 + k]) * verts[i])
				if not region.call(verts[i]):
					continue
				box = AABB(p, Vector3.ZERO) if first else box.expand(p)
				first = false
	return box


func test_has_named_bones_and_a_skinned_mesh() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var sk: Skeleton3D = _skeleton(f)
	expect(sk != null, "a Skeleton3D")
	for b: String in BONES:
		expect(sk.find_bone(b) >= 0, "bone %s" % b)
	expect(sk.get_bone_parent(sk.find_bone("tail")) == sk.find_bone("spine4"), "tail is the last spine child")
	var skinned: int = 0
	for n: Node in f.find_children("*", "MeshInstance3D", true, false):
		if (n as MeshInstance3D).skin != null:
			skinned += 1
	expect(skinned >= 1, "a skinned mesh")
	f.queue_free()


func test_bending_a_spine_bone_moves_the_tail_not_the_nose() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var sk: Skeleton3D = _skeleton(f)
	var tail: int = sk.find_bone("tail")
	var head: int = sk.find_bone("spine0")
	var tail0: Vector3 = sk.get_bone_global_pose(tail).origin
	var head0: Vector3 = sk.get_bone_global_pose(head).origin
	var nose := func(v: Vector3) -> bool: return v.z > 0.1
	var tailend := func(v: Vector3) -> bool: return v.z < -0.12 and absf(v.x) < 0.01
	var nose0: AABB = _posed_box(f, nose)
	var tail_box0: AABB = _posed_box(f, tailend)
	sk.set_bone_pose_rotation(sk.find_bone("spine2"), Quaternion(Vector3.UP, deg_to_rad(30.0)))
	expect((sk.get_bone_global_pose(tail).origin - tail0).length() > 0.02, "the tail bone moved")
	expect_near((sk.get_bone_global_pose(head).origin - head0).length(), 0.0, 0.0001, "the head bone stayed")
	expect_near((_posed_box(f, nose).get_center() - nose0.get_center()).length(), 0.0, 0.001, "the nose did not move")
	expect((_posed_box(f, tailend).get_center() - tail_box0.get_center()).length() > 0.02, "the tail end of the mesh moved")
	f.queue_free()


func test_tail_bone_moves_the_tail_fin() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var sk: Skeleton3D = _skeleton(f)
	var tailend := func(v: Vector3) -> bool: return v.z < -0.12 and absf(v.x) < 0.01
	var before: AABB = _posed_box(f, tailend)
	sk.set_bone_pose_rotation(sk.find_bone("tail"), Quaternion(Vector3.UP, deg_to_rad(35.0)))
	expect((_posed_box(f, tailend).get_center() - before.get_center()).length() > 0.02, "the tail fin swung")
	f.queue_free()


func test_a_fin_bone_moves_its_fin_only() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var sk: Skeleton3D = _skeleton(f)
	var left := func(v: Vector3) -> bool: return v.x > 0.012 and v.z > -0.02 and v.z < 0.06
	var right := func(v: Vector3) -> bool: return v.x < -0.012 and v.z > -0.02 and v.z < 0.06
	var l0: AABB = _posed_box(f, left)
	var r0: AABB = _posed_box(f, right)
	sk.set_bone_pose_rotation(sk.find_bone("pectoral_l"), Quaternion(Vector3.FORWARD, deg_to_rad(40.0)))
	expect((_posed_box(f, left).get_center() - l0.get_center()).length() > 0.002, "the left pectoral fin moved")
	expect_near((_posed_box(f, right).get_center() - r0.get_center()).length(), 0.0, 0.0001, "the right one did not")
	f.queue_free()


# --- pectoral clearance in the swim (M26.60) ---------------------------------------------------------------------

const TUNING: String = "res://src/creature/angelfish_swim_tuning.tres"
## Body sections (z, half height, half width) in mm, as in tools/cadkit/scenes/angelfish.py, before centring.
const SECTIONS: Array[Vector3] = [Vector3(130, 3, 3), Vector3(125, 20, 10), Vector3(105, 48, 17), Vector3(80, 72, 22),
		Vector3(45, 88, 24), Vector3(10, 88, 24), Vector3(-25, 70, 20), Vector3(-55, 38, 13), Vector3(-75, 18, 8),
		Vector3(-85, 14, 6)]
const HEAD_Z_MM: float = 95.0
## The body is a 20-sided loft, so its flat faces sit this far inside the ellipse.
const RING_INSET: float = 0.987
## The previous build's widest outward pectoral reach (m from the mid-plane) per case, measured before the fix.
const PREV_REACH: Dictionary = {"cruise": 0.0352, "hard turn": 0.0428, "idle": 0.0408}


func _body_half(z_mm: float) -> Vector2:
	for k: int in range(SECTIONS.size() - 1):
		var a: Vector3 = SECTIONS[k]
		var b: Vector3 = SECTIONS[k + 1]
		if b.x <= z_mm and z_mm <= a.x:
			var t: float = (a.x - z_mm) / (a.x - b.x)
			return Vector2(lerpf(a.y, b.y, t), lerpf(a.z, b.z, t))
	return Vector2.ZERO


## Posed pectoral vertices (weighted to a pectoral bone only), fish space, metres.
func _pectoral_points(f: Node3D) -> PackedVector3Array:
	var sk: Skeleton3D = _skeleton(f)
	var pect: Array[int] = [sk.find_bone("pectoral_l"), sk.find_bone("pectoral_r")]
	var out: PackedVector3Array = PackedVector3Array()
	for n: Node in f.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = n as MeshInstance3D
		var skin: Skin = m.skin
		if skin == null:
			continue
		for s: int in range(m.mesh.get_surface_count()):
			var arrays: Array = m.mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			for i: int in range(verts.size()):
				var bi: int = sk.find_bone(skin.get_bind_name(bones[i * 4]))
				if weights[i * 4] < 0.99 or not pect.has(bi):
					continue
				out.append(sk.get_bone_global_pose(bi) * skin.get_bind_pose(bones[i * 4]) * verts[i])
	return out


## How far inside the body surface the deepest point is (m, > 0 means clipping), and the widest outward reach.
func _pectoral_measure(f: Node3D) -> Vector2:
	var sk: Skeleton3D = _skeleton(f)
	var head: Vector3 = sk.get_bone_global_rest(sk.find_bone("spine0")).origin
	var dz: float = head.z * 1000.0 - HEAD_Z_MM
	var worst: float = -1.0
	var reach: float = 0.0
	for p: Vector3 in _pectoral_points(f):
		reach = maxf(reach, absf(p.x))
		var hh_hw: Vector2 = _body_half(p.z * 1000.0 - dz)
		if hh_hw.x <= 0.0:
			continue
		var y: float = p.y * 1000.0 - head.y * 1000.0
		var hw: float = hh_hw.y * RING_INSET * sqrt(maxf(1.0 - pow(y / (hh_hw.x * RING_INSET), 2.0), 0.0))
		worst = maxf(worst, (hw - absf(p.x) * 1000.0) / 1000.0)
	return Vector2(worst, reach)


## Pose the swimmer through a full flap cycle at `speed`/`turn`; returns (deepest clipping, widest reach) over it.
func _sweep(speed: float, turn: float) -> Vector2:
	var s: AngelfishSwimmer = (load("res://src/creature/angelfish_swimmer.tscn") as PackedScene).instantiate() as AngelfishSwimmer
	runner.add_child(s)
	s.set_speed(speed)
	s.set_turn(turn)
	var t: SwimTuning = load(TUNING) as SwimTuning
	var steps: int = 48
	var worst: float = -1.0
	var reach: float = 0.0
	for k: int in range(steps):
		s.modifier.advance(1.0 / (t.pectoral_frequency * float(steps)))
		s.modifier.pose()
		var m: Vector2 = _pectoral_measure(s)
		worst = maxf(worst, m.x)
		reach = maxf(reach, m.y)
	s.free()
	return Vector2(worst, reach)


func test_pectorals_stay_clear_of_the_body_in_the_swim() -> void:
	for c: Array in [["cruise", 1.0, 0.0], ["hard turn", 1.0, 1.0], ["idle", 0.0, 0.0]]:
		var r: Vector2 = _sweep(c[1] as float, c[2] as float)
		var prev: float = PREV_REACH[c[0]] as float
		expect(absf(r.y / prev - 1.0) <= 0.15, "%s: the outward stroke reaches %.1f mm, was %.1f mm" % [c[0], r.y * 1000.0, prev * 1000.0])
		expect(r.x <= 0.0, "%s: a pectoral vertex is %.1f mm inside the body" % [c[0], r.x * 1000.0])

const SCALED_ROLES: Array[String] = ["angelfish_body", "angelfish_band"]


## Every body surface wears the scales family, running tailward (M28.11).
func test_body_roles_use_the_scales_family() -> void:
	for r: String in SCALED_ROLES:
		var m: WorldRoleMaterial = load("res://assets/palette/roles/%s.tres" % r) as WorldRoleMaterial
		expect(m != null, "%s loads" % r)
		if m == null:
			continue
		var s: RoleSurface = m.surface
		expect(s != null, "%s has a surface" % r)
		if s == null:
			continue
		expect(s.detail != null and s.detail.resource_path.contains("/scales/"), "%s is the scales family" % r)
		expect(s.tiling > 0.0 and s.tiling <= 1.0, "%s tiling in 0..1: %f" % [r, s.tiling])
		expect(s.detail_strength >= 0.0 and s.detail_strength <= 1.0, "%s detail strength in 0..1" % r)
		expect(s.normal_strength >= 0.0 and s.normal_strength <= 1.0, "%s normal strength in 0..1" % r)
		expect(s.roughness_strength >= 0.0 and s.roughness_strength <= 1.0, "%s roughness strength in 0..1" % r)
		expect(s.orientation == RoleSurface.Direction.NEG_Z, "%s scales point tailward (-Z)" % r)
