extends TestCase
## The world-shot tool's argument parsing and named cameras (tests/world_shot.gd, tools/shot.sh).


func _args(list: Array[String]) -> Dictionary:
	return WorldShot.parse_args(PackedStringArray(list))


func test_defaults() -> void:
	var a: Dictionary = _args(["pilot_view"])
	expect_eq(a["errors"].size(), 0)
	expect_eq(a["camera"], "pilot_view")
	expect_eq(a["light"], "day")
	expect_eq(a["size"], Vector2i(1280, 720))
	expect_eq(a["depths"], [0.0])
	expect(not bool(a["sheet"]))


func test_options_in_both_forms() -> void:
	var a: Dictionary = _args(["midships_forward", "--depth", "100", "--light=night", "--size", "640x360", "--out", "x.png", "--frames=5"])
	expect_eq(a["errors"].size(), 0)
	expect_eq(a["depths"], [100.0])
	expect_eq(a["light"], "night")
	expect_eq(a["size"], Vector2i(640, 360))
	expect_eq(a["out"], "x.png")
	expect_eq(a["frames"], 5)


func test_no_creatures_is_a_flag() -> void:
	expect(not bool(_args(["outside_bow"])["no_creatures"]), "off by default")
	var a: Dictionary = _args(["--no-creatures", "outside_bow", "--depth", "100"])
	expect_eq(a["errors"].size(), 0)
	expect(bool(a["no_creatures"]))
	expect_eq(a["camera"], "outside_bow")
	expect_eq(a["depths"], [100.0])
	var b: Dictionary = _args(["outside_bow", "--no-creatures"])
	expect_eq(b["errors"].size(), 0)
	expect(bool(b["no_creatures"]))


func test_lamps_option() -> void:
	expect_eq(_args(["outside_bow"])["lamps"], "")
	expect_eq(_args(["outside_bow", "--lamps", "on"])["lamps"], "on")
	expect_eq(_args(["--lamps=off", "outside_bow"])["lamps"], "off")
	expect_eq(_args(["outside_bow", "--lamps", "dim"])["errors"].size(), 1)


func test_sheet_lists_depths() -> void:
	var a: Dictionary = _args(["outside_bow", "--sheet", "0,20,100"])
	expect_eq(a["errors"].size(), 0)
	expect(bool(a["sheet"]))
	expect_eq(a["depths"], [0.0, 20.0, 100.0])


func test_bad_arguments_are_reported() -> void:
	expect(_args([])["errors"].size() > 0, "camera required")
	expect(_args(["nope"])["errors"].size() > 0, "unknown camera")
	expect(_args(["pilot_view", "--depth", "deep"])["errors"].size() > 0, "bad depth")
	expect(_args(["pilot_view", "--light", "dusk"])["errors"].size() > 0, "bad light")
	expect(_args(["pilot_view", "--size", "big"])["errors"].size() > 0, "bad size")
	expect(_args(["pilot_view", "--sheet", "0,x"])["errors"].size() > 0, "bad sheet")
	expect(_args(["pilot_view", "--wat"])["errors"].size() > 0, "unknown option")


func test_program_cameras_resolve_to_the_program_positions() -> void:
	var mf: Dictionary = WorldShot.camera_spec("midships_forward")
	expect_eq(mf["pos"], SubLayout.to_interior(Vector3(0.25, 0.70, 1.05)))
	expect_eq(mf["look"], SubLayout.to_interior(Vector3(0.0, 0.05, -4.6)))
	var pv: Dictionary = WorldShot.camera_spec("pilot_view")
	expect_eq(pv["pos"], SubLayout.to_interior(Vector3(0.0, 0.0, -3.9)))


func test_pilot_eye_sits_at_the_helm_looking_level() -> void:
	var pe: Dictionary = WorldShot.camera_spec("pilot_eye")
	var pv: Dictionary = WorldShot.camera_spec("pilot_view")
	expect_eq(pe["pos"], pv["pos"])
	expect_near(((pe["look"] as Vector3) - (pe["pos"] as Vector3)).y, 0.0)
	expect(((pe["look"] as Vector3) - (pe["pos"] as Vector3)).z < 0.0, "looks toward the bow")


func test_outside_cameras_are_outside_the_hull() -> void:
	var hull: Vector3 = SubLayout.hull_size()
	for d: String in ["bow", "stern", "port", "starboard", "top", "bottom"]:
		var s: Dictionary = WorldShot.camera_spec("outside_" + d)
		expect(not s.is_empty(), "outside_%s resolves" % d)
		var p: Vector3 = (s["pos"] as Vector3) - Vector3(0, SubLayout.hull_centre_y(), 0)
		expect(absf(p.x) > hull.x / 2.0 or absf(p.y) > hull.y / 2.0 or absf(p.z) > hull.z / 2.0, "outside_%s is clear of the hull" % d)
	expect(WorldShot.camera_spec("outside_sideways").is_empty(), "unknown direction")


