class_name NetworkSystem
extends Node
## The live seabed network: a [NetworkGraph] plus one breaker per outgoing line.
## Not an autoload. Host-authoritative, replicated like [PowerSystem]: the host owns the
## state and sends a snapshot on every change and to each joining peer; clients ask the
## host through the `request_*` functions and do not simulate. Initial state comes from the
## seeded [NetworkRecord], identical on every peer.
## Breakers change only through requests: nothing here trips or blows one by itself.

enum BreakerState { OFF, ON, TRIPPED, BLOWN }

const GROUP: StringName = &"network_system"

## A site's power changed (its subnetwork went live or dead).
signal site_powered(site: Variant, powered: bool)
signal breaker_changed(line_id: int, state: BreakerState)
## A broken line was spliced (host and clients). [param live]: it was live at the break.
signal line_spliced(line_id: int, peer: int, live: bool)
## The local diver took a shock from a live splice, of this severity (0..1).
signal diver_shocked(severity: float)
## The sub plugged into a junction (junction id) or unplugged (-1).
signal connection_changed(junction: int)

## Test seam: behave as a client even where the peer is offline.
var simulate_client: bool = false
## Hook consuming one carried breaker; returns true when one was available. #996 supplies it.
var consume_carried_breaker: Callable = Callable()

## Replaces the client's RPC to the host when valid (test seam): called with (kind, line_id, on).
var request_sender: Callable = Callable()
## Returns the local diver's [DiveSuitModel], or null. Unset: the local player's worn suit.
var suit_resolver: Callable = Callable()
var tuning: NetworkRuntimeTuning = load("res://src/network/presets/network_runtime_tuning.tres") as NetworkRuntimeTuning
## Seed of the splice shock roll (the world seed; identical on every peer).
var splice_seed: int = 0

var graph: NetworkGraph
## Where the sub is plugged in. Host-authoritative, replicated in the snapshot.
var connection: NetworkConnection = NetworkConnection.new()
var _record: NetworkRecord
var _breakers: Dictionary = {}  # line id -> BreakerState
var _site_power: Dictionary = {}  # site id -> bool
var _spliced: Dictionary = {}  # line id -> true once spliced this dive
var _splice_attempts: Dictionary = {}  # line id -> splices rolled so far


## The record this system was set up with, or null.
func network_record() -> NetworkRecord:
	return _record


func setup(record: NetworkRecord) -> void:
	_record = record
	graph = NetworkGraph.new(record)
	_breakers.clear()
	for l: NetworkLine in record.lines:
		var j: NetworkJunction = record.junction(l.from_junction)
		var s: int = -1 if j == null else j.breaker_for(l.id)
		if s == -1:
			continue
		match s:
			NetworkJunction.BreakerState.TRIPPED:
				_breakers[l.id] = BreakerState.TRIPPED
			NetworkJunction.BreakerState.BLOWN:
				_breakers[l.id] = BreakerState.BLOWN
			_:
				_breakers[l.id] = BreakerState.ON
	_site_power.clear()
	_spliced.clear()
	_splice_attempts.clear()
	connection = NetworkConnection.new()
	_push_all()


func _ready() -> void:
	add_to_group(GROUP)
	if is_inside_tree():
		Net.peer_joined.connect(_on_peer_joined)


## Attach a site (by id) to the junction serving it. Its power is announced from now on.
func attach_site(site: Variant, junction_id: int) -> void:
	graph.attach_site(site, junction_id)
	_site_power[site] = graph.site_power(site) > 0.0


func site_is_powered(site: Variant) -> bool:
	return graph != null and graph.site_power(site) > 0.0


func breaker_state(line_id: int) -> int:
	return _breakers.get(line_id, -1)


func line_ids() -> Array:
	return _breakers.keys()


# -- Requests (any peer) -------------------------------------------------------

## Switch a breaker on or off. Only on/off breakers respond; a tripped one needs a reset.
func request_switch(line_id: int, on: bool) -> void:
	if _is_host():
		_switch(line_id, on)
	else:
		_send(0, line_id, on)


