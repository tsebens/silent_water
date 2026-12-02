class_name EdgeMarker
extends RefCounted
## Where a pin sits on a hologram: at its own spot when that is inside the
## display outline, else on the outline's edge along the line from the centre
## to it (see [HoloMap]). Pure geometry, in the display's local XZ plane.


## Whether [param p] (display-local XZ, centre at the origin) is inside the outline: an ellipse of
## [param rx] x [param rz], with its back cut flat at [param flat_z] (normalised to [param rz]) when [param d] is set.
static func is_inside(rx: float, rz: float, d: bool, flat_z: float, p: Vector2) -> bool:
	if rx <= 0.0 or rz <= 0.0:
		return false
	if (p.x / rx) * (p.x / rx) + (p.y / rz) * (p.y / rz) > 1.0:
		return false
	return not (d and p.y < flat_z * rz)


## Where the ray from the centre through [param p] leaves the outline.
static func crossing(rx: float, rz: float, d: bool, flat_z: float, p: Vector2) -> Vector2:
	var dir: Vector2 = p.normalized()
	if dir == Vector2.ZERO or rx <= 0.0 or rz <= 0.0:
		return Vector2.ZERO
	var t: float = 1.0 / sqrt((dir.x / rx) * (dir.x / rx) + (dir.y / rz) * (dir.y / rz))
	if d and dir.y < 0.0:
		t = minf(t, flat_z * rz / dir.y)
	return dir * t


## Placement of a display-local point [param p]: [code]inside[/code] (bool), [code]pos[/code] (Vector2: [param p] itself
## when inside, else the outline crossing plus [param offset] along the ray) and [code]dir[/code] (outward unit vector,
## zero at the centre).
static func place(rx: float, rz: float, d: bool, flat_z: float, p: Vector2, offset: float) -> Dictionary:
	if is_inside(rx, rz, d, flat_z, p):
		return {"inside": true, "pos": p, "dir": p.normalized()}
	var dir: Vector2 = p.normalized()
	return {"inside": false, "pos": crossing(rx, rz, d, flat_z, p) + dir * offset, "dir": dir}


## A flat dart (chevron) lying in XZ, its point toward -Z, [param length] long and [param width] across, two-sided.
static func chevron_mesh(length: float, width: float) -> Mesh:
	var tip: Vector3 = Vector3(0, 0, -length * 0.5)
	var right: Vector3 = Vector3(width * 0.5, 0, length * 0.5)
	var notch: Vector3 = Vector3(0, 0, length * 0.1)
	var left: Vector3 = Vector3(-width * 0.5, 0, length * 0.5)
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for tri: Array in [[tip, right, notch], [tip, notch, left]]:
		for i: int in [0, 1, 2, 2, 1, 0]:
			st.add_vertex(tri[i] as Vector3)
	return st.commit()
