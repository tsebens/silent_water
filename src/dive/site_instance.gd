class_name SiteInstance
extends Resource
## One site in a composed dive: an instance of a [SiteType] with the state flags it rolled.

@export var instance_id: StringName = &""
@export var type_id: StringName = &""
## State flags set for this instance (e.g. &"power_off").
@export var states: Array[StringName] = []
