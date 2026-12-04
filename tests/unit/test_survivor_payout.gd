extends TestCase
## SurvivorPayout: live survivors pay in full, bodies a quarter, nothing pays nothing.


func test_live_and_bodies() -> void:
	var t: SurvivorPayoutTuning = SurvivorPayoutTuning.new()
	t.full_amount = 200.0
	expect_eq(SurvivorPayout.total(3, 2, t), 3 * 200.0 + 2 * 200.0 * 0.25)


func test_none_pays_zero() -> void:
	expect_eq(SurvivorPayout.total(0, 0), 0.0)


func test_fraction_is_tunable() -> void:
	var t: SurvivorPayoutTuning = SurvivorPayoutTuning.new()
	t.body_fraction = 0.5
	expect_eq(SurvivorPayout.total(0, 2, t), 2 * t.full_amount * 0.5)


func test_default_fraction_is_a_quarter() -> void:
	expect_eq(SurvivorPayoutTuning.new().body_fraction, 0.25)
