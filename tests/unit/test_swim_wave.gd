extends TestCase
## Swim wave maths (no scene), SwimModifier setup, and the imported herring.

const HERRING: String = "res://assets/models/organics/herring/herring.tscn"
const TUNING: String = "res://src/creature/herring_swim_tuning.tres"
## The nose bone may yaw at most this many degrees at full speed.
const NOSE_TOLERANCE_DEG: float = 2.0
## 50 modifiers advance and pose in under this many ms per frame on average.
const FRAME_BUDGET_MS: float = 5.0


func _t() -> SwimTuning:
	return SwimTuning.new()


func test_phase_increases_toward_tail() -> void:
	var t: SwimTuning = _t()
	# Phase lag grows with index, so the wave phase decreases down the body relative to the head.
	for i: int in range(1, SwimWave.chain_size(t)):
		expect(SwimWave.bone_phase(t, 1.0, i) < SwimWave.bone_phase(t, 1.0, i - 1), "lag grows at %d" % i)
	var last: int = SwimWave.chain_size(t) - 1
	var step: float = SwimWave.bone_phase(t, 0.0, last - 1) - SwimWave.bone_phase(t, 0.0, last)
	expect(step > TAU * t.lag_per_bone, "tail lags more than one bone step")


func test_amplitude_grows_toward_tail() -> void:
	var t: SwimTuning = _t()
	var last: int = SwimWave.chain_size(t) - 1
	for i: int in range(1, last):
		expect(SwimWave.amplitude(t, i, 1.0) > SwimWave.amplitude(t, i - 1, 1.0), "amplitude grows at %d" % i)
	# The halved tail (#989) sits just under the last spine bone, not above it.
	expect(SwimWave.amplitude(t, last, 1.0) > 0.9 * SwimWave.amplitude(t, last - 1, 1.0), "tail stays near the last spine bone")


func test_nose_stays_nearly_still() -> void:
	var t: SwimTuning = _t()
	var worst: float = 0.0
	for k: int in 64:
		worst = maxf(worst, absf(SwimWave.body_yaw(t, 0, float(k) * 0.1, 1.0, 0.0)))
	expect(rad_to_deg(worst) < NOSE_TOLERANCE_DEG, "nose yaw %f deg < %f" % [rad_to_deg(worst), NOSE_TOLERANCE_DEG])


func test_idle_sway_is_smaller() -> void:
	var t: SwimTuning = _t()
	var last: int = SwimWave.chain_size(t) - 1
	var idle: float = SwimWave.amplitude(t, last, 0.0)
	expect(idle > 0.0, "idle sway remains")
	expect(idle < SwimWave.amplitude(t, last, 1.0), "idle smaller than full speed")
	expect(SwimWave.frequency(t, 0.0) < SwimWave.frequency(t, 1.0), "slower at idle")


func test_turn_bends_opposite_ways() -> void:
	var t: SwimTuning = _t()
	var last: int = SwimWave.chain_size(t) - 1
	# Average over a full cycle so the wave cancels and only the bend remains.
	var pos: float = 0.0
	var neg: float = 0.0
	for k: int in 100:
		var p: float = TAU * float(k) / 100.0
		pos += SwimWave.body_yaw(t, last, p, 0.5, 1.0)
		neg += SwimWave.body_yaw(t, last, p, 0.5, -1.0)
	expect(pos > 0.0 and neg < 0.0, "opposite sides: %f %f" % [pos, neg])
	expect_near(pos, -neg, 0.001, "symmetric")


func test_pectorals_harder_when_turning_or_slow() -> void:
	var t: SwimTuning = _t()
	var base: float = absf(SwimWave.pectoral_yaw(t, PI / 2.0, 1.0, 0.0))
	expect(absf(SwimWave.pectoral_yaw(t, PI / 2.0, 1.0, 1.0)) > base, "turn")
	expect(absf(SwimWave.pectoral_yaw(t, PI / 2.0, 0.0, 0.0)) > base, "slow")


