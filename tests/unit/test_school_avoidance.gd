extends TestCase
## Schools flee the sub as one body: centroid and guide tested against the hull, individual fish pushed out.

const DT: float = 1.0 / 30.0
const TUNING_PATH: String = "res://src/creature/herring_school_tuning.tres"

var t: SchoolTuning
var hull: SubObstacle


func before_each() -> void:
	t = (load(TUNING_PATH) as SchoolTuning).duplicate() as SchoolTuning
	hull = SubObstacle.new()


func _xf(p: Vector3) -> Transform3D:
	return Transform3D(Basis.IDENTITY, p)


func _max_spread(s: SchoolSim.State) -> float:
	var c: Vector3 = SchoolSim.centroid(s)
	var worst: float = 0.0
	for p: Vector3 in s.positions:
		worst = maxf(worst, p.distance_to(c))
	return worst


func test_tuning_names_avoidance() -> void:
	expect(t.avoidance != null, "herring school names an avoidance tuning")


func test_centroid_distance_grows_from_approaching_sub() -> void:
	var s: SchoolSim.State = SchoolSim.make_state(t)
	var start: Vector3 = SchoolSim.centroid(s)
	# Sub begins 20 m to the side of the school and closes at 2 m/s.
	var sub: Vector3 = start + Vector3(20.0, 0.0, 0.0)
	var d0: float = start.distance_to(hull.axis_point(_xf(sub), start))
	for i: int in range(150):
		sub += Vector3(-2.0, 0.0, 0.0) * DT
		SchoolSim.step(s, t, DT, hull, _xf(sub))
	var c: Vector3 = SchoolSim.centroid(s)
	var d1: float = c.distance_to(hull.axis_point(_xf(sub), c))
	expect(s.fleeing, "school is fleeing")
	expect(d1 > d0, "centroid distance grew: %f -> %f" % [d0, d1])


func test_no_fish_ends_inside_hull_with_sub_parked_in_school() -> void:
	var s: SchoolSim.State = SchoolSim.make_state(t)
	var sub: Transform3D = _xf(SchoolSim.centroid(s))
	for i: int in range(120):
		SchoolSim.step(s, t, DT, hull, sub)
	for p: Vector3 in s.positions:
		expect(not hull.contains(sub, p, t.avoidance.body_radius - 0.01), "fish outside hull")


func test_school_stays_together_while_fleeing() -> void:
	var s: SchoolSim.State = SchoolSim.make_state(t)
	var sub: Vector3 = SchoolSim.centroid(s) + Vector3(15.0, 0.0, 0.0)
	var worst: float = 0.0
	for i: int in range(240):
		sub += Vector3(-2.0, 0.0, 0.0) * DT
		SchoolSim.step(s, t, DT, hull, _xf(sub))
		worst = maxf(worst, _max_spread(s))
	expect(s.fleeing or worst > 0.0, "stepped")
	expect(worst < 14.0, "max spread %f must stay under 14 m" % worst)


func test_no_sub_gives_identical_state() -> void:
	var a: SchoolSim.State = SchoolSim.make_state(t)
	var b: SchoolSim.State = SchoolSim.make_state(t)
	for i: int in range(60):
		SchoolSim.step(a, t, DT)
		SchoolSim.step(b, t, DT, null, _xf(Vector3.ZERO))
	expect(a.positions == b.positions, "null hull is ignored")
	expect(not a.fleeing, "no flee without a sub")
