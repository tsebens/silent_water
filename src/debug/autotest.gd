class_name Autotest
extends Node
## Scripted multi-instance check, enabled with `--autotest`. Each instance runs
## a role chosen by `--name` (Crew1 is the host), acts out a short scenario,
## then prints one `AUTOTEST_REPORT {json}` line and quits. tools/check.sh
## compares the reports from every instance (tools/compare_autotest.py).
##
## Scenario (seconds after the session starts):
##   Crew2 walks forward for 1.5 s.
##   At 3.6 Crew3 takes the helm and holds
##     W (throttle ahead) and A (rudder to port) from 4.0.
##   Crew1 (host) opens the flood valve about 1.5 turns (half the 3-turn wheel) over FLOOD_TURN_TIME, starting FLOOD_AFTER_JOIN after the last client joined (#1993).
##   Crew3 holds W and A only while it holds the seat. A report waits for flood, rudder and throttle to arrive (STATE_MAX_HOLD at most) and lists any that did not under `missing`.
##   Crew2 "talks" at 75 dB from 4.0 on (simulated mic level) and puts on
##   the sonar headset at 4.5 (it's on the starboard side; the cord check
##   uses distance, so Crew2 is moved next to it first).
##   Crew1 then tours every placed station (TOUR) from 3.2 s, one per TOUR_STEP seconds: it stands in the aisle beside
##   each one, logs `AUTOTEST_VISIT <id>` and lists it under `visits` in its report (#581).
##   Crew1 collapses at COLLAPSE_AT, or COLLAPSE_AFTER_JOIN after the last client joins if later (host forces its CO2 past 7%), and is rescued
##   once every client has said it saw the collapse (at least RESCUE_AT-COLLAPSE_AT later, at most RESCUE_MAX_HOLD); each instance reports whether it saw both (#1932).
##   At 10.0 after the last peer joined (a client's own clock starts on joining; engine fully spooled, so noise is steady) the host tells every
##   instance to report at once; clients then quit, and the host quits once
##   they are gone. The host holds the report for up to REPORT_GRACE while any
##   peer's last voice report is older than VOICE_FRESH, so a lost unreliable
##   packet or a scheduler stall near the snapshot can't read a timed-out voice
##   as silence (#86). After the grace it reports regardless.
##   Each instance then holds its own report until the compared values have stopped changing (SETTLE_WINDOW),
##   for at most SETTLE_MAX, so a snapshot taken mid-sync isn't read as a divergence (#1123).
##   After the bound it reports regardless, so a real divergence still shows.

const REPORT_AT: float = 10.0
## Longest the host waits past REPORT_AT for fresh voice reports (s).
const REPORT_GRACE: float = 3.0
## A peer's voice counts as fresh when its last report is younger than this (s).
## Must stay well under Acoustics.VOICE_TIMEOUT or the wait is pointless.
const VOICE_FRESH: float = 0.25
## Stations Crew1 visits, in order: pilot, sonar, map table, electrical (the engineering panel), engineering (ballast), life support.
const TOUR: Array[StringName] = [&"pilot", &"sonar", &"map_table", &"engineering", &"ballast", &"life_support"]
const TOUR_START: float = 3.2
const TOUR_STEP: float = 0.9
## How far into the aisle (m) the visitor stands from a station's floor position, and the longest it may end up from it.
const TOUR_STAND_OFF: float = 0.7
const TOUR_REACH: float = 1.6
## Crew1 collapses (CO2 forced past 7%) and is rescued (forced back down): every instance must see both (#808).
const COLLAPSE_AT: float = 7.9
const RESCUE_AT: float = 8.7
const COLLAPSE_CO2_PPM: float = 90000.0
## Clients a full run has (tools/check.sh starts 3 instances). On a loaded machine a client can join after the fixed collapse
## time, so the host collapses Crew1 only once they are all in, COLLAPSE_AFTER_JOIN after the last one (#1932).
const EXPECTED_PEERS: int = 2
const COLLAPSE_AFTER_JOIN: float = 1.0
## The host holds the collapse until every client has said it saw it (the state arrives in unreliable snapshots, so a stalled
## client can miss a fixed short window), but no longer than this after the collapse (s), so a real failure still shows.
const RESCUE_MAX_HOLD: float = 3.0
## How long the compared values must sit unchanged before an instance reports (s). A few sync intervals.
const SETTLE_WINDOW: float = 0.3
## Longest an instance holds its report waiting for that (s).
const SETTLE_MAX: float = 2.0
## The state the comparison needs (#1993): the flood wheel about half turned, the rudder hard to port, the throttle ahead, every client in.
## Crew1 starts the flood turn FLOOD_AFTER_JOIN after the last client joined (and not before FLOOD_AT), and turns for FLOOD_TURN_TIME.
## Crew3 holds the helm keys only while it holds the seat, from HELM_HOLD_AT.
const FLOOD_AT: float = 2.0
const FLOOD_AFTER_JOIN: float = 0.5
const FLOOD_TURN_TIME: float = 1.0
const HELM_HOLD_AT: float = 4.0
const FLOOD_GOAL: float = 0.5
const FLOOD_WAIT_TOL: float = 0.05
const RUDDER_GOAL: float = -0.8
const THROTTLE_GOAL: float = 0.9
## Longest an instance holds its report for that state to arrive (s). After it, the report names what is missing.
const STATE_MAX_HOLD: float = 6.0
## Longest the host holds its report waiting for every client to join (s, past REPORT_AT): a client loads its own terrain first,
## which can take a minute on a slow machine.
const JOIN_MAX_HOLD: float = 180.0
## How far a value may move from where the window started and still count as unchanged.
## Each is the resolution the report rounds to (or a little over): the comparison's own tolerances are in tools/compare_autotest.py.
const SETTLE_TOL: Dictionary = {
	"throttle": 0.002, "flood": 0.002, "rudder": 0.002, "depth": 0.02, "tank": 0.002,
	"sub_db": 0.05, "ambient_db": 0.05, "apex_pos": 0.5, "player": 0.02,
}
const STATIONS: String = "Interior/Stations/"

