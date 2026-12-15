class_name StationSiter
extends RefCounted
## Step 4 of a generated station: place a recipe's structures on the terrain around the site the terrain chose
## (docs/station_generation.md, "Steps at load"), then step 5, route the tunnels between them with a [TunnelRouter].
## Works on the 10 m macro height and the feature fields; writes a [StationProgram] with structures and tunnels.
##
## Slots go in order: those needing or preferring a feature first (the dock gets first pick), then each slot linked
## to one already placed, deferring a slot whose apart rule names a kind not yet placed, larger shells first. Each
## slot takes the best-scoring shell, centre and quarter turn on a lattice around the site that passes every hard
## rule: inside the site; clear of other structures and of the dock's approach; a required feature near; its apart
## rules met; every required tunnel within length and within the climb its ramp and shaft can make; able to stand
## there (the ground's relief within the shell's tallest stilts, and a cantilever's overhang over a drop).
## The score rewards preferred site tags, a preferred feature within reach, a dock's approach over a drop, short
## tunnels, facing sockets and staying central, plus seeded noise; a structure that a slot still to place must keep
## apart from goes out toward the edge instead ([member SitingRules.apart_edge_weight]). The best-scoring spots are
## then tried with the tunnel router, best first, at most [member SitingRules.route_checks]: the first whose required
## tunnels to the structures already placed can be laid, clear of those laid before, takes the slot, and its tunnels
## are kept (#2474).
##
## Each structure's underside sits level with the highest ground under its supported part: on a stamped pad and a
## slab when the largest gap is small ([member SitingRules.slab_max_gap_m]), else on stilts.
##
## Once every slot is placed, each link both ends of which stand and that is not yet laid (the optional ones) is
## routed, nearest first. An attempt whose required tunnel cannot be routed fails like one whose slot cannot be
## placed; an optional tunnel that cannot be routed is dropped and noted in [member Result.dropped].
##
## When a slot cannot be placed the attempt fails and the ladder steps down, never back: more tries, then without
## optional structures and links, then a compact compound (each kind's smallest shell, half the gap), then the
## fallback structure alone at the centre. Same inputs and seed give the same program.

const RUNG_FIRST: int = 0
const RUNG_RETRY: int = 1
const RUNG_REQUIRED_ONLY: int = 2
const RUNG_COMPACT: int = 3
const RUNG_FALLBACK: int = 4
const RUNG_NAMES: PackedStringArray = ["first try", "retries", "required only", "compact", "fallback"]

const GRID_M: float = StationProgram.GRID_M


## What siting made: the program, the rung that made it and why earlier attempts failed.
class Result:
	extends RefCounted
	var program: StationProgram
	var rung: int = RUNG_FIRST
	var attempts: int = 0
	## Reason to the number of candidate placements it rejected, over every attempt.
	var rejections: Dictionary = {}
	## Slot to a short line on how it sits: shell, support, largest gap, site tags.
	var notes: Dictionary = {}
	var log: PackedStringArray = PackedStringArray()
	## Optional links left without a tunnel, as "a-b: why".
	var dropped: PackedStringArray = PackedStringArray()


## A structure as placed in one attempt, in world metres.
class Spot:
	extends RefCounted
	var slot: StringName
	var kind: StringName
	var def: StructureDef
	var centre: Vector2
	var turns: int
	## World rectangle of the footprint.
	var rect: Rect2
	var base_y: float
	var pad: bool
	var note: String


var recipe: CompoundRecipe
var library: StructureLibrary
var rules: SitingRules
var height: TerrainGrid
## Sediment thickness (m), for how far tunnels may sink; null reads as bare rock.
var sediment: TerrainGrid
var features: Dictionary
var centre: Vector2
var radius: float
var result: Result
## The attempt's tunnels laid so far, as each structure was placed ([method _routes]), and the sockets they took.
var _laid: Array[TunnelRouter.Route] = []
## The slots of the attempt under way.
var _slots: Array[CompoundRecipe.Slot] = []
var _used: Dictionary = {}


