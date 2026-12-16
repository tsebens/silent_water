class_name RockBoxes
extends RefCounted
## A debug view of the draped route (spike #2484): each straight piece of a formation's face drawn as the box the carve
## fills, mapped onto the land as the blocks are (bent along the guide, on the piece's own base line, its top falling
## back behind the brow), in place of the carved blocks, so how the boxes fit the terrain can be seen on its own.
## Turned on by [member RockCarveStyle.boxes] (the rules' [member RockFormationRules.drape_boxes]).
##
## Each box is one of three swatches in turn along the face, so neighbours always differ.

## The box colours, in turn by piece.
const SWATCHES: Array[StringName] = [&"light_warn", &"life_magenta", &"light_ok"]
## Spacing of the box's cross-sections along u, metres.
const STEP_M: float = 2.0


## The boxes of the pieces of `cs` within [u0, u1), about `origin`, into `out` (a new one when null).
static func mesh(cs: RockCarve.Cells, u0: float, u1: float, origin: Vector3,
		out: RockMesh.Arrays = null) -> RockMesh.Arrays:
	if out == null:
		out = RockMesh.Arrays.new()
	var plan: RockCarvePlan = cs.plan
	var ns: int = plan.seg_lo.size()
	if ns == 0 or cs.back_v.is_empty():
		return out
	var pal: Palette = Palette.main()
	for sid: int in ns:
		var ua: float = plan.seg_lo[sid]
		var ub: float = plan.seg_lo[sid + 1] if sid + 1 < ns else plan.u_hi
		var a: float = maxf(ua, u0)
		var b: float = minf(ub, u1)
		if b <= a:
			continue
		var col: Color = pal.color(SWATCHES[sid % SWATCHES.size()])
		var us: PackedFloat32Array = PackedFloat32Array()
		var steps: int = maxi(1, ceili((b - a) / STEP_M))
		for k: int in steps + 1:
			us.append(a + (b - a) * float(k) / steps)
		var rings: Array[PackedVector3Array] = []
		for u: float in us:
			rings.append(_ring(plan, cs, sid, u, origin))
		for k: int in rings.size() - 1:
			var r0: PackedVector3Array = rings[k]
			var r1: PackedVector3Array = rings[k + 1]
			var c: Vector3 = _mean(r0).lerp(_mean(r1), 0.5)
			for j: int in r0.size():
				var jn: int = (j + 1) % r0.size()
				_quad(out, [r0[j], r0[jn], r1[jn], r1[j]], c, col)
		if is_equal_approx(a, ua):  # the piece's own ends, not where a stretch cuts it
			_cap(out, rings[0], col)
		if is_equal_approx(b, ub):
			_cap(out, rings[rings.size() - 1], col)
	return out


## The boxes' material: their vertex colours unshaded and out of the fog, so the water's light (which takes the red
## out within metres of depth) does not turn them blue; each face is shaded by its slope instead ([method _tri]).
static func material() -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.disable_fog = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


## The box's cross-section at u, about `origin`: its face (front), the brow, its back, top and bottom, through the
## drape's mapping to the world.
static func _ring(plan: RockCarvePlan, cs: RockCarve.Cells, sid: int, u: float, origin: Vector3) -> PackedVector3Array:
	var vf: float = plan.wall(u)
	var vk: float = minf(plan.ip(u, cs.back_v), vf - 0.5)
	var vb: float = clampf(plan.ip(u, cs.brow_v), vk, vf)
	var top: float = plan.top_line(sid, u)
	var bot: float = minf(plan.ip(u, plan.bot_slab), top - 1.0)
	var r: PackedVector3Array = PackedVector3Array()
	for p: Vector2 in [Vector2(vf, bot), Vector2(vf, top), Vector2(vb, top), Vector2(vk, top), Vector2(vk, bot),
			Vector2(vb, bot)]:
		r.append(plan.world(u, p.y - RockCarve.drop(plan, u, p.x), p.x, sid) - origin)
	return r


static func _mean(r: PackedVector3Array) -> Vector3:
	var c: Vector3 = Vector3.ZERO
	for x: Vector3 in r:
		c += x
	return c / maxf(float(r.size()), 1.0)


## One flat quad (two triangles) facing away from `inside`.
static func _quad(out: RockMesh.Arrays, q: Array, inside: Vector3, col: Color) -> void:
	var p: Array[Vector3] = [q[0] as Vector3, q[1] as Vector3, q[2] as Vector3, q[3] as Vector3]
	var n: Vector3 = (p[2] - p[0]).cross(p[3] - p[1])
	if n.length() < 1.0e-8:
		return
	n = n.normalized()
	var mid: Vector3 = (p[0] + p[1] + p[2] + p[3]) * 0.25
	if n.dot(mid - inside) < 0.0:
		n = -n
		p.reverse()
	_tri(out, p[0], p[1], p[2], n, col)
	_tri(out, p[0], p[2], p[3], n, col)


## A piece's end: its cross-section as a fan.
static func _cap(out: RockMesh.Arrays, r: PackedVector3Array, col: Color) -> void:
	var c: Vector3 = _mean(r)
	var n: Vector3 = Vector3.ZERO
	for j: int in r.size():
		n += (r[j] - c).cross(r[(j + 1) % r.size()] - c)
	if n.length() < 1.0e-8:
		return
	n = n.normalized()
	for j: int in r.size():
		_tri(out, c, r[j], r[(j + 1) % r.size()], n, col)


## The light the faces are shaded by: tops brightest, faces turned from it darker, so the folds read unlit.
const SHADE_FROM: Vector3 = Vector3(0.35, 1.0, 0.25)


## A triangle wound counter-clockwise about `n` as Godot draws front faces (clockwise seen from the front).
static func _tri(out: RockMesh.Arrays, a: Vector3, b: Vector3, c: Vector3, n: Vector3, col: Color) -> void:
	var lit: Color = col * (0.55 + 0.45 * maxf(n.dot(SHADE_FROM.normalized()), 0.0))
	lit.a = col.a
	if (b - a).cross(c - a).dot(n) > 0.0:
		var t: Vector3 = b
		b = c
		c = t
	for x: Vector3 in [a, b, c]:
		out.vertex.append(x)
		out.normal.append(n)
		out.uv.append(Vector2.ZERO)
		out.uv2.append(Vector2.ZERO)
		out.color.append(lit)
		out.custom0.append_array(PackedFloat32Array([0.0, 0.0, 0.0, 0.0]))
		out.index.append(out.vertex.size() - 1)
	out.faces += 1
