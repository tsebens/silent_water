@tool
class_name HardSuitTripo
extends Node3D
## A Tripo-route suit (the hard suit, #2276, and the dive suit, #2285): a rigged image-to-3D model whose every part draws with one
## [MaskedRoleMaterial], so its colours and finish come from palette roles rather than a painted texture.

## The crew band's class in the material's roles.
const BAND_CLASS: int = MaskedRoleMaterial.Class.IDENTITY

## The material every part of the suit draws with.
@export var material: MaskedRoleMaterial:
	set(v):
		material = v
		_apply()


func _ready() -> void:
	_apply()


## Gives this suit its own copy of the material with the band of crew slot `slot` (1 to 4).
func set_crew_slot(slot: int) -> void:
	if material == null:
		return
	var own: MaskedRoleMaterial = material.duplicate() as MaskedRoleMaterial
	var roles: Array[StringName] = own.roles.duplicate()
	if roles.size() > BAND_CLASS:
		roles[BAND_CLASS] = StringName("crew_band_%d" % clampi(slot, 1, 4))
	own.roles = roles
	material = own


func _apply() -> void:
	if not is_inside_tree():
		return
	for n: Node in find_children("*", "MeshInstance3D", true, false):
		(n as MeshInstance3D).material_override = material
