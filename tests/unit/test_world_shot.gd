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


func test_seed_option_and_bank_cameras() -> void:
	var a: Dictionary = _args(["bank_top", "--seed", "11"])
	expect_eq(a["errors"].size(), 0)
	expect_eq(a["seed"], 11)
	expect_eq(_args(["bank_top"])["seed"], -1)
	expect_eq(_args(["bank_edge", "--depth", "5"])["errors"].size(), 0)
	expect(_args(["bank_top", "--seed", "x"])["errors"].size() > 0, "bad seed")
	var flat: TerrainOutput = TerrainOutput.new()
	flat.height = TerrainGrid.create(5, 5, 10.0, -200.0)
	expect(not bool(WorldShot.bank_view(flat, "top")["found"]), "no bank on deep flat ground")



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


func test_biome_cameras_are_known_with_three_views_by_default() -> void:
	expect(WorldShot.camera_names().has("biome_mud_flat"))
	expect(not WorldShot.camera_spec("biome_reef").is_empty())
	expect(WorldShot.camera_spec("biome_nowhere").is_empty(), "an unknown biome is no camera")
	var a: Dictionary = _args(["biome_reef"])
	expect_eq(a["errors"].size(), 0)
	expect_eq(a["views"], ["diver", "sub", "far"])
	expect_eq(_args(["biome_reef", "--views", "far,diver"])["views"], ["far", "diver"])
	expect(_args(["biome_reef", "--views", "orbit"])["errors"].size() > 0, "an unknown view")
	expect_eq((_args(["pilot_view"])["views"] as Array).size(), 0, "other cameras take no views")


## A 60 by 60 map of flat ground 100 m down, all `a` but for a block of `b` with a tongue running east (+x).
func _two_biome_map() -> TerrainOutput:
	var out: TerrainOutput = TerrainOutput.new()
	out.height = TerrainGrid.create(60, 60, 10.0, -100.0)
	var res: BiomeMap.Result = BiomeMap.Result.new()
	res.ids = [&"a", &"b"] as Array[StringName]
	res.nx = 60
	res.nz = 60
	res.weights.resize(60 * 60 * 2)
	for j: int in range(60):
		for i: int in range(60):
			var b: bool = (i >= 20 and i <= 30 and j >= 25 and j <= 35) or (i > 30 and i <= 44 and j >= 29 and j <= 31)
			res.weights[(j * 60 + i) * 2] = 0.0 if b else 1.0
			res.weights[(j * 60 + i) * 2 + 1] = 1.0 if b else 0.0
	out.biome_map = res
	return out


func test_biome_view_stands_in_the_biome_and_looks_along_it() -> void:
	var out: TerrainOutput = _two_biome_map()
	var v: Dictionary = WorldShot.biome_view(out, &"b", "diver")
	expect(bool(v["found"]))
	var pos: Vector3 = v["pos"]
	var look: Vector3 = v["look"]
	var c: Vector2i = out.height.world_to_cell(pos.x, pos.z)
	expect(out.biome_map.weight_of(c.x, c.y, &"b") > 0.99, "the eye stands on b")
	expect_near(pos.y, -100.0 + 1.7, 0.01)
	expect_near(look.y, -100.0, 0.01)
	expect_near(Vector2(look.x - pos.x, look.z - pos.z).length(), 8.0, 0.01)
	var far: Dictionary = WorldShot.biome_view(out, &"b", "far")
	var fp: Vector3 = far["pos"]
	var fl: Vector3 = far["look"]
	expect(fl.x - fp.x > 100.0, "the long view follows the tongue east")
	expect(not bool(WorldShot.biome_view(out, &"c", "diver")["found"]), "no ground of an absent biome")
	expect(not bool(WorldShot.biome_view(TerrainOutput.new(), &"b", "diver")["found"]), "no biome map")


func test_formation_camera_stands_in_front_of_the_face() -> void:
	expect(not WorldShot.camera_spec("formation").is_empty(), "the formation camera is known")
	expect(WorldShot.camera_names().has("formation"), "and listed")
	# A scarp along x at z = 0, its face looking toward +z (down the slope).
	var g: TerrainGrid = TerrainGrid.create(48, 36, 10.0)
	for j: int in g.nz:
		for i: int in g.nx:
			var p: Vector2 = g.cell_to_world(i, j)
			g.data[g.index(i, j)] = -100.0 - 60.0 * smoothstep(-10.0, 10.0, p.y)
	var out: TerrainOutput = TerrainOutput.new()
	out.height = g
	expect(not bool(WorldShot.formation_view(out)["found"]), "no formation, no view")
	out.formations = RockFormations.find(g, [], {}, {}, RockFormationRules.new(), 5).formations
	var v: Dictionary = WorldShot.formation_view(out)
	expect(bool(v["found"]), "a view of the formation")
	var pos: Vector3 = v["pos"]
	var look: Vector3 = v["look"]
	expect(pos.z > 30.0, "out in front of the face: z %.0f" % pos.z)
	expect(pos.y > g.sample(pos.x, pos.z), "over the ground")
	expect(look.y < -110.0 and look.y > -150.0, "looking at the middle of the face: y %.0f" % look.y)
	expect(absf(look.z) < 20.0, "at the face: z %.0f" % look.z)


func test_chasm_camera_stands_on_the_rim_and_looks_at_a_slab() -> void:
	expect(bool(WorldShot.camera_spec(WorldShot.CHASM_CAMERA).get("chasm", false)), "the chasm camera is known")
	var T: GDScript = load("res://tests/unit/test_rock_rim.gd")
	var got: Array = T.call(&"_cut")
	var out: TerrainOutput = TerrainOutput.new()
	out.height = (got[1] as RockCut.Result).height
	expect(not bool(WorldShot.chasm_view(out)["found"]), "no chasm wall, no view")
	out.formations = got[0] as Array[RockFormations.Formation]
	var v: Dictionary = WorldShot.chasm_view(out)
	expect(bool(v["found"]), "a view of a chasm wall")
	var pos: Vector3 = v["pos"]
	var look: Vector3 = v["look"]
	# The test chasm: plateau at -100 beyond |z| = 60, the walls dropping 80 m into it.
	expect(absf(pos.z) > absf(look.z), "behind the slab, on the plateau side: z %.0f vs %.0f" % [pos.z, look.z])
	expect(absf(pos.y - (out.height.sample(pos.x, pos.z) + WorldShot.CHASM_UP_M)) < 0.01, "standing over the ground")
	expect(absf(look.y + 100.0) < 8.0, "looking at a slab on the rim's level: y %.0f" % look.y)
	expect(absf(look.z) > 50.0, "the slab lies behind the wall's top: z %.0f" % look.z)
