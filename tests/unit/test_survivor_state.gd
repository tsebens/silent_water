extends TestCase
## SurvivorState and the Survivor that uses it: conscious, unconscious, dead, recovery
## with hysteresis, and replication.

var sv: SurvivorsAboard
var s: Survivor


func before_each() -> void:
	sv = SurvivorsAboard.new()
	runner.add_child(sv)
	s = Survivor.new()
	runner.add_child(s)


func after_each() -> void:
	s.free()
	sv.free()


func test_conscious_unconscious_dead_by_estimates() -> void:
	var c: SurvivorState = SurvivorState.new()
	expect(c.is_conscious())
	expect(not c.update(30.0, 100.0, 1.0))
	expect(c.update(0.0, 60.0, 1.0))
	expect_eq(c.state, SurvivorState.State.UNCONSCIOUS)
	expect(c.update(0.0, 0.0, 1.0))
	expect_eq(c.state, SurvivorState.State.DEAD)


func test_recovery_needs_a_hold_of_good_air() -> void:
	var c: SurvivorState = SurvivorState.new(5.0)
	c.update(0.0, 60.0, 1.0)
	c.update(INF, INF, 3.0)
	expect_eq(c.state, SurvivorState.State.UNCONSCIOUS)
	# Bad air restarts the wait.
	c.update(10.0, 60.0, 1.0)
	c.update(INF, INF, 3.0)
	expect_eq(c.state, SurvivorState.State.UNCONSCIOUS)
	c.update(INF, INF, 3.0)
	expect(c.is_conscious())


func test_dead_is_final_not_alive_cannot_follow_and_a_body() -> void:
	var c: SurvivorState = SurvivorState.new()
	c.update(0.0, 0.0, 1.0)
	c.update(INF, INF, 100.0)
	expect(not c.is_alive())
	expect(not c.can_follow())
	expect(c.is_body())


func test_survivor_follows_breathing_node() -> void:
	var b: BreathingNode = s.get_node(^"Breathing") as BreathingNode
	b.set_physics_process(false)
	s.toggle(7)
	expect_eq(s.mode, Survivor.Mode.FOLLOW)
	b.seconds_to_passout = 0.0
	b.seconds_to_death = 20.0
	s.update_condition(0.1)
	expect(not s.can_follow())
	expect_eq(s.mode, Survivor.Mode.WAIT)
	s.toggle(7)
	expect_eq(s.mode, Survivor.Mode.WAIT)
	b.seconds_to_death = 0.0
	s.update_condition(0.1)
	expect(s.is_body())
	expect(not s.is_alive())


func test_death_aboard_leaves_a_body_with_mass() -> void:
	var b: BreathingNode = s.get_node(^"Breathing") as BreathingNode
	b.set_physics_process(false)
	sv.mass_per_survivor_kg = 80.0
	s.set_aboard(true)
	expect_eq(sv.count, 1)
	var mass: float = sv.total_mass_kg()
	b.seconds_to_passout = 0.0
	b.seconds_to_death = 0.0
	s.update_condition(0.1)
	expect_eq(sv.count, 0)
	expect_eq(sv.bodies, 1)
	expect_near(sv.total_mass_kg(), mass)
	s.set_aboard(false)
	expect_eq(sv.bodies, 0)


func test_state_replicates_and_late_joiner_gets_it() -> void:
	var b: BreathingNode = s.get_node(^"Breathing") as BreathingNode
	b.set_physics_process(false)
	b.seconds_to_passout = 0.0
	b.seconds_to_death = 5.0
	s.update_condition(0.1)
	var c: Survivor = Survivor.new()
	c.simulate_client = true
	runner.add_child(c)
	c.apply_snapshot(s.snapshot())
	expect_eq(c.condition.state, SurvivorState.State.UNCONSCIOUS)
	b.seconds_to_death = 0.0
	s.update_condition(0.1)
	c.apply_snapshot(s.snapshot())
	expect(c.is_body())
	c.free()
