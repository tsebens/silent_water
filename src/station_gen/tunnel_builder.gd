class_name TunnelBuilder
extends RefCounted
## Builds one routed tunnel ([StationProgram.Tunnel]) from the tunnel kit's pieces (M32.15, #2457; swept, M32.18,
## #2466): the generated scenes in assets/models/facility_parts/tunnel_kit/ (tools/cadkit/scenes/tunnel_kit.py, which
## documents each piece's frame). Every peer builds the same geometry from the same program.
##
## The tunnel follows its [TunnelPath]: straights and curves at the turn radius on plan, the floor straight between
## the profile's knots. The `run` piece is a 1 m extrusion of the tunnel's section; the builder sweeps that section
## along the centre line into one mesh in real metres, a joint at every station ([method TunnelPath.stations]: piece
## ends, every [constant SWEEP_STEP_M] round a curve, and every knot), each joint mitred on plan and sheared, not
## tilted, so walls, glass and ribs stay vertical on a ramp. Concrete is textured in object space, so the mesh is never
## scaled. The piece's baked maps belong to its own 1 m UVs, so the sweep bakes its own from the section's known
## edges (as the rock formations take theirs from their bevels, [RockCarve]; #2471): the faces along the run are laid
## side by side across U, each between two section edges that are convex (an arris that wears) or concave (a crease
## that occludes) by how its neighbours meet it, and V runs along the tunnel at the same density. The edge and AO maps
## vary across U only, so they are a strip the wear shaders sample at UV as they sample any baked part's maps (their
## baked maps clamp, so V past 1 reads the same row); the baked normal is flat. The sweep stops either side of a shaft
## and at the sockets, where the collars stand.
##
## Ribs stand at most [constant RIB_EVERY_M] apart along the centre line (none inside a collar) and at the shaft's
## landings, with a steel frame between two; a stilt stands under a rib wherever the ground falls away below the slab.
## A shaft is a concrete well [member TunnelKit.shaft_length_m] long with a doorway at each floor and the ladder under
## the upper one.
##
## Colours come from the pieces' palette roles and their baked looks; nothing here names one.

const PIECE: String = "res://assets/models/facility_parts/tunnel_kit/tunnel_kit_%s.tscn"
const LADDER: String = "res://assets/models/facility_parts/ladder/ladder.tscn"
## Most distance between two joints of the sweep round a curve (m).
const SWEEP_STEP_M: float = 1.0
## Most distance between two ribs along the centre line (m).
const RIB_EVERY_M: float = 2.0
## No frame in a bay shorter than this (m).
const FRAME_MIN_BAY_M: float = 1.2
## The slab under the floor (m); the run piece's underside.
const SLAB_M: float = 0.4
## The collar's depth from the structure's wall (m); no rib stands within it and a half rib of it.
const COLLAR_DEPTH_M: float = 0.6
const RIB_DEPTH_M: float = 0.3
## The kit's outer half width (m), at a shaft's side walls.
const HALF_WIDTH_M: float = 1.55
## A shaft's walls and how far its doorway wall reaches above the floor (m).
const SHAFT_WALL_M: float = 0.2
const SHAFT_DOOR_M: float = 3.1
## A stilt only where the ground is at least this far below the slab (m).
const STILT_MIN_GAP_M: float = 0.15
## The stilt's foot stands this far proud of the ground (m).
const FOOT_PROUD_M: float = 0.15
## Where a climber steps to from the shaft's ladder: through the upper doorway into the tunnel (m, ladder frame).
const STEP_THROUGH_M: float = 1.5
## The run piece's length along -Z (m).
const RUN_PIECE_M: float = 1.0
## A turn between two faces of the section under this (degrees) is a facet of a curve, not an edge; past
## [constant EDGE_FULL_DEG] it is a full edge.
const EDGE_MIN_DEG: float = 15.0
const EDGE_FULL_DEG: float = 45.0
## The swept run's baked strip: pixels per metre across the section, the gap between two faces (m), and a clear band
## at the end of the strip (no edge, open) that the caps read.
const MAP_PX_PER_M: float = 512.0
const GUTTER_M: float = 0.06
const CLEAR_M: float = 0.12
## The edge and occlusion masks, as the kit's own bakes make them: [peak at the edge, falloff (m)] for the edge mask,
## [depth at a crease, falloff (m)] for the occlusion. Concrete's mask is wide (concrete_wear: about 0.6 at the arris,
## 0.1 at 20 cm); steel's is a line under 1 cm wide (painted_steel wears from 0.15), as the kit's own steel bakes.
const CONCRETE_EDGE: Vector2 = Vector2(0.6, 0.11)
const CONCRETE_AO: Vector2 = Vector2(0.5, 0.3)
const STEEL_EDGE: Vector2 = Vector2(0.6, 0.006)
const STEEL_AO: Vector2 = Vector2(0.5, 0.08)
## The texel density (UV units per metre) the UV-tiled looks (wear_blend's `tile`) are tuned at: the ladder's. A
## baked surface at another density gets its `tile` scaled to keep the paint's size in metres.
const LOOK_UV_PER_M: float = 2.5

