extends TestCase
## The sub avoidance demo scene loads and runs 600 frames without errors, and the swimmers react to the sub.

const FRAMES: int = 600
const DT: float = 1.0 / 30.0


func _demo() -> SubAvoidanceDemo:
	var demo: SubAvoidanceDemo = (load("res://tests/sub_avoidance_demo.tscn") as PackedScene).instantiate() as SubAvoidanceDemo
	demo.auto_run = false
	runner.add_child(demo)
	return demo


func test_demo_runs_600_frames() -> void:
	var demo: SubAvoidanceDemo = _demo()
	expect(demo.school.creature_count() == 24, "school has 24 fish")
	expect(demo.shark.creature_count() == 1, "one shark")
	for i: int in range(FRAMES):
		demo.advance(DT)
	expect(absf(demo.elapsed - FRAMES * DT) < 0.001, "ran 20 s")
	expect(demo.frame.sub_transform.origin.x > demo.sub_position_at(0.0).x, "sub moved")
	demo.free()


func test_no_fish_inside_hull_while_sub_passes() -> void:
	var demo: SubAvoidanceDemo = _demo()
	var hull: SubObstacle = SubObstacle.new()
	var worst: int = 0
	for i: int in range(FRAMES):
		demo.advance(DT)
		for f: HerringSwimmer in demo.school.school.fish:
			if hull.contains(demo.frame.sub_transform, demo.school.school.to_global(f.position)):
				worst += 1
	expect_eq(worst, 0)
	demo.free()
