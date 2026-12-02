extends TestCase
## The herring swim demo's test-surface toggle, and that the pattern sticks to the body as it swims (M28.4).
## The shader samples the pattern at each vertex's rest-pose coordinates (UV = x, y; UV2.x = z), which skinning never
## touches, while the skinned position follows the bones. Both are checked on marked body vertices at two swim phases.

const DEMO: String = "res://tests/herring_swim_demo.tscn"
const MARKS: int = 12


func _demo() -> Node3D:
	var d: Node3D = (load(DEMO) as PackedScene).instantiate() as Node3D
	d.set_process(false)
	runner.add_child(d)
	return d


func _body(d: Node3D) -> Dictionary:
	return (d.call("body_surfaces") as Array[Dictionary])[0]


## Position of vertex `v` of surface `s` after the skeleton's current pose, in the mesh instance's space.
func _skinned(mi: MeshInstance3D, skel: Skeleton3D, arrays: Array, v: int) -> Vector3:
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var per: int = bones.size() / verts.size()
	var out: Vector3 = Vector3.ZERO
	for k: int in range(per):
		var w: float = weights[v * per + k]
		if w <= 0.0:
			continue
		var bi: int = bones[v * per + k]
		var bone: int = skel.find_bone(mi.skin.get_bind_name(bi))
		out += w * (skel.get_bone_global_pose(bone) * mi.skin.get_bind_pose(bi) * verts[v])
	return out


func _marks(count: int) -> PackedInt32Array:
	var m: PackedInt32Array = PackedInt32Array()
	for i: int in range(count):
		m.append(i * 800 / count)
	return m


func test_pattern_coordinate_stays_while_the_body_moves() -> void:
	var d: Node3D = _demo()
	var e: Dictionary = _body(d)
	var mi: MeshInstance3D = e["mesh"] as MeshInstance3D
	var s: int = int(e["surface"])
	var skel: Skeleton3D = d.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var cam: Camera3D = d.get_node("Camera3D") as Camera3D
	var before: Array = mi.mesh.surface_get_arrays(s)
	var verts: PackedVector3Array = before[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = before[Mesh.ARRAY_TEX_UV]
	var uv2: PackedVector2Array = before[Mesh.ARRAY_TEX_UV2]
	var marks: PackedInt32Array = _marks(MARKS)
	var coord: Array[Vector3] = []
	var screen: Array[PackedVector2Array] = []
	var world: Array[PackedVector3Array] = []
	var phases: Array[float] = [0.0, 0.3]
	for t: float in phases:
		d.call("apply", t * float(d.get("PERIOD")))
		var after: Array = mi.mesh.surface_get_arrays(s)
		var uvn: PackedVector2Array = after[Mesh.ARRAY_TEX_UV]
		var uv2n: PackedVector2Array = after[Mesh.ARRAY_TEX_UV2]
		var sc: PackedVector2Array = PackedVector2Array()
		var wp: PackedVector3Array = PackedVector3Array()
		for v: int in marks:
			var p: Vector3 = _skinned(mi, skel, before, v)
			wp.append(p)
			sc.append(cam.unproject_position(mi.global_transform * p))
			# the pattern coordinate is the rest position and does not depend on the pose
			expect(uvn[v] == uv[v] and uv2n[v] == uv2[v], "vertex %d coordinate unchanged at phase %f" % [v, t])
			expect_near(uvn[v].x, verts[v].x, 0.0001, "u is rest x")
			expect_near(uvn[v].y, verts[v].y, 0.0001, "v is rest y")
			expect_near(uv2n[v].x, verts[v].z, 0.0001, "u2 is rest z")
		screen.append(sc)
		world.append(wp)
	expect(not marks.is_empty(), "marked points")
	# the skinned position follows the bones: tailward marks move between the phases, the nose barely does
	var moved: float = 0.0
	var nose_moved: float = 0.0
	var nose_z: float = -INF
	var tail_z: float = INF
	for v: int in marks:
		nose_z = maxf(nose_z, verts[v].z)
		tail_z = minf(tail_z, verts[v].z)
	for i: int in range(marks.size()):
		var dist: float = world[0][i].distance_to(world[1][i])
		moved = maxf(moved, dist)
		if verts[marks[i]].z > nose_z - 0.25 * (nose_z - tail_z):
			nose_moved = maxf(nose_moved, dist)
	expect(moved > 0.01, "the tail swings between phases: %f m" % moved)
	expect(nose_moved < moved, "the nose end moves less than the tail: %f vs %f" % [nose_moved, moved])
	var screen_moved: float = 0.0
	for i: int in range(marks.size()):
		screen_moved = maxf(screen_moved, screen[0][i].distance_to(screen[1][i]))
	expect(screen_moved > 1.0, "screen positions follow the bones: %f px" % screen_moved)
	d.free()


func test_skinning_at_rest_reproduces_the_rest_positions() -> void:
	var d: Node3D = _demo()
	var e: Dictionary = _body(d)
	var mi: MeshInstance3D = e["mesh"] as MeshInstance3D
	var skel: Skeleton3D = d.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	skel.reset_bone_poses()
	var arrays: Array = mi.mesh.surface_get_arrays(int(e["surface"]))
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for v: int in _marks(MARKS):
		expect(_skinned(mi, skel, arrays, v).distance_to(verts[v]) < 0.0005, "vertex %d at rest" % v)
	d.free()


func test_toggle_swaps_the_body_material() -> void:
	var d: Node3D = _demo()
	var e: Dictionary = _body(d)
	var mi: MeshInstance3D = e["mesh"] as MeshInstance3D
	var s: int = int(e["surface"])
	expect(not bool(d.get("test_surface")), "off by default")
	expect(mi.get_surface_override_material(s) == null, "plain role while off")
	d.set("test_surface", true)
	var m: WorldRoleMaterial = mi.get_surface_override_material(s) as WorldRoleMaterial
	expect(m != null, "test material while on")
	if m != null:
		expect(m.surface != null and m.surface.mask != null, "the test surface with its mask")
		expect(m.pattern_active(), "the pattern is on")
		expect(m.get_shader_parameter(&"use_pattern") == true, "pattern parameters set")
	d.set("test_surface", false)
	expect(mi.get_surface_override_material(s) == null, "plain role again after toggling off")
	# fins and eyes are never touched
	for o: int in range(mi.mesh.get_surface_count()):
		if o != s:
			expect(mi.get_surface_override_material(o) == null, "surface %d untouched" % o)
	d.free()
