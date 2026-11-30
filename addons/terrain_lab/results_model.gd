@tool
class_name TerrainLabResultsModel
extends RefCounted
## View model for the Terrain Lab results panel: stage rows, gate verdicts with reasons, the placement table and
## the log, all derived from a TerrainOutput and the stage status rows. Pure data.


## Stage rows (stage, ms, state) with every row marked stale when `stale` is true. Input rows come from
## [method TerrainLabRunModel.stage_status].
static func stage_rows(status: Array[Dictionary], stale: bool) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for r: Dictionary in status:
		var ms: int = r.get("ms", -1) as int
		rows.append({"stage": r["stage"], "ms": ms, "state": "stale" if stale or ms < 0 else "fresh"})
	return rows


## One verdict row: gate name, state ("passed", "failed" or "not run") and its reasons.
static func gate_row(gate: String, verdict: Variant) -> Dictionary:
	if verdict == null:
		return {"gate": gate, "state": "not run", "reasons": PackedStringArray()}
	var ok: bool = verdict.get("ok") as bool
	return {"gate": gate, "state": "passed" if ok else "failed", "reasons": verdict.get("reasons") as PackedStringArray}


## Early and late gate rows.
static func gate_rows(out: TerrainOutput) -> Array[Dictionary]:
	if out == null:
		return [gate_row("early gate", null), gate_row("late gate", null)]
	return [gate_row("early gate", out.early_verdict), gate_row("late gate", out.late_verdict)]


## The apex territory's pool: `volume_share` of the map's water, `area_share` of its area and the flood `level`
## (world y), from the late verdict. Empty when the late gate has not run.
static func territory_stats(out: TerrainOutput) -> Dictionary:
	if out == null or out.late_verdict == null:
		return {}
	var v: TerrainLateGate.Verdict = out.late_verdict
	return {"volume_share": v.volume_share, "area_share": v.area_share, "level": v.flood_level}


## One row per placement, in station-list order then any extras: station, depth band, placed depth (m below the
## surface, positive), `inside` the territory, and `distances` (feature to metres at the placed cell, INF none).
## `stations` supplies the depth band and attractor features; an id missing from it gets no band.
static func placement_rows(out: TerrainOutput, stations: StationList) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if out == null:
		return rows
	var ids: Array[StringName] = []
	var entries: Dictionary = {}
	if stations != null:
		for s: StationEntry in stations.stations:
			entries[s.id] = s
			if out.placements.has(s.id):
				ids.append(s.id)
	for id: Variant in out.placements:
		if not ids.has(id):
			ids.append(id as StringName)
	for id: StringName in ids:
		var p: TerrainPlacement.Placed = out.placements[id] as TerrainPlacement.Placed
		var entry: StationEntry = entries.get(id) as StationEntry
		var cell: Vector2i = p.cell
		var q: int = -1
		if out.height != null:
			cell = out.height.world_to_cell(p.x, p.z)
			q = out.height.index(cell.x, cell.y)
		var dist: Dictionary = {}
		var names: Array = out.features.keys() if entry == null else _attractor_features(entry)
		for f: Variant in names:
			var g: TerrainGrid = out.features.get(f) as TerrainGrid
			if g != null and q >= 0:
				dist[f] = g.data[q]
		rows.append({
			"station": id,
			"band": entry.depth_band if entry != null else Vector2.ZERO,
			"has_band": entry != null,
			"depth": -p.y,
			"inside": q >= 0 and q < out.territory.size() and out.territory[q] != 0,
			"distances": dist,
		})
	return rows


static func _attractor_features(entry: StationEntry) -> Array:
	var names: Array = []
	for a: FeatureAttractor in entry.attractors:
		if not names.has(a.feature):
			names.append(a.feature)
	return names


## The whole results panel as text, one block per section.
static func describe(status: Array[Dictionary], stale: bool, out: TerrainOutput, stations: StationList) -> String:
	var lines: PackedStringArray = PackedStringArray()
	lines.append("Stages")
	for r: Dictionary in stage_rows(status, stale):
		lines.append("  %s: %s, %s" % [r["stage"], "-" if (r["ms"] as int) < 0 else "%d ms" % r["ms"], r["state"]])
	lines.append("Gates")
	for g: Dictionary in gate_rows(out):
		lines.append("  %s: %s" % [g["gate"], g["state"]])
		for reason: String in g["reasons"] as PackedStringArray:
			lines.append("    - %s" % reason)
	var ts: Dictionary = territory_stats(out)
	if not ts.is_empty():
		lines.append("Territory")
		lines.append("  pool %.1f%% of the map's water, %.1f%% of its area, flood level %.0f m" % [
				100.0 * (ts["volume_share"] as float), 100.0 * (ts["area_share"] as float), ts["level"]])
	lines.append("Placements")
	for p: Dictionary in placement_rows(out, stations):
		var parts: PackedStringArray = PackedStringArray()
		var d: Dictionary = p["distances"] as Dictionary
		for f: Variant in d:
			var m: float = d[f] as float
			parts.append("%s %s" % [f, "none" if is_inf(m) or m >= 1.0e17 else "%.0f m" % m])
		lines.append("  %s  band %s  depth %.0f m  %s  %s" % [
			p["station"], "%.0f..%.0f" % [-(p["band"] as Vector2).y, -(p["band"] as Vector2).x] if p["has_band"] else "?",
			p["depth"], "inside" if p["inside"] else "outside", ", ".join(parts)])
	lines.append("Log")
	if out != null:
		for l: String in out.log:
			lines.append("  " + l)
	return "\n".join(lines)
