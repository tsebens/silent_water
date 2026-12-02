extends TestCase
## The autotest host's report timing (#86): the snapshot waits for fresh voice
## reports from every peer so a dropped packet or a stall can't be read as
## silence, but never waits past the grace.

const AT: float = Autotest.REPORT_AT
const FRESH: float = Autotest.VOICE_FRESH
const GRACE: float = Autotest.REPORT_GRACE


func after_each() -> void:
	Acoustics.reset()


func test_fresh_threshold_is_under_voice_timeout() -> void:
	expect(FRESH < Acoustics.VOICE_TIMEOUT, "waiting for fresh reports only helps below the timeout")
	expect_eq(Acoustics.VOICE_TIMEOUT, 0.5, "the game's voice timeout is not the autotest's to change")


func test_not_due_before_report_time() -> void:
	var fresh: Array[float] = [0.0, 0.0]
	expect(not Autotest.report_due(AT - 0.01, fresh))
	expect(not Autotest.report_due(0.0, []))


func test_due_at_report_time_when_every_voice_is_fresh() -> void:
	var fresh: Array[float] = [0.0, FRESH * 0.5]
	expect(Autotest.report_due(AT, fresh))


func test_due_at_report_time_with_no_peers() -> void:
	expect(Autotest.report_due(AT, []))


func test_held_while_any_voice_is_stale() -> void:
	var one_stale: Array[float] = [0.0, FRESH]
	expect(not Autotest.report_due(AT, one_stale), "a report exactly at the threshold is stale")
	var timed_out: Array[float] = [0.0, Acoustics.VOICE_TIMEOUT + 0.1]
	expect(not Autotest.report_due(AT + GRACE * 0.5, timed_out))
	var never: Array[float] = [INF]
	expect(not Autotest.report_due(AT, never))


func test_due_once_grace_runs_out_even_if_stale() -> void:
	var never: Array[float] = [INF, 0.0]
	expect(not Autotest.report_due(AT + GRACE - 0.01, never))
	expect(Autotest.report_due(AT + GRACE, never))
	expect(Autotest.report_due(AT + GRACE + 5.0, never))


func test_report_waits_for_late_joiner_clock() -> void:
	var fresh: Array[float] = [0.0]
	expect(not Autotest.report_due(AT + 3.0, fresh, 4.0), "a client that joined at 4 s is only 3 s into its scenario")
	expect(Autotest.report_due(AT + 4.0, fresh, 4.0))
	expect(Autotest.report_due(AT + 4.0 + GRACE, [INF], 4.0))


func test_acoustics_voice_age() -> void:
	var me: int = Acoustics.multiplayer.get_unique_id()
	expect_eq(Acoustics.voice_age(me), INF, "never reported")
	Acoustics.report_voice(NoiseLevel.from_db(75.0))
	expect_near(Acoustics.voice_age(me), 0.0, 1e-6, "just reported")
	expect_near(NoiseLevel.to_db(Acoustics.voice_intensity(me)), 75.0, 0.01)
	expect_eq(Acoustics.voice_age(me + 1), INF, "another peer never reported")
	Acoustics.reset()
	expect_eq(Acoustics.voice_age(me), INF, "reset forgets the report")


func test_tour_covers_every_placed_station_and_stands_clear_of_it() -> void:
	expect_eq(Autotest.TOUR.size(), 6, "pilot, sonar, map table, electrical, engineering, life support")
	for id: StringName in Autotest.TOUR:
		expect(SubLayout.has(id), "%s is in the program" % id)
		var p: Vector3 = Autotest.stand_point(id)
		expect(SubLayout.inside_hull(p.x, p.y + 1.0, p.z), "%s stand point %s is inside the hull" % [id, p])
		expect(p.distance_to(SubLayout.position(id)) <= Autotest.TOUR_REACH, "%s stand point is within reach" % id)
	expect(Autotest.TOUR_START + Autotest.TOUR_STEP * float(Autotest.TOUR.size()) < Autotest.REPORT_AT, "the tour ends before the report")


func test_settle_holds_while_changing_and_releases_when_stable() -> void:
	expect(not Autotest.settle_due(0.5, 0.0), "values still moving")
	expect(not Autotest.settle_due(1.0, Autotest.SETTLE_WINDOW - 0.01), "stable for less than the window")
	expect(Autotest.settle_due(1.0, Autotest.SETTLE_WINDOW), "stable for the window")


func test_settle_releases_at_the_bound_even_if_never_stable() -> void:
	expect(not Autotest.settle_due(Autotest.SETTLE_MAX - 0.01, 0.0))
	expect(Autotest.settle_due(Autotest.SETTLE_MAX, 0.0), "a real divergence must still be reported")
	expect(Autotest.SETTLE_WINDOW < Autotest.SETTLE_MAX)


func test_values_changed_uses_tolerances() -> void:
	var a: Dictionary = {"depth": 10.0, "player_1": Vector3.ZERO, "apex_state": 1}
	var same: Dictionary = {"depth": 10.01, "player_1": Vector3(0.01, 0, 0), "apex_state": 1}
	expect(not Autotest.values_changed(a, same), "within the settle tolerance")
	expect(Autotest.values_changed(a, {"depth": 10.5, "player_1": Vector3.ZERO, "apex_state": 1}), "depth moved")
	expect(Autotest.values_changed(a, {"depth": 10.0, "player_1": Vector3(1, 0, 0), "apex_state": 1}), "player moved")
	expect(Autotest.values_changed(a, {"depth": 10.0, "player_1": Vector3.ZERO, "apex_state": 2}), "state changed")
	expect(Autotest.values_changed(a, {"depth": 10.0}), "a key vanished")


