@tool
class_name SurfaceMaterialMap
extends Node3D
## Gives an imported model's surfaces materials by the names its GLB gave them (#2373): every MeshInstance3D below
## this node whose surface material is named a key of `materials` gets that value as its surface override. For
## models from the kiln route (the power plant's building), whose GLB carries placeholder materials; cadkit's assets
## get theirs on import.

@export var materials: Dictionary[StringName, Material] = {}:
	set(value):
		materials = value
		if is_inside_tree():
			apply()


func _ready() -> void:
	apply()


func apply() -> void:
	for node: Node in find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh == null:
			continue
		for i: int in mi.mesh.get_surface_count():
			var src: Material = mi.mesh.surface_get_material(i)
			if src == null:
				continue
			var key: StringName = StringName(src.resource_name)
			if materials.has(key):
				mi.set_surface_override_material(i, materials[key])