func _rig() -> Skeleton3D:
	var s: Skeleton3D = Skeleton3D.new()
	for n: String in ["spine0", "spine1", "spine2", "spine3", "spine4", "tail", "dorsal", "pectoral_l", "pectoral_r", "pelvic_l", "pelvic_r"]:
		s.add_bone(n)
	return s


func test_different_start_phases_give_different_poses() -> void:
	var skel: Skeleton3D = _rig()
	runner.add_child(skel)
	var a: SwimModifier = SwimModifier.new()
	var b: SwimModifier = SwimModifier.new()
	skel.add_child(a)
	skel.add_child(b)
	expect(a.ready_ok and b.ready_ok, "both set up")
	a.set_phase(0.0)
	b.set_phase(2.0)
	a.set_speed(1.0)
	b.set_speed(1.0)
	var tail: int = skel.find_bone("tail")
	a.pose()
	var qa: Quaternion = skel.get_bone_pose_rotation(tail)
	b.pose()
	var qb: Quaternion = skel.get_bone_pose_rotation(tail)
	expect(not qa.is_equal_approx(qb), "poses differ")
	var c: SwimModifier = SwimModifier.new()
	var d: SwimModifier = SwimModifier.new()
	skel.add_child(c)
	skel.add_child(d)
	expect(not is_equal_approx(c.get_phase(), d.get_phase()), "random start phases differ")
	skel.queue_free()


func test_missing_bone_fails_loudly() -> void:
	var skel: Skeleton3D = Skeleton3D.new()
	skel.add_bone("spine0")
	runner.add_child(skel)
	var m: SwimModifier = SwimModifier.new()
	m.tuning = _t()
	expect(not m.setup(skel), "setup returns false")
	expect(not m.ready_ok, "not ready")
	m.free()
	skel.queue_free()


func test_imported_herring_poses_tail_not_nose() -> void:
	var fish: Node3D = (load(HERRING) as PackedScene).instantiate() as Node3D
	runner.add_child(fish)
	var m: SwimModifier = SwimModifier.attach(fish, load(TUNING) as SwimTuning)
	expect(m != null and m.ready_ok, "modifier finds every bone by name")
	if m == null:
		fish.queue_free()
		return
	var skel: Skeleton3D = m.get_skeleton()
	var nose: int = skel.find_bone("spine0")
	var tail: int = skel.find_bone("tail")
	var tail_rest: Quaternion = skel.get_bone_rest(tail).basis.get_rotation_quaternion()
	var nose_rest: Quaternion = skel.get_bone_rest(nose).basis.get_rotation_quaternion()
	m.set_speed(1.0)
	var tail_max: float = 0.0
	var nose_max: float = 0.0
	for k: int in 40:
		m.advance(0.05)
		m.pose()
		tail_max = maxf(tail_max, rad_to_deg(tail_rest.angle_to(skel.get_bone_pose_rotation(tail))))
		nose_max = maxf(nose_max, rad_to_deg(nose_rest.angle_to(skel.get_bone_pose_rotation(nose))))
	expect(tail_max > 10.0, "tail moves: %f deg" % tail_max)
	expect(nose_max < NOSE_TOLERANCE_DEG, "nose within %f deg: %f" % [NOSE_TOLERANCE_DEG, nose_max])
	fish.queue_free()


func test_fifty_modifiers_fit_the_frame() -> void:
	var mods: Array[SwimModifier] = []
	var fish: Array[Node3D] = []
	var ps: PackedScene = load(HERRING) as PackedScene
	for k: int in 50:
		var f: Node3D = ps.instantiate() as Node3D
		runner.add_child(f)
		var m: SwimModifier = SwimModifier.attach(f, load(TUNING) as SwimTuning)
		m.set_speed(0.7)
		mods.append(m)
		fish.append(f)
	var frames: int = 20
	var t0: int = Time.get_ticks_usec()
	for fr: int in frames:
		for m: SwimModifier in mods:
			m.advance(1.0 / 60.0)
			m.pose()
	var ms: float = float(Time.get_ticks_usec() - t0) / 1000.0 / float(frames)
	expect(ms < FRAME_BUDGET_MS, "50 modifiers take %f ms per frame (< %f)" % [ms, FRAME_BUDGET_MS])
	for f: Node3D in fish:
		f.queue_free()


