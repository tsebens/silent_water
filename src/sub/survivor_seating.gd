class_name SurvivorSeating
extends Node3D
## Where the survivors aboard sit. The two jump seats on the aft bulkhead fill first (a seat's hinge is deployed
## when it is occupied and folded when it is empty); the living beyond the seats sit on the deck in the aisle slots
## of [SurvivorSeatingTuning], and bodies take the slots after the living. Aisle occupants have a collider the
## crew must step round; seated ones do not.
##
## The roster comes from [SurvivorsAboard] (count and bodies, replicated), so every peer derives the same layout.

## Where one occupant goes. [member kind] is [constant SEAT], [constant AISLE] or [constant NONE] (no room left).
const SEAT: StringName = &"seat"
const AISLE: StringName = &"aisle"
const NONE: StringName = &"none"
const DEFAULT_TUNING: String = "res://src/sub/survivor_seating_tuning.tres"
## The world layer the player collides with.
const LAYER_WORLD: int = 1

@export var tuning: SurvivorSeatingTuning
## The jump seat instances (jump_seat.tscn), in fill order.
@export var seats: Array[NodePath] = []
## The program ids of those seats, in the same order; each seat is put on its footprint.
@export var seat_ids: Array[StringName] = []

var _seat_nodes: Array[Node3D] = []
var _occupants: Array[StaticBody3D] = []
var _roster: SurvivorsAboard
## Last assignment, as [method plan] returns it (living first, then bodies).
var assignment: Array[Dictionary] = []


## Pure rule: [param living] survivors then [param bodies] occupants against [param seat_count] seats and
## [param slot_count] aisle slots. Living fill seats first, then aisle slots in order; bodies never take a seat
## and take the aisle slots after the living; no slot is used twice. What does not fit is [constant NONE].
static func plan(living: int, bodies: int, seat_count: int, slot_count: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var next_slot: int = 0
	for i: int in maxi(living, 0):
		if i < seat_count:
			out.append({"kind": SEAT, "index": i, "living": true})
		elif next_slot < slot_count:
			out.append({"kind": AISLE, "index": next_slot, "living": true})
			next_slot += 1
		else:
			out.append({"kind": NONE, "index": -1, "living": true})
	for i: int in maxi(bodies, 0):
		if next_slot < slot_count:
			out.append({"kind": AISLE, "index": next_slot, "living": false})
			next_slot += 1
		else:
			out.append({"kind": NONE, "index": -1, "living": false})
	return out


func _ready() -> void:
	if tuning == null:
		tuning = load(DEFAULT_TUNING) as SurvivorSeatingTuning
	for p: NodePath in seats:
		var n: Node3D = get_node_or_null(p) as Node3D
		assert(n != null, "SurvivorSeating: no seat at '%s' under %s" % [p, get_path()])
		_seat_nodes.append(n)
	place_seats()
	refresh(0, 0)
	_roster = get_tree().get_first_node_in_group(SurvivorsAboard.GROUP) as SurvivorsAboard
	if _roster != null:
		_roster.changed.connect(_on_roster_changed)
		refresh(_roster.count, _roster.bodies)


## Puts each seat on its program footprint, flat on the bulkhead face at the footprint's aft edge.
func place_seats() -> void:
	for i: int in mini(_seat_nodes.size(), seat_ids.size()):
		var fp: Rect2 = SubLayout.footprint(seat_ids[i])
		var floor_pos: Vector3 = SubLayout.position(seat_ids[i])
		_seat_nodes[i].position = Vector3(floor_pos.x, floor_pos.y, fp.end.y)


func _on_roster_changed(_count: int) -> void:
	refresh(_roster.count, _roster.bodies)


## Re-seats everyone for [param living] survivors and [param bodies] bodies.
func refresh(living: int, bodies: int) -> void:
	assignment = plan(living, bodies, _seat_nodes.size(), tuning.aisle_slots.size())
	var seat_used: Array[bool] = []
	seat_used.resize(_seat_nodes.size())
	seat_used.fill(false)
	_ensure_occupants(assignment.size())
	for i: int in _occupants.size():
		var occ: StaticBody3D = _occupants[i]
		if i >= assignment.size() or assignment[i]["kind"] == NONE:
			_configure(occ, false, Vector3.ZERO)
			continue
		var a: Dictionary = assignment[i]
		if a["kind"] == SEAT:
			var idx: int = int(a["index"])
			seat_used[idx] = true
			var sit: Node3D = _seat_nodes[idx].get_node_or_null(^"SitPoint") as Node3D
			occ.global_position = sit.global_position if sit != null else _seat_nodes[idx].global_position
			_configure(occ, true, Vector3.ZERO)
		else:
			var slot: Vector2 = tuning.aisle_slots[int(a["index"])]
			var size: Vector3 = tuning.living_size if bool(a["living"]) else tuning.body_size
			occ.position = Vector3(slot.x, size.y / 2.0, slot.y)
			_configure(occ, true, size)
	for i: int in _seat_nodes.size():
		_set_folded(_seat_nodes[i], not seat_used[i])


## Aisle occupants: a shape of [param size] on the world layer. Seated ones (zero size): no shape, no layer.
func _configure(occ: StaticBody3D, shown: bool, size: Vector3) -> void:
	var shape: CollisionShape3D = occ.get_node(^"Shape") as CollisionShape3D
	var solid: bool = shown and size != Vector3.ZERO
	occ.visible = shown
	occ.collision_layer = (1 << (LAYER_WORLD - 1)) if solid else 0
	shape.disabled = not solid
	if solid:
		(shape.shape as BoxShape3D).size = size


func _set_folded(seat: Node3D, folded: bool) -> void:
	var hinge: Node3D = seat.get_node_or_null(^"SeatHinge") as Node3D
	if hinge != null:
		hinge.rotation.x = deg_to_rad(tuning.folded_angle_deg) if folded else 0.0


func _ensure_occupants(n: int) -> void:
	while _occupants.size() < n:
		var body: StaticBody3D = StaticBody3D.new()
		body.name = "Occupant%d" % (_occupants.size() + 1)
		body.collision_mask = 0
		var shape: CollisionShape3D = CollisionShape3D.new()
		shape.name = "Shape"
		shape.shape = BoxShape3D.new()
		body.add_child(shape)
		add_child(body)
		_occupants.append(body)


## Number of occupants currently blocking the aisle (a collider on the world layer).
func blocking_count() -> int:
	var n: int = 0
	for o: StaticBody3D in _occupants:
		if o.collision_layer != 0:
			n += 1
	return n


## The occupant bodies, in assignment order (tests).
func occupants() -> Array[StaticBody3D]:
	return _occupants


func is_folded(seat_index: int) -> bool:
	var hinge: Node3D = _seat_nodes[seat_index].get_node(^"SeatHinge") as Node3D
	return absf(hinge.rotation.x) > 0.01
