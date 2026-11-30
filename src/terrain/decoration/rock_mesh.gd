class_name RockMesh
extends MeshInstance3D
## A placeholder rock: a seeded, lumpy, flat-shaded icosphere. The same seed and level give the same mesh on every
## peer. Used as the root of the rock scenes under assets/decorations/rocks/, so a [DecorationDef] can name a scene.
## Colour comes from the palette (a world role swatch), never a literal.

## Triangles in an icosphere at subdivision level n: 20 * 4^n. Level 2 (320) is the budget for any rock.
const MAX_TRIANGLES: int = 320
const MAX_LEVEL: int = 2

@export var rock_seed: int = 1:
	set(v):
		rock_seed = v
		_rebuild()
@export_range(0, 2) var level: int = 1:
	set(v):
		level = clampi(v, 0, MAX_LEVEL)
		_rebuild()
## Radius in metres before lumps and squash.
@export var radius: float = 0.5:
	set(v):
		radius = v
		_rebuild()
## How far a vertex may move in or out, as a fraction of the radius.
@export_range(0.0, 0.6) var lumpiness: float = 0.25:
	set(v):
		lumpiness = v
		_rebuild()
## Vertical squash; below 1 the rock sits low and wide.
@export_range(0.2, 1.0) var squash: float = 0.7:
	set(v):
		squash = v
		_rebuild()
## Palette swatch the rock is painted with.
@export var swatch: StringName = &"floor_rock":
	set(v):
		swatch = v
		_rebuild()


func _rebuild() -> void:
	mesh = build(rock_seed, level, radius, lumpiness, squash)
	material_override = WorldRoleMaterial.make(swatch, 1.0)


## The rock mesh for the parameters. Deterministic in [param seed_value].
static func build(seed_value: int, lvl: int, rad: float, lump: float, flat: float) -> ArrayMesh:
	var verts: PackedVector3Array = PackedVector3Array()
	var tris: PackedInt32Array = PackedInt32Array()
	_icosphere(clampi(lvl, 0, MAX_LEVEL), verts, tris)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	# One low-frequency lump field (a few random directions) plus per-vertex jitter, so rocks differ per seed.
	var dirs: Array[Vector3] = []
	var amps: Array[float] = []
	for i: int in range(4):
		dirs.append(Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized())
		amps.append(rng.randf_range(-1.0, 1.0))
	for i: int in range(verts.size()):
		var u: Vector3 = verts[i]
		var d: float = 0.0
		for k: int in range(dirs.size()):
			d += amps[k] * u.dot(dirs[k])
		d = d * 0.5 + rng.randf_range(-0.35, 0.35)
		verts[i] = u * rad * (1.0 + lump * clampf(d, -1.0, 1.0))
		verts[i].y *= flat
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i: int in range(0, tris.size(), 3):
		# Wound counter-clockwise seen from outside.
		st.add_vertex(verts[tris[i]])
		st.add_vertex(verts[tris[i + 2]])
		st.add_vertex(verts[tris[i + 1]])
	st.generate_normals()
	return st.commit()


static func triangle_count(m: Mesh) -> int:
	var n: int = 0
	for s: int in range(m.get_surface_count()):
		var arr: Array = m.surface_get_arrays(s)
		n += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	return n


static func _icosphere(lvl: int, verts: PackedVector3Array, tris: PackedInt32Array) -> void:
	var t: float = (1.0 + sqrt(5.0)) / 2.0
	var base: Array[Vector3] = [
		Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
		Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
		Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]
	for v: Vector3 in base:
		verts.append(v.normalized())
	var faces: Array[int] = [0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11, 1, 5, 9, 5, 11, 4, 11, 10, 2, 10, 7, 6,
			7, 1, 8, 3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9, 4, 9, 5, 2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1]
	for _l: int in range(lvl):
		var cache: Dictionary = {}
		var next: Array[int] = []
		for i: int in range(0, faces.size(), 3):
			var a: int = faces[i]
			var b: int = faces[i + 1]
			var c: int = faces[i + 2]
			var ab: int = _mid(verts, cache, a, b)
			var bc: int = _mid(verts, cache, b, c)
			var ca: int = _mid(verts, cache, c, a)
			next.append_array([a, ab, ca, b, bc, ab, c, ca, bc, ab, bc, ca])
		faces = next
	tris.append_array(PackedInt32Array(faces))


static func _mid(verts: PackedVector3Array, cache: Dictionary, a: int, b: int) -> int:
	var key: int = mini(a, b) * 100000 + maxi(a, b)
	if cache.has(key):
		return cache[key]
	verts.append(((verts[a] + verts[b]) * 0.5).normalized())
	cache[key] = verts.size() - 1
	return verts.size() - 1
