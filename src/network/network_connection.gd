class_name NetworkConnection
extends RefCounted
## Which junction of the seabed network the sub is plugged into, if any. Pure state;
## [NetworkSystem] owns one, replicates it and asks it for the charge rate.
## Connecting to a dead subnetwork is allowed: the sub is connected, but nothing flows.

const NONE: int = -1

var junction_id: int = NONE


func is_connected_to_network() -> bool:
	return junction_id != NONE


## Plug into a junction. False when it is unknown to the graph or already the connection.
func connect_to(graph: NetworkGraph, junction: int) -> bool:
	if graph == null or graph.subnetwork_of(junction) < 0 or junction == junction_id:
		return false
	junction_id = junction
	return true


## Unplug. False when not connected.
func disconnect_from_network() -> bool:
	if junction_id == NONE:
		return false
	junction_id = NONE
	return true


## Subnetwork the sub is on, or -1 when unconnected.
func subnetwork(graph: NetworkGraph) -> int:
	return NONE if graph == null or junction_id == NONE else graph.subnetwork_of(junction_id)


## Members of the connected subnetwork (empty when unconnected).
func members(graph: NetworkGraph) -> PackedInt32Array:
	return PackedInt32Array() if graph == null else graph.members(subnetwork(graph))


## Battery charge rate (fraction of capacity per second): 0 when unconnected or the subnetwork is dead.
func charge_rate(graph: NetworkGraph, tuning: NetworkRuntimeTuning) -> float:
	if graph == null or tuning == null or junction_id == NONE:
		return 0.0
	return tuning.charge_rate(graph.junction_power(junction_id))
