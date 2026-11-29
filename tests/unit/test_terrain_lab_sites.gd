extends TestCase
## Terrain Lab sites input list: custom rows edit the station list Resource, the prototype's JSON imports to
## the placeholder entries, the point buy is deterministic and within the dive-size budget, invalid rows are
## rejected, and the source survives a saved configuration.

const TMP_DIR: String = "user://terrain_lab_sites_test"
const EXAMPLE_JSON: String = "res://tools/terrain_sketch/stations_example.json"


func _model() -> TerrainLabSitesModel:
	return TerrainLabSitesModel.new(StationList.new())


func _same_entry(a: StationEntry, b: StationEntry) -> bool:
	if a.id != b.id or a.depth_band != b.depth_band or not is_equal_approx(a.footprint_m, b.footprint_m) \
			or not is_equal_approx(a.max_relief_m, b.max_relief_m) or a.attractors.size() != b.attractors.size():
		return false
	for k: int in a.attractors.size():
		var x: FeatureAttractor = a.attractors[k]
		var y: FeatureAttractor = b.attractors[k]
		if x.feature != y.feature or not is_equal_approx(x.max_m, y.max_m) or not is_equal_approx(x.weight, y.weight):
			return false
	return true


func test_add_remove_edit_rows_change_the_list() -> void:
	var m: TerrainLabSitesModel = _model()
	var i: int = m.add_row()
	expect_eq(i, 0)
	expect_eq(m.list.stations.size(), 1)
	expect(m.set_id(0, &"alpha"))
	expect(m.set_depth_band(0, -400.0, -200.0))
	expect(m.set_footprint(0, 25.0))
	expect(m.set_max_relief(0, 6.0))
	var k: int = m.add_attractor(0, &"vent")
	expect(m.set_attractor(0, k, &"chasm", 120.0, 0.7))
	var s: StationEntry = m.list.stations[0]
	expect_eq(s.id, &"alpha")
	expect_eq(s.depth_band, Vector2(-400.0, -200.0))
	expect_eq(s.footprint_m, 25.0)
	expect_eq(s.max_relief_m, 6.0)
	expect_eq(s.attractors[0].feature, &"chasm")
	expect_eq(s.attractors[0].max_m, 120.0)
	m.add_row()
	expect_eq(m.list.stations.size(), 2)
	expect(m.list.stations[1].id != &"alpha")
	expect(m.remove_attractor(0, 0))
	expect_eq(m.list.stations[0].attractors.size(), 0)
	expect(m.remove_row(0))
	expect_eq(m.list.stations.size(), 1)
	expect(not m.remove_row(5))
	expect_eq(m.problems().size(), 0)


func test_json_import_matches_placeholder_list() -> void:
	var m: TerrainLabSitesModel = _model()
	expect(m.import_file(EXAMPLE_JSON), m.last_error)
	var placeholder: StationList = load("res://src/terrain/placeholder_stations.tres") as StationList
	expect_eq(m.list.stations.size(), placeholder.stations.size())
	for i: int in mini(m.list.stations.size(), placeholder.stations.size()):
		expect(_same_entry(m.list.stations[i], placeholder.stations[i]), "entry %d differs" % i)
	expect_eq(m.problems().size(), 0)


func test_import_rejects_bad_input_and_keeps_list() -> void:
	var m: TerrainLabSitesModel = _model()
	m.add_row()
	var before: StringName = m.list.stations[0].id
	expect(not m.import_json("not json"))
	expect(not m.import_json("[{\"id\": \"\", \"depth_band\": [-300, -100]}]"))
	expect(not m.import_json("[{\"id\": \"a\", \"depth_band\": [-100, -300]}]"))
	expect(not m.import_json("[{\"id\": \"a\", \"depth_band\": [-300, -100]}, {\"id\": \"a\", \"depth_band\": [-300, -100]}]"))
	expect(not m.import_json("[{\"id\": \"a\", \"depth_band\": [-300, -100], \"attractors\": [{\"feature\": \"bogus\"}]}]"))
	expect(m.last_error != "")
	expect_eq(m.list.stations.size(), 1)
	expect_eq(m.list.stations[0].id, before)


