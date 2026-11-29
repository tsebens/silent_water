class_name FeatureAttractor
extends Resource
## A station's pull toward a terrain feature. [member max_m] is a hard limit (the station must sit within that
## distance); [member weight] a soft preference for being closer.

const FEATURES: Array[StringName] = [&"cliff", &"vent", &"cave", &"chasm"]

@export var feature: StringName = &"cliff"
## Hard limit in metres; a negative value means no limit.
@export var max_m: float = -1.0
@export var weight: float = 0.0


func has_limit() -> bool:
	return max_m >= 0.0