func test_settle_sequence() -> void:
	# Simulates frames: the value moves for a while, then holds still.
	var ref: Dictionary = {"sub_db": 80.0}
	var held: float = 0.0
	var stable: float = 0.0
	var dt: float = 0.1
	var released_at: float = -1.0
	for i: int in 40:
		var now: Dictionary = {"sub_db": 80.0 + (float(i) if i < 5 else 5.0)}
		held += dt
		if Autotest.values_changed(ref, now):
			ref = now
			stable = 0.0
		else:
			stable += dt
		if Autotest.settle_due(held, stable):
			released_at = held
			break
	expect(released_at > 0.5, "held while sub_db was still moving")
	expect(released_at < Autotest.SETTLE_MAX, "released once stable, before the bound")


func test_collapse_waits_for_the_late_joiner() -> void:
	expect(not Autotest.collapse_due(Autotest.COLLAPSE_AT, 1, 0.0), "only one of two clients is in")
	expect(not Autotest.collapse_due(11.0, 2, 10.5), "joined half a second ago")
	expect(Autotest.collapse_due(11.6, 2, 10.5), "both in, a moment ago")
	expect(not Autotest.collapse_due(Autotest.COLLAPSE_AT - 0.1, 2, 0.0), "not before its time")
	expect(Autotest.collapse_due(Autotest.COLLAPSE_AT, 2, 0.0), "the normal case keeps the fixed time")


func test_rescue_waits_for_every_peer_to_see_the_collapse() -> void:
	var peers: PackedInt32Array = PackedInt32Array([2, 3])
	var c: float = 8.0
	var after: float = c + Autotest.RESCUE_AT - Autotest.COLLAPSE_AT
	expect(not Autotest.rescue_due(after, c, peers, {2: true}), "one peer has not seen it")
	expect(Autotest.rescue_due(after, c, peers, {2: true, 3: true}), "all have")
	expect(not Autotest.rescue_due(c + 0.1, c, peers, {2: true, 3: true}), "it stays down a moment first")


func test_rescue_is_bounded() -> void:
	var c: float = 8.0
	expect(Autotest.rescue_due(c + Autotest.RESCUE_MAX_HOLD, c, PackedInt32Array([2]), {}), "a peer that never sees it can't hold the host forever")
	expect(Autotest.COLLAPSE_AFTER_JOIN + Autotest.RESCUE_MAX_HOLD < Autotest.REPORT_AT, "the rescue lands before the earliest report")


func test_missing_state_names_what_has_not_arrived() -> void:
	var ok: Dictionary = {"flood": 0.5, "rudder": -1.0, "throttle": 1.0}
	expect(Autotest.missing_state(ok, 2).is_empty())
	expect(Autotest.missing_state(ok, -1).is_empty(), "a client does not count peers")
	expect_eq(Array(Autotest.missing_state(ok, 1)), ["peers"])
	expect_eq(Array(Autotest.missing_state({"flood": 0.0, "rudder": -0.173, "throttle": 1.0}, 2)), ["flood", "rudder"])
	expect_eq(Array(Autotest.missing_state({}, 2)), ["flood", "rudder", "throttle"])


func test_flood_waits_for_every_client() -> void:
	expect(not Autotest.flood_due(Autotest.FLOOD_AT - 0.1, 2, 0.0))
	expect(not Autotest.flood_due(5.0, 1, 1.0), "one client still missing")
	expect(not Autotest.flood_due(5.0, 2, 4.8), "the last client only just joined")
	expect(Autotest.flood_due(5.0, 2, 4.0))
	expect(Autotest.flood_due(Autotest.FLOOD_AT, 2, 0.0))


func test_helm_hold_needs_the_seat() -> void:
	expect(not Autotest.helm_hold_due(9.0, false), "no seat, no keys")
	expect(not Autotest.helm_hold_due(Autotest.HELM_HOLD_AT, true))
	expect(Autotest.helm_hold_due(Autotest.HELM_HOLD_AT + 0.1, true))


func test_state_wait_ends_when_state_arrives_or_the_bound_passes() -> void:
	var none: PackedStringArray = PackedStringArray()
	var flood: PackedStringArray = PackedStringArray(["flood"])
	expect(Autotest.state_wait_over(0.0, none))
	expect(not Autotest.state_wait_over(Autotest.STATE_MAX_HOLD - 0.1, flood))
	expect(Autotest.state_wait_over(Autotest.STATE_MAX_HOLD, flood), "state that never arrives is reported, not waited on forever")


func test_settle_waits_for_state_but_not_forever() -> void:
	var none: PackedStringArray = PackedStringArray()
	var rudder: PackedStringArray = PackedStringArray(["rudder"])
	expect(Autotest.settle_step_due(0.5, Autotest.SETTLE_WINDOW, none))
	expect(not Autotest.settle_step_due(Autotest.SETTLE_MAX, Autotest.SETTLE_WINDOW, rudder), "stable but the state is missing")
	expect(Autotest.settle_step_due(Autotest.STATE_MAX_HOLD, 0.0, rudder), "the bound still reports")


func test_host_waits_longer_for_a_client_that_has_not_joined() -> void:
	var peers: PackedStringArray = PackedStringArray(["peers"])
	expect(not Autotest.state_wait_over(Autotest.STATE_MAX_HOLD + 1.0, peers), "a loading client is not a missing replication")
	expect(Autotest.state_wait_over(Autotest.JOIN_MAX_HOLD, peers), "but a client that never joins is still reported")
