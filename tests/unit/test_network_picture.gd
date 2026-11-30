extends TestCase
## NetworkPicture: connection gate, contact feed, freeze, readout, snapshot.
## Junctions 1-2 and 3-4 form two subnetworks (no line between); a fake feed publishes through a site on each.

const KIND: int = 1

var _t: int = 0


func _record() -> NetworkRecord:
	var r: NetworkRecord = NetworkRecord.new()
	for id: int in [1, 2, 3, 4]:
		var j: NetworkJunction = NetworkJunction.new()
		j.id = id
		r.junctions.append(j)
	_line(r, 10, 1, 2)
	_line(r, 11, 3, 4)
	return r


func _line(r: NetworkRecord, id: int, a: int, b: int) -> void:
	var l: NetworkLine = NetworkLine.new()
	l.id = id
	l.from_junction = a
	l.to_junction = b
	r.lines.append(l)
	var j: NetworkJunction = r.junction(a)
	j.line_ids.append(id)
	j.breaker_states.append(NetworkJunction.BreakerState.CLOSED)


## Returns [net, picture]; site 100 sits on junction 1 (subnetwork A), site 200 on junction 3 (B).
func _make() -> Array:
	_t = 0
	var n: NetworkSystem = NetworkSystem.new()
	n.setup(_record())
	n.attach_site(100, 1)
	n.attach_site(200, 3)
	var p: NetworkPicture = NetworkPicture.new()
	p.clock = func() -> int: return _t
	p.bind(n)
	return [n, p]


func _free(pair: Array) -> void:
	(pair[0] as Node).free()
	(pair[1] as Node).free()


func test_live_while_connected() -> void:
	var pair: Array = _make()
	var n: NetworkSystem = pair[0]
	var p: NetworkPicture = pair[1]
	expect(not p.is_live())
	n.request_connect(1)
	expect(p.is_live())
	expect_eq(p.current_subnetwork(), n.graph.subnetwork_of(1))
	expect(p.publish_contact(100, KIND, Vector3(1, 2, 3)))
	var v: Array[Dictionary] = p.visible_contacts()
	expect_eq(v.size(), 1)
	expect(bool(v[0]["live"]))
	expect_near(float(v[0]["intensity"]), 1.0)
	_free(pair)


func test_frozen_on_disconnect_and_never_removed() -> void:
	var pair: Array = _make()
	var n: NetworkSystem = pair[0]
	var p: NetworkPicture = pair[1]
	n.request_connect(1)
	p.publish_contact(100, KIND, Vector3.ONE)
	n.request_disconnect()
	expect(not p.is_live())
	var v: Array[Dictionary] = p.visible_contacts()
	expect_eq(v.size(), 1, "the contact stays after disconnect")
	expect(not bool(v[0]["live"]))
	_t += 100000000
	expect_eq(p.visible_contacts().size(), 1, "and however long after")
	_free(pair)


func test_intensity_falls_to_floor_and_no_lower() -> void:
	var pair: Array = _make()
	var n: NetworkSystem = pair[0]
	var p: NetworkPicture = pair[1]
	n.request_connect(1)
	p.publish_contact(100, KIND, Vector3.ZERO)
	n.request_disconnect()
	var fall_ms: int = int(p.tuning.fall_time_s * 1000.0)
	expect_near(float(p.visible_contacts()[0]["intensity"]), 1.0)
	_t += fall_ms / 2
	var mid: float = float(p.visible_contacts()[0]["intensity"])
	expect(mid < 1.0 and mid > p.tuning.floor_intensity, "dims part way")
	_t += fall_ms
	expect_near(float(p.visible_contacts()[0]["intensity"]), p.tuning.floor_intensity)
	_t += fall_ms * 100
	expect_near(float(p.visible_contacts()[0]["intensity"]), p.tuning.floor_intensity, 0.0001, "never below the floor")
	_free(pair)


