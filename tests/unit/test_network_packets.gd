extends TestCase
## Packets and junction flashes on the connected subnetwork. Chain 1-2-3-4 (lines 10, 12, 11) with a spur 2-5
## (line 13); source at junction 1. Junction i sits at x = i * 100.

const J := NetworkJunction.BreakerState


func _record() -> NetworkRecord:
	var r: NetworkRecord = NetworkRecord.new()
	for id: int in [1, 2, 3, 4, 5]:
		var j: NetworkJunction = NetworkJunction.new()
		j.id = id
		j.position = Vector3(id * 100.0, -100.0, 0.0)
		r.junctions.append(j)
	_line(r, 10, 1, 2)
	_line(r, 12, 2, 3)
	_line(r, 11, 3, 4)
	_line(r, 13, 2, 5)
	var s: NetworkSource = NetworkSource.new()
	s.id = 1
	s.junction_id = 1
	s.strength = 400.0
	r.sources.append(s)
	return r


func _line(r: NetworkRecord, id: int, a: int, b: int) -> void:
	var l: NetworkLine = NetworkLine.new()
	l.id = id
	l.from_junction = a
	l.to_junction = b
	l.polyline = PackedVector3Array([Vector3(a * 100.0, -100, 0), Vector3(b * 100.0, -100, 0)])
	r.lines.append(l)
	var j: NetworkJunction = r.junction(a)
	j.line_ids.append(id)
	j.breaker_states.append(J.CLOSED)


## Returns [net, picture, layer]; the layer's tuning is a private copy.
func _make() -> Array:
	var n: NetworkSystem = NetworkSystem.new()
	n.setup(_record())
	var p: NetworkPicture = NetworkPicture.new()
	p.bind(n)
	var layer: NetworkBaseLayer = NetworkBaseLayer.new()
	layer.tuning = (layer.tuning.duplicate() as NetworkOverlayTuning)
	layer.tuning.wave_jitter = 0.0
	layer.scale = Vector3.ONE * 0.1  # 10 world metres per display metre, so a 100 m line is 10 display metres
	runner.add_child(layer)
	layer.build(n.network_record())
	layer.bind_overlay(p, n)
	return [n, p, layer]


func _free(a: Array) -> void:
	(a[0] as Node).free()
	(a[1] as Node).free()
	(a[2] as Node).free()


func _run(layer: NetworkBaseLayer, seconds: float, observe: Callable = Callable()) -> void:
	var t: float = 0.0
	while t < seconds:
		layer.step(0.05)
		t += 0.05
		if observe.is_valid():
			observe.call()


func test_packets_only_on_connected_lines_between_endpoints() -> void:
	var a: Array = _make()
	var n: NetworkSystem = a[0]
	var layer: NetworkBaseLayer = a[2]
	n.request_connect(1)
	n.request_switch(12, false)  # 3 and 4 fall off
	var seen: Array = [0]
	_run(layer, 12.0, func() -> void:
		for p: Dictionary in layer.packets.positions():
			seen[0] += 1
			expect(int(p.line) in [10, 13], "packet on a connected line only (%d)" % int(p.line))
			var x: float = (p.position as Vector3).x
			var l: NetworkLine = layer.record().line(int(p.line))
			expect(x >= minf(l.polyline[0].x, l.polyline[1].x) - 0.001 and x <= maxf(l.polyline[0].x, l.polyline[1].x) + 0.001, "between endpoints"))
	expect(seen[0] > 0, "packets were drawn")
	expect_eq(layer.packets.packets_on_line(12) + layer.packets.packets_on_line(11), 0, "none on not-connected lines")
	_free(a)


