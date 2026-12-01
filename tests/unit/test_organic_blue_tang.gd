extends TestCase
## The blue tang scene: a smooth-shaded rigged fish, no script, about 25 cm long, nose toward +Z.

const SCENE: String = "res://assets/models/organics/blue_tang/blue_tang.tscn"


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
	expect(ps != null, "blue tang scene loads")
	var h: Node3D = ps.instantiate() as Node3D
	runner.add_child(h)
	expect(h.get_script() == null, "root has no script")
	for n: Node in h.find_children("*", "Node", true, false):
		expect(n.get_script() == null, "no script on %s" % n.name)
	h.queue_free()


func test_length_and_centring() -> void:
	var h: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(h)
	var b: AABB = _body_box(h)
	expect(b.size.z > 0.24 and b.size.z < 0.26, "about 25 cm long: %f" % b.size.z)
	expect(b.size.z > b.size.x and b.size.z > b.size.y, "longest along Z")
	expect_near(b.get_center().x, 0.0, 0.005, "centred in X")
	expect_near(b.get_center().y, 0.0, 0.005, "centred in Y")
	expect_near(b.get_center().z, 0.0, 0.005, "centred in Z")
	h.queue_free()

func test_nose_toward_plus_z() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	# the tail's fork is tall at the -Z end; the nose end narrows to a point
	var nose_h: float = 0.0
	var tail_h: float = 0.0
	for n: Node in f.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = n as MeshInstance3D
		var t: Transform3D = f.global_transform.affine_inverse() * m.global_transform
		for i: int in range(m.mesh.get_surface_count()):
			var arrays: Array = m.mesh.surface_get_arrays(i)
			for v: Vector3 in (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array):
				var p: Vector3 = t * v
				if p.z > 0.115:
					nose_h = maxf(nose_h, absf(p.y))
				elif p.z < -0.115:
					tail_h = maxf(tail_h, absf(p.y))
	expect(tail_h > nose_h, "the tail fork at -Z is taller than the nose end (%f vs %f)" % [tail_h, nose_h])
	f.queue_free()


func test_blue_black_and_yellow_surfaces() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var surfaces: int = 0
	for n: Node in f.find_children("*", "MeshInstance3D", true, false):
		surfaces += (n as MeshInstance3D).mesh.get_surface_count()
	expect(surfaces >= 3, "blue, black and yellow role surfaces: %d" % surfaces)
	f.queue_free()


const BONES: Array[String] = ["spine0", "spine1", "spine2", "spine3", "spine4", "tail", "dorsal", "anal", "pectoral_l", "pectoral_r"]


func _skeleton(f: Node3D) -> Skeleton3D:
	return f.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


## Every skinned vertex in skeleton space with the skeleton's current pose, as the GPU would skin it.
func _skinned_points(f: Node3D, sk: Skeleton3D) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	for n: Node in f.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = n as MeshInstance3D
		if m.skin == null:
			continue
		var bone_of: Array[int] = []
		for i: int in range(m.skin.get_bind_count()):
			var bi: int = m.skin.get_bind_bone(i)
			bone_of.append(bi if bi >= 0 else sk.find_bone(m.skin.get_bind_name(i)))
		var to_skel: Transform3D = sk.global_transform.affine_inverse() * m.global_transform
		for s: int in range(m.mesh.get_surface_count()):
			var arrays: Array = m.mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var joints: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			for v: int in range(verts.size()):
				var p: Vector3 = Vector3.ZERO
				for k: int in range(4):
					var w: float = weights[v * 4 + k]
					if w > 0.0:
						var j: int = joints[v * 4 + k]
						p += w * (sk.get_bone_global_pose(bone_of[j]) * m.skin.get_bind_pose(j) * verts[v])
				out.append(to_skel * p)
	return out


