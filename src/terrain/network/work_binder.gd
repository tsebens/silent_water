class_name WorkBinder
extends RefCounted
## Binds junction work items bought by composition (splice a break, reset a breaker, replace a blown breaker) to a
## real line or breaker, and makes that line or breaker faulty so the job exists on the map.
##
## The pick prefers a target whose loss cuts off the most of the dive's needed sites from every power source, so the
## job makes sense on the map. Targets already seeded dead (a dead spot with no job) and targets already bound are
## used only when nothing else is left, so binding never refuses. Ties are broken by a seeded shuffle.

const _SEED_SALT: int = 0x3B1D0A57
## A break sits this far (as a fraction of the line) from either end, at the nearest.
const BREAK_MARGIN: float = 0.15

## One work item to bind: its id in the dive composition and the kind of fix it asks for.
class Request:
	extends RefCounted
	var work_id: StringName = &""
	var kind: NetworkBinding.Kind = NetworkBinding.Kind.SPLICE_BREAK

	static func make(id: StringName, k: NetworkBinding.Kind) -> Request:
		var r: Request = Request.new()
		r.work_id = id
		r.kind = k
		return r


## Bind every request. [param needed_sites] are the ids of sites the dive's other work needs. Mutates
## [param layout]'s record: appends bindings and sets the bound line or breaker faulty. Returns the bindings.
static func bind(layout: JunctionLayout.Result, requests: Array[Request], needed_sites: Array[StringName],
		seed_value: int) -> Array[NetworkBinding]:
	var out: Array[NetworkBinding] = []
	var rec: NetworkRecord = layout.record
	if rec.lines.is_empty():
		return out
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value ^ _SEED_SALT
	var needed: PackedInt32Array = PackedInt32Array()
	for sid: StringName in needed_sites:
		if layout.site_junction.has(sid):
			needed.append(layout.site_junction[sid])
	var seeded_dead: Dictionary = {}
	for l: NetworkLine in rec.lines:
		if not l.live:
			seeded_dead[l.id] = true
	var bound_lines: Dictionary = {}
	for req: Request in requests:
		var order: Array[int] = []
		for l: NetworkLine in rec.lines:
			order.append(l.id)
		_shuffle(order, rng)
		var pick: int = _pick(rec, order, needed, bound_lines, seeded_dead)
		var line: NetworkLine = rec.line(pick)
		var b: NetworkBinding = NetworkBinding.new()
		b.work_id = req.work_id
		b.kind = req.kind
		b.line_id = pick
		bound_lines[pick] = true
		if req.kind == NetworkBinding.Kind.SPLICE_BREAK:
			NetworkState.break_line(line, rng)
		else:
			var ends: Array[int] = []
			if line.from_junction >= 0:
				ends.append(line.from_junction)
			if line.to_junction >= 0:
				ends.append(line.to_junction)
			b.junction_id = ends[rng.randi_range(0, ends.size() - 1)]
			var state: int = NetworkJunction.BreakerState.TRIPPED if req.kind == NetworkBinding.Kind.RESET_BREAKER \
					else NetworkJunction.BreakerState.BLOWN
			NetworkState.fault_breaker(rec, line, b.junction_id, state)
		rec.bindings.append(b)
		out.append(b)
	return out


## The line id to bind: highest count of newly cut-off needed sites among the unbound live lines, falling back to
## dead or already-bound ones. [param order] is the tie-break order.
static func _pick(rec: NetworkRecord, order: Array[int], needed: PackedInt32Array, bound: Dictionary,
		seeded_dead: Dictionary) -> int:
	var base: int = _cut_off(rec, needed, -1)
	var best: int = -1
	var best_score: int = -1
	var best_tier: int = 3
	for id: int in order:
		var tier: int = 0
		if bound.has(id):
			tier = 2
		elif seeded_dead.has(id):
			tier = 1
		if tier > best_tier:
			continue
		var score: int = _cut_off(rec, needed, id) - base if tier == 0 else 0
		if tier < best_tier or score > best_score:
			best = id
			best_tier = tier
			best_score = score
	return best


## How many of the junctions in [param needed] cannot reach a source over live lines other than [param skip].
static func _cut_off(rec: NetworkRecord, needed: PackedInt32Array, skip: int) -> int:
	if needed.is_empty():
		return 0
	var powered: Dictionary = NetworkState.powered_junctions(rec, skip)
	var n: int = 0
	for j: int in needed:
		if not powered.has(j):
			n += 1
	return n


static func _shuffle(a: Array[int], rng: RandomNumberGenerator) -> void:
	for i: int in range(a.size() - 1, 0, -1):
		var k: int = rng.randi_range(0, i)
		var t: int = a[i]
		a[i] = a[k]
		a[k] = t
