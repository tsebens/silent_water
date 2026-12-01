extends TestCase
## Network record Resources: digest equality and sensitivity to every field, and the default tuning preset.

const PRESET: String = "res://src/terrain/network/presets/network_tuning.tres"


func _record() -> NetworkRecord:
	var r: NetworkRecord = NetworkRecord.new()
	var j: NetworkJunction = NetworkJunction.new()
	j.id = 1
	j.size = NetworkJunction.Size.TRUNK
	j.position = Vector3(10.0, -100.0, 20.0)
	j.facing = 1.5
	j.line_ids = PackedInt32Array([7])
	j.breaker_states = PackedInt32Array([NetworkJunction.BreakerState.CLOSED])
	j.gland_ids = PackedInt32Array([2])
	r.junctions.append(j)
	var l: NetworkLine = NetworkLine.new()
	l.id = 7
	l.from_junction = 1
	l.to_junction = -1
	l.gauge = 2
	l.polyline = PackedVector3Array([Vector3(10, -100, 20), Vector3(50, -105, 40)])
	l.markers = PackedVector3Array([Vector3(30, -102, 30)])
	r.lines.append(l)
	var s: NetworkSource = NetworkSource.new()
	s.id = 3
	s.kind = &"reactor"
	s.position = Vector3(5, -90, 5)
	s.junction_id = 1
	s.strength = 300.0
	r.sources.append(s)
	var b: NetworkBinding = NetworkBinding.new()
	b.work_id = &"work_a"
	b.kind = NetworkBinding.Kind.RESET_BREAKER
	b.line_id = 7
	b.junction_id = 1
	r.bindings.append(b)
	return r


func test_digest_equal_for_identical_records() -> void:
	expect_eq(_record().digest(), _record().digest())
	expect(_record().digest().length() == 64)


func test_digest_changes_with_every_field() -> void:
	var base: String = _record().digest()
	var mutators: Array[Callable] = [
		func(r: NetworkRecord) -> void: r.junctions[0].id = 2,
		func(r: NetworkRecord) -> void: r.junctions[0].size = NetworkJunction.Size.HUB,
		func(r: NetworkRecord) -> void: r.junctions[0].position.x += 0.01,
		func(r: NetworkRecord) -> void: r.junctions[0].facing = 1.6,
		func(r: NetworkRecord) -> void: r.junctions[0].line_ids[0] = 8,
		func(r: NetworkRecord) -> void: r.junctions[0].breaker_states[0] = NetworkJunction.BreakerState.BLOWN,
		func(r: NetworkRecord) -> void: r.junctions[0].gland_ids[0] = 3,
		func(r: NetworkRecord) -> void: r.lines[0].id = 8,
		func(r: NetworkRecord) -> void: r.lines[0].from_junction = 2,
		func(r: NetworkRecord) -> void: r.lines[0].to_junction = 2,
		func(r: NetworkRecord) -> void: r.lines[0].gauge = 3,
		func(r: NetworkRecord) -> void: r.lines[0].polyline[1].y += 0.01,
		func(r: NetworkRecord) -> void: r.lines[0].live = false,
		func(r: NetworkRecord) -> void: r.lines[0].break_at_m = 12.0,
		func(r: NetworkRecord) -> void: r.lines[0].markers[0].z += 0.01,
		func(r: NetworkRecord) -> void: r.sources[0].id = 4,
		func(r: NetworkRecord) -> void: r.sources[0].kind = &"generator",
		func(r: NetworkRecord) -> void: r.sources[0].position.z += 0.01,
		func(r: NetworkRecord) -> void: r.sources[0].junction_id = 2,
		func(r: NetworkRecord) -> void: r.sources[0].strength = 301.0,
		func(r: NetworkRecord) -> void: r.bindings[0].work_id = &"work_b",
		func(r: NetworkRecord) -> void: r.bindings[0].kind = NetworkBinding.Kind.REPLACE_BREAKER,
		func(r: NetworkRecord) -> void: r.bindings[0].line_id = 9,
		func(r: NetworkRecord) -> void: r.bindings[0].junction_id = 2,
		func(r: NetworkRecord) -> void: r.bindings.clear(),
	]
	for i: int in mutators.size():
		var r: NetworkRecord = _record()
		mutators[i].call(r)
		expect(r.digest() != base, "mutation %d changes the digest" % i)


func test_lookups() -> void:
	var r: NetworkRecord = _record()
	expect(r.junction(1) != null)
	expect(r.junction(99) == null)
	expect(r.line(7) != null)
	expect_eq(r.junction(1).breaker_for(7), NetworkJunction.BreakerState.CLOSED)
	expect_eq(r.junction(1).breaker_for(8), -1)


func test_default_preset_loads_and_is_valid() -> void:
	var t: NetworkTuning = load(PRESET) as NetworkTuning
	expect(t != null, "preset loads as NetworkTuning")
	expect(t.is_valid())
	expect_near(t.marker_spacing_m, 50.0)
	expect_eq(t.hub_line_count, Vector2i(4, 7))
	expect_eq(t.strength_range(&"reactor"), Vector2(250.0, 400.0))
	expect_eq(t.strength_range(&"unknown"), Vector2(400.0, 600.0))