## Largest distance any vertex in `region` (a test on its rest position) moved between two poses of the same vertices.
func _max_move(rest: PackedVector3Array, posed: PackedVector3Array, region: Callable) -> float:
	var most: float = 0.0
	for i: int in range(rest.size()):
		if bool(region.call(rest[i])):
			most = maxf(most, rest[i].distance_to(posed[i]))
	return most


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


func test_spine_bone_moves_the_tail_not_the_head() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var sk: Skeleton3D = _skeleton(f)
	var tail: int = sk.find_bone("tail")
	var head: int = sk.find_bone("spine0")
	var tail0: Vector3 = sk.get_bone_global_pose(tail).origin
	var head0: Vector3 = sk.get_bone_global_pose(head).origin
	sk.set_bone_pose_rotation(sk.find_bone("spine2"), Quaternion(Vector3.UP, deg_to_rad(30.0)))
	expect((sk.get_bone_global_pose(tail).origin - tail0).length() > 0.01, "the tail moved")
	expect_near((sk.get_bone_global_pose(head).origin - head0).length(), 0.0, 0.0001, "the head stayed")
	f.queue_free()


func test_tail_and_pectoral_bones_move_their_fins() -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var sk: Skeleton3D = _skeleton(f)
	var rest: PackedVector3Array = _skinned_points(f, sk)
	expect(rest.size() > 100, "skinned vertices read back")
	var tail_fin: Callable = func(p: Vector3) -> bool: return p.z < -0.1
	var head: Callable = func(p: Vector3) -> bool: return p.z > 0.09
	var left_fin: Callable = func(p: Vector3) -> bool: return p.x > 0.0
	var right_fin: Callable = func(p: Vector3) -> bool: return p.x < 0.0
	# the tail bone swings the tail fin and leaves the head alone
	sk.set_bone_pose_rotation(sk.find_bone("tail"), Quaternion(Vector3.UP, deg_to_rad(40.0)))
	var posed: PackedVector3Array = _skinned_points(f, sk)
	expect(_max_move(rest, posed, tail_fin) > 0.02, "the tail fin moved: %f" % _max_move(rest, posed, tail_fin))
	expect_near(_max_move(rest, posed, head), 0.0, 0.0005, "the head stayed")
	# a spine bone bends the rear body but not the nose
	sk.reset_bone_poses()
	sk.set_bone_pose_rotation(sk.find_bone("spine2"), Quaternion(Vector3.UP, deg_to_rad(25.0)))
	posed = _skinned_points(f, sk)
	expect(_max_move(rest, posed, tail_fin) > 0.02, "the tail followed the spine bend")
	expect_near(_max_move(rest, posed, head), 0.0, 0.0005, "the nose stayed")
	# a pectoral bone moves its own fin only
	sk.reset_bone_poses()
	sk.set_bone_pose_rotation(sk.find_bone("pectoral_l"), Quaternion(Vector3.RIGHT, deg_to_rad(60.0)))
	posed = _skinned_points(f, sk)
	expect(_max_move(rest, posed, left_fin) > 0.006, "the left pectoral moved: %f" % _max_move(rest, posed, left_fin))
	expect_near(_max_move(rest, posed, right_fin), 0.0, 0.0005, "the right pectoral stayed")
	expect_near(_max_move(rest, posed, tail_fin), 0.0, 0.0005, "the tail stayed")
	f.queue_free()


# ---- the marking, ovals and pectorals stay out of the body through the swim (M26.58) ----

const TUNING: String = "res://src/creature/blue_tang_swim_tuning.tres"
## (z, half height, half width) in mm of the body's sections before centring; the same table as the build script's.
const SECTIONS: Array = [[125.0, 2.0, 2.0], [120.0, 12.0, 5.0], [108.0, 27.0, 9.0], [90.0, 40.0, 12.0], [60.0, 47.0, 13.5],
		[25.0, 48.0, 13.5], [-10.0, 43.0, 12.0], [-40.0, 30.0, 9.0], [-60.0, 15.0, 6.0], [-75.0, 8.0, 4.0]]
