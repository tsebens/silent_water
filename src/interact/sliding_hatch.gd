class_name SlidingHatch
extends Hatch
## A [Hatch] whose leaf slides along X into a pocket: [member leaf] moves
## [member travel_m] from its shut pose as the value goes 0 to 1.

## The moving leaf. Unset: nothing is posed.
@export var leaf: Node3D
## How far the leaf slides (m).
@export var travel_m: float = 0.9
## 1 slides the leaf along +X when opening, -1 along -X (a left- or right-handed hatch).
@export_enum("Right:1", "Left:-1") var handedness: int = 1

var _rest: Vector3 = Vector3.ZERO
var _rest_known: bool = false


## Leaf offset from its shut pose (m) for a value.
func leaf_offset(v: float) -> float:
	return float(signi(handedness if handedness != 0 else 1)) * travel_m * inverse_lerp(min_value, max_value, v)


func _apply_visual(v: float) -> void:
	if leaf == null:
		return
	if not _rest_known:
		_rest = leaf.position
		_rest_known = true
	leaf.position = _rest + Vector3(leaf_offset(v), 0.0, 0.0)
