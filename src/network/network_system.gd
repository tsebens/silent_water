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
signal site_powered(site: int, powered: bool)
signal breaker_changed(line_id: int, state: BreakerState)

## Test seam: behave as a client even where the peer is offline.
var simulate_client: bool = false
## Hook consuming one carried breaker; returns true when one was available. #996 supplies it.
var consume_carried_breaker: Callable = Callable()

var graph: NetworkGraph
var _record: NetworkRecord
var _breakers: Dictionary = {}  # line id -> BreakerState
var _site_power: Dictionary = {}  # site id -> bool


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
	_push_all()


func _ready() -> void:
	add_to_group(GROUP)
	if is_inside_tree():
		Net.peer_joined.connect(_on_peer_joined)


## Attach a site (by id) to the junction serving it. Its power is announced from now on.
func attach_site(site: int, junction_id: int) -> void:
	graph.attach_site(site, junction_id)
	_site_power[site] = graph.site_power(site) > 0.0


func site_is_powered(site: int) -> bool:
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
	elif _online():
		_rpc_request.rpc_id(1, 0, line_id, on)


## Reset a tripped breaker (it comes back on).
func request_reset(line_id: int) -> void:
	if _is_host():
		_reset(line_id)
	elif _online():
		_rpc_request.rpc_id(1, 1, line_id, true)


## Replace a blown breaker with a carried one.
func request_replace(line_id: int) -> void:
	if _is_host():
		_replace(line_id)
	elif _online():
		_rpc_request.rpc_id(1, 2, line_id, true)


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
	for site: int in _site_power.keys():
		var p: bool = graph.site_power(site) > 0.0
		if p != _site_power[site]:
			_site_power[site] = p
			site_powered.emit(site, p)


# -- Replication -----------------------------------------------------------------

func snapshot() -> Dictionary:
	var br: Dictionary = {}
	for id: int in _breakers:
		br[id] = int(_breakers[id])
	return {"breakers": br}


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
