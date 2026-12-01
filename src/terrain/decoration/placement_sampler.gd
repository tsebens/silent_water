class_name PlacementSampler
extends RefCounted
## Dithered candidate points for one decoration entry. Pure and deterministic: every point is a function of the seed,
## the entry's key and the world position of its lattice cell, so two tiles that share a border compute the same
## points there and a tile can be generated in any order.
##
## Points come from a jittered lattice, one group per cell (stratified, so they spread evenly). With clustering 0 a
## group is one point; with more it is several points gathered around the cell's centre. The group size is chosen so
## the mean density is the declared one either way. Each point carries a uniform number in [0, 1) the caller compares
## with the local biome weight to thin the points out where the biome fades.

## Most children in one cluster, reached at clustering 1.
const MAX_CLUSTER: int = 12
## Upper bound on lattice cells visited per call, a guard against absurd rects or densities.
const MAX_CELLS: int = 40000


## A 32-bit integer hash of four ints.
static func hash_ints(a: int, b: int, c: int, d: int) -> int:
	var h: int = (a * 0x9E3779B1 + b * 0x85EBCA6B + c * 0xC2B2AE35 + d * 0x27D4EB2F) & 0xFFFFFFFF
	h = ((h ^ (h >> 16)) * 0x45D9F3B) & 0xFFFFFFFF
	h = ((h ^ (h >> 16)) * 0x45D9F3B) & 0xFFFFFFFF
	return h ^ (h >> 16)


## A uniform float in [0, 1) from four ints.
static func unit(a: int, b: int, c: int, d: int) -> float:
	return float(hash_ints(a, b, c, d) & 0xFFFFFF) / 16777216.0


## How many points a cluster holds at a clustering value.
static func cluster_size(clustering: float) -> int:
	return 1 + int(round(clampf(clustering, 0.0, 1.0) * (MAX_CLUSTER - 1)))


## Candidate points inside [param rect] (half-open: min edge in, max edge out) as (x, z, u). [param key] separates
## entries (hash of the entry id), [param density] is points per 100 m^2.
static func points(seed_value: int, key: int, density: float, clustering: float, rect: Rect2) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	if density <= 0.0 or rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return out
	var k: int = cluster_size(clustering)
	var s: float = sqrt(k * 100.0 / density)
	var radius: float = 0.0 if k == 1 else s * lerpf(0.45, 0.12, clampf(clustering, 0.0, 1.0))
	var x0: int = int(floor((rect.position.x - radius) / s)) - 1
	var x1: int = int(floor((rect.end.x + radius) / s)) + 1
	var z0: int = int(floor((rect.position.y - radius) / s)) - 1
	var z1: int = int(floor((rect.end.y + radius) / s)) + 1
	if (x1 - x0 + 1) * (z1 - z0 + 1) > MAX_CELLS:
		return out
	var base: int = hash_ints(seed_value, key, 0x51ed, 0)
	for iz: int in range(z0, z1 + 1):
		for ix: int in range(x0, x1 + 1):
			var cx: float = (ix + unit(base, ix, iz, 1)) * s
			var cz: float = (iz + unit(base, ix, iz, 2)) * s
			for n: int in range(k):
				var px: float = cx
				var pz: float = cz
				if k > 1:
					var ang: float = unit(base, ix, iz, 3 + n * 3) * TAU
					var r: float = sqrt(unit(base, ix, iz, 4 + n * 3)) * radius
					px += cos(ang) * r
					pz += sin(ang) * r
				if px < rect.position.x or px >= rect.end.x or pz < rect.position.y or pz >= rect.end.y:
					continue
				out.append(Vector3(px, pz, unit(base, ix, iz, 5 + n * 3)))
	return out
