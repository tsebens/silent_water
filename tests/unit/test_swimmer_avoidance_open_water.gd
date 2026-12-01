extends TestCase
## The six open-water spawners (shark, sea turtle, sailfish, stingray, squid, moray eel) avoid the sub.

const DT: float = 1.0 / 60.0
## [spawner script, property holding its creatures]
const KINDS: Array = [
	["res://src/creature/shark_spawner.gd", "sharks"],
	["res://src/creature/sea_turtle_spawner.gd", "turtles"],
	["res://src/creature/sailfish_spawner.gd", "fish"],
	["res://src/creature/stingray_spawner.gd", "rays"],
	["res://src/creature/squid_spawner.gd", "squid"],
	["res://src/creature/moray_eel_spawner.gd", "fish"],
]
const FLEE: String = "res://src/creature/avoidance_flee_tuning.tres"
const CURIOUS: String = "res://src/creature/avoidance_curious_tuning.tres"

var _frame: SubFrame = null


func _spawner(kind: Array) -> Node3D:
	var sp: Node3D = (load(kind[0] as String) as GDScript).new() as Node3D
	var d: SpawnerDef = SpawnerDef.new()
	d.id = &"test_open_water"
	d.biomes = [&"reef"]
	d.creature_count = 1
	d.roam_radius = 40.0
	sp.call("setup", d, 7)
	runner.add_child(sp)
	return sp


func _creature(sp: Node3D, kind: Array) -> Node3D:
	return (sp.get(kind[1] as String) as Array)[0] as Node3D


func _add_sub(at: Vector3) -> void:
	_frame = SubFrame.new()
	_frame.add_to_group(&"sub_frame")
	runner.add_child(_frame)
	_frame.sub_transform = Transform3D(Basis.IDENTITY, at)


func _remove_sub() -> void:
	if _frame != null:
		runner.remove_child(_frame)
		_frame.free()
		_frame = null


func _gap(o: SubObstacle, p: Vector3) -> float:
	return p.distance_to(o.axis_point(_frame.sub_transform, p))


func test_no_sub_positions_equal_position_at_exactly() -> void:
	for kind: Array in KINDS:
		var sp: Node3D = _spawner(kind)
		var c: Node3D = _creature(sp, kind)
		for k: int in 50:
			sp.call("step", 0.5)
			expect(c.position == sp.call("position_at", 0, 0.5 * (k + 1)), "%s unchanged without a sub" % kind[0])
		sp.queue_free()


func test_creature_on_the_hull_ends_outside() -> void:
	for kind: Array in KINDS:
		var sp: Node3D = _spawner(kind)
		_add_sub(sp.call("position_at", 0, 0.0))
		var o: SubObstacle = SubObstacle.find(runner.get_tree())
		var c: Node3D = _creature(sp, kind)
		var tuning: AvoidanceTuning = sp.get("avoidance_tuning") as AvoidanceTuning
		sp.call("step", DT)
		sp.call("step", DT)
		expect(not o.contains(_frame.sub_transform, c.position, tuning.body_radius - 0.01), "%s outside hull" % kind[0])
		_remove_sub()
		sp.queue_free()


func test_flee_distance_grows_beyond_the_natural_path() -> void:
	for kind: Array in KINDS:
		var sp: Node3D = _spawner(kind)
		var start: Vector3 = sp.call("position_at", 0, 0.0)
		_add_sub(start + Vector3(14.0, 0.0, 0.0))
		var o: SubObstacle = SubObstacle.find(runner.get_tree())
		sp.set("avoidance_tuning", load(FLEE))
		var c: Node3D = _creature(sp, kind)
		var t: float = 0.0
		for k: int in 120:
			sp.call("step", DT)
			t += DT
		var nat: Vector3 = sp.call("position_at", 0, t)
		expect(_gap(o, c.position) > _gap(o, nat) + 1.0, "%s fled past its natural path" % kind[0])
		expect(_gap(o, c.position) > _gap(o, start) - 0.5 or _gap(o, nat) > _gap(o, start), "%s did not close in" % kind[0])
		_remove_sub()
		sp.queue_free()


func test_shark_approaches_holds_then_leaves() -> void:
	var kind: Array = KINDS[0]
	var sp: Node3D = _spawner(kind)
	sp.set("_omega", PackedFloat32Array([0.0]))  # hold the natural path still so only the avoidance moves it
	_add_sub(sp.call("position_at", 0, 0.0) + Vector3(20.0, 0.0, 0.0))
	var o: SubObstacle = SubObstacle.find(runner.get_tree())
	var tuning: AvoidanceTuning = sp.get("avoidance_tuning") as AvoidanceTuning
	expect_eq(tuning.mode, AvoidanceTuning.Mode.CURIOUS)
	var model: AvoidanceModel = null
	var seen: Array[int] = []
	var hold_gap: float = -1.0
	var c: Node3D = _creature(sp, kind)
	for k: int in 60 * 20:
		sp.call("step", DT)
		model = (sp.get("_avoidance") as SwimmerAvoidance)._models[0]
		if seen.is_empty() or seen[-1] != model.state:
			seen.append(model.state)
			if model.state == AvoidanceModel.State.HOLD and hold_gap < 0.0:
				hold_gap = _gap(o, c.position)
	var a: int = seen.find(AvoidanceModel.State.APPROACH)
	var h: int = seen.find(AvoidanceModel.State.HOLD)
	var l: int = seen.find(AvoidanceModel.State.LEAVE)
	expect(a >= 0 and h > a and l > h, "approach, hold, leave in order: %s" % [seen])
	expect(hold_gap <= tuning.curious_standoff + tuning.body_radius + o.hull_radius + 1.0, "held near the stand-off: %f" % hold_gap)
	expect(_gap(o, c.position) > hold_gap + 1.0, "ended farther than it held")
	_remove_sub()
	sp.queue_free()
