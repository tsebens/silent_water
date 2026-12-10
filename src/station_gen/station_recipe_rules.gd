class_name StationRecipeRules
extends Resource
## The needs rules for one station class: which structures it has, how they link and how they sit
## (docs/station_generation.md, step 1). Content, not code: one file per class under assets/station_gen/rules/.

@export var station_class: StringName = &"research"
@export var crew_min: int = 4
@export var crew_max: int = 10
@export var structures: Array[StructureRequirement] = []
@export var links: Array[LinkRequirement] = []
@export_group("Site")
## Open ground around the structures when sizing the site: their total footprint area is multiplied by this.
@export var spread: float = 4.0
## Smallest site footprint radius (m).
@export var min_footprint_m: float = 40.0
## Relief allowed across the whole site (m). Loose: stilts, plinths and late pads take up the ground's unevenness.
@export var site_max_relief_m: float = 30.0


## The requirement for [param kind], or null.
func requirement(kind: StringName) -> StructureRequirement:
	for r: StructureRequirement in structures:
		if r != null and r.kind == kind:
			return r
	return null


## Problems with the rules. Empty when fine.
func problems() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	if not StationBrief.CLASSES.has(station_class):
		out.append("unknown class %s" % station_class)
	if crew_min < 1 or crew_max < crew_min:
		out.append("bad crew range %d-%d" % [crew_min, crew_max])
	var kinds: Dictionary = {}
	for r: StructureRequirement in structures:
		if r == null:
			out.append("null structure requirement")
			continue
		if not StructureDef.KINDS.has(r.kind):
			out.append("unknown kind %s" % r.kind)
		if kinds.has(r.kind):
			out.append("kind %s listed twice" % r.kind)
		kinds[r.kind] = true
		if r.count < 1:
			out.append("%s: count must be at least 1" % r.kind)
		if r.needs_feature != &"" and not FeatureAttractor.FEATURES.has(r.needs_feature):
			out.append("%s: unknown feature %s" % [r.kind, r.needs_feature])
		for t: StringName in r.prefers_tags:
			if not StructureDef.SITE_TAGS.has(t):
				out.append("%s: unknown site tag %s" % [r.kind, t])
	for r: StructureRequirement in structures:
		if r != null and r.apart_from != &"" and not kinds.has(r.apart_from):
			out.append("%s: apart from %s, which the class does not have" % [r.kind, r.apart_from])
	for l: LinkRequirement in links:
		if l == null:
			out.append("null link")
			continue
		if not kinds.has(l.a) or not kinds.has(l.b) or l.a == l.b:
			out.append("link %s-%s does not join two of the class's kinds" % [l.a, l.b])
		if l.max_length_m <= 0.0:
			out.append("link %s-%s has no length" % [l.a, l.b])
	if spread < 1.0:
		out.append("spread below 1")
	return out
