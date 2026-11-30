class_name NetworkPackets
extends RefCounted
## The packets travelling the sub's connected subnetwork, and the junction flashes they cause. Pure
## simulation in world metres (no nodes): [NetworkBaseLayer] steps it and draws it.
##
## Waves leave the sub's junction at jittered intervals. A wave puts [member NetworkOverlayTuning.packets_per_line]
## packets on every line leading away from the junction a packet's wave reaches (the first of its packets to arrive
## there starts the next lines), so a junction never flashes before its upstream one. Each line has its own speed,
## start offset and packet gaps, so the traffic is not uniform.

var tuning: NetworkOverlayTuning = null
## World metres per display metre; speeds, gaps and offsets in the tuning are display metres.
var world_per_display: float = 1.0

var _record: NetworkRecord = null
var _source: int = -1
## junction id -> Array[int] of line ids leading away from it.
var _out: Dictionary = {}
## line id -> upstream junction id (the end the packets start from).
var _upstream: Dictionary = {}
var _packets: Array[Dictionary] = []  # {line, dist (m along from upstream; <0 = not yet started), speed, wave}
var _flash: Dictionary = {}  # junction id -> seconds left
var _waves: Dictionary = {}  # wave id -> {lines: Dictionary, reached: Dictionary}
var _wave_n: int = 0
var _next_wave_in: float = 0.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _init(t: NetworkOverlayTuning = null, seed_value: int = 1) -> void:
	tuning = t
	_rng.seed = seed_value


## Aim at the connected set: junctions [param members] around [param source], over the lines that are live.
## Packets on lines no longer part of it (or now running the other way) vanish at once, as do flashes of
## junctions that dropped out; lines new to it carry packets from the next wave.
func retarget(record: NetworkRecord, graph: NetworkGraph, source: int, members: Dictionary) -> void:
	var first: bool = _record == null
	_record = record
	_source = source
	var old_up: Dictionary = _upstream
	_out = {}
	_upstream = {}
	if record == null or not members.has(source):
		clear()
		return
	var dist: Dictionary = {source: 0}
	var queue: Array[int] = [source]
	var qi: int = 0
	while qi < queue.size():
		var j: int = queue[qi]
		qi += 1
		for l: NetworkLine in record.lines:
			if not (members.has(l.from_junction) and members.has(l.to_junction) and graph.is_line_live(l.id)):
				continue
			var other: int = -1
			if l.from_junction == j:
				other = l.to_junction
			elif l.to_junction == j:
				other = l.from_junction
			if other < 0 or dist.has(other):
				continue
			dist[other] = int(dist[j]) + 1
			queue.append(other)
	for l: NetworkLine in record.lines:
		if not (dist.has(l.from_junction) and dist.has(l.to_junction) and graph.is_line_live(l.id)):
			continue
		var a: int = l.from_junction
		var b: int = l.to_junction
		var da: int = int(dist[a])
		var db: int = int(dist[b])
		if da == db:
			# Same distance: the lower id feeds the other, so every connected line carries packets.
			a = mini(a, b)
		elif db < da:
			a = l.to_junction
		_upstream[l.id] = a
		if not _out.has(a):
			_out[a] = []
		(_out[a] as Array).append(l.id)
	var kept: Array[Dictionary] = []
	for p: Dictionary in _packets:
		if _upstream.has(p.line) and old_up.get(p.line, -2) == _upstream[p.line]:
			kept.append(p)
	_packets = kept
	for id: Variant in _flash.keys():
		if not dist.has(id):
			_flash.erase(id)
	if first:
		_next_wave_in = 0.0


func clear() -> void:
	_packets.clear()
	_flash.clear()
	_waves.clear()
	_out = {}
	_upstream = {}
	_next_wave_in = 0.0


func is_running() -> bool:
	return _record != null and not _upstream.is_empty()


func step(dt: float) -> void:
	if tuning == null or not is_running():
		return
	for id: Variant in _flash.keys():
		var left: float = float(_flash[id]) - dt
		if left <= 0.0:
			_flash.erase(id)
		else:
			_flash[id] = left
	var arrivals: Array[Dictionary] = []
	for p: Dictionary in _packets:
		p.dist = float(p.dist) + float(p.speed) * dt
		var line_len: float = _length(p.line)
		if float(p.dist) >= line_len:
			arrivals.append(p)
	for p: Dictionary in arrivals:
		_packets.erase(p)
		_arrive(p)
	_next_wave_in -= dt
	if _next_wave_in <= 0.0:
		_emit_wave()
		var j: float = tuning.wave_jitter
		_next_wave_in = tuning.wave_interval * _rng.randf_range(1.0 - j, 1.0 + j)
	var live_waves: Dictionary = {}
	for p: Dictionary in _packets:
		live_waves[p.wave] = true
	for w: Variant in _waves.keys():
		if w != _wave_n and not live_waves.has(w):
			_waves.erase(w)