## The swept run's baked materials, by the piece's material.
static var _baked: Dictionary = {}


## The tunnel's geometry in world space. [param ground] maps a map position (x, z in metres) to the ground's height;
## without it no stilts are placed.
static func build(tunnel: StationProgram.Tunnel, kit: TunnelKit, ground: Callable = Callable()) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "Tunnel_%s_%s" % [tunnel.a_slot, tunnel.b_slot]
	var path: TunnelPath = tunnel.path()
	var length: float = path.length()
	if path.pieces.is_empty() or path.problem != "" or length <= 0.0:
		return root
	var spans: Array[Vector2] = swept_spans(path, kit)
	var stations: PackedFloat32Array = path.stations(SWEEP_STEP_M)
	var joints: Array[PackedFloat32Array] = []
	for span: Vector2 in spans:
		var js: PackedFloat32Array = PackedFloat32Array([span.x])
		for s: float in stations:
			if s > span.x + 1e-3 and s < span.y - 1e-3:
				js.append(s)
		js.append(span.y)
		joints.append(js)
	var run: Node3D = scene("run").instantiate() as Node3D
	var body: MeshInstance3D = _sweep(run.get_node(^"Body").get_child(0) as MeshInstance3D, path, joints)
	body.name = "Run"
	root.add_child(body)
	var lamp: MeshInstance3D = _sweep(run.get_node(^"Lamp").get_child(0) as MeshInstance3D, path, joints)
	lamp.name = "RunLamp"
	root.add_child(lamp)
	run.free()
	# Ribs, frames between them, stilts under them.
	var ribs: Array[float] = []
	for span: Vector2 in spans:
		var span_m: float = span.y - span.x
		var bays: int = maxi(1, ceili(span_m / RIB_EVERY_M - 1e-3))
		for k: int in range(bays + 1):
			var s: float = span.x + span_m * k / bays
			if s >= COLLAR_DEPTH_M + RIB_DEPTH_M * 0.5 - 1e-3 and s <= length - COLLAR_DEPTH_M - RIB_DEPTH_M * 0.5 + 1e-3:
				ribs.append(s)
			if k < bays and span_m / bays >= FRAME_MIN_BAY_M:
				_add(root, "frame", _frame_at(path, s + span_m / bays * 0.5))
	for s: float in ribs:
		var xf: Transform3D = _frame_at(path, s)
		_add(root, "rib", xf)
		if ground.is_valid():
			_lay_stilt(root, xf, ground)
	for sh: Array in path.shafts():
		_lay_shaft(root, path, kit, float(sh[0]), ground)
	# The collars: one at each socket, its back on the structure's wall, facing into the tunnel.
	_add(root, "collar", _frame_at(path, 0.0))
	var end: Transform3D = _frame_at(path, length)
	end.basis = end.basis.rotated(Vector3.UP, PI)
	_add(root, "collar", end)
	return root


## The pieces' scene for [param piece] (`run`, `rib`, `collar`, ...).
static func scene(piece: String) -> PackedScene:
	return load(PIECE % piece) as PackedScene


