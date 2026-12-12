@tool
class_name Ladder
extends Node3D
## The one ladder (#2382): a wall ladder of any height, built from a one-rung section repeated at a fixed pitch, so
## rung spacing, collision and the climb are worked out once for every structure and vehicle.
##
## Frame: the wall on Z=0, the ladder standing out along +Z, its foot on Y=0, centred on X. Rung `i` (0 at the bottom)
## is at [method rung_height]; the top landing is at [method height_m], one half pitch above the top rung. Set
## [member rungs] on the instance, or call [method rungs_for_rise] with the height to climb (a structure kit ladder
## socket's `rise`). The parts, the collision box and the [ClimbTransit] under `Climb` follow.
##
## The generated scene (`tools/cadkit/scenes/ladder.py`) sets the sizes and the part scenes; they are not meant to be
## changed on an instance.

## How fast a climber moves along the ladder (m/s), before [ClimbTransit]'s limits on a climb's duration.
const CLIMB_SPEED_MPS: float = 1.0
## How far the climb's bounds reach round its path (m).
const BOUNDS_MARGIN_M: float = 0.6

## Rungs, counted from the bottom. The ladder is this many pitches tall.
@export_range(2, 80) var rungs: int = 8:
	set(value):
		rungs = clampi(value, 2, 80)
		_queue_rebuild()
## Rail-only sections above the top landing: something to hold while stepping off.
@export_range(0, 6) var rails_above: int = 0:
	set(value):
		rails_above = clampi(value, 0, 6)
		_queue_rebuild()
## False for a ladder that is only dressing (an outside wall a diver swims past): nothing to press E on.
@export var climbable: bool = true:
	set(value):
		climbable = value
		_queue_rebuild()
## Where the climber steps to from the top of the climb, relative to the head of the ladder's line (the ladder's
## frame). Zero leaves the climb ending on the ladder's line at the top landing's height.
@export var step_off: Vector3 = Vector3.ZERO:
	set(value):
		step_off = value
		_queue_rebuild()

@export_group("Generated")
## Distance between rungs (m). A climb animation takes its stride from this.
@export var rung_pitch_m: float = 0.3
## Height of the bottom rung above the foot (m).
@export var first_rung_m: float = 0.15
## The climber's line: how far out from the wall the climber's centre is (m).
@export var climb_line_m: float = 0.5
## A wall bracket at the bottom and top rungs, and at every this many rungs between.
@export var bracket_every: int = 4
## The collision box across the rails (m): X the ladder's width, Y unused, Z the rails' depth; and its centre's Z.
@export var body_size_m: Vector3 = Vector3(0.4, 0.0, 0.05)
@export var body_z_m: float = 0.18
@export var section_scene: PackedScene
@export var rails_scene: PackedScene
@export var bracket_scene: PackedScene
@export var cap_scene: PackedScene

var _pending: bool = false


func _ready() -> void:
	rebuild()


## The rung count for a climb of [param rise_m]: the nearest whole number of pitches, at least two.
static func rungs_for_rise(rise_m: float, pitch_m: float = 0.3) -> int:
	return maxi(2, roundi(rise_m / pitch_m))


## Height of the top landing above the foot (m): a whole number of pitches.
func height_m() -> float:
	return float(rungs) * rung_pitch_m


## Height of rung [param index] above the foot (m); 0 is the bottom rung.
func rung_height(index: int) -> float:
	return first_rung_m + float(index) * rung_pitch_m


## The climb's path in this node's frame: the foot, the head and, with a [member step_off], where the climber ends.
func climb_path() -> PackedVector3Array:
	var head: Vector3 = Vector3(0.0, height_m(), climb_line_m)
	var path: PackedVector3Array = PackedVector3Array([Vector3(0.0, 0.0, climb_line_m), head])
	if not step_off.is_zero_approx():
		path.append(head + step_off)
	return path


func _queue_rebuild() -> void:
	if not is_inside_tree() or _pending:
		return
	_pending = true
	rebuild.call_deferred()


## Lays the parts out and sizes the collision box and the climb. Runs on entering the tree and when a setting changes.
func rebuild() -> void:
	_pending = false
	var parts: Node3D = get_node_or_null(^"Parts") as Node3D
	if parts != null:
		for old: Node in parts.get_children(true):
			parts.remove_child(old)
			old.queue_free()
		var top: float = float(rungs + rails_above) * rung_pitch_m
		for i: int in rungs:
			_place(parts, section_scene, Transform3D(Basis.IDENTITY, Vector3(0.0, float(i) * rung_pitch_m, 0.0)))
			if i == 0 or i == rungs - 1 or (bracket_every > 0 and i % bracket_every == 0):
				_place(parts, bracket_scene, Transform3D(Basis.IDENTITY, Vector3(0.0, rung_height(i), 0.0)))
		for i: int in rails_above:
			_place(parts, rails_scene, Transform3D(Basis.IDENTITY, Vector3(0.0, float(rungs + i) * rung_pitch_m, 0.0)))
		_place(parts, cap_scene, Transform3D(Basis.IDENTITY, Vector3(0.0, top, 0.0)))
		# The bottom cap is the top one turned half a turn about Z (the ladder is symmetric in X).
		_place(parts, cap_scene, Transform3D(Basis(Vector3.BACK, PI), Vector3.ZERO))
	_size_body()
	_size_climb()


func _place(parent: Node3D, scene: PackedScene, xform: Transform3D) -> void:
	if scene == null:
		return
	var part: Node3D = scene.instantiate() as Node3D
	part.transform = xform
	parent.add_child(part, false, Node.INTERNAL_MODE_BACK)


func _size_body() -> void:
	var shape_node: CollisionShape3D = get_node_or_null(^"Body/Shape") as CollisionShape3D
	if shape_node == null:
		return
	var tall: float = float(rungs + rails_above) * rung_pitch_m
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(body_size_m.x, tall, body_size_m.z)
	shape_node.shape = box
	shape_node.position = Vector3(0.0, tall / 2.0, body_z_m)


func _size_climb() -> void:
	var climb: ClimbTransit = get_node_or_null(^"Climb") as ClimbTransit
	if climb == null:
		return
	var path: PackedVector3Array = climb_path()
	climb.path = path
	var bounds: AABB = AABB(path[0], Vector3.ZERO)
	var length: float = 0.0
	for i: int in range(1, path.size()):
		bounds = bounds.expand(path[i])
		length += path[i - 1].distance_to(path[i])
	climb.extra_bounds = bounds.grow(BOUNDS_MARGIN_M)
	climb.duration = clampf(length / CLIMB_SPEED_MPS, 1.0, 4.0)
	var grab: StaticBody3D = climb.get_node_or_null(^"Grab") as StaticBody3D
	if grab == null:
		return
	grab.collision_layer = 2 if climbable else 0
	var grab_shape: CollisionShape3D = grab.get_node_or_null(^"Shape") as CollisionShape3D
	if grab_shape != null:
		var box: BoxShape3D = BoxShape3D.new()
		box.size = Vector3(body_size_m.x + 0.2, height_m(), climb_line_m)
		grab_shape.shape = box
		grab_shape.position = Vector3(0.0, height_m() / 2.0, climb_line_m / 2.0)