## Site [param station_recipe] around [param site_centre] (world x, z) on [param terrain]'s macro height and features.
static func run(station_recipe: CompoundRecipe, structure_library: StructureLibrary, siting_rules: SitingRules,
		terrain: TerrainOutput, site_centre: Vector2, seed_value: int) -> Result:
	var s: StationSiter = StationSiter.new()
	s.recipe = station_recipe
	s.library = structure_library
	s.rules = siting_rules
	s.height = terrain.height
	s.sediment = terrain.sediment
	s.features = terrain.features
	s.centre = site_centre
	s.radius = station_recipe.footprint_m
	s.result = Result.new()
	s._ladder(seed_value)
	return s.result


func _ladder(seed_value: int) -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash([seed_value, recipe.brief.id])
	for rung: int in [RUNG_FIRST, RUNG_RETRY, RUNG_REQUIRED_ONLY, RUNG_COMPACT]:
		var tries: int = 1 if rung == RUNG_FIRST else rules.tries_per_rung
		for t: int in range(tries):
			result.attempts += 1
			var spots: Array[Spot] = _attempt(rung, rng.randi())
			if spots.is_empty():
				continue
			var router: TunnelRouter = _route(spots, rung)
			if router != null:
				_finish(spots, rung, seed_value, router)
				return
	if library.structure(rules.fallback_structure) == null:
		result.log.append("no fallback structure %s in the library" % rules.fallback_structure)
		_finish([], RUNG_FALLBACK, seed_value)
		return
	_finish([_fallback_spot()], RUNG_FALLBACK, seed_value)


## The layout template for [param def] in [param slot]: one of the pairs the fit table proved (step 3), chosen by the
## seed and the slot, never from the siting stream, so the choice cannot move a structure. Empty when none fits.
static func pick_layout(def: StructureDef, slot: StringName, seed_value: int) -> StringName:
	if def.layouts.is_empty():
		return &""
	return def.layouts[absi(hash([seed_value, slot])) % def.layouts.size()]


func _finish(spots: Array[Spot], rung: int, seed_value: int, router: TunnelRouter = null) -> void:
	var p: StationProgram = StationProgram.new()
	p.station_id = recipe.brief.id
	p.seed_value = seed_value
	p.rung = rung
	for s: Spot in spots:
		var placed: StationProgram.Placed = StationProgram.Placed.new()
		placed.slot = s.slot
		placed.structure = s.def.id
		placed.layout = pick_layout(s.def, s.slot, seed_value)
		placed.cell = Vector2i(roundi(s.centre.x / GRID_M), roundi(s.centre.y / GRID_M))
		placed.base_cm = roundi(s.base_y * 100.0)
		placed.turns = s.turns
		placed.pad = s.pad
		p.structures.append(placed)
		result.notes[s.slot] = s.note
	if router != null:
		for r: TunnelRouter.Route in router.routes:
			var t: StationProgram.Tunnel = StationProgram.Tunnel.new()
			t.a_slot = r.a_slot
			t.a_socket = r.a_socket
			t.b_slot = r.b_slot
			t.b_socket = r.b_socket
			t.set_geometry(r.vertices, r.radius, r.knots)
			p.tunnels.append(t)
	result.program = p
	result.rung = rung
	result.log.append("%s: rung %d (%s) after %d attempts" % [recipe.brief.id, rung, RUNG_NAMES[rung], result.attempts])


## One attempt: every slot of the rung's recipe placed, or empty when one cannot be.
func _attempt(rung: int, attempt_seed: int) -> Array[Spot]:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = attempt_seed
	var slots: Array[CompoundRecipe.Slot] = []
	for s: CompoundRecipe.Slot in recipe.slots:
		if rung < RUNG_REQUIRED_ONLY or s.requirement.required:
			slots.append(s)
	var placed: Array[Spot] = []
	_slots = slots
	_laid = []
	_used = {}
	for slot: CompoundRecipe.Slot in _order(slots, rung >= RUNG_RETRY, rng):
		var before: Dictionary = result.rejections.duplicate()
		var spot: Spot = _place(slot, placed, rung, rng)
		if spot == null:
			result.log.append("rung %d: could not place %s (%s)" % [rung, slot.id, _why(before)])
			return []
		placed.append(spot)
	return placed