## The stretches (from, to distances) the section is swept along: socket to socket, less a landing either side of
## each shaft.
static func swept_spans(path: TunnelPath, kit: TunnelKit) -> Array[Vector2]:
	var hl: float = kit.shaft_length_m * 0.5
	var spans: Array[Vector2] = []
	var from: float = 0.0
	for sh: Array in path.shafts():
		spans.append(Vector2(from, float(sh[0]) - hl))
		from = float(sh[0]) + hl
	spans.append(Vector2(from, path.length()))
	return spans


## The frame of a piece at map position [param at] (m) on floor [param floor_y], the tunnel running along [param dir].
static func _frame(at: Vector2, floor_y: float, dir: Vector2) -> Transform3D:
	var right: Vector3 = Vector3(-dir.y, 0.0, dir.x)
	return Transform3D(Basis(right, Vector3.UP, -Vector3(dir.x, 0.0, dir.y)), Vector3(at.x, floor_y, at.y))


## The level frame at distance [param s] along [param path], on its floor and facing along it.
static func _frame_at(path: TunnelPath, s: float) -> Transform3D:
	var pose: Array = path.pose(s)
	return _frame(pose[0] as Vector2, path.floor_at(s), pose[1] as Vector2)


## [param source]'s section swept along [param path] through each list of joints (distances) in [param joints], as
## one mesh in the path's space. Its UVs come from the section's edges ([method _section]); a surface whose material
## reads baked maps gets them baked for those UVs ([method baked]).
static func _sweep(source: MeshInstance3D, path: TunnelPath, joints: Array[PackedFloat32Array]) -> MeshInstance3D:
	var mesh: ArrayMesh = ArrayMesh.new()
	var out: MeshInstance3D = MeshInstance3D.new()
	var corners: Dictionary = _corners(source.mesh)
	for surface: int in range(source.mesh.get_surface_count()):
		var section: Dictionary = _section(source.mesh.surface_get_arrays(surface), corners)
		var st: SurfaceTool = SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var any: bool = false
		for js: PackedFloat32Array in joints:
			any = _sweep_span(st, section, path, js) or any
		if not any:
			continue
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays())
		mesh.surface_set_material(mesh.get_surface_count() - 1, baked(source.get_active_material(surface), section))
	out.mesh = mesh
	return out


## [param material] (a run surface's) over the baked maps of [param section] ([method _strip]) when it reads baked
## maps, with its `tile` (where its look tiles by UV) scaled from [constant LOOK_UV_PER_M] to the section's density;
## else [param material] itself. One per material.
static func baked(material: Material, section: Dictionary) -> Material:
	var sm: ShaderMaterial = material as ShaderMaterial
	if sm == null:
		return material
	if _baked.has(sm):
		return _baked[sm]
	var mi: MaterialInstance = sm as MaterialInstance
	var shader: Shader = mi.get_parent_shader() if mi != null else sm.shader
	var names: Dictionary = {}
	if shader != null:
		for u: Dictionary in shader.get_shader_uniform_list():
			names[StringName(u["name"])] = true
	var out: Material = material
	if names.has(&"edge_map") and names.has(&"ao_map"):
		var steel: bool = names.has(&"tile")
		var maps: Array[ImageTexture] = _strip(section, STEEL_EDGE if steel else CONCRETE_EDGE,
			STEEL_AO if steel else CONCRETE_AO)
		var overrides: Dictionary = {&"edge_map": maps[0], &"ao_map": maps[1], &"baked_normal": maps[2]}
		if steel:
			# The look's own tile, not the piece's (the piece's is scaled to its own density).
			var look: ShaderMaterial = sm
			while look is MaterialInstance and (look as MaterialInstance).parent is ShaderMaterial:
				look = (look as MaterialInstance).parent as ShaderMaterial
			var tile: Variant = look.get_shader_parameter(&"tile")
			var look_tile: float = float(tile) if tile != null else 6.0
			overrides[&"tile"] = look_tile * LOOK_UV_PER_M / float(section["density"])
		var inst: MaterialInstance = MaterialInstance.new()
		inst.parent = sm
		inst.overrides = overrides
		out = inst
	_baked[sm] = out
	return out


