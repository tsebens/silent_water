class_name SurvivorCarry
extends RefCounted
## Pure carry model for one survivor: who carries them, whether they can be picked
## up (unconscious or a body, never a conscious survivor), and the carrier's speed
## factor. One carrier at a time.

var tuning: SurvivorCarryTuning
## Peer id of the carrier, or [constant InteractableState.NO_HOLDER].
var carrier_id: int = InteractableState.NO_HOLDER


func _init(t: SurvivorCarryTuning) -> void:
	tuning = t


func is_carried() -> bool:
	return carrier_id != InteractableState.NO_HOLDER


## True when a survivor in [param condition] may be carried.
static func carriable(condition: SurvivorState) -> bool:
	return not condition.is_conscious()


## [param by] picks up. False when not carriable or someone already carries.
func pick_up(by: int, condition: SurvivorState) -> bool:
	if is_carried() or not carriable(condition):
		return false
	carrier_id = by
	return true


## Puts down, only by the carrier. Returns true when it did.
func put_down(by: int) -> bool:
	if carrier_id != by:
		return false
	carrier_id = InteractableState.NO_HOLDER
	return true


func drop() -> void:
	carrier_id = InteractableState.NO_HOLDER


## Walk speed multiplier for [param peer] given what they carry.
func speed_multiplier_for(peer: int) -> float:
	return tuning.speed_factor if is_carried() and carrier_id == peer else 1.0