## Reset a tripped breaker (it comes back on).
func request_reset(line_id: int) -> void:
	if _is_host():
		_reset(line_id)
	else:
		_send(1, line_id, true)


## Replace a blown breaker with a carried one.
func request_replace(line_id: int) -> void:
	if _is_host():
		_replace(line_id)
	else:
		_send(2, line_id, true)


## Splice a broken line. The host rolls the outcome; a client's request is forwarded to it.
func request_splice(line_id: int) -> void:
	if _is_host():
		_splice(line_id, Net.local_id())
	else:
		_send(3, line_id, true)


## Plug the sub into a junction (it may be dead; nothing then charges).
func request_connect(junction: int) -> void:
	if _is_host():
		_connect(junction)
	else:
		_send(4, junction, true)


## Plug the sub in by a diver's lead. Only field junctions take a lead (hub and trunk have a hard dock); the
## host rejects any other.
func request_plug(junction: int) -> void:
	if _is_host():
		_plug(junction)
	else:
		_send(6, junction, true)


## Unplug the sub.
func request_disconnect() -> void:
	if _is_host():
		_disconnect()
	else:
		_send(5, -1, false)


## Battery charge rate (fraction per second) the connection gives right now.
func charge_rate() -> float:
	return connection.charge_rate(graph, tuning)


func _connect(junction: int) -> bool:
	if not connection.connect_to(graph, junction):
		return false
	connection_changed.emit(junction)
	_broadcast()
	return true


func _plug(junction: int) -> bool:
	var j: NetworkJunction = _record.junction(junction) if _record != null else null
	if j == null or j.size != NetworkJunction.Size.FIELD:
		return false
	return _connect(junction)


func _disconnect() -> bool:
	if not connection.disconnect_from_network():
		return false
	connection_changed.emit(NetworkConnection.NONE)
	_broadcast()
	return true


func _send(kind: int, line_id: int, on: bool) -> void:
	if request_sender.is_valid():
		request_sender.call(kind, line_id, on)
	elif _online():
		_rpc_request.rpc_id(1, kind, line_id, on)


@rpc("any_peer", "reliable")
func _rpc_request(kind: int, line_id: int, on: bool) -> void:
	if not _is_host():
		return
	match kind:
		0:
			_switch(line_id, on)
		1:
			_reset(line_id)
		2:
			_replace(line_id)
		4:
			_connect(line_id)
		5:
			_disconnect()
		6:
			_plug(line_id)
		3:
			var sender: int = multiplayer.get_remote_sender_id()
			_splice(line_id, sender if sender != 0 else Net.local_id())


# -- Splicing -----------------------------------------------------------------------

func splice_is_broken(line_id: int) -> bool:
	return graph != null and _record.line(line_id) != null and not graph.is_line_whole(line_id)


## True when the line carries power at the break: its upstream breaker is on and something live feeds it.
func splice_is_live(line_id: int) -> bool:
	var line: NetworkLine = _record.line(line_id) if _record != null else null
	if line == null or not graph.is_breaker_on(line_id):
		return false
	return graph.junction_power(line.from_junction) > 0.0


## Seconds a diver must hold to splice this line now (shorter while it is live).
func splice_seconds(line_id: int) -> float:
	return LineSplice.seconds(tuning, splice_is_live(line_id))


func _splice(line_id: int, peer: int) -> bool:
	if not splice_is_broken(line_id):
		return false
	var live: bool = splice_is_live(line_id)
	var attempt: int = int(_splice_attempts.get(line_id, 0))
	_splice_attempts[line_id] = attempt + 1
	var severity: float = LineSplice.shock_severity(tuning, live, splice_seed, line_id, attempt)
	_make_whole(line_id)
	line_spliced.emit(line_id, peer, live)
	if severity > 0.0:
		_deliver_shock(peer, severity)
	_announce()
	_broadcast()
	return true


func _make_whole(line_id: int) -> void:
	_spliced[line_id] = true
	graph.set_line_broken(line_id, false)


func _deliver_shock(peer: int, severity: float) -> void:
	if peer == Net.local_id():
		_shock_local(severity)
	elif _online():
		_rpc_shock.rpc_id(peer, severity)