var role: String = ""
var _game: Game
var _t: float = -1.0
var _done: PackedStringArray = PackedStringArray()
var _visits: PackedStringArray = PackedStringArray()
var _saw_collapse: bool = false
var _saw_rescue: bool = false
var _held: float = 0.0
var _stable: float = 0.0
var _ref: Dictionary = {}
## Host time the most recent peer joined (s).
var _last_join: float = 0.0
## Host: peers that have said they saw Crew1 collapse.
var _seen_collapse: Dictionary = {}
var _told_collapse: bool = false
var _collapsed_at: float = -1.0
var _flood_start: float = -1.0


func setup(game: Game, player_name: String) -> void:
	_game = game
	role = player_name
	Net.hosting_started.connect(_begin)
	Net.connected_to_host.connect(_begin)
	multiplayer.peer_connected.connect(func(peer: int) -> void:
		_last_join = maxf(_t, 0.0)
		print("AUTOTEST_JOINED " + str(peer)))


func _begin() -> void:
	_t = 0.0
	print("AUTOTEST_STARTED " + role)


func _node(path: String) -> Node:
	return _game.get_node(STATIONS + path)


func _physics_process(delta: float) -> void:
	if _t < 0.0:
		return
	_t += delta
	var me: Player = _game.local_player()
	var flood: Interactable = _node("Ballast/Panel/FloodWheel") as Interactable
	var seat: PilotSeat = _node("Pilot/Seat") as PilotSeat
	match role:
		"Crew2":
			if me != null:
				me.bot_move = Vector2(0, -1) if _t < 1.5 else Vector2.ZERO
			# Through the mic meter, so it's the only thing reporting this voice.
			MicMeter.forced_db = 75.0 if _t > 4.0 else -1.0
			_once("pin", 5.0, func() -> void:
				(_game.get_node("MapModel") as MapModel).add_pin(Vector3(5, -30, -80), MapModel.Kind.DANGER))
			if me != null:
				_once("headset", 4.5, func() -> void:
					var headset: Wearable = _node("Sonar/Headset") as Wearable
					me.teleport(headset.global_position + Vector3(-0.8, -1.4, 0))
					me.put_on(headset))
		"Crew3":
			if me != null:
				_once("sit", 3.6, func() -> void: me.sit_in(seat))
				var seated: bool = seat.state.holder == Net.local_id()
				me.bot_move = Vector2(-1, -1) if helm_hold_due(_t, seated) else Vector2.ZERO
		"Crew1":
			if _flood_start < 0.0 and flood_due(_t, multiplayer.get_peers().size(), _last_join):
				_flood_start = _t
				flood.begin_interaction()
			if _flood_start >= 0.0 and _t > _flood_start and _t < _flood_start + FLOOD_TURN_TIME:
				# Clockwise circle, 1.5 turns over the second.
				var a: float = (_t - _flood_start) * TAU * 1.5
				var r: float = 120.0
				flood.drag(Vector2(-sin(a), cos(a)) * r * TAU * 1.5 * delta)
			if _flood_start >= 0.0:
				_once("release", _flood_start + FLOOD_TURN_TIME, func() -> void: flood.end_interaction())
			if collapse_due(_t, multiplayer.get_peers().size(), _last_join):
				_once("collapse", 0.0, func() -> void:
					_collapsed_at = _t
					_force_crew1_co2(COLLAPSE_CO2_PPM))
			if _collapsed_at >= 0.0 and rescue_due(_t, _collapsed_at, multiplayer.get_peers(), _seen_collapse):
				_once("rescue", 0.0, func() -> void: _force_crew1_co2(-1.0))
			if me != null:
				for i: int in TOUR.size():
					var id: StringName = TOUR[i]
					_once("visit_" + String(id), TOUR_START + TOUR_STEP * float(i), func() -> void: _visit(me, id))
	_watch_collapse()
	# The host tells everyone when to report so all snapshots are simultaneous.
	if Net.is_host() and not _done.has("report"):
		var ages: Array[float] = []
		for peer: int in multiplayer.get_peers():
			ages.append(Acoustics.voice_age(peer))
		if report_due(_t, ages, _last_join) and state_wait_over(_t - REPORT_AT - _last_join, _missing_now()):
			_rpc_report.rpc()
	if _done.has("report") and not _done.has("reported"):
		_settle_step(delta)
	if role == "Crew1" and _done.has("reported") and multiplayer.get_peers().is_empty():
		_once("quit", 0.0, func() -> void: get_tree().quit(0))


