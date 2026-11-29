class_name TerrainEarlyGate
extends RefCounted
## Stage 2, the early gate: after the landforms, every station must have candidate ground, or the constructor
## moves on to the next terrain seed. A candidate cell is inside the station's depth band, at least the edge
## margin from the map edge, and has a height range under the station's maximum pad relief over its footprint.
##
## Hard attractor limits are not applied here: the feature fields they name do not exist until erosion has run,
## so they are checked by placement and the late gate. Static and self-contained, like [TerrainLandforms].

class Verdict:
	extends RefCounted
	var ok: bool = true
	## One line per station without candidate ground.
	var reasons: PackedStringArray = PackedStringArray()
	## Station id to its candidate cell count.
	var counts: Dictionary = {}
	var log: PackedStringArray = PackedStringArray()
	var elapsed_ms: int = 0


## Run the gate on a macro height grid.
static func check(height: TerrainGrid, preset: MapPreset, rules: TerrainRules, stations: StationList) -> Verdict:
	var t0: int = Time.get_ticks_msec()
	var v: Verdict = Verdict.new()
	var by_need: Dictionary = {}
	var margin: float = rules.gate.candidate_edge_margin_m
	for s: StationEntry in stations.stations:
		var key: Array = [s.depth_band, s.footprint_m, s.max_relief_m]
		if not by_need.has(key):
			by_need[key] = candidate_mask(height, preset, s, margin)
		var mask: PackedByteArray = by_need[key]
		var n: int = 0
		for b: int in mask:
			n += b
		v.counts[s.id] = n
		if n == 0:
			v.ok = false
			v.reasons.append("%s: no ground in (%.0f, %.0f) within %.0f m relief over a %.0f m footprint (%d cells in band)"
					% [s.id, s.depth_band.x, s.depth_band.y, s.max_relief_m, s.footprint_m, _in_band(height, s)])
	v.elapsed_ms = Time.get_ticks_msec() - t0
	v.log.append("early gate: %s, %d stations, %d ms" % ["pass" if v.ok else "FAIL", stations.stations.size(), v.elapsed_ms])
	v.log.append_array(v.reasons)
	return v


## One byte per cell: 1 where the station could be placed (band, edge margin and pad relief), row-major like
## [TerrainGrid]. The relief window is the disc of the footprint radius, at least one cell.
static func candidate_mask(height: TerrainGrid, preset: MapPreset, s: StationEntry, edge_margin_m: float) -> PackedByteArray:
	var nx: int = height.nx
	var nz: int = height.nz
	var out: PackedByteArray = PackedByteArray()
	out.resize(nx * nz)
	var r: int = maxi(int(round(s.footprint_m / preset.cell_m)), 1)
	var edge: int = int(ceil(edge_margin_m / preset.cell_m))
	# The disc as one half-width per row offset.
	var half: PackedInt32Array = PackedInt32Array()
	for dj: int in range(-r, r + 1):
		half.append(int(floor(sqrt(float(r * r - dj * dj)))))
	var d: PackedFloat32Array = height.data
	for j: int in range(edge, nz - edge):
		for i: int in range(edge, nx - edge):
			var y: float = d[j * nx + i]
			if y < s.depth_band.x or y > s.depth_band.y:
				continue
			var lo: float = y
			var hi: float = y
			var ok: bool = true
			for dj: int in range(-r, r + 1):
				var jj: int = j + dj
				if jj < 0 or jj >= nz:
					continue
				var hw: int = half[dj + r]
				var base: int = jj * nx
				for ii: int in range(maxi(i - hw, 0), mini(i + hw, nx - 1) + 1):
					var q: float = d[base + ii]
					if q < lo:
						lo = q
					elif q > hi:
						hi = q
				if hi - lo > s.max_relief_m:
					ok = false
					break
			if ok:
				out[j * nx + i] = 1
	return out


static func _in_band(height: TerrainGrid, s: StationEntry) -> int:
	var n: int = 0
	for y: float in height.data:
		if y >= s.depth_band.x and y <= s.depth_band.y:
			n += 1
	return n
