class_name NetworkCommands
extends Node
## The command interface of the network: a networked site registers its commands, and any peer may request one.
## Requests go to the host, which validates (sub connected, site on the connected subnetwork, site powered,
## issuer is the table operator) and then calls the site's handler. Host-authoritative like [NetworkSystem]; a
## client's request travels through [member request_sender] (test seam) or an RPC to the host. No UI here.

## Availability results, shared with the command card.
enum Availability { OK, NOT_CONNECTED, OTHER_SUBNETWORK, NO_POWER }

const GROUP: StringName = &"network_commands"
const TEXT: Dictionary = {
	Availability.OK: "OK",
	Availability.NOT_CONNECTED: "NOT CONNECTED",
	Availability.OTHER_SUBNETWORK: "OTHER SUBNETWORK",
	Availability.NO_POWER: "NO POWER",
}

## The host ran a command: (site id, command id).
signal executed(site_id: Variant, command_id: StringName)

## Replaces the client's RPC to the host when valid (test seam): called with (site_id, command_id).
var request_sender: Callable = Callable()
## Whether a peer is the table operator: Callable(peer: int) -> bool. Unset: the first [MapTable] found in the
## "map_table" group decides; with none, nobody is.
var operator_check: Callable = Callable()
## Test seam: behave as a client even where the peer is offline.
var simulate_client: bool = false

var _net: NetworkSystem
## site id -> {commands: Array[{id, label}], handler: Callable(command_id)}
var _sites: Dictionary = {}


func _ready() -> void:
	add_to_group(GROUP)


func _process(_delta: float) -> void:
	if _net == null:
		var found: Node = get_tree().get_first_node_in_group(NetworkSystem.GROUP)
		if found != null:
			bind(found as NetworkSystem)


## Judge availability and operators against [param net].
func bind(net: NetworkSystem) -> void:
	_net = net


## Register [param site_id]'s [param commands] ([{id: StringName, label: String}]); [param handler] is called
## on the host with the command id when a valid request arrives.
func register_site(site_id: Variant, commands: Array[Dictionary], handler: Callable) -> void:
	_sites[site_id] = {"commands": commands, "handler": handler}


func unregister_site(site_id: Variant) -> void:
	_sites.erase(site_id)


func commands_of(site_id: Variant) -> Array[Dictionary]:
	var s: Dictionary = _sites.get(site_id, {})
	var out: Array[Dictionary] = []
	for c: Dictionary in s.get("commands", []):
		out.append(c)
	return out


func has_command(site_id: Variant, command_id: StringName) -> bool:
	for c: Dictionary in commands_of(site_id):
		if StringName(c["id"]) == command_id:
			return true
	return false


## Why a site's commands can or cannot be used right now.
func availability(site_id: Variant) -> Availability:
	if _net == null or _net.graph == null or _net.connection.junction_id == NetworkConnection.NONE:
		return Availability.NOT_CONNECTED
	var sub: int = _net.graph.subnetwork_of_site(site_id)
	if sub < 0 or sub != _net.connection.subnetwork(_net.graph):
		return Availability.OTHER_SUBNETWORK
	if not _net.site_is_powered(site_id):
		return Availability.NO_POWER
	return Availability.OK


static func availability_text(a: Availability) -> String:
	return TEXT[a]


## Any peer: ask for [param command_id] of [param site_id]. The host applies it; a client's request is forwarded.
func request_command(site_id: Variant, command_id: StringName) -> void:
	if _is_host():
		host_request(Net.local_id() if _online() else 1, site_id, command_id)
	elif request_sender.is_valid():
		request_sender.call(site_id, command_id)
	elif _online():
		_rpc_request.rpc_id(1, site_id, command_id)


## Host: [param sender] asks for a command. Returns true when the handler was called (once).
func host_request(sender: int, site_id: Variant, command_id: StringName) -> bool:
	if not _is_host() or not _sites.has(site_id) or not has_command(site_id, command_id):
		return false
	if not _is_operator(sender) or availability(site_id) != Availability.OK:
		return false
	var h: Callable = _sites[site_id]["handler"]
	if h.is_valid():
		h.call(command_id)
	executed.emit(site_id, command_id)
	return true


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request(site_id: Variant, command_id: StringName) -> void:
	host_request(multiplayer.get_remote_sender_id(), site_id, command_id)


func _is_operator(peer: int) -> bool:
	if operator_check.is_valid():
		return bool(operator_check.call(peer))
	if not is_inside_tree():
		return false
	var t: MapTable = get_tree().get_first_node_in_group(&"map_table") as MapTable
	return t != null and t.is_operator(peer)


func _is_host() -> bool:
	return not simulate_client and (not is_inside_tree() or multiplayer.is_server())


func _online() -> bool:
	return is_inside_tree() and Net.is_online()
