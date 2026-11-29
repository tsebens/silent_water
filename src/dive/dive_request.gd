class_name DiveRequest
extends Resource
## What a dive is asked to be: the seed, the size (work budget) and the difficulty. Composition takes its own
## sub-seed from [member seed_value].

@export var seed_value: int = 0
@export var size_name: StringName = &"medium"
@export var difficulty_name: StringName = &"standard"


## The seed composition draws from; distinct from the terrain's.
func composition_seed() -> int:
	return hash([seed_value, "composition"])
