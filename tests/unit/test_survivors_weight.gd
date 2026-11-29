extends TestCase
## Survivor mass in the physics model and its feed from SurvivorsAboard.

const PER_SURVIVOR_T: float = 0.08


func test_zero_survivors_changes_nothing() -> void:
	var m: SubPhysicsModel = SubPhysicsModel.new()
	expect_eq(m.survivors_t, 0.0)
	expect_eq(m.total_mass_t(), m.dry_mass_t + m.payload_t + m.tank_water_t + m.bilge_water_t)
	expect_eq(m.max_surfaceable_bilge_t(), m.displacement_t - m.dry_mass_t - m.payload_t)


func test_survivors_raise_mass_and_cut_reserve() -> void:
	var m: SubPhysicsModel = SubPhysicsModel.new()
	var mass0: float = m.total_mass_t()
	var reserve0: float = m.max_surfaceable_bilge_t()
	m.survivors_t = 3.0 * PER_SURVIVOR_T
	expect(is_equal_approx(m.total_mass_t() - mass0, 3.0 * PER_SURVIVOR_T), "mass rise")
	expect(is_equal_approx(reserve0 - m.max_surfaceable_bilge_t(), 3.0 * PER_SURVIVOR_T), "reserve fall")


func test_survivors_leave_payload_alone() -> void:
	var m: SubPhysicsModel = SubPhysicsModel.new()
	m.survivors_t = 0.4
	expect_eq(m.payload_t, 0.36)


func test_controller_feeds_model_from_roster() -> void:
	var sv: SurvivorsAboard = SurvivorsAboard.new()
	runner.add_child(sv)
	var c: SubController = SubController.new()
	runner.add_child(c)
	sv.add(4)
	c._sync_survivor_mass()
	expect(is_equal_approx(c.model.survivors_t, 4.0 * PER_SURVIVOR_T), "fed %f" % c.model.survivors_t)
	sv.remove(4)
	c._sync_survivor_mass()
	expect_eq(c.model.survivors_t, 0.0)
	c.free()
	sv.free()
