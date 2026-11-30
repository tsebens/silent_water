extends TestCase
## The anglerfish movement behaviour: formulas, per-instance phase, loud failure on a missing bone, the jaw snap.

const SCENE: String = "res://src/creature/anglerfish_swimmer.tscn"


func _make() -> AnglerfishSwimmer:
	var s: AnglerfishSwimmer = (load(SCENE) as PackedScene).instantiate() as AnglerfishSwimmer
	runner.add_child(s)
	return s


func _skel(s: AnglerfishSwimmer) -> Skeleton3D:
	return s.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


func _yaw_of(skel: Skeleton3D, bone: String) -> float:
	var i: int = skel.find_bone(bone)
	var q: Quaternion = skel.get_bone_rest(i).basis.get_rotation_quaternion().inverse() * skel.get_bone_pose_rotation(i)
	return q.get_euler(EULER_ORDER_YXZ).y


func test_wrapper_has_skeleton_and_active_behaviour() -> void:
	var s: AnglerfishSwimmer = _make()
	var skels: Array[Node] = s.find_children("*", "Skeleton3D", true, false)
	expect(skels.size() == 1, "one Skeleton3D")
	expect(s.ready_ok, "every bone found")
	expect(s.tuning != null, "default tuning set")
	expect(s.is_processing(), "processing")
	s.free()


func test_default_tuning_resource_loads() -> void:
	var t: AnglerfishTuning = load("res://src/creature/anglerfish_tuning.tres") as AnglerfishTuning
	expect(t != null, "tuning resource loads")
	if t != null:
		expect(t.swim_frequency < 1.0, "slower than the herring")


func test_driven_bones_follow_formula() -> void:
	var s: AnglerfishSwimmer = _make()
	var t: AnglerfishTuning = s.tuning
	var skel: Skeleton3D = _skel(s)
	s.set_speed(0.6)
	s.set_phase(1.3)
	s.pose()
	for k: int in t.spine_bones.size():
		var want: float = deg_to_rad(t.body_yaw_deg[k]) * lerpf(t.idle_amplitude, 1.0, 0.6) * sin(1.3 - TAU * t.lag_per_bone * float(k))
		expect(absf(_yaw_of(skel, t.spine_bones[k]) - want) < 0.001, "spine%d yaw follows the wave" % k)
	var tail_want: float = AnglerfishSwimmer.body_yaw(t, t.spine_bones.size(), 1.3, 0.6)
	expect(absf(_yaw_of(skel, String(t.tail_bone)) - tail_want) < 0.001, "tail yaw follows the wave")
	expect(absf(AnglerfishSwimmer.head_yaw(t, 1.3, 0.6)) < absf(AnglerfishSwimmer.body_yaw(t, 3, 1.3, 0.6)) + 0.2, "head is heavy")
	var peak_tail: float = 0.0
	var peak_head: float = 0.0
	for i: int in 64:
		var ph: float = TAU * float(i) / 64.0
		peak_tail = maxf(peak_tail, absf(AnglerfishSwimmer.body_yaw(t, 4, ph, 1.0)))
		peak_head = maxf(peak_head, absf(AnglerfishSwimmer.head_yaw(t, ph, 1.0)))
	expect(peak_head * 5.0 < peak_tail, "head barely moves next to the tail")
	expect(AnglerfishSwimmer.body_frequency(t, 0.0) < AnglerfishSwimmer.body_frequency(t, 1.0), "speed raises frequency")
	s.free()


func test_lure_lags_and_pectorals_scull_at_rest() -> void:
	var s: AnglerfishSwimmer = _make()
	var t: AnglerfishTuning = s.tuning
	var skel: Skeleton3D = _skel(s)
	s.pose()
	var want: float = AnglerfishSwimmer.lure_yaw(t, 1, s._lure_phase)
	expect(absf(_yaw_of(skel, "lure1") - want) < 0.001, "lure1 follows its formula")
	expect(AnglerfishSwimmer.pectoral_yaw(t, PI / 2.0, 0.0, 0.0) > AnglerfishSwimmer.pectoral_yaw(t, PI / 2.0, 0.0, 1.0), "pectorals scull harder when hanging")
	s.free()


func test_two_instances_differ_in_phase() -> void:
	var a: AnglerfishSwimmer = _make()
	var b: AnglerfishSwimmer = _make()
	expect(not is_equal_approx(a.get_phase(), b.get_phase()), "start phases differ")
	a.set_speed(1.0)
	b.set_speed(1.0)
	a.pose()
	b.pose()
	var qa: Quaternion = _skel(a).get_bone_pose_rotation(_skel(a).find_bone("tail"))
	var qb: Quaternion = _skel(b).get_bone_pose_rotation(_skel(b).find_bone("tail"))
	expect(not qa.is_equal_approx(qb), "poses differ")
	a.free()
	b.free()


func test_missing_bone_fails_loudly() -> void:
	var skel: Skeleton3D = Skeleton3D.new()
	skel.add_bone("spine0")
	runner.add_child(skel)
	var s: AnglerfishSwimmer = AnglerfishSwimmer.new()
	expect(not s.setup(skel), "setup returns false")
	expect(not s.ready_ok, "not ready")
	s.free()
	skel.queue_free()


func test_snap_opens_wide_then_closes() -> void:
	var s: AnglerfishSwimmer = _make()
	var t: AnglerfishTuning = s.tuning
	var skel: Skeleton3D = _skel(s)
	var jaw: int = skel.find_bone("jaw")
	s.pose()
	var closed: float = absf(skel.get_bone_pose_rotation(jaw).get_euler().x)
	expect(closed <= deg_to_rad(t.gape_max_deg) + 0.001, "resting gape is small")
	s.snap()
	expect(s.is_snapping(), "snapping")
	s.advance(t.snap_open_time)
	s.pose()
	var wide: float = absf(skel.get_bone_pose_rotation(jaw).get_euler().x)
	expect(absf(wide - deg_to_rad(t.snap_open_deg)) < 0.01, "jaw wide at the top of the snap")
	s.advance(t.snap_close_time + 0.01)
	s.pose()
	var after: float = absf(skel.get_bone_pose_rotation(jaw).get_euler().x)
	expect(after <= deg_to_rad(t.gape_max_deg) + 0.001, "jaw back to the resting gape")
	expect(not s.is_snapping(), "snap finished")
	expect(t.snap_close_time < t.snap_open_time, "shuts faster than it opens")
	s.free()