func test_flash_for_tuned_duration() -> void:
	var a: Array = _make()
	var n: NetworkSystem = a[0]
	var layer: NetworkBaseLayer = a[2]
	layer.tuning.flash_duration = 0.4
	n.request_connect(1)
	var marker: MeshInstance3D = null
	for m: MeshInstance3D in layer.junction_markers():
		if int(m.get_meta(&"junction_id")) == 2:
			marker = m
	var base: Color = layer.tuning.connected_color(layer.tuning.base_color(layer.tuning.junction_swatch))
	var flashed: float = 0.0
	var started: bool = false
	for i: int in range(400):
		layer.step(0.05)
		if layer.packets.flash_left(2) > 0.0:
			started = true
			flashed += 0.05
			expect(layer.marker_color(marker).is_equal_approx(layer.tuning.flash_color(base)), "flash colour")
		elif started:
			break
	expect(started, "junction 2 flashed")
	expect(flashed >= 0.35 and flashed <= 0.5, "flash lasted about the tuned time (%f)" % flashed)
	expect(layer.marker_color(marker).is_equal_approx(base), "back to connected colour")
	_free(a)


func test_propagates_away_from_source() -> void:
	var a: Array = _make()
	var n: NetworkSystem = a[0]
	var layer: NetworkBaseLayer = a[2]
	n.request_connect(1)
	var first: Dictionary = {}
	var t: float = 0.0
	while t < 20.0 and first.size() < 5:
		layer.step(0.05)
		t += 0.05
		for id: int in layer.packets.flashing():
			if not first.has(id):
				first[id] = t
	expect(first.has(1) and first.has(2) and first.has(3) and first.has(4) and first.has(5), "whole tree flashed")
	expect(first[1] <= first[2] and first[2] <= first[3] and first[3] <= first[4] and first[2] <= first[5], "downstream after upstream")
	expect(first[2] < first[4], "strictly later further out")
	_free(a)


func test_disconnect_clears_and_splice_waits_for_next_wave() -> void:
	var a: Array = _make()
	var n: NetworkSystem = a[0]
	var layer: NetworkBaseLayer = a[2]
	n.request_switch(11, false)
	n.request_connect(1)
	_run(layer, 8.0)
	expect_eq(layer.packets.packets_on_line(11), 0, "cut line carries none")
	expect(layer.packets.packet_count() > 0, "others do")
	n.request_switch(11, true)  # splice
	expect_eq(layer.packets.packets_on_line(11), 0, "nothing on it yet")
	var got: Array = [false]
	_run(layer, 30.0, func() -> void:
		if layer.packets.packets_on_line(11) > 0:
			got[0] = true)
	expect(got[0], "spliced line carries packets from a later wave")
	n.request_disconnect()
	expect(not layer.overlay_active(), "overlay off")
	expect_eq(layer.packets.packet_count(), 0, "no packets")
	expect_eq(layer.packets.flashing().size(), 0, "no flashes")
	_free(a)


func test_tuning_drives_speed_count_and_offsets_differ() -> void:
	var a: Array = _make()
	var n: NetworkSystem = a[0]
	var layer: NetworkBaseLayer = a[2]
	layer.tuning.packets_per_line = 4
	layer.tuning.packet_speed_min = 3.0
	layer.tuning.packet_speed_max = 3.0
	n.request_connect(1)
	layer.step(0.05)
	expect_eq(layer.packets.packets_on_line(10), 4, "count from tuning")
	var before: Array[float] = layer.packets.start_offsets(10)
	layer.step(0.5)
	var after: Array[float] = layer.packets.start_offsets(10)
	expect_near(after[0] - before[0], 15.0, 0.001)
	_run(layer, 6.0)
	var offs: Dictionary = {}
	for id: int in [10, 12, 13]:
		var o: Array[float] = layer.packets.start_offsets(id)
		if not o.is_empty():
			offs[str(snappedf(o[0], 0.0001))] = true
	expect(offs.size() > 1 or layer.packets.start_offsets(10).size() > 1, "offsets are not uniform")
	var gaps: Dictionary = {}
	var o10: Array[float] = layer.packets.start_offsets(10)
	for i: int in range(o10.size() - 1):
		gaps[str(snappedf(o10[i] - o10[i + 1], 0.0001))] = true
	expect(gaps.size() > 1, "gaps vary")
	_free(a)
