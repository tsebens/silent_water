class_name HoloCutWall
extends MeshInstance3D
## The relief's cut edge: translucent side faces running from the terrain's height at each point of the
## outline down to the base plane (display y = 0), so the displayed area reads as a cut-out block with a
## cross-section at its edge. The mesh is in the owner's display space and uses the hologram material,
## so the contour bands carry onto it. See [HoloMap].

## Samples around the outline (finer than the clip outline, so the profile reads).
const SEGMENTS: int = 192
## The wall sits this fraction inside the outline, so the shader's clip test (x^2 + z^2 > 1) keeps it.
const INSET: float = 0.999

## Times the mesh has been rebuilt.
var rebuild_count: int = 0
var _key: Variant = null


## The wall for [param pts] (a closed loop of display-local XZ points). [param top_y] maps a point of the
## loop (display XZ) to the display height of the relief there. Vertex i sits on loop point i; the top
## vertices come first in each pair: (top_i, bottom_i).
static func build_mesh(pts: PackedVector2Array, top_y: Callable) -> ArrayMesh:
	var n: int = pts.size()
	var verts: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var idx: PackedInt32Array = PackedInt32Array()
	if n < 3:
		return ArrayMesh.new()
	for i: int in range(n):
		var p: Vector2 = pts[i]
		var prev: Vector2 = pts[(i + n - 1) % n]
		var next: Vector2 = pts[(i + 1) % n]
		var t: Vector2 = next - prev
		var out: Vector2 = Vector2(t.y, -t.x).normalized()
		var y: float = maxf(float(top_y.call(p)), 0.0)
		verts.append(Vector3(p.x, y, p.y))
		verts.append(Vector3(p.x, 0.0, p.y))
		normals.append(Vector3(out.x, 0.0, out.y))
		normals.append(Vector3(out.x, 0.0, out.y))
	for i: int in range(n):
		var j: int = (i + 1) % n
		var t0: int = i * 2
		var b0: int = t0 + 1
		var t1: int = j * 2
		var b1: int = t1 + 1
		idx.append_array([t0, b0, t1, t1, b0, b1])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Rebuilds the mesh when [param key] differs from the last one built (the view's centre, zoom and rotation);
## returns whether it did.
func sync(key: Variant, pts: PackedVector2Array, top_y: Callable) -> bool:
	if _key != null and key == _key:
		return false
	_key = key
	mesh = build_mesh(pts, top_y)
	rebuild_count += 1
	return true


## Forces the next [method sync] to rebuild.
func invalidate() -> void:
	_key = null
