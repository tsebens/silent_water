class_name Survivor
extends Interactable
## A rescued person as a body in a facility or the sub. A crew member interacts with a
## conscious survivor and they follow; interacting again makes them wait. A following
## survivor closes on the leader and stops when the leader gets too far ahead (see
## [SurvivorFollow]). Entering the sub adds one to [SurvivorsAboard], leaving removes
## one. Carries its own [BreathingNode]. The host owns state and leader and replicates
## them (snapshots, and a full one to each joining peer).

signal state_changed(state: int)

enum Mode { WAIT, FOLLOW }

const GROUP: StringName = &"survivors"
const SNAPSHOT_INTERVAL: float = 0.25
const DEFAULT_TUNING: String = "res://src/survivor/survivor_tuning.tres"
const DEFAULT_CARRY_TUNING: String = "res://src/survivor/survivor_carry_tuning.tres"
## Carried survivor rides this far in front of the carrier's feet (sub-local, metres).
const CARRY_OFFSET: Vector3 = Vector3(0.0, 0.0, -0.6)

@export var tuning: SurvivorTuning
@export var carry_tuning: SurvivorCarryTuning
## Test seam: behave as a client even where the peer is offline.
var simulate_client: bool = false
## Test seam: where the leader stands, instead of the leading player's position.
var leader_position_override: Variant = null

var mode: Mode = Mode.WAIT
## Peer id of the leader, or [constant InteractableState.NO_HOLDER].
var leader_id: int = InteractableState.NO_HOLDER
var aboard: bool = false
var follow: SurvivorFollow
var carry: SurvivorCarry
var condition: SurvivorState
## Counted as a body aboard (died while counted).
var _body_counted: bool = false
var _aboard_counted: bool = false
var _timer: float = 0.0


func _ready() -> void:
	super._ready()
	if tuning == null:
		tuning = load(DEFAULT_TUNING) as SurvivorTuning
	if carry_tuning == null:
		carry_tuning = load(DEFAULT_CARRY_TUNING) as SurvivorCarryTuning
	follow = SurvivorFollow.new(tuning)
	carry = SurvivorCarry.new(carry_tuning)
	Net.peer_left.connect(_on_carrier_peer_left)
	condition = SurvivorState.new(tuning.recover_hold)
	add_to_group(GROUP)
	if get_node_or_null(^"Breathing") == null:
		var b: BreathingNode = BreathingNode.new()
		b.name = &"Breathing"
		add_child(b)
		b.crew_id_override = 100000 + get_instance_id() % 100000


func display_name() -> String:
	return "SURVIVOR"


func is_alive() -> bool:
	return condition.is_alive()


func is_body() -> bool:
	return condition.is_body()


func can_follow() -> bool:
	return condition.can_follow()


func _breathing() -> BreathingNode:
	return get_node_or_null(^"Breathing") as BreathingNode


func interaction_hint() -> String:
	if not condition.is_conscious():
		if carry.is_carried():
			return "press E to put down"
		return "press E to pick up"
	return "press E to wait" if mode == Mode.FOLLOW else "press E to follow"


func _is_host() -> bool:
	return not simulate_client and (not is_inside_tree() or multiplayer.is_server())


func _online() -> bool:
	return is_inside_tree() and Net.is_online()


## A crew member's click: asks the host to toggle follow and wait, or, for an
## unconscious survivor or a body, to pick them up or put them down.
func request_toggle() -> void:
	var carrying: bool = carry.is_carried() or not condition.is_conscious()
	if _is_host():
		var me: int = Net.local_id() if is_inside_tree() else 1
		if carrying:
			toggle_carry(me)
		else:
			toggle(me)
	elif carrying:
		_rpc_toggle_carry.rpc_id(1)
	else:
		_rpc_toggle.rpc_id(1)


## Host: [param by] picks up an unconscious survivor or body, or, if they are the
## carrier, puts them down. Nobody else can take them from a carrier.
func toggle_carry(by: int) -> void:
	if not _is_host():
		return
	if carry.is_carried():
		if not carry.put_down(by):
			return
	else:
		if not carry.pick_up(by, condition):
			return
		mode = Mode.WAIT
		leader_id = InteractableState.NO_HOLDER
	_state_changed()


## Host: drops the survivor where they are.
func drop() -> void:
	if not _is_host() or not carry.is_carried():
		return
	carry.drop()
	_state_changed()


func _on_carrier_peer_left(peer_id: int) -> void:
	if carry != null and carry.carrier_id == peer_id:
		drop()


func _carrier_node() -> Node3D:
	if is_inside_tree():
		for n: Node in get_tree().get_nodes_in_group(&"players"):
			if n.name.to_int() == carry.carrier_id and n is Node3D:
				return n as Node3D
	return null


