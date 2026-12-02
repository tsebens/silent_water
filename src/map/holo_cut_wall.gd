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
	var uvs: PackedVector2Array = PackedVector2Array()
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
		uvs.append(Vector2(y, 0.0))
		uvs.append(Vector2(y, 0.0))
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
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## The outline of the side faces: [param display_pts] (the display outline, a convex loop) clipped to
## [param map_poly] (the map's bounds mapped into display space, a convex loop). It follows the display outline
## where terrain continues past it and the map's edge where the map ends inside the display, and equals the
## display outline when the map covers all of it. Map-edge runs longer than [param max_len] are subdivided so
## the wall's profile reads. Empty when the two do not overlap.
static func side_outline(display_pts: PackedVector2Array, map_poly: PackedVector2Array, max_len: float) -> PackedVector2Array:
	if map_poly.size() < 3:
		return display_pts
	var sign_f: float = 1.0 if _signed_area(map_poly) >= 0.0 else -1.0
	var out: PackedVector2Array = display_pts
	for k: int in range(map_poly.size()):
		var a: Vector2 = map_poly[k]
		var b: Vector2 = map_poly[(k + 1) % map_poly.size()]
		var input: PackedVector2Array = out
		out = PackedVector2Array()
		var m: int = input.size()
		for i: int in range(m):
			var cur: Vector2 = input[i]
			var prev: Vector2 = input[(i + m - 1) % m]
			var cur_in: bool = sign_f * (b - a).cross(cur - a) >= 0.0
			var prev_in: bool = sign_f * (b - a).cross(prev - a) >= 0.0
			if cur_in != prev_in:
				var dp: float = (b - a).cross(prev - a)
				var dc: float = (b - a).cross(cur - a)
				out.append(prev.lerp(cur, dp / (dp - dc)))
			if cur_in:
				out.append(cur)
		if out.size() < 3:
			return PackedVector2Array()
	if max_len <= 0.0:
		return out
	var dense: PackedVector2Array = PackedVector2Array()
	for i: int in range(out.size()):
		var p: Vector2 = out[i]
		var q: Vector2 = out[(i + 1) % out.size()]
		var parts: int = maxi(1, ceili(p.distance_to(q) / max_len))
		for s: int in range(parts):
			dense.append(p.lerp(q, float(s) / float(parts)))
	return dense


static func _signed_area(poly: PackedVector2Array) -> float:
	var a: float = 0.0
	for i: int in range(poly.size()):
		a += poly[i].cross(poly[(i + 1) % poly.size()])
	return a * 0.5


## Whether [method sync] with [param key] would do nothing.
func is_current(key: Variant) -> bool:
	return _key != null and key == _key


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