func test_reconnect_same_goes_live_other_shows_its_own() -> void:
	var pair: Array = _make()
	var n: NetworkSystem = pair[0]
	var p: NetworkPicture = pair[1]
	n.request_connect(1)
	p.publish_contact(100, KIND, Vector3.ZERO)
	p.publish_contact(200, KIND, Vector3.ONE)  # other subnetwork: stored, not shown
	expect_eq(p.visible_contacts().size(), 1)
	n.request_disconnect()
	_t += 60000
	n.request_connect(2)  # same subnetwork as junction 1
	expect(p.is_live())
	expect(bool(p.visible_contacts()[0]["live"]))
	expect_near(float(p.visible_contacts()[0]["intensity"]), 1.0)
	n.request_disconnect()
	n.request_connect(4)  # the other subnetwork
	var v: Array[Dictionary] = p.visible_contacts()
	expect_eq(v.size(), 1)
	expect_eq(v[0]["site"], 200)
	expect_eq(p.contacts.size(), 2, "the first subnetwork's contact is kept")
	_free(pair)


func test_connecting_straight_to_another_subnetwork() -> void:
	var pair: Array = _make()
	var n: NetworkSystem = pair[0]
	var p: NetworkPicture = pair[1]
	n.request_connect(1)
	p.publish_contact(100, KIND, Vector3.ZERO)
	p.publish_contact(200, KIND, Vector3.ONE)
	n.request_connect(3)
	var v: Array[Dictionary] = p.visible_contacts()
	expect_eq(v.size(), 1)
	expect_eq(v[0]["site"], 200)
	_free(pair)


func test_readout() -> void:
	var pair: Array = _make()
	var n: NetworkSystem = pair[0]
	var p: NetworkPicture = pair[1]
	n.request_connect(1)
	expect_eq(p.readout(), "NETWORK · LIVE")
	_t = 5000
	n.request_disconnect()
	expect_eq(p.readout(), "NETWORK · 0 MIN AGO")
	_t += 59000
	expect_eq(p.readout(), "NETWORK · 0 MIN AGO")
	_t += 1000
	expect_eq(p.readout(), "NETWORK · 1 MIN AGO")
	_t += 600000
	expect_eq(p.readout(), "NETWORK · 11 MIN AGO")
	n.request_connect(1)
	expect_eq(p.readout(), "NETWORK · LIVE")
	_free(pair)


func test_unknown_site_is_rejected() -> void:
	var pair: Array = _make()
	var p: NetworkPicture = pair[1]
	expect(not p.publish_contact(999, KIND, Vector3.ZERO))
	expect(p.contacts.is_empty())
	_free(pair)


func test_snapshot_round_trips_with_ages() -> void:
	var pair: Array = _make()
	var n: NetworkSystem = pair[0]
	var p: NetworkPicture = pair[1]
	n.request_connect(1)
	p.publish_contact(100, KIND, Vector3(4, 5, 6), 0)
	_t = 30000
	p.publish_contact(100, 2, Vector3(7, 8, 9), 30000)
	n.request_disconnect()
	_t = 90000
	var snap: Dictionary = p.snapshot()
	var late: NetworkPicture = NetworkPicture.new()
	late.clock = func() -> int: return _t + 777000  # a different clock on the other peer
	late.apply_snapshot(snap)
	expect_eq(late.contacts.size(), 2)
	expect_eq(late.contacts[0]["pos"], Vector3(4, 5, 6))
	expect_eq(late.contacts[1]["kind"], 2)
	expect_eq(int(late.contacts[0]["born"]), _t + 777000 - 90000, "ages survive, not timestamps")
	expect_eq(int(late.contacts[1]["born"]), _t + 777000 - 60000)
	expect(not late.is_live())
	expect_eq(late.readout(), p.readout())
	expect_eq(late.visible_contacts().size(), 2)
	expect_near(float(late.visible_contacts()[0]["intensity"]), float(p.visible_contacts()[0]["intensity"]), 0.001)
	late.free()
	_free(pair)


func test_tuning_comes_from_the_resource() -> void:
	var t: NetworkPictureTuning = load("res://src/map/network_picture_tuning.tres") as NetworkPictureTuning
	expect(t != null)
	expect_near(t.intensity(0.0), 1.0)
	expect_near(t.intensity(t.fall_time_s * 2.0), t.floor_intensity)