func test_tail_peak_yaw_is_21_degrees_at_full_speed() -> void:
	var t: SwimTuning = load(TUNING) as SwimTuning
	var last: int = SwimWave.chain_size(t) - 1
	var peak: float = 0.0
	for k: int in 360:
		peak = maxf(peak, absf(SwimWave.body_yaw(t, last, deg_to_rad(float(k)), 1.0, 0.0)))
	expect(absf(rad_to_deg(peak) - 21.0) <= 1.0, "tail peak %f deg" % rad_to_deg(peak))


func test_pectoral_drive_override() -> void:
	var t: SwimTuning = _t()
	var auto: float = SwimWave.pectoral_yaw(t, PI / 2.0, 0.5, 0.3)
	expect(is_equal_approx(SwimWave.pectoral_yaw(t, PI / 2.0, 0.5, 0.3, -1.0), auto), "-1 is automatic")
	expect(SwimWave.pectoral_yaw(t, PI / 2.0, 0.5, 0.3, 0.0) == 0.0, "0 holds")
	expect(is_equal_approx(SwimWave.pectoral_yaw(t, PI / 2.0, 0.0, 0.0, 1.0), deg_to_rad(t.pectoral_deg)), "1 is base")


func _rest_dev(skel: Skeleton3D, bone: String, rest: Quaternion) -> float:
	return rad_to_deg(rest.angle_to(skel.get_bone_pose_rotation(skel.find_bone(bone))))


func test_hover_keeps_body_still_and_pectorals_moving() -> void:
	var skel: Skeleton3D = _rig()
	runner.add_child(skel)
	var m: SwimModifier = SwimModifier.new()
	m.tuning = _t()
	skel.add_child(m)
	m.body_wave_enabled = false
	m.pectoral_drive = 1.0
	m.set_turn(1.0)
	var rest: Quaternion = skel.get_bone_rest(skel.find_bone("tail")).basis.get_rotation_quaternion()
	var tail_dev: float = 0.0
	var spine_dev: float = 0.0
	var pec_dev: float = 0.0
	m.set_speed(1.0)
	for k: int in 30:
		m.advance(0.05)
		m.pose()
		tail_dev = maxf(tail_dev, _rest_dev(skel, "tail", rest))
		spine_dev = maxf(spine_dev, _rest_dev(skel, "spine3", rest))
		pec_dev = maxf(pec_dev, _rest_dev(skel, "pectoral_l", rest))
	expect(tail_dev < 0.01 and spine_dev < 0.01, "spine and tail at rest: %f %f" % [tail_dev, spine_dev])
	expect(pec_dev > 3.0, "pectorals move: %f" % pec_dev)
	skel.queue_free()


func test_pectoral_drive_zero_holds_fins_while_body_swims() -> void:
	var skel: Skeleton3D = _rig()
	runner.add_child(skel)
	var m: SwimModifier = SwimModifier.new()
	m.tuning = _t()
	skel.add_child(m)
	m.pectoral_drive = 0.0
	var rest: Quaternion = skel.get_bone_rest(skel.find_bone("tail")).basis.get_rotation_quaternion()
	var tail_dev: float = 0.0
	var pec_dev: float = 0.0
	m.set_speed(1.0)
	for k: int in 30:
		m.advance(0.05)
		m.pose()
		tail_dev = maxf(tail_dev, _rest_dev(skel, "tail", rest))
		pec_dev = maxf(pec_dev, _rest_dev(skel, "pectoral_l", rest))
	expect(tail_dev > 5.0, "body swims: %f" % tail_dev)
	expect(pec_dev < 1.5, "pectorals hold (flutter only): %f" % pec_dev)
	skel.queue_free()
