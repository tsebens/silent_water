extends TestCase
## NetworkCommandCard text, and site selection / number-key execution on the MapTable (fake site, no scene).
## Junctions 1-2 live (source at 1); site 7 on 2 (powered), site 8 on a separate dead pair 3-4.

const A := NetworkCommands.Availability
const LAUNCH: StringName = &"launch"
const RECALL: StringName = &"recall"


func _line(r: NetworkRecord, id: int, a: int, b: int) -> void:
	var l: NetworkLine = NetworkLine.new()
	l.id = id
	l.from_junction = a
	l.to_junction = b
	r.lines.append(l)
	var j: NetworkJunction = r.junction(a)
	j.line_ids.append(id)
	j.breaker_states.append(NetworkJunction.BreakerState.CLOSED)


## Returns [net, commands, calls].
func _make() -> Array:
	var r: NetworkRecord = NetworkRecord.new()
	for id: int in [1, 2, 3, 4]:
		var j: NetworkJunction = NetworkJunction.new()
		j.id = id
		r.junctions.append(j)
	_line(r, 10, 1, 2)
	_line(r, 11, 3, 4)
	var s: NetworkSource = NetworkSource.new()
	s.id = 1
	s.junction_id = 1
	s.strength = 100.0
	r.sources.append(s)
	var n: NetworkSystem = NetworkSystem.new()
	n.setup(r)
	n.attach_site(7, 2)
	n.attach_site(8, 3)
	var c: NetworkCommands = NetworkCommands.new()
	c.bind(n)
	c.operator_check = func(_peer: int) -> bool: return true
	var calls: Array = []
	var cmds: Array[Dictionary] = [{"id": LAUNCH, "label": "LAUNCH (2 ready)"}, {"id": RECALL, "label": "RECALL"}]
	c.register_site(7, cmds, func(id: StringName) -> void: calls.append(id))
	c.register_site(8, cmds, func(id: StringName) -> void: calls.append(id))
	return [n, c, calls]


func _free(t: Array) -> void:
	(t[0] as Node).free()
	(t[1] as Node).free()


func _table(c: NetworkCommands, operator: bool) -> MapTable:
	var m: MapTable = MapTable.new()
	m.commands = c
	m._local_grabbing = operator
	m.site_screen_positions = func() -> Dictionary: return {7: Vector2(100, 100), 8: Vector2(300, 100)}
	return m


func test_pick_selects_near_site_and_none_far() -> void:
	var t: Array = _make()
	var m: MapTable = _table(t[1], true)
	expect(m.select_site_at(Vector2(110, 105)), "near a glyph")
	expect_eq(m.selected_site, 7)
	expect(not m.select_site_at(Vector2(200, 300)), "far from every glyph")
	expect_eq(m.selected_site, null, "selection cleared")
	expect(m.select_site_at(Vector2(300, 100)))
	expect_eq(m.selected_site, 8)
	m.free()
	_free(t)


func test_observers_cannot_select() -> void:
	var t: Array = _make()
	var m: MapTable = _table(t[1], false)
	expect(not m.select_site_at(Vector2(100, 100)), "not the operator")
	expect_eq(m.selected_site, null)
	m.free()
	_free(t)


func test_card_lists_commands_and_reason() -> void:
	var t: Array = _make()
	var n: NetworkSystem = t[0]
	var c: NetworkCommands = t[1]
	var txt: String = NetworkCommandCard.text(7, c)
	expect(txt.contains("1  LAUNCH (2 ready)") and txt.contains("2  RECALL"), "numbered commands")
	expect(txt.contains("NOT CONNECTED"), "reason while unconnected")
	n.request_connect(1)
	txt = NetworkCommandCard.text(7, c)
	expect(txt.contains("LAUNCH") and not txt.contains("NOT CONNECTED") and not txt.contains("NO POWER"), "no reason when available")
	expect(NetworkCommandCard.text(8, c).contains("OTHER SUBNETWORK"), "other subnetwork")
	expect_eq(NetworkCommandCard.text(null, c), "", "nothing selected")
	_free(t)


func test_number_key_issues_command_for_operator_only() -> void:
	var t: Array = _make()
	var n: NetworkSystem = t[0]
	var calls: Array = t[2]
	n.request_connect(1)
	var m: MapTable = _table(t[1], true)
	m.selected_site = 7
	expect(m.execute_number(2), "sent")
	expect_eq(calls, [RECALL], "command 2 of the site ran")
	expect(not m.execute_number(3), "no third command")
	m._local_grabbing = false
	expect(not m.execute_number(1), "an observer cannot execute")
	expect_eq(calls.size(), 1)
	m.free()
	_free(t)


func test_number_key_without_selection_does_nothing() -> void:
	var t: Array = _make()
	var m: MapTable = _table(t[1], true)
	expect(not m.execute_number(1))
	expect_eq(m.selected_site, null)
	m.free()
	_free(t)
