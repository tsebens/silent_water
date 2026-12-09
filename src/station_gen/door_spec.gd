class_name DoorSpec
extends Resource
## A door between two rooms of a [LayoutTemplate]. Kinds as in the facility program (asset_process.md, 10.2).

const KINDS: Array[StringName] = [&"open", &"manual", &"powered", &"watertight", &"hatch"]

@export var a: StringName = &""
@export var b: StringName = &""
@export var kind: StringName = &"manual"
