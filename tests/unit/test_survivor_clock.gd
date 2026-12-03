extends TestCase
## SurvivorClock: countdown text and bars follow a breathing estimate through both phases.


func test_conscious_phase() -> void:
	var c: SurvivorClock = SurvivorClock.new()
	c.update(100.0, 60.0)
	expect_eq(c.phase(), SurvivorClock.Phase.PASSOUT)
	expect_eq(c.text(), "1:40")
	expect_eq(c.conscious_fraction(), 1.0)
	expect_eq(c.unconscious_fraction(), 1.0)
	c.update(25.0, 60.0)
	expect_eq(c.text(), "0:25")
	expect_eq(c.conscious_fraction(), 0.25)
	expect_eq(c.unconscious_fraction(), 1.0)


func test_unconscious_phase_resets_countdown() -> void:
	var c: SurvivorClock = SurvivorClock.new()
	c.update(100.0, 60.0)
	c.update(0.0, 60.0)
	expect_eq(c.phase(), SurvivorClock.Phase.DEATH)
	expect_eq(c.text(), "1:00")
	expect_eq(c.conscious_fraction(), 0.0)
	expect_eq(c.unconscious_fraction(), 1.0)
	c.update(0.0, 15.0)
	expect_eq(c.text(), "0:15")
	expect_eq(c.unconscious_fraction(), 0.25)


func test_infinite_estimate_has_no_clock() -> void:
	var c: SurvivorClock = SurvivorClock.new()
	c.update(INF, INF)
	expect(not c.has_clock())
	expect_eq(c.text(), "")
	expect_eq(c.conscious_fraction(), 0.0)
	expect_eq(c.unconscious_fraction(), 0.0)


func test_hours_format() -> void:
	var c: SurvivorClock = SurvivorClock.new()
	c.update(3725.0, 60.0)
	expect_eq(c.text(), "1:02:05")


func test_bar_colours_come_from_palette() -> void:
	var c: SurvivorClock = SurvivorClock.new()
	expect_eq(c.conscious_color(), Palette.main().color(&"light_ok"))
	expect_eq(c.unconscious_color(), Palette.main().color(&"light_alarm"))
