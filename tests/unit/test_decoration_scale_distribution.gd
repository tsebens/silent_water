extends TestCase
## DecorationDef.scale_power: skewed size draws stay in range and deterministic; unset keeps the uniform lerp.


func _def(power: float) -> DecorationDef:
	var d: DecorationDef = DecorationDef.new()
	d.scale_range = Vector2(0.5, 2.5)
	d.scale_power = power
	return d


func _draws(d: DecorationDef, seed_value: int) -> PackedFloat64Array:
	var out: PackedFloat64Array = PackedFloat64Array()
	for i: int in range(1001):
		out.append(d.scale_for(PlacementSampler.unit(seed_value, 7, i, i * 3)))
	return out


func test_skewed_draws_in_range_with_low_median() -> void:
	var d: DecorationDef = _def(3.0)
	var v: PackedFloat64Array = _draws(d, 42)
	var sorted: Array = Array(v)
	sorted.sort()
	for x: float in v:
		expect(x >= 0.5 and x <= 2.5, "draw %f outside scale_range" % x)
	var median: float = sorted[sorted.size() / 2]
	expect(median < 1.0, "median %f should be well under midpoint 1.5" % median)


func test_same_seed_same_scales() -> void:
	expect_eq(_draws(_def(2.5), 9), _draws(_def(2.5), 9))


func test_unset_matches_old_formula() -> void:
	var d: DecorationDef = _def(0.0)
	for i: int in range(200):
		var u: float = PlacementSampler.unit(5, 3, i, i + 1)
		expect_eq(d.scale_for(u), lerpf(0.5, 2.5, u))
