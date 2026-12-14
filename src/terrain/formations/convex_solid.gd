class_name ConvexSolid
extends RefCounted
## Convex polygons and solids for the rock carve (M36.2, #2410), ported from `split` and `area` in
## `tools/cliff_spike/cliff4.py` and `clip` in `tools/rockgen/facet.py`.

const EPS: float = 1.0e-7
## Cut points nearer than this are one point.
const WELD_M: float = 1.0e-5


## One face of a solid: a polygon, counter-clockwise seen from outside, its outward normal, and whether it is a bevel.
class Face:
	extends RefCounted
	var pts: PackedVector3Array = PackedVector3Array()
	var n: Vector3 = Vector3.ZERO
	var bevel: bool = false
	## For a bevel (M36.4): the planes (normal, offset) of the face it was cut from and of the face beyond, which it
	## runs between. Zero when not known.
	var from_plane: Vector4 = Vector4.ZERO
	var to_plane: Vector4 = Vector4.ZERO

	static func make(p: PackedVector3Array, normal: Vector3, is_bevel: bool = false, from_pl: Vector4 = Vector4.ZERO,
			to_pl: Vector4 = Vector4.ZERO) -> Face:
		var f: Face = Face.new()
		f.pts = p
		f.n = normal
		f.bevel = is_bevel
		f.from_plane = from_pl
		f.to_plane = to_pl
		return f


## A convex polygon cut by the line n.x = h: [the part with n.x <= h, the part beyond]. Either may be empty.
static func split(p: PackedVector2Array, n: Vector2, h: float) -> Array[PackedVector2Array]:
	var m: int = p.size()
	var d: PackedFloat32Array = PackedFloat32Array()
	d.resize(m)
	var lo: bool = true
	var hi: bool = true
	for i: int in m:
		d[i] = p[i].dot(n) - h
		lo = lo and d[i] <= 1.0e-9
		hi = hi and d[i] >= -1.0e-9
	if lo:
		return [p, PackedVector2Array()]
	if hi:
		return [PackedVector2Array(), p]
	var a: PackedVector2Array = PackedVector2Array()
	var b: PackedVector2Array = PackedVector2Array()
	for i: int in m:
		var j: int = (i + 1) % m
		if d[i] <= 0.0:
			a.append(p[i])
		else:
			b.append(p[i])
		if (d[i] < 0.0) != (d[j] < 0.0) and absf(d[i] - d[j]) > 1.0e-12:
			var x: Vector2 = p[i] + (p[j] - p[i]) * (d[i] / (d[i] - d[j]))
			a.append(x)
			b.append(x)
	return [a, b]


## Signed area (positive counter-clockwise, u right and y up).
static func signed_area(p: PackedVector2Array) -> float:
	var s: float = 0.0
	var m: int = p.size()
	for i: int in m:
		var q: Vector2 = p[(i + 1) % m]
		s += p[i].x * q.y - p[i].y * q.x
	return 0.5 * s


static func area(p: PackedVector2Array) -> float:
	return absf(signed_area(p))


static func centroid(p: PackedVector2Array) -> Vector2:
	var c: Vector2 = Vector2.ZERO
	for q: Vector2 in p:
		c += q
	return c / maxf(p.size(), 1)


## The polygon counter-clockwise.
static func ccw(p: PackedVector2Array) -> PackedVector2Array:
	if signed_area(p) > 0.0:
		return p
	var r: PackedVector2Array = p.duplicate()
	r.reverse()
	return r


## [min u, max u, min y, max y].
static func box(p: PackedVector2Array) -> Vector4:
	var b: Vector4 = Vector4(INF, -INF, INF, -INF)
	for q: Vector2 in p:
		b.x = minf(b.x, q.x)
		b.y = maxf(b.y, q.x)
		b.z = minf(b.z, q.y)
		b.w = maxf(b.w, q.y)
	return b


## True if `q` lies inside or on the counter-clockwise convex polygon `p`.
static func contains(p: PackedVector2Array, q: Vector2) -> bool:
	var m: int = p.size()
	for i: int in m:
		var e: Vector2 = p[(i + 1) % m] - p[i]
		if e.x * (q.y - p[i].y) - e.y * (q.x - p[i].x) < 0.0:
			return false
	return true


