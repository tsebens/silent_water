class_name TerrainLateGate
extends RefCounted
## Stage 7, the late gate, after placement. A map is viable when:
## - every station is placed, and the placements keep the minimum spacing;
## - they spread over the map with no outlier (see [TerrainPlacement.arrangement]);
## - every hard attractor limit holds;
## - at least [member GateRules.min_station_share] of the stations lie inside the apex territory;
## - the territory's pool holds at least [member GateRules.min_territory_volume_frac] of the map's water;
## - the start point lies outside it.
## It reports; the retry policy (the next terrain seed) belongs to the constructor (#981).

class Verdict:
	extends RefCounted
	var ok: bool = true
	var reasons: PackedStringArray = PackedStringArray()
	var inside_count: int = 0
	var share: float = 0.0
	var spread_x: float = 0.0
	var spread_z: float = 0.0
	var min_pair: float = INF
	var max_nearest: float = 0.0
	var start_inside: bool = false
	## The territory pool's share of the map's water volume and its share of the map's area, and the flood level (world y).
	var volume_share: float = 0.0
	var area_share: float = 0.0
	var flood_level: float = 0.0
	var log: PackedStringArray = PackedStringArray()


static func check(height: TerrainGrid, preset: MapPreset, rules: TerrainRules, stations: StationList,
		placement: TerrainPlacement.Result, territory: TerrainTerritory.Result, features: Dictionary) -> Verdict:
	var gr: GateRules = rules.gate
	var v: Verdict = Verdict.new()
	var n: int = stations.stations.size()
	if not placement.complete:
		# Nothing to judge: say why placement failed, and stop.
		v.reasons.append_array(placement.reasons)
		if v.reasons.is_empty():
			v.reasons.append("stations not placed")
		return _finish(v, n)
	for s: StationEntry in stations.stations:
		if not placement.by_id.has(s.id):
			v.reasons.append("%s: not placed" % s.id)
	var m: Dictionary = TerrainPlacement.arrangement(placement.placements, preset)
	v.spread_x = m["spread_x"]
	v.spread_z = m["spread_z"]
	v.min_pair = m["min_pair"]
	v.max_nearest = m["max_nearest"]
	if not placement.placements.is_empty():
		if v.min_pair < gr.min_separation_m - 1.0e-3:
			v.reasons.append("stations %.0f m apart, needs %.0f m" % [v.min_pair, gr.min_separation_m])
		if v.spread_x < gr.min_spread or v.spread_z < gr.min_spread:
			v.reasons.append("lopsided: spread %.2f x %.2f of the map, needs %.2f" % [v.spread_x, v.spread_z, gr.min_spread])
		if v.max_nearest > gr.max_nearest_m:
			v.reasons.append("outlier: a station is %.0f m from its nearest neighbour, limit %.0f m" % [v.max_nearest, gr.max_nearest_m])
	for s: StationEntry in stations.stations:
		var p: TerrainPlacement.Placed = placement.by_id.get(s.id)
		if p == null:
			continue
		var q: int = p.cell.y * height.nx + p.cell.x
		for a: FeatureAttractor in s.attractors:
			if not a.has_limit():
				continue
			var field: TerrainGrid = features.get(a.feature)
			var d: float = field.data[q] if field != null else INF
			if d > a.max_m:
				v.reasons.append("%s: %.0f m from a %s, limit %.0f m" % [s.id, d, a.feature, a.max_m])
		if not territory.territory.is_empty() and territory.contains(height, p.x, p.z):
			v.inside_count += 1
	v.share = float(v.inside_count) / maxi(n, 1)
	if v.share < gr.min_station_share - 1.0e-9:
		v.reasons.append("territory holds %d of %d stations (%.0f%%), needs %.0f%%"
				% [v.inside_count, n, 100.0 * v.share, 100.0 * gr.min_station_share])
	v.volume_share = territory.volume_share
	v.area_share = territory.area_share
	v.flood_level = territory.level
	if not territory.territory.is_empty() and territory.water_volume > 0.0 \
			and v.volume_share < gr.min_territory_volume_frac - 1.0e-9:
		v.reasons.append("territory pool holds %.1f%% of the map's water, needs %.1f%%"
				% [100.0 * v.volume_share, 100.0 * gr.min_territory_volume_frac])
	if not territory.territory.is_empty():
		v.start_inside = territory.contains(height, territory.start.x, territory.start.y)
		if v.start_inside:
			v.reasons.append("start point is inside the apex territory")
	return _finish(v, n)


static func _finish(v: Verdict, n: int) -> Verdict:
	v.ok = v.reasons.is_empty()
	v.log.append("late gate: %s, %d of %d stations inside the territory (pool %.1f%% of the water, %.1f%% of the area, flood level %.0f m)"
			% ["pass" if v.ok else "FAIL", v.inside_count, n, 100.0 * v.volume_share, 100.0 * v.area_share, v.flood_level])
	v.log.append_array(v.reasons)
	return v
