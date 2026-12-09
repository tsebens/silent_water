class_name LinkRequirement
extends Resource
## A tunnel a station class wants between two kinds of structure ([StationRecipeRules]).

@export var a: StringName = &"habitat"
@export var b: StringName = &"lab"
## An optional link is dropped when it cannot be routed within its limit (the reactor's).
@export var required: bool = true
## Longest tunnel allowed (m).
@export var max_length_m: float = 60.0