## The baked maps of [param section]'s strip, [edge, ao, flat normal]: across U, each face's distance to its two
## section edges through [param edge] ([peak, falloff]) where that edge is convex and [param ao] ([depth, falloff])
## where it is concave; the gutters carry their face's ends, the clear band at the end no edge and open.
static func _strip(section: Dictionary, edge: Vector2, ao: Vector2) -> Array[ImageTexture]:
	var faces: Array = section["faces"]
	var total_m: float = section["total_m"]
	var w: int = clampi(nearest_po2(int(ceil(total_m * MAP_PX_PER_M))), 256, 8192)
	var h: int = 4
	var edge_img: Image = Image.create(w, h, false, Image.FORMAT_L8)
	var ao_img: Image = Image.create(w, h, false, Image.FORMAT_L8)
	for x: int in range(w):
		var u_m: float = (float(x) + 0.5) / float(w) * total_m
		var e: float = 0.0
		var o: float = 1.0
		for f: Array in faces:
			var off: float = f[3]
			var length: float = f[4]
			if u_m < off - GUTTER_M * 0.5 or u_m > off + length + GUTTER_M * 0.5:
				continue
			var da: float = clampf(u_m - off, 0.0, length)
			var db: float = length - da
			var k: Color = f[2]
			e = edge.x * maxf(k.r * exp(-da / edge.y), k.g * exp(-db / edge.y))
			o = 1.0 - ao.x * maxf(k.b * exp(-da / ao.y), k.a * exp(-db / ao.y))
			break
		for y: int in range(h):
			edge_img.set_pixel(x, y, Color(e, e, e))
			ao_img.set_pixel(x, y, Color(o, o, o))
	# A flat tangent-space normal, (0, 0, 1) packed: data, not a colour.
	var flat: PackedByteArray = PackedByteArray()
	for k: int in range(16):
		flat.append_array(PackedByteArray([128, 128, 255]))
	var normal_img: Image = Image.create_from_data(4, 4, false, Image.FORMAT_RGB8, flat)
	var out: Array[ImageTexture] = []
	for img: Image in [edge_img, ao_img, normal_img]:
		img.generate_mipmaps()
		out.append(ImageTexture.create_from_image(img))
	return out


## The section's corners, over every surface of the run piece [param mesh]: section point (mm) to the faces along the
## run that meet there, each as [direction away from the point along the section, outward normal in the section].
static func _corners(mesh: Mesh) -> Dictionary:
	var out: Dictionary = {}
	for surface: int in range(mesh.get_surface_count()):
		var arrays: Array = mesh.surface_get_arrays(surface)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var index: PackedInt32Array = _index(arrays)
		for t: int in range(0, index.size(), 3):
			var seg: Array = _segment(verts, normals, index, t)
			if seg.is_empty():
				continue
			var pa: Vector2 = seg[0]
			var pb: Vector2 = seg[1]
			var n: Vector2 = seg[2]
			var d: Vector2 = (pb - pa).normalized()
			for e: Array in [[pa, d], [pb, -d]]:
				var key: Vector2i = _mm(e[0] as Vector2)
				var list: Array = out.get(key, [])
				var known: bool = false
				for o: Array in list:
					known = known or ((o[0] as Vector2).dot(e[1] as Vector2) > 0.999 and (o[1] as Vector2).dot(n) > 0.999)
				if not known:
					list.append([e[1], n])
				out[key] = list
	return out


## A face along the run (triangle [param t] of [param index]) as its section edge: [A, B, outward normal], A and B
## its two section points in a fixed order; empty for a cap (a face across the section).
static func _segment(verts: PackedVector3Array, normals: PackedVector3Array, index: PackedInt32Array, t: int) -> Array:
	var pts: Array[Vector2] = []
	var n: Vector2 = Vector2.ZERO
	for k: int in range(3):
		var v: Vector3 = verts[index[t + k]]
		var q: Vector2 = Vector2(v.x, v.y)
		n += Vector2(normals[index[t + k]].x, normals[index[t + k]].y)
		var seen: bool = false
		for o: Vector2 in pts:
			seen = seen or o.distance_to(q) < 0.0005
		if not seen:
			pts.append(q)
	if pts.size() != 2 or n.length() < 1e-4:
		return []
	var a: Vector2 = pts[0]
	var b: Vector2 = pts[1]
	if _mm(b) < _mm(a):
		var tmp: Vector2 = a
		a = b
		b = tmp
	return [a, b, n.normalized()]


