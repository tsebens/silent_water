extends TestCase
## Terrain Lab models: configurations round-trip every input Resource, the property tree follows a
## Resource's exports, the seed parses and randomizes deterministically.

const TMP_DIR: String = "user://terrain_lab_test"


class TreeProbe:
	extends Resource
	@export var count: int = 3
	@export_range(0.0, 2.0, 0.1) var amount: float = 1.0
	@export var on: bool = true
	@export_enum("Low", "Mid:5", "High") var level: int = 0
	@export var falloff: Curve = Curve.new()
	@export var span: Vector2 = Vector2(1, 2)
	@export_group("Wind")
	@export var gust: float = 0.5
	@export_subgroup("Fine")
	@export var ripple: float = 0.1
	@export_group("")
	@export var inner: TreeInner = TreeInner.new()


class TreeInner:
	extends Resource
	@export var depth: int = 7


func _model() -> TerrainLabConfigModel:
	var m: TerrainLabConfigModel = TerrainLabConfigModel.new(TMP_DIR)
	for n: String in m.names():
		m.delete(n)
	m.load_placeholder_stations()
	return m


func after_each() -> void:
	var m: TerrainLabConfigModel = TerrainLabConfigModel.new(TMP_DIR)
	for n: String in m.names():
		m.delete(n)


func _tweak(m: TerrainLabConfigModel, k: float) -> void:
	m.preset.width_m = 1000.0 + k
	m.rules.landform.warp_amount_m = 10.0 + k
	m.rules.landform.pit_count = Vector2i(int(k), int(k) + 1)
	m.rules.erosion.incise_iterations = 2 + int(k)
	m.rules.feature.vent_spacing_m = 50.0 + k
	m.rules.layout.volume_frac = 0.1 + k / 1000.0
	m.rules.gate.min_separation_m = 99.0 + k
	m.stations.stations[0].footprint_m = 11.0 + k
	m.stations.stations[0].attractors[0].weight = 4.0 + k
	m.stations.stations.remove_at(1)
	m.seed_model.set_value(1000 + int(k))


func test_round_trip_save_as_apply() -> void:
	var m: TerrainLabConfigModel = _model()
	_tweak(m, 5.0)
	expect_eq(m.save_as("First One"), OK)
	expect_eq(m.selected, "first_one")
	expect_eq(m.save_as("first one"), ERR_ALREADY_EXISTS)
	expect_eq(m.save_as("   "), ERR_INVALID_PARAMETER)
	var other: TerrainLabConfigModel = TerrainLabConfigModel.new(TMP_DIR)
	other.load_placeholder_stations()
	expect_eq(other.apply("first_one"), OK)
	expect_near(other.preset.width_m, 1005.0)
	expect_near(other.rules.landform.warp_amount_m, 15.0)
	expect_eq(other.rules.landform.pit_count, Vector2i(5, 6))
	expect_eq(other.rules.erosion.incise_iterations, 7)
	expect_near(other.rules.feature.vent_spacing_m, 55.0)
	expect_near(other.rules.layout.volume_frac, 0.105)
	expect_near(other.rules.gate.min_separation_m, 104.0)
	expect_near(other.stations.stations[0].footprint_m, 16.0)
	expect_near(other.stations.stations[0].attractors[0].weight, 9.0)
	expect_eq(other.stations.stations.size(), 7)
	expect_eq(other.seed_model.value, 1005)


