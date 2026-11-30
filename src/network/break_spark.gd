class_name BreakSpark
extends SplicePoint
## A [SplicePoint] placed at a line's break position, from the layout record.


## Build at the break of [param line] (null-safe: returns null for an unbroken line).
static func at_break(line: NetworkLine) -> BreakSpark:
	if line == null or not line.has_break():
		return null
	var scene: PackedScene = load("res://src/network/break_spark.tscn") as PackedScene
	var b: BreakSpark = scene.instantiate() as BreakSpark
	b.line_id = line.id
	b.position = position_along(line.polyline, line.break_at_m)
	return b


## Point at [param distance] metres along a polyline (clamped to its ends).
static func position_along(polyline: PackedVector3Array, distance: float) -> Vector3:
	if polyline.is_empty():
		return Vector3.ZERO
	var left: float = maxf(distance, 0.0)
	for i: int in range(polyline.size() - 1):
		var seg: float = polyline[i].distance_to(polyline[i + 1])
		if left <= seg and seg > 0.0:
			return polyline[i].lerp(polyline[i + 1], left / seg)
		left -= seg
	return polyline[polyline.size() - 1]