const SPINE: Array[String] = ["spine0", "spine1", "spine2", "spine3", "spine4", "tail"]


## A skinned mesh read once: arrays, the bone behind each bind, and the sets of vertices the checks care about.
class SkinnedMesh extends RefCounted:
	var mesh: MeshInstance3D
	var verts: PackedVector3Array = PackedVector3Array()
	var joints: PackedInt32Array = PackedInt32Array()
	var weights: PackedFloat32Array = PackedFloat32Array()
	var indices: PackedInt32Array = PackedInt32Array()
	var bone_of: Array[int] = []
	var to_skel: Transform3D
	var surface_of: PackedInt32Array = PackedInt32Array()   ## per vertex of the concatenation
	var rest: PackedVector3Array = PackedVector3Array()     ## rest position in skeleton space, metres


func _read(f: Node3D, sk: Skeleton3D) -> SkinnedMesh:
	var sm: SkinnedMesh = SkinnedMesh.new()
	sm.mesh = f.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	for i: int in range(sm.mesh.skin.get_bind_count()):
		var bi: int = sm.mesh.skin.get_bind_bone(i)
		sm.bone_of.append(bi if bi >= 0 else sk.find_bone(sm.mesh.skin.get_bind_name(i)))
	sm.to_skel = sk.global_transform.affine_inverse() * sm.mesh.global_transform
	for s: int in range(sm.mesh.mesh.get_surface_count()):
		var a: Array = sm.mesh.mesh.surface_get_arrays(s)
		var base: int = sm.verts.size()
		sm.verts.append_array(a[Mesh.ARRAY_VERTEX] as PackedVector3Array)
		sm.joints.append_array(a[Mesh.ARRAY_BONES] as PackedInt32Array)
		sm.weights.append_array(a[Mesh.ARRAY_WEIGHTS] as PackedFloat32Array)
		for i: int in (a[Mesh.ARRAY_INDEX] as PackedInt32Array):
			sm.indices.append(base + i)
		for i: int in range((a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()):
			sm.surface_of.append(s)
	for v: Vector3 in sm.verts:
		sm.rest.append(sm.to_skel * v)
	return sm


## Skin the vertices `ids` with the skeleton's current pose; skeleton space, metres.
func _skin(sm: SkinnedMesh, sk: Skeleton3D, ids: PackedInt32Array) -> PackedVector3Array:
	var mats: Array[Transform3D] = []
	for j: int in range(sm.bone_of.size()):
		mats.append(sk.get_bone_global_pose(sm.bone_of[j]) * sm.mesh.skin.get_bind_pose(j))
	var out: PackedVector3Array = PackedVector3Array()
	for v: int in ids:
		var p: Vector3 = Vector3.ZERO
		for k: int in range(4):
			var w: float = sm.weights[v * 4 + k]
			if w > 0.0:
				p += w * (mats[sm.joints[v * 4 + k]] * sm.verts[v])
		out.append(sm.to_skel * p)
	return out


func _section(z_mm: float) -> Vector2:
	z_mm = clampf(z_mm, float((SECTIONS[SECTIONS.size() - 1] as Array)[0]), float((SECTIONS[0] as Array)[0])) if absf(z_mm - 125.0) < 0.05 or absf(z_mm + 75.0) < 0.05 else z_mm
	for k: int in range(SECTIONS.size() - 1):
		var a: Array = SECTIONS[k]
		var b: Array = SECTIONS[k + 1]
		if float(b[0]) <= z_mm and z_mm <= float(a[0]):
			var t: float = (float(a[0]) - z_mm) / (float(a[0]) - float(b[0]))
			return Vector2(lerpf(float(a[1]), float(b[1]), t), lerpf(float(a[2]), float(b[2]), t))
	return Vector2(-1.0, -1.0)


## How far a rest vertex is from the body's ellipse: 1 on the body, above 1 outside it. Negative off the body's length.
func _ellipse(p: Vector3, dy: float, dz: float) -> float:
	var hh_hw: Vector2 = _section(p.z * 1000.0 - dz)
	if hh_hw.x < 0.0:
		return -1.0
	var y: float = p.y * 1000.0 - dy
	var x: float = p.x * 1000.0
	return sqrt((x / hh_hw.y) ** 2 + (y / hh_hw.x) ** 2)


## The three sets the checks look at, as vertex ids, and the body's triangles as corner ids.
func _sets(sm: SkinnedMesh, sk: Skeleton3D) -> Dictionary:
	var head: Vector3 = sk.get_bone_global_pose(sk.find_bone("spine0")).origin
	var dy: float = head.y * 1000.0
	var dz: float = head.z * 1000.0 - 100.0
	var spine_idx: Dictionary = {}
	for n: String in SPINE:
		spine_idx[sk.find_bone(n)] = true
	var pect_idx: Dictionary = {sk.find_bone("pectoral_l"): true, sk.find_bone("pectoral_r"): true}
	var marking: PackedInt32Array = PackedInt32Array()
	var ovals: PackedInt32Array = PackedInt32Array()
	var pect: PackedInt32Array = PackedInt32Array()
	var on_body: PackedByteArray = PackedByteArray()
	on_body.resize(sm.verts.size())
	var seen: Dictionary = {}
	for v: int in range(sm.verts.size()):
		var top: int = 0
		for k: int in range(1, 4):
			if sm.weights[v * 4 + k] > sm.weights[v * 4 + top]:
				top = k
		var bone: int = sm.bone_of[sm.joints[v * 4 + top]]
		var key: Vector3i = Vector3i((sm.rest[v] * 20000.0).round())
		var e: float = _ellipse(sm.rest[v], dy, dz)
		if pect_idx.has(bone):
			if not seen.has([1, key]):
				seen[[1, key]] = true
				pect.append(v)
		elif spine_idx.has(bone) and e >= 0.0:
			if sm.surface_of[v] == 1 and sm.rest[v].z * 1000.0 - dz < 80.0:
				if not seen.has([2, key]):
					seen[[2, key]] = true
					marking.append(v)
			elif sm.surface_of[v] == 0:
				if e > 1.03:
					if not seen.has([3, key]):
						seen[[3, key]] = true
						ovals.append(v)
				elif e > 0.95:
					on_body[v] = 1
	var tris: PackedInt32Array = PackedInt32Array()
	for t: int in range(0, sm.indices.size(), 3):
		if on_body[sm.indices[t]] == 1 and on_body[sm.indices[t + 1]] == 1 and on_body[sm.indices[t + 2]] == 1:
			tris.append_array(PackedInt32Array([sm.indices[t], sm.indices[t + 1], sm.indices[t + 2]]))
	return {"marking": marking, "ovals": ovals, "pect": pect, "body": tris}


## A body made of its triangles in skeleton space. `side(p)` is positive outside it, negative inside: the signed
## distance to the nearest triangle (the sign from that triangle's winding, `outward` being +1 or -1).
class Body extends RefCounted:
	var a: PackedVector3Array = PackedVector3Array()
	var b: PackedVector3Array = PackedVector3Array()
	var c: PackedVector3Array = PackedVector3Array()
	var n: PackedVector3Array = PackedVector3Array()
	var zlo: PackedFloat32Array = PackedFloat32Array()
	var zhi: PackedFloat32Array = PackedFloat32Array()
	var outward: float = 1.0

	func fill(pos: Dictionary, tris: PackedInt32Array) -> void:
		a.clear()
		b.clear()
		c.clear()
		n.clear()
		zlo.clear()
		zhi.clear()
		for t: int in range(0, tris.size(), 3):
			var p0: Vector3 = pos[tris[t]]
			var p1: Vector3 = pos[tris[t + 1]]
			var p2: Vector3 = pos[tris[t + 2]]
			a.append(p0)
			b.append(p1)
			c.append(p2)
			n.append((p1 - p0).cross(p2 - p0).normalized())
			zlo.append(minf(p0.z, minf(p1.z, p2.z)))
			zhi.append(maxf(p0.z, maxf(p1.z, p2.z)))

	## Signed distance in metres: negative inside the body.
	func side(p: Vector3) -> float:
		var best: float = INF
		var sign_of: float = 1.0
		for i: int in range(a.size()):
			if p.z < zlo[i] - best or p.z > zhi[i] + best:
				continue
			var q: Vector3 = _closest(p, a[i], b[i], c[i])
			var d: float = p.distance_to(q)
			if d < best:
				best = d
				sign_of = 1.0 if (p - q).dot(n[i]) * outward >= 0.0 else -1.0
		return best * sign_of

	## Closest point of triangle (a, b, c) to p (Ericson, Real-Time Collision Detection).
	static func _closest(p: Vector3, a: Vector3, b: Vector3, c: Vector3) -> Vector3:
		var ab: Vector3 = b - a
		var ac: Vector3 = c - a
		var ap: Vector3 = p - a
		var d1: float = ab.dot(ap)
		var d2: float = ac.dot(ap)
		if d1 <= 0.0 and d2 <= 0.0:
			return a
		var bp: Vector3 = p - b
		var d3: float = ab.dot(bp)
		var d4: float = ac.dot(bp)
		if d3 >= 0.0 and d4 <= d3:
			return b
		var vc: float = d1 * d4 - d3 * d2
		if vc <= 0.0 and d1 >= 0.0 and d3 <= 0.0:
			return a + ab * (d1 / (d1 - d3))
		var cp: Vector3 = p - c
		var d5: float = ab.dot(cp)
		var d6: float = ac.dot(cp)
		if d6 >= 0.0 and d5 <= d6:
			return c
		var vb: float = d5 * d2 - d1 * d6
		if vb <= 0.0 and d2 >= 0.0 and d6 <= 0.0:
			return a + ac * (d2 / (d2 - d6))
		var va: float = d3 * d6 - d5 * d4
		if va <= 0.0 and (d4 - d3) >= 0.0 and (d5 - d6) >= 0.0:
			return b + (c - b) * ((d4 - d3) / ((d4 - d3) + (d5 - d6)))
		var den: float = 1.0 / (va + vb + vc)
		return a + ab * (vb * den) + ac * (vc * den)


## Poses covering a swim: `bodies` body phases, each with `flaps` points across the pectoral flap.
func _swim_poses(sk: Skeleton3D, f: Node3D, speed: float, turn: float, bodies: int, flaps: int, check: Callable) -> void:
	var mod: SwimModifier = SwimModifier.attach(f, load(TUNING) as SwimTuning)
	mod.set_speed(speed)
	mod.set_turn(turn)
	mod.set_frequency(0.0)
	var tuning: SwimTuning = load(TUNING) as SwimTuning
	for bph: int in range(bodies):
		mod.set_phase(TAU * float(bph) / float(bodies))
		for fl: int in range(flaps):
			mod.advance(1.0 / (tuning.pectoral_frequency * float(flaps)))
			mod.pose()
			check.call()
	sk.remove_child(mod)
	mod.free()
	sk.reset_bone_poses()


func _swim_scenario(label: String, speed: float, turn: float) -> void:
	var f: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(f)
	var sk: Skeleton3D = _skeleton(f)
	var sm: SkinnedMesh = _read(f, sk)
	var sets: Dictionary = _sets(sm, sk)
	var body_ids: Dictionary = {}
	for v: int in (sets["body"] as PackedInt32Array):
		body_ids[v] = true
	var body_list: PackedInt32Array = PackedInt32Array(body_ids.keys())
	expect(body_list.size() > 100 and (sets["marking"] as PackedInt32Array).size() > 50 and (sets["pect"] as PackedInt32Array).size() > 8,
			"%s: the body, marking and pectoral sets were found (%d, %d, %d)" % [label, body_list.size(), (sets["marking"] as PackedInt32Array).size(), (sets["pect"] as PackedInt32Array).size()])
	var watched: PackedInt32Array = PackedInt32Array()
	watched.append_array(sets["marking"] as PackedInt32Array)
	watched.append_array(sets["ovals"] as PackedInt32Array)
	watched.append_array(sets["pect"] as PackedInt32Array)
	var body: Body = Body.new()
	var state: Dictionary = {"rest_in": {}, "bad": {}}
	var measure: Callable = func() -> void:
		var pos: Dictionary = {}
		var bp: PackedVector3Array = _skin(sm, sk, body_list)
		for i: int in range(body_list.size()):
			pos[body_list[i]] = bp[i]
		body.fill(pos, sets["body"] as PackedInt32Array)
		var wp: PackedVector3Array = _skin(sm, sk, watched)
		for i: int in range(watched.size()):
			if (state["rest_in"] as Dictionary).has(watched[i]):
				continue
			var sd: float = body.side(wp[i])
			if sd < 0.0:
				(state["bad"] as Dictionary)[watched[i]] = true
	# rest first: vertices that start inside the body (the fin roots) are left out
	sk.reset_bone_poses()
	var rp: PackedVector3Array = _skin(sm, sk, body_list)
	var rest_pos: Dictionary = {}
	for i: int in range(body_list.size()):
		rest_pos[body_list[i]] = rp[i]
	body.fill(rest_pos, sets["body"] as PackedInt32Array)
	# the winding: marking vertices are on the outside of the body at rest
	var votes: float = 0.0
	body.outward = 1.0
	for v: int in (sets["marking"] as PackedInt32Array):
		votes += 1.0 if body.side(_skin(sm, sk, PackedInt32Array([v]))[0]) > 0.0 else -1.0
	body.outward = 1.0 if votes >= 0.0 else -1.0
	var wr: PackedVector3Array = _skin(sm, sk, watched)
	var rest_marking_in: int = 0
	for i: int in range(watched.size()):
		if body.side(wr[i]) < 0.0:
			(state["rest_in"] as Dictionary)[watched[i]] = true
			if sm.surface_of[watched[i]] == 1 or not (sets["pect"] as PackedInt32Array).has(watched[i]):
				rest_marking_in += 1
	expect(rest_marking_in == 0, "%s: no marking or oval vertex starts inside the body (%d)" % [label, rest_marking_in])
	_swim_poses(sk, f, speed, turn, 6, 10, measure)
	var names: Dictionary = {"marking": 0, "ovals": 0, "pect": 0}
	for v: int in (state["bad"] as Dictionary):
		for k: String in names:
			if (sets[k] as PackedInt32Array).has(v):
				names[k] = int(names[k]) + 1
	expect(int(names["marking"]) == 0, "%s: marking vertices inside the body: %d" % [label, int(names["marking"])])
	expect(int(names["ovals"]) == 0, "%s: oval vertices inside the body: %d" % [label, int(names["ovals"])])
	expect(int(names["pect"]) == 0, "%s: pectoral vertices inside the body: %d" % [label, int(names["pect"])])
	f.queue_free()


func test_swim_cycle_keeps_marking_ovals_and_pectorals_out_of_the_body() -> void:
	_swim_scenario("speed 1", 1.0, 0.0)


func test_hard_turn_keeps_marking_ovals_and_pectorals_out_of_the_body() -> void:
	_swim_scenario("turn 1", 1.0, 1.0)


func test_idle_keeps_marking_ovals_and_pectorals_out_of_the_body() -> void:
	_swim_scenario("idle", 0.0, 0.0)

const SCALED_ROLES: Array[String] = ["blue_tang_body", "blue_tang_marking"]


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