func test_apply_one_then_another_leaks_nothing() -> void:
	var m: TerrainLabConfigModel = _model()
	m.save_as("base")
	_tweak(m, 5.0)
	m.save_as("tweaked")
	var reference: TerrainLabConfigModel = TerrainLabConfigModel.new(TMP_DIR)
	reference.load_placeholder_stations()
	expect_eq(m.apply("tweaked"), OK)
	expect_eq(m.apply("base"), OK)
	expect_near(m.preset.width_m, reference.preset.width_m)
	expect_near(m.rules.landform.warp_amount_m, reference.rules.landform.warp_amount_m)
	expect_eq(m.rules.landform.pit_count, reference.rules.landform.pit_count)
	expect_eq(m.rules.erosion.incise_iterations, reference.rules.erosion.incise_iterations)
	expect_near(m.rules.gate.min_separation_m, reference.rules.gate.min_separation_m)
	expect_eq(m.stations.stations.size(), 8)
	expect_near(m.stations.stations[0].footprint_m, reference.stations.stations[0].footprint_m)
	expect_near(m.stations.stations[0].attractors[0].weight, reference.stations.stations[0].attractors[0].weight)
	expect_eq(m.seed_model.value, 0)
	# Applying must not alias the saved snapshot: editing live inputs leaves the file as it was.
	m.rules.gate.min_separation_m = 1.0
	expect_eq(m.apply("base"), OK)
	expect_near(m.rules.gate.min_separation_m, reference.rules.gate.min_separation_m)


func test_save_overwrites_selected_and_delete() -> void:
	var m: TerrainLabConfigModel = _model()
	expect_eq(m.save(), ERR_UNCONFIGURED)
	m.save_as("a")
	m.rules.gate.min_separation_m = 123.0
	expect_eq(m.save(), OK)
	m.rules.gate.min_separation_m = 1.0
	m.apply("a")
	expect_near(m.rules.gate.min_separation_m, 123.0)
	expect_eq(m.names(), PackedStringArray(["a"]))
	expect_eq(m.delete("a"), OK)
	expect_eq(m.names().size(), 0)
	expect_eq(m.selected, "")
	expect_eq(m.delete("a"), ERR_FILE_NOT_FOUND)
	expect_eq(m.apply("a"), ERR_FILE_NOT_FOUND)


func test_apply_keeps_live_references() -> void:
	var m: TerrainLabConfigModel = _model()
	m.save_as("x")
	var rules: TerrainRules = m.rules
	var gate: GateRules = m.rules.gate
	m.apply("x")
	expect(m.rules == rules and m.rules.gate == gate, "apply writes in place")


func test_committed_default_configuration() -> void:
	var c: TerrainConfiguration = load("res://addons/terrain_lab/configurations/default.tres") as TerrainConfiguration
	expect(c != null, "default.tres loads")
	if c == null:
		return
	expect_eq(c.stations.stations.size(), 8)
	expect_eq(c.stations.problems().size(), 0)
	expect_near(c.rules.gate.min_station_share, 0.6)
	expect_near(c.preset.width_m, 1700.0)


func _find(node: Dictionary, name: String) -> Dictionary:
	for c: Dictionary in node["children"] as Array[Dictionary]:
		if c["kind"] == "group":
			if c["label"] == name:
				return c
			var r: Dictionary = _find(c, name)
			if not r.is_empty():
				return r
		elif c["name"] == name:
			return c
	return {}


func test_property_tree_kinds_and_groups() -> void:
	var tree: Dictionary = TerrainLabPropertyTree.build(TreeProbe.new(), "Probe")
	expect_eq(_find(tree, "count")["kind"], "int")
	var amount: Dictionary = _find(tree, "amount")
	expect_eq(amount["kind"], "float")
	expect_near(amount["max"] as float, 2.0)
	expect_near(amount["step"] as float, 0.1)
	expect_eq(_find(tree, "on")["kind"], "bool")
	var level: Dictionary = _find(tree, "level")
	expect_eq(level["kind"], "enum")
	expect_eq((level["options"] as Array[Dictionary])[1]["value"], 5)
	expect_eq((level["options"] as Array[Dictionary])[2]["value"], 6)
	expect_eq(_find(tree, "falloff")["kind"], "curve")
	expect_eq(_find(tree, "span")["kind"], "vector")
	var wind: Dictionary = _find(tree, "Wind")
	expect(not wind.is_empty() and not _find(wind, "gust").is_empty(), "gust in Wind")
	expect(not _find(wind, "Fine").is_empty() and not _find(_find(wind, "Fine"), "ripple").is_empty(), "ripple in Wind/Fine")
	var inner: Dictionary = _find(tree, "Inner")
	expect(not inner.is_empty() and not _find(inner, "depth").is_empty(), "nested Resource is a group")
	expect(_find(tree, "gust").get("key", "") == "Probe/Wind/gust", "stable key")