## Step 5: route the tunnels between [param spots]. The router holding them, or null when a required one cannot be
## routed. Optional links are left out from [constant RUNG_REQUIRED_ONLY] on, as siting leaves them.
func _route(spots: Array[Spot], rung: int) -> TunnelRouter:
	var router: TunnelRouter = TunnelRouter.make(rules.kit(), height, centre, radius, spots, rules, sediment)
	router.routes = _laid.duplicate()
	router.used = _used.duplicate(true)
	var links: Array = []
	for l: CompoundRecipe.Link in recipe.links:
		if (not l.required and rung >= RUNG_REQUIRED_ONLY) or _spot(spots, l.a) == null or _spot(spots, l.b) == null:
			continue
		if _is_laid(l):
			continue
		var d: float = _spot(spots, l.a).centre.distance_to(_spot(spots, l.b).centre)
		links.append([0 if l.required else 1, d, String(l.a), String(l.b), l])
	links.sort_custom(func(x: Array, y: Array) -> bool: return _less(x.slice(0, 4), y.slice(0, 4)))
	var dropped: PackedStringArray = PackedStringArray()
	for e: Array in links:
		var l: CompoundRecipe.Link = e[4]
		if router.link(l.a, l.b, l.max_length_m) != null:
			continue
		if l.required:
			_reject("tunnel not routed")
			result.log.append("rung %d: no tunnel %s-%s (%s)" % [rung, l.a, l.b, router.reason])
			return null
		dropped.append("%s-%s: %s" % [l.a, l.b, router.reason])
	result.dropped = dropped
	return router


## Placement order (see the class description). With [param shuffle], slots of equal standing are taken in a
## seeded order so retries explore other arrangements.
func _order(slots: Array[CompoundRecipe.Slot], shuffle: bool, rng: RandomNumberGenerator) -> Array[CompoundRecipe.Slot]:
	var left: Array[CompoundRecipe.Slot] = slots.duplicate()
	var out: Array[CompoundRecipe.Slot] = []
	var done: Dictionary = {}
	var kinds_done: Dictionary = {}
	while not left.is_empty():
		var best: CompoundRecipe.Slot = null
		var best_key: Array = []
		for s: CompoundRecipe.Slot in left:
			var req: StructureRequirement = s.requirement
			var linked: bool = false
			for l: CompoundRecipe.Link in recipe.links:
				linked = linked or (l.a == s.id and done.has(l.b)) or (l.b == s.id and done.has(l.a))
			var waits: bool = req.apart_from != &"" and not kinds_done.has(req.apart_from)
			var key: Array = [
				0 if req.needs_feature != &"" else 1,
				0 if (linked or done.is_empty()) else 1,
				1 if waits else 0,
				-library.largest_area_m2(req.kind),
				rng.randf() if shuffle else 0.0,
			]
			if best == null or _less(key, best_key):
				best = s
				best_key = key
		out.append(best)
		left.erase(best)
		done[best.id] = true
		kinds_done[best.requirement.kind] = true
	return out


## Lexicographic a < b over two arrays of numbers.
static func _less(a: Array, b: Array) -> bool:
	for i: int in range(mini(a.size(), b.size())):
		if a[i] != b[i]:
			return a[i] < b[i]
	return a.size() < b.size()


