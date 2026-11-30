class_name NetworkPicture
extends Node
## The network's picture on the holograms: one model, read by the map table and the pilot's map.
## It follows [member NetworkSystem.connection]: while the sub is plugged in, the connected subnetwork's
## contacts are live; on disconnect they freeze (never removed) and dim with time to a floor.
##
## Feed interface: a networked site calls [method publish_contact]. Contacts are kept per subnetwork and only
## the connected one's are shown live. The host owns the contacts and replicates them like [MapModel] marks:
## the wire carries ages, not timestamps, because the millisecond clock differs per peer.

## The contacts or the live/frozen state changed.
signal changed

const GROUP: StringName = &"network_picture"
const TUNING_PATH: String = "res://src/map/network_picture_tuning.tres"

var tuning: NetworkPictureTuning = load(TUNING_PATH) as NetworkPictureTuning
## Millisecond clock; replaced in tests.
var clock: Callable = Time.get_ticks_msec

## [{id, site, kind, pos (world), sub (subnetwork), born (local ms)}], oldest first.
var contacts: Array[Dictionary] = []

var _net: NetworkSystem
## Subnetwork the sub is on, or -1.
var _live_sub: int = -1
## Subnetwork whose picture is shown: the live one, else the one last connected to (frozen). -1: none yet.
var _shown_sub: int = -1
## Local ms of the last disconnection; meaningful while frozen.
var _frozen_since_ms: int = 0
var _next_id: int = 1


func _ready() -> void:
	add_to_group(GROUP)
	Net.peer_joined.connect(_on_peer_joined)


func _process(_delta: float) -> void:
	if _net == null:
		var found: Node = get_tree().get_first_node_in_group(NetworkSystem.GROUP)
		if found != null:
			bind(found as NetworkSystem)


## Follow [param net]'s connection from now on (and adopt its current state).
func bind(net: NetworkSystem) -> void:
	if _net != null and _net.connection_changed.is_connected(_on_connection_changed):
		_net.connection_changed.disconnect(_on_connection_changed)
	_net = net
	if _net == null:
		return
	_net.connection_changed.connect(_on_connection_changed)
	_on_connection_changed(_net.connection.junction_id)


## True while the sub is plugged into the network.
func is_live() -> bool:
	return _live_sub >= 0


## Subnetwork of the picture shown (live, or frozen at the last connection); -1 before any connection.
func shown_subnetwork() -> int:
	return _shown_sub


## Subnetwork the sub is connected to, or -1.
func current_subnetwork() -> int:
	return _live_sub


## Seconds since the sub disconnected; 0 while live.
func frozen_age_s() -> float:
	if is_live():
		return 0.0
	return maxf(float(_now() - _frozen_since_ms) / 1000.0, 0.0)


## `NETWORK · LIVE`, or `NETWORK · <n> MIN AGO` counting up from the disconnection.
func readout() -> String:
	if is_live():
		return "NETWORK · LIVE"
	return "NETWORK · %d MIN AGO" % int(frozen_age_s() / 60.0)


## Feed: a networked site reports a contact of [param kind] at world [param pos], seen at [param time_ms]
## (local clock; default now). Host only; a client's call is ignored. Returns true when stored.
func publish_contact(site_id: Variant, kind: int, pos: Vector3, time_ms: int = -1) -> bool:
	if not _is_host() or _net == null or _net.graph == null:
		return false
	var sub: int = _net.graph.subnetwork_of_site(site_id)
	if sub < 0:
		return false
	var born: int = _now() if time_ms < 0 else time_ms
	contacts.append({"id": _next_id, "site": site_id, "kind": kind, "pos": pos, "sub": sub, "born": born})
	_next_id += 1
	_trim(sub)
	_broadcast()
	return true


## Contacts of the shown subnetwork, oldest first: [{id, site, kind, pos, live, intensity}]. Live contacts
## are full brightness; frozen ones dim with time since the disconnection, to the floor and no lower.
func visible_contacts() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _shown_sub < 0:
		return out
	var live: bool = is_live()
	var k: float = 1.0 if live else tuning.intensity(frozen_age_s())
	for c: Dictionary in contacts:
		if int(c["sub"]) == _shown_sub:
			out.append({"id": c["id"], "site": c["site"], "kind": c["kind"], "pos": c["pos"], "live": live, "intensity": k})
	return out


## Host: forgets everything (new dive).
func clear() -> void:
	contacts.clear()
	_shown_sub = -1
	_live_sub = -1
	_broadcast()


## Everything a late joiner needs: contacts with ages, and the live or frozen state.
func snapshot() -> Dictionary:
	var now: int = _now()
	var wire: Array = []
	for c: Dictionary in contacts:
		wire.append({"id": c["id"], "site": c["site"], "kind": c["kind"], "pos": c["pos"], "sub": c["sub"], "age": float(now - int(c["born"])) / 1000.0})
	return {"contacts": wire, "live_sub": _live_sub, "shown_sub": _shown_sub, "frozen_age": frozen_age_s(), "next_id": _next_id}


func apply_snapshot(snap: Dictionary) -> void:
	var now: int = _now()
	contacts.clear()
	for w: Variant in snap.get("contacts", []):
		var d: Dictionary = w as Dictionary
		contacts.append({"id": d["id"], "site": d["site"], "kind": d["kind"], "pos": d["pos"], "sub": d["sub"], "born": now - int(float(d["age"]) * 1000.0)})
	_live_sub = int(snap.get("live_sub", -1))
	_shown_sub = int(snap.get("shown_sub", -1))
	_frozen_since_ms = now - int(float(snap.get("frozen_age", 0.0)) * 1000.0)
	_next_id = int(snap.get("next_id", _next_id))
	changed.emit()


func _on_connection_changed(_junction: int) -> void:
	var sub: int = -1 if _net == null else _net.connection.subnetwork(_net.graph)
	if sub == _live_sub:
		return
	if sub >= 0:
		_live_sub = sub
		_shown_sub = sub
	else:
		_live_sub = -1
		_frozen_since_ms = _now()
	changed.emit()


func _trim(sub: int) -> void:
	var count: int = 0
	for c: Dictionary in contacts:
		if int(c["sub"]) == sub:
			count += 1
	var i: int = 0
	while count > tuning.max_contacts_per_subnetwork and i < contacts.size():
		if int(contacts[i]["sub"]) == sub:
			contacts.remove_at(i)
			count -= 1
		else:
			i += 1


func _now() -> int:
	return int(clock.call())


func _is_host() -> bool:
	return not is_inside_tree() or multiplayer.is_server()


func _broadcast() -> void:
	changed.emit()
	if is_inside_tree() and Net.is_online() and multiplayer.is_server():
		_rpc_snapshot.rpc(snapshot())


@rpc("authority", "call_remote", "reliable")
func _rpc_snapshot(snap: Dictionary) -> void:
	apply_snapshot(snap)


func _on_peer_joined(peer_id: int) -> void:
	if multiplayer.is_server():
		_rpc_snapshot.rpc_id(peer_id, snapshot())
