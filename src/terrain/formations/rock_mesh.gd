class_name RockMesh
extends RefCounted
## A formation's carved blocks as a mesh with its own surface data (M36.4, #2412), in place of baked maps. Faces are flat,
## each with its own vertices; bevels stay in the mesh. Per vertex:
## - UV: the bedding frame, (u along the guide, y up from its base) in metres, so grain follows the beds round a bend.
## - UV2: on a bevel, (along its edge in metres, across it from the face it was cut from (0) to the face beyond (1));
##   (0, 0) elsewhere.
## - COLOR: r edge wear (on bevels), g crevice, b the block's seed, a crack cell size / 32 m: the layout of the decoration
##   rocks (`rock.gdshader`), so either shader reads it.
## - CUSTOM0 (RGBA float): x occlusion (0 open, 1 shut in), y recess in metres,
##   z height over the seabed in metres, w the set-back from the wall's line in metres (negative behind it). Recess is
##   how far behind its own cell's face a point lies ([method surface]).
## Faces lying wholly under the seabed are left out, and so are blocks that neither reach the seabed nor touch one that
## does (the prototype's `mesh` and `grounded`, `tools/cliff_spike/cliff4.py`). The rock shader for formations is
## `rock_formation.gdshader`; its look is tuned by hand (a look pass), not here.

## A face this far wholly under the seabed is left out.
const BURIED_M: float = 0.3
## A block reaches the seabed when one of its corners is within this of it.
const HELD_M: float = 0.1
## Blocks whose boxes come within this of each other touch.
const TOUCH_M: float = 0.3
## Bins for finding touching blocks.
const TOUCH_BIN_M: float = 12.0
## How far past a cell's edges its neighbours are looked for, in metres along and up the frame.
const NEAR_M: float = 1.0
## Recess over which a crevice comes in fully.
const CREVICE_FULL_M: float = 3.0
## Rock standing out over a point by this much shelters it fully.
const OVERHANG_FULL_M: float = 2.0
## How far up an overhang is looked for.
const OVERHANG_UP: PackedFloat32Array = [1.0, 2.5, 5.0]
## Height over the seabed under which the ground shuts a face in.
const SEABED_SHADE_M: float = 4.0
## The directions (along, up) a cell's neighbours are looked for in.
const NEAR: PackedVector2Array = [Vector2(0, 0), Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1),
		Vector2(0.7, 0.7), Vector2(-0.7, 0.7), Vector2(0.7, -0.7), Vector2(-0.7, -0.7)]
const CRACK_SCALE_M: float = 32.0
## Triangles smaller than this are left out.
const SLIVER_M2: float = 1.0e-5
## Under this a triangle whose facing strays from its face's is rounding noise too, and is left out.
const NOISE_M2: float = 1.0e-3
## What the seabed stands at where there is none (no ground given).
const NO_GROUND: float = -1.0e6
## The seabed is sampled once on a grid this fine under the blocks, then interpolated.
const GROUND_STEP_M: float = 1.0


## The seabed under a set of blocks, sampled once on a [constant GROUND_STEP_M] grid.
class Patch:
	extends RefCounted
	var x0: float = 0.0
	var z0: float = 0.0
	var nx: int = 0
	var nz: int = 0
	var data: PackedFloat32Array = PackedFloat32Array()

	static func make(blocks: Array[RockCarve.Block], ground: Callable) -> Patch:
		var p: Patch = Patch.new()
		var lo: Vector2 = Vector2(INF, INF)
		var hi: Vector2 = -lo
		for b: RockCarve.Block in blocks:
			for f: RockCarve.RockFace in b.faces:
				for w: Vector3 in f.world:
					lo = lo.min(Vector2(w.x, w.z))
					hi = hi.max(Vector2(w.x, w.z))
		if lo.x > hi.x:
			return p
		p.x0 = floorf(lo.x) - GROUND_STEP_M
		p.z0 = floorf(lo.y) - GROUND_STEP_M
		p.nx = ceili((hi.x - p.x0) / GROUND_STEP_M) + 2
		p.nz = ceili((hi.y - p.z0) / GROUND_STEP_M) + 2
		p.data.resize(p.nx * p.nz)
		for j: int in p.nz:
			for i: int in p.nx:
				p.data[j * p.nx + i] = ground.call(p.x0 + i * GROUND_STEP_M, p.z0 + j * GROUND_STEP_M) as float
		return p

	func at(x: float, z: float) -> float:
		var fx: float = clampf((x - x0) / GROUND_STEP_M, 0.0, nx - 1.001)
		var fz: float = clampf((z - z0) / GROUND_STEP_M, 0.0, nz - 1.001)
		var i: int = int(fx)
		var j: int = int(fz)
		var tx: float = fx - i
		var tz: float = fz - j
		var k: int = j * nx + i
		var a: float = lerpf(data[k], data[k + 1], tx)
		var b: float = lerpf(data[k + nx], data[k + nx + 1], tx)
		return lerpf(a, b, tz)