## The best spot for [param slot] given what is [param placed], or null.
func _place(slot: CompoundRecipe.Slot, placed: Array[Spot], rung: int, rng: RandomNumberGenerator) -> Spot:
	var req: StructureRequirement = slot.requirement
	var defs: Array[StructureDef] = library.of_kind(req.kind)
	if rung == RUNG_COMPACT and not defs.is_empty():
		var smallest: StructureDef = defs[0]
		for d: StructureDef in defs:
			if d.area_m2() < smallest.area_m2():
				smallest = d
		defs = [smallest]
	var gap: float = rules.gap_m * (0.5 if rung == RUNG_COMPACT else 1.0)
	var found: Array = []
	var steps: int = int(floor(radius / rules.search_step_m))
	for di: int in range(-steps, steps + 1):
		for dj: int in range(-steps, steps + 1):
			var c: Vector2 = centre + Vector2(di, dj) * rules.search_step_m
			if c.distance_to(centre) > radius:
				continue
			for def: StructureDef in defs:
				for turns: int in range(4):
					var spot: Spot = _try(slot, def, c, turns, placed, gap, rung)
					if spot == null:
						continue
					var score: float = _score(slot, spot, placed, rung) + rng.randf() * rules.noise
					found.append([-score, found.size(), spot])
	# Best first; the first whose required tunnels the router can lay now ([method _routes]) takes the slot.
	found.sort_custom(func(x: Array, y: Array) -> bool: return _less(x.slice(0, 2), y.slice(0, 2)))
	for k: int in range(mini(found.size(), rules.route_checks)):
		var spot: Spot = found[k][2]
		if _routes(spot, placed, rung):
			return spot
		_reject("its tunnels would not route")
	return null


## True when every required tunnel between [param spot] and a structure already [param placed] can be routed now,
## clear of the tunnels laid before it ([TunnelRouter]); they are then laid too. The siter's quick checks pass spots
## the router cannot serve (#2474).
func _routes(spot: Spot, placed: Array[Spot], rung: int) -> bool:
	var router: TunnelRouter = null
	for l: CompoundRecipe.Link in recipe.links:
		if not l.required or (l.a != spot.slot and l.b != spot.slot):
			continue
		if _spot(placed, l.b if l.a == spot.slot else l.a) == null:
			continue
		if router == null:
			var all: Array[Spot] = placed.duplicate()
			all.append(spot)
			router = TunnelRouter.make(rules.kit(), height, centre, radius, all, rules, sediment)
			router.routes = _laid.duplicate()
			router.used = _used.duplicate(true)
			router.expansion_cap = rules.route_check_expansions
		if router.link(l.a, l.b, l.max_length_m) == null:
			return false
	if router != null:
		_laid = router.routes
		_used = router.used
	return true


## The reasons counted since [param before] (a copy of the rejections), most first: why a slot found no spot.
func _why(before: Dictionary) -> String:
	var counts: Array = []
	for reason: String in result.rejections:
		var n: int = int(result.rejections[reason]) - int(before.get(reason, 0))
		if n > 0:
			counts.append([-n, reason])
	counts.sort()
	var parts: PackedStringArray = PackedStringArray()
	for c: Array in counts.slice(0, 3):
		parts.append("%s %d" % [c[1], -int(c[0])])
	return ", ".join(parts)


func _reject(reason: String) -> Spot:
	result.rejections[reason] = int(result.rejections.get(reason, 0)) + 1
	return null


## The spot if [param def] may stand at [param c] turned [param turns], else null (the reason is counted).
func _try(slot: CompoundRecipe.Slot, def: StructureDef, c: Vector2, turns: int, placed: Array[Spot], gap: float,
		rung: int) -> Spot:
	var req: StructureRequirement = slot.requirement
	var rect: Rect2 = _rect(def, c, turns)
	for corner: Vector2 in [rect.position, rect.end, Vector2(rect.position.x, rect.end.y), Vector2(rect.end.x, rect.position.y)]:
		if corner.distance_to(centre) > radius:
			return _reject("outside the site")
	for p: Spot in placed:
		if rect.grow(gap).intersects(p.rect):
			return _reject("too close to another structure")
		if p.kind == &"dock" and _approach(p).intersects(rect):
			return _reject("in the dock's approach")
		if req.apart_from == p.kind and c.distance_to(p.centre) < req.apart_min_m:
			return _reject("apart rule")
		var theirs: StructureRequirement = recipe.slot(p.slot).requirement
		if theirs.apart_from == req.kind and c.distance_to(p.centre) < theirs.apart_min_m:
			return _reject("apart rule")
	if req.needs_feature != &"" and req.feature_required:
		var field: TerrainGrid = features.get(req.needs_feature) as TerrainGrid
		if field == null or field.sample(c.x, c.y) > req.needs_within_m:
			return _reject("too far from %s" % req.needs_feature)
	for l: CompoundRecipe.Link in recipe.links:
		if not l.required and rung >= RUNG_REQUIRED_ONLY:
			continue
		var other: StringName = l.b if l.a == slot.id else (l.a if l.b == slot.id else &"")
		var p: Spot = _spot(placed, other)
		if p == null or not l.required:
			continue
		if _link(def, c, turns, p)[0] > l.max_length_m:
			return _reject("tunnel too long")
	var spot: Spot = Spot.new()
	spot.slot = slot.id
	spot.kind = req.kind
	spot.def = def
	spot.centre = c
	spot.turns = turns
	spot.rect = rect
	if not _stand(spot):
		return null
	var kit: TunnelKit = rules.kit()
	for l: CompoundRecipe.Link in recipe.links:
		var other: StringName = l.b if l.a == slot.id else (l.a if l.b == slot.id else &"")
		var p: Spot = _spot(placed, other)
		if p == null or not l.required:
			continue
		if not kit.climbable(float(_link(def, c, turns, p)[0]), spot.base_y - p.base_y):
			return _reject("tunnel too steep")
		if not _turnable(spot, p, placed, l.max_length_m * kit.detour_max):
			return _reject("no room for the tunnel to turn")
	if def.kind == &"dock":
		for p: Spot in placed:
			if _approach(spot).intersects(p.rect):
				return _reject("in the dock's approach")
	return spot


