extends TestCase
## The pilot hologram controller (#1944): Q toggle and wheel zoom only for the seated local pilot,
## station-owned state, host-authoritative sync, palette-coloured rays.

var ph: PilotHologram
var peer: PilotHologram
var seat: PilotSeat
var table_holo: HoloMap


func _make(s: PilotSeat) -> PilotHologram:
	var h: HoloMap = HoloMap.new()
	h.min_meters_per_unit = 60.0
	h.max_meters_per_unit = 240.0
	h.meters_per_unit = 120.0
	var p: PilotHologram = PilotHologram.new()
	p.holo = h
	p.add_child(h)
	p.seat = s
	p.zoom_limits = table_holo
	for i: int in range(2):
		var e: Node3D = Node3D.new()
		e.position = Vector3(i - 0.5, 0.5, 0)
		p.emitters.append(e)
		p.add_child(e)
	runner.add_child(p)
	return p


func before_each() -> void:
	InputSetup.ensure_actions()
	table_holo = HoloMap.new()
	table_holo.min_meters_per_unit = 60.0
	table_holo.max_meters_per_unit = 1700.0
	seat = PilotSeat.new()
	ph = _make(seat)
	peer = _make(PilotSeat.new())
	ph.state_sent.connect(func(_p: int, on: bool, mpu: float) -> void: peer.apply_state(on, mpu))


func after_each() -> void:
	for n: Node in [ph, peer]:
		n.free()
	table_holo.free()
	seat.free()


func test_action_exists() -> void:
	expect(InputSetup.ACTIONS.has(&"pilot_hologram_toggle"), "declared")
	expect(InputMap.has_action(&"pilot_hologram_toggle"), "registered")


func test_toggle_needs_the_pilot_seat() -> void:
	expect(not ph.toggle(), "ignored when not seated")
	expect(ph.is_on, "still on")
	seat._local_grabbing = true
	expect(ph.toggle(), "taken when seated")
	expect(not ph.is_on, "off")


func test_on_at_start_and_off_persists_across_pilots() -> void:
	expect(ph.is_on and ph.holo.visible, "on at start")
	seat._local_grabbing = true
	ph.toggle()
	seat._local_grabbing = false
	expect(not ph.is_on, "stays off after standing")
	seat._local_grabbing = true
	expect(not ph.is_on, "off for the next pilot")


func test_state_and_zoom_sync_to_peers_and_late_joiner() -> void:
	seat._local_grabbing = true
	ph.toggle()
	ph.zoom_wheel(true)
	expect(not peer.is_on, "peer off")
	expect_near(peer.holo.meters_per_unit, ph.holo.meters_per_unit, 1e-4, "zoom synced")
	var late: PilotHologram = _make(PilotSeat.new())
	ph.state_sent.connect(func(_p: int, on: bool, mpu: float) -> void: late.apply_state(on, mpu))
	ph._on_peer_joined(5)
	expect(not late.is_on, "late joiner off")
	expect_near(late.holo.meters_per_unit, ph.holo.meters_per_unit, 1e-4, "late joiner zoom")
	late.free()


func test_zoom_clamps_to_map_table_limits() -> void:
	seat._local_grabbing = true
	for i: int in range(60):
		ph.zoom_wheel(false)
	expect_eq(ph.holo.meters_per_unit, 1700.0, "max")
	for i: int in range(120):
		ph.zoom_wheel(true)
	expect_eq(ph.holo.meters_per_unit, 60.0, "min")
	expect(not peer.zoom_wheel(true), "unseated wheel ignored")


func test_rays_use_palette_and_hide_when_off() -> void:
	expect_eq(ph.ray_meshes().size(), 2, "two rays")
	for r: MeshInstance3D in ph.ray_meshes():
		var swatch: StringName = r.get_meta(&"swatch") as StringName
		expect(Palette.main().light.has(swatch), "light swatch")
		var c: Color = (r.material_override as StandardMaterial3D).albedo_color
		var want: Color = Palette.main().color(swatch)
		expect(is_equal_approx(c.r, want.r) and is_equal_approx(c.g, want.g) and is_equal_approx(c.b, want.b), "colour from palette")
		expect(r.visible, "visible when on")
	seat._local_grabbing = true
	ph.toggle()
	for r: MeshInstance3D in ph.ray_meshes():
		expect(not r.visible, "hidden when off")
	expect(not ph.holo.visible, "display hidden")
