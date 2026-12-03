extends TestCase
## SurvivorClockLayout: clocks never overlap; an isolated one stays put.


func _assert_no_overlap(pos: Array[Vector2], sizes: Array[Vector2]) -> void:
	for i: int in pos.size():
		for j: int in range(i + 1, pos.size()):
			expect(not SurvivorClockLayout.overlaps(pos[i], sizes[i], pos[j], sizes[j]), "clocks %d and %d overlap" % [i, j])


func test_isolated_does_not_move() -> void:
	var out: Array[Vector2] = SurvivorClockLayout.layout([Vector2(1, 1), Vector2(5, 1), Vector2(1, 3)], [Vector2(1, 0.5), Vector2(1, 0.5), Vector2(1, 0.5)])
	expect_eq(out[0], Vector2(1, 1))
	expect_eq(out[1], Vector2(5, 1))
	expect_eq(out[2], Vector2(1, 3))


func test_coincident_sit_side_by_side() -> void:
	var c: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]
	var s: Array[Vector2] = [Vector2(1, 1), Vector2(1, 1), Vector2(1, 1)]
	var out: Array[Vector2] = SurvivorClockLayout.layout(c, s)
	_assert_no_overlap(out, s)
	expect_eq(out[0], Vector2.ZERO)
	expect_eq(out, SurvivorClockLayout.layout(c, s))


func test_random_never_overlap() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 2115
	for round: int in 30:
		var c: Array[Vector2] = []
		var s: Array[Vector2] = []
		for k: int in rng.randi_range(2, 12):
			c.append(Vector2(rng.randf_range(0.0, 3.0), rng.randf_range(0.0, 1.0)))
			s.append(Vector2(rng.randf_range(0.3, 1.0), rng.randf_range(0.2, 0.6)))
		var out: Array[Vector2] = SurvivorClockLayout.layout(c, s)
		_assert_no_overlap(out, s)
		for k: int in c.size():
			expect_eq(out[k].y, c[k].y)