## Decide the base: floor height, pad, and whether the structure can stand at all. False when it cannot.
func _stand(spot: Spot) -> bool:
	var def: StructureDef = spot.def
	var support_rect: Rect2 = spot.rect
	var overhang_rect: Rect2 = Rect2()
	if def.support == &"cantilever":
		var parts: Array[Rect2] = _split_front(def, spot.centre, spot.turns, def.overhang_cells * GRID_M)
		overhang_rect = parts[0]
		support_rect = parts[1]
	var gap: float = _ground(spot, support_rect)
	if gap > rules.slab_max_gap_m and gap > def.stilt_max_m:
		_reject("too much relief for stilts")
		return false
	if def.support == &"cantilever" and _mean_ground(overhang_rect) > spot.base_y - rules.drop_min_m:
		_reject("overhang not over a drop")
		return false
	return true


## Sets [param spot]'s base and support from the ground under [param rect]: its underside level with the highest
## ground, on a pad and slab when the largest gap is small, else on stilts. Returns that largest gap (m).
func _ground(spot: Spot, rect: Rect2) -> float:
	var hs: PackedFloat32Array = _samples(rect)
	var lo: float = INF
	var hi: float = -INF
	for h: float in hs:
		lo = minf(lo, h)
		hi = maxf(hi, h)
	var gap: float = hi - lo
	spot.pad = gap <= rules.slab_max_gap_m
	spot.base_y = hi + (rules.slab_m if spot.pad else rules.stilt_clearance_m)
	spot.note = "%s, %s, gap %.1f m" % [spot.def.id if spot.def != null else &"", "pad and slab" if spot.pad else "stilts", gap]
	if spot.def != null and spot.def.support == &"cantilever":
		spot.note += ", cantilever"
	return gap


## Site tags the ground gives [param spot]: flat or slope by relief under it, edge when the ground ahead of its
## front drops away, sheltered when a rise stands between it and every habitat placed.
func _site_tags(spot: Spot, placed: Array[Spot]) -> Array[StringName]:
	var tags: Array[StringName] = []
	var hs: PackedFloat32Array = _samples(spot.rect)
	var lo: float = INF
	var hi: float = -INF
	for h: float in hs:
		lo = minf(lo, h)
		hi = maxf(hi, h)
	tags.append(&"flat" if hi - lo <= 1.5 else &"slope")
	var ahead: Rect2 = _ahead(spot, rules.edge_look_m, spot.def.size_m().x)
	if _mean_ground(ahead) <= spot.base_y - rules.drop_min_m:
		tags.append(&"edge")
	var habitats: int = 0
	var sheltered: int = 0
	for p: Spot in placed:
		if p.kind != &"habitat":
			continue
		habitats += 1
		var top: float = maxf(p.base_y, spot.base_y) + rules.shelter_min_m
		for k: int in range(1, 10):
			if height.sample(lerpf(spot.centre.x, p.centre.x, k / 10.0), lerpf(spot.centre.y, p.centre.y, k / 10.0)) >= top:
				sheltered += 1
				break
	if habitats > 0 and sheltered == habitats:
		tags.append(&"sheltered")
	return tags