## The mesh's arrays, before they are an ArrayMesh (for tests and for building off the main thread).
class Arrays:
	extends RefCounted
	var vertex: PackedVector3Array = PackedVector3Array()
	var normal: PackedVector3Array = PackedVector3Array()
	var uv: PackedVector2Array = PackedVector2Array()
	var uv2: PackedVector2Array = PackedVector2Array()
	var color: PackedColorArray = PackedColorArray()
	var custom0: PackedFloat32Array = PackedFloat32Array()
	var index: PackedInt32Array = PackedInt32Array()
	## Faces kept and faces left out (buried, or of a block left hanging).
	var faces: int = 0
	var buried: int = 0
	var hanging_blocks: int = 0

	func is_empty() -> bool:
		return index.is_empty()

	## One surface, its CUSTOM0 as RGBA floats. Null when empty.
	func to_mesh() -> ArrayMesh:
		if is_empty():
			return null
		var a: Array = []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = vertex
		a[Mesh.ARRAY_NORMAL] = normal
		a[Mesh.ARRAY_TEX_UV] = uv
		a[Mesh.ARRAY_TEX_UV2] = uv2
		a[Mesh.ARRAY_COLOR] = color
		a[Mesh.ARRAY_CUSTOM0] = custom0
		a[Mesh.ARRAY_INDEX] = index
		var m: ArrayMesh = ArrayMesh.new()
		var fmt: int = Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, fmt)
		return m


## The mesh of `blocks` (cells of `cs`), with vertices about `origin`. `ground` gives the seabed at (x, z) (the cut
## ground, as [method RockCut.Field.height_at] gives it), read once per metre under the blocks; an invalid Callable means
## none, and nothing is culled.
static func build(cs: RockCarve.Cells, blocks: Array[RockCarve.Block], ground: Callable,
		origin: Vector3 = Vector3.ZERO) -> Arrays:
	var out: Arrays = Arrays.new()
	var has_ground: bool = ground.is_valid()
	var kept: Array[RockCarve.Block] = blocks
	var patch: Patch = null  # held here: the Callable alone does not keep it alive
	if has_ground:
		patch = Patch.make(blocks, ground)
		ground = patch.at
		kept = grounded(blocks, ground)
		out.hanging_blocks = _built(blocks) - _built(kept)
	var plan: RockCarvePlan = cs.plan
	var memo: Dictionary = {}
	for b: RockCarve.Block in kept:
		var plate: bool = b.cell < 0  # a cap plate on the draped box (RockPlates, #2484): no cell of the face
		var seed_f: float = float(posmod(hash([plan.seed_value, &"rock_seed", b.cell]), 1000)) / 999.0
		var crack: float = 1.0 if plate else clampf(sqrt(ConvexSolid.area(cs.list[b.cell].p)) / CRACK_SCALE_M, 0.0, 1.0)
		var sk: float = 0.0 if plate else sink(cs, b.cell, memo)
		var r: RandomNumberGenerator = RandomNumberGenerator.new()
		r.seed = hash([plan.seed_value, &"rock_wear", b.cell])
		for f: RockCarve.RockFace in b.faces:
			var n: int = f.world.size()
			if n < 3:
				continue
			var hs: PackedFloat32Array = PackedFloat32Array()
			hs.resize(n)
			var buried: bool = has_ground
			for k: int in n:
				var w: Vector3 = f.world[k]
				hs[k] = w.y - (ground.call(w.x, w.z) as float) if has_ground else -NO_GROUND
				buried = buried and hs[k] < -BURIED_M
			if buried:
				out.buried += 1
				continue
			out.faces += 1
			var wear: float = r.randf_range(0.55, 1.0) if f.bevel else 0.0
			var base: int = out.vertex.size()
			for k: int in n:
				var fr: Vector3 = f.frame[k]
				var s: Vector4 = Vector4.ZERO if plate else surface(cs, b.cell, fr, f.normal, hs[k], sk, memo)
				out.vertex.append(f.world[k] - origin)
				out.normal.append(f.normal)
				out.uv.append(Vector2(fr.x, fr.y))
				out.uv2.append(f.bevel_uv[k] if f.bevel_uv.size() == n else Vector2.ZERO)
				out.color.append(Color(wear, s.y, seed_f, crack))
				out.custom0.append_array(PackedFloat32Array([s.x, s.z, hs[k], s.w]))
			# Godot's front faces wind clockwise as seen: the face's corners run counter-clockwise about its normal.
			# Slivers (nearly in line corners, whose facing is rounding noise) are left out, and tiny triangles that face astray.
			for k: int in range(1, n - 1):
				var cr: Vector3 = (f.world[k] - f.world[0]).cross(f.world[k + 1] - f.world[0])
				var twice: float = cr.length()
				if twice < 2.0 * SLIVER_M2 or (twice < 2.0 * NOISE_M2 and (cr / twice).dot(f.normal) < 0.99):
					continue
				out.index.append_array(PackedInt32Array([base, base + k + 1, base + k]))
	return out


