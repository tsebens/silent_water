extends TestCase
## The School node: stride rule, turn sign, caps, respawn, timing.

const TUNING_PATH: String = "res://src/creature/herring_school_tuning.tres"
const DT: float = 1.0 / 30.0

var t: SchoolTuning
var swim: SwimTuning


func before_each() -> void:
	t = (load(TUNING_PATH) as SchoolTuning).duplicate() as SchoolTuning
	swim = SwimTuning.new()


func _school(n: int = 0) -> School:
	var s: School = School.new()
	s.tuning = t
	s.count = n
	runner.add_child(s)
	return s


func test_frequency_follows_stride_rule() -> void:
	var f: HerringSwimmer = (load("res://src/creature/herring_swimmer.tscn") as PackedScene).instantiate() as HerringSwimmer
	runner.add_child(f)
	var metres: float = f.tuning.stride * f.tuning.body_length
	expect_near(f.frequency_for_speed(2.0), 2.0 / metres, 0.0001)
	expect_near(f.frequency_for_speed(4.0), 2.0 * f.frequency_for_speed(2.0), 0.0001)
	expect_near(f.frequency_for_speed(1.0, 0.5), 2.0, 0.0001, "stride override")
	f.set_speed_mps(1.5)
	expect_near(f.modifier.frequency_override, 1.5 / metres, 0.0001)
	f.set_speed(0.5)
	expect(f.modifier.frequency_override > 0.0, "set_speed leaves the override alone")
	f.free()


func test_turn_sign_left_and_right() -> void:
	var fwd: Vector3 = Vector3(0, 0, 1)
	var left: Dictionary = School.fish_motion(swim, t, fwd, 0.0, fwd * 2.0, Vector3(1, 0, 1).normalized() * 2.0, DT)
	var right: Dictionary = School.fish_motion(swim, t, fwd, 0.0, fwd * 2.0, Vector3(-1, 0, 1).normalized() * 2.0, DT)
	expect((left["turn"] as float) > 0.0, "left turn positive")
	expect((right["turn"] as float) < 0.0, "right turn negative")
	expect((left["bank"] as float) > 0.0 and (right["bank"] as float) < 0.0, "bank signs follow the turn")
	var straight: Dictionary = School.fish_motion(swim, t, fwd, 0.0, fwd * 2.0, fwd * 2.0, DT)
	expect_near(straight["turn"] as float, 0.0)


func test_turn_rate_and_bank_are_capped() -> void:
	var fwd: Vector3 = Vector3(0, 0, 1)
	var r: Dictionary = School.fish_motion(swim, t, fwd, 0.0, fwd * 3.0, Vector3(1, 0, 0) * 3.0, DT)
	var moved: float = fwd.angle_to(r["heading"] as Vector3)
	expect_near(moved, deg_to_rad(swim.max_turn_rate_deg) * DT, 0.0001, "heading turn capped")
	expect_near(absf(r["bank"] as float), deg_to_rad(t.bank_limit_deg), 0.0001, "bank capped at the limit")
	expect(absf(r["turn"] as float) <= 1.0, "turn within range")
	# A tiny turn is not capped.
	var small: Dictionary = School.fish_motion(swim, t, fwd, 0.0, fwd, Vector3(0.01, 0, 1).normalized(), DT)
	expect_near(fwd.angle_to(small["heading"] as Vector3), 0.01, 0.0005)


func test_count_respawns_right_number() -> void:
	var s: School = _school(5)
	expect_eq(s.fish.size(), 5)
	expect_eq(s.get_child_count(), 5)
	s.count = 9
	expect_eq(s.fish.size(), 9)
	expect_eq(s.get_child_count(), 9)
	s.count = 0
	expect_eq(s.fish.size(), t.count)
	s.free()


func test_same_seed_same_spawn() -> void:
	var a: School = _school(6)
	var b: School = _school(6)
	for i: int in range(6):
		expect(a.fish[i].position.is_equal_approx(b.fish[i].position), "fish %d same spot" % i)
	var other: SchoolTuning = t.duplicate() as SchoolTuning
	other.seed_value = t.seed_value + 1
	b.tuning = other
	expect(not a.fish[0].position.is_equal_approx(b.fish[0].position), "other seed differs")
	a.free()
	b.free()


func test_stepping_drives_fish() -> void:
	var s: School = _school()
	expect_eq(s.fish.size(), 12)
	var start: Vector3 = s.fish[0].position
	for i: int in range(60):
		s.step_once()
	s._present(0.5)
	expect(s.fish[0].position.distance_to(start) > 0.5, "fish moved")
	expect(s.fish[0].modifier.frequency_override > 0.0, "frequency from speed")
	expect_near(s.fish[0].basis.z.length(), 1.0, 0.001, "basis stays orthonormal")
	s.free()


func test_default_school_step_is_cheap() -> void:
	var s: School = _school()
	var t0: int = Time.get_ticks_usec()
	for i: int in range(30):
		s.step_once()
		s._present(0.5)
	var ms: float = float(Time.get_ticks_usec() - t0) / 1000.0 / 30.0
	expect(ms < 5.0, "12 fish step %f ms (< 5)" % ms)
	s.free()
