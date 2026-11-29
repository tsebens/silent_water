class_name StationList
extends Resource
## The stations a map must hold, one entry each. Composition fills this at run time; until then a placeholder
## list (placeholder_stations.tres) stands in.

@export var stations: Array[StationEntry] = []


## Problems with the list: an invalid entry or a repeated id. Empty when fine.
func problems() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var seen: Dictionary = {}
	for s: StationEntry in stations:
		if s == null or not s.is_valid():
			out.append("invalid entry %s" % (str(s.id) if s != null else "null"))
			continue
		if seen.has(s.id):
			out.append("duplicate id %s" % s.id)
		seen[s.id] = true
		for a: FeatureAttractor in s.attractors:
			if not FeatureAttractor.FEATURES.has(a.feature):
				out.append("%s: unknown feature %s" % [s.id, a.feature])
	return out
