extends TestCase
## Pulse maths (no scene), PulseModifier setup and pose on the rigged moon jelly, and the moon jelly demo.

const JELLY: String = "res://assets/models/organics/moon_jelly/moon_jelly.tscn"
const DEMO: String = "res://assets/models/organics/moon_jelly/moon_jelly_rig_demo.tscn"
const TUNING: String = "res://src/creature/moon_jelly_pulse_tuning.tres"


func _tuning() -> PulseTuning:
	return load(TUNING) as PulseTuning


func _make(t: PulseTuning = null) -> Array:
	var root: Node3D = (load(JELLY) as PackedScene).instantiate() as Node3D
	runner.add_child(root)
	var m: PulseModifier = PulseModifier.attach(root, t if t != null else _tuning())
	return [root, m]


func _skel(root: Node3D) -> Skeleton3D:
	return root.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


func test_contraction_squeezes_fast_and_relaxes_slow() -> void:
	var t: PulseTuning = _tuning()
	expect_near(PulseModifier.contraction(t, 0.0), 0.0)
	expect_near(PulseModifier.contraction(t, TAU * t.squeeze_share), 1.0)
	expect_near(PulseModifier.contraction(t, TAU * 0.999), 0.0, 0.01)
	expect(PulseModifier.contraction(t, TAU * 0.2) > PulseModifier.contraction(t, TAU * 0.8), "quick squeeze, slow recovery")


func test_intensity_raises_rate_and_amplitude() -> void:
	var t: PulseTuning = _tuning()
	expect(PulseModifier.frequency(t, 1.0) > PulseModifier.frequency(t, 0.5), "rate")
	expect(PulseModifier.frequency(t, 0.5) > PulseModifier.frequency(t, 0.0), "rate")
	var peak: float = TAU * t.squeeze_share
	expect(PulseModifier.rim_angle(t, peak, 1.0) > PulseModifier.rim_angle(t, peak, 0.5), "rim amplitude")
	expect(PulseModifier.rim_angle(t, peak, 0.5) > PulseModifier.rim_angle(t, peak, 0.0), "rim amplitude")


func test_body_rises_on_pulse_and_sinks_between() -> void:
	var t: PulseTuning = _tuning()
	expect(PulseModifier.bob(t, TAU * t.squeeze_share, 1.0) > 0.0, "up on the pulse")
	expect(PulseModifier.bob(t, 0.0, 1.0) < 0.0, "below rest between pulses")


func test_trail_lags_the_pulse() -> void:
	var t: PulseTuning = _tuning()
	var peak: float = TAU * t.squeeze_share
	# The chain's tip peaks later than the pulse itself.
	expect(PulseModifier.trail_angle(t, 2, peak, 1.0) < deg_to_rad(t.trail_deg), "tip is not at full swing at the squeeze")
	var later: float = PulseModifier.trail_angle(t, 2, peak + TAU * t.trail_lag * 3.0, 1.0)
	expect(later > PulseModifier.trail_angle(t, 2, peak, 1.0), "tip peaks after the squeeze")


func test_pose_drives_the_bones() -> void:
	var made: Array = _make()
	var root: Node3D = made[0] as Node3D
	var m: PulseModifier = made[1] as PulseModifier
	expect(m != null and m.ready_ok, "every bone found")
	var sk: Skeleton3D = _skel(root)
	var t: PulseTuning = _tuning()
	m.set_intensity(1.0)
	var rim: int = sk.find_bone("rim_0")
	var arm: int = sk.find_bone("arm0_2")
	var crown: int = sk.find_bone("root")
	m.set_phase(0.0)
	m.pose()
	var rim0: Quaternion = sk.get_bone_pose_rotation(rim)
	var y0: float = sk.get_bone_pose_position(crown).y
	expect_near(sk.get_bone_pose_rotation(rim).angle_to(sk.get_bone_rest(rim).basis.get_rotation_quaternion()), 0.0, 0.001)
	m.set_phase(TAU * t.squeeze_share)
	m.pose()
	expect_near(sk.get_bone_pose_rotation(rim).angle_to(rim0), deg_to_rad(t.rim_deg), 0.001)
	expect(sk.get_bone_pose_position(crown).y > y0, "body rose")
	expect(sk.get_bone_pose_rotation(arm) != sk.get_bone_rest(arm).basis.get_rotation_quaternion(), "arm trails")
	root.queue_free()