func test_invalid_rows_are_rejected_with_a_message() -> void:
	var m: TerrainLabSitesModel = _model()
	m.add_row()
	m.add_row()
	expect(m.set_id(0, &"a"))
	expect(m.set_id(1, &"b"))
	expect(not m.set_id(1, &"a"))
	expect(m.last_error.contains("duplicate"))
	expect_eq(m.list.stations[1].id, &"b")
	expect(not m.set_id(1, &""))
	expect(m.last_error.contains("empty"))
	expect_eq(m.list.stations[1].id, &"b")
	var band: Vector2 = m.list.stations[0].depth_band
	expect(not m.set_depth_band(0, -100.0, -300.0))
	expect(m.last_error.contains("inverted"))
	expect_eq(m.list.stations[0].depth_band, band)
	expect(not m.set_footprint(0, 0.0))
	expect(not m.set_max_relief(0, -1.0))
	var k: int = m.add_attractor(0)
	expect(not m.set_attractor(0, k, &"bogus", 10.0, 1.0))
	expect_eq(m.list.stations[0].attractors[k].feature, &"cliff")


func test_point_buy_is_deterministic_and_within_budget() -> void:
	var a: TerrainLabSitesModel = _model()
	var b: TerrainLabSitesModel = _model()
	a.source = TerrainLabSitesModel.Source.POINT_BUY
	b.source = TerrainLabSitesModel.Source.POINT_BUY
	var preset: MapPreset = MapPreset.new()
	for size: StringName in TerrainLabSitesModel.size_names():
		a.size_name = size
		b.size_name = size
		var n: int = a.point_buy(42, preset)
		expect(n > 0, "point buy for %s made no stations" % size)
		expect_eq(b.point_buy(42, preset), n)
		for j: int in n:
			expect(_same_entry(a.list.stations[j], b.list.stations[j]))
		expect(a.last_plan.total_cost() + a.last_plan.help_budget >= 0)
		expect(a.last_plan.total_cost() <= a.last_plan.budget, "%s over budget" % size)
		expect_eq(a.problems().size(), 0)
		for s: StationEntry in a.list.stations:
			expect(s.depth_band.x >= preset.depth_deep - 0.01 and s.depth_band.y <= preset.depth_shallow + 0.01)
	var differs: bool = false
	var first: PackedStringArray = PackedStringArray()
	for s: StationEntry in a.list.stations:
		first.append(String(s.id))
	for seed_v: int in range(1, 20):
		a.point_buy(seed_v, preset)
		var ids: PackedStringArray = PackedStringArray()
		for s: StationEntry in a.list.stations:
			ids.append("%s%s" % [s.id, s.depth_band])
		if ids != first:
			differs = true
	expect(differs, "point buy ignores the seed")
	a.size_name = &"nonsense"
	expect_eq(a.point_buy(1, preset), -1)
	expect(a.last_error != "")


func test_point_buy_blocks_row_edits_and_custom_rows_survive_toggle() -> void:
	var m: TerrainLabSitesModel = _model()
	m.add_row()
	m.set_id(0, &"mine")
	m.set_source(TerrainLabSitesModel.Source.POINT_BUY, 7, MapPreset.new())
	expect(m.list.stations.size() > 0)
	expect(not m.set_id(0, &"x"))
	expect_eq(m.add_row(), -1)
	m.set_source(TerrainLabSitesModel.Source.CUSTOM)
	expect_eq(m.list.stations.size(), 1)
	expect_eq(m.list.stations[0].id, &"mine")


func test_source_round_trips_through_saved_configuration() -> void:
	DirAccess.make_dir_recursive_absolute(TMP_DIR)
	var cm: TerrainLabConfigModel = TerrainLabConfigModel.new(TMP_DIR)
	cm.seed_model.set_value(99)
	cm.sites.size_name = &"large"
	cm.sites.set_source(TerrainLabSitesModel.Source.POINT_BUY, 99, cm.preset)
	var n: int = cm.stations.stations.size()
	expect(n > 0)
	expect_eq(cm.save_as("sites_rt"), OK)
	cm.sites.source = TerrainLabSitesModel.Source.CUSTOM
	cm.sites.size_name = &"light"
	cm.stations.stations = []
	expect_eq(cm.apply("sites_rt"), OK)
	expect_eq(cm.sites.source, TerrainLabSitesModel.Source.POINT_BUY)
	expect_eq(cm.sites.size_name, &"large")
	expect_eq(cm.stations.stations.size(), n)
	cm.sites.set_source(TerrainLabSitesModel.Source.CUSTOM)
	expect_eq(cm.save(), OK)
	cm.sites.source = TerrainLabSitesModel.Source.POINT_BUY
	expect_eq(cm.apply("sites_rt"), OK)
	expect_eq(cm.sites.source, TerrainLabSitesModel.Source.CUSTOM)
	cm.delete("sites_rt")