func _emit_wave() -> void:
	_wave_n += 1
	var lines: Dictionary = {}
	for l: Variant in _upstream.keys():
		lines[l] = true
	_waves[_wave_n] = {"lines": lines, "reached": {_source: true}}
	flash(_source)
	_spawn_from(_source, _wave_n)


func _arrive(p: Dictionary) -> void:
	var j: int = _downstream(p.line)
	flash(j)
	var w: Dictionary = _waves.get(p.wave, {})
	if w.is_empty() or (w.reached as Dictionary).has(j):
		return
	(w.reached as Dictionary)[j] = true
	_spawn_from(j, p.wave)


func _spawn_from(j: int, wave: int) -> void:
	var w: Dictionary = _waves.get(wave, {})
	for l: Variant in _out.get(j, []):
		if not (w.lines as Dictionary).has(l) or not _upstream.has(l):
			continue
		var hash_rng: RandomNumberGenerator = RandomNumberGenerator.new()
		hash_rng.seed = hash([int(l), wave])
		var speed: float = lerpf(tuning.packet_speed_min, tuning.packet_speed_max, _line_unit(int(l))) * world_per_display
		var at: float = -hash_rng.randf_range(0.0, tuning.packet_start_offset_max) * world_per_display
		for k: int in range(tuning.packets_per_line):
			_packets.append({"line": int(l), "dist": at, "speed": speed, "wave": wave})
			at -= hash_rng.randf_range(tuning.packet_spacing_min, tuning.packet_spacing_max) * world_per_display


## A fixed 0..1 number per line, so a line keeps its speed from wave to wave.
func _line_unit(line_id: int) -> float:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = hash([line_id, 77])
	return r.randf()


func flash(junction: int) -> void:
	_flash[junction] = tuning.flash_duration


## Seconds of flash left at a junction (0 when not flashing).
func flash_left(junction: int) -> float:
	return float(_flash.get(junction, 0.0))


func flashing() -> Array[int]:
	var out: Array[int] = []
	for id: Variant in _flash.keys():
		out.append(int(id))
	return out


func _downstream(line_id: int) -> int:
	var l: NetworkLine = _record.line(line_id)
	return l.to_junction if l.from_junction == _upstream[line_id] else l.from_junction


func _length(line_id: int) -> float:
	var l: NetworkLine = _record.line(line_id)
	var total: float = 0.0
	for i: int in range(l.polyline.size() - 1):
		total += l.polyline[i].distance_to(l.polyline[i + 1])
	return total


## Every packet that has started: {line, position (world m), wave}.
func positions() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for p: Dictionary in _packets:
		if float(p.dist) < 0.0:
			continue
		out.append({"line": p.line, "position": _point(p.line, float(p.dist)), "wave": p.wave})
	return out


func packet_count() -> int:
	return positions().size()


## Number of packets (started or not) on a line.
func packets_on_line(line_id: int) -> int:
	var n: int = 0
	for p: Dictionary in _packets:
		if p.line == line_id:
			n += 1
	return n


## Upstream-end start offsets (m, <= 0) of the packets on a line, in spawn order.
func start_offsets(line_id: int) -> Array[float]:
	var out: Array[float] = []
	for p: Dictionary in _packets:
		if p.line == line_id:
			out.append(float(p.dist))
	return out


func _point(line_id: int, dist: float) -> Vector3:
	var l: NetworkLine = _record.line(line_id)
	var pts: PackedVector3Array = l.polyline
	if l.from_junction != _upstream[line_id]:
		pts = PackedVector3Array()
		for i: int in range(l.polyline.size() - 1, -1, -1):
			pts.append(l.polyline[i])
	var left: float = dist
	for i: int in range(pts.size() - 1):
		var seg: float = pts[i].distance_to(pts[i + 1])
		if left <= seg:
			return pts[i].lerp(pts[i + 1], left / seg if seg > 0.0 else 0.0)
		left -= seg
	return pts[pts.size() - 1]
