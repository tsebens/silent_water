extends TestCase
## SurvivorClockMarker: which survivors get a clock, non-overlap, and following the phase.

var sv: SurvivorsAboard
var marker: SurvivorClockMarker
var nodes: Array[Survivor] = []


func before_each() -> void:
	sv = SurvivorsAboard.new()
	runner.add_child(sv)
	marker = SurvivorClockMarker.new()
	runner.add_child(marker)
	nodes.clear()


func after_each() -> void:
	for s: Survivor in nodes:
		s.free()
	marker.free()
	sv.free()


func _survivor(at: Vector3, passout: float, death: float) -> Survivor:
	var s: Survivor = Survivor.new()
	runner.add_child(s)
	s.position = at
	var b: BreathingNode = s.get_node(^"Breathing") as BreathingNode
	b.seconds_to_passout = passout
	b.seconds_to_death = death
	nodes.append(s)
	return s


func _update() -> void:
	var list: Array[Node] = []
	for s: Survivor in nodes:
		list.append(s)
	marker.update(list, func(p: Vector3) -> Vector3: return p)


func test_finite_gets_a_clock_others_none() -> void:
	var finite: Survivor = _survivor(Vector3(0, 0, 0), 60.0, 30.0)
	var infinite: Survivor = _survivor(Vector3(1, 0, 0), INF, INF)
	var dead: Survivor = _survivor(Vector3(2, 0, 0), 0.0, 0.0)
	dead.condition.state = SurvivorState.State.DEAD
	var aboard: Survivor = _survivor(Vector3(3, 0, 0), 60.0, 30.0)
	aboard.aboard = true
	_update()
	expect_eq(marker.clock_count(), 1)
	expect(marker.clock_for(finite) != null, "finite estimate has a clock")
	expect(marker.clock_for(infinite) == null, "infinite estimate has none")
	expect(marker.clock_for(dead) == null, "dead survivor has none")
	expect(marker.clock_for(aboard) == null, "survivor aboard has none")
	# The clock sits beside the marker, not on it.
	expect(marker.clock_center(finite).x > 0.0, "beside the marker")


func test_close_survivors_do_not_overlap() -> void:
	var a: Survivor = _survivor(Vector3(0, 0, 0), 60.0, 30.0)
	var b: Survivor = _survivor(Vector3(0.001, 0, 0), 50.0, 30.0)
	var c: Survivor = _survivor(Vector3(0, 0, 0), 40.0, 30.0)
	_update()
	expect_eq(marker.clock_count(), 3)
	var all: Array[Survivor] = [a, b, c]
	for i: int in all.size():
		for j: int in range(i + 1, all.size()):
			var pi: Vector3 = marker.clock_center(all[i])
			var pj: Vector3 = marker.clock_center(all[j])
			expect(not SurvivorClockLayout.overlaps(Vector2(pi.x, pi.z), SurvivorClockMarker.PANEL_SIZE, Vector2(pj.x, pj.z), SurvivorClockMarker.PANEL_SIZE), "clocks %d and %d overlap" % [i, j])


func test_clock_follows_the_nodes_phase() -> void:
	var s: Survivor = _survivor(Vector3.ZERO, 10.0, 20.0)
	_update()
	var clock: SurvivorClock = marker.clock_for(s)
	expect_eq(clock.phase(), SurvivorClock.Phase.PASSOUT)
	expect_eq(clock.text(), "0:10")
	var b: BreathingNode = s.get_node(^"Breathing") as BreathingNode
	b.seconds_to_passout = 0.0
	b.seconds_to_death = 15.0
	_update()
	clock = marker.clock_for(s)
	expect_eq(clock.phase(), SurvivorClock.Phase.DEATH)
	expect_eq(clock.text(), "0:15")
	# Good air again: the clock goes away.
	b.seconds_to_passout = INF
	b.seconds_to_death = INF
	_update()
	expect_eq(marker.clock_count(), 0)
