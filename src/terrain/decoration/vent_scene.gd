class_name VentScene
extends Node3D
## The root of a vent scene under assets/decorations/vents/ (#1305): one generated shape (the GLB child "Model") with
## the vent material on every mesh, on the world light layer, and for an active chimney one [VentPlume]. The staining
## range comes from the shape's own bounds, so it sits near the top of any size of shape.


func _enter_tree() -> void:
	WorldRoleMaterial.mark_world(self)
	_dress(self)
	var plume: VentPlume = get_node_or_null(^"Plume") as VentPlume
	if plume != null:
		plume.position = _highest_point(self)


func _dress(n: Node) -> void:
	var mi: MeshInstance3D = n as MeshInstance3D
	if mi != null and mi.mesh != null:
		mi.material_override = VentMaterial.shared()
		var box: AABB = mi.mesh.get_aabb()
		VentMaterial.set_range(mi, box.position.y, box.end.y)
	for c: Node in n.get_children():
		_dress(c)


## The highest vertex of the shape in this node's space: where the tallest chimney's mouth is, so the plume starts there.
func _highest_point(n: Node) -> Vector3:
	var best: Vector3 = Vector3.ZERO
	var mi: MeshInstance3D = n as MeshInstance3D
	if mi != null and mi.mesh != null:
		for s: int in range(mi.mesh.get_surface_count()):
			var verts: PackedVector3Array = mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
			for v: Vector3 in verts:
				if v.y > best.y:
					best = v
	for c: Node in n.get_children():
		var p: Vector3 = _highest_point(c)
		if p.y > best.y:
			best = p
	return best
