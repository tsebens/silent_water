extends TestCase
## The electrical station's GENERATOR switch, clicked as a player does (grab, click, release): the generator
## starts after its delay, RUNNING lights, the battery charges and the motor has full power. Host and client.
## Also each of the nine breakers switched by a click, and the chain after a heat shutdown and restart.

const SCENE: String = "res://assets/models/panels/electrical_station/electrical_station.tscn"
const C := PowerSystem.Circuit
const B := PowerSystem.BreakerState


## A client's power system: it never simulates, and forwards requests to the host's.
class ClientPower:
	extends PowerSystem
	var host: PowerSystem
	var requests: Array = []

	func request_generator(run: bool) -> void:
		requests.append(run)
		host.request_generator(run)

	func request_breaker(circuit: Circuit, on: bool) -> void:
		host.request_breaker(circuit, on)

	## Receives whatever the host has now, as a snapshot would deliver it.
	func sync() -> void:
		apply_snapshot(host.snapshot())


var _nodes: Array[Node] = []


func _make(client: bool) -> Array:
	var host: PowerSystem = PowerSystem.new()
	var shown: PowerSystem = host
	if client:
		var cp: ClientPower = ClientPower.new()
		cp.simulate_client = true
		cp.host = host
		shown = cp
		runner.add_child(cp)  # first in the group, so the station reads it
	runner.add_child(host)
	host.set_physics_process(false)
	shown.set_physics_process(false)
	host.charge = 0.5
	var st: Node3D = (load(SCENE) as PackedScene).instantiate() as Node3D
	runner.add_child(st)
	_nodes = [st, host]
	if client:
		_nodes.append(shown)
	return [st, host, shown]


func _free() -> void:
	for n: Node in _nodes:
		# Leave the power group now: a queued free would leave this system first in it for the next test.
		runner.remove_child(n)
		n.queue_free()
	_nodes = []


func _click(sw: Interactable) -> void:
	sw.begin_interaction()
	sw.click_action()
	sw.end_interaction()


## Lifts the cap, then switches: the guarded toggle's two clicks.
func _throw_generator(st: Node3D) -> void:
	var tog: GuardedSwitch = st.get_node("GeneratorToggle") as GuardedSwitch
	if not tog.cap_open:
		_click(tog)
	_click(tog)


func _step(a: Array, seconds: float) -> void:
	var host: PowerSystem = a[1]
	var t: float = 0.0
	while t < seconds:
		host.step(0.1)
		t += 0.1
	if a[2] != host:
		(a[2] as ClientPower).sync()
	(a[0].get_node("GeneratorLink") as GeneratorLink)._process(0.0)
	(a[0].get_node("RunningLampDriver") as ThresholdLamp).update()


func _run_chain(client: bool) -> void:
	var a: Array = _make(client)
	var st: Node3D = a[0]
	var host: PowerSystem = a[1]
	var shown: PowerSystem = a[2]
	var tog: GuardedSwitch = st.get_node("GeneratorToggle") as GuardedSwitch
	var lamp: IndicatorLamp = st.get_node("RunningLamp") as IndicatorLamp
	_throw_generator(st)
	expect(host.generator_starting(), "the click asked the host to start (client=%s)" % client)
	expect(not host.generator_running(), "not running before the start delay")
	_step(a, host.config.generator_start_delay + 0.5)
	expect(host.generator_running(), "running after the start delay (client=%s)" % client)
	expect(shown.generator_running(), "this peer sees it running")
	expect(lamp.is_lit(), "RUNNING lit")
	expect_eq(tog.get_value(), tog.max_value, "switch stays on")
	var before: float = host.charge
	host.set_engine_output(1.0)
	_step(a, 30.0)
	expect(host.charge > before or host.charge >= 1.0, "battery charges (%f -> %f)" % [before, host.charge])
	expect_near(host.motor_power(), host.config.power_for_output(1.0), 0.0001, "motor at full power")
	expect(host.is_powered(C.MOTOR), "motor powered")
	if client:
		expect_eq((shown as ClientPower).requests, [true], "exactly one request sent")
	# Heat shutdown: the generator stops itself and the switch follows without a request.
	host.heat = host.config.heat_limit
	host.step(0.1)
	_step(a, 0.0)
	expect(host.heat_locked and not host.generator_running(), "heat shutdown")
	expect(not lamp.is_lit(), "RUNNING dark after shutdown")
	expect_eq(tog.get_value(), tog.min_value, "switch follows the generator off")
	if client:
		expect_eq((shown as ClientPower).requests.size(), 1, "following sent no request")
	# Cool down, then restart from the switch.
	host.heat = 0.0
	_step(a, 1.0)
	expect(not host.heat_locked, "cooled")
	_throw_generator(st)
	_step(a, host.config.generator_start_delay + 0.5)
	expect(host.generator_running(), "restarts after a heat shutdown (client=%s)" % client)
	expect(lamp.is_lit(), "RUNNING lit again")
	expect_eq(tog.get_value(), tog.max_value, "switch on again")
	# Stopping from the switch.
	_click(tog)
	_step(a, 0.2)
	expect(not host.generator_running(), "switch off stops it")
	expect(not lamp.is_lit(), "RUNNING dark")
	_free()


func test_generator_click_chain_host() -> void:
	_run_chain(false)


func test_generator_click_chain_client() -> void:
	_run_chain(true)


func _run_breakers(client: bool) -> void:
	var a: Array = _make(client)
	var st: Node3D = a[0]
	var host: PowerSystem = a[1]
	var n: int = 0
	for c: Node in st.get_children():
		if not (c is BreakerSwitch):
			continue
		var br: BreakerSwitch = c as BreakerSwitch
		n += 1
		expect_eq(host.breaker_state(br.circuit), B.ON, "%s starts on" % br.name)
		br.begin_interaction()
		br.end_interaction()
		_step(a, 0.0)
		expect_eq(host.breaker_state(br.circuit), B.OFF, "%s click switches off (client=%s)" % [br.name, client])
		br.begin_interaction()
		br.end_interaction()
		expect_eq(host.breaker_state(br.circuit), B.ON, "%s click switches on (client=%s)" % [br.name, client])
	expect_eq(n, 9, "nine breakers clicked")
	_free()


func test_each_breaker_click_host() -> void:
	_run_breakers(false)


func test_each_breaker_click_client() -> void:
	_run_breakers(true)


## The switch's value changing without the local player holding it (the click arrives some other way) is still
## the player's request.
func test_unheld_switch_change_starts_generator() -> void:
	for client: bool in [false, true]:
		var a: Array = _make(client)
		var tog: GuardedSwitch = a[0].get_node("GeneratorToggle") as GuardedSwitch
		expect(not tog.is_held_locally(), "not held")
		tog._set_local(tog.max_value)
		expect((a[1] as PowerSystem).generator_starting(), "an unheld change asks for the start (client=%s)" % client)
		_free()
