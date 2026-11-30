extends TestCase
## PlacementSampler clustering: clumps with bare ground between, mean density kept, deterministic.

const RECT: Rect2 = Rect2(-200, -200, 400, 400)
const CELL: float = 8.0


func _occupied_fraction(pts: PackedVector3Array) -> float:
	var n: int = int(RECT.size.x / CELL)
	var seen: Dictionary = {}
	for p: Vector3 in pts:
		seen[Vector2i(int(floor((p.x - RECT.position.x) / CELL)), int(floor((p.y - RECT.position.y) / CELL)))] = true
	return float(seen.size()) / float(n * n)


func test_high_clustering_leaves_bare_ground() -> void:
	var even: PackedVector3Array = PlacementSampler.points(7, 1, 3.0, 0.0, RECT)
	var clumped: PackedVector3Array = PlacementSampler.points(7, 1, 3.0, 1.0, RECT)
	expect(_occupied_fraction(clumped) < _occupied_fraction(even) * 0.6, "%f vs %f" % [_occupied_fraction(clumped), _occupied_fraction(even)])


func test_mean_count_unchanged() -> void:
	var clumped: PackedVector3Array = PlacementSampler.points(7, 1, 3.0, 1.0, RECT)
	expect(absi(clumped.size() - 4800) < 600, "clumped %d" % clumped.size())


func test_deterministic_and_zero_clustering_single_points() -> void:
	expect_eq(PlacementSampler.points(7, 1, 3.0, 1.0, RECT), PlacementSampler.points(7, 1, 3.0, 1.0, RECT))
	expect_eq(PlacementSampler.cluster_size(0.0), 1)
