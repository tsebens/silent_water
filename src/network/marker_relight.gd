class_name MarkerRelight
extends RefCounted
## Pure timing of a line's markers relighting after the line is restored: one marker per step, starting at the
## live end, at the tuned rate ([member NetworkRuntimeTuning.relight_markers_per_second]).

var count: int = 0
var rate: float = 4.0
## True when the live end is the first marker (the line's upstream end).
var from_start: bool = true

var _lit: int = 0
var _clock: float = 0.0
var _running: bool = false


func _init(marker_count: int = 0, markers_per_second: float = 4.0, live_end_first: bool = true) -> void:
	count = maxi(marker_count, 0)
	rate = markers_per_second
	from_start = live_end_first


## Marker indices in the order they light.
static func order(marker_count: int, live_end_first: bool) -> PackedInt32Array:
	var out: PackedInt32Array = PackedInt32Array()
	for i: int in marker_count:
		out.append(i if live_end_first else marker_count - 1 - i)
	return out


## Begin a relight: every marker dark, the first lights after one step.
func start() -> void:
	_lit = 0
	_clock = 0.0
	_running = count > 0


## All markers lit at once (a line that was live from the start) or dark (a dead line).
func set_all(lit: bool) -> void:
	_running = false
	_clock = 0.0
	_lit = count if lit else 0


func is_running() -> bool:
	return _running


## Markers lit so far.
func lit_count() -> int:
	return _lit


## Advance time. Returns the marker indices that lit during this step, in order.
func advance(delta: float) -> PackedInt32Array:
	var newly: PackedInt32Array = PackedInt32Array()
	if not _running or rate <= 0.0:
		return newly
	_clock += delta
	var step: float = 1.0 / rate
	var seq: PackedInt32Array = order(count, from_start)
	while _clock >= step and _lit < count:
		_clock -= step
		newly.append(seq[_lit])
		_lit += 1
	if _lit >= count:
		_running = false
	return newly


func is_lit(index: int) -> bool:
	if index < 0 or index >= count:
		return false
	var seq: PackedInt32Array = order(count, from_start)
	return seq.find(index) < _lit