## One physics frame of waiting to report: restart the stable timer whenever the compared values move, report when settled or at the bound.
func _settle_step(delta: float) -> void:
	var now: Dictionary = _settle_values()
	_held += delta
	if _ref.is_empty() or values_changed(_ref, now):
		_ref = now
		_stable = 0.0
	else:
		_stable += delta
	if settle_step_due(_held, _stable, _missing_now()):
		_done.append("reported")
		_report()


## What this instance is still waiting for (see [method missing_state]); the host also counts its clients.
func _missing_now() -> PackedStringArray:
	var controller: SubController = _game.get_node("SubController") as SubController
	var values: Dictionary = {
		"flood": (_node("Ballast/Panel/FloodWheel") as Interactable).get_value(),
		"rudder": (_node("Pilot/Rudder") as Interactable).get_value(),
		"throttle": (_node("Pilot/Throttle") as Interactable).get_value(),
	}
	return missing_state(values, multiplayer.get_peers().size() if Net.is_host() else -1)


## The values tools/compare_autotest.py compares across instances, flattened for the settle check.
func _settle_values() -> Dictionary:
	var controller: SubController = _game.get_node("SubController") as SubController
	var v: Dictionary = {
		"throttle": (_node("Pilot/Throttle") as Interactable).get_value(),
		"flood": (_node("Ballast/Panel/FloodWheel") as Interactable).get_value(),
		"rudder": (_node("Pilot/Rudder") as Interactable).get_value(),
		"depth": controller.depth,
		"tank": controller.tank_fraction,
		"sub_db": Acoustics.sub_db(),
		"ambient_db": Acoustics.ambient_db(),
		"apex_state": (_game.get_node("World/Apex") as ApexMonster).state(),
		"apex_pos": (_game.get_node("World/Apex") as ApexMonster).position,
	}
	for p: Node in _game.players.get_children():
		v["player_" + str(p.name)] = (p as Player).position
	return v


## Whether any value in [param now] has moved past its tolerance from [param ref]. Keys missing from either side count as changed.
static func values_changed(ref: Dictionary, now: Dictionary) -> bool:
	if ref.size() != now.size():
		return true
	for key: String in now:
		if not ref.has(key):
			return true
		var tol: float = float(SETTLE_TOL.get("player" if key.begins_with("player_") else key, 0.0))
		var a: Variant = ref[key]
		var b: Variant = now[key]
		if a is Vector3:
			if (a as Vector3).distance_to(b as Vector3) > tol:
				return true
		elif a is float:
			if absf((a as float) - (b as float)) > tol:
				return true
		elif a != b:
			return true
	return false