static func _mm(q: Vector2) -> Vector2i:
	return Vector2i(roundi(q.x * 1000.0), roundi(q.y * 1000.0))


static func _index(arrays: Array) -> PackedInt32Array:
	var index: PackedInt32Array = PackedInt32Array()
	if arrays[Mesh.ARRAY_INDEX] != null:
		index = arrays[Mesh.ARRAY_INDEX]
	if index.is_empty():
		for i: int in range((arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()):
			index.append(i)
	return index


## How a face with outward normal [param n] meets the others at a corner [param at] of [param corners], leaving it
## along [param along]: Vector2(convex, concave), each 0..1 by how sharp the turn is. A turn under
## [constant EDGE_MIN_DEG] (a facet of a curve) is neither.
static func _corner_kind(corners: Dictionary, at: Vector2, along: Vector2, n: Vector2) -> Vector2:
	var out: Vector2 = Vector2.ZERO
	for o: Array in corners.get(_mm(at), []):
		var t2: Vector2 = o[0]
		var n2: Vector2 = o[1]
		if t2.dot(along) > 0.999 and n2.dot(n) > 0.999:
			continue
		var turn: float = rad_to_deg(acos(clampf(n.dot(n2), -1.0, 1.0)))
		var w: float = smoothstep(EDGE_MIN_DEG, EDGE_FULL_DEG, turn)
		var side: float = n.dot(t2)
		if side < -0.05:
			out.x = maxf(out.x, w)
		elif side > 0.05:
			out.y = maxf(out.y, w)
	return out


## The run piece's surface as triangles, each corner with its section position (x, y), which end it is at (0 at
## z = 0, 1 at the far end) and normal, and, for a face along the run, its section edge from [method _segment] with
## how each end meets the faces beside it ([param corners]). Caps (faces across the section) are kept apart. The faces
## are laid across U one after another with a gutter between ([constant GUTTER_M]) and the clear band last
## ([constant CLEAR_M]); the density (UV units per metre) fits them all into 0..1.
static func _section(arrays: Array, corners: Dictionary) -> Dictionary:
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var index: PackedInt32Array = _index(arrays)
	var end: PackedByteArray = PackedByteArray()
	end.resize(verts.size())
	for i: int in range(verts.size()):
		end[i] = 1 if verts[i].z < -RUN_PIECE_M * 0.5 else 0
	var sides: PackedInt32Array = PackedInt32Array()
	var edges: Array = []
	var faces: Array = []
	var face_at: Dictionary = {}
	var near_cap: PackedInt32Array = PackedInt32Array()
	var far_cap: PackedInt32Array = PackedInt32Array()
	var total_m: float = GUTTER_M
	for t: int in range(0, index.size(), 3):
		var e: int = end[index[t]] + end[index[t + 1]] + end[index[t + 2]]
		var tri: PackedInt32Array = index.slice(t, t + 3)
		if e == 0:
			near_cap.append_array(tri)
			continue
		if e == 3:
			far_cap.append_array(tri)
			continue
		var seg: Array = _segment(verts, normals, index, t)
		if seg.is_empty():
			continue
		var pa: Vector2 = seg[0]
		var pb: Vector2 = seg[1]
		var n: Vector2 = seg[2]
		var d: Vector2 = (pb - pa).normalized()
		var ka: Vector2 = _corner_kind(corners, pa, d, n)
		var kb: Vector2 = _corner_kind(corners, pb, -d, n)
		var key: Array = [_mm(pa), _mm(pb), _mm(n * 0.001)]
		if not face_at.has(key):
			face_at[key] = faces.size()
			faces.append([pa, pb, Color(ka.x, kb.x, ka.y, kb.y), total_m, pa.distance_to(pb)])
			total_m += pa.distance_to(pb) + GUTTER_M
		sides.append_array(tri)
		edges.append(faces[face_at[key]])
	total_m += CLEAR_M
	return {"verts": verts, "normals": normals, "end": end, "sides": sides, "edges": edges, "faces": faces,
		"near_cap": near_cap, "far_cap": far_cap, "total_m": total_m, "density": 1.0 / total_m}


## The section swept through the joints [param js] (distances along [param path]): a segment between each two, the
## caps only at the two ends. Each face along the run gets UV at its place on the strip across, and its distance along
## the path down, both at the section's density; a cap reads past the strip's end (the clear band, as the maps clamp)
## and is planar beyond it. False when the stretch is empty.
static func _sweep_span(st: SurfaceTool, section: Dictionary, path: TunnelPath, js: PackedFloat32Array) -> bool:
	if js.size() < 2 or js[js.size() - 1] - js[0] < 1e-3:
		return false
	var at: PackedVector2Array = PackedVector2Array()
	var floors: PackedFloat32Array = PackedFloat32Array()
	for k: int in range(js.size()):
		at.append(path.pose(js[k])[0] as Vector2)
		# At a shaft's landing the floor is the landing's, not the far side of the jump.
		floors.append(path.floor_at(clampf(js[k], js[0] + 1e-3, js[js.size() - 1] - 1e-3)))
	var chords: PackedVector2Array = PackedVector2Array()
	for k: int in range(js.size() - 1):
		var c: Vector2 = at[k + 1] - at[k]
		chords.append(c.normalized() if c.length() > 1e-6 else (path.pose(js[k])[1] as Vector2))
	# Each joint's mitre: across the bisector of its two segments, widened so the walls keep their thickness.
	var across: PackedVector2Array = PackedVector2Array()
	for k: int in range(js.size()):
		var d_in: Vector2 = chords[maxi(k - 1, 0)]
		var d_out: Vector2 = chords[mini(k, chords.size() - 1)]
		var b: Vector2 = (d_in + d_out).normalized()
		across.append(-TunnelPath.left(b) / maxf(b.dot(d_out), 0.2))
	var verts: PackedVector3Array = section["verts"]
	var normals: PackedVector3Array = section["normals"]
	var end: PackedByteArray = section["end"]
	var sides: PackedInt32Array = section["sides"]
	var edges: Array = section["edges"]
	var density: float = section["density"]
	for k: int in range(chords.size()):
		var d: Vector2 = chords[k]
		var right: Vector3 = Vector3(-d.y, 0.0, d.x)
		var back: Vector3 = -Vector3(d.x, 0.0, d.y)
		for f: int in range(edges.size()):
			var pa: Vector2 = edges[f][0]
			var pb: Vector2 = edges[f][1]
			var off: float = edges[f][3]
			var dir: Vector2 = (pb - pa).normalized()
			var t3: Vector3 = (right * dir.x + Vector3.UP * dir.y).normalized()
			for c: int in range(3):
				var i: int = sides[f * 3 + c]
				var v: Vector3 = verts[i]
				var q: Vector2 = Vector2(v.x, v.y)
				var nw: Vector3 = (right * normals[i].x + Vector3.UP * normals[i].y + back * normals[i].z).normalized()
				st.set_normal(nw)
				st.set_tangent(Plane(t3, signf(nw.cross(t3).dot(-back)) if absf(nw.cross(t3).dot(-back)) > 1e-6 else 1.0))
				st.set_uv(Vector2(off + (q - pa).dot(dir), js[k + end[i]]) * density)
				_put(st, at, floors, across, k + end[i], v)
		var caps: PackedInt32Array = PackedInt32Array()
		if k == 0:
			caps.append_array(section["near_cap"] as PackedInt32Array)
		if k == chords.size() - 1:
			caps.append_array(section["far_cap"] as PackedInt32Array)
		for i: int in caps:
			var v: Vector3 = verts[i]
			var nw: Vector3 = (right * normals[i].x + Vector3.UP * normals[i].y + back * normals[i].z).normalized()
			st.set_normal(nw)
			st.set_tangent(Plane(right, 1.0))
			st.set_uv(Vector2(1.0 + (v.x + HALF_WIDTH_M) * density, v.y * density))
			_put(st, at, floors, across, k + end[i], v)
	return true


## Adds the section point [param v] at joint [param j]: mitred across, sheared up to the floor.
static func _put(st: SurfaceTool, at: PackedVector2Array, floors: PackedFloat32Array, across: PackedVector2Array,
		j: int, v: Vector3) -> void:
	var side: Vector2 = across[j] * v.x
	st.add_vertex(Vector3(at[j].x + side.x, floors[j] + v.y, at[j].y + side.y))


## A shaft at distance [param s]: a well with the lower tunnel's doorway at one end and the upper's at the other, the
## ladder on the wall under the upper doorway.
static func _lay_shaft(root: Node3D, path: TunnelPath, kit: TunnelKit, s: float, ground: Callable) -> void:
	var pose: Array = path.pose(s)
	var travel: Vector2 = pose[1]
	var f_in: float = path.floor_at(s)
	var f_out: float = path.floor_at(s, true)
	var rise: float = absf(f_out - f_in)
	# The shaft's frame: its lower doorway at local +Z, the upper at -Z.
	var toward_upper: Vector2 = travel if f_out >= f_in else -travel
	var frame: Transform3D = _frame(pose[0] as Vector2, minf(f_in, f_out), toward_upper)
	var shaft: Node3D = Node3D.new()
	shaft.name = "Shaft%d" % root.get_child_count()
	shaft.transform = frame
	root.add_child(shaft)
	var half: float = kit.shaft_length_m * 0.5
	var turn: Basis = Basis(Vector3.UP, PI)
	_add(shaft, "shaft_slab", Transform3D(Basis(), Vector3.ZERO))
	_add(shaft, "shaft_slab", Transform3D(Basis(), Vector3(0.0, rise + SHAFT_DOOR_M + SLAB_M, 0.0)))
	_add(shaft, "shaft_door", Transform3D(Basis(), Vector3(0.0, 0.0, half)))
	_add(shaft, "shaft_door", Transform3D(turn, Vector3(0.0, rise, -half)))
	var wall_h: float = rise + SHAFT_DOOR_M + SLAB_M * 2.0
	var across: float = HALF_WIDTH_M * 2.0
	for side: float in [1.0, -1.0]:
		var b: Basis = Basis(Vector3.UP, side * PI * 0.5).scaled_local(Vector3(kit.shaft_length_m, wall_h, 1.0))
		_add(shaft, "shaft_panel", Transform3D(b, Vector3(side * HALF_WIDTH_M, -SLAB_M, 0.0)))
	_add(shaft, "shaft_panel", Transform3D(turn.scaled_local(Vector3(across, rise, 1.0)), Vector3(0.0, -SLAB_M, -half)))
	_add(shaft, "shaft_panel", Transform3D(Basis().scaled_local(Vector3(across, rise, 1.0)), Vector3(0.0, SHAFT_DOOR_M, half)))
	var ladder: Ladder = (load(LADDER) as PackedScene).instantiate() as Ladder
	ladder.name = "Ladder"
	ladder.rungs = Ladder.rungs_for_rise(rise)
	ladder.position = Vector3(0.0, 0.0, -half + SHAFT_WALL_M)
	ladder.step_off = Vector3(0.0, rise - ladder.height_m(), -STEP_THROUGH_M)
	shaft.add_child(ladder)
	if ground.is_valid():
		_lay_stilt(root, frame, ground)


## A stilt under the rib at [param xf] where the ground falls away below the slab.
static func _lay_stilt(root: Node3D, xf: Transform3D, ground: Callable) -> void:
	var g: float = float(ground.call(Vector2(xf.origin.x, xf.origin.z)))
	var underside: float = xf.origin.y - SLAB_M
	var gap: float = underside - g
	if gap < STILT_MIN_GAP_M + FOOT_PROUD_M:
		return
	var stilt: Node3D = _add(root, "stilt", Transform3D(xf.basis, Vector3(xf.origin.x, underside, xf.origin.z)))
	(stilt.get_node(^"Column") as Node3D).scale = Vector3(1.0, gap - FOOT_PROUD_M, 1.0)
	(stilt.get_node(^"Foot") as Node3D).position = Vector3(0.0, -gap, 0.0)


static func _add(parent: Node3D, piece: String, xf: Transform3D) -> Node3D:
	var n: Node3D = scene(piece).instantiate() as Node3D
	n.name = piece.to_pascal_case() + str(parent.get_child_count())
	n.transform = xf
	parent.add_child(n)
	return n
