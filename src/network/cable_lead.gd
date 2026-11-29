class_name CableLead
extends Node3D
## The lead a diver carries from the sub to a field junction's [LeadSocket]. Plugging in asks the host to
## connect the sub to that junction; unplugging, or the sub drifting beyond the lead's tuned length, disconnects.
## The host decides every outcome through [NetworkSystem]; this node only makes the requests.

signal plugged(socket: LeadSocket)
signal unplugged

@export var network: NetworkSystem
## Where the lead leaves the sub. Unset, the lead's own position is used.
@export var anchor: Node3D

var socket: LeadSocket = null


func is_plugged() -> bool:
	return socket != null


## Lead length (m), from the runtime tuning.
func length() -> float:
	return network.tuning.lead_length_m if network != null and network.tuning != null else 0.0


## Plug into a socket. False, changing nothing, when the socket refuses, the lead is already plugged in, the sub
## is already beyond the lead's reach, or no network is wired.
func plug_into(target: LeadSocket) -> bool:
	if target == null or network == null or socket != null or not target.accepts_lead():
		return false
	if _distance_to(target) > length():
		return false
	socket = target
	network.request_plug(target.junction.id)
	plugged.emit(target)
	return true


## Pull the plug out. False when not plugged in.
func unplug() -> bool:
	if socket == null:
		return false
	socket = null
	if network != null:
		network.request_disconnect()
	unplugged.emit()
	return true


## Disconnect when the sub is farther from the socket than the lead reaches. Returns true while still connected.
func check_reach() -> bool:
	if socket == null:
		return false
	if _distance_to(socket) > length():
		unplug()
		return false
	return true


func _distance_to(target: LeadSocket) -> float:
	var from: Vector3 = anchor.global_position if anchor != null and anchor.is_inside_tree() else global_position \
			if is_inside_tree() else position
	return from.distance_to(target.plug_position())


func _physics_process(_delta: float) -> void:
	check_reach()
