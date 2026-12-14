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
## The site is loose (M32.4): the terrain does not level it, and asks for flat-enough ground only over a core at its
## centre, where the fallback ladder's last structure stands. Stilts, plinths and late pads take up the rest.
## Radius of that core (m): at least the half-diagonal of [member SitingRules.fallback_structure].
@export var site_core_m: float = 15.0
## Relief allowed over the core (m): at most the fallback structure's tallest stilts.
@export var site_max_relief_m: float = 12.0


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
	if site_core_m <= 0.0 or site_max_relief_m <= 0.0:
		out.append("site core and relief must be positive")
	if site_core_m > min_footprint_m:
		out.append("site core %.0f m is wider than the smallest site (%.0f m)" % [site_core_m, min_footprint_m])
	return out


## Problems with the site's core against [param library] and [param siting]: the fallback structure must fit inside
## the core at any quarter turn and stand on its relief, so a site the terrain gives always holds the ladder's last
## rung. Empty when fine.
func core_problems(library: StructureLibrary, siting: SitingRules) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var def: StructureDef = library.structure(siting.fallback_structure)
	if def == null:
		out.append("no fallback structure %s in the library" % siting.fallback_structure)
		return out
	var half_diagonal: float = def.size_m().length() * 0.5
	if half_diagonal > site_core_m:
		out.append("fallback %s (half-diagonal %.1f m) does not fit the %.1f m core" % [def.id, half_diagonal, site_core_m])
	if site_max_relief_m > maxf(def.stilt_max_m, siting.slab_max_gap_m):
		out.append("core relief %.1f m is past fallback %s's %.1f m stilts" % [site_max_relief_m, def.id, def.stilt_max_m])
	return out