## Too small or too thin to stand as a cell (the prototype's `thin`): under 0.8 m2, or under 0.22 m across.
static func thin(p: PackedVector2Array) -> bool:
	if area(p) < 0.8:
		return true
	var c: Vector2 = centroid(p)
	var sxx: float = 0.0
	var sxy: float = 0.0
	var syy: float = 0.0
	for q: Vector2 in p:
		var d: Vector2 = q - c
		sxx += d.x * d.x
		sxy += d.x * d.y
		syy += d.y * d.y
	var n: float = p.size()
	sxx /= n
	sxy /= n
	syy /= n
	var tr: float = sxx + syy
	var det: float = sxx * syy - sxy * sxy
	var lo: float = tr / 2.0 - sqrt(maxf(tr * tr / 4.0 - det, 0.0))
	return sqrt(maxf(lo, 0.0)) < 0.22


## True if the closed polygon turns left (or runs straight) at every vertex.
static func is_convex(p: PackedVector2Array) -> bool:
	var m: int = p.size()
	for i: int in m:
		var e1: Vector2 = p[(i + 1) % m] - p[i]
		var e2: Vector2 = p[(i + 2) % m] - p[(i + 1) % m]
		if e1.x * e2.y - e1.y * e2.x < -1.0e-9:
			return false
	return true


## The part of a convex solid with n.x <= h. The cut, if any, is a new face (a bevel if `bevel`, running from the plane
## `from_pl` to `to_pl`).
static func clip(faces: Array[Face], n: Vector3, h: float, bevel: bool = false, from_pl: Vector4 = Vector4.ZERO,
		to_pl: Vector4 = Vector4.ZERO) -> Array[Face]:
	var out: Array[Face] = []
	var cut: PackedVector3Array = PackedVector3Array()
	for f: Face in faces:
		var p: PackedVector3Array = f.pts
		var m: int = p.size()
		var d: PackedFloat32Array = PackedFloat32Array()
		d.resize(m)
		var inside: bool = true
		var outside: bool = true
		for i: int in m:
			d[i] = p[i].dot(n) - h
			inside = inside and d[i] <= EPS
			outside = outside and d[i] >= -EPS
		if inside:
			out.append(f)
			continue
		if outside:
			continue
		var np: PackedVector3Array = PackedVector3Array()
		for i: int in m:
			var j: int = (i + 1) % m
			if d[i] <= EPS:
				np.append(p[i])
			if (d[i] < -EPS and d[j] > EPS) or (d[i] > EPS and d[j] < -EPS):
				var x: Vector3 = p[i] + (p[j] - p[i]) * (d[i] / (d[i] - d[j]))
				np.append(x)
				cut.append(x)
		if np.size() >= 3:
			out.append(Face.make(np, f.n, f.bevel, f.from_plane, f.to_plane))
	if cut.size() >= 3:
		var mid: Vector3 = Vector3.ZERO
		for q: Vector3 in cut:
			mid += q
		mid /= cut.size()
		var u: Vector3 = n.cross(Vector3(1, 0, 0) if absf(n.x) < 0.9 else Vector3(0, 1, 0)).normalized()
		var v: Vector3 = n.cross(u)
		var order: Array = []
		for k: int in cut.size():
			var w: Vector3 = cut[k] - mid
			order.append([atan2(w.dot(v), w.dot(u)), k])
		order.sort_custom(func(a: Array, b: Array) -> bool:
			return (a[0] as float) < (b[0] as float) or ((a[0] as float) == (b[0] as float) and (a[1] as int) < (b[1] as int)))
		var keep: PackedVector3Array = PackedVector3Array([cut[order[0][1] as int]])
		for k: int in range(1, order.size()):
			var q: Vector3 = cut[order[k][1] as int]
			if q.distance_to(keep[keep.size() - 1]) > WELD_M:
				keep.append(q)
		if keep.size() > 3 and keep[0].distance_to(keep[keep.size() - 1]) < WELD_M:
			keep.resize(keep.size() - 1)
		if keep.size() >= 3:
			out.append(Face.make(keep, n, bevel, from_pl, to_pl))
	return out