## Names of the awaited state that has not arrived: "peers" (host only, [param peer_count] below [constant EXPECTED_PEERS]; pass
## -1 to skip), "flood", "rudder", "throttle". Empty when everything the comparison needs is here.
static func missing_state(values: Dictionary, peer_count: int) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	if peer_count >= 0 and peer_count < EXPECTED_PEERS:
		out.append("peers")
	if absf(float(values.get("flood", 0.0)) - FLOOD_GOAL) > FLOOD_WAIT_TOL:
		out.append("flood")
	if float(values.get("rudder", 0.0)) > RUDDER_GOAL:
		out.append("rudder")
	if float(values.get("throttle", 0.0)) < THROTTLE_GOAL:
		out.append("throttle")
	return out


## Whether Crew1 starts turning the flood wheel: FLOOD_AT has passed and every expected client joined at least FLOOD_AFTER_JOIN ago.
static func flood_due(t: float, peer_count: int, joined_at: float) -> bool:
	return t >= FLOOD_AT and peer_count >= EXPECTED_PEERS and t >= joined_at + FLOOD_AFTER_JOIN


## Whether Crew3 holds the helm keys: HELM_HOLD_AT has passed and it holds the seat.
static func helm_hold_due(t: float, seated: bool) -> bool:
	return seated and t > HELM_HOLD_AT


## Whether the wait for [param missing] state is over: nothing is missing, or [param waited] seconds past the report time has
## reached STATE_MAX_HOLD, or JOIN_MAX_HOLD while a client has not joined (the report then names what never arrived).
static func state_wait_over(waited: float, missing: PackedStringArray) -> bool:
	if missing.is_empty():
		return true
	return waited >= (JOIN_MAX_HOLD if missing.has("peers") else STATE_MAX_HOLD)


## [method settle_due] that also waits for the awaited state, up to STATE_MAX_HOLD of holding.
static func settle_step_due(held: float, stable: float, missing: PackedStringArray) -> bool:
	if missing.is_empty():
		return settle_due(held, stable)
	return held >= STATE_MAX_HOLD


## Whether to report: the values have been stable for the window, or the hold has reached the bound.
static func settle_due(held: float, stable: float) -> bool:
	return stable >= SETTLE_WINDOW or held >= SETTLE_MAX


func _crew1() -> Player:
	return _game.players.get_node_or_null("1") as Player


## Host: pushes Crew1's own air past the incapacitation line, or back to the cabin's.
func _force_crew1_co2(ppm: float) -> void:
	var p: Player = _crew1()
	if p != null:
		(p.get_node("Impairment") as PlayerImpairment).force_co2_ppm = ppm


## Every instance notes whether it saw Crew1 lie down and then stand back up.
func _watch_collapse() -> void:
	var p: Player = _crew1()
	if p == null:
		return
	if p.is_down() and p.down_blend > 0.5:
		_saw_collapse = true
		if not _told_collapse and not Net.is_host():
			_told_collapse = true
			_rpc_saw_collapse.rpc_id(1)
	elif _saw_collapse and not p.is_down():
		_saw_rescue = true


## Whether the host should snapshot now, given the session time and how long
## ago each connected peer last reported its voice. True once REPORT_AT has
## passed and every report is fresher than VOICE_FRESH, or once REPORT_GRACE
## more has run out either way.
## [param joined_at] is the host time the last peer joined: each client's scenario clock starts when it
## connects, so the host waits REPORT_AT after that, or it snapshots clients still mid-scenario (#1302).
static func report_due(t: float, voice_ages: Array[float], joined_at: float = 0.0) -> bool:
	var at: float = REPORT_AT + joined_at
	if t < at:
		return false
	if t >= at + REPORT_GRACE:
		return true
	for age: float in voice_ages:
		if age >= VOICE_FRESH:
			return false
	return true


func _once(key: String, at: float, action: Callable) -> void:
	if _t >= at and not _done.has(key):
		_done.append(key)
		action.call()


## Where a visitor stands to use station [param id]: its floor position, moved toward the centre line.
static func stand_point(id: StringName) -> Vector3:
	var at: Vector3 = SubLayout.position(id)
	var toward: float = -signf(at.x) if absf(at.x) > 0.3 else 1.0
	return Vector3(at.x + toward * TOUR_STAND_OFF, 0.1 + at.y, at.z)


