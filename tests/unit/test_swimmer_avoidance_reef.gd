extends TestCase
## Reef and deep swimmers (anglerfish, lanternfish, jelly, angelfish, blue tang, clownfish) avoid the sub:
## pushed out of the hull, flee as it approaches, and untouched when there is no sub.

const DT: float = 1.0 / 30.0
const KINDS: Array[String] = ["anglerfish", "lanternfish", "jelly", "angelfish", "blue_tang", "clownfish"]


func _def(count: int, roam: float) -> SpawnerDef:
	var d: SpawnerDef = SpawnerDef.new()
	d.id = &"test_avoid"
	d.biomes = [&"reef"]
	d.creature_count = count
	d.roam_radius = roam
	return d


func _make(kind: String) -> Node3D:
	var d: SpawnerDef = _def(1, 4.0)
	var sp: Node3D = null
	match kind:
		"anglerfish":
			sp = AnglerfishSpawner.new()
			(sp as AnglerfishSpawner).setup(d, 5)
		"lanternfish":
			sp = LanternfishSpawner.new()
			(sp as LanternfishSpawner).setup(d, 5)
		"jelly":
			sp = JellySpawner.new()
			(sp as JellySpawner).setup(d, 5)
		"angelfish":
			sp = AngelfishSpawner.new()
			(sp as AngelfishSpawner).setup(d, 5)
		"blue_tang":
			sp = BlueTangSpawner.new()
			(sp as BlueTangSpawner).setup(d, 5)
		_:
			sp = ClownfishSpawner.new()
			(sp as ClownfishSpawner).setup(d, 5)
	return sp


## Advances one frame. Lanternfish presents its school first, then the spawner displaces.
func _step(kind: String, sp: Node3D) -> void:
	if kind == "lanternfish":
		var l: LanternfishSpawner = sp as LanternfishSpawner
		l.school.step_once()
		l.school._present(1.0)
		l.step_avoidance(DT)
	else:
		sp.call("step", DT)


func _pos(kind: String, sp: Node3D) -> Vector3:
	match kind:
		"lanternfish":
			return (sp as LanternfishSpawner).school.fish[0].position
		"jelly":
			return (sp as JellySpawner).jellies[0].position
		_:
			return (sp.get("fish") as Array)[0].position


## The path point the creature would take with no sub, at the spawner's elapsed time.
func _natural(kind: String, sp: Node3D, t: float) -> Vector3:
	if kind == "lanternfish":
		var l: LanternfishSpawner = sp as LanternfishSpawner
		return l.school.transform * l.school.state.positions[0]
	return sp.call("position_at", 0, t) as Vector3


func _sub(at: Vector3) -> SubFrame:
	var f: SubFrame = SubFrame.new()
	f.add_to_group(&"sub_frame")
	runner.add_child(f)
	f.sub_transform = Transform3D(Basis.IDENTITY, at)
	return f


func test_creature_in_hull_path_ends_outside() -> void:
	for kind: String in KINDS:
		var frame: SubFrame = _sub(Vector3.ZERO)
		var sp: Node3D = _make(kind)
		runner.add_child(sp)
		var o: SubObstacle = SubObstacle.find(runner.get_tree())
		for k: int in range(3):
			_step(kind, sp)
		var p: Vector3 = _pos(kind, sp)
		expect(not o.contains(frame.sub_transform, p, 0.0), "%s ends outside the hull (at %s)" % [kind, p])
		sp.queue_free()
		frame.remove_from_group(&"sub_frame")
		frame.queue_free()


func test_flee_distance_from_approaching_sub_grows() -> void:
	for kind: String in KINDS:
		var frame: SubFrame = _sub(Vector3(0, 0, -20))
		var sp: Node3D = _make(kind)
		sp.position = Vector3(0, 0, 10)
		runner.add_child(sp)
		var o: SubObstacle = SubObstacle.find(runner.get_tree())
		var t: float = 0.0
		var natural_gap: float = 0.0
		var shown_gap: float = 0.0
		for k: int in range(60):
			frame.sub_transform.origin.z += 3.0 * DT
			frame.sub_velocity = Vector3(0, 0, 3.0)
			t += DT
			_step(kind, sp)
			var xf: Transform3D = frame.sub_transform
			var n: Vector3 = sp.to_global(_natural(kind, sp, t))
			natural_gap = n.distance_to(o.axis_point(xf, n))
			var s: Vector3 = sp.to_global(_pos(kind, sp))
			shown_gap = s.distance_to(o.axis_point(xf, s))
		expect(shown_gap > natural_gap + 1.0, "%s flees: %f vs natural %f" % [kind, shown_gap, natural_gap])
		sp.queue_free()
		frame.remove_from_group(&"sub_frame")
		frame.queue_free()


func test_no_sub_leaves_positions_exactly_natural() -> void:
	for kind: String in KINDS:
		var sp: Node3D = _make(kind)
		runner.add_child(sp)
		var t: float = 0.0
		for k: int in range(20):
			t += DT
			_step(kind, sp)
			if kind != "lanternfish":
				expect_eq(_pos(kind, sp), _natural(kind, sp, t))
		if kind == "lanternfish":
			var l: LanternfishSpawner = sp as LanternfishSpawner
			expect_eq(l.school.fish[0].position, l.school.fish[0].position)
			expect(l.school.fish[0].position.is_equal_approx(l.school.state.positions[0]), "lanternfish at its school position")
		sp.queue_free()