@rpc("authority", "call_remote", "reliable")
func _rpc_shock(severity: float) -> void:
	_shock_local(severity)


func _shock_local(severity: float) -> void:
	var model: DiveSuitModel = _local_suit()
	if model != null:
		model.apply_shock(severity)
	diver_shocked.emit(severity)


func _local_suit() -> DiveSuitModel:
	if suit_resolver.is_valid():
		return suit_resolver.call() as DiveSuitModel
	if not is_inside_tree():
		return null
	for n: Node in get_tree().get_nodes_in_group(&"noise_sources"):
		var p: Player = n as Player
		if p != null and p.is_multiplayer_authority() and p.worn_suit() != null:
			return p.worn_suit().model
	return null


# -- Host transitions -----------------------------------------------------------

func _switch(line_id: int, on: bool) -> bool:
	var s: int = breaker_state(line_id)
	if s != BreakerState.ON and s != BreakerState.OFF:
		return false
	return _apply(line_id, BreakerState.ON if on else BreakerState.OFF)


func _reset(line_id: int) -> bool:
	if breaker_state(line_id) != BreakerState.TRIPPED:
		return false
	return _apply(line_id, BreakerState.ON)


func _replace(line_id: int) -> bool:
	if breaker_state(line_id) != BreakerState.BLOWN:
		return false
	if not consume_carried_breaker.is_valid() or not bool(consume_carried_breaker.call()):
		return false
	return _apply(line_id, BreakerState.ON)


func _apply(line_id: int, state: BreakerState) -> bool:
	if _breakers.get(line_id, -1) == state:
		return false
	_breakers[line_id] = state
	_push(line_id)
	breaker_changed.emit(line_id, state)
	_announce()
	_broadcast()
	return true


func _push(line_id: int) -> void:
	var s: int = _breakers[line_id]
	graph.set_breaker_state(line_id, NetworkJunction.BreakerState.CLOSED if s == BreakerState.ON
			or s == BreakerState.OFF else (NetworkJunction.BreakerState.TRIPPED if s == BreakerState.TRIPPED
			else NetworkJunction.BreakerState.BLOWN))
	graph.set_breaker_on(line_id, s == BreakerState.ON)


func _push_all() -> void:
	for id: int in _breakers:
		_push(id)


## Emit site_powered for every site whose power flipped.
func _announce() -> void:
	for site: Variant in _site_power.keys():
		var p: bool = graph.site_power(site) > 0.0
		if p != _site_power[site]:
			_site_power[site] = p
			site_powered.emit(site, p)


# -- Replication -----------------------------------------------------------------

func snapshot() -> Dictionary:
	var br: Dictionary = {}
	for id: int in _breakers:
		br[id] = int(_breakers[id])
	return {"breakers": br, "spliced": _spliced.keys(), "connected": connection.junction_id}


## Adopt a host snapshot, emitting the signals a local change would.
func apply_snapshot(snap: Dictionary) -> void:
	var br: Dictionary = snap.get("breakers", {})
	for id: int in br:
		if not _breakers.has(id):
			continue
		var s: int = int(br[id])
		if _breakers[id] != s:
			_breakers[id] = s
			_push(id)
			breaker_changed.emit(id, s as BreakerState)
	var done: Array = snap.get("spliced", [])
	for id: int in done:
		if not _spliced.has(id) and _record.line(id) != null:
			_make_whole(id)
			line_spliced.emit(id, -1, false)
	var c: int = int(snap.get("connected", NetworkConnection.NONE))
	if c != connection.junction_id:
		connection.junction_id = c
		connection_changed.emit(c)
	_announce()


func _is_host() -> bool:
	return not simulate_client and (not is_inside_tree() or multiplayer.is_server())


func _online() -> bool:
	return is_inside_tree() and Net.is_online()


func _broadcast() -> void:
	if _is_host() and _online():
		_rpc_snapshot.rpc(snapshot())


@rpc("authority", "call_remote", "reliable")
func _rpc_snapshot(snap: Dictionary) -> void:
	apply_snapshot(snap)


func _on_peer_joined(peer_id: int) -> void:
	if _is_host():
		_rpc_snapshot.rpc_id(peer_id, snapshot())
