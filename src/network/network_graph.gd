class_name NetworkGraph
extends RefCounted
## Pure live model of the seabed network, built from a `NetworkRecord` (read-only).
## Subnetworks are the connected components of live edges: a whole line whose upstream breaker is on.
## Amperage is the sum of a subnetwork's source strengths; one with no source is dead.

signal changed

const BREAKER_ON: int = NetworkJunction.BreakerState.CLOSED

var _record: NetworkRecord
## line id -> true when its upstream breaker was switched off by hand (the record has no "off" state).
var _switched_off: Dictionary = {}
## line id -> BreakerState overrides of the record's breakers.
var _breaker_override: Dictionary = {}
## line id -> true when the line is broken, overriding the record (false = spliced).
var _broken_override: Dictionary = {}
## site id -> junction id it hangs from.
var _site_junction: Dictionary = {}
var _component: Dictionary = {}  # junction id -> subnetwork index
var _amperage: Array[float] = []
var _members: Array[PackedInt32Array] = []


func _init(record: NetworkRecord) -> void:
	_record = record
	_recompute()


## Attach a site (by id) to the junction that serves it.
func attach_site(site_id: Variant, junction_id: int) -> void:
	_site_junction[site_id] = junction_id


func set_breaker_on(line_id: int, on: bool) -> void:
	_switched_off[line_id] = not on
	_recompute()


func set_breaker_state(line_id: int, state: int) -> void:
	_breaker_override[line_id] = state
	_recompute()


func set_line_broken(line_id: int, broken: bool) -> void:
	_broken_override[line_id] = broken
	_recompute()


func breaker_state(line_id: int) -> int:
	if _breaker_override.has(line_id):
		return _breaker_override[line_id]
	var line: NetworkLine = _record.line(line_id)
	if line == null:
		return -1
	var j: NetworkJunction = _record.junction(line.from_junction)
	return -1 if j == null else j.breaker_for(line_id)


func is_breaker_on(line_id: int) -> bool:
	if _switched_off.get(line_id, false):
		return false
	var s: int = breaker_state(line_id)
	return s == -1 or s == BREAKER_ON


func is_line_whole(line_id: int) -> bool:
	var line: NetworkLine = _record.line(line_id)
	if line == null:
		return false
	return not _broken_override.get(line_id, line.has_break())


## A line carries power when whole with its upstream breaker on.
func is_line_live(line_id: int) -> bool:
	return is_line_whole(line_id) and is_breaker_on(line_id)


func subnetwork_count() -> int:
	return _amperage.size()


## Subnetwork index of a junction, or -1 when unknown.
func subnetwork_of(junction_id: int) -> int:
	return _component.get(junction_id, -1)


func subnetwork_of_site(site_id: Variant) -> int:
	return subnetwork_of(_site_junction.get(site_id, -1))


func members(subnetwork: int) -> PackedInt32Array:
	if subnetwork < 0 or subnetwork >= _members.size():
		return PackedInt32Array()
	return _members[subnetwork]


func same_subnetwork(a: int, b: int) -> bool:
	var sa: int = subnetwork_of(a)
	return sa >= 0 and sa == subnetwork_of(b)


func amperage(subnetwork: int) -> float:
	if subnetwork < 0 or subnetwork >= _amperage.size():
		return 0.0
	return _amperage[subnetwork]


func is_dead(subnetwork: int) -> bool:
	return amperage(subnetwork) <= 0.0


func dead_subnetworks() -> PackedInt32Array:
	var out: PackedInt32Array = PackedInt32Array()
	for i: int in _amperage.size():
		if _amperage[i] <= 0.0:
			out.append(i)
	return out


## Power available at a junction (its subnetwork's amperage).
func junction_power(junction_id: int) -> float:
	return amperage(subnetwork_of(junction_id))


func site_power(site_id: Variant) -> float:
	return amperage(subnetwork_of_site(site_id))


func _recompute() -> void:
	var parent: Dictionary = {}
	for j: NetworkJunction in _record.junctions:
		parent[j.id] = j.id
	for l: NetworkLine in _record.lines:
		if l.from_junction >= 0 and l.to_junction >= 0 and parent.has(l.from_junction) \
				and parent.has(l.to_junction) and is_line_live(l.id):
			var a: int = _find(parent, l.from_junction)
			var b: int = _find(parent, l.to_junction)
			if a != b:
				parent[maxi(a, b)] = mini(a, b)
	_component.clear()
	_members.clear()
	_amperage.clear()
	var index_of_root: Dictionary = {}
	for j: NetworkJunction in _record.junctions:
		var root: int = _find(parent, j.id)
		if not index_of_root.has(root):
			index_of_root[root] = _members.size()
			_members.append(PackedInt32Array())
			_amperage.append(0.0)
		var idx: int = index_of_root[root]
		_component[j.id] = idx
		_members[idx].append(j.id)
	for s: NetworkSource in _record.sources:
		if _component.has(s.junction_id):
			_amperage[_component[s.junction_id]] += s.strength
	changed.emit()


func _find(parent: Dictionary, id: int) -> int:
	var r: int = id
	while parent[r] != r:
		r = parent[r]
	return r


## Ids of every line touching a junction (leaving or arriving).
func lines_at(junction_id: int) -> PackedInt32Array:
	var out: PackedInt32Array = PackedInt32Array()
	for l: NetworkLine in _record.lines:
		if l.from_junction == junction_id or l.to_junction == junction_id:
			out.append(l.id)
	return out


func line(line_id: int) -> NetworkLine:
	return _record.line(line_id)


func junction(junction_id: int) -> NetworkJunction:
	return _record.junction(junction_id)