func _score(slot: CompoundRecipe.Slot, spot: Spot, placed: Array[Spot], rung: int) -> float:
	var req: StructureRequirement = slot.requirement
	var score: float = 0.0
	var tags: Array[StringName] = _site_tags(spot, placed)
	for t: StringName in req.prefers_tags:
		if tags.has(t):
			score += rules.tag_weight
	for t: StringName in spot.def.site_tags:
		if tags.has(t):
			score += rules.tag_weight * 0.5
	for l: CompoundRecipe.Link in recipe.links:
		if not l.required and rung >= RUNG_REQUIRED_ONLY:
			continue
		var other: StringName = l.b if l.a == slot.id else (l.a if l.b == slot.id else &"")
		var p: Spot = _spot(placed, other)
		if p == null:
			continue
		var link: Array = _link(spot.def, spot.centre, spot.turns, p)
		score -= float(link[0]) * rules.link_weight
		score += float(link[1]) * rules.facing_weight
		if not l.required and float(link[0]) > l.max_length_m:
			score -= rules.tag_weight
	if req.needs_feature != &"" and not req.feature_required:
		var field: TerrainGrid = features.get(req.needs_feature) as TerrainGrid
		if field != null:
			var d: float = field.sample(spot.centre.x, spot.centre.y)
			if d <= req.needs_within_m:
				score += rules.feature_weight
			elif is_finite(d):
				score -= (d - req.needs_within_m) * rules.feature_falloff
	if spot.def.kind == &"dock" and _mean_ground(_approach(spot)) <= spot.base_y - rules.drop_min_m:
		score += rules.drop_weight
		tags.append(&"approach over a drop")
	score -= spot.centre.distance_to(centre) * rules.centre_weight
	if _apart_pending(slot, placed):
		score += spot.centre.distance_to(centre) * rules.apart_edge_weight
		tags.append(&"apart pending")
	spot.note += ", " + ",".join(PackedStringArray(tags))
	return score


## True when a slot of the attempt not yet in [param placed] has an apart rule with [param slot]'s kind, either way.
func _apart_pending(slot: CompoundRecipe.Slot, placed: Array[Spot]) -> bool:
	var kind: StringName = slot.requirement.kind
	for s: CompoundRecipe.Slot in _slots:
		if s == slot or _spot(placed, s.id) != null:
			continue
		var theirs: bool = s.requirement.apart_from == kind
		var ours: bool = slot.requirement.apart_from != &"" and slot.requirement.apart_from == s.requirement.kind
		if theirs or ours:
			return true
	return false


func _fallback_spot() -> Spot:
	var def: StructureDef = library.structure(rules.fallback_structure)
	var spot: Spot = Spot.new()
	spot.slot = &"fallback_1"
	spot.kind = def.kind if def != null else &""
	spot.def = def
	spot.centre = centre
	spot.turns = 0
	spot.rect = _rect(def, centre, 0)
	_ground(spot, spot.rect)
	spot.note += ", fallback"
	return spot


# --- Geometry ---------------------------------------------------------------------------------------------------

## Local (x, z) from the footprint centre rotated by [param turns] quarter turns about +Y: x' = z, z' = -x per turn.
static func rotate(v: Vector2, turns: int) -> Vector2:
	match posmod(turns, 4):
		1:
			return Vector2(v.y, -v.x)
		2:
			return Vector2(-v.x, -v.y)
		3:
			return Vector2(-v.y, v.x)
	return v


## World rectangle of [param def]'s footprint centred on [param c], turned [param turns].
static func _rect(def: StructureDef, c: Vector2, turns: int) -> Rect2:
	var s: Vector2 = def.size_m()
	if turns % 2 == 1:
		s = Vector2(s.y, s.x)
	return Rect2(c - s * 0.5, s)


