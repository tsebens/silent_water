class_name CableBed
extends RefCounted
## The cables already laid in one place, indexed by where they lie, so a cable laid after them drapes over those it
## crosses. Cables are laid heaviest first.

## Cell (m) of the index of laid cable segments.
const CELL_M: float = 2.0

var _runs: Dictionary = {}  # run id -> CableRun
var _laid: Dictionary = {}  # Vector2i cell -> PackedInt32Array of (run id, sample) pairs: the segments laid there


func clear() -> void:
	_runs.clear()
	_laid.clear()


## Enter the segments of [param l], seated, so a cable laid after it can find where it crosses.
func add(l: CableRun) -> void:
	_runs[l.id] = l
	var reach: float = l.radius * 2.0
	for k: int in range(l.xz.size() - 1):
		var a: Vector2 = l.xz[k]
		var b: Vector2 = l.xz[k + 1]
		var c0: Vector2i = Vector2i(((a.min(b) - Vector2(reach, reach)) / CELL_M).floor())
		var c1: Vector2i = Vector2i(((a.max(b) + Vector2(reach, reach)) / CELL_M).floor())
		for cz: int in range(c0.y, c1.y + 1):
			for cx: int in range(c0.x, c1.x + 1):
				var cell: Vector2i = Vector2i(cx, cz)
				var held: PackedInt32Array = _laid.get(cell, PackedInt32Array()) as PackedInt32Array
				held.append(l.id)
				held.append(k)
				_laid[cell] = held


## The lowest the centre of [param l] can sit at [param at] for the cables laid before it: the top of any it passes
## over, plus its own radius. -INF where it crosses none.
func support(l: CableRun, at: Vector2) -> float:
	var held: Variant = _laid.get(Vector2i((at / CELL_M).floor()))
	if held == null:
		return -INF
	var pairs: PackedInt32Array = held as PackedInt32Array
	var best: float = -INF
	for i: int in range(0, pairs.size(), 2):
		if pairs[i] == l.id:
			continue
		var other: CableRun = _runs[pairs[i]] as CableRun
		var k: int = pairs[i + 1]
		var a: Vector2 = other.xz[k]
		var ab: Vector2 = other.xz[k + 1] - a
		var len2: float = ab.length_squared()
		var t: float = clampf((at - a).dot(ab) / len2, 0.0, 1.0) if len2 > 0.0 else 0.0
		if (a + ab * t).distance_to(at) <= l.radius + other.radius:
			best = maxf(best, lerpf(other.points[k].y, other.points[k + 1].y, t) + other.radius + l.radius)
	return best
