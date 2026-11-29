class_name LeadSocket
extends Node3D
## The socket at a field junction that a diver plugs a [CableLead] into. Hub and trunk junctions have a hard
## dock instead ([JunctionDock]), so a socket there refuses the lead.

## The junction (from the network record) this socket belongs to.
@export var junction: NetworkJunction


## True when a lead can plug in here (field junctions only).
func accepts_lead() -> bool:
	return junction != null and junction.size == NetworkJunction.Size.FIELD


## World position the plug seats at.
func plug_position() -> Vector3:
	return global_position if is_inside_tree() else position
