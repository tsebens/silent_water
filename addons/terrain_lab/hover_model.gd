@tool
class_name TerrainLabHoverModel
extends RefCounted
## View model for the Terrain Lab's hover readout: what is under a world position (depth, slope, sediment,
## territory membership, distance to each feature) and where a camera ray meets the terrain. Pure data.


## Readout at world (x, z). `inside` is false off the map, and then nothing else is set. Otherwise: `depth` (m
## below the surface, positive), `slope_deg`, `sediment` (m, 0 if the run has no sediment grid), `territory`
## (bool) and `features` (feature name to metres to the nearest of it, INF where the map has none). Values come
## from the nearest cell, so a readout names a real cell of the output.
static func read(out: TerrainOutput, x: float, z: float) -> Dictionary:
	var g: TerrainGrid = out.height if out != null else null
	if g == null or g.nx < 2 or g.nz < 2:
		return {"inside": false}
	var half_x: float = g.width_m() / 2.0 + g.cell_m / 2.0
	var half_z: float = g.length_m() / 2.0 + g.cell_m / 2.0
	if absf(x) > half_x or absf(z) > half_z:
		return {"inside": false}
	var c: Vector2i = g.world_to_cell(x, z)
	var q: int = g.index(c.x, c.y)
	var feats: Dictionary = {}
	for name: Variant in out.features:
		feats[name] = (out.features[name] as TerrainGrid).data[q]
	return {
		"inside": true,
		"cell": c,
		"depth": -g.data[q],
		"slope_deg": slope_deg(g, c.x, c.y),
		"sediment": out.sediment.data[q] if out.sediment != null else 0.0,
		"territory": q < out.territory.size() and out.territory[q] != 0,
		"features": feats,
	}


## Slope at cell (i, j) in degrees, from central differences (one-sided at the edges).
static func slope_deg(g: TerrainGrid, i: int, j: int) -> float:
	var il: int = maxi(i - 1, 0)
	var ir: int = mini(i + 1, g.nx - 1)
	var jl: int = maxi(j - 1, 0)
	var jr: int = mini(j + 1, g.nz - 1)
	var dx: float = (g.get_cell(ir, j) - g.get_cell(il, j)) / (maxf(ir - il, 1) * g.cell_m)
	var dz: float = (g.get_cell(i, jr) - g.get_cell(i, jl)) / (maxf(jr - jl, 1) * g.cell_m)
	return rad_to_deg(atan(sqrt(dx * dx + dz * dz)))


## The readout as text for the label under the map.
static func describe(r: Dictionary) -> String:
	if not (r.get("inside", false) as bool):
		return "off the map"
	var lines: PackedStringArray = PackedStringArray()
	lines.append("depth %.1f m   slope %.1f°   sediment %.2f m   territory: %s" % [
		r["depth"], r["slope_deg"], r["sediment"], "yes" if r["territory"] else "no"])
	var parts: PackedStringArray = PackedStringArray()
	var feats: Dictionary = r["features"] as Dictionary
	var names: Array = feats.keys()
	names.sort()
	for n: Variant in names:
		var d: float = feats[n] as float
		parts.append("%s %s" % [n, "none" if is_inf(d) or d >= 1.0e17 else "%.0f m" % d])
	lines.append("  ".join(parts))
	return "\n".join(lines)


## Where the ray (origin, dir) first meets the surface of `g`, as a world position, or null if it misses. Marches
## in half-cell steps to the first point below the surface, then bisects.
static func pick(g: TerrainGrid, origin: Vector3, dir: Vector3, max_dist: float = 20000.0) -> Variant:
	if g == null or g.nx < 2 or g.nz < 2 or dir.length() < 1.0e-6:
		return null
	var d: Vector3 = dir.normalized()
	var step: float = g.cell_m * 0.5
	var t: float = 0.0
	var prev: float = 0.0
	while t <= max_dist:
		var p: Vector3 = origin + d * t
		var inside: bool = absf(p.x) <= g.width_m() / 2.0 and absf(p.z) <= g.length_m() / 2.0
		if inside and p.y <= g.sample(p.x, p.z):
			var lo: float = prev
			var hi: float = t
			for _k: int in 16:
				var mid: float = (lo + hi) / 2.0
				var m: Vector3 = origin + d * mid
				var below: bool = absf(m.x) <= g.width_m() / 2.0 and absf(m.z) <= g.length_m() / 2.0 \
						and m.y <= g.sample(m.x, m.z)
				if below:
					hi = mid
				else:
					lo = mid
			return origin + d * hi
		prev = t
		t += step
	return null