func test_instances_start_at_different_phases() -> void:
	var a: Array = _make()
	var b: Array = _make()
	var pa: PulseModifier = a[1] as PulseModifier
	var pb: PulseModifier = b[1] as PulseModifier
	expect(not is_equal_approx(pa.get_phase(), pb.get_phase()), "random start phase")
	pa.set_phase(0.3)
	pb.set_phase(2.0)
	pa.pose()
	pb.pose()
	var ia: int = _skel(a[0] as Node3D).find_bone("rim_0")
	expect(_skel(a[0] as Node3D).get_bone_pose_rotation(ia) != _skel(b[0] as Node3D).get_bone_pose_rotation(ia), "different phases differ")
	(a[0] as Node3D).queue_free()
	(b[0] as Node3D).queue_free()


func test_missing_bone_fails_loudly() -> void:
	var t: PulseTuning = PulseTuning.new()
	t.root_bone = &"root"
	t.rim_bones = PackedStringArray(["rim_0", "no_such_bone"])
	var root: Node3D = (load(JELLY) as PackedScene).instantiate() as Node3D
	runner.add_child(root)
	var sk: Skeleton3D = _skel(root)
	var m: PulseModifier = PulseModifier.new()
	m.tuning = t
	expect(not m.setup(sk), "setup reports the missing bone")
	expect(not m.ready_ok, "not ready")
	m.free()
	root.queue_free()


func test_demo_loads_moves_bones_and_keys_pick_three_intensities() -> void:
	var d: MoonJellyRigDemo = (load(DEMO) as PackedScene).instantiate() as MoonJellyRigDemo
	runner.add_child(d)
	expect(d.pulse != null and d.pulse.ready_ok, "demo attached the pulse")
	var seen: Array[float] = []
	for k: Key in [KEY_1, KEY_2, KEY_3]:
		expect(d.handle_key(k), "key handled")
		seen.append(d.pulse.intensity)
	expect(seen[0] != seen[1] and seen[1] != seen[2] and seen[0] != seen[2], "three distinct intensities")
	expect(not d.handle_key(KEY_Z), "other keys ignored")
	var sk: Skeleton3D = d.jelly.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var i: int = sk.find_bone("rim_0")
	d.pulse.set_phase(0.0)
	d.pulse.pose()
	var before: Quaternion = sk.get_bone_pose_rotation(i)
	d.pulse.advance(0.4)
	d.pulse.pose()
	expect(sk.get_bone_pose_rotation(i) != before, "bones moved")
	d.free()


func test_splay_defaults_to_zero_and_leaves_the_pose_alone() -> void:
	expect_near(PulseTuning.new().trail_splay_deg, 0.0)
	for path: String in ["moon_jelly", "crystal_jelly", "atolla_jelly", "cauliflower_jelly"]:
		var tp: String = "res://src/creature/%s_pulse_tuning.tres" % path
		var tuning: PulseTuning = load(tp) as PulseTuning
		expect_near(tuning.trail_splay_deg, 0.0)
		var sc: String = "res://assets/models/organics/%s/%s.tscn" % [path, path]
		var root: Node3D = (load(sc) as PackedScene).instantiate() as Node3D
		runner.add_child(root)
		var m: PulseModifier = PulseModifier.attach(root, tuning)
		var sk: Skeleton3D = _skel(root)
		m.set_intensity(0.8)
		m.set_phase(TAU * 0.7)
		m.pose()
		var last: Dictionary = {}   ## a bone listed twice takes the later entry's depth
		for k: int in tuning.trail_bones.size():
			last[tuning.trail_bones[k]] = k
		for bone_name: String in last:
			var k: int = last[bone_name] as int
			var i: int = sk.find_bone(bone_name)
			var want: Quaternion = Quaternion(m._axis[i] as Vector3, PulseModifier.trail_angle(tuning, k % tuning.trail_chain_length, m.get_phase(), 0.8)) * (m._rest[i] as Quaternion)
			expect(sk.get_bone_pose_rotation(i).is_equal_approx(want), "%s %s pose unchanged" % [path, bone_name])
		root.queue_free()