## What the carve says about one point of a face of cell `ci`: (occlusion, crevice, recess m, set-back m). `fr` is the
## point in the formation's frame, `n` the face's world normal, `h` its height over the seabed, `sink` how far the cell's
## face lies behind its neighbours' ([method sink]).
## - Recess: how far the point lies behind its own cell's face (0 on the face; growing down the sides into a joint).
## - Crevice: from the recess, and from the sink for the whole block, so one face never varies corner to corner.
## - Occlusion: the crevice, rock standing out above the point, the seabed close under it and a downward face.
static func surface(cs: RockCarve.Cells, ci: int, fr: Vector3, n: Vector3, h: float, sink: float,
		memo: Dictionary = {}) -> Vector4:
	var plan: RockCarvePlan = cs.plan
	var z: float = fr.z - plan.wall(fr.x)
	var own: float = RockCarve.zfront(plan, cs.list[ci], Vector2(fr.x, fr.y))
	var recess: float = maxf(own - z, 0.0)
	var crev: float = maxf(smoothstep(0.3, CREVICE_FULL_M, recess), 0.6 * smoothstep(0.3, CREVICE_FULL_M, sink))
	# Rock standing out above the point shelters it, less the higher it is.
	var over: float = 0.0
	for dy: float in OVERHANG_UP:
		var fa: float = _front(cs, Vector2(fr.x, fr.y + dy), memo)
		if is_finite(fa):
			over = maxf(over, smoothstep(0.3, OVERHANG_FULL_M, fa - maxf(z, own)) * (1.0 - dy / 8.0))
	var low: float = 1.0 - smoothstep(0.0, SEABED_SHADE_M, h)
	var down: float = maxf(-n.y, 0.0)
	var occ: float = 1.0 - (1.0 - 0.6 * crev) * (1.0 - 0.7 * over) * (1.0 - 0.5 * low) * (1.0 - 0.4 * down)
	return Vector4(clampf(occ, 0.0, 1.0), crev, recess, z)


