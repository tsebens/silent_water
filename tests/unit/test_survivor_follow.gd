extends TestCase
## Survivor in the world: follow and wait toggle, the follow step, aboard count,
## and replication.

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


func test_interact_toggles_wait_follow_wait() -> void:
	expect_eq(s.mode, Survivor.Mode.WAIT)
	s.toggle(7)
	expect_eq(s.mode, Survivor.Mode.FOLLOW)
	expect_eq(s.leader_id, 7)
	s.toggle(7)
	expect_eq(s.mode, Survivor.Mode.WAIT)
	expect_eq(s.leader_id, InteractableState.NO_HOLDER)


func test_follower_closes_and_holds_at_stop_distance() -> void:
	var t: SurvivorTuning = s.tuning
	var f: SurvivorFollow = SurvivorFollow.new(t)
	var pos: Vector3 = Vector3.ZERO
	var leader: Vector3 = Vector3(8.0, 0.0, 0.0)
	var before: float = leader.distance_to(pos)
	pos = f.step(pos, leader, 0.5)
	expect(leader.distance_to(pos) < before)
	# The leader moves on; the follower keeps closing.
	leader = Vector3(9.0, 0.0, 2.0)
	for i: int in 200:
		pos = f.step(pos, leader, 0.1)
	expect_near(leader.distance_to(pos), t.stop_distance, 0.001)
	expect_eq(f.step(pos, leader, 0.1), pos)


func test_no_follow_beyond_lead_limit() -> void:
	var t: SurvivorTuning = s.tuning
	var f: SurvivorFollow = SurvivorFollow.new(t)
	var leader: Vector3 = Vector3(t.lead_limit + 5.0, 0.0, 0.0)
	expect(f.beyond_lead(Vector3.ZERO, leader))
	expect_eq(f.step(Vector3.ZERO, leader, 1.0), Vector3.ZERO)
	s.toggle(1)
	s.leader_position_override = leader
	s.tick(0.1)
	expect_eq(s.mode, Survivor.Mode.WAIT)


func test_tick_moves_survivor() -> void:
	s.toggle(1)
	s.leader_position_override = Vector3(6.0, 0.0, 0.0)
	s.tick(0.5)
	expect(s.global_position.x > 0.0)


func test_aboard_counts_once_and_leaves() -> void:
	s.set_aboard(true)
	s.set_aboard(true)
	expect_eq(sv.count, 1)
	s.set_aboard(false)
	expect_eq(sv.count, 0)


func test_has_breathing_node() -> void:
	expect(s.get_node_or_null(^"Breathing") is BreathingNode)


func test_snapshot_round_trip_and_late_joiner() -> void:
	s.toggle(3)
	s.position = Vector3(1.0, 0.0, 2.0)
	s.set_aboard(true)
	var snap: Dictionary = s.snapshot()
	var c: Survivor = Survivor.new()
	c.simulate_client = true
	runner.add_child(c)
	c.apply_snapshot(snap)
	expect_eq(c.mode, Survivor.Mode.FOLLOW)
	expect_eq(c.leader_id, 3)
	expect(c.aboard)
	expect_eq(c.position, Vector3(1.0, 0.0, 2.0))
	# A client ignores toggles; only the host decides.
	c.toggle(9)
	expect_eq(c.leader_id, 3)
	c.free()