## The world rectangle of a local box (min corner, size, in the structure's frame centred on its footprint).
static func _local_rect(c: Vector2, turns: int, local_min: Vector2, local_size: Vector2) -> Rect2:
	var a: Vector2 = c + rotate(local_min, turns)
	var b: Vector2 = c + rotate(local_min + local_size, turns)
	return Rect2(Vector2(minf(a.x, b.x), minf(a.y, b.y)), (a - b).abs())


## [front strip of [param depth_m], the rest] of the footprint, in world rectangles.
static func _split_front(def: StructureDef, c: Vector2, turns: int, depth_m: float) -> Array[Rect2]:
	var s: Vector2 = def.size_m()
	var front: Rect2 = _local_rect(c, turns, Vector2(-s.x * 0.5, -s.y * 0.5), Vector2(s.x, depth_m))
	var back: Rect2 = _local_rect(c, turns, Vector2(-s.x * 0.5, -s.y * 0.5 + depth_m), Vector2(s.x, s.y - depth_m))
	return [front, back]


## A strip [param length_m] long ahead of the front, [param width_m] wide, centred on the front's middle.
static func _ahead(spot: Spot, length_m: float, width_m: float) -> Rect2:
	var s: Vector2 = spot.def.size_m()
	return _local_rect(spot.centre, spot.turns, Vector2(-width_m * 0.5, -s.y * 0.5 - length_m), Vector2(width_m, length_m))


## The water the sub approaches a dock through, ahead of its collar.
func _approach(dock: Spot) -> Rect2:
	return approach_rect(dock.def, dock.centre, dock.turns, rules)


# --- Public geometry, for views such as the Station Lab ----------------------------------------------------------

## World rectangle (x, z) of [param def]'s footprint centred on [param c], turned [param turns].
static func footprint_rect(def: StructureDef, c: Vector2, turns: int) -> Rect2:
	return _rect(def, c, turns)


## World rectangle (x, z) of the clear water ahead of a dock's collar that the sub approaches through.
static func approach_rect(def: StructureDef, c: Vector2, turns: int, siting_rules: SitingRules) -> Rect2:
	var collar: Vector2 = Vector2.ZERO
	for so: StructureSocket in def.sockets_of(&"collar"):
		collar = _socket_local(def, so)
	var s: Vector2 = def.size_m()
	var w: float = siting_rules.approach_width_m
	return _local_rect(c, turns, Vector2(collar.x - w * 0.5, -s.y * 0.5 - siting_rules.approach_length_m),
		Vector2(w, siting_rules.approach_length_m))


## World rectangle (x, z) of the part of [param def]'s footprint that bears on the ground: all of it, or a cantilever's
## footprint less its overhang.
static func support_rect(def: StructureDef, c: Vector2, turns: int) -> Rect2:
	if def.support != &"cantilever":
		return _rect(def, c, turns)
	return _split_front(def, c, turns, def.overhang_cells * GRID_M)[1]


## World rectangle (x, z) of a cantilevered shell's overhang; empty for a grounded one.
static func overhang_rect(def: StructureDef, c: Vector2, turns: int) -> Rect2:
	if def.support != &"cantilever":
		return Rect2()
	return _split_front(def, c, turns, def.overhang_cells * GRID_M)[0]


## World position (x, z) of [param so] on [param def] centred on [param c], turned [param turns].
static func socket_world(def: StructureDef, c: Vector2, turns: int, so: StructureSocket) -> Vector2:
	return c + rotate(_socket_local(def, so), turns)


## World outward direction (x, z) of [param so] turned [param turns].
static func socket_facing(so: StructureSocket, turns: int) -> Vector2:
	return rotate(_facing(so), turns)


## A socket's position from the footprint's centre, in the structure's frame (m).
static func _socket_local(def: StructureDef, so: StructureSocket) -> Vector2:
	var s: Vector2 = def.size_m()
	return Vector2(so.cell.x * GRID_M - s.x * 0.5, so.cell.y * GRID_M - s.y * 0.5)


## The outward direction of a socket in the structure's frame.
static func _facing(so: StructureSocket) -> Vector2:
	return [Vector2(0, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0)][so.facing]


