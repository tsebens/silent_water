class_name JunctionDock
extends Node
## The hook a vault's hard dock calls once the sub has settled onto it (or lifted off). The settling itself
## belongs to the docking arc; this node's input is [method set_docked].
## Only hub and trunk junctions have a hard dock: a field junction is reached by a diver's lead instead, so a
## dock there is rejected.

## The junction (from the network record) this dock belongs to.
@export var junction: NetworkJunction
@export var network: NetworkSystem
@export var hatch: DorsalHatch

var docked: bool = false


## True when this junction has a hard dock (hub or trunk).
func can_dock() -> bool:
	return junction != null and junction.size != NetworkJunction.Size.FIELD


## The sub settled onto (true) or left (false) the dock. Mates the dorsal hatch and plugs the sub into, or out of,
## this junction's subnetwork. Returns false, changing nothing, when this junction has no hard dock or the
## nodes are not wired.
func set_docked(value: bool) -> bool:
	if not can_dock() or network == null:
		return false
	if value == docked:
		return true
	docked = value
	if hatch != null:
		hatch.set_mated(value)
	if value:
		network.request_connect(junction.id)
	else:
		network.request_disconnect()
	return true
