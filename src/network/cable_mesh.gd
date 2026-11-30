class_name CableMesh
extends RefCounted
## Geometry of a seabed cable: a polyline resampled to a fixed step, seated into the ground, and swept into a
## low-poly tube. Static helpers; [NetworkSite] owns the nodes.


## [param line] resampled so no two consecutive points are more than [param step] apart (x and z are interpolated,
## y is left as the route's; the caller seats every sample on the ground). Keeps the first and last point.
static func resample(line: PackedVector3Array, step: float) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	if line.is_empty():
		return out
	out.append(line[0])
	for i: int in range(1, line.size()):
		var a: Vector3 = line[i - 1]
		var b: Vector3 = line[i]
		var d: float = Vector2(b.x - a.x, b.z - a.z).length()
		var n: int = maxi(int(ceil(d / maxf(step, 0.01))), 1)
		for k: int in range(1, n + 1):
			out.append(a.lerp(b, float(k) / n))
	return out


## Swept tube along [param pts] (centre line), [param sides] around, [param radius] wide. Smooth normals.
static func tube(pts: PackedVector3Array, radius: float, sides: int) -> ArrayMesh:
	var m: ArrayMesh = ArrayMesh.new()
	if pts.size() < 2:
		return m
	var verts: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var indices: PackedInt32Array = PackedInt32Array()
	for i: int in pts.size():
		var a: Vector3 = pts[maxi(i - 1, 0)]
		var b: Vector3 = pts[mini(i + 1, pts.size() - 1)]
		var t: Vector3 = (b - a).normalized()
		if t.length_squared() < 0.5:
			t = Vector3.RIGHT
		var side: Vector3 = t.cross(Vector3.UP)
		if side.length_squared() < 0.0001:
			side = Vector3.RIGHT
		side = side.normalized()
		var up: Vector3 = side.cross(t).normalized()
		for s: int in sides:
			var ang: float = TAU * s / sides
			var n: Vector3 = side * cos(ang) + up * sin(ang)
			verts.append(pts[i] + n * radius)
			normals.append(n)
	for i: int in range(pts.size() - 1):
		for s: int in sides:
			var a: int = i * sides + s
			var b: int = i * sides + (s + 1) % sides
			var c: int = a + sides
			var d: int = b + sides
			indices.append_array([a, c, b, b, c, d])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m
