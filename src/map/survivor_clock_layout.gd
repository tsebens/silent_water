class_name SurvivorClockLayout
extends RefCounted
## Lays survivor clocks out so none overlap: a clock close to another is pushed
## sideways (+x) until they sit side by side. Deterministic: clocks are placed in
## order of x (ties by index), each moved right past any placed clock it overlaps.
## A clock overlapping nothing does not move.

const EPSILON: float = 1e-6


## Centres and sizes (same length, display units) in; laid-out centres out, in input order.
static func layout(centers: Array[Vector2], sizes: Array[Vector2]) -> Array[Vector2]:
	var n: int = centers.size()
	var order: Array[int] = []
	for i: int in n:
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool:
		if centers[a].x != centers[b].x:
			return centers[a].x < centers[b].x
		return a < b)
	var out: Array[Vector2] = centers.duplicate()
	var placed: Array[int] = []
	for i: int in order:
		var moved: bool = true
		while moved:
			moved = false
			for j: int in placed:
				if overlaps(out[i], sizes[i], out[j], sizes[j]):
					out[i].x = out[j].x + (sizes[i].x + sizes[j].x) * 0.5
					moved = true
		placed.append(i)
	return out


static func overlaps(ca: Vector2, sa: Vector2, cb: Vector2, sb: Vector2) -> bool:
	return absf(ca.x - cb.x) < (sa.x + sb.x) * 0.5 - EPSILON \
			and absf(ca.y - cb.y) < (sa.y + sb.y) * 0.5 - EPSILON
