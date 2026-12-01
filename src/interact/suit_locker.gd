class_name SuitLocker
extends Interactable
## A dive-suit locker on the port wall. One suit hangs in it (its child [member suit]); a short
## hold on the locker puts that suit on, and the same hold hangs up the suit being worn.
## An empty locker shows its suit is out (the suit hides while worn), and the air line only
## refills a racked suit. A locker accepts only its own suit, so four lockers are four suits.
##
## Host-authoritative: the host decides each request ([method host_toggle]) and replicates the
## rack state; the requester's own player then wears or takes off the suit. The [DiveSuit] stays
## the source of worn state and air; the locker owns the rack slot.

const GROUP: StringName = &"suit_lockers"
const HOLD_SEC: float = 0.6

enum Result { DENIED, TOOK, HUNG }

## Id of the locker in the interior program (SubLayout); its position comes from there.
@export var layout_id: StringName = &""
@export var suit: DiveSuit
## Seconds the hold must last.
@export var hold_sec: float = HOLD_SEC
## Test seam: behave as a client even where the peer is offline.
var simulate_client: bool = false
## Test seam: returns the [Player] this peer controls. Unset: the local player in the tree.
var player_resolver: Callable = Callable()

## True while the suit hangs in the locker.
var racked: bool = true

var _held_for: float = 0.0
var _fired: bool = false


func _enter_tree() -> void:
	if layout_id != &"" and SubLayout.has(layout_id):
		position = SubLayout.position(layout_id)


func _ready() -> void:
	super._ready()
	add_to_group(GROUP)
	_sync_suit()


func _is_host() -> bool:
	return not simulate_client and (not is_inside_tree() or multiplayer.is_server())


func is_racked() -> bool:
	return racked


## The suit a peer is wearing from any locker, or null.
func suit_worn_by(peer_id: int) -> DiveSuit:
	if peer_id == InteractableState.NO_HOLDER:
		return null
	if not is_inside_tree():
		return suit if suit != null and suit.wearer() == peer_id else null
	for n: Node in get_tree().get_nodes_in_group(DiveSuit.GROUP):
		var s: DiveSuit = n as DiveSuit
		if s != null and s.wearer() == peer_id:
			return s
	return null


## Host: decides a completed hold by [param peer_id]. Takes the racked suit if the peer wears
## none, hangs the suit back if the peer wears this one, and refuses anything else.
func host_toggle(peer_id: int) -> Result:
	if suit == null or peer_id == InteractableState.NO_HOLDER:
		return Result.DENIED
	var wearing: DiveSuit = suit_worn_by(peer_id)
	if racked:
		if wearing != null or suit.wearer() != InteractableState.NO_HOLDER:
			return Result.DENIED
		_set_racked(false)
		return Result.TOOK
	# The suit is out: its wearer hangs it back. A suit nobody wears (taken off by hand) is re-racked.
	if wearing != suit and suit.wearer() != InteractableState.NO_HOLDER:
		return Result.DENIED
	_set_racked(true)
	return Result.HUNG


func _set_racked(value: bool) -> void:
	racked = value
	_sync_suit()
	if is_inside_tree() and Net.is_online() and _is_host():
		_rpc_racked.rpc(racked)


func _sync_suit() -> void:
	if suit != null:
		suit.refilling = racked


func snapshot() -> Dictionary:
	return {"racked": racked}


func apply_snapshot(snap: Dictionary) -> void:
	racked = bool(snap["racked"])
	_sync_suit()


@rpc("authority", "call_remote", "reliable")
func _rpc_racked(value: bool) -> void:
	apply_snapshot({"racked": value})


func _on_peer_joined(peer_id: int) -> void:
	super._on_peer_joined(peer_id)
	if multiplayer.is_server():
		_rpc_racked.rpc_id(peer_id, racked)


# --- Local hold ---------------------------------------------------------------

func begin_interaction() -> void:
	super.begin_interaction()
	_held_for = 0.0
	_fired = false


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if is_held_locally() and not _fired:
		_held_for += delta
		if _held_for >= hold_sec:
			_fired = true
			request_toggle()


## The local player finished the hold: asks the host.
func request_toggle() -> void:
	if _is_host():
		_apply_result(host_toggle(Net.local_id()))
	else:
		_rpc_toggle_request.rpc_id(1)


@rpc("any_peer", "reliable")
func _rpc_toggle_request() -> void:
	if not multiplayer.is_server():
		return
	var sender: int = _sender()
	_rpc_toggle_result.rpc_id(sender, host_toggle(sender))


@rpc("authority", "call_remote", "reliable")
func _rpc_toggle_result(result: int) -> void:
	_apply_result(result as Result)


## The requester's own player wears or takes off the suit the host granted.
func _apply_result(result: Result) -> void:
	var p: Player = _player()
	if p == null or suit == null:
		return
	if result == Result.TOOK:
		p.put_on(suit)
	elif result == Result.HUNG:
		p.take_off()


func _player() -> Player:
	if player_resolver.is_valid():
		return player_resolver.call() as Player
	if not is_inside_tree():
		return null
	for n: Node in get_tree().get_nodes_in_group(&"players"):
		var p: Player = n as Player
		if p != null and p.is_multiplayer_authority():
			return p
	return null


func interaction_hint() -> String:
	return "hold click to take the suit" if racked else "hold click to hang the suit up"
