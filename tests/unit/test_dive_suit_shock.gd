extends TestCase
## Dive suit shock: air drain and a decaying stagger.

var m: DiveSuitModel


func before_each() -> void:
	m = DiveSuitModel.new(load("res://src/life_support/dive_suit_params.tres") as DiveSuitParams)
	m.set_worn(true)


func test_zero_severity_changes_nothing() -> void:
	var air: float = m.air
	var speed: float = m.speed_multiplier()
	m.apply_shock(0.0)
	expect_near(m.air, air)
	expect_near(m.speed_multiplier(), speed)
	expect(not m.is_staggered(), "no stagger")


func test_larger_severity_drains_more_and_staggers_longer() -> void:
	var a := DiveSuitModel.new(m.params)
	var b := DiveSuitModel.new(m.params)
	a.set_worn(true)
	b.set_worn(true)
	a.apply_shock(0.3)
	b.apply_shock(0.9)
	expect(b.air < a.air and a.air < m.air, "drain scales with severity")
	expect(b.stagger_left > a.stagger_left and a.stagger_left > 0.0, "stagger scales")
	expect(b.speed_multiplier() < m.speed_multiplier(), "slowed")


func test_stagger_decays_to_normal_speed() -> void:
	var normal: float = m.speed_multiplier()
	m.apply_shock(1.0)
	var slowed: float = m.speed_multiplier()
	expect(slowed < normal, "slowed")
	m.step(m.stagger_left * 0.5)
	var mid: float = m.speed_multiplier()
	expect(mid > slowed and mid < normal, "recovering")
	m.step(1000.0)
	expect_near(m.speed_multiplier(), normal)
	expect(not m.is_staggered(), "stagger over")


func test_air_never_below_zero() -> void:
	m.air = 1.0
	m.apply_shock(1.0)
	expect_near(m.air, 0.0)
	m.apply_shock(1.0)
	expect(m.air >= 0.0, "still not negative")


func test_unworn_suit_is_unaffected() -> void:
	m.set_worn(false)
	var air: float = m.air
	m.apply_shock(1.0)
	expect_near(m.air, air)
	expect_near(m.speed_multiplier(), 1.0)
	expect(not m.is_staggered(), "no stagger")
