extends TestCase
## The stingray's wing keeps its thickness through the glide: over a full cycle at full stroke, every top vertex stays
## above its matching underside vertex, so the pale underside never shows through the back.

const SCENE: String = "res://src/creature/stingray_glider.tscn"
const STEPS: int = 36
const MATCH_M: float = 0.012   ## a top and an underside vertex match when they share X and Z to this (metres)


func _skinned(m: MeshInstance3D, sk: Skeleton3D, surface: int) -> PackedVector3Array:
	var bone_of: Array[int] = []
	for i: int in range(m.skin.get_bind_count()):
		var bi: int = m.skin.get_bind_bone(i)
		bone_of.append(bi if bi >= 0 else sk.find_bone(m.skin.get_bind_name(i)))
	var arrays: Array = m.mesh.surface_get_arrays(surface)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var joints: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var out: PackedVector3Array = PackedVector3Array()
	for v: int in range(verts.size()):
		var p: Vector3 = Vector3.ZERO
		for k: int in range(4):
			var w: float = weights[v * 4 + k]
			if w > 0.0:
				var j: int = joints[v * 4 + k]
				p += w * (sk.get_bone_global_pose(bone_of[j]) * m.skin.get_bind_pose(j) * verts[v])
		out.append(p)
	return out


func test_underside_stays_below_the_back_over_a_full_stroke() -> void:
	var g: StingrayGlider = (load(SCENE) as PackedScene).instantiate() as StingrayGlider
	runner.add_child(g)
	var sk: Skeleton3D = g.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var m: MeshInstance3D = g.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var rest_top: PackedVector3Array = m.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var rest_bot: PackedVector3Array = m.mesh.surface_get_arrays(1)[Mesh.ARRAY_VERTEX]
	# match each wing top vertex to the nearest underside vertex in plan (X, Z)
	var pairs: Array[Vector2i] = []
	for i: int in range(rest_top.size()):
		var t: Vector3 = rest_top[i]
		if absf(t.x) < 0.1:
			continue
		var best: int = -1
		var best_d: float = MATCH_M
		for j: int in range(rest_bot.size()):
			var d: float = Vector2(t.x - rest_bot[j].x, t.z - rest_bot[j].z).length()
			if d < best_d:
				best_d = d
				best = j
		if best >= 0:
			pairs.append(Vector2i(i, best))
	expect(pairs.size() > 200, "wing vertices matched top to underside (%d)" % pairs.size())
	# matched vertices carry the same bone weights, so they bend as one thickness
	var ta: Array = m.mesh.surface_get_arrays(0)
	var ba: Array = m.mesh.surface_get_arrays(1)
	var unequal: int = 0
	for p: Vector2i in pairs:
		for k: int in range(4):
			var a: int = p.x * 4 + k
			var b: int = p.y * 4 + k
			if (ta[Mesh.ARRAY_BONES] as PackedInt32Array)[a] != (ba[Mesh.ARRAY_BONES] as PackedInt32Array)[b] \
					or absf((ta[Mesh.ARRAY_WEIGHTS] as PackedFloat32Array)[a] - (ba[Mesh.ARRAY_WEIGHTS] as PackedFloat32Array)[b]) > 0.001:
				unequal += 1
				break
	expect(unequal == 0, "%d of %d matched wing vertices have unequal weights" % [unequal, pairs.size()])
	g.set_speed(1.0)
	g.set_turn(1.0)   # the largest stroke: full speed with the full bank
	var worst: float = INF
	var ratio: float = INF
	for s: int in range(STEPS):
		g.set_phase(TAU * float(s) / float(STEPS))
		g.pose()
		var top: PackedVector3Array = _skinned(m, sk, 0)
		var bot: PackedVector3Array = _skinned(m, sk, 1)
		for p: Vector2i in pairs:
			worst = minf(worst, top[p.x].y - bot[p.y].y)
			var rg: float = rest_top[p.x].y - rest_bot[p.y].y
			if rg > 0.002:
				var r: float = (top[p.x].y - bot[p.y].y) / rg
				if r < ratio:
					ratio = r
	expect(ratio > 0.4, "the wing keeps at least 40%% of its rest thickness at every vertex (%f)" % ratio)
	expect(worst > -0.0001, "the back stays above the underside at every wing vertex (worst %f m)" % worst)
	g.free()
