class_name CableMesh
extends RefCounted
## Geometry of a seabed cable: a polyline resampled to a fixed step, swept into a round tube with UVs, and the armour
## bands clamped along it. Static helpers; [NetworkSite] owns the nodes.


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


## Indices of the samples of [param pts] worth drawing: the first and last always, and any that stands more than
## [param tolerance] off the straight line from the last one kept to the next sample.
static func simplify(pts: PackedVector3Array, tolerance: float) -> PackedInt32Array:
	var keep: PackedInt32Array = PackedInt32Array()
	if pts.is_empty():
		return keep
	keep.append(0)
	var anchor: int = 0
	for i: int in range(2, pts.size()):
		var a: Vector3 = pts[anchor]
		var b: Vector3 = pts[i]
		var ab: Vector3 = b - a
		var len2: float = ab.length_squared()
		for k: int in range(anchor + 1, i):
			var off: Vector3 = pts[k] - a
			var t: float = clampf(off.dot(ab) / len2, 0.0, 1.0) if len2 > 0.0 else 0.0
			if (off - ab * t).length() > tolerance:
				anchor = i - 1
				keep.append(anchor)
				break
	if pts.size() > 1:
		keep.append(pts.size() - 1)
	return keep


## The frame of the cross-section at sample [param i] of [param pts]: x to the side, y up across the cable, z along it.
static func frame_at(pts: PackedVector3Array, i: int) -> Basis:
	var a: Vector3 = pts[maxi(i - 1, 0)]
	var b: Vector3 = pts[mini(i + 1, pts.size() - 1)]
	var t: Vector3 = (b - a).normalized()
	if t.length_squared() < 0.5:
		t = Vector3.RIGHT
	var side: Vector3 = t.cross(Vector3.UP)
	if side.length_squared() < 0.0001:
		side = Vector3.RIGHT
	side = side.normalized()
	return Basis(side, side.cross(t).normalized(), t)


## Swept tube along [param pts] (centre line), [param sides] around, [param radius] wide. Smooth normals. UV: x once
## around the cable, y the distance along it in metres from [param v0] (so a texture runs unbroken across pieces).
## [param cap_start] and [param cap_end] close the cut ends with a flat disc.
static func tube(pts: PackedVector3Array, radius: float, sides: int, v0: float = 0.0, cap_start: bool = false,
		cap_end: bool = false) -> ArrayMesh:
	var m: ArrayMesh = ArrayMesh.new()
	if pts.size() < 2:
		return m
	var verts: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var uvs: PackedVector2Array = PackedVector2Array()
	var indices: PackedInt32Array = PackedInt32Array()
	var row: int = sides + 1  # the seam vertex is doubled so the UV wraps cleanly
	var along: float = v0
	for i: int in pts.size():
		if i > 0:
			along += pts[i].distance_to(pts[i - 1])
		var f: Basis = frame_at(pts, i)
		for s: int in row:
			var ang: float = TAU * s / sides
			var n: Vector3 = f.x * cos(ang) + f.y * sin(ang)
			verts.append(pts[i] + n * radius)
			normals.append(n)
			uvs.append(Vector2(float(s) / sides, along))
	for i: int in range(pts.size() - 1):
		for s: int in sides:
			var a: int = i * row + s
			var b: int = a + 1
			var c: int = a + row
			var d: int = b + row
			indices.append_array([a, b, c, b, d, c])  # clockwise seen from outside: Godot's front face
	for e: int in 2:
		if not (cap_start if e == 0 else cap_end):
			continue
		var i: int = 0 if e == 0 else pts.size() - 1
		var f: Basis = frame_at(pts, i)
		var out_n: Vector3 = -f.z if e == 0 else f.z
		var base: int = verts.size()
		verts.append(pts[i])
		normals.append(out_n)
		uvs.append(Vector2(0.5, 0.5))
		for s: int in sides:
			var ang: float = TAU * s / sides
			verts.append(pts[i] + (f.x * cos(ang) + f.y * sin(ang)) * radius)
			normals.append(out_n)
			uvs.append(Vector2(0.5 + 0.5 * cos(ang), 0.5 + 0.5 * sin(ang)))
		for s: int in sides:
			var p: int = base + 1 + s
			var q: int = base + 1 + (s + 1) % sides
			indices.append_array([base, q, p] if e == 0 else [base, p, q])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m


## An armour band: a collar along +z, centred on the origin, [param radius] wide and [param length] long, with
## chamfered shoulders down to [param cable_radius]. Flat-shaded faces so the clamp reads as a machined part.
static func band(cable_radius: float, radius: float, length: float, sides: int) -> ArrayMesh:
	var m: ArrayMesh = ArrayMesh.new()
	var half: float = length * 0.5
	var chamfer: float = minf(radius - cable_radius, half * 0.5)
	var rings: Array[Vector2] = [Vector2(cable_radius, -half), Vector2(radius, -half + chamfer),
			Vector2(radius, half - chamfer), Vector2(cable_radius, half)]  # (radius, z)
	var verts: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	for k: int in rings.size() - 1:
		var r0: Vector2 = rings[k]
		var r1: Vector2 = rings[k + 1]
		var slope: Vector2 = Vector2(r1.y - r0.y, r0.x - r1.x).normalized()  # (radial, axial) part of the normal
		for s: int in sides:
			var a0: float = TAU * s / sides
			var a1: float = TAU * (s + 1) / sides
			var d0: Vector3 = Vector3(cos(a0), sin(a0), 0.0)
			var d1: Vector3 = Vector3(cos(a1), sin(a1), 0.0)
			var quad: Array[Vector3] = [d0 * r0.x + Vector3(0, 0, r0.y), d0 * r1.x + Vector3(0, 0, r1.y),
					d1 * r0.x + Vector3(0, 0, r0.y), d1 * r1.x + Vector3(0, 0, r1.y)]
			var quad_n: Array[Vector3] = [d0 * slope.x + Vector3(0, 0, slope.y), d1 * slope.x + Vector3(0, 0, slope.y)]
			for idx: int in [0, 1, 2, 2, 1, 3]:
				verts.append(quad[idx])
				normals.append(quad_n[0] if idx < 2 else quad_n[1])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m


## Transforms of the bands on the stretch [param first]..[param last] of a cable: one wherever the distance along the
## whole cable ([param lengths], cumulative per sample) passes a multiple of [param spacing], so bands neither bunch
## nor gap where two pieces meet. A band on the last sample belongs to the next piece.
static func band_transforms(pts: PackedVector3Array, lengths: PackedFloat32Array, first: int, last: int,
		spacing: float) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	if spacing <= 0.0:
		return out
	for i: int in range(first, last):
		var l0: float = lengths[i]
		var l1: float = lengths[i + 1]
		if l1 - l0 < 1.0e-6:
			continue
		var k: int = int(ceil(l0 / spacing - 1.0e-6))
		while k * spacing < l1 - 1.0e-6:
			if k > 0:
				var t: float = (k * spacing - l0) / (l1 - l0)
				var z: Vector3 = (pts[i + 1] - pts[i]).normalized()
				var x: Vector3 = Vector3.UP.cross(z)
				x = Vector3.RIGHT if x.length_squared() < 0.0001 else x.normalized()
				out.append(Transform3D(Basis(x, z.cross(x).normalized(), z), pts[i].lerp(pts[i + 1], t)))
			k += 1
	return out
