extends TestCase
## SurvivorSeating: the jump seats fill first, then the aisle slots in a fixed order, bodies after the living;
## aisle occupants block the player, seated ones do not.

const SEAT_SCENE: String = "res://assets/models/furniture/jump_seat/jump_seat.tscn"

var seating: SurvivorSeating


func before_each() -> void:
	seating = SurvivorSeating.new()
	seating.seats = [NodePath("SeatA"), NodePath("SeatB")]
	seating.seat_ids = [&"jump_seat_port", &"jump_seat_starboard"]
	for n: String in ["SeatA", "SeatB"]:
		var seat: Node3D = (load(SEAT_SCENE) as PackedScene).instantiate() as Node3D
		seat.name = n
		seating.add_child(seat)
	runner.add_child(seating)


func after_each() -> void:
	seating.queue_free()


func _slots() -> int:
	return seating.tuning.aisle_slots.size()


func test_survivors_fill_seats_then_aisle_in_order_without_reuse() -> void:
	var plan: Array[Dictionary] = SurvivorSeating.plan(2 + _slots(), 0, 2, _slots())
	expect_eq(plan.size(), 2 + _slots())
	for i: int in 2:
		expect(plan[i]["kind"] == SurvivorSeating.SEAT and plan[i]["index"] == i, "survivor %d takes seat %d" % [i, i])
	for i: int in _slots():
		var a: Dictionary = plan[2 + i]
		expect(a["kind"] == SurvivorSeating.AISLE and a["index"] == i, "survivor %d takes aisle slot %d" % [2 + i, i])
	var used: Dictionary = {}
	for a: Dictionary in plan:
		var key: String = "%s:%d" % [a["kind"], a["index"]]
		expect(not used.has(key), "%s used once" % key)
		used[key] = true


func test_bodies_take_aisle_slots_after_the_living_and_never_a_seat() -> void:
	var plan: Array[Dictionary] = SurvivorSeating.plan(3, 2, 2, 4)
	expect(plan[2]["kind"] == SurvivorSeating.AISLE and plan[2]["index"] == 0, "third living takes the first slot")
	expect(plan[3]["kind"] == SurvivorSeating.AISLE and plan[3]["index"] == 1 and not plan[3]["living"], "first body is next")
	expect(plan[4]["index"] == 2, "second body after it")
	var bodies_only: Array[Dictionary] = SurvivorSeating.plan(0, 2, 2, 4)
	expect(bodies_only[0]["kind"] == SurvivorSeating.AISLE and bodies_only[0]["index"] == 0, "bodies skip the empty seats")
	var full: Array[Dictionary] = SurvivorSeating.plan(2, 5, 2, 4)
	expect_eq(full[full.size() - 1]["kind"], SurvivorSeating.NONE, "no room left is reported, not stacked")


func test_aisle_occupant_blocks_the_player_and_a_seated_one_does_not() -> void:
	seating.refresh(3, 0)
	var occ: Array[StaticBody3D] = seating.occupants()
	var seated: StaticBody3D = occ[0]
	var aisle: StaticBody3D = occ[2]
	expect_eq(seated.collision_layer, 0, "seated occupant is on no layer")
	expect((seated.get_node(^"Shape") as CollisionShape3D).disabled, "seated occupant has no active shape")
	var player_mask: int = (load("res://src/player/player.tscn") as PackedScene).instantiate().collision_mask
	expect((aisle.collision_layer & player_mask) != 0, "aisle occupant is on a layer the player collides with")
	expect(not (aisle.get_node(^"Shape") as CollisionShape3D).disabled, "aisle occupant has an active shape")
	expect_eq(seating.blocking_count(), 1)


func test_seat_pivot_deployed_when_occupied_folded_when_empty() -> void:
	expect(seating.is_folded(0) and seating.is_folded(1), "both folded with nobody aboard")
	seating.refresh(1, 0)
	expect(not seating.is_folded(0), "first seat deployed")
	expect(seating.is_folded(1), "second seat still folded")
	seating.refresh(2, 0)
	expect(not seating.is_folded(1), "second seat deployed")
	seating.refresh(0, 1)
	expect(seating.is_folded(0) and seating.is_folded(1), "a body does not take a seat")


func test_aisle_slots_are_clear_of_stations_and_inside_the_hull() -> void:
	var t: SurvivorSeatingTuning = seating.tuning
	var rects: Array[Rect2] = []
	for slot: Vector2 in t.aisle_slots:
		for size: Vector3 in [t.living_size, t.body_size]:
			var r: Rect2 = Rect2(slot.x - size.x / 2.0, slot.y - size.z / 2.0, size.x, size.z)
			for id: StringName in SubLayout.ids():
				if bool(SubLayout.record(id).get("mounted", false)) or String(SubLayout.record(id)["kind"]) == "floor_hatch":
					continue
				expect(not r.grow(-0.001).intersects(SubLayout.footprint(id)), "slot %s clears %s" % [slot, id])
			for c: Vector2 in [r.position, r.end, Vector2(r.position.x, r.end.y), Vector2(r.end.x, r.position.y)]:
				expect(absf(c.x) < SubLayout.hull_inner_half(c.y).x, "slot corner %s is inside the hull" % c)
		rects.append(Rect2(slot.x - t.living_size.x / 2.0, slot.y - t.body_size.z / 2.0, t.living_size.x, t.body_size.z))
	for i: int in rects.size():
		for j: int in range(i + 1, rects.size()):
			expect(not rects[i].grow(-0.001).intersects(rects[j]), "slots %d and %d do not overlap" % [i, j])


func test_interior_has_the_roster_and_the_seating() -> void:
	var interior: Node = (load("res://src/sub/interior.tscn") as PackedScene).instantiate()
	var roster: SurvivorsAboard = interior.get_node_or_null("SurvivorsAboard") as SurvivorsAboard
	expect(roster != null, "interior.tscn has a SurvivorsAboard")
	var seating_node: SurvivorSeating = interior.get_node_or_null("SurvivorSeating") as SurvivorSeating
	expect(seating_node != null, "interior.tscn has a SurvivorSeating")
	interior.free()
