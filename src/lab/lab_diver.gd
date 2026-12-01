class_name LabDiver
extends Node3D
## The suit lab's diver: a [DiverMotion] on a greybox seabed, seen in first person.
## The seabed is a list of boxes: ledges are solid and climbed by hopping, gaps are
## trenches, props are decoration. [method tick] takes scripted input, so tests and
## the lab's keys drive it the same way.

## `{kind, pos, size}` for each seabed box (pos is the centre on the floor plane, y is the top).
const SEABED: Array[Dictionary] = [
	{"kind": &"panel", "pos": Vector3(-3.0, 0.0, -6.0), "size": Vector3(1.2, 1.4, 0.3)},
	{"kind": &"valve", "pos": Vector3(0.0, 0.0, -6.0), "size": Vector3(0.4, 0.8, 0.4)},
	{"kind": &"hatch", "pos": Vector3(3.0, 0.0, -6.0), "size": Vector3(1.6, 0.1, 1.6)},
	{"kind": &"ledge", "pos": Vector3(0.0, 0.6, -12.0), "size": Vector3(6.0, 0.6, 3.0)},
	{"kind": &"gap", "pos": Vector3(0.0, -1.5, -17.0), "size": Vector3(6.0, 1.5, 2.5)},
]

signal burst_fired(kind: StringName)

var motion: DiverMotion
var suit: DiveSuitModel
var camera: Camera3D
var body: MeshInstance3D
var _spawn: Vector3 = Vector3(0.0, 0.0, 0.0)


func _init(tuning: DiverMotionTuning = null) -> void:
	suit = DiveSuitModel.new()
	suit.set_worn(true)
	motion = DiverMotion.new(tuning if tuning != null else DiverMotionTuning.new(), suit)
	body = MeshInstance3D.new()
	camera = Camera3D.new()
	camera.far = 200.0
	add_child(body)
	add_child(camera)


func _ready() -> void:
	apply_tuning()
	sync_nodes()


func set_tuning(t: DiverMotionTuning) -> void:
	motion.tuning = t
	apply_tuning()


## Resize the body to the tuned height and girth.
func apply_tuning() -> void:
	var t: DiverMotionTuning = motion.tuning
	var box: BoxMesh = BoxMesh.new()
	box.size = Vector3(t.body_girth, t.body_height, t.body_girth * 0.6)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Palette.main().color(&"sub_black")
	box.material = mat
	body.mesh = box
	body.position = Vector3(0.0, t.body_height * 0.5, 0.0)
	body.visible = false  # first person: the body is only seen by the observer
	camera.position = Vector3(0.0, t.body_height - 0.15, 0.0)


func reset() -> void:
	motion.position = _spawn
	motion.velocity = Vector3.ZERO
	motion.yaw = 0.0
	motion.cooldown_left = 0.0
	motion.grounded = true
	suit.air = suit.params.air_capacity_seconds
	sync_nodes()


## Seabed height under (x, z).
static func ground_at(x: float, z: float) -> float:
	var h: float = 0.0
	for b: Dictionary in SEABED:
		var kind: StringName = b["kind"] as StringName
		if kind != &"ledge" and kind != &"gap":
			continue
		var p: Vector3 = b["pos"] as Vector3
		var s: Vector3 = b["size"] as Vector3
		if absf(x - p.x) <= s.x * 0.5 and absf(z - p.z) <= s.z * 0.5:
			h = p.y if kind == &"ledge" else -s.y
	return h


## Advance by [param dt]. [param move] is x right, y back; [param turn] is -1 (left) to 1 (right).
func tick(dt: float, move: Vector2, turn: float = 0.0, up: bool = false, forward: bool = false) -> void:
	motion.yaw -= turn * motion.tuning.look_turn_rate * dt
	if up and motion.burst_up():
		burst_fired.emit(&"up")
	if forward and motion.burst_forward():
		burst_fired.emit(&"forward")
	suit.step(dt)
	var old: Vector3 = motion.position
	var was_grounded: bool = motion.grounded
	motion.step(dt, move, Vector3.UP, ground_at(old.x, old.z))
	var g: float = ground_at(motion.position.x, motion.position.z)
	if g > motion.position.y + 0.001:
		var rise: float = g - old.y
		if was_grounded and motion.can_step_up(rise):
			motion.position.y = g
		else:
			motion.position.x = old.x
			motion.position.z = old.z
			motion.velocity.x = 0.0
			motion.velocity.z = 0.0
	sync_nodes()


func sync_nodes() -> void:
	position = motion.position
	rotation.y = motion.yaw
