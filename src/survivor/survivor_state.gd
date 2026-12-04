class_name SurvivorState
extends RefCounted
## A survivor's condition, a pure model fed by their [BreathingNode] estimate:
## conscious, then unconscious when the pass-out time runs out, then dead when the
## die time runs out. Dead is final. In good air (an infinite estimate) an unconscious
## survivor recovers once the air has stayed good for [member recover_hold] seconds,
## and a bad estimate restarts that wait (hysteresis, so flickering air does not
## flip them awake and asleep).

enum State { CONSCIOUS, UNCONSCIOUS, DEAD }

var state: State = State.CONSCIOUS
## Seconds of continuously good air an unconscious survivor needs to wake.
var recover_hold: float = 5.0
var _good_air: float = 0.0


func _init(hold: float = 5.0) -> void:
	recover_hold = hold


## Feeds the node's estimate and the seconds since the last feed. Returns true when
## the state changed.
func update(to_passout: float, to_death: float, delta: float) -> bool:
	var before: State = state
	if state == State.DEAD:
		return false
	var good: bool = not is_finite(to_passout) and not is_finite(to_death)
	if to_death <= 0.0 and is_finite(to_death) and to_passout <= 0.0:
		state = State.DEAD
	elif to_passout <= 0.0:
		state = State.UNCONSCIOUS
		_good_air = 0.0
	elif state == State.UNCONSCIOUS:
		# Passout time is positive again: awake only after a hold in good air.
		if good:
			_good_air += delta
			if _good_air >= recover_hold:
				state = State.CONSCIOUS
		else:
			_good_air = 0.0
	if state != State.UNCONSCIOUS:
		_good_air = 0.0
	return state != before


func update_from(node: BreathingNode, delta: float) -> bool:
	return update(node.seconds_to_passout, node.seconds_to_death, delta)


func is_alive() -> bool:
	return state != State.DEAD


func is_conscious() -> bool:
	return state == State.CONSCIOUS


func can_follow() -> bool:
	return state == State.CONSCIOUS


func is_body() -> bool:
	return state == State.DEAD
