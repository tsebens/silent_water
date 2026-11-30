class_name ViewTargets
extends Resource
## The written view targets, loaded from assets/biota/view_targets.tres, plus how a census reads them.

const DEFAULT_PATH: String = "res://assets/biota/view_targets.tres"

## How far (m) the census looks from a sample point. Fog allows 400 m; entries are also held to their own draw radius.
@export var view_distance_m: float = 100.0
@export var targets: Array[ViewTarget] = []
