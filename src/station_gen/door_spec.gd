class_name DoorSpec
extends Resource
## A door between two rooms of a [LayoutTemplate]. Kinds as in the facility program (asset_process.md, 10.2). Two
## rooms on the same level share a wall the door stands in; rooms on adjacent levels overlap in plan, joined by a
## stair (kind open) or a ladder (kind hatch).

const KINDS: Array[StringName] = [&"open", &"manual", &"powered", &"watertight", &"hatch"]

@export var a: StringName = &""
@export var b: StringName = &""
@export var kind: StringName = &"manual"
## Clear width (m). Every door takes a suited diver; doors on the carry route take a carried survivor
## ([constant LayoutGates.DOOR_SUITED_M], [constant LayoutGates.DOOR_CARRY_M]). Hatches are exempt.
@export var width_m: float = 1.2


## True when the door opens with the station dark.
func unpowered() -> bool:
	return kind != &"powered"


## True when a survivor can be carried through it: wide enough, and not a ladder.
func carries() -> bool:
	return kind != &"hatch" and width_m >= LayoutGates.DOOR_CARRY_M - 0.001