## [shortest socket-to-socket distance (m), how well that pair faces each other (-1 to 1)] between [param def] at
## [param c] turned [param turns] and the placed spot [param p], over their tunnel sockets.
static func _link(def: StructureDef, c: Vector2, turns: int, p: Spot) -> Array:
	var best: float = INF
	var facing: float = -1.0
	for a: StructureSocket in def.sockets_of(&"tunnel"):
		var pa: Vector2 = c + rotate(_socket_local(def, a), turns)
		var fa: Vector2 = rotate(_facing(a), turns)
		for b: StructureSocket in p.def.sockets_of(&"tunnel"):
			var pb: Vector2 = p.centre + rotate(_socket_local(p.def, b), p.turns)
			var fb: Vector2 = rotate(_facing(b), p.turns)
			var d: float = pa.distance_to(pb)
			if d < best:
				best = d
				var dir: Vector2 = (pb - pa).normalized() if d > 0.0 else fa
				facing = (fa.dot(dir) - fb.dot(dir)) * 0.5
	return [best, facing]


## True when a tunnel from [param a] to [param b] could turn at the kit's radius between them, clear of the others
## [param placed], and no longer than [param limit] m ([method TunnelRouter.turnable]).
func _turnable(a: Spot, b: Spot, placed: Array[Spot], limit: float) -> bool:
	var pa: PackedVector2Array = PackedVector2Array()
	var fa: PackedVector2Array = PackedVector2Array()
	for so: StructureSocket in a.def.sockets_of(&"tunnel"):
		pa.append(a.centre + rotate(_socket_local(a.def, so), a.turns))
		fa.append(rotate(_facing(so), a.turns))
	var pb: PackedVector2Array = PackedVector2Array()
	var fb: PackedVector2Array = PackedVector2Array()
	for so: StructureSocket in b.def.sockets_of(&"tunnel"):
		pb.append(b.centre + rotate(_socket_local(b.def, so), b.turns))
		fb.append(rotate(_facing(so), b.turns))
	var others: Array[Rect2] = []
	for o: Spot in placed:
		if o != a and o != b:
			others.append(o.rect)
	var kit: TunnelKit = rules.kit()
	var pads: Array[TerrainStamp] = StationPads.structure_stamps(a.def, a.centre, a.turns, a.base_y, a.pad, rules)
	pads.append_array(StationPads.structure_stamps(b.def, b.centre, b.turns, b.base_y, b.pad, rules))
	var lo: float = minf(a.base_y, b.base_y)
	var hi: float = maxf(a.base_y, b.base_y)
	var reach: Callable = func(q: Vector2, from_port: float) -> bool:
		return TunnelRouter.within_reach(kit, TunnelRouter.ground_with(height, sediment, pads, kit, q), from_port, lo, hi)
	return TunnelRouter.turnable(kit, pa, fa, a.rect, pb, fb, b.rect, others, reach, limit)


## True when the tunnel of [param l] was laid as its structures were placed.
func _is_laid(l: CompoundRecipe.Link) -> bool:
	for r: TunnelRouter.Route in _laid:
		if (r.a_slot == l.a and r.b_slot == l.b) or (r.a_slot == l.b and r.b_slot == l.a):
			return true
	return false


func _spot(placed: Array[Spot], slot_id: StringName) -> Spot:
	for p: Spot in placed:
		if p.slot == slot_id:
			return p
	return null


## Ground heights over [param r] every [member SitingRules.sample_step_m], edges included.
func _samples(r: Rect2) -> PackedFloat32Array:
	var out: PackedFloat32Array = PackedFloat32Array()
	var nx: int = maxi(1, ceili(r.size.x / rules.sample_step_m))
	var nz: int = maxi(1, ceili(r.size.y / rules.sample_step_m))
	for i: int in range(nx + 1):
		for j: int in range(nz + 1):
			out.append(height.sample(r.position.x + r.size.x * i / nx, r.position.y + r.size.y * j / nz))
	return out


func _mean_ground(r: Rect2) -> float:
	var hs: PackedFloat32Array = _samples(r)
	var sum: float = 0.0
	for h: float in hs:
		sum += h
	return sum / hs.size()
