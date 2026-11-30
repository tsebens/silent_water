extends TestCase
## Census: counting a synthetic placement list, the view and draw-radius cut-offs, the targets' verdicts, determinism.


func _def(id: StringName, spawner: bool = false, draw_radius: float = 0.0) -> DecorationDef:
	var d: DecorationDef = SpawnerDef.new() if spawner else DecorationDef.new()
	d.id = id
	d.draw_radius = draw_radius
	if not spawner:
		d.kind = DecorationDef.Kind.BIOTIC_PROP
	return d


func _at(def: DecorationDef, x: float, z: float) -> Decorator.Placed:
	var p: Decorator.Placed = Decorator.Placed.new()
	p.def = def
	p.transform = Transform3D(Basis.IDENTITY, Vector3(x, -50.0, z))
	return p


func _list() -> Array[Decorator.Placed]:
	var coral: DecorationDef = _def(&"coral")
	var fan: DecorationDef = _def(&"fan")
	var fish: DecorationDef = _def(&"fish", true)
	var shark: DecorationDef = _def(&"shark", true, 300.0)
	return [_at(coral, 10, 0), _at(coral, 0, -30), _at(coral, 99, 0), _at(coral, 150, 0),
			_at(fan, -20, 20), _at(fish, 50, 50), _at(fish, 90, 90), _at(shark, 250, 0)] as Array[Decorator.Placed]


func _target(metric: ViewTarget.Metric, entries: Array[StringName], lo: int, hi: int) -> ViewTarget:
	var t: ViewTarget = ViewTarget.new()
	t.band = &"dim"
	t.metric = metric
	t.entries = entries
	t.min_count = lo
	t.max_count = hi
	return t


func test_counts_props_and_groups_within_the_view() -> void:
	var s: Census.Sample = Census.count(_list(), Vector2.ZERO, 100.0)
	expect_eq(s.props.get(&"coral"), 3, "coral inside 100 m (150 m one is out)")
	expect_eq(s.props.get(&"fan"), 1)
	expect_eq(s.groups.get(&"fish"), 1, "the fish group at 127 m is out")
	expect(not s.groups.has(&"shark"), "outside the view distance")


func test_an_entry_draw_radius_caps_the_view() -> void:
	var s: Census.Sample = Census.count(_list(), Vector2.ZERO, 400.0)
	expect_eq(s.groups.get(&"shark"), 1, "its own 300 m radius reaches 250 m")
	expect_eq(s.props.get(&"coral"), 3, "coral keeps the 100 m site radius")
	expect_eq(Census.count(_list(), Vector2.ZERO, 400.0, 200.0).props.get(&"coral"), 4)


func test_creatures_sum_the_spawner_counts() -> void:
	var f: SpawnerDef = _def(&"fish", true) as SpawnerDef
	f.creature_count = 7
	var s: Census.Sample = Census.count([_at(f, 1, 1), _at(f, 2, 2)] as Array[Decorator.Placed], Vector2.ZERO, 100.0)
	expect_eq(s.creatures.get(&"fish"), 14)


func test_measure_filters_by_entry_and_metric() -> void:
	var s: Census.Sample = Census.count(_list(), Vector2.ZERO, 100.0)
	expect_eq(Census.measure(_target(ViewTarget.Metric.PROPS, [], 0, -1), s), 4, "all props")
	expect_eq(Census.measure(_target(ViewTarget.Metric.PROPS, [&"fan"], 0, -1), s), 1)
	expect_eq(Census.measure(_target(ViewTarget.Metric.GROUPS, [], 0, -1), s), 1)
	expect_eq(Census.measure(_target(ViewTarget.Metric.GROUPS, [&"shark"], 0, -1), s), 0)


func test_target_verdicts_and_applicability() -> void:
	var t: ViewTarget = _target(ViewTarget.Metric.PROPS, [], 3, 5)
	expect(t.is_met(3) and t.is_met(5) and not t.is_met(2) and not t.is_met(6))
	t.max_count = -1
	expect(t.is_met(100))
	expect(t.applies_to(&"dim", &"reef") and not t.applies_to(&"dark", &"reef"))
	t.biome = &"reef"
	expect(t.applies_to(&"dim", &"reef") and not t.applies_to(&"dim", &"mud_flat"))


func test_report_is_deterministic_and_names_verdicts() -> void:
	var targets: ViewTargets = ViewTargets.new()
	targets.targets = [_target(ViewTarget.Metric.PROPS, [], 3, 5), _target(ViewTarget.Metric.GROUPS, [], 2, 3)] as Array[ViewTarget]
	var s: Census.Sample = Census.count(_list(), Vector2.ZERO, 100.0)
	s.band = &"dim"
	var samples: Array[Census.Sample] = [s]
	var a: String = Census.report(samples, targets)
	expect_eq(a, Census.report(samples, targets))
	expect(a.contains("MET") and a.contains("MISSED"), "one met, one missed")
	expect_eq(Census.count(_list(), Vector2.ZERO, 100.0).props, Census.count(_list(), Vector2.ZERO, 100.0).props)


func test_shipped_targets_load_and_name_known_bands_and_entries() -> void:
	var targets: ViewTargets = load(ViewTargets.DEFAULT_PATH) as ViewTargets
	expect(targets != null and not targets.targets.is_empty())
	var bands: DepthBands = load("res://assets/biota/depth_bands.tres") as DepthBands
	var ids: Array[StringName] = []
	for d: DecorationDef in DecorationRegistry.load_dir().entries():
		ids.append(d.id)
	for t: ViewTarget in targets.targets:
		expect(bands.names.has(t.band), "band %s of %s" % [t.band, t.label])
		for e: StringName in t.entries:
			expect(ids.has(e), "entry %s of %s" % [e, t.label])