func test_property_tree_covers_every_rule_export() -> void:
	# A new export on a rules Resource appears without UI change: every script variable has a node.
	for res: Resource in [MapPreset.new(), LandformRules.new(), ErosionRules.new(), FeatureRules.new(), LayoutRules.new(), GateRules.new(), DetailRules.new()]:
		var names: Array[String] = []
		for n: Dictionary in TerrainLabPropertyTree.properties(TerrainLabPropertyTree.build(res, "R")):
			names.append(n["name"] as String)
		for p: Dictionary in res.get_property_list():
			if (p["usage"] as int) & PROPERTY_USAGE_SCRIPT_VARIABLE:
				expect(names.has(p["name"] as String), "%s.%s has a node" % [(res.get_script() as Script).resource_path, p["name"]])


func test_property_tree_empty_group_pruned() -> void:
	var tree: Dictionary = TerrainLabPropertyTree.build(TerrainRules.new(), "Rules")
	expect(not _find(tree, "Cliff").is_empty(), "feature rules' Cliff group is nested")
	expect_eq((tree["children"] as Array[Dictionary]).size(), 8)


func test_seed_model() -> void:
	var s: TerrainLabSeed = TerrainLabSeed.new()
	expect(s.set_value(42) and s.value == 42, "set")
	expect(not s.set_value(-1), "negative rejected")
	expect_eq(s.value, 42)
	expect(s.parse(" 123 "), "parse")
	expect_eq(s.value, 123)
	for bad: String in ["", "abc", "1.5", "-4", "99999999999", "12x"]:
		expect(not s.parse(bad), "rejects '%s'" % bad)
	expect_eq(s.value, 123)
	var a: RandomNumberGenerator = RandomNumberGenerator.new()
	a.seed = 7
	var b: RandomNumberGenerator = RandomNumberGenerator.new()
	b.seed = 7
	var va: int = s.randomize_seed(a)
	expect_eq(va, TerrainLabSeed.new().randomize_seed(b))
	expect(va >= 0 and va <= TerrainLabSeed.MAX_SEED, "in range")
	expect_eq(s.value, va)


func test_network_tuning_is_saved_applied_and_defaults_for_an_old_configuration() -> void:
	var m: TerrainLabConfigModel = _model()
	m.network.dead_line_fraction = 0.4
	m.network.marker_spacing_m = 80.0
	expect_eq(m.save_as("net"), OK)
	var live: NetworkTuning = m.network
	m.network.dead_line_fraction = 0.0
	expect_eq(m.apply("net"), OK)
	expect(m.network == live, "apply keeps the live network Resource")
	expect_near(m.network.dead_line_fraction, 0.4, 0.0001)
	expect_near(m.network.marker_spacing_m, 80.0, 0.0001)
	var snap: TerrainConfiguration = m.snapshot()
	m.network.marker_spacing_m = 10.0
	expect_near(snap.network.marker_spacing_m, 80.0, 0.0001, "a snapshot does not share the live tuning")
	var other: TerrainConfiguration = m.snapshot()
	expect(snap.fingerprint() != other.fingerprint(), "the tuning is part of the fingerprint")
	# The committed default was saved before the lab had the stage: it loads with the Resource's defaults.
	var fresh: TerrainLabConfigModel = TerrainLabConfigModel.new()
	fresh.network.dead_line_fraction = 0.9
	expect_eq(fresh.apply("default"), OK)
	expect_near(fresh.network.dead_line_fraction, NetworkTuning.new().dead_line_fraction, 0.0001)