## How far cell `ci`'s face lies behind its neighbours': the mean, over points a step out past its edges all round,
## of how much further out the face there stands than this cell's face carried to the same point (0 if none does).
static func sink(cs: RockCarve.Cells, ci: int, memo: Dictionary = {}) -> float:
	var c: RockCarve.Cell = cs.list[ci]
	var b: Vector4 = ConvexSolid.box(c.p)
	var half: Vector2 = Vector2(b.y - b.x, b.w - b.z) * 0.5
	var t: float = 0.0
	var k: int = 0
	for d: Vector2 in NEAR:
		if d == Vector2.ZERO:
			continue
		var q: Vector2 = c.m + d.normalized() * (half * d.abs().normalized()).length() + d * NEAR_M
		var f: float = _front(cs, q, memo)
		if is_finite(f):
			t += maxf(f - RockCarve.zfront(cs.plan, c, q), 0.0)
			k += 1
	return t / k if k > 0 else 0.0


## How far out the face of the cell at (u, y) stands from the wall's line; -INF where there is no cell. Looked up in
## 0.5 m steps (memoised in `memo`).
static func _front(cs: RockCarve.Cells, x: Vector2, memo: Dictionary) -> float:
	var key: Vector2i = Vector2i(roundi(x.x * 2.0), roundi(x.y * 2.0))
	if memo.has(key):
		return memo[key] as float
	var q: Vector2 = Vector2(key) * 0.5
	var ci: int = RockCarve.cell_at(cs, q)
	var z: float = RockCarve.zfront(cs.plan, cs.list[ci], q) if ci >= 0 else -INF
	memo[key] = z
	return z


## The blocks that reach the seabed, or touch (by their boxes) a block that does. What is left hangs in the water:
## pieces a trim or a limit cut loose. Blocks with no faces go too.
static func grounded(blocks: Array[RockCarve.Block], ground: Callable) -> Array[RockCarve.Block]:
	var bs: Array[RockCarve.Block] = []
	var lo: PackedVector3Array = PackedVector3Array()
	var hi: PackedVector3Array = PackedVector3Array()
	var held: PackedByteArray = PackedByteArray()
	for b: RockCarve.Block in blocks:
		if b.faces.is_empty():
			continue
		var a: Vector3 = Vector3(INF, INF, INF)
		var z: Vector3 = -a
		var h: bool = false
		for f: RockCarve.RockFace in b.faces:
			for w: Vector3 in f.world:
				a = a.min(w)
				z = z.max(w)
				h = h or w.y < (ground.call(w.x, w.z) as float) + HELD_M
		bs.append(b)
		lo.append(a - Vector3.ONE * TOUCH_M)
		hi.append(z + Vector3.ONE * TOUCH_M)
		held.append(1 if h else 0)
	var bins: Dictionary = {}
	for i: int in bs.size():
		for key: Vector2i in _bins(lo[i], hi[i]):
			if not bins.has(key):
				bins[key] = PackedInt32Array()
			var l: PackedInt32Array = bins[key] as PackedInt32Array
			l.append(i)
			bins[key] = l
	var todo: PackedInt32Array = PackedInt32Array()
	for i: int in bs.size():
		if held[i] == 1:
			todo.append(i)
	while not todo.is_empty():
		var i: int = todo[todo.size() - 1]
		todo.resize(todo.size() - 1)
		for key: Vector2i in _bins(lo[i], hi[i]):
			for j: int in bins[key] as PackedInt32Array:
				if held[j] == 0 and _touch(lo[i], hi[i], lo[j], hi[j]):
					held[j] = 1
					todo.append(j)
	var out: Array[RockCarve.Block] = []
	for i: int in bs.size():
		if held[i] == 1:
			out.append(bs[i])
	return out


static func _bins(lo: Vector3, hi: Vector3) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for gx: int in range(floori(lo.x / TOUCH_BIN_M), floori(hi.x / TOUCH_BIN_M) + 1):
		for gz: int in range(floori(lo.z / TOUCH_BIN_M), floori(hi.z / TOUCH_BIN_M) + 1):
			out.append(Vector2i(gx, gz))
	return out


static func _touch(alo: Vector3, ahi: Vector3, blo: Vector3, bhi: Vector3) -> bool:
	return alo.x <= bhi.x and alo.y <= bhi.y and alo.z <= bhi.z and ahi.x >= blo.x and ahi.y >= blo.y and ahi.z >= blo.z


static func _built(blocks: Array[RockCarve.Block]) -> int:
	var k: int = 0
	for b: RockCarve.Block in blocks:
		k += 0 if b.faces.is_empty() else 1
	return k
