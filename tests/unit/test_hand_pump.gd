extends TestCase
## HandPump: stroke cycle, water removed, springing back, no noise.

const STEP: float = 1.0 / 60.0


class StubLeaks:
	extends Node
	var bailed: float = 0.0

	func manual_bail(t: float) -> void:
		bailed += t


func _make() -> Array:
	var l: StubLeaks = StubLeaks.new()
	runner.add_child(l)
	var p: HandPump = HandPump.new()
	p.leaks = l
	runner.add_child(p)
	return [p, l]


func _free(a: Array) -> void:
	for n: Node in a:
		n.queue_free()


## One steady cycle: hold the down stroke, release, spring back, refill.
func _cycle(p: HandPump) -> void:
	var t: float = 0.0
	while t < HandPump.DOWN_SEC:
		p.step(STEP, true)
		t += STEP
	t = 0.0
	while t < HandPump.SPRING_SEC + HandPump.REFILL_SEC + 0.05:
		p.step(STEP, false)
		t += STEP


func test_one_cycle_removes_expected_water() -> void:
	var a: Array = _make()
	_cycle(a[0])
	expect_near((a[1] as StubLeaks).bailed, HandPump.TONNES_PER_STROKE, 0.002)
	_free(a)


func test_idle_removes_nothing() -> void:
	var a: Array = _make()
	for i: int in range(120):
		(a[0] as HandPump).step(STEP, false)
	expect_eq((a[1] as StubLeaks).bailed, 0.0)
	_free(a)


func test_refill_beat_removes_nothing() -> void:
	var a: Array = _make()
	var p: HandPump = a[0]
	var l: StubLeaks = a[1]
	var t: float = 0.0
	while t < HandPump.DOWN_SEC + 0.1:
		p.step(STEP, true)
		t += STEP
	t = 0.0
	while p.phase != HandPump.Phase.REFILL and t < 2.0:
		p.step(STEP, false)
		t += STEP
	expect(p.phase == HandPump.Phase.REFILL, "reached refill")
	var before: float = l.bailed
	# Holding during the refill beat does nothing.
	for i: int in range(20):
		p.step(STEP, true)
	expect_eq(l.bailed, before)
	expect_eq(p.get_value(), 0.0)
	_free(a)


func test_lever_springs_back_on_release() -> void:
	var a: Array = _make()
	var p: HandPump = a[0]
	for i: int in range(20):
		p.step(STEP, true)
	expect(p.get_value() > 0.2, "pushed down")
	for i: int in range(int(HandPump.SPRING_SEC / STEP) + 3):
		p.step(STEP, false)
	expect_eq(p.get_value(), 0.0)
	_free(a)


func test_ten_seconds_steady_averages_035() -> void:
	var a: Array = _make()
	var p: HandPump = a[0]
	for i: int in range(6):
		_cycle(p)
	# Six cycles of exactly CYCLE_SEC (the 0.05 s slack per cycle is idle time).
	var rate: float = (a[1] as StubLeaks).bailed / (6.0 * (HandPump.CYCLE_SEC + 0.05))
	expect(absf(rate - 0.035) <= 0.0035, "rate %f" % rate)
	var ideal: float = HandPump.TONNES_PER_STROKE / HandPump.CYCLE_SEC
	expect_near(ideal, 0.035, 0.0035)
	_free(a)


func test_no_noise() -> void:
	var a: Array = _make()
	var p: HandPump = a[0]
	for i: int in range(30):
		p.step(STEP, true)
	expect_eq(p.noise_intensity(), 0.0)
	_free(a)


func test_leak_system_noise_unaffected_by_manual_bail() -> void:
	var game: Game = (load("res://src/game/game.tscn") as PackedScene).instantiate() as Game
	runner.add_child(game)
	game.start_session()
	var leaks: LeakSystem = game.get_node("LeakSystem") as LeakSystem
	var ctl: SubController = game.get_node("SubController") as SubController
	ctl.model.bilge_water_t = 2.0
	var before: float = leaks.noise_intensity()
	leaks.manual_bail(0.5)
	expect(ctl.model.bilge_water_t < 2.0, "bailed")
	expect_eq(leaks.noise_intensity(), before)
	game.end_session()
	game.free()


func _hold(p: HandPump, seconds: float) -> void:
	var t: float = 0.0
	while t < seconds:
		p.step(STEP, true)
		t += STEP


func test_hint_reads_hold_e() -> void:
	var a: Array = _make()
	expect_eq((a[0] as HandPump).interaction_hint(), "hold E to pump")
	_free(a)


func test_holding_three_seconds_removes_two_strokes() -> void:
	var a: Array = _make()
	var p: HandPump = a[0]
	var cycles: int = 0
	var was_idle: bool = true
	for i: int in range(int(3.0 / STEP)):
		p.step(STEP, true)
		if was_idle and p.phase == HandPump.Phase.DOWN:
			cycles += 1
		was_idle = p.phase == HandPump.Phase.IDLE
	expect_near((a[1] as StubLeaks).bailed, 2.0 * HandPump.TONNES_PER_STROKE, 0.003)
	expect(cycles >= 2, "two cycles started (%d)" % cycles)
	_free(a)


func test_release_mid_stroke_stops_water_and_rests() -> void:
	var a: Array = _make()
	var p: HandPump = a[0]
	var l: StubLeaks = a[1]
	_hold(p, 0.3)
	for i: int in range(int(HandPump.SPRING_SEC / STEP) + 3):
		p.step(STEP, false)
	var after: float = l.bailed
	expect(after > 0.0 and after < HandPump.TONNES_PER_STROKE, "partial stroke")
	expect_eq(p.get_value(), 0.0)
	for i: int in range(120):
		p.step(STEP, false)
	expect_eq(l.bailed, after)
	_free(a)


func test_tap_removes_at_most_one_stroke() -> void:
	var a: Array = _make()
	var p: HandPump = a[0]
	_hold(p, 0.1)
	for i: int in range(240):
		p.step(STEP, false)
	expect((a[1] as StubLeaks).bailed <= HandPump.TONNES_PER_STROKE + 0.0001, "at most one stroke")
	_free(a)


func test_second_peer_cannot_take_held_lever() -> void:
	var a: Array = _make()
	var p: HandPump = a[0]
	expect(p.state.try_grab(2), "first peer grabs")
	expect(not p.state.try_grab(3), "second peer refused")
	p.state.release(2)
	expect(p.state.try_grab(3), "free again after release")
	_free(a)


func test_works_without_power() -> void:
	# The pump has no power input: it needs no breaker or battery, so the cycle runs unconditionally.
	var a: Array = _make()
	_hold(a[0], 0.6)
	expect_near((a[1] as StubLeaks).bailed, HandPump.TONNES_PER_STROKE, 0.003)
	_free(a)
