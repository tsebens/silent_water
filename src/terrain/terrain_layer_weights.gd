class_name TerrainLayerWeights
extends RefCounted
## The five terrain layers' per-vertex weights: mud, sand, gravel, rock and cliff rock, normalised to sum 1.
## Derived from the generator's material fields (rock, scree, flat sediment, cliff, sediment depth), shifted by a
## [class Bias] (the biome's say; neutral by default), and packed into a mesh's CUSTOM0 channel as four unorm bytes
## (mud, sand, gravel, rock). Cliff rock is the remainder, so the five always sum to 1 after unpacking.
##
## Why custom channels rather than a weight texture: the mesh already carries them per vertex at no extra
## binding, tiles are 2 m / 10 m grids so per-vertex weights interpolate smoothly, and a per-tile texture would
## need its own seam handling. Pure and static; thread-safe.

const MUD: int = 0
const SAND: int = 1
const GRAVEL: int = 2
const ROCK: int = 3
const CLIFF: int = 4
const COUNT: int = 5
## Bytes per vertex in the packed form.
const PACKED_BYTES: int = 4
## Sediment depth (m) over which flat sediment turns from sand to mud.
const MUD_SED_LO: float = 0.5
const MUD_SED_HI: float = 3.0
## Weight every cell keeps as sand, so a cell with no material still sums to something.
const _SAND_FLOOR: float = 0.02


## A biome's multipliers on each layer. 1 everywhere is neutral.
class Bias:
	extends RefCounted
	var mud: float = 1.0
	var sand: float = 1.0
	var gravel: float = 1.0
	var rock: float = 1.0
	var cliff: float = 1.0

	func as_array() -> PackedFloat32Array:
		return PackedFloat32Array([mud, sand, gravel, rock, cliff])


## Five normalised weights from the material fields (each 0..1, [param sed_m] in metres).
## [param scale], when given, is five more multipliers (the biomes' blended bias at this point; [BiomeGround]).
static func from_fields(rock: float, scree: float, flat_sed: float, cliff: float, sed_m: float,
		bias: Bias = null, scale: PackedFloat32Array = PackedFloat32Array()) -> PackedFloat32Array:
	var w: PackedFloat32Array = PackedFloat32Array()
	w.resize(COUNT)
	var muddy: float = smoothstep(MUD_SED_LO, MUD_SED_HI, sed_m)
	w[CLIFF] = cliff
	w[ROCK] = maxf(rock - cliff, 0.0)
	w[GRAVEL] = scree
	w[MUD] = flat_sed * muddy
	w[SAND] = flat_sed * (1.0 - muddy) + _SAND_FLOOR
	if bias != null:
		var b: PackedFloat32Array = bias.as_array()
		for i: int in range(COUNT):
			w[i] *= b[i]
	if scale.size() >= COUNT:
		for i: int in range(COUNT):
			w[i] *= scale[i]
	return normalise(w)


## Scales [param w] to sum 1. An all-zero input becomes pure sand.
static func normalise(w: PackedFloat32Array) -> PackedFloat32Array:
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(COUNT)
	var total: float = 0.0
	for i: int in range(COUNT):
		total += maxf(w[i], 0.0)
	if total <= 1.0e-6:
		out[SAND] = 1.0
		return out
	for i: int in range(COUNT):
		out[i] = maxf(w[i], 0.0) / total
	return out


## Weights for macro ground where only the surface normal is known: rock and cliff by slope, the rest sand.
static func from_normal_y(ny: float, bias: Bias = null) -> PackedFloat32Array:
	var rock: float = smoothstep(0.82, 0.55, ny)
	var slope_deg: float = rad_to_deg(acos(clampf(ny, -1.0, 1.0)))
	return from_fields(rock, 0.0, 1.0 - rock, rock * smoothstep(28.0, 45.0, slope_deg), 0.0, bias)


## Four unorm bytes (mud, sand, gravel, rock) for one vertex.
static func pack(w: PackedFloat32Array, at: int = 0) -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	out.resize(PACKED_BYTES)
	for i: int in range(PACKED_BYTES):
		out[i] = clampi(roundi(w[at + i] * 255.0), 0, 255)
	return out


## The five weights back from [method pack]'s bytes at vertex [param vertex] of [param bytes]. Sums to 1.
static func unpack(bytes: PackedByteArray, vertex: int = 0) -> PackedFloat32Array:
	var w: PackedFloat32Array = PackedFloat32Array()
	w.resize(COUNT)
	var sum: float = 0.0
	for i: int in range(PACKED_BYTES):
		w[i] = bytes[vertex * PACKED_BYTES + i] / 255.0
		sum += w[i]
	w[CLIFF] = maxf(1.0 - sum, 0.0)
	return normalise(w)


## Packs a whole tile: [param layers] is count x 5 floats, the result count x 4 bytes.
static func pack_all(layers: PackedFloat32Array, count: int) -> PackedByteArray:
	var out: PackedByteArray = PackedByteArray()
	out.resize(count * PACKED_BYTES)
	for k: int in range(count):
		for i: int in range(PACKED_BYTES):
			out[k * PACKED_BYTES + i] = clampi(roundi(layers[k * COUNT + i] * 255.0), 0, 255)
	return out
