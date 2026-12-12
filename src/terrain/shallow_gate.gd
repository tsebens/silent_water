class_name ShallowGate
extends RefCounted
## Stage 3b, the shallow gate (#2311). The generator grows its shallows (the terrace, its ramp and the grade, see
## [LandformRules]); nothing is stretched afterwards. This only checks what came out: enough of the map is shallow,
## and the shallow ground is not scattered in slivers. Shallow means at or above [code]-band_m[/code]. Patches are
## 4-connected components found by a flood fill in cell order, so the result is deterministic.

class Result:
	extends RefCounted
	var ok: bool = true
	var reasons: PackedStringArray = PackedStringArray()
	var log: PackedStringArray = PackedStringArray()
	## Share of the map that is shallow.
	var share: float = 0.0
	## Shallow cells, and cells in the largest patch.
	var shallow_cells: int = 0
	var largest_cells: int = 0
	## Number of patches.
	var patches: int = 0
	## Largest patch's share of the shallow area.
	var patch_share: float = 0.0
	## Largest patch's area over perimeter (m). The map border does not count as perimeter: the shallows may run off it.
	var thickness_m: float = 0.0
	## Cells of the largest patch, row-major mask (1 inside). Empty when there is no shallow ground.
	var largest_mask: PackedByteArray = PackedByteArray()


## Share of cells at or above [code]-band_m[/code].
static func share_within(height: TerrainGrid, band_m: float) -> float:
	var n: int = height.size()
	if n == 0:
		return 0.0
	var c: int = 0
	for v: float in height.data:
		if v >= -band_m:
			c += 1
	return float(c) / float(n)


## Gate [param height] (the eroded surface) against [param rules].
static func check(height: TerrainGrid, rules: ShallowRules) -> Result:
	var r: Result = Result.new()
	r.share = share_within(height, rules.band_m)
	if r.share < rules.min_share:
		r.ok = false
		r.reasons.append("shallow share %.1f %% is under the %.1f %% minimum" % [r.share * 100.0, rules.min_share * 100.0])
	_patches(height, rules.band_m, r)
	if r.shallow_cells > 0:
		if r.patch_share < rules.min_patch_share:
			r.ok = false
			r.reasons.append("largest shallow patch holds %.0f %% of the shallow area, under the %.0f %% minimum" % [
					r.patch_share * 100.0, rules.min_patch_share * 100.0])
		if r.thickness_m < rules.min_patch_thickness_m:
			r.ok = false
			r.reasons.append("largest shallow patch is %.1f m thick (area / perimeter), under the %.1f m minimum" % [
					r.thickness_m, rules.min_patch_thickness_m])
	r.log.append("shallow gate: %.1f %% of the map, %d patches, largest %.0f %% of the shallow area, %.1f m thick%s" % [
			r.share * 100.0, r.patches, r.patch_share * 100.0, r.thickness_m, "" if r.ok else " (rejected)"])
	return r


static func _patches(height: TerrainGrid, band_m: float, r: Result) -> void:
	var nx: int = height.nx
	var nz: int = height.nz
	var n: int = height.size()
	var label: PackedInt32Array = PackedInt32Array()
	label.resize(n)
	var best_id: int = 0
	var best_cells: int = 0
	var stack: PackedInt32Array = PackedInt32Array()
	var id: int = 0
	for start: int in range(n):
		if height.data[start] < -band_m:
			continue
		r.shallow_cells += 1
		if label[start] != 0:
			continue
		id += 1
		var cells: int = 0
		stack.append(start)
		label[start] = id
		while not stack.is_empty():
			var q: int = stack[stack.size() - 1]
			stack.resize(stack.size() - 1)
			cells += 1
			var i: int = q % nx
			var j: int = q / nx
			if i > 0 and label[q - 1] == 0 and height.data[q - 1] >= -band_m:
				label[q - 1] = id
				stack.append(q - 1)
			if i < nx - 1 and label[q + 1] == 0 and height.data[q + 1] >= -band_m:
				label[q + 1] = id
				stack.append(q + 1)
			if j > 0 and label[q - nx] == 0 and height.data[q - nx] >= -band_m:
				label[q - nx] = id
				stack.append(q - nx)
			if j < nz - 1 and label[q + nx] == 0 and height.data[q + nx] >= -band_m:
				label[q + nx] = id
				stack.append(q + nx)
		if cells > best_cells:
			best_cells = cells
			best_id = id
	r.patches = id
	r.largest_cells = best_cells
	if best_cells == 0:
		return
	r.patch_share = float(best_cells) / float(r.shallow_cells)
	r.largest_mask.resize(n)
	var edges: int = 0
	for q: int in range(n):
		if label[q] != best_id:
			continue
		r.largest_mask[q] = 1
		var i: int = q % nx
		var j: int = q / nx
		if i > 0 and label[q - 1] != best_id:
			edges += 1
		if i < nx - 1 and label[q + 1] != best_id:
			edges += 1
		if j > 0 and label[q - nx] != best_id:
			edges += 1
		if j < nz - 1 and label[q + nx] != best_id:
			edges += 1
	if edges == 0:
		r.thickness_m = INF
	else:
		r.thickness_m = float(best_cells) * height.cell_m / float(edges)