func test_every_listed_camera_resolves() -> void:
	for n: String in WorldShot.camera_names():
		expect(not WorldShot.camera_spec(n).is_empty(), n)


func test_banks_and_seed_options() -> void:
	var a: Dictionary = _args(["bank_top", "--banks", "--seed", "11"])
	expect_eq(a["errors"].size(), 0)
	expect(bool(a["banks"]))
	expect_eq(a["seed"], 11)
	expect(not bool(_args(["bank_top"])["banks"]), "banks off by default")
	expect_eq(_args(["bank_top"])["seed"], -1)
	expect_eq(_args(["--banks", "bank_edge", "--depth", "5"])["errors"].size(), 0)
	expect(_args(["bank_top", "--seed", "x"])["errors"].size() > 0, "bad seed")


func test_bank_cameras_are_known() -> void:
	expect(not WorldShot.camera_spec("bank_top").is_empty())
	expect(not WorldShot.camera_spec("bank_edge").is_empty())
	expect(WorldShot.camera_names().has("bank_top"))


func test_bank_view_on_a_synthetic_hill() -> void:
	var out: TerrainOutput = TerrainOutput.new()
	out.height = TerrainGrid.create(21, 21, 10.0, -200.0)
	# A cone rising to -5 m at the centre, sloping 10 m per cell.
	for j: int in range(21):
		for i: int in range(21):
			out.height.set_cell(i, j, -5.0 - 10.0 * Vector2(i - 10, j - 10).length())
	var top: Dictionary = WorldShot.bank_view(out, "top")
	var edge: Dictionary = WorldShot.bank_view(out, "edge")
	expect(bool(top["found"]))
	var tp: Vector3 = top["pos"]
	var ep: Vector3 = edge["pos"]
	expect_near(tp.y, -5.0 + WorldShot.BANK_EYE_M, 0.5)
	expect(ep.y < tp.y, "the edge is lower than the top")
	expect(Vector2(ep.x - tp.x, ep.z - tp.z).length() > 20.0, "the edge is away from the top")
	var flat: TerrainOutput = TerrainOutput.new()
	flat.height = TerrainGrid.create(5, 5, 10.0, -200.0)
	expect(not bool(WorldShot.bank_view(flat, "top")["found"]), "no bank on deep flat ground")


func test_dive_rules_banks_switch() -> void:
	var saved: bool = DiveTerrain.with_banks
	DiveTerrain.with_banks = false
	expect_eq(DiveTerrain.dive_rules().landform.bank_count, Vector2i(0, 0))
	DiveTerrain.with_banks = true
	expect(DiveTerrain.dive_rules().landform.bank_count != Vector2i(0, 0), "banks kept")
	DiveTerrain.with_banks = saved


func test_floor_option() -> void:
	expect_eq(float(_args(["outside_bow"])["floor"]), -1.0)
	expect_eq(float(_args(["outside_bow", "--floor", "6"])["floor"]), 6.0)
	expect_eq(float(_args(["outside_bow", "--floor=2.5"])["floor"]), 2.5)
	var a: Dictionary = _args(["--floor", "outside_bow", "--depth", "200"])
	expect_eq(a["errors"].size(), 0)
	expect_eq(float(a["floor"]), WorldShot.FLOOR_DEFAULT_HEIGHT_M)
	expect_eq(a["camera"], "outside_bow")
	var b: Dictionary = _args(["outside_bow", "--floor", "--sheet", "100,200"])
	expect_eq(b["errors"].size(), 0)
	expect_eq(float(b["floor"]), WorldShot.FLOOR_DEFAULT_HEIGHT_M)
	expect_eq(b["depths"], [100.0, 200.0])
	expect(_args(["outside_bow", "--floor", "-3"])["errors"].size() > 0, "negative height")


func test_floor_view_finds_ground_at_depth() -> void:
	var out: TerrainOutput = TerrainOutput.new()
	var g: TerrainGrid = TerrainGrid.create(8, 8, 10.0, -50.0)
	g.set_cell(5, 3, -200.0)
	out.height = g
	var v: Dictionary = WorldShot.floor_view(out, 200.0, 4.0)
	expect_eq(float(v["ground"]), -200.0)
	expect_eq((v["pos"] as Vector3).y, -196.0)
	var w: Vector2 = g.cell_to_world(5, 3)
	expect_eq((v["pos"] as Vector3).x, w.x)
	expect_eq((v["pos"] as Vector3).z, w.y)