func _visit(me: Player, id: StringName) -> void:
	me.teleport(stand_point(id))
	if me.position.distance_to(SubLayout.position(id)) <= TOUR_REACH:
		_visits.append(String(id))
		print("AUTOTEST_VISIT " + String(id))


## Whether the host should collapse Crew1 now: COLLAPSE_AT has passed and every expected client joined at least COLLAPSE_AFTER_JOIN ago.
static func collapse_due(t: float, peer_count: int, joined_at: float) -> bool:
	return t >= COLLAPSE_AT and peer_count >= EXPECTED_PEERS and t >= joined_at + COLLAPSE_AFTER_JOIN


## Whether the host may stand Crew1 up: RESCUE_AT has passed (counted from [param collapsed_at] as well) and every connected peer
## has seen the collapse, or [constant RESCUE_MAX_HOLD] has run out.
static func rescue_due(t: float, collapsed_at: float, peers: PackedInt32Array, seen: Dictionary) -> bool:
	if t < collapsed_at + (RESCUE_AT - COLLAPSE_AT):
		return false
	if t >= collapsed_at + RESCUE_MAX_HOLD:
		return true
	for peer: int in peers:
		if not seen.has(peer):
			return false
	return true


@rpc("any_peer", "call_remote", "reliable")
func _rpc_saw_collapse() -> void:
	_seen_collapse[multiplayer.get_remote_sender_id()] = true


static func _count_host_events() -> int:
	var n: int = 0
	for entry: Array in DevLog.lines:
		if String(entry[1]).begins_with("[host]"):
			n += 1
	return n


static func _vec(v: Vector3) -> Array:
	return [snappedf(v.x, 0.01), snappedf(v.y, 0.01), snappedf(v.z, 0.01)]


@rpc("authority", "call_local", "reliable")
func _rpc_report() -> void:
	_done.append("report")


func _report() -> void:
	var positions: Dictionary = {}
	for p: Node in _game.players.get_children():
		var pl: Player = p as Player
		positions[str(pl.name)] = [snappedf(pl.position.x, 0.01), snappedf(pl.position.y, 0.01), snappedf(pl.position.z, 0.01)]
	var seat: PilotSeat = _node("Pilot/Seat") as PilotSeat
	var controller: SubController = _game.get_node("SubController") as SubController
	var report: Dictionary = {
		"role": role,
		"peer": Net.local_id(),
		"is_host": Net.is_host(),
		"players": positions,
		"throttle": snappedf((_node("Pilot/Throttle") as Interactable).get_value(), 0.001),
		"flood": snappedf((_node("Ballast/Panel/FloodWheel") as Interactable).get_value(), 0.001),
		"rudder": snappedf((_node("Pilot/Rudder") as Interactable).get_value(), 0.001),
		"seat_holder": seat.state.holder,
		"seat_point": [snappedf(seat.seat_transform().origin.x, 0.01), snappedf(seat.seat_transform().origin.y, 0.01), snappedf(seat.seat_transform().origin.z, 0.01)],
		"engine": snappedf(controller.engine_output, 0.01),
		"tank": snappedf(controller.tank_fraction, 0.001),
		"depth": snappedf(controller.depth, 0.01),
		"sub_db": snappedf(Acoustics.sub_db(), 0.01),
		"host_events": _count_host_events(),
		"pins": (_game.get_node("MapModel") as MapModel).pins.size(),
		"headset_holder": (_node("Sonar/Headset") as Interactable).state.holder,
		"apex_state": (_game.get_node("World/Apex") as ApexMonster).state(),
		"apex_pos": _vec((_game.get_node("World/Apex") as ApexMonster).position),
		"ambient_db": snappedf(Acoustics.ambient_db(), 0.01),
		"visits": Array(_visits),
		"saw_collapse": _saw_collapse,
		"saw_rescue": _saw_rescue,
		"crew1_down": _crew1() != null and _crew1().is_down(),
		"missing": Array(_missing_now()),
	}
	if Net.is_host():
		var voices: Dictionary = {}
		for peer: int in multiplayer.get_peers():
			voices[str(peer)] = snappedf(NoiseLevel.to_db(Acoustics.voice_intensity(peer)), 0.1)
		report["voices_db"] = voices
	print("AUTOTEST_REPORT " + JSON.stringify(report))
	if not Net.is_host():
		await get_tree().create_timer(0.5).timeout
		Net.leave()
		get_tree().quit(0)
