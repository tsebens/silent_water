class_name Hatch
extends Interactable
## Shared open state of a hatch: value 0 is shut, 1 is fully open. A hatch is worked in two
## steps: a latch (a click on [member latch_lever]) frees it, then the grab handle is dragged
## or clicked to move the leaf. While [member latched] the leaf cannot move. Subclasses pose
## the leaf in [method _apply_visual] (see [SlidingHatch]).
##
## Replication: the leaf value is replicated like every [Interactable]; the latch is
## host-authoritative (a client only asks) and a late joiner is sent it on joining.
##
## Each move from one end to the other emits one clank through [member emitter]; the faster
## the move, the louder (see [method clank_scale_for]).

signal hatch_opened
signal hatch_closed
## One clank was made; [param scale] is the emitter scale it used.
signal clanked(scale: float)
signal latched_changed(latched: bool)

## Whether the hatch starts latched (it should start shut).
@export var start_latched: bool = true
## A click-to-switch lever (an Interactable): its max end is unlatched. Optional.
@export var latch_lever: Interactable
## Plays the clank (a one-off SoundEmitter using hatch_clank.tres). Optional.
@export var emitter: SoundEmitter
## Optional lamps mirroring [method closed_lit] and [method open_lit].
@export var closed_lamp: IndicatorLamp
@export var open_lamp: IndicatorLamp
## At or below this value the hatch counts as shut.
@export var closed_threshold: float = 0.02
## At or above this value the hatch counts as fully open.
@export var open_threshold: float = 0.98
## A move that takes this long (s) clanks at scale 1; quicker is louder, slower softer.
@export var reference_move_s: float = 2.0

## Shortest move time used for loudness (s), so an instant jump is not infinite.
const MIN_MOVE_S: float = 0.05

## Tests: act as the host without a multiplayer peer.
var simulate_host: bool = false
## Returns the time in seconds; tests replace it.
var clock: Callable = Callable()

var latched: bool = true
var _rest_end: int = -1
var _leaving_at: float = -1.0


func _ready() -> void:
	super._ready()
	latched = start_latched
	_rest_end = _end_of(state.value)
	value_changed.connect(_on_value_changed)
	if latch_lever != null:
		latch_lever.value_changed.connect(_on_lever_changed)
	_sync_lever()
	_refresh_lamps()


func is_closed() -> bool:
	return state.value <= closed_threshold


func is_open() -> bool:
	return state.value >= open_threshold


## A gate for [member ClimbTransit.gate]: true while the hatch is fully open.
func gate() -> Callable:
	return Callable(self, "is_open")


## Closed lamp: on only while the hatch is shut.
func closed_lit() -> bool:
	return is_closed()


## Open lamp: on whenever the hatch is not shut, so exactly one of the two is lit.
func open_lit() -> bool:
	return not is_closed()


## Emitter scale for a move that took [param seconds].
func clank_scale_for(seconds: float) -> float:
	return clampf(reference_move_s / maxf(seconds, MIN_MOVE_S), SoundType.SCALE_MIN, SoundType.SCALE_MAX)


## A latched hatch ignores every move, however it is driven.
func drive_to(target: float, silent: bool = false) -> void:
	if latched:
		return
	super.drive_to(target, silent)


## Dragging slides the leaf along the travel (horizontal mouse movement).
func _drag_to_value(current: float, relative: Vector2) -> float:
	if latched:
		return current
	return current + relative.x * 0.004 * (max_value - min_value)


## A plain click on the handle throws the leaf to the other end.
func click_action() -> void:
	var mid: float = (min_value + max_value) * 0.5
	drive_to(min_value if get_value() > mid else max_value)


func interaction_hint() -> String:
	return "unlatch it first" if latched else "click to slide"


## Any peer: latch or unlatch. Latching is refused unless the hatch is shut. The host
## decides; returns whether this peer's request was accepted.
func request_latch(on: bool) -> bool:
	if on and not is_closed():
		return false
	if _is_host():
		_set_latched(on)
		return true
	if Net.is_online():
		_rpc_request_latch.rpc_id(1, on)
		return true
	return false


func _set_latched(on: bool) -> void:
	if latched == on:
		return
	latched = on
	if _is_host() and Net.is_online():
		_rpc_latched.rpc(on)
	_after_latch()


func _after_latch() -> void:
	_sync_lever()
	latched_changed.emit(latched)


## The lever sits at its max end while the hatch is unlatched.
func _sync_lever() -> void:
	if latch_lever == null:
		return
	var want: float = latch_lever.min_value if latched else latch_lever.max_value
	if is_equal_approx(latch_lever.get_value(), want):
		return
	if latch_lever.is_held_locally():
		latch_lever.drive_to(want, true)
	else:
		latch_lever.state.set_value_silent(want)
		latch_lever._apply_visual(want)


func _on_lever_changed(value: float) -> void:
	if latch_lever == null or not latch_lever.is_held_locally():
		return
	var up: bool = value >= (latch_lever.min_value + latch_lever.max_value) * 0.5
	if up == latched:
		if not request_latch(not up):
			latch_lever.drive_to(latch_lever.max_value if latched else latch_lever.min_value, true)


func _on_value_changed(v: float) -> void:
	var e: int = _end_of(v)
	if e == 0:
		if _leaving_at < 0.0:
			_leaving_at = _now_s()
		_refresh_lamps()
		return
	if e != _rest_end:
		var took: float = _now_s() - _leaving_at if _leaving_at >= 0.0 else 0.0
		_clank(took)
		if e > 0:
			hatch_opened.emit()
		else:
			hatch_closed.emit()
	_rest_end = e
	_leaving_at = -1.0
	_refresh_lamps()


## -1 at the shut end, 1 at the open end, 0 between.
func _end_of(v: float) -> int:
	if v <= closed_threshold:
		return -1
	if v >= open_threshold:
		return 1
	return 0


func _clank(seconds: float) -> void:
	var s: float = clank_scale_for(seconds)
	if emitter != null:
		emitter.scale = s
		emitter.world_position = global_position if is_inside_tree() else position
		var was: bool = emitter.field_events
		emitter.field_events = was and _is_host()
		emitter.fire()
		emitter.field_events = was
	clanked.emit(s)


func _refresh_lamps() -> void:
	if closed_lamp != null:
		closed_lamp.set_lit(closed_lit())
	if open_lamp != null:
		open_lamp.set_lit(open_lit())


func _now_s() -> float:
	if clock.is_valid():
		return float(clock.call())
	return Time.get_ticks_msec() * 0.001


func _is_host() -> bool:
	return simulate_host or (is_inside_tree() and multiplayer.is_server())


func _on_peer_joined(peer_id: int) -> void:
	super._on_peer_joined(peer_id)
	if multiplayer.is_server():
		_rpc_latched.rpc_id(peer_id, latched)


@rpc("any_peer", "reliable")
func _rpc_request_latch(on: bool) -> void:
	if _is_host() and (not on or is_closed()):
		_set_latched(on)


@rpc("authority", "call_remote", "reliable")
func _rpc_latched(on: bool) -> void:
	_receive_latched(on)


func _receive_latched(on: bool) -> void:
	if latched == on:
		return
	latched = on
	_after_latch()
