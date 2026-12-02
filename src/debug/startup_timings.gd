class_name StartupTimings
extends RefCounted
## Start-up timing table: named marks from launch to "the crew can move", written to the log in one block.
## Each row is the time since the previous mark; the rows sum to the total. Detail rows (such as the terrain
## generator's own stage timings) are listed under the table and are not summed. Idle cost is one bool check:
## after [method finish] (or before [method begin]) every call returns at once.

static var _active: bool = false
static var _marks: Array = []  # [[name, ticks_msec], ...] in call order
static var _details: Array = []  # [[name, ms], ...]
static var _origin_ms: int = 0


## Starts a run. Time zero is process launch (engine boot counts as the first row).
static func begin() -> void:
	if _active:
		return
	_active = true
	_marks = []
	_details = []
	_origin_ms = 0
	_marks.append(["engine_boot", Time.get_ticks_msec()])


static func is_active() -> bool:
	return _active


## Records that the step called [param step] has just ended. [param waiting] marks a step that was spent waiting
## on a worker (frames kept running), so [method longest_step_ms] leaves it out.
static func mark(step: String, waiting: bool = false) -> void:
	if not _active:
		return
	_marks.append([step, Time.get_ticks_msec(), waiting])


## Forgets the run in progress, if any, so the next [method begin] starts a new one (tests).
static func reset() -> void:
	_active = false
	_marks = []
	_details = []


## The longest main-thread step so far, in ms: the biggest gap between marks, not counting engine boot or marks
## flagged as waiting. 0 when nothing is recorded. This is the longest the window could have frozen.
static func longest_step_ms() -> int:
	var longest: int = 0
	for i: int in range(1, _marks.size()):
		var m: Array = _marks[i]
		if m.size() > 2 and m[2] as bool:
			continue
		longest = maxi(longest, (m[1] as int) - ((_marks[i - 1] as Array)[1] as int))
	return longest


## A detail line under the table (not summed), e.g. one terrain stage.
static func detail(step: String, ms: float) -> void:
	if not _active:
		return
	_details.append([step, ms])


## Prints the table and goes inert. No-op when not active.
static func finish(step: String = "") -> void:
	if not _active:
		return
	if step != "":
		mark(step)
	print(format_table(_marks, _details, _origin_ms))
	_active = false
	_marks = []
	_details = []


## The table text. [param marks] is [[name, ticks_msec], ...] in order; rows are deltas from the previous mark
## (the first from [param origin_ms]); the last line is the sum, which equals last mark minus origin.
static func format_table(marks: Array, details: Array = [], origin_ms: int = 0) -> String:
	var lines: PackedStringArray = ["[startup] timing table (ms since previous mark)"]
	var prev: int = origin_ms
	var total: int = 0
	for m: Array in marks:
		var t: int = m[1] as int
		var d: int = t - prev
		lines.append("[startup] %-34s %7d   (at %d)" % [m[0], d, t - origin_ms])
		total += d
		prev = t
	lines.append("[startup] %-34s %7d" % ["TOTAL", total])
	for e: Array in details:
		lines.append("[startup]   detail %-26s %7.0f" % [e[0], e[1] as float])
	return "\n".join(lines)