## Host: rides with the carrier; drops if the carrier is gone. A carried survivor
## who wakes is put down.
func tick_carry() -> void:
	if not carry.is_carried():
		return
	if condition.is_conscious():
		drop()
		return
	var c: Node3D = _carrier_node()
	if c == null:
		if is_inside_tree():
			drop()
		return
	var target: Vector3 = c.global_position + c.global_transform.basis * CARRY_OFFSET
	global_position = target


## Host: wait becomes follow with [param by] as leader; follow becomes wait.
func toggle(by: int) -> void:
	if not _is_host() or not condition.can_follow():
		return
	if mode == Mode.WAIT:
		mode = Mode.FOLLOW
		leader_id = by
	else:
		mode = Mode.WAIT
		leader_id = InteractableState.NO_HOLDER
	_state_changed()


## Host: the survivor comes aboard the sub or leaves it. One count per stay.
func set_aboard(v: bool) -> void:
	if not _is_host() or v == aboard:
		return
	aboard = v
	_sync_aboard()
	_state_changed()


func _sync_aboard() -> void:
	if not is_inside_tree():
		return
	var sv: SurvivorsAboard = get_tree().get_first_node_in_group(SurvivorsAboard.GROUP) as SurvivorsAboard
	if sv == null:
		return
	var dead: bool = condition.is_body()
	if aboard and not _aboard_counted and not _body_counted:
		sv.add(1)
		_aboard_counted = true
	if aboard and dead and _aboard_counted:
		sv.die_aboard()
		_aboard_counted = false
		_body_counted = true
	elif not aboard:
		if _aboard_counted:
			sv.remove(1)
			_aboard_counted = false
		if _body_counted:
			sv.remove_body()
			_body_counted = false


func _exit_tree() -> void:
	if (_aboard_counted or _body_counted) and _is_host():
		aboard = false
		_sync_aboard()


func _leader_position() -> Variant:
	if leader_position_override != null:
		return leader_position_override
	if is_inside_tree():
		for n: Node in get_tree().get_nodes_in_group(&"players"):
			if n.name.to_int() == leader_id and n is Node3D:
				return (n as Node3D).global_position
	return null


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if not _is_host():
		return
	update_condition(delta)
	tick_carry()
	tick(delta)
	if _online():
		_timer += delta
		if _timer >= SNAPSHOT_INTERVAL:
			_timer = 0.0
			_rpc_snapshot.rpc(snapshot())


## Host: reads the breathing estimate into the condition. A survivor who passes out
## or dies stops following; one who dies aboard leaves a body.
func update_condition(delta: float) -> void:
	var b: BreathingNode = _breathing()
	if b == null or not _is_host():
		return
	if condition.update_from(b, delta):
		if not condition.can_follow() and mode == Mode.FOLLOW:
			mode = Mode.WAIT
			leader_id = InteractableState.NO_HOLDER
		if condition.is_body():
			_sync_aboard()
		_state_changed()


## Host: one follow step. Waits again once the leader is beyond the lead limit.
func tick(delta: float) -> void:
	if mode != Mode.FOLLOW:
		return
	var lp: Variant = _leader_position()
	if lp == null:
		return
	var here: Vector3 = global_position if is_inside_tree() else position
	if follow.beyond_lead(here, lp as Vector3):
		mode = Mode.WAIT
		leader_id = InteractableState.NO_HOLDER
		_state_changed()
		return
	var next: Vector3 = follow.step(here, lp as Vector3, delta)
	if is_inside_tree():
		global_position = next
	else:
		position = next


func _state_changed() -> void:
	state_changed.emit(mode)
	if _is_host() and _online():
		_rpc_snapshot.rpc(snapshot())


# -- Replication -------------------------------------------------------------

func snapshot() -> Dictionary:
	return {"mode": int(mode), "leader": leader_id, "aboard": aboard, "pos": position, "carrier": carry.carrier_id, "condition": int(condition.state)}


func apply_snapshot(snap: Dictionary) -> void:
	var m: int = int(snap["mode"])
	mode = Mode.FOLLOW if m == Mode.FOLLOW else Mode.WAIT
	leader_id = int(snap["leader"])
	aboard = bool(snap["aboard"])
	position = snap["pos"] as Vector3
	carry.carrier_id = int(snap.get("carrier", InteractableState.NO_HOLDER))
	condition.state = int(snap.get("condition", 0)) as SurvivorState.State
	state_changed.emit(mode)


@rpc("authority", "call_remote", "reliable")
func _rpc_snapshot(snap: Dictionary) -> void:
	apply_snapshot(snap)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_toggle() -> void:
	if multiplayer.is_server():
		toggle(multiplayer.get_remote_sender_id())


@rpc("any_peer", "call_remote", "reliable")
func _rpc_toggle_carry() -> void:
	if multiplayer.is_server():
		toggle_carry(multiplayer.get_remote_sender_id())


func _on_peer_joined(peer_id: int) -> void:
	super._on_peer_joined(peer_id)
	if _is_host() and _online():
		_rpc_snapshot.rpc_id(peer_id, snapshot())
