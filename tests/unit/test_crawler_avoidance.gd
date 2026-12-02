extends TestCase
## Floor crawlers leave the hull (#1952): push-out for each spawner, a short flee for the octopus, no effect without a sub.

const DT: float = 1.0 / 60.0

var _frame: SubFrame


func _def(count: int, roam: float) -> SpawnerDef:
	var d: SpawnerDef = SpawnerDef.new()
	d.id = &"test_crawler"
	d.biomes = [&"mud_flat"]
	d.creature_count = count
	d.roam_radius = roam
	return d


func _add_sub(pos: Vector3) -> void:
	_frame = SubFrame.new()
	_frame.add_to_group(&"sub_frame")
	runner.add_child(_frame)
	_frame.sub_transform = Transform3D(Basis.IDENTITY, pos)


func _remove_sub() -> void:
	runner.remove_child(_frame)
	_frame.free()
	_frame = null


## Positions of every creature in [param sp], world space.
func _positions(sp: Node3D) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for c: Node in sp.get_children():
		out.append((c as Node3D).global_position)
	return out


func _all_outside(sp: Node3D) -> bool:
	var o: SubObstacle = SubObstacle.find(runner.get_tree())
	for p: Vector3 in _positions(sp):
		if o.contains(_frame.sub_transform, p):
			return false
	return true


func _check_ends_outside(sp: Node3D) -> void:
	sp.setup(_def(4, 2.0), 3)
	runner.add_child(sp)
	_add_sub(Vector3.ZERO)  # the spawner sits at the origin, so every crawler starts inside the hull
	sp.step(DT)
	sp.step(DT)
	expect(_all_outside(sp), "all crawlers outside the hull after 2 frames")
	_remove_sub()
	sp.queue_free()


func test_octopus_leaves_hull() -> void:
	_check_ends_outside(OctopusSpawner.new())


func test_yeti_crab_leaves_hull() -> void:
	_check_ends_outside(YetiCrabSpawner.new())


func test_sea_cucumber_leaves_hull() -> void:
	_check_ends_outside(SeaCucumberSpawner.new())


func test_brittle_star_leaves_hull() -> void:
	_check_ends_outside(BrittleStarSpawner.new())


func test_octopus_distance_grows_from_approaching_sub() -> void:
	var sp: OctopusSpawner = OctopusSpawner.new()
	sp.setup(_def(1, 0.5), 3)
	runner.add_child(sp)
	_add_sub(Vector3(0, 0, -30))
	var o: SubObstacle = SubObstacle.find(runner.get_tree())
	var last: float = 0.0
	for i: int in 600:
		_frame.sub_transform = Transform3D(Basis.IDENTITY, Vector3(0, 0, -30 + 3.0 * DT * i))
		_frame.sub_velocity = Vector3(0, 0, 3)
		sp.step(DT)
		var p: Vector3 = sp.octopuses[0].global_position
		last = p.distance_to(o.axis_point(_frame.sub_transform, p))
	# Left alone the sub would have run it over; it is pushed along ahead of the hull instead.
	expect(last > o.hull_radius, "octopus ends clear of the hull: %f" % last)
	expect(sp.octopuses[0].global_position.z > 0.5, "octopus was displaced ahead of the sub")
	_remove_sub()
	sp.queue_free()


func test_no_sub_leaves_positions_unchanged() -> void:
	var a: OctopusSpawner = OctopusSpawner.new()
	a.setup(_def(2, 4.0), 5)
	runner.add_child(a)
	for k: int in 50:
		a.step(1.0)
	for i: int in 2:
		var want: Vector3 = a.position_at(i, 50.0)
		expect(a.octopuses[i].position.distance_to(want) < 0.001, "octopus %d on its wander" % i)
	a.queue_free()
