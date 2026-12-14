class_name CompoundRecipe
extends RefCounted
## What one station needs: the structures it has, the tunnels between them and the site it asks the terrain for
## (docs/station_generation.md, step 1). Pure rules over the brief: no randomness, so the same brief always gives the
## same recipe.

## One structure to place: [member id] is the kind and its index, e.g. &"habitat_1".
class Slot:
	extends RefCounted
	var id: StringName
	var requirement: StructureRequirement

	func _init(slot_id: StringName, req: StructureRequirement) -> void:
		id = slot_id
		requirement = req


## A tunnel wanted between two slots.
class Link:
	extends RefCounted
	var a: StringName
	var b: StringName
	var required: bool
	var max_length_m: float

	func _init(slot_a: StringName, slot_b: StringName, is_required: bool, length_m: float) -> void:
		a = slot_a
		b = slot_b
		required = is_required
		max_length_m = length_m


var brief: StationBrief
var rules: StationRecipeRules
var slots: Array[Slot] = []
var links: Array[Link] = []
## Site footprint radius (m), sized from the library's largest shells, the rules' spread and the apart rules.
var footprint_m: float = 0.0
## Kind to its largest shell's half-diagonal (m), from the library the recipe was built against.
var _half_diagonals: Dictionary = {}
## Why the brief cannot be built; empty when it can.
var problems: PackedStringArray = PackedStringArray()


## The recipe for [param station_brief] under [param class_rules], sized against [param library].
##
## Each requirement gives [method StructureRequirement.count_for] slots. Each link rule joins every slot of its
## first kind to the first slot of its second kind; extra slots of one kind are joined to the one before, with a
## required link, so a second habitat hangs off the first.
static func build(station_brief: StationBrief, class_rules: StationRecipeRules, library: StructureLibrary) -> CompoundRecipe:
	var recipe: CompoundRecipe = CompoundRecipe.new()
	recipe.brief = station_brief
	recipe.rules = class_rules
	recipe.problems.append_array(station_brief.problems())
	recipe.problems.append_array(class_rules.problems())
	if station_brief.station_class != class_rules.station_class:
		recipe.problems.append("brief is %s, rules are %s" % [station_brief.station_class, class_rules.station_class])
	if station_brief.crew < class_rules.crew_min or station_brief.crew > class_rules.crew_max:
		recipe.problems.append("crew %d is outside %d-%d" % [station_brief.crew, class_rules.crew_min, class_rules.crew_max])
	for req: StructureRequirement in class_rules.structures:
		if req == null:
			continue
		if library.of_kind(req.kind).is_empty():
			recipe.problems.append("the library has no %s" % req.kind)
		var n: int = req.count_for(station_brief.crew)
		for i: int in range(n):
			var slot: Slot = Slot.new(StringName("%s_%d" % [req.kind, i + 1]), req)
			recipe.slots.append(slot)
			if i > 0:
				recipe.links.append(Link.new(slot.id, StringName("%s_%d" % [req.kind, i]), true, _chain_length_m(class_rules, req.kind)))
	for rule: LinkRequirement in class_rules.links:
		if rule == null:
			continue
		var to: Slot = recipe.first_of(rule.b)
		if to == null:
			continue
		for slot: Slot in recipe.slots_of(rule.a):
			recipe.links.append(Link.new(slot.id, to.id, rule.required, rule.max_length_m))
	recipe.footprint_m = recipe._footprint(library)
	for s: Slot in recipe.slots:
		recipe._half_diagonals[s.requirement.kind] = library.largest_half_diagonal_m(s.requirement.kind)
	return recipe


## Longest link of the class, used for chaining extra slots of one kind.
static func _chain_length_m(class_rules: StationRecipeRules, kind: StringName) -> float:
	var best: float = 0.0
	for rule: LinkRequirement in class_rules.links:
		if rule != null and (rule.a == kind or rule.b == kind):
			best = maxf(best, rule.max_length_m)
	return best if best > 0.0 else 40.0


## Slots of [param kind], in order.
func slots_of(kind: StringName) -> Array[Slot]:
	var out: Array[Slot] = []
	for s: Slot in slots:
		if s.requirement.kind == kind:
			out.append(s)
	return out


## The first slot of [param kind], or null.
func first_of(kind: StringName) -> Slot:
	for s: Slot in slots:
		if s.requirement.kind == kind:
			return s
	return null


## The slot with [param slot_id], or null.
func slot(slot_id: StringName) -> Slot:
	for s: Slot in slots:
		if s.id == slot_id:
			return s
	return null


func is_valid() -> bool:
	return problems.is_empty()


## The site radius: enough ground for every slot's largest shell times the spread, and wide enough that each apart
## rule fits inside it, rounded up to a whole metre.
func _footprint(library: StructureLibrary) -> float:
	var area: float = 0.0
	for s: Slot in slots:
		area += library.largest_area_m2(s.requirement.kind)
	var radius: float = maxf(rules.min_footprint_m, sqrt(area * rules.spread / PI))
	for s: Slot in slots:
		var req: StructureRequirement = s.requirement
		if req.apart_from == &"" or req.apart_min_m <= 0.0:
			continue
		var reach: float = req.apart_min_m * 0.5 + maxf(library.largest_half_diagonal_m(req.kind), library.largest_half_diagonal_m(req.apart_from))
		radius = maxf(radius, reach)
	return ceilf(radius)


## The terrain's view of this station: one wide, loose footprint, with an attractor for each feature a slot needs or
## prefers. A preferred feature's attractor only pulls (no limit). Loose (M32.4): the relief limit holds over the
## rules' core only, and the terrain levels nothing; the late pads come from the station program ([StationPads]).
## A slot must sit within [member StructureRequirement.needs_within_m] of its feature with its whole footprint inside
## the site's, so its centre is at most the site radius less its largest shell's half-diagonal from the site's
## centre; the attractor reaches that much further, rounded down to a whole metre.
func site_entry() -> StationEntry:
	var entry: StationEntry = StationEntry.new()
	entry.id = brief.id
	entry.depth_band = brief.depth_band
	entry.footprint_m = footprint_m
	entry.max_relief_m = rules.site_max_relief_m
	entry.core_m = rules.site_core_m
	entry.levels_footprint = false
	var seen: Dictionary = {}
	for s: Slot in slots:
		var req: StructureRequirement = s.requirement
		if req.needs_feature == &"" or seen.has(req.needs_feature):
			continue
		seen[req.needs_feature] = true
		var a: FeatureAttractor = FeatureAttractor.new()
		a.feature = req.needs_feature
		a.max_m = -1.0
		if req.feature_required:
			a.max_m = floorf(footprint_m - _half_diagonals.get(req.kind, 0.0) + req.needs_within_m)
		a.weight = 1.0
		entry.attractors.append(a)
	return entry
